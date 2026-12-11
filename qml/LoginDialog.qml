import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "components"

// OneLogin sign-in, in two steps: context, username and password first; then the authenticator code,
// asked for only once OneLogin has actually sent its MFA challenge (TOTP codes expire in ~30s, so
// asking up front risks a stale one).
//
// Two modes. "login" picks the context too, and is what the window opens with and what switching
// to a context without a session leads to; closing it before the first successful login quits, as
// KubeWatch always has. "relogin" is shown when the session behind the current context expires: the
// context is fixed, only the credentials are asked for again.
Dialog {
    id: root
    modal: true
    closePolicy: Popup.CloseOnEscape
    anchors.centerIn: parent
    width: 440
    padding: 28
    topPadding: 24
    bottomPadding: 24
    standardButtons: Dialog.NoButton

    property string mode: "login"       // "login" | "relogin"
    property int step: 0                // 0 = credentials, 1 = authenticator code
    property bool working: false
    property string preselectedContext: ""
    // Set once any login has succeeded; until then, closing the dialog quits the application.
    property bool signedIn: false

    // The context the login is for, once it has started.
    readonly property string loginContext: root.mode === "relogin" ? kube.currentContext : contextCombo.currentText

    signal loggedIn(string accountKey, string context, string expiresText)

    function openLogin(context) {
        root.mode = "login"
        root.preselectedContext = context !== undefined ? context : kube.currentContext
        root.open()
    }

    function openRelogin() {
        root.mode = "relogin"
        root.open()
    }

    onRejected: {
        kube.cancelLogin()
        if (!root.signedIn) Qt.quit()
    }

    onOpened: {
        root.step = 0
        root.working = false
        errorText.text = ""
        otpField.text = ""
        passwordField.text = ""
        usernameField.text = appSettings.oneLoginUser
        const index = kube.contexts.indexOf(root.preselectedContext)
        contextCombo.currentIndex = index >= 0 ? index : Math.max(0, kube.contexts.indexOf(kube.currentContext))
        if (usernameField.text.length > 0) passwordField.forceActiveFocus()
        else usernameField.forceActiveFocus()
    }

    onClosed: {
        passwordField.text = ""
        otpField.text = ""
    }

    function submitCredentials() {
        if (root.working) return
        errorText.text = ""
        root.working = true
        kube.beginLogin(root.loginContext, usernameField.text.trim(), passwordField.text)
    }

    function submitOtp() {
        if (root.working || otpField.text.trim().length === 0) return
        errorText.text = ""
        root.working = true
        kube.submitOtp(otpField.text.trim())
    }

    Connections {
        target: kube
        enabled: root.visible
        function onOtpRequired() {
            root.working = false
            root.step = 1
            otpField.text = ""
            otpField.forceActiveFocus()
        }
        function onLoginSucceeded(accountKey, context, expiresText) {
            root.working = false
            root.signedIn = true
            root.loggedIn(accountKey, context, expiresText)
            root.close()
        }
        function onLoginFailed(message) {
            root.working = false
            root.step = 0
            errorText.text = message
            passwordField.forceActiveFocus()
        }
    }

    background: Rectangle {
        radius: 16
        color: "#1b1e25"
        border.color: "#2c313c"
        border.width: 1
    }

    contentItem: Column {
        width: root.availableWidth
        spacing: 20

        Column {
            width: parent.width
            spacing: 4

            Row {
                spacing: 10
                Image {
                    source: "qrc:/KubeWatch/resources/common/kubewatch.png"
                    width: 34
                    height: 34
                    sourceSize.width: 68
                    sourceSize.height: 68
                    fillMode: Image.PreserveAspectFit
                }
                Text {
                    text: root.mode === "relogin" ? "Session expired" : "Sign in with OneLogin"
                    color: "white"
                    font.pixelSize: 18
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Text {
                width: parent.width
                text: root.step === 1
                      ? "Enter the code from your authenticator app."
                      : root.mode === "relogin"
                        ? "Your AWS session for account \"" + kube.accountKey + "\" has expired. Sign in again to continue."
                        : "Choose a cluster context and sign in to its AWS account."
                color: "#9aa1ac"
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
        }

        Item {
            width: parent.width
            height: root.step === 0 ? credentialsStep.implicitHeight : otpStep.implicitHeight

            Column {
                id: credentialsStep
                width: parent.width
                spacing: 16
                visible: root.step === 0

                Column {
                    width: parent.width
                    spacing: 6
                    visible: root.mode === "login"
                    Text { text: "Context"; color: "#9aa1ac"; font.pixelSize: 12 }
                    ComboBox {
                        id: contextCombo
                        width: parent.width
                        model: kube.contexts
                        enabled: !root.working
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                    }
                    Text {
                        width: parent.width
                        text: contextCombo.currentText.length > 0
                              ? "Account: " + kube.accountKeyFor(contextCombo.currentText)
                                + (kube.hasValidSession(contextCombo.currentText) ? " · already signed in" : "")
                              : (kube.contexts.length === 0 ? "No contexts found in " + kube.kubeconfig : "")
                        color: "#6b7280"
                        font.pixelSize: 11
                        elide: Text.ElideMiddle
                    }
                }

                Column {
                    width: parent.width
                    spacing: 6
                    Text { text: "Username or email"; color: "#9aa1ac"; font.pixelSize: 12 }
                    TextField {
                        id: usernameField
                        width: parent.width
                        enabled: !root.working
                        Material.accent: "#4f8cff"
                        selectByMouse: true
                        KeyNavigation.tab: passwordField
                    }
                }
                Column {
                    width: parent.width
                    spacing: 6
                    Text { text: "Password"; color: "#9aa1ac"; font.pixelSize: 12 }
                    TextField {
                        id: passwordField
                        width: parent.width
                        placeholderText: "••••••••"
                        echoMode: TextInput.Password
                        enabled: !root.working
                        Material.accent: "#4f8cff"
                        selectByMouse: true
                        Keys.onReturnPressed: root.submitCredentials()
                        Keys.onEnterPressed: root.submitCredentials()
                    }
                }
            }

            Column {
                id: otpStep
                width: parent.width
                spacing: 6
                visible: root.step === 1

                Text { text: "Authenticator code"; color: "#9aa1ac"; font.pixelSize: 12 }
                TextField {
                    id: otpField
                    width: parent.width
                    placeholderText: "123456"
                    inputMethodHints: Qt.ImhDigitsOnly
                    enabled: !root.working
                    font.pixelSize: 18
                    font.letterSpacing: 4
                    Material.accent: "#4f8cff"
                    Keys.onReturnPressed: root.submitOtp()
                    Keys.onEnterPressed: root.submitOtp()
                }
            }
        }

        Text {
            id: errorText
            width: parent.width
            color: "#ff6b6b"
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            visible: text.length > 0
        }

        Row {
            anchors.right: parent.right
            spacing: 10

            BusyIndicator {
                running: root.working
                visible: root.working
                width: 32
                height: 32
                anchors.verticalCenter: parent.verticalCenter
            }
            Button {
                text: root.signedIn ? "Cancel" : "Quit"
                flat: true
                Material.theme: Material.Dark
                onClicked: root.reject()
            }
            Button {
                text: root.step === 0 ? "Sign in" : "Verify"
                highlighted: true
                enabled: !root.working && (root.step === 0
                         ? usernameField.text.trim().length > 0 && passwordField.text.length > 0 && root.loginContext.length > 0
                         : otpField.text.trim().length > 0)
                Material.theme: Material.Dark
                Material.accent: "#4f8cff"
                onClicked: root.step === 0 ? root.submitCredentials() : root.submitOtp()
            }
        }
    }
}
