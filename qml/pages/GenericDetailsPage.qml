import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Details for the kinds without a page of their own - StatefulSets, ConfigMaps, Secrets,
// PersistentVolumeClaims. The metadata every object has, then what the kind holds: a ConfigMap's
// entries, a Secret's keys (values hidden until asked for), and otherwise its spec and status.
Item {
    id: root
    property bool loggedIn: false
    property string resource: ""
    property string name: ""
    property string namespaceName: ""

    property var object: ({})
    property bool loading: false
    property string error: ""
    property string requestTag: ""
    property bool revealSecrets: false

    signal back()
    signal openDetails(string resource, string name, string namespaceName)
    signal openLogs(string resource, string name, string namespaceName)
    signal actionRequested(string action, string resource, string name, string namespaceName, var row)

    readonly property var entry: ResourceCatalog.byResource(root.resource) || ({})
    readonly property var metadata: KubeFormat.get(root.object, "metadata", {})
    readonly property string kind: root.object.kind || (root.entry.title || "").replace(/s$/, "")

    function refresh() {
        if (!root.loggedIn || root.name.length === 0 || root.resource.length === 0) return
        root.requestTag = "generic-details/" + root.resource + "/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag, root.resource, root.namespaceName, root.name)
    }

    function pretty(value) {
        return value === undefined || value === null ? "—" : JSON.stringify(value, null, 2)
    }

    // A Secret's value as text, if it decodes to something printable; otherwise its size.
    function decodeSecret(value) {
        try {
            const text = Qt.atob(value)
            return /^[\x09\x0a\x0d\x20-\x7e -￿]*$/.test(text) ? text : "<binary, " + text.length + " bytes>"
        } catch (e) {
            return "<undecodable>"
        }
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.object = ({})
        root.revealSecrets = false
        if (visible) refresh()
    }
    onResourceChanged: if (visible) refresh()

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId !== root.requestTag) return
            root.loading = false
            root.object = object
        }
        function onRequestFailed(requestId, message) {
            if (requestId !== root.requestTag) return
            root.loading = false
            root.error = message
        }
        function onDeleted(resource, name, ns) {
            if (resource === root.resource && name === root.name && ns === root.namespaceName && root.visible) root.back()
        }
        function onApplied() { if (root.visible) root.refresh() }
        function onRestarted(resource, name, ns) { if (resource === root.resource && root.visible) root.refresh() }
        function onJobStarted(jobName, ns, fromResource, fromName) {
            if (fromResource === root.resource && fromName === root.name && root.visible) root.refresh()
        }
        function onScaled(resource, name, ns) { if (resource === root.resource && root.visible) root.refresh() }
    }

    ScrollView {
        anchors.fill: parent
        anchors.margins: 28
        contentWidth: availableWidth
        clip: true

        Column {
            width: parent.width
            spacing: 20

            Breadcrumb { width: parent.width; leaf: root.name }

            Item {
                width: parent.width
                height: header.implicitHeight

                SectionHeader {
                    id: header
                    anchors.left: parent.left
                    anchors.right: actions.left
                    anchors.rightMargin: 16
                    title: root.name
                    subtitle: root.kind + (root.namespaceName.length > 0 ? " · namespace " + root.namespaceName : "")
                }

                Row {
                    id: actions
                    anchors.right: parent.right
                    anchors.verticalCenter: header.verticalCenter
                    spacing: 8

                    BusyIndicator { running: root.loading; visible: root.loading; width: 28; height: 28 }
                    Button {
                        text: "⟳"
                        flat: true
                        font.pixelSize: 18
                        Material.theme: Material.Dark
                        onClicked: root.refresh()
                    }
                    Button {
                        visible: !!root.entry.restartable
                        text: "Restart"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("restart", root.resource, root.name, root.namespaceName, root.object)
                    }
                    Button {
                        visible: !!root.entry.startable
                        text: root.entry.startLabel || "Run now"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("start", root.resource, root.name, root.namespaceName, root.object)
                    }
                    Button {
                        visible: !!root.entry.scalable
                        text: "Scale…"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("scale", root.resource, root.name, root.namespaceName, root.object)
                    }
                    Button {
                        text: "Edit YAML"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("edit", root.resource, root.name, root.namespaceName, root.object)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", root.resource, root.name, root.namespaceName, root.object)
                    }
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

            Card {
                title: "Metadata"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Name"; value: root.metadata.name || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "Namespace"; value: root.metadata.namespace || "" }
                    DetailField { width: parent.cellWidth; label: "Kind"; value: root.kind }
                    DetailField { width: parent.cellWidth; label: "Created"; value: KubeFormat.formatCreated(root.metadata.creationTimestamp) }
                    DetailField { width: parent.cellWidth; label: "Age"; value: KubeFormat.computeAge(root.metadata.creationTimestamp) }
                    DetailField { width: parent.cellWidth; label: "UID"; value: root.metadata.uid || ""; copyable: true }
                }
                DetailField { width: parent.width; label: "Labels"; value: KubeFormat.joinKeyValues(root.metadata.labels); multiline: true }
                DetailField { width: parent.width; label: "Annotations"; value: KubeFormat.joinKeyValues(root.metadata.annotations); multiline: true }
            }

            // ConfigMap: one block per entry.
            Card {
                title: "Data (" + Object.keys(root.object.data || {}).length + ")"
                visible: root.resource === "configmaps" && root.metadata.name !== undefined

                Repeater {
                    model: Object.keys(root.object.data || {}).sort()
                    DetailField {
                        required property string modelData
                        width: parent.width
                        label: modelData
                        value: root.object.data[modelData]
                        multiline: true
                        monospace: true
                        copyable: true
                    }
                }
                Text {
                    visible: Object.keys(root.object.data || {}).length === 0
                    text: "No entries."
                    color: "#6b7280"
                    font.pixelSize: 12
                }
            }

            // Secret: the keys, and the values only once asked for - a screen share should not
            // leak a password because somebody opened the wrong row.
            Card {
                title: "Data (" + Object.keys(root.object.data || {}).length + ")"
                subtitle: "Type " + (root.object.type || "Opaque")
                visible: root.resource === "secrets" && root.metadata.name !== undefined

                headerContent: Button {
                    text: root.revealSecrets ? "Hide values" : "Reveal values"
                    flat: true
                    Material.theme: Material.Dark
                    onClicked: root.revealSecrets = !root.revealSecrets
                }

                Repeater {
                    model: Object.keys(root.object.data || {}).sort()
                    DetailField {
                        required property string modelData
                        width: parent.width
                        label: modelData
                        value: root.revealSecrets ? root.decodeSecret(root.object.data[modelData])
                                                  : "•••••••• (" + Qt.atob(root.object.data[modelData] || "").length + " bytes)"
                        multiline: root.revealSecrets
                        monospace: root.revealSecrets
                        copyable: root.revealSecrets
                    }
                }
            }

            Card {
                title: "Spec"
                visible: root.object.spec !== undefined

                DetailField { width: parent.width; label: ""; value: root.pretty(root.object.spec); multiline: true; monospace: true }
            }

            Card {
                title: "Status"
                visible: root.object.status !== undefined

                DetailField { width: parent.width; label: ""; value: root.pretty(root.object.status); multiline: true; monospace: true }
            }
        }
    }
}
