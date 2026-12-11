#pragma once

// Qt includes
#include <QString>
#include <QStringList>

// KubeWatch includes
#include <onelogin/OneLoginAuth.h>

struct KubectlResult {
    bool success = false;
    QString output;
    QString error;
};

// Thin, blocking wrappers around the `kubectl` and `aws` command line tools.
//
// Every function here blocks until its subprocess finishes, so none of them may be called on the
// GUI thread: KubeClient runs them on its thread pool and reports back with signals. They hold no
// state of their own beyond the bearer-token cache - the AWS session to run under is passed in by
// the caller, which is what lets two requests for two different accounts run side by side.
namespace KubectlClient {
    // Path to the kubeconfig file used for every kubectl invocation.
    const QString &Kubeconfig();

    // Runs kubectl with the given arguments. If `credentials` is valid, they are injected into the
    // process environment so kubectl's exec-based auth plugin (`aws eks get-token`) picks them up.
    KubectlResult Run(const QStringList &args, const AwsSessionCredentials &credentials, const QString &stdinData = QString());

    // Mints a bearer token for the given EKS cluster via `aws eks get-token`, signed with the given
    // AWS session - the same token an exec-based kubeconfig user entry would produce, without going
    // through kubectl itself. Tokens are cached until shortly before they expire (EKS issues them
    // for 15 minutes), so a page refresh does not cost a subprocess per request. Returns an empty
    // string and (if given) fills *error on failure.
    QString GetBearerToken(const QString &clusterName, const AwsSessionCredentials &credentials, QString *error = nullptr);

    // Writes the session credentials to ~/.aws/credentials under a profile named after the account,
    // and points the context's kubeconfig user exec plugin at that profile - so kubectl/aws used
    // outside KubeWatch (a plain terminal, another tool) also picks up the freshly obtained session.
    // Best-effort: failures are logged and otherwise ignored, since KubeWatch's own calls use the
    // in-memory credentials directly.
    void UpdateExternalAwsConfig(const QString &accountKey, const AwsSessionCredentials &credentials, const QString &contextName);
} // namespace KubectlClient
