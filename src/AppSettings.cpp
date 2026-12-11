#include <AppSettings.h>

#include <utils/Configuration.h>
#include <utils/Logging.h>

#include <QCoreApplication>
#include <QDir>
#include <QFile>

namespace {
    Configuration &config() { return Configuration::instance(); }

    // Ensures the config file exists: copied from the kubewatch.json installed next to the
    // executable if there is one, otherwise a minimal default.
    QString ensureConfigFile() {
        const QString dir = QDir::homePath() + "/.kubewatch";
        if (!QDir().mkpath(dir)) {
            logError << "Could not create config directory" << dir;
            return {};
        }
        const QString path = dir + "/kubewatch.json";
        if (!QFile::exists(path)) {
            if (const QString installedDefault = QCoreApplication::applicationDirPath() + "/kubewatch.json"; QFile::exists(installedDefault)) {
                QFile::copy(installedDefault, path);
                QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner);
            } else if (QFile file(path); file.open(QIODevice::WriteOnly | QIODevice::Text)) {
                file.write(R"({"ui": {"page-size": 25, "auto-refresh-seconds": 30}})");
                file.close();
            }
        }
        return path;
    }
} // namespace

AppSettings::AppSettings(QObject *parent) : QObject(parent) {
    config().SetFilePath(ensureConfigFile());
    load();
}

QString AppSettings::configFilePath() {
    return QDir::homePath() + "/.kubewatch/kubewatch.json";
}

void AppSettings::load() {
    auto &c = config();
    m_lastContext = c.GetValue<QString>("ui.last-context", QString());
    m_lastNamespace = c.GetValue<QString>("ui.last-namespace", QString());
    m_lastRoute = c.GetValue<QString>("ui.last-route", QString());
    m_oneLoginUser = c.GetValue<QString>("onelogin.user", QString());
    m_pageSize = qBound(1, c.GetValue<int>("ui.page-size", 25), 1000);
    m_autoRefreshSeconds = qMax(0, c.GetValue<int>("ui.auto-refresh-seconds", 30));
    m_liveListUpdates = c.GetValue<bool>("ui.live-list-updates", false);
    m_sideNavCollapsed = c.GetValue<bool>("ui.side-nav-collapsed", false);
    m_logPanelVisible = c.GetValue<bool>("ui.log-panel-visible", true);
    m_updateCheckPeriod = c.GetValue<int>("general.update-check-period", 24 * 3600);
    m_oneLoginSubDomain = c.GetValue<QString>("onelogin.subDomain", QString());
    m_oneLoginClientId = c.GetValue<QString>("onelogin.clientId", QString());
    m_oneLoginClientSecret = c.GetValue<QString>("onelogin.clientSecret", QString());
    m_oneLoginDeviceIndex = c.GetValue<int>("onelogin.deviceId", 0);
    m_appIdInt = c.GetValue<long>("onelogin.app-id.int", 0L);
    m_appIdProd = c.GetValue<long>("onelogin.app-id.prod", 0L);
    m_sessionDurationSeconds = c.GetValue<int>("aws.session-duration-seconds", 3600);
}

// One setter shape for all of them: unchanged values are not written, changed ones go straight to
// the file under their historical key.
#define KW_SETTER(Name, Type, member, key)              \
    void AppSettings::Name(Type value) {                \
        if (member == value) return;                    \
        member = value;                                 \
        config().SetValue(key, member);                 \
        emit settingsChanged();                         \
    }

KW_SETTER(setLastContext, const QString &, m_lastContext, "ui.last-context")
KW_SETTER(setLastNamespace, const QString &, m_lastNamespace, "ui.last-namespace")
KW_SETTER(setLastRoute, const QString &, m_lastRoute, "ui.last-route")
KW_SETTER(setOneLoginUser, const QString &, m_oneLoginUser, "onelogin.user")
KW_SETTER(setLiveListUpdates, bool, m_liveListUpdates, "ui.live-list-updates")
KW_SETTER(setSideNavCollapsed, bool, m_sideNavCollapsed, "ui.side-nav-collapsed")
KW_SETTER(setLogPanelVisible, bool, m_logPanelVisible, "ui.log-panel-visible")
KW_SETTER(setOneLoginSubDomain, const QString &, m_oneLoginSubDomain, "onelogin.subDomain")
KW_SETTER(setOneLoginClientId, const QString &, m_oneLoginClientId, "onelogin.clientId")
KW_SETTER(setOneLoginClientSecret, const QString &, m_oneLoginClientSecret, "onelogin.clientSecret")

#undef KW_SETTER

void AppSettings::setPageSize(const int value) {
    const int clamped = qBound(1, value, 1000);
    if (m_pageSize == clamped) return;
    m_pageSize = clamped;
    config().SetValue("ui.page-size", m_pageSize);
    emit settingsChanged();
}

void AppSettings::setAutoRefreshSeconds(const int value) {
    const int clamped = qMax(0, value);
    if (m_autoRefreshSeconds == clamped) return;
    m_autoRefreshSeconds = clamped;
    config().SetValue("ui.auto-refresh-seconds", m_autoRefreshSeconds);
    emit settingsChanged();
}

void AppSettings::setUpdateCheckPeriod(const int value) {
    const int clamped = qMax(0, value);
    if (m_updateCheckPeriod == clamped) return;
    m_updateCheckPeriod = clamped;
    config().SetValue("general.update-check-period", m_updateCheckPeriod);
    emit settingsChanged();
}

void AppSettings::setOneLoginDeviceIndex(const int value) {
    const int clamped = qMax(0, value);
    if (m_oneLoginDeviceIndex == clamped) return;
    m_oneLoginDeviceIndex = clamped;
    config().SetValue("onelogin.deviceId", m_oneLoginDeviceIndex);
    emit settingsChanged();
}

void AppSettings::setAppIdInt(const QString &value) {
    bool ok = false;
    const long id = value.trimmed().toLong(&ok);
    if (!ok || id == m_appIdInt) return;
    m_appIdInt = id;
    config().SetValue("onelogin.app-id.int", m_appIdInt);
    emit settingsChanged();
}

void AppSettings::setAppIdProd(const QString &value) {
    bool ok = false;
    const long id = value.trimmed().toLong(&ok);
    if (!ok || id == m_appIdProd) return;
    m_appIdProd = id;
    config().SetValue("onelogin.app-id.prod", m_appIdProd);
    emit settingsChanged();
}

void AppSettings::setSessionDurationSeconds(const int value) {
    // STS accepts 15 minutes to 12 hours; the role's own maximum may be lower.
    const int clamped = qBound(900, value, 43200);
    if (m_sessionDurationSeconds == clamped) return;
    m_sessionDurationSeconds = clamped;
    config().SetValue("aws.session-duration-seconds", m_sessionDurationSeconds);
    emit settingsChanged();
}
