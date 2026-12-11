import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// Edits an object's YAML in place: `kubectl get -o yaml` fills the editor, Save sends it back
// through `kubectl apply -f -`. The dialog stays open on a failed apply, with kubectl's message,
// so nothing typed is lost.
Dialog {
    id: root
    modal: true
    closePolicy: Popup.CloseOnEscape
    anchors.centerIn: parent
    width: Math.min(1000, parent ? parent.width - 80 : 1000)
    height: Math.min(860, parent ? parent.height - 80 : 860)
    padding: 24
    standardButtons: Dialog.NoButton

    property string resource: ""
    property string name: ""
    property string namespaceName: ""
    property bool loading: false
    property bool saving: false
    property string error: ""

    signal saved()

    function edit(resource, name, namespaceName) {
        root.resource = resource
        root.name = name
        root.namespaceName = namespaceName
        root.error = ""
        root.saving = false
        root.loading = true
        editor.text = ""
        root.open()
        kube.fetchYaml(resource, name, namespaceName)
    }

    Connections {
        target: kube
        enabled: root.visible
        function onYamlLoaded(resource, name, ns, yaml) {
            if (resource !== root.resource || name !== root.name || ns !== root.namespaceName) return
            root.loading = false
            editor.text = yaml
            editor.cursorPosition = 0
        }
        function onApplied() {
            if (!root.saving) return
            root.saving = false
            root.saved()
            root.close()
        }
        function onActionFailed(title, message) {
            root.loading = false
            root.saving = false
            root.error = title + ": " + message
        }
    }

    background: Rectangle {
        radius: 16
        color: "#1b1e25"
        border.color: "#2c313c"
        border.width: 1
    }

    contentItem: Item {
        Column {
            id: header
            width: parent.width
            spacing: 4
            Text {
                text: "Edit " + root.resource + "/" + root.name
                color: "white"
                font.pixelSize: 17
                font.bold: true
            }
            Text {
                text: (root.namespaceName.length > 0 ? "Namespace " + root.namespaceName + " · " : "")
                      + "saved with kubectl apply"
                color: "#6b7280"
                font.pixelSize: 11
            }
        }

        Rectangle {
            anchors.top: header.bottom
            anchors.topMargin: 14
            anchors.bottom: footer.top
            anchors.bottomMargin: 14
            width: parent.width
            radius: 10
            color: "#14161b"
            border.color: "#2c313c"

            ScrollView {
                anchors.fill: parent
                anchors.margins: 1
                clip: true

                TextArea {
                    id: editor
                    font.family: "Consolas"
                    font.pixelSize: 12
                    color: "#e5e7eb"
                    selectByMouse: true
                    wrapMode: TextEdit.NoWrap
                    readOnly: root.loading || root.saving
                    background: null
                    padding: 12
                    tabStopDistance: 16
                }
            }

            BusyIndicator {
                anchors.centerIn: parent
                running: root.loading
                visible: root.loading
            }
        }

        Column {
            id: footer
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: 10

            Text {
                width: parent.width
                visible: root.error.length > 0
                text: root.error
                color: "#ff6b6b"
                font.pixelSize: 12
                wrapMode: Text.WordWrap
                maximumLineCount: 6
                elide: Text.ElideRight
            }

            Row {
                anchors.right: parent.right
                spacing: 10
                BusyIndicator {
                    running: root.saving
                    visible: root.saving
                    width: 32
                    height: 32
                }
                Button {
                    text: "Cancel"
                    flat: true
                    Material.theme: Material.Dark
                    onClicked: root.close()
                }
                Button {
                    text: "Save"
                    highlighted: true
                    enabled: !root.loading && !root.saving && editor.text.length > 0
                    Material.theme: Material.Dark
                    Material.accent: "#4f8cff"
                    onClicked: {
                        root.error = ""
                        root.saving = true
                        kube.applyYaml(editor.text)
                    }
                }
            }
        }
    }
}
