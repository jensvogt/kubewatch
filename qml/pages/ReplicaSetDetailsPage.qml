import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one replica set: its metadata and owner, selector and images, pod counts, the
// pods it selects, the services that route to those pods, and its events.
//
// The replica set is read first; its pods (by its matchLabels selector), the namespace's services
// and its events go out once it is in, since the selector comes from the replica set itself.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var replicaSet: ({})
    property var pods: []
    property var services: []
    property var events: []
    property bool loading: false
    property string error: ""
    // Tags this page's requests, so replies for an object the page has since moved away from (or
    // another page's requests) are ignored.
    property string requestTag: ""

    signal back()
    signal openDetails(string resource, string name, string namespaceName)
    signal openLogs(string resource, string name, string namespaceName)
    signal actionRequested(string action, string resource, string name, string namespaceName, var row)

    readonly property var metadata: KubeFormat.get(root.replicaSet, "metadata", {})
    readonly property var spec: KubeFormat.get(root.replicaSet, "spec", {})
    readonly property var status: KubeFormat.get(root.replicaSet, "status", {})
    readonly property var podTemplateLabels: KubeFormat.get(root.replicaSet, "spec.template.metadata.labels", {})
    readonly property var images: KubeFormat.get(root.replicaSet, "spec.template.spec.containers", []).map(c => c.image)
    readonly property var ownerRef: KubeFormat.get(root.replicaSet, "metadata.ownerReferences", [])[0] || null
    readonly property string ownerResource: root.ownerRef ? root.ownerRef.kind.toLowerCase() + "s" : ""

    readonly property int desiredReplicas: root.spec.replicas !== undefined ? root.spec.replicas : 1
    readonly property int readyReplicas: root.status.readyReplicas || 0

    // A service selects a pod when every key/value pair in its selector is present in the pod's
    // labels - true here of the replica set's own pod template labels, since every pod it creates
    // carries them.
    function selectorMatchesLabels(selector, labels) {
        const keys = Object.keys(selector || {})
        if (keys.length === 0) return false
        return keys.every(k => String((labels || {})[k]) === String(selector[k]))
    }

    function formatServicePorts(ports) {
        return (ports || []).map(p => (p.port || 0) + "/" + (p.protocol || "")).join(", ")
    }

    readonly property var matchingServices: root.services.filter(
        s => root.selectorMatchesLabels(KubeFormat.get(s, "spec.selector", {}), root.podTemplateLabels))

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "replicaset-details/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#replicaset", "replicasets", root.namespaceName, root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.replicaSet = ({})
        root.pods = []
        root.services = []
        root.events = []
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#replicaset") {
                root.loading = false
                root.replicaSet = object
                const selector = KubeFormat.selectorString(KubeFormat.get(object, "spec.selector.matchLabels", {}))
                if (selector.length > 0)
                    kube.fetchItems(root.requestTag + "#pods", "pods", root.namespaceName,
                                    "labelSelector=" + encodeURIComponent(selector))
                else root.pods = []
                kube.fetchItems(root.requestTag + "#services", "services", root.namespaceName, "")
                kube.fetchItems(root.requestTag + "#events", "events", root.namespaceName,
                                "fieldSelector=involvedObject.name=" + root.name + ",involvedObject.kind=ReplicaSet")
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#pods") root.pods = items
            else if (requestId === root.requestTag + "#services") root.services = items
            else if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#replicaset") {
                root.loading = false
                root.error = message
            }
            // Missing pods, services or events are not worth an error on the page: the sections
            // just stay empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "replicasets" && name === root.name && ns === root.namespaceName && root.visible) root.back()
        }
        function onApplied() { if (root.visible) root.refresh() }
        function onScaled(resource, name, ns, replicas) {
            if (resource === "replicasets" && name === root.name && ns === root.namespaceName && root.visible) root.refresh()
        }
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
                    subtitle: "ReplicaSet · namespace " + root.namespaceName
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
                        text: "Scale…"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("scale", "replicasets", root.name, root.namespaceName, root.replicaSet)
                    }
                    Button {
                        text: "Edit YAML"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("edit", "replicasets", root.name, root.namespaceName, root.replicaSet)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "replicasets", root.name, root.namespaceName, root.replicaSet)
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

            Flow {
                width: parent.width
                spacing: 18
                visible: root.metadata.name !== undefined

                StatCard {
                    title: "Pods"
                    value: root.readyReplicas + "/" + root.desiredReplicas
                    trend: "running / desired"
                    trendUp: root.readyReplicas >= root.desiredReplicas
                    accent: "#4f8cff"
                }
                StatCard {
                    title: "Services"
                    value: String(root.matchingServices.length)
                    trend: "routing to its pods"
                    trendUp: true
                    accent: "#9aa1ac"
                }
                StatCard {
                    title: "Owner"
                    value: root.ownerRef ? root.ownerRef.kind : "—"
                    trend: root.ownerRef ? root.ownerRef.name : "not controlled"
                    trendUp: true
                    accent: KubeFormat.warningColor
                    width: 300
                }
                StatCard {
                    title: "Age"
                    value: KubeFormat.computeAge(root.metadata.creationTimestamp)
                    trend: "created " + KubeFormat.formatCreated(root.metadata.creationTimestamp)
                    trendUp: true
                    accent: "#c56bff"
                    width: 300
                }
            }

            Card {
                title: "Metadata"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Name"; value: root.metadata.name || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "Namespace"; value: root.metadata.namespace || "" }
                    DetailField { width: parent.cellWidth; label: "Created"; value: KubeFormat.formatCreated(root.metadata.creationTimestamp) }
                    DetailField { width: parent.cellWidth; label: "Age"; value: KubeFormat.computeAge(root.metadata.creationTimestamp) }
                    DetailField { width: parent.cellWidth; label: "UID"; value: root.metadata.uid || ""; copyable: true }
                    Column {
                        width: parent.cellWidth
                        spacing: 1
                        visible: !!root.ownerRef
                        Text { text: "Owner"; color: "#6b7280"; font.pixelSize: 10 }
                        Text {
                            readonly property bool linked: ResourceCatalog.detailsRoute(root.ownerResource).length > 0
                            width: parent.width
                            text: root.ownerRef ? root.ownerRef.kind.toLowerCase() + "/" + root.ownerRef.name : ""
                            color: linked ? (ownerLink.containsMouse ? "#7aa7ff" : "#4f8cff") : "#c4c9d1"
                            font.pixelSize: 13
                            font.underline: linked && ownerLink.containsMouse
                            elide: Text.ElideMiddle
                            MouseArea {
                                id: ownerLink
                                anchors.fill: parent
                                enabled: parent.linked
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openDetails(root.ownerResource, root.ownerRef.name, root.namespaceName)
                            }
                        }
                    }
                }
                DetailField { width: parent.width; label: "Labels"; value: KubeFormat.joinKeyValues(root.metadata.labels); multiline: true }
                DetailField { width: parent.width; label: "Annotations"; value: KubeFormat.joinKeyValues(root.metadata.annotations); multiline: true }
            }

            Card {
                title: "Resource information"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    columns: 2
                    DetailField {
                        width: parent.cellWidth
                        label: "Selector"
                        value: KubeFormat.joinKeyValues(KubeFormat.get(root.spec, "selector.matchLabels", {}))
                        multiline: true
                    }
                    DetailField { width: parent.cellWidth; label: "Images"; value: root.images.join("\n"); multiline: true }
                }
            }

            Card {
                title: "Pods status"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Running"; value: String(root.readyReplicas) }
                    DetailField { width: parent.cellWidth; label: "Desired"; value: String(root.desiredReplicas) }
                }
            }

            Card {
                title: "Pods (" + root.pods.length + ")"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    emptyText: "There is nothing to display here. No resources found."
                    rowsClickable: true
                    onRowClicked: (row) => root.openDetails("pods", row.name, root.namespaceName)
                    rows: root.pods.map(pod => ({
                        name: KubeFormat.get(pod, "metadata.name", ""),
                        images: KubeFormat.get(pod, "spec.containers", []).map(c => c.image).join(", "),
                        node: KubeFormat.get(pod, "spec.nodeName", ""),
                        status: KubeFormat.get(pod, "status.phase", ""),
                        restarts: KubeFormat.get(pod, "status.containerStatuses", []).reduce((sum, c) => sum + (c.restartCount || 0), 0),
                        created: KubeFormat.computeAge(KubeFormat.get(pod, "metadata.creationTimestamp", ""))
                    }))
                    columns: [
                        { title: "Name", key: "name" },
                        { title: "Images", key: "images", fill: true, wrap: true },
                        { title: "Node", key: "node" },
                        { title: "Status", key: "status", colorFor: v => KubeFormat.statusColor(v) },
                        { title: "Restarts", key: "restarts", formatter: v => String(v),
                          colorFor: v => v > 0 ? KubeFormat.warningColor : "#c4c9d1" },
                        { title: "Created", key: "created" }
                    ]
                }
            }

            Card {
                title: "Services (" + root.matchingServices.length + ")"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    emptyText: "There is nothing to display here. No resources found."
                    rowsClickable: ResourceCatalog.detailsRoute("services").length > 0
                    onRowClicked: (row) => root.openDetails("services", row.name, root.namespaceName)
                    rows: root.matchingServices.map(s => ({
                        name: KubeFormat.get(s, "metadata.name", ""),
                        type: KubeFormat.get(s, "spec.type", ""),
                        clusterIP: KubeFormat.get(s, "spec.clusterIP", ""),
                        ports: root.formatServicePorts(KubeFormat.get(s, "spec.ports", [])),
                        age: KubeFormat.computeAge(KubeFormat.get(s, "metadata.creationTimestamp", ""))
                    }))
                    columns: [
                        { title: "Name", key: "name" },
                        { title: "Type", key: "type" },
                        { title: "Cluster IP", key: "clusterIP" },
                        { title: "Ports", key: "ports", fill: true, wrap: true },
                        { title: "Age", key: "age" }
                    ]
                }
            }

            Card {
                title: "Events (" + root.events.length + ")"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.events
                    emptyText: "No recent events."
                    columns: [
                        { title: "Type", key: "type", colorFor: v => KubeFormat.statusColor(v) },
                        { title: "Reason", key: "reason" },
                        { title: "Message", key: "message", fill: true, wrap: true },
                        { title: "Age", key: "lastTimestamp", formatter: v => KubeFormat.computeAge(v) }
                    ]
                }
            }
        }
    }
}
