#include <kubectl/KubectlClient.h>

#include <utils/Logging.h>

#include <QDir>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QMutexLocker>
#include <QProcess>
#include <QProcessEnvironment>

namespace {
    constexpr int kProcessTimeoutMs = 30000;

    void applyCredentials(QProcess &process, const AwsSessionCredentials &credentials) {
        if (!credentials.isValid()) return;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert("AWS_ACCESS_KEY_ID", credentials.accessKeyId);
        env.insert("AWS_SECRET_ACCESS_KEY", credentials.secretAccessKey);
        env.insert("AWS_SESSION_TOKEN", credentials.sessionToken);
        process.setProcessEnvironment(env);
    }

    struct CachedToken {
        QString token;
        QDateTime expiresAt;
    };

    QMutex g_tokenMutex;
    QHash<QString, CachedToken> g_tokenCache;
} // namespace

namespace KubectlClient {
    const QString &Kubeconfig() {
        static const QString kubeconfig = QDir::homePath() + "/.kube/config";
        return kubeconfig;
    }

    KubectlResult Run(const QStringList &args, const AwsSessionCredentials &credentials, const QString &stdinData) {
        logDebug << "kubectl" << args.join(' ');
        QProcess process;
        applyCredentials(process, credentials);
        process.start("kubectl", args);
        if (!process.waitForStarted(5000)) {
            return {false, {}, "Failed to start kubectl - is it installed and on the PATH?"};
        }
        if (!stdinData.isEmpty()) {
            process.write(stdinData.toUtf8());
        }
        process.closeWriteChannel();

        if (!process.waitForFinished(kProcessTimeoutMs)) {
            process.kill();
            process.waitForFinished(1000);
            return {false, {}, "kubectl timed out"};
        }

        KubectlResult result;
        result.output = QString::fromLocal8Bit(process.readAllStandardOutput());
        result.error = QString::fromLocal8Bit(process.readAllStandardError());
        result.success = process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
        if (!result.success) {
            logWarning << "kubectl failed:" << result.error;
        }
        return result;
    }

    QString GetBearerToken(const QString &clusterName, const AwsSessionCredentials &credentials, QString *error) {
        const auto setError = [error](const QString &message) {
            if (error) *error = message;
        };

        // Keyed by the access key as well as the cluster: a token is signed by one session, and the
        // same cluster can be reached through a different account's session after a context switch.
        const QString cacheKey = clusterName + "|" + credentials.accessKeyId;
        {
            QMutexLocker locker(&g_tokenMutex);
            if (const auto it = g_tokenCache.constFind(cacheKey); it != g_tokenCache.constEnd() && QDateTime::currentDateTimeUtc() < it->expiresAt) {
                return it->token;
            }
        }

        QProcess process;
        applyCredentials(process, credentials);
        process.start("aws", {"eks", "get-token", "--cluster-name", clusterName, "--output", "json"});
        if (!process.waitForFinished(kProcessTimeoutMs)) {
            process.kill();
            process.waitForFinished(1000);
            setError("aws eks get-token timed out.");
            return {};
        }
        if (process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0) {
            setError("aws eks get-token failed: " + QString::fromLocal8Bit(process.readAllStandardError()));
            return {};
        }

        const QJsonObject status = QJsonDocument::fromJson(process.readAllStandardOutput()).object()["status"].toObject();
        const QString token = status["token"].toString();
        if (token.isEmpty()) {
            setError("aws eks get-token returned no token.");
            return {};
        }

        // Renewed a minute early, so a token never expires between being handed out and being used.
        QDateTime expiresAt = QDateTime::fromString(status["expirationTimestamp"].toString(), Qt::ISODate);
        if (!expiresAt.isValid()) expiresAt = QDateTime::currentDateTimeUtc().addSecs(14 * 60);
        {
            QMutexLocker locker(&g_tokenMutex);
            g_tokenCache.insert(cacheKey, {token, expiresAt.addSecs(-60)});
        }
        return token;
    }

    void UpdateExternalAwsConfig(const QString &accountKey, const AwsSessionCredentials &credentials, const QString &contextName) {
        const QList<QStringList> setCalls = {
            {"configure", "set", "aws_access_key_id", credentials.accessKeyId, "--profile", accountKey},
            {"configure", "set", "aws_secret_access_key", credentials.secretAccessKey, "--profile", accountKey},
            {"configure", "set", "aws_session_token", credentials.sessionToken, "--profile", accountKey},
        };
        for (const QStringList &args: setCalls) {
            QProcess process;
            process.start("aws", args);
            if (!process.waitForFinished(10000) || process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0) {
                logWarning << "Failed to update ~/.aws/credentials profile" << accountKey << ":"
                           << QString::fromLocal8Bit(process.readAllStandardError());
                return;
            }
        }
        logInfo << "Updated ~/.aws/credentials profile" << accountKey;

        const KubectlResult viewResult = Run({"--kubeconfig", Kubeconfig(), "config", "view", "-o", "json"}, credentials);
        if (!viewResult.success) {
            logWarning << "Failed to read kubeconfig to update exec credentials:" << viewResult.error;
            return;
        }
        const QJsonArray contexts = QJsonDocument::fromJson(viewResult.output.toUtf8()).object()["contexts"].toArray();
        QString userName;
        for (const auto &contextValue: contexts) {
            if (const QJsonObject contextObj = contextValue.toObject(); contextObj["name"].toString() == contextName) {
                userName = contextObj["context"].toObject()["user"].toString();
                break;
            }
        }
        if (userName.isEmpty()) {
            logWarning << "Could not find kubeconfig user for context" << contextName;
            return;
        }

        const KubectlResult setCredsResult =
                Run({"--kubeconfig", Kubeconfig(), "config", "set-credentials", userName, "--exec-env=AWS_PROFILE=" + accountKey}, credentials);
        if (!setCredsResult.success) {
            logWarning << "Failed to update kubeconfig exec env for user" << userName << ":" << setCredsResult.error;
            return;
        }
        logInfo << "Updated kubeconfig user" << userName << "to use AWS profile" << accountKey;
    }
} // namespace KubectlClient
