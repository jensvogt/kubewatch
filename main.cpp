#include <QCommandLineParser>
#include <QGuiApplication>
#include <QIcon>
#include <QPalette>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>

#include <AppSettings.h>
#include <Version.h>
#include <kubectl/KubeClient.h>
#include <utils/Logging.h>
#include <utils/UpdateChecker.h>

#ifndef BUILD_DATE
#define BUILD_DATE "unknown"
#endif

int main(int argc, char *argv[]) {
    const QGuiApplication app(argc, argv);
    QGuiApplication::setOrganizationName("jensvogt");
    QGuiApplication::setApplicationName("KubeWatch");
    QGuiApplication::setApplicationVersion(QStringLiteral(APP_VERSION));
    QGuiApplication::setWindowIcon(QIcon(QStringLiteral(":/KubeWatch/resources/common/kubewatch.png")));
    // Ties a running window to dist/etc/kubewatch.desktop on Linux, which is where the launcher
    // icon and name come from. Ignored on Windows and macOS.
    QGuiApplication::setDesktopFileName(QStringLiteral("kubewatch"));

    // The title bar on Wayland: Qt's own client-side decorations paint themselves from the
    // application palette, which unset is the light default - a white frame round a dark window.
    // The same colours as Main.qml, so the frame reads as part of it.
    QPalette palette = QGuiApplication::palette();
    palette.setColor(QPalette::Window, QColor(0x14, 0x16, 0x1b));
    palette.setColor(QPalette::WindowText, QColor(0xe6, 0xe8, 0xec));
    palette.setColor(QPalette::Disabled, QPalette::WindowText, QColor(0x8a, 0x8f, 0x98));
    QGuiApplication::setPalette(palette);

    QCommandLineParser parser;
    parser.setApplicationDescription("KubeWatch - a desktop client for browsing and managing Kubernetes clusters");
    parser.addHelpOption();
    parser.addVersionOption();
    parser.process(app);

    // Everything logged from here on - including from the worker threads - also goes to the log
    // panel at the bottom of the window.
    qInstallMessageHandler(myCustomMessageHandler);
    LogSignaler::instance().SetLevel(LogLevelToValue(DEBUG));

    QQuickStyle::setStyle("Material");

    AppSettings appSettings;
    KubeClient kubeClient(&appSettings);
    UpdateChecker updateChecker;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("kube", &kubeClient);
    engine.rootContext()->setContextProperty("appSettings", &appSettings);
    engine.rootContext()->setContextProperty("updateChecker", &updateChecker);
    engine.rootContext()->setContextProperty("logSignaler", &LogSignaler::instance());
    engine.rootContext()->setContextProperty("appVersion", QGuiApplication::applicationVersion());
    engine.rootContext()->setContextProperty("qtVersion", QStringLiteral(QT_VERSION_STR));
    engine.rootContext()->setContextProperty("buildDate", QStringLiteral(BUILD_DATE));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QGuiApplication::exit(-1); }, Qt::QueuedConnection);

    engine.load(QUrl(QStringLiteral("qrc:/KubeWatch/qml/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return -1;

    // Open on the primary screen, centred, rather than wherever the platform puts a new window.
    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first())) {
        QScreen *primaryScreen = QGuiApplication::primaryScreen();
        window->setScreen(primaryScreen);
        const QRect screenGeometry = primaryScreen->availableGeometry();
        window->resize(qMin(window->width(), screenGeometry.width()), qMin(window->height(), screenGeometry.height()));
        window->setPosition(screenGeometry.x() + (screenGeometry.width() - window->width()) / 2,
                            screenGeometry.y() + (screenGeometry.height() - window->height()) / 2);
    }

    kubeClient.loadContexts();

    return QGuiApplication::exec();
}
