import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one ingress: its metadata, class and load balancer endpoints, its rules (one
// row per host/path, with the backend service and the TLS secret covering the host), and its
// events.
//
// The ingress is read first; its events once it is in.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var ingress: ({})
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

    readonly property var metadata: KubeFormat.get(root.ingress, "metadata", {})
    readonly property var spec: KubeFormat.get(root.ingress, "spec", {})
    readonly property var status: KubeFormat.get(root.ingress, "status", {})

    // The load balancer's addresses: a hostname where it has one, else its IP.
    readonly property var endpoints: KubeFormat.get(root.status, "loadBalancer.ingress", [])
                                         .map(lb => lb.hostname ? lb.hostname : (lb.ip || ""))

    readonly property var ruleRows: {
        const tlsSecretByHost = {}
        for (const tls of (root.spec.tls || [])) {
            for (const host of (tls.hosts || [])) tlsSecretByHost[host] = tls.secretName || ""
        }
        const rows = []
        for (const rule of (root.spec.rules || [])) {
            const host = rule.host || ""
            for (const path of KubeFormat.get(rule, "http.paths", [])) {
                const backendService = KubeFormat.get(path, "backend.service", {})
                const portNumber = KubeFormat.get(backendService, "port.number", undefined)
                rows.push({
                    host: host,
                    path: path.path || "",
                    pathType: path.pathType || "",
                    serviceName: backendService.name || "",
                    servicePort: typeof portNumber === "number" ? String(portNumber) : "-",
                    tlsSecret: tlsSecretByHost[host] !== undefined ? tlsSecretByHost[host] : "-"
                })
            }
        }
        return rows
    }

    readonly property var hosts: (root.spec.rules || []).map(r => r.host || "").filter(h => h.length > 0)

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "ingress-details/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#ingress", "ingresses", root.namespaceName, root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.ingress = ({})
        root.events = []
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#ingress") {
                root.loading = false
                root.ingress = object
                kube.fetchItems(root.requestTag + "#events", "events", root.namespaceName,
                                "fieldSelector=involvedObject.name=" + root.name + ",involvedObject.kind=Ingress")
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#ingress") {
                root.loading = false
                root.error = message
            }
            // A missing events list is not worth an error on the page: the section just stays
            // empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "ingresses" && name === root.name && ns === root.namespaceName && root.visible) root.back()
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
                    subtitle: "Ingress · namespace " + root.namespaceName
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
                        onClicked: root.actionRequested("edit", "ingresses", root.name, root.namespaceName, root.ingress)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "ingresses", root.name, root.namespaceName, root.ingress)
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
                    title: "Class"
                    value: root.spec.ingressClassName || "—"
                    trend: (root.spec.tls || []).length > 0 ? "TLS configured" : "no TLS"
                    trendUp: (root.spec.tls || []).length > 0
                    accent: "#4f8cff"
                }
                StatCard {
                    title: "Hosts"
                    value: String(root.hosts.length)
                    trend: root.hosts.join(", ")
                    trendUp: true
                    accent: "#9aa1ac"
                }
                StatCard {
                    title: "Rules"
                    value: String(root.ruleRows.length)
                    trend: root.endpoints.length > 0 ? root.endpoints.join(", ") : "no load balancer address"
                    trendUp: root.endpoints.length > 0
                    accent: root.endpoints.length > 0 ? KubeFormat.okColor : KubeFormat.warningColor
                    width: 260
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
                    DetailField { width: parent.cellWidth; label: "Ingress Class Name"; value: root.spec.ingressClassName || "" }
                    DetailField {
                        width: parent.cellWidth * 2 + parent.columnSpacing
                        label: "Endpoints"
                        value: root.endpoints.length > 0 ? root.endpoints.join("\n") : "-"
                        multiline: true
                        copyable: root.endpoints.length > 0
                    }
                }
            }

            Card {
                title: "Rules"
                subtitle: "Click a row to open its backend service."
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.ruleRows
                    emptyText: "There is nothing to display here. No resources found."
                    rowsClickable: true
                    onRowClicked: (row) => {
                        if (row.serviceName) root.openDetails("services", row.serviceName, root.namespaceName)
                    }
                    columns: [
                        { title: "Host", key: "host" },
                        { title: "Path", key: "path", fill: true },
                        { title: "Path Type", key: "pathType" },
                        { title: "Service Name", key: "serviceName", colorFor: v => v ? "#4f8cff" : "#c4c9d1" },
                        { title: "Service Port", key: "servicePort" },
                        { title: "TLS Secret", key: "tlsSecret" }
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
