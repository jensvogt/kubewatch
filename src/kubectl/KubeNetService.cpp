#include <kubectl/KubeNetService.h>
#include <kubectl/KubectlClient.h>

#include <QEventLoop>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QMutexLocker>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSslCertificate>
#include <QSslConfiguration>
#include <QTimer>
#include <QUrl>

#include <utils/Logging.h>

namespace {
    constexpr int kRequestTimeoutMs = 60000;

    QMutex g_cacheMutex;
    QHash<QString, KubeNetService> g_cache;
} // namespace

KubeNetService::KubeNetService(const QString &context) : context_(context) {
    // --minify --flatten collapses the view down to just this context's cluster/user entries, with
    // certificate-authority-data embedded inline (rather than a path) - exactly what's needed here.
    const KubectlResult viewResult = KubectlClient::Run(
            {"--kubeconfig", KubectlClient::Kubeconfig(), "config", "view", "--minify", "--flatten", "--context", context, "-o", "json"}, {});
    if (!viewResult.success) {
        lastError_ = "Failed to read kubeconfig: " + viewResult.error;
        return;
    }

    const QJsonObject config = QJsonDocument::fromJson(viewResult.output.toUtf8()).object();
    const QJsonArray clusters = config["clusters"].toArray();
    const QJsonArray users = config["users"].toArray();
    if (clusters.isEmpty() || users.isEmpty()) {
        lastError_ = "kubeconfig context '" + context + "' has no cluster/user entry.";
        return;
    }

    const QJsonObject cluster = clusters.first().toObject()["cluster"].toObject();
    server_ = cluster["server"].toString();
    caCertPem_ = QByteArray::fromBase64(cluster["certificate-authority-data"].toString().toUtf8());

    // EKS exec plugins (`aws`/`aws-iam-authenticator`) receive the cluster's short name as
    // `--cluster-name <name>` among their exec args; pull it out from there rather than assuming it
    // matches the kubeconfig cluster entry's own name (often the ARN).
    const QJsonArray execArgs = users.first().toObject()["user"].toObject()["exec"].toObject()["args"].toArray();
    for (int i = 0; i + 1 < execArgs.size(); ++i) {
        if (execArgs[i].toString() == "--cluster-name") {
            clusterName_ = execArgs[i + 1].toString();
            break;
        }
    }

    if (server_.isEmpty() || caCertPem_.isEmpty()) {
        lastError_ = "kubeconfig context '" + context + "' is missing server/CA data.";
    } else if (clusterName_.isEmpty()) {
        lastError_ = "Could not determine EKS cluster name from context '" + context + "' (non-EKS or non-exec auth context?).";
    }
}

QString KubeNetService::ResourcePath(const QString &resource, const QString &ns) {
    // The API group/version each resource kind is served under. Resources not listed here (pods,
    // services, events, endpoints, resourcequotas, limitranges, configmaps, secrets,
    // persistentvolumeclaims, namespaces, nodes) are core/v1, i.e. "/api/v1".
    static const QHash<QString, QString> groupVersionPrefixes = {
            {"deployments", "/apis/apps/v1"},
            {"replicasets", "/apis/apps/v1"},
            {"daemonsets", "/apis/apps/v1"},
            {"statefulsets", "/apis/apps/v1"},
            {"jobs", "/apis/batch/v1"},
            {"cronjobs", "/apis/batch/v1"},
            {"ingresses", "/apis/networking.k8s.io/v1"},
            {"horizontalpodautoscalers", "/apis/autoscaling/v2"},
    };
    const QString prefix = groupVersionPrefixes.value(resource, "/api/v1");
    if (ns.isEmpty() || ns == "All namespaces") return prefix + "/" + resource;
    return prefix + "/namespaces/" + ns + "/" + resource;
}

KubeNetService KubeNetService::forContext(const QString &context) {
    {
        QMutexLocker locker(&g_cacheMutex);
        if (const auto it = g_cache.constFind(context); it != g_cache.constEnd() && it->IsValid()) {
            return it.value();
        }
    }
    // Resolved outside the lock: it runs a subprocess, and holding the lock across it would
    // serialise every worker behind the first one to miss the cache.
    KubeNetService svc(context);
    if (svc.IsValid()) {
        QMutexLocker locker(&g_cacheMutex);
        g_cache.insert(context, svc);
    }
    return svc;
}

QByteArray KubeNetService::httpGet(const QString &apiPath, const AwsSessionCredentials &credentials, QString *error) {
    QString tokenError;
    const QString token = KubectlClient::GetBearerToken(clusterName_, credentials, &tokenError);
    if (token.isEmpty()) {
        if (error) *error = tokenError;
        return {};
    }

    QNetworkAccessManager manager;
    QNetworkRequest request{QUrl(server_ + apiPath)};
    request.setRawHeader("Authorization", ("Bearer " + token).toUtf8());
    request.setRawHeader("Accept", "application/json");
    request.setTransferTimeout(kRequestTimeoutMs);

    // Pin the cluster's own CA instead of trusting the system store.
    QSslConfiguration sslConfig = QSslConfiguration::defaultConfiguration();
    sslConfig.setCaCertificates({QSslCertificate(caCertPem_, QSsl::Pem)});
    request.setSslConfiguration(sslConfig);

    QNetworkReply *reply = manager.get(request);
    QEventLoop loop;
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    loop.exec();

    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QByteArray body = reply->readAll();
    const bool hadNetworkError = reply->error() != QNetworkReply::NoError;
    const QString networkErrorString = reply->errorString();
    delete reply;

    if (hadNetworkError || status != 200) {
        if (error) {
            // On a real request that reached the API server, the body is a Kubernetes Status object
            // (e.g. {"status":"Failure","reason":"Forbidden",...}); its message is the useful part.
            const QString message = QJsonDocument::fromJson(body).object()["message"].toString();
            *error = status != 0 ? QString("Kubernetes API returned HTTP %1: %2").arg(status).arg(message.isEmpty() ? QString::fromUtf8(body) : message)
                                 : networkErrorString;
        }
        return {};
    }
    return body;
}

QJsonArray KubeNetService::fetchItems(const QString &apiPath, const AwsSessionCredentials &credentials) {
    QString error;
    const QByteArray body = httpGet(apiPath, credentials, &error);
    if (!error.isEmpty()) {
        lastError_ = error;
        logWarning << "KubeNetService: GET" << apiPath << "failed:" << error;
        return {};
    }
    return QJsonDocument::fromJson(body).object()["items"].toArray();
}

QJsonObject KubeNetService::fetchObject(const QString &apiPath, const AwsSessionCredentials &credentials) {
    QString error;
    const QByteArray body = httpGet(apiPath, credentials, &error);
    if (!error.isEmpty()) {
        lastError_ = error;
        logWarning << "KubeNetService: GET" << apiPath << "failed:" << error;
        return {};
    }
    return QJsonDocument::fromJson(body).object();
}

QByteArray KubeNetService::fetchRaw(const QString &apiPath, const AwsSessionCredentials &credentials, QString *error) {
    QString err;
    const QByteArray body = httpGet(apiPath, credentials, &err);
    if (!err.isEmpty()) {
        lastError_ = err;
        logWarning << "KubeNetService: GET" << apiPath << "failed:" << err;
    }
    if (error) *error = err;
    return body;
}
