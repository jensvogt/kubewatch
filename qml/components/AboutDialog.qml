import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The box behind the mark in the side navigation: what this is, which build, and the session.
Dialog {
    id: root

    modal: true
    anchors.centerIn: parent
    width: 460
    padding: 28
    topPadding: 24
    bottomPadding: 24
    standardButtons: Dialog.NoButton

    signal checkForUpdatesRequested()

    background: Rectangle {
        radius: 16
        color: "#1b1e25"
        border.color: "#2c313c"
        border.width: 1
    }

    contentItem: Column {
        width: root.availableWidth
        spacing: 20

        Row {
            spacing: 14

            Image {
                source: "qrc:/KubeWatch/resources/common/kubewatch.png"
                width: 44
                height: 44
                sourceSize.width: 88
                sourceSize.height: 88
                fillMode: Image.PreserveAspectFit
                anchors.verticalCenter: parent.verticalCenter
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text { text: "KubeWatch"; color: "white"; font.pixelSize: 20; font.bold: true }
                Text {
                    text: "Version " + appVersion + " · built " + buildDate
                    color: "#9aa1ac"
                    font.pixelSize: 12
                }
            }
        }

        Text {
            width: parent.width
            text: "A native desktop client for browsing and managing Kubernetes clusters - workloads, services, "
                  + "configuration, nodes and events - with OneLogin sign-in for EKS clusters."
            color: "#c4c9d1"
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        Rectangle {
            width: parent.width
            height: sessionColumn.implicitHeight + 24
            radius: 10
            color: "#20242e"
            border.color: "#2c313c"
            border.width: 1

            Column {
                id: sessionColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 6

                Text { text: "This session"; color: "#9aa1ac"; font.pixelSize: 11 }

                Grid {
                    width: parent.width
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 4

                    Text { text: "Context"; color: "#6b7280"; font.pixelSize: 11; width: 90 }
                    Text { text: kube.currentContext || "—"; color: "#c4c9d1"; font.pixelSize: 11; elide: Text.ElideMiddle; width: sessionColumn.width - 102 }

                    Text { text: "Account"; color: "#6b7280"; font.pixelSize: 11; width: 90 }
                    Text {
                        text: kube.accountKey + (kube.sessionValid ? " · valid until " + kube.sessionExpiresText : " · not signed in")
                        color: "#c4c9d1"; font.pixelSize: 11; elide: Text.ElideRight; width: sessionColumn.width - 102
                    }

                    Text { text: "Kubeconfig"; color: "#6b7280"; font.pixelSize: 11; width: 90 }
                    Text { text: kube.kubeconfig; color: "#c4c9d1"; font.pixelSize: 11; elide: Text.ElideMiddle; width: sessionColumn.width - 102 }

                    Text { text: "Config"; color: "#6b7280"; font.pixelSize: 11; width: 90 }
                    Text { text: appSettings.configFilePath; color: "#c4c9d1"; font.pixelSize: 11; elide: Text.ElideMiddle; width: sessionColumn.width - 102 }

                    Text { text: "Qt"; color: "#6b7280"; font.pixelSize: 11; width: 90 }
                    Text { text: qtVersion; color: "#c4c9d1"; font.pixelSize: 11; width: sessionColumn.width - 102 }
                }
            }
        }

        Row {
            anchors.right: parent.right
            spacing: 10
            Button {
                text: "Documentation"
                flat: true
                Material.theme: Material.Dark
                onClicked: Qt.openUrlExternally("https://jensvogt.github.io/kubewatch/")
            }
            Button {
                text: "Check for updates"
                flat: true
                Material.theme: Material.Dark
                onClicked: root.checkForUpdatesRequested()
            }
            Button {
                text: "Close"
                highlighted: true
                Material.theme: Material.Dark
                Material.accent: "#4f8cff"
                onClicked: root.close()
            }
        }
    }
}
