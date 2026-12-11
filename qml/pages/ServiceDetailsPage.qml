import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one service: its metadata, type and selector, the endpoints traffic is sent
// to, the pods its selector matches, the ingresses routing to it, and its events.
//
// The service is read first; the rest is read once it is in, since the pod query is built from
// the service's own selector.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var service: ({})
    property var endpointSubsets: []
    property var pods: []
    property var matchingIngresses: []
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

    readonly property var metadata: KubeFormat.get(root.service, "metadata", {})
    readonly property var spec: KubeFormat.get(root.service, "spec", {})
    readonly property var ports: root.spec.ports || []

    // One row per address and port of each endpoint subset.
    readonly property var endpointRows: {
        const rows = []
        for (const subset of root.endpointSubsets) {
            const ips = (subset.addresses || []).map(a => a.ip || "")
            for (const port of (subset.ports || [])) {
                for (const ip of ips)
                    rows.push({ ip: ip, port: String(port.port || 0), protocol: port.protocol || "" })
            }
        }
        return rows
    }

    readonly property var podRows: root.pods.map(function (pod) {
        const containerStatuses = KubeFormat.get(pod, "status.containerStatuses", [])
        return {
            name: KubeFormat.get(pod, "metadata.name", ""),
            namespace: KubeFormat.get(pod, "metadata.namespace", ""),
            images: KubeFormat.get(pod, "spec.containers", []).map(c => c.image).join(", "),
            node: KubeFormat.get(pod, "spec.nodeName", ""),
            status: KubeFormat.get(pod, "status.phase", ""),
            restarts: String(containerStatuses.reduce((sum, c) => sum + (c.restartCount || 0), 0)),
            created: KubeFormat.computeAge(KubeFormat.get(pod, "metadata.creationTimestamp", ""))
        }
    })

    readonly property var ingressRows: root.matchingIngresses.map(function (ingress) {
        return {
            name: KubeFormat.get(ingress, "metadata.name", ""),
            namespace: KubeFormat.get(ingress, "metadata.namespace", ""),
            hosts: KubeFormat.get(ingress, "spec.rules", []).map(r => r.host || "").join(", "),
            created: KubeFormat.computeAge(KubeFormat.get(ingress, "metadata.creationTimestamp", ""))
        }
    })

    // Whether an ingress routes to this service, by its default backend or any rule path.
    function referencesService(ingress) {
        const ingressSpec = KubeFormat.get(ingress, "spec", {})
        if (KubeFormat.get(ingressSpec, "defaultBackend.service.name", "") === root.name) return true
        for (const rule of (ingressSpec.rules || [])) {
            for (const path of KubeFormat.get(rule, "http.paths", [])) {
                if (KubeFormat.get(path, "backend.service.name", "") === root.name) return true
            }
        }
        return false
    }

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "service-details/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#service", "services", root.namespaceName, root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.service = ({})
        root.endpointSubsets = []
        root.pods = []
        root.matchingIngresses = []
        root.events = []
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#service") {
                root.loading = false
                root.service = object
                kube.fetchObject(root.requestTag + "#endpoints", "endpoints", root.namespaceName, root.name)
                const selector = KubeFormat.get(object, "spec.selector", {})
                if (Object.keys(selector).length > 0)
                    kube.fetchItems(root.requestTag + "#pods", "pods", root.namespaceName,
                                    "labelSelector=" + encodeURIComponent(KubeFormat.selectorString(selector)))
                else
                    root.pods = []
                kube.fetchItems(root.requestTag + "#ingresses", "ingresses", root.namespaceName, "")
                kube.fetchItems(root.requestTag + "#events", "events", root.namespaceName,
                                "fieldSelector=involvedObject.name=" + root.name + ",involvedObject.kind=Service")
            } else if (requestId === root.requestTag + "#endpoints") {
                root.endpointSubsets = KubeFormat.get(object, "subsets", [])
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#pods") root.pods = items
            else if (requestId === root.requestTag + "#ingresses") root.matchingIngresses = items.filter(i => root.referencesService(i))
            else if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#service") {
                root.loading = false
                root.error = message
            }
            // Missing endpoints, pods, ingresses or events are not worth an error on the page: the
            // sections just stay empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "services" && name === root.name && ns === root.namespaceName && root.visible) root.back()
        }
        function onApplied() { if (root.visible) root.refresh() }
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
                    subtitle: "Service · namespace " + root.namespaceName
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
                        text: "Edit YAML"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("edit", "services", root.name, root.namespaceName, root.service)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "services", root.name, root.namespaceName, root.service)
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
                    title: "Type"
                    value: root.spec.type || "—"
                    trend: "session affinity " + (root.spec.sessionAffinity || "None")
                    trendUp: true
                    accent: "#4f8cff"
                }
                StatCard {
                    title: "Cluster IP"
                    value: root.spec.clusterIP || "—"
                    trend: root.endpointRows.length + " endpoint(s)"
                    trendUp: root.endpointRows.length > 0
                    accent: root.endpointRows.length > 0 ? KubeFormat.okColor : KubeFormat.warningColor
                    width: 260
                }
                StatCard {
                    title: "Ports"
                    value: String(root.ports.length)
                    trend: root.ports.map(p => p.port + "/" + (p.protocol || "TCP")).join(", ")
                    trendUp: true
                    accent: "#9aa1ac"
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
                }
                DetailField { width: parent.width; label: "Labels"; value: KubeFormat.joinKeyValues(root.metadata.labels); multiline: true }
                DetailField { width: parent.width; label: "Annotations"; value: KubeFormat.joinKeyValues(root.metadata.annotations); multiline: true }
            }

            Card {
                title: "Resource information"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Type"; value: root.spec.type || "" }
                    DetailField { width: parent.cellWidth; label: "Cluster IP"; value: root.spec.clusterIP || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "Session Affinity"; value: root.spec.sessionAffinity || "" }
                }
                DetailField { width: parent.width; label: "Selector"; value: KubeFormat.joinKeyValues(root.spec.selector); multiline: true }
            }

            Card {
                title: "Endpoints"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.endpointRows
                    emptyText: "There is nothing to display here. No resources found."
                    columns: [
                        { title: "IP", key: "ip" },
                        { title: "Port", key: "port" },
                        { title: "Protocol", key: "protocol", fill: true }
                    ]
                }
            }

            Card {
                title: "Pods"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.podRows
                    emptyText: "There is nothing to display here. No resources found."
                    rowsClickable: true
                    onRowClicked: (row) => root.openDetails("pods", row.name, row.namespace || root.namespaceName)
                    columns: [
                        { title: "Name", key: "name" },
                        { title: "Images", key: "images", fill: true, wrap: true },
                        { title: "Node", key: "node" },
                        { title: "Status", key: "status", colorFor: v => KubeFormat.statusColor(v) },
                        { title: "Restarts", key: "restarts" },
                        { title: "Created", key: "created" }
                    ]
                }
            }

            Card {
                title: "Ingresses"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.ingressRows
                    emptyText: "There is nothing to display here. No resources found."
                    rowsClickable: true
                    onRowClicked: (row) => root.openDetails("ingresses", row.name, row.namespace || root.namespaceName)
                    columns: [
                        { title: "Name", key: "name" },
                        { title: "Hosts", key: "hosts", fill: true, wrap: true },
                        { title: "Created", key: "created" }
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
