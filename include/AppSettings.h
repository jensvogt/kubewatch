#pragma once

#include <QObject>
#include <QString>

// The user's preferences as QML sees them, persisted in the same JSON file KubeWatch has always used
// ($HOME/.kubewatch/kubewatch.json, seeded from the installed kubewatch.json on first start) and
// under the same keys, so an existing configuration carries over unchanged.
//
// Values are read once at start-up and kept here; every setter writes the file straight back. One
// NOTIFY signal serves all properties: settings change at human speed, and re-evaluating a handful
// of bindings on each change costs nothing.
class AppSettings : public QObject {
    Q_OBJECT

    // Session state, restored on the next start.
    Q_PROPERTY(QString lastContext READ lastContext WRITE setLastContext NOTIFY settingsChanged)
    Q_PROPERTY(QString lastNamespace READ lastNamespace WRITE setLastNamespace NOTIFY settingsChanged)
    Q_PROPERTY(QString lastRoute READ lastRoute WRITE setLastRoute NOTIFY settingsChanged)
    Q_PROPERTY(QString oneLoginUser READ oneLoginUser WRITE setOneLoginUser NOTIFY settingsChanged)

    // UI.
    Q_PROPERTY(int pageSize READ pageSize WRITE setPageSize NOTIFY settingsChanged)
    Q_PROPERTY(int autoRefreshSeconds READ autoRefreshSeconds WRITE setAutoRefreshSeconds NOTIFY settingsChanged)
    Q_PROPERTY(bool liveListUpdates READ liveListUpdates WRITE setLiveListUpdates NOTIFY settingsChanged)
    Q_PROPERTY(bool sideNavCollapsed READ sideNavCollapsed WRITE setSideNavCollapsed NOTIFY settingsChanged)
    Q_PROPERTY(bool logPanelVisible READ logPanelVisible WRITE setLogPanelVisible NOTIFY settingsChanged)
    Q_PROPERTY(int updateCheckPeriod READ updateCheckPeriod WRITE setUpdateCheckPeriod NOTIFY settingsChanged)

    // OneLogin / AWS.
    Q_PROPERTY(QString oneLoginSubDomain READ oneLoginSubDomain WRITE setOneLoginSubDomain NOTIFY settingsChanged)
    Q_PROPERTY(QString oneLoginClientId READ oneLoginClientId WRITE setOneLoginClientId NOTIFY settingsChanged)
    Q_PROPERTY(QString oneLoginClientSecret READ oneLoginClientSecret WRITE setOneLoginClientSecret NOTIFY settingsChanged)
    Q_PROPERTY(int oneLoginDeviceIndex READ oneLoginDeviceIndex WRITE setOneLoginDeviceIndex NOTIFY settingsChanged)
    Q_PROPERTY(QString appIdInt READ appIdInt WRITE setAppIdInt NOTIFY settingsChanged)
    Q_PROPERTY(QString appIdProd READ appIdProd WRITE setAppIdProd NOTIFY settingsChanged)
    Q_PROPERTY(int sessionDurationSeconds READ sessionDurationSeconds WRITE setSessionDurationSeconds NOTIFY settingsChanged)

    Q_PROPERTY(QString configFilePath READ configFilePath CONSTANT)

public:
    explicit AppSettings(QObject *parent = nullptr);

    [[nodiscard]] QString lastContext() const { return m_lastContext; }
    void setLastContext(const QString &value);
    [[nodiscard]] QString lastNamespace() const { return m_lastNamespace; }
    void setLastNamespace(const QString &value);
    [[nodiscard]] QString lastRoute() const { return m_lastRoute; }
    void setLastRoute(const QString &value);
    [[nodiscard]] QString oneLoginUser() const { return m_oneLoginUser; }
    void setOneLoginUser(const QString &value);

    [[nodiscard]] int pageSize() const { return m_pageSize; }
    void setPageSize(int value);
    // 0 disables auto-refresh everywhere.
    [[nodiscard]] int autoRefreshSeconds() const { return m_autoRefreshSeconds; }
    void setAutoRefreshSeconds(int value);
    // Whether list pages re-read themselves on the interval above. Off by default: a table that
    // reloads while it is being read moves rows out from under the pointer. The overview page
    // refreshes regardless - nothing on it is clicked mid-update.
    [[nodiscard]] bool liveListUpdates() const { return m_liveListUpdates; }
    void setLiveListUpdates(bool value);
    [[nodiscard]] bool sideNavCollapsed() const { return m_sideNavCollapsed; }
    void setSideNavCollapsed(bool value);
    [[nodiscard]] bool logPanelVisible() const { return m_logPanelVisible; }
    void setLogPanelVisible(bool value);
    [[nodiscard]] int updateCheckPeriod() const { return m_updateCheckPeriod; }
    void setUpdateCheckPeriod(int value);

    [[nodiscard]] QString oneLoginSubDomain() const { return m_oneLoginSubDomain; }
    void setOneLoginSubDomain(const QString &value);
    [[nodiscard]] QString oneLoginClientId() const { return m_oneLoginClientId; }
    void setOneLoginClientId(const QString &value);
    [[nodiscard]] QString oneLoginClientSecret() const { return m_oneLoginClientSecret; }
    void setOneLoginClientSecret(const QString &value);
    [[nodiscard]] int oneLoginDeviceIndex() const { return m_oneLoginDeviceIndex; }
    void setOneLoginDeviceIndex(int value);
    // OneLogin AWS-connector app ids, per account. Strings in QML because they exceed a 32-bit int
    // in some tenants; stored as numbers in the file, as before.
    [[nodiscard]] QString appIdInt() const { return QString::number(m_appIdInt); }
    void setAppIdInt(const QString &value);
    [[nodiscard]] QString appIdProd() const { return QString::number(m_appIdProd); }
    void setAppIdProd(const QString &value);
    [[nodiscard]] long appIdFor(const QString &accountKey) const { return accountKey == "prod" ? m_appIdProd : m_appIdInt; }
    [[nodiscard]] int sessionDurationSeconds() const { return m_sessionDurationSeconds; }
    void setSessionDurationSeconds(int value);

    [[nodiscard]] static QString configFilePath();

signals:
    void settingsChanged();

private:
    void load();

    QString m_lastContext;
    QString m_lastNamespace;
    QString m_lastRoute;
    QString m_oneLoginUser;
    int m_pageSize = 25;
    int m_autoRefreshSeconds = 30;
    bool m_liveListUpdates = false;
    bool m_sideNavCollapsed = false;
    bool m_logPanelVisible = true;
    int m_updateCheckPeriod = 24 * 3600;
    QString m_oneLoginSubDomain;
    QString m_oneLoginClientId;
    QString m_oneLoginClientSecret;
    int m_oneLoginDeviceIndex = 0;
    long m_appIdInt = 0;
    long m_appIdProd = 0;
    int m_sessionDurationSeconds = 3600;
};
