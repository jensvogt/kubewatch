//
// Created by vogje01 on 2/7/26.
//

#pragma once

// C++ include
#include <cstdio>
#include <map>

// Qt includes
#include <QList>
#include <QString>

// Awsmock includes
#include <utils/DateTimeUtils.h>
#include <utils/EventBus.h>

#ifdef ERROR
#undef ERROR
#endif

#ifdef DEBUG
#undef DEBUG
#endif

enum LogLevel {
    ERROR,
    WARN,
    INFO,
    DEBUG,
    NONE
};

static std::map<LogLevel, int> logLevelValue{
    {ERROR, 5000},
    {WARN, 4000},
    {INFO, 3000},
    {DEBUG, 2000},
    {NONE, 0},
};

static std::map<LogLevel, QString> logLevelNames{
    {ERROR, "error"},
    {WARN, "warn"},
    {INFO, "info"},
    {DEBUG, "debug"}
};

[[maybe_unused]] static QString LogLevelToString(const LogLevel &logLevel) {
    return logLevelNames[logLevel];
}

[[maybe_unused]] static LogLevel LogLevelFromString(const QString &logLevel) {
    for (auto &[fst, snd]: logLevelNames) {
        if (snd == logLevel) {
            return fst;
        }
    }
    return NONE;
}

[[maybe_unused]] static int LogLevelToValue(const LogLevel &logLevel) {
    return logLevelValue[logLevel];
}

[[maybe_unused]] static LogLevel LogLevelFromValue(const int &logLevel) {
    for (auto &[fst, snd]: logLevelValue) {
        if (snd == logLevel) {
            return fst;
        }
    }
    return NONE;
}

static QStringList GetLogLevelNames() {
    QStringList logLevels;
    for (auto &snd: logLevelNames | std::views::values) {
        logLevels << snd;
    }
    return logLevels;
}

class LogSignaler : public QObject {
    Q_OBJECT
signals:
    void newLog(const QString &msg);

public:
    static LogSignaler &instance() {
        static LogSignaler s;
        return s;
    }

    [[nodiscard]] int GetLevel() const {
        return _level;
    }

    void SetLevel(const int level) {
        _level = level;
    }

private:
    int _level = 3000;

    LogSignaler() = default; // Private constructor
};

inline QString ToStrLogLevel(const QtMsgType &logLevel) {
    switch (logLevel) {
        case QtDebugMsg:
            return "debug";
        case QtInfoMsg:
            return "info";
        case QtWarningMsg:
            return "warn";
        case QtCriticalMsg:
            return "error";
        case QtFatalMsg:
            return "fatal";
    }
    return "none";
}

inline int ToValueLogLevel(const QtMsgType &logLevel) {
    switch (logLevel) {
        case QtDebugMsg:
            return 2000;
        case QtInfoMsg:
            return 3000;
        case QtWarningMsg:
            return 4000;
        case QtCriticalMsg:
        case QtFatalMsg:
            return 5000;
    }
    return 0;
}

inline void myCustomMessageHandler(QtMsgType type, const QMessageLogContext &context, const QString &msg) {
    // Skip Qt's own internal diagnostic noise (network/TLS/QPA/SVG/etc. all log under a
    // "qt.*" category by convention) -- not interesting, only our own app messages are.
    if (context.category && QString(context.category).startsWith("qt.")) {
        return;
    }

    // Format the string with a timestamp
    const QString timestamp = DateTimeUtils::GetLogDateTimeFormat(QDateTime::currentDateTime());

    QString finalMsg;
    if (context.file) {
        // Remove prefix from filename
        // Either separator: on Windows, sources come with backslashes but headers often with
        // forward slashes, depending on how the build tool passed the path.
        const char *lastSlash = strrchr(context.file, '/');
        if (const char *lastBackslash = strrchr(context.file, '\\'); lastBackslash && (!lastSlash || lastBackslash > lastSlash)) {
            lastSlash = lastBackslash;
        }
        const QString fileStr = lastSlash ? lastSlash + 1 : context.file;
        finalMsg = QString("%1 [%2] [%3:%4] %5").arg(timestamp).arg(ToStrLogLevel(type)).arg(fileStr).arg(context.line).arg(msg);
    } else {
        finalMsg = QString("%1 [%2] %3").arg(timestamp).arg(ToStrLogLevel(type)).arg(msg);
    }

    // Emit the signal via our Singleton
    // Also to stderr, so a terminal (or a redirected launch) sees QML and startup errors that
    // happen before the log panel exists.
    fprintf(stderr, "%s\n", qPrintable(finalMsg));
    fflush(stderr);

    if (ToValueLogLevel(type) >= LogSignaler::instance().GetLevel()) {
        emit LogSignaler::instance().newLog(finalMsg);
    }
}

#define logError qCritical()
#define logWarning qWarning()
#define logInfo qInfo()
#define logDebug qDebug()
#define logTrace qDebug()
