#pragma once

// Qt includes
#include <QByteArray>
#include <QJsonArray>
#include <QJsonObject>
#include <QString>

// KubeWatch includes
#include <onelogin/OneLoginAuth.h>

// Talks to a Kubernetes cluster's REST API directly over HTTPS, bypassing kubectl for the actual
// data calls (GET/list, including pod logs) - every list and details page reads through this. Only
// two subprocesses are still involved: a one-time `kubectl config view` to resolve the context's
// server/CA/cluster name, and `aws eks get-token` (via KubectlClient::GetBearerToken, cached) when a
// fresh bearer token is needed. Mutations (apply/delete) still go through kubectl.
//
// Blocking: every call runs its own local event loop until the reply arrives, so this is only ever
// used from KubeClient's worker threads, never the GUI thread. An instance is a small value type and
// carries no network state of its own, so each worker uses its own copy.
class KubeNetService {
public:
    KubeNetService() = default;

    // Resolves the given kubeconfig context's cluster server/CA and EKS cluster name.
    // Check IsValid() after construction; on failure, LastError() explains why.
    explicit KubeNetService(const QString &context);

    // Returns a copy of the cached instance for the given context, running `kubectl config view`
    // only once per context (retried while the cached instance isn't valid). Thread-safe.
    static KubeNetService forContext(const QString &context);

    [[nodiscard]] bool IsValid() const { return !server_.isEmpty() && !caCertPem_.isEmpty() && !clusterName_.isEmpty(); }
    [[nodiscard]] const QString &LastError() const { return lastError_; }

    // Maps a plural resource name (e.g. "pods", "deployments", "ingresses") to its REST API list
    // path, prefixed with the right API group/version and (unless `ns` is empty or "All namespaces")
    // scoped to that namespace. Callers append "/<name>" for a single-object GET, or a "?" query
    // string for field/label selectors.
    static QString ResourcePath(const QString &resource, const QString &ns = QString());

    // Generic GET against an arbitrary Kubernetes API path, returning the response's "items" array.
    // Empty on failure - check LastError() to distinguish that from a genuinely empty list.
    QJsonArray fetchItems(const QString &apiPath, const AwsSessionCredentials &credentials);

    // Generic GET of a single object at an arbitrary Kubernetes API path. Empty on failure.
    QJsonObject fetchObject(const QString &apiPath, const AwsSessionCredentials &credentials);

    // Generic GET returning the raw response body - e.g. a pod's "/log" subresource, which is plain
    // text and can legitimately be empty. `error` is set to a non-empty message only on a failure.
    QByteArray fetchRaw(const QString &apiPath, const AwsSessionCredentials &credentials, QString *error = nullptr);

private:
    QByteArray httpGet(const QString &apiPath, const AwsSessionCredentials &credentials, QString *error);

    QString context_;
    QString server_;
    QByteArray caCertPem_;
    QString clusterName_;
    QString lastError_;
};
