#pragma once

#include <QDateTime>
#include <QString>

// Temporary AWS credentials obtained via AssumeRoleWithSAML.
struct AwsSessionCredentials {
    QString accessKeyId;
    QString secretAccessKey;
    QString sessionToken;
    QDateTime expiresAt;

    [[nodiscard]] bool isValid() const {
        return !accessKeyId.isEmpty() && QDateTime::currentDateTimeUtc() < expiresAt;
    }
};

// The OneLogin tenant settings a login needs. Read from the configuration on the GUI thread and
// handed over by value, because the login itself runs on a worker thread.
struct OneLoginConfig {
    QString subDomain;
    QString clientId;
    QString clientSecret;
    // Index into the MFA devices the SAML assertion offers (0 = first device), not OneLogin's own
    // opaque device_id value.
    int deviceIndex = 0;
    int sessionDurationSeconds = 3600;
};

// What the first half of a login leaves for the second: the MFA challenge OneLogin answered with.
struct OneLoginChallenge {
    QString baseUrl;
    QString accessToken;
    QString stateToken;
    long appId = 0;
    int deviceId = 0;
    int sessionDurationSeconds = 3600;

    [[nodiscard]] bool isValid() const { return !stateToken.isEmpty(); }
};

// A OneLogin SAML login is split in two around the MFA prompt, because TOTP codes are only valid for
// ~30s and asking for one before the challenge has actually arrived risks it expiring during the
// preceding network round-trips.
//
// Both functions block (network and the `aws` CLI) and are only called from worker threads.

// Steps 1-2: OAuth token, then the SAML assertion request, which this tenant always answers with an
// MFA challenge. On failure returns an invalid challenge and sets *error.
OneLoginChallenge StartOneLogin(const QString &username, const QString &password, long appId, const OneLoginConfig &config,
                                QString *error);

// Step 3 and the exchange: verifies the authenticator token, then trades the SAML assertion for AWS
// session credentials via `aws sts assume-role-with-saml`. On failure returns invalid credentials
// and sets *error.
AwsSessionCredentials FinishOneLogin(const OneLoginChallenge &challenge, const QString &otpToken, QString *error);
