import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// Asks for a new replica count and runs `kubectl scale`.
Dialog {
    id: root
    modal: true
    anchors.centerIn: parent
    width: 380
    padding: 28
    topPadding: 24
    bottomPadding: 20
    standardButtons: Dialog.NoButton

    property string resource: ""
    property string name: ""
    property string namespaceName: ""

    function ask(resource, name, namespaceName, currentReplicas) {
        root.resource = resource
        root.name = name
        root.namespaceName = namespaceName
        replicasField.value = currentReplicas >= 0 ? currentReplicas : 1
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

        Column {
            width: parent.width
            spacing: 4
            Text { text: "Scale " + root.resource; color: "white"; font.pixelSize: 17; font.bold: true }
            Text {
                width: parent.width
                text: (root.namespaceName.length > 0 ? root.namespaceName + "/" : "") + root.name
                color: "#9aa1ac"
                font.pixelSize: 12
                elide: Text.ElideMiddle
            }
        }

        Row {
            spacing: 12
            Text { text: "Replicas"; color: "#c4c9d1"; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
            SpinBox {
                id: replicasField
                from: 0
                to: 1000
                editable: true
                Material.theme: Material.Dark
                Material.accent: "#4f8cff"
            }
        }

        Row {
            anchors.right: parent.right
            spacing: 10
            Button {
                text: "Cancel"
                flat: true
                Material.theme: Material.Dark
                onClicked: root.close()
            }
            Button {
                text: "Scale"
                highlighted: true
                Material.theme: Material.Dark
                Material.accent: "#4f8cff"
                onClicked: {
                    kube.scaleResource(root.resource, root.name, root.namespaceName, replicasField.value)
                    root.close()
                }
            }
        }
    }
}
