import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// A container's log. Opened for a pod (its containers to choose from) or for a job (its pods, found
// by the job-name label, then their containers). Shows the newest lines; "Previous" shows the
// container instance before its last restart - where the reason for a crash usually is.
Item {
    id: root
    property bool loggedIn: false
    property string resource: "pods"
    property string name: ""
    property string namespaceName: ""

    property var pods: []
    property string logText: ""
    property bool loading: false
    property string error: ""
    property string requestTag: ""
    property bool autoScroll: true

    signal back()

    readonly property var currentPod: root.pods[podCombo.currentIndex] || null
    readonly property var containerNames: root.currentPod
        ? KubeFormat.get(root.currentPod, "spec.initContainers", []).map(c => c.name)
              .concat(KubeFormat.get(root.currentPod, "spec.containers", []).map(c => c.name))
        : []

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "logs/" + root.resource + "/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.error = ""
        root.loading = true
        if (root.resource === "pods")
            kube.fetchObject(root.requestTag + "#pods", "pods", root.namespaceName, root.name)
        else
            kube.fetchItems(root.requestTag + "#pods", "pods", root.namespaceName, "labelSelector=job-name=" + encodeURIComponent(root.name))
    }

    function fetchLog() {
        if (!root.currentPod || containerCombo.currentText.length === 0) return
        root.loading = true
        root.error = ""
        kube.fetchLog(root.requestTag + "#log", root.namespaceName, root.currentPod.metadata.name,
                      containerCombo.currentText, previousToggle.checked, Number(tailCombo.currentText))
    }

    function setPods(list) {
        root.pods = list
        podCombo.currentIndex = list.length > 0 ? 0 : -1
        // The first regular container rather than an init container, which is what you want to
        // read nine times out of ten.
        const initCount = list.length > 0 ? KubeFormat.get(list[0], "spec.initContainers", []).length : 0
        containerCombo.currentIndex = root.containerNames.length > initCount ? initCount : 0
        if (list.length === 0) {
            root.loading = false
            root.logText = ""
            root.error = "No pods found for " + root.resource + "/" + root.name
            return
        }
        root.fetchLog()
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.pods = []
        root.logText = ""
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#pods") root.setPods([object])
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#pods") root.setPods(items)
        }
        function onLogLoaded(requestId, text) {
            if (requestId !== root.requestTag + "#log") return
            root.loading = false
            root.logText = text.length > 0 ? text : "(no log output)"
            if (root.autoScroll) Qt.callLater(function () { logArea.cursorPosition = logArea.length })
        }
        function onRequestFailed(requestId, message) {
            if (requestId.indexOf(root.requestTag) !== 0) return
            root.loading = false
            root.error = message
        }
    }

    Shortcut {
        sequences: [StandardKey.Refresh]
        enabled: root.visible
        onActivated: root.fetchLog()
    }

    Column {
        id: headerColumn
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 28
        spacing: 16

        Breadcrumb { width: parent.width; leaf: "Logs" }

        SectionHeader {
            width: parent.width
            title: "Logs · " + root.name
            subtitle: (root.resource === "pods" ? "Pod" : "Job") + " · namespace " + root.namespaceName
        }

        // A Flow lines its items up by their top edge, so every item here gets the same height and
        // centres its control in it; otherwise the 36 px combos, 48 px switches and buttons, and the
        // labels beside them all sit at different heights.
        Flow {
            id: controlsRow
            width: parent.width
            spacing: 12
            readonly property int rowHeight: 36

            Row {
                height: controlsRow.rowHeight
                spacing: 8
                Text { text: "Pod"; color: "#9aa1ac"; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                ComboBox {
                    id: podCombo
                    anchors.verticalCenter: parent.verticalCenter
                    width: 320
                    height: 36
                    model: root.pods.map(p => p.metadata.name)
                    Material.theme: Material.Dark
                    Material.accent: "#4f8cff"
                    onActivated: {
                        containerCombo.currentIndex = 0
                        root.fetchLog()
                    }
                }
            }
            Row {
                height: controlsRow.rowHeight
                spacing: 8
                Text { text: "Container"; color: "#9aa1ac"; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                ComboBox {
                    id: containerCombo
                    anchors.verticalCenter: parent.verticalCenter
                    width: 240
                    height: 36
                    model: root.containerNames
                    Material.theme: Material.Dark
                    Material.accent: "#4f8cff"
                    onActivated: root.fetchLog()
                }
            }
            Row {
                height: controlsRow.rowHeight
                spacing: 8
                Text { text: "Lines"; color: "#9aa1ac"; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                ComboBox {
                    id: tailCombo
                    anchors.verticalCenter: parent.verticalCenter
                    width: 110
                    height: 36
                    model: ["500", "2000", "10000", "50000"]
                    currentIndex: 1
                    Material.theme: Material.Dark
                    Material.accent: "#4f8cff"
                    onActivated: root.fetchLog()
                }
            }
            Switch {
                height: controlsRow.rowHeight
                id: previousToggle
                text: "Previous instance"
                Material.theme: Material.Dark
                Material.accent: "#4f8cff"
                ToolTip.visible: hovered
                ToolTip.delay: 400
                ToolTip.text: "Logs from the container instance before its last restart"
                onToggled: root.fetchLog()
            }
            Switch {
                height: controlsRow.rowHeight
                id: wrapToggle
                text: "Wrap"
                Material.theme: Material.Dark
                Material.accent: "#4f8cff"
            }
            Switch {
                height: controlsRow.rowHeight
                text: "Follow end"
                checked: root.autoScroll
                Material.theme: Material.Dark
                Material.accent: "#4f8cff"
                onToggled: root.autoScroll = checked
            }
            Button {
                height: controlsRow.rowHeight
                text: "⟳ Refresh"
                flat: true
                Material.theme: Material.Dark
                onClicked: root.fetchLog()
            }
            Button {
                height: controlsRow.rowHeight
                text: "⧉ Copy"
                flat: true
                Material.theme: Material.Dark
                onClicked: {
                    logArea.selectAll()
                    logArea.copy()
                    logArea.deselect()
                }
            }
            BusyIndicator {
                running: root.loading
                visible: root.loading
                width: controlsRow.rowHeight
                height: controlsRow.rowHeight
                padding: 4
            }
        }

        Text {
            width: parent.width
            visible: root.error.length > 0
            text: root.error
            color: "#ff6b6b"
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }
    }

    Rectangle {
        anchors.top: headerColumn.bottom
        anchors.topMargin: 16
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 28
        anchors.rightMargin: 28
        anchors.bottomMargin: 44
        radius: 10
        color: "#0f1115"
        border.color: "#2c313c"

        ScrollView {
            anchors.fill: parent
            anchors.margins: 1
            clip: true

            TextArea {
                id: logArea
                text: root.logText
                readOnly: true
                selectByMouse: true
                selectByKeyboard: true
                wrapMode: wrapToggle.checked ? TextEdit.WrapAnywhere : TextEdit.NoWrap
                font.family: "Consolas"
                font.pixelSize: 12
                color: "#d1d5db"
                textFormat: TextEdit.PlainText
                background: null
                padding: 12
            }
        }
    }
}
