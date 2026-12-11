#include <kubectl/KubeClient.h>

#include <AppSettings.h>
#include <kubectl/KubeNetService.h>
#include <kubectl/KubeRows.h>
#include <kubectl/KubectlClient.h>
#include <utils/Logging.h>

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QPointer>
#include <QThreadPool>
#include <QUrl>

namespace {
    const QString kAllNamespaces = QStringLiteral("All namespaces");

    // The outcome of a read on the worker thread: either a value or an error message.
    template<class T>
    struct Outcome {
        T value{};
        QString error;
    };

    QString displayName(const QString &name, const QString &ns) {
        return ns.isEmpty() ? name : ns + "/" + name;
    }

    // "<source>-manual-<5 random chars>", shortened to fit the 63 characters a Job name may have
    // (it also becomes the value of the job-name label). The characters are those Kubernetes uses
    // for generated names.
    QString manualJobName(const QString &source) {
        static const QString alphabet = QStringLiteral("bcdfghjklmnpqrstvwxz2456789");
        QString suffix = QStringLiteral("-manual-");
        for (int i = 0; i < 5; ++i) {
            suffix += alphabet.at(static_cast<int>(QRandomGenerator::global()->bounded(static_cast<int>(alphabet.size()))));
        }
        QString base = source.left(63 - suffix.size());
        while (base.endsWith('-') || base.endsWith('.')) base.chop(1);
        return base + suffix;
    }

    // Labels and annotations the API server or the Job controller sets on a Job; a copy that kept
    // them would be refused (the selector) or point at the original.
    void removeJobBookkeeping(QJsonObject &map) {
        for (const char *key: {"controller-uid", "batch.kubernetes.io/controller-uid", "job-name", "batch.kubernetes.io/job-name",
                               "kubectl.kubernetes.io/last-applied-configuration", "batch.kubernetes.io/job-tracking"}) {
            map.remove(QLatin1String(key));
        }
    }

    // A Job as it came from the API, turned into a new one to create: same spec and pod template,
    // a new name, and none of the original's identity, status or generated selector.
    QJsonObject jobCopy(const QJsonObject &original, const QString &newName) {
        const QJsonObject originalMetadata = original["metadata"].toObject();

        QJsonObject labels = originalMetadata["labels"].toObject();
        removeJobBookkeeping(labels);
        QJsonObject annotations = originalMetadata["annotations"].toObject();
        removeJobBookkeeping(annotations);
        annotations["kubewatch/rerun-of"] = originalMetadata["name"].toString();

        QJsonObject metadata;
        metadata["name"] = newName;
        metadata["namespace"] = originalMetadata["namespace"];
        if (!labels.isEmpty()) metadata["labels"] = labels;
        metadata["annotations"] = annotations;
        // Kept, as `kubectl create job --from=cronjob` does: a copy of a CronJob's run stays under
        // that CronJob and is cleaned up with it.
        // Without blockOwnerDeletion, which kubectl does not set either: on clusters that enforce
        // owner-reference permissions it would need update rights on the CronJob itself.
        if (originalMetadata.contains("ownerReferences")) {
            QJsonArray owners;
            for (const auto &owner: originalMetadata["ownerReferences"].toArray()) {
                QJsonObject reference = owner.toObject();
                reference.remove("blockOwnerDeletion");
                owners.append(reference);
            }
            metadata["ownerReferences"] = owners;
        }

        QJsonObject spec = original["spec"].toObject();
        spec.remove("selector");
        spec.remove("manualSelector");
        // A copy of a suspended Job would sit there suspended; this is meant to run it.
        spec.remove("suspend");
        QJsonObject templ = spec["template"].toObject();
        QJsonObject templMetadata = templ["metadata"].toObject();
        QJsonObject templLabels = templMetadata["labels"].toObject();
        removeJobBookkeeping(templLabels);
        templMetadata["labels"] = templLabels;
        templ["metadata"] = templMetadata;
        spec["template"] = templ;

        QJsonObject job;
        job["apiVersion"] = QStringLiteral("batch/v1");
        job["kind"] = QStringLiteral("Job");
        job["metadata"] = metadata;
        job["spec"] = spec;
        return job;
    }
} // namespace

KubeClient::KubeClient(AppSettings *settings, QObject *parent) : QObject(parent), m_settings(settings) {
    m_namespaces = {kAllNamespaces};
}

QString KubeClient::kubeconfig() {
    return KubectlClient::Kubeconfig();
}

QString KubeClient::accountKeyFor(const QString &context) {
    return context.contains("prod", Qt::CaseInsensitive) ? QStringLiteral("prod") : QStringLiteral("int");
}

bool KubeClient::hasValidSession(const QString &context) const {
    const auto it = m_credentialsByAccount.constFind(accountKeyFor(context));
    return it != m_credentialsByAccount.constEnd() && it->isValid();
}

QString KubeClient::sessionExpiresText() const {
    const auto it = m_credentialsByAccount.constFind(accountKey());
    if (it == m_credentialsByAccount.constEnd() || it->accessKeyId.isEmpty()) return {};
    return it->expiresAt.toLocalTime().toString("yyyy-MM-dd HH:mm:ss");
}

void KubeClient::beginBusy() {
    if (m_inFlight++ == 0) emit busyChanged();
}

void KubeClient::endBusy() {
    if (--m_inFlight == 0) emit busyChanged();
}

template<class Work, class Done>
void KubeClient::run(Work work, Done done) {
    beginBusy();
    QPointer<KubeClient> self(this);
    const QString context = m_currentContext;
    QThreadPool::globalInstance()->start([self, context, work = std::move(work), done = std::move(done)]() mutable {
        auto result = work();
        QMetaObject::invokeMethod(
                QCoreApplication::instance(),
                [self, context, done = std::move(done), result = std::move(result)]() mutable {
                    if (!self) return;
                    self->endBusy();
                    // A reply for the cluster the user has since switched away from would be shown
                    // against the wrong one; it is simply dropped.
                    if (context != self->m_currentContext) return;
                    done(result);
                },
                Qt::QueuedConnection);
    });
}

bool KubeClient::credentialsForRequest(AwsSessionCredentials *out, QString *error) {
    const QString account = accountKey();
    const auto it = m_credentialsByAccount.constFind(account);
    if (it == m_credentialsByAccount.constEnd() || it->accessKeyId.isEmpty()) {
        // This account never signed in through OneLogin: run under whatever the environment's AWS
        // configuration provides, as kubectl itself would.
        *out = {};
        return true;
    }
    if (!it->isValid()) {
        // A non-empty but expired credential set means this account was signed in via OneLogin and
        // that session has lapsed - a request now would only fail with a stale token.
        if (!m_expiryReported.value(account)) {
            m_expiryReported[account] = true;
            emit sessionChanged();
            emit sessionExpired(account);
        }
        *error = "The AWS session for account \"" + account + "\" has expired. Sign in again to continue.";
        return false;
    }
    *out = it.value();
    return true;
}

QStringList KubeClient::baseArgs() const {
    return {"--kubeconfig", KubectlClient::Kubeconfig(), "--context", m_currentContext};
}

// --- Contexts and namespaces -----------------------------------------------------------------------

void KubeClient::loadContexts() {
    struct Result {
        QStringList contexts;
        QString current;
        QString error;
    };
    // Not through run(): it is what decides the current context, so there is nothing to compare
    // the reply against yet.
    beginBusy();
    QPointer<KubeClient> self(this);
    QThreadPool::globalInstance()->start([self] {
        Result result;
        const KubectlResult list = KubectlClient::Run({"--kubeconfig", KubectlClient::Kubeconfig(), "config", "get-contexts", "-o", "name"}, {});
        if (!list.success) {
            result.error = list.error.isEmpty() ? QStringLiteral("kubectl config get-contexts failed.") : list.error.trimmed();
        } else {
            result.contexts = list.output.split('\n', Qt::SkipEmptyParts);
            for (QString &c: result.contexts) c = c.trimmed();
            result.current = KubectlClient::Run({"--kubeconfig", KubectlClient::Kubeconfig(), "config", "current-context"}, {}).output.trimmed();
        }
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, result] {
            if (!self) return;
            self->endBusy();
            if (!result.error.isEmpty()) {
                logError << "Failed to read kubeconfig contexts:" << result.error;
                emit self->contextsFailed(result.error);
                return;
            }
            self->m_contexts = result.contexts;
            emit self->contextsChanged();

            QString selected = self->m_settings->lastContext();
            if (!result.contexts.contains(selected)) selected = result.current;
            if (!result.contexts.contains(selected)) selected = result.contexts.value(0);
            if (selected != self->m_currentContext) {
                self->m_currentContext = selected;
                emit self->currentContextChanged();
                emit self->sessionChanged();
            }
        }, Qt::QueuedConnection);
    });
}

void KubeClient::setCurrentContext(const QString &context) {
    if (context.isEmpty() || context == m_currentContext) return;
    m_currentContext = context;
    m_settings->setLastContext(context);
    m_namespaces = {kAllNamespaces};
    emit currentContextChanged();
    emit namespacesChanged();
    emit sessionChanged();
}

void KubeClient::loadNamespaces() {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit namespacesFailed(error);
        return;
    }
    run([context = m_currentContext, credentials] {
        Outcome<QStringList> outcome;
        KubeNetService svc = KubeNetService::forContext(context);
        if (!svc.IsValid()) {
            outcome.error = svc.LastError();
            return outcome;
        }
        const QJsonArray items = svc.fetchItems(KubeNetService::ResourcePath("namespaces"), credentials);
        if (items.isEmpty() && !svc.LastError().isEmpty()) {
            outcome.error = svc.LastError();
            return outcome;
        }
        for (const auto &item: items) {
            outcome.value << item.toObject()["metadata"].toObject()["name"].toString();
        }
        outcome.value.sort();
        return outcome;
    }, [this](const Outcome<QStringList> &outcome) {
        if (!outcome.error.isEmpty()) {
            emit namespacesFailed(outcome.error);
            return;
        }
        m_namespaces = QStringList{kAllNamespaces} + outcome.value;
        emit namespacesChanged();
    });
}

// --- Reads -----------------------------------------------------------------------------------------

void KubeClient::fetchList(const QString &resource, const QString &ns) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit listFailed(resource, ns, error);
        return;
    }
    struct Result {
        QVariantList rows;
        QString error;
        qint64 elapsedMs = 0;
    };
    run([context = m_currentContext, credentials, resource, ns] {
        Result result;
        QElapsedTimer timer;
        timer.start();
        KubeNetService svc = KubeNetService::forContext(context);
        if (!svc.IsValid()) {
            result.error = svc.LastError();
            return result;
        }
        // Cluster-scoped kinds ignore the namespace selection.
        const bool clusterScoped = resource == "nodes" || resource == "namespaces";
        const QJsonArray items = svc.fetchItems(KubeNetService::ResourcePath(resource, clusterScoped ? QString() : ns), credentials);
        if (items.isEmpty() && !svc.LastError().isEmpty()) {
            result.error = svc.LastError();
            return result;
        }
        QJsonArray pods;
        if (resource == "nodes") {
            pods = svc.fetchItems(KubeNetService::ResourcePath("pods"), credentials);
        }
        result.rows = KubeRows::toRows(resource, items, pods);
        result.elapsedMs = timer.elapsed();
        return result;
    }, [this, resource, ns](const Result &result) {
        if (!result.error.isEmpty()) {
            emit listFailed(resource, ns, result.error);
            return;
        }
        logDebug << "Loaded" << result.rows.size() << resource << "in" << result.elapsedMs << "ms";
        emit listLoaded(resource, ns, result.rows, result.elapsedMs);
    });
}

void KubeClient::fetchObject(const QString &requestId, const QString &resource, const QString &ns, const QString &name) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit requestFailed(requestId, error);
        return;
    }
    run([context = m_currentContext, credentials, resource, ns, name] {
        Outcome<QVariantMap> outcome;
        KubeNetService svc = KubeNetService::forContext(context);
        if (!svc.IsValid()) {
            outcome.error = svc.LastError();
            return outcome;
        }
        const QJsonObject obj = svc.fetchObject(KubeNetService::ResourcePath(resource, ns) + "/" + name, credentials);
        if (obj.isEmpty()) {
            outcome.error = svc.LastError().isEmpty() ? "Not found: " + resource + "/" + displayName(name, ns) : svc.LastError();
            return outcome;
        }
        outcome.value = obj.toVariantMap();
        return outcome;
    }, [this, requestId](const Outcome<QVariantMap> &outcome) {
        if (!outcome.error.isEmpty()) emit requestFailed(requestId, outcome.error);
        else emit objectLoaded(requestId, outcome.value);
    });
}

void KubeClient::fetchItems(const QString &requestId, const QString &resource, const QString &ns, const QString &query) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit requestFailed(requestId, error);
        return;
    }
    run([context = m_currentContext, credentials, resource, ns, query] {
        Outcome<QVariantList> outcome;
        KubeNetService svc = KubeNetService::forContext(context);
        if (!svc.IsValid()) {
            outcome.error = svc.LastError();
            return outcome;
        }
        QString path = KubeNetService::ResourcePath(resource, ns);
        if (!query.isEmpty()) path += "?" + query;
        const QJsonArray items = svc.fetchItems(path, credentials);
        if (items.isEmpty() && !svc.LastError().isEmpty()) {
            outcome.error = svc.LastError();
            return outcome;
        }
        outcome.value = items.toVariantList();
        return outcome;
    }, [this, requestId](const Outcome<QVariantList> &outcome) {
        if (!outcome.error.isEmpty()) emit requestFailed(requestId, outcome.error);
        else emit itemsLoaded(requestId, outcome.value);
    });
}

void KubeClient::fetchLog(const QString &requestId, const QString &ns, const QString &pod, const QString &container,
                          const bool previous, const int tailLines) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit requestFailed(requestId, error);
        return;
    }
    run([context = m_currentContext, credentials, ns, pod, container, previous, tailLines] {
        Outcome<QString> outcome;
        KubeNetService svc = KubeNetService::forContext(context);
        if (!svc.IsValid()) {
            outcome.error = svc.LastError();
            return outcome;
        }
        // Plain text, not JSON, so this goes through fetchRaw.
        QString path = KubeNetService::ResourcePath("pods", ns) + "/" + pod + "/log?container=" +
                       QString::fromUtf8(QUrl::toPercentEncoding(container)) + "&tailLines=" + QString::number(tailLines);
        if (previous) path += "&previous=true";
        outcome.value = QString::fromUtf8(svc.fetchRaw(path, credentials, &outcome.error));
        return outcome;
    }, [this, requestId](const Outcome<QString> &outcome) {
        if (!outcome.error.isEmpty()) emit requestFailed(requestId, outcome.error);
        else emit logLoaded(requestId, outcome.value);
    });
}

// --- Changes ---------------------------------------------------------------------------------------

void KubeClient::fetchYaml(const QString &resource, const QString &name, const QString &ns) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit actionFailed("Edit failed", error);
        return;
    }
    QStringList args = baseArgs();
    args << "get" << resource << name;
    if (!ns.isEmpty()) args << "-n" << ns;
    args << "-o" << "yaml";
    run([args, credentials] { return KubectlClient::Run(args, credentials); },
        [this, resource, name, ns](const KubectlResult &result) {
            if (!result.success) emit actionFailed("Edit failed", result.error);
            else emit yamlLoaded(resource, name, ns, result.output);
        });
}

void KubeClient::applyYaml(const QString &yaml) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit actionFailed("Apply failed", error);
        return;
    }
    QStringList args = baseArgs();
    args << "apply" << "-f" << "-";
    run([args, credentials, yaml] { return KubectlClient::Run(args, credentials, yaml); },
        [this](const KubectlResult &result) {
            if (!result.success) {
                emit actionFailed("Apply failed", result.error);
                return;
            }
            logInfo << "kubectl apply:" << result.output.trimmed();
            emit applied();
        });
}

void KubeClient::deleteResource(const QString &resource, const QString &name, const QString &ns) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit actionFailed("Delete failed", error);
        return;
    }
    QStringList args = baseArgs();
    args << "delete" << resource << name;
    if (!ns.isEmpty()) args << "-n" << ns;
    run([args, credentials] { return KubectlClient::Run(args, credentials); },
        [this, resource, name, ns](const KubectlResult &result) {
            if (!result.success) {
                emit actionFailed("Delete failed", result.error);
                return;
            }
            logInfo << "Deleted" << resource << displayName(name, ns);
            emit deleted(resource, name, ns);
        });
}

void KubeClient::restartResource(const QString &resource, const QString &name, const QString &ns) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit actionFailed("Restart failed", error);
        return;
    }
    QStringList args = baseArgs();
    args << "rollout" << "restart" << resource + "/" + name;
    if (!ns.isEmpty()) args << "-n" << ns;
    run([args, credentials] { return KubectlClient::Run(args, credentials); },
        [this, resource, name, ns](const KubectlResult &result) {
            if (!result.success) {
                emit actionFailed("Restart failed", result.error);
                return;
            }
            logInfo << "Restarted" << resource << displayName(name, ns);
            emit restarted(resource, name, ns);
        });
}

void KubeClient::startJob(const QString &resource, const QString &name, const QString &ns) {
    if (resource != "cronjobs" && resource != "jobs") {
        emit actionFailed("Start job failed", "Only a CronJob or a Job can be started, not " + resource + ".");
        return;
    }
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit actionFailed("Start job failed", error);
        return;
    }
    const QString jobName = manualJobName(name);
    const QStringList base = baseArgs();
    run([base, resource, name, ns, jobName, credentials] {
            if (resource == "cronjobs") {
                QStringList args = base;
                args << "create" << "job" << jobName << "--from=cronjob/" + name << "-n" << ns;
                return KubectlClient::Run(args, credentials);
            }
            QStringList getArgs = base;
            getArgs << "get" << "job" << name << "-n" << ns << "-o" << "json";
            const KubectlResult got = KubectlClient::Run(getArgs, credentials);
            if (!got.success) return got;
            const QJsonDocument doc = QJsonDocument::fromJson(got.output.toUtf8());
            if (!doc.isObject()) return KubectlResult{false, {}, "kubectl returned no Job for " + displayName(name, ns) + "."};
            QStringList createArgs = base;
            createArgs << "create" << "-n" << ns << "-f" << "-";
            const QJsonDocument copy(jobCopy(doc.object(), jobName));
            return KubectlClient::Run(createArgs, credentials, QString::fromUtf8(copy.toJson(QJsonDocument::Compact)));
        },
        [this, resource, name, ns, jobName](const KubectlResult &result) {
            if (!result.success) {
                emit actionFailed("Start job failed", result.error);
                return;
            }
            logInfo << "Started job" << displayName(jobName, ns) << "from" << resource << name;
            emit jobStarted(jobName, ns, resource, name);
        });
}

void KubeClient::setCronJobSuspended(const QString &name, const QString &ns, const bool suspended) {
    const QString title = suspended ? QStringLiteral("Suspend failed") : QStringLiteral("Resume failed");
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit actionFailed(title, error);
        return;
    }
    QStringList args = baseArgs();
    args << "patch" << "cronjob" << name << "-n" << ns << "--type=merge"
         << "-p" << (suspended ? QStringLiteral(R"({"spec":{"suspend":true}})") : QStringLiteral(R"({"spec":{"suspend":false}})"));
    run([args, credentials] { return KubectlClient::Run(args, credentials); },
        [this, title, name, ns, suspended](const KubectlResult &result) {
            if (!result.success) {
                emit actionFailed(title, result.error);
                return;
            }
            logInfo << (suspended ? "Suspended" : "Resumed") << "cronjob" << displayName(name, ns);
            emit suspendChanged("cronjobs", name, ns, suspended);
        });
}

void KubeClient::scaleResource(const QString &resource, const QString &name, const QString &ns, const int replicas) {
    AwsSessionCredentials credentials;
    QString error;
    if (!credentialsForRequest(&credentials, &error)) {
        emit actionFailed("Scale failed", error);
        return;
    }
    QStringList args = baseArgs();
    args << "scale" << resource + "/" + name << "--replicas=" + QString::number(replicas);
    if (!ns.isEmpty()) args << "-n" << ns;
    run([args, credentials] { return KubectlClient::Run(args, credentials); },
        [this, resource, name, ns, replicas](const KubectlResult &result) {
            if (!result.success) {
                emit actionFailed("Scale failed", result.error);
                return;
            }
            logInfo << "Scaled" << resource << displayName(name, ns) << "to" << replicas << "replicas";
            emit scaled(resource, name, ns, replicas);
        });
}

// --- OneLogin --------------------------------------------------------------------------------------

void KubeClient::beginLogin(const QString &context, const QString &username, const QString &password) {
    if (context.isEmpty()) {
        emit loginFailed("No context selected.");
        return;
    }
    if (username.isEmpty() || password.isEmpty()) {
        emit loginFailed("Username and password are both required.");
        return;
    }
    const QString account = accountKeyFor(context);
    const long appId = m_settings->appIdFor(account);
    if (appId == 0) {
        emit loginFailed("No OneLogin app id configured for account \"" + account + "\" - see Settings.");
        return;
    }

    OneLoginConfig config;
    config.subDomain = m_settings->oneLoginSubDomain();
    config.clientId = m_settings->oneLoginClientId();
    config.clientSecret = m_settings->oneLoginClientSecret();
    config.deviceIndex = m_settings->oneLoginDeviceIndex();
    config.sessionDurationSeconds = m_settings->sessionDurationSeconds();

    m_pendingChallenge = {};
    m_pendingContext = context;
    m_pendingUser = username;
    const int generation = ++m_loginGeneration;

    struct Result {
        OneLoginChallenge challenge;
        QString error;
    };
    beginBusy();
    QPointer<KubeClient> self(this);
    QThreadPool::globalInstance()->start([self, generation, username, password, appId, config] {
        Result result;
        result.challenge = StartOneLogin(username, password, appId, config, &result.error);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, generation, result] {
            if (!self) return;
            self->endBusy();
            // Cancelled, or superseded by a newer login, while OneLogin was answering.
            if (generation != self->m_loginGeneration) return;
            if (!result.challenge.isValid()) {
                emit self->loginFailed(result.error.isEmpty() ? QStringLiteral("Unknown error.") : result.error);
                return;
            }
            self->m_pendingChallenge = result.challenge;
            emit self->otpRequired();
        }, Qt::QueuedConnection);
    });
}

void KubeClient::submitOtp(const QString &otp) {
    if (!m_pendingChallenge.isValid()) {
        emit loginFailed("No login in progress.");
        return;
    }
    const OneLoginChallenge challenge = m_pendingChallenge;
    m_pendingChallenge = {};
    const int generation = m_loginGeneration;
    const QString context = m_pendingContext;
    const QString username = m_pendingUser;

    struct Result {
        AwsSessionCredentials credentials;
        QString error;
    };
    beginBusy();
    QPointer<KubeClient> self(this);
    QThreadPool::globalInstance()->start([self, generation, challenge, otp, context, username] {
        Result result;
        result.credentials = FinishOneLogin(challenge, otp.trimmed(), &result.error);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, generation, result, context, username] {
            if (!self) return;
            self->endBusy();
            if (generation != self->m_loginGeneration) return;
            if (!result.credentials.isValid()) {
                emit self->loginFailed(result.error.isEmpty() ? QStringLiteral("Unknown error.") : result.error);
                return;
            }

            const QString account = accountKeyFor(context);
            self->m_credentialsByAccount[account] = result.credentials;
            self->m_expiryReported.remove(account);
            self->m_settings->setOneLoginUser(username);
            self->setCurrentContext(context);
            emit self->sessionChanged();
            emit self->loginSucceeded(account, context, result.credentials.expiresAt.toLocalTime().toString("yyyy-MM-dd HH:mm:ss"));

            // So kubectl/aws in a terminal see the new session too. Fire and forget.
            const AwsSessionCredentials credentials = result.credentials;
            QThreadPool::globalInstance()->start([account, credentials, context] {
                KubectlClient::UpdateExternalAwsConfig(account, credentials, context);
            });
        }, Qt::QueuedConnection);
    });
}

void KubeClient::cancelLogin() {
    ++m_loginGeneration;
    m_pendingChallenge = {};
    m_pendingContext.clear();
    m_pendingUser.clear();
}
