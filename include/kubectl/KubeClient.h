#pragma once

// Qt includes
#include <QHash>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

// KubeWatch includes
#include <onelogin/OneLoginAuth.h>

class AppSettings;

// The one object QML talks to the cluster through - the counterpart of euclid-rui's per-module
// clients. Every call returns at once; the work (kubectl, `aws`, the Kubernetes REST API) runs on
// the global thread pool and its outcome comes back as a signal on the GUI thread. Nothing here
// ever blocks the UI, which is what replaces the old modal busy overlay.
//
// It also owns the session: which kubeconfig context is selected, and the AWS credentials a
// OneLogin login produced for each account ("int"/"prod", derived from the context name). Requests
// run under the credentials of the context that was current when they were made, and results that
// arrive after the context has changed are dropped rather than shown against the wrong cluster.
class KubeClient : public QObject {
    Q_OBJECT
    Q_PROPERTY(QStringList contexts READ contexts NOTIFY contextsChanged)
    Q_PROPERTY(QString currentContext READ currentContext NOTIFY currentContextChanged)
    Q_PROPERTY(QString accountKey READ accountKey NOTIFY currentContextChanged)
    Q_PROPERTY(QStringList namespaces READ namespaces NOTIFY namespacesChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool sessionValid READ sessionValid NOTIFY sessionChanged)
    Q_PROPERTY(QString sessionExpiresText READ sessionExpiresText NOTIFY sessionChanged)
    Q_PROPERTY(QString kubeconfig READ kubeconfig CONSTANT)

public:
    explicit KubeClient(AppSettings *settings, QObject *parent = nullptr);

    [[nodiscard]] QStringList contexts() const { return m_contexts; }
    [[nodiscard]] QString currentContext() const { return m_currentContext; }
    [[nodiscard]] QString accountKey() const { return accountKeyFor(m_currentContext); }
    [[nodiscard]] QStringList namespaces() const { return m_namespaces; }
    [[nodiscard]] bool busy() const { return m_inFlight > 0; }
    [[nodiscard]] bool sessionValid() const { return hasValidSession(m_currentContext); }
    [[nodiscard]] QString sessionExpiresText() const;
    [[nodiscard]] static QString kubeconfig();

    // Which OneLogin/AWS account ("int" or "prod") a kubeconfig context belongs to.
    Q_INVOKABLE static QString accountKeyFor(const QString &context);
    // Whether a OneLogin login has produced still-valid credentials for the context's account.
    Q_INVOKABLE bool hasValidSession(const QString &context) const;

    // --- Contexts and namespaces -----------------------------------------------------------------

    // Reads the kubeconfig's contexts; selects the last-used one, else kubeconfig's current one.
    Q_INVOKABLE void loadContexts();
    Q_INVOKABLE void setCurrentContext(const QString &context);
    // "All namespaces" followed by the cluster's namespaces.
    Q_INVOKABLE void loadNamespaces();

    // --- Reads -----------------------------------------------------------------------------------

    // Lists a resource kind and shapes it into table rows (see KubeRows) -> listLoaded/listFailed.
    Q_INVOKABLE void fetchList(const QString &resource, const QString &ns);
    // GETs one object -> objectLoaded(requestId, object) / requestFailed(requestId, message).
    Q_INVOKABLE void fetchObject(const QString &requestId, const QString &resource, const QString &ns, const QString &name);
    // Lists raw objects, optionally with a query string ("fieldSelector=...", "labelSelector=...")
    // -> itemsLoaded(requestId, items) / requestFailed(requestId, message).
    Q_INVOKABLE void fetchItems(const QString &requestId, const QString &resource, const QString &ns, const QString &query = QString());
    // A container's log, newest `tailLines` lines -> logLoaded(requestId, text) / requestFailed.
    Q_INVOKABLE void fetchLog(const QString &requestId, const QString &ns, const QString &pod, const QString &container,
                              bool previous, int tailLines = 2000);

    // --- Changes (through kubectl) ---------------------------------------------------------------

    // `kubectl get -o yaml` -> yamlLoaded / actionFailed.
    Q_INVOKABLE void fetchYaml(const QString &resource, const QString &name, const QString &ns);
    // `kubectl apply -f -` -> applied / actionFailed.
    Q_INVOKABLE void applyYaml(const QString &yaml);
    // `kubectl delete` -> deleted / actionFailed.
    Q_INVOKABLE void deleteResource(const QString &resource, const QString &name, const QString &ns);
    // `kubectl rollout restart` for deployments, statefulsets and daemonsets -> restarted / actionFailed.
    Q_INVOKABLE void restartResource(const QString &resource, const QString &name, const QString &ns);
    // `kubectl scale --replicas` -> scaled / actionFailed.
    Q_INVOKABLE void scaleResource(const QString &resource, const QString &name, const QString &ns, int replicas);
    // Starts a Job by hand -> jobStarted / actionFailed. For a CronJob, from its job template
    // (`kubectl create job --from=cronjob/...`); for a Job, as a fresh copy of it.
    Q_INVOKABLE void startJob(const QString &resource, const QString &name, const QString &ns);
    // Suspends or resumes a CronJob's schedule (`kubectl patch` of spec.suspend) -> suspendChanged /
    // actionFailed. Jobs it already started keep running.
    Q_INVOKABLE void setCronJobSuspended(const QString &name, const QString &ns, bool suspended);

    // --- OneLogin --------------------------------------------------------------------------------

    // First half of a login for the given context's account: ends in otpRequired() once OneLogin
    // has sent its MFA challenge, or loginFailed().
    Q_INVOKABLE void beginLogin(const QString &context, const QString &username, const QString &password);
    // Second half: verifies the authenticator code and fetches AWS credentials -> loginSucceeded /
    // loginFailed. On success the login's context becomes the current one.
    Q_INVOKABLE void submitOtp(const QString &otp);
    Q_INVOKABLE void cancelLogin();

signals:
    void contextsChanged();
    void contextsFailed(const QString &message);
    void currentContextChanged();
    void namespacesChanged();
    void namespacesFailed(const QString &message);
    void busyChanged();
    void sessionChanged();

    void listLoaded(const QString &resource, const QString &ns, const QVariantList &rows, qint64 elapsedMs);
    void listFailed(const QString &resource, const QString &ns, const QString &message);
    void objectLoaded(const QString &requestId, const QVariantMap &object);
    void itemsLoaded(const QString &requestId, const QVariantList &items);
    void logLoaded(const QString &requestId, const QString &text);
    void requestFailed(const QString &requestId, const QString &message);

    void yamlLoaded(const QString &resource, const QString &name, const QString &ns, const QString &yaml);
    void applied();
    void deleted(const QString &resource, const QString &name, const QString &ns);
    void restarted(const QString &resource, const QString &name, const QString &ns);
    void scaled(const QString &resource, const QString &name, const QString &ns, int replicas);
    void jobStarted(const QString &jobName, const QString &ns, const QString &fromResource, const QString &fromName);
    void suspendChanged(const QString &resource, const QString &name, const QString &ns, bool suspended);
    void actionFailed(const QString &title, const QString &message);

    void otpRequired();
    void loginSucceeded(const QString &accountKey, const QString &context, const QString &expiresText);
    void loginFailed(const QString &message);

    // A request was refused because the account's OneLogin session has expired; QML asks the user
    // to sign in again. Emitted once per expiry, not once per refused request.
    void sessionExpired(const QString &accountKey);

private:
    // Runs `work` on the thread pool and hands its result to `done` on the GUI thread, unless the
    // context changed in between. Counts towards `busy` while in flight.
    template<class Work, class Done>
    void run(Work work, Done done);

    // The credentials requests for the current context should run under, or nullopt (after
    // emitting sessionExpired) if that account's session has expired.
    bool credentialsForRequest(AwsSessionCredentials *out, QString *error);
    [[nodiscard]] QStringList baseArgs() const;

    void beginBusy();
    void endBusy();

    AppSettings *m_settings;
    QStringList m_contexts;
    QString m_currentContext;
    QStringList m_namespaces;
    int m_inFlight = 0;
    QHash<QString, AwsSessionCredentials> m_credentialsByAccount;
    QHash<QString, bool> m_expiryReported;

    // The login in progress, between beginLogin() and submitOtp().
    OneLoginChallenge m_pendingChallenge;
    QString m_pendingContext;
    QString m_pendingUser;
    int m_loginGeneration = 0;
};
