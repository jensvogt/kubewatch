import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The one modal message box: a title, a message, and either an OK button or a Cancel/confirm pair.
// Used for confirmations ("Delete pod ...?"), failures from kubectl, and the update notice.
//
//   messageDialog.show("Delete failed", message)                          - information
//   messageDialog.confirm("Delete pod", "Delete \"x\"?", "Delete", fn)    - asks, calls fn on yes
Dialog {
    id: root
    modal: true
    anchors.centerIn: parent
    width: Math.min(560, parent ? parent.width - 80 : 560)
    padding: 28
    topPadding: 24
    bottomPadding: 20
    standardButtons: Dialog.NoButton

    property string heading: ""
    property string message: ""
    property string acceptText: ""
    property bool destructive: false
    property var onAcceptAction: null

    function show(heading, message) {
        root.heading = heading
        root.message = message
        root.acceptText = ""
        root.destructive = false
        root.onAcceptAction = null
        root.open()
    }

    function confirm(heading, message, acceptText, action, destructive) {
        root.heading = heading
        root.message = message
        root.acceptText = acceptText
        root.destructive = destructive === undefined ? true : destructive
        root.onAcceptAction = action
        root.open()
    }

    background: Rectangle {
        radius: 16
        color: "#1b1e25"
        border.color: "#2c313c"
        border.width: 1
    }

    contentItem: Column {
        width: root.availableWidth
        spacing: 18

        Text {
            width: parent.width
            text: root.heading
            color: "white"
            font.pixelSize: 17
            font.bold: true
            wrapMode: Text.WordWrap
        }

        ScrollView {
            width: parent.width
            height: Math.min(messageText.implicitHeight, 360)
            clip: true

            TextArea {
                id: messageText
                text: root.message
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                color: "#c4c9d1"
                font.pixelSize: 13
                background: null
                padding: 0
            }
        }

        Row {
            anchors.right: parent.right
            spacing: 10

            Button {
                visible: root.acceptText.length > 0
                text: "Cancel"
                flat: true
                Material.theme: Material.Dark
                onClicked: root.close()
            }
            Button {
                text: root.acceptText.length > 0 ? root.acceptText : "OK"
                highlighted: true
                Material.theme: Material.Dark
                Material.accent: root.destructive ? "#ff6b6b" : "#4f8cff"
                onClicked: {
                    const action = root.onAcceptAction
                    root.close()
                    if (action) action()
                }
            }
        }
    }
}
