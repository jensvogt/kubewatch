import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one namespace: its metadata and phase, the resource quotas and limit ranges in
// it, and every event recorded in it.
//
// The namespace is read first; its quotas, limit ranges and events once it is in. Namespaces are
// cluster-scoped, so namespaceName is "" and the namespace's own name scopes the other queries.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var namespaceObject: ({})
    property var resourceQuotas: []
    property var limitRanges: []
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

    readonly property var metadata: KubeFormat.get(root.namespaceObject, "metadata", {})
    readonly property string phase: KubeFormat.get(root.namespaceObject, "status.phase", "")

    readonly property var quotaRows: root.resourceQuotas.map(function (quota) {
        const quotaStatus = quota.status || {}
        // The status' hard limits once the quota controller has seen it, else the spec's.
        const hardMap = quotaStatus.hard !== undefined ? quotaStatus.hard : KubeFormat.get(quota, "spec.hard", {})
        return {
            name: KubeFormat.get(quota, "metadata.name", ""),
            hard: KubeFormat.formatResourceList(hardMap),
            used: KubeFormat.formatResourceList(quotaStatus.used || {})
        }
    })

    // One row per limit type and resource named in any of its min/max/default/defaultRequest maps.
    readonly property var limitRows: {
        const rows = []
        const valueOrDash = (map, key) => map[key] !== undefined ? String(map[key]) : "-"
        for (const limitRange of root.limitRanges) {
            for (const limit of KubeFormat.get(limitRange, "spec.limits", [])) {
                const maxMap = limit.max || {}, minMap = limit.min || {}
                const defaultMap = limit["default"] || {}, defaultRequestMap = limit.defaultRequest || {}
                const resources = {}
                for (const map of [maxMap, minMap, defaultMap, defaultRequestMap])
                    for (const key of Object.keys(map)) resources[key] = true
                for (const resource of Object.keys(resources).sort()) {
                    rows.push({
                        type: limit.type || "",
                        resource: resource,
                        min: valueOrDash(minMap, resource),
                        max: valueOrDash(maxMap, resource),
                        defaultValue: valueOrDash(defaultMap, resource),
                        defaultRequest: valueOrDash(defaultRequestMap, resource)
                    })
                }
            }
        }
        return rows
    }

    readonly property var eventRows: root.events.map(function (event) {
        const source = event.source || {}
        const sourceParts = []
        if (source.component) sourceParts.push(source.component)
        if (source.host) sourceParts.push(source.host)
        const involved = event.involvedObject || {}
        return {
            name: KubeFormat.get(event, "metadata.name", ""),
            type: event.type || "",
            reason: event.reason || "",
            message: event.message || "",
            source: sourceParts.length > 0 ? sourceParts.join(" ") : "-",
            subObject: involved.fieldPath ? involved.fieldPath : "-",
            count: String(event.count !== undefined ? event.count : 1),
            firstSeen: KubeFormat.computeAge(event.firstTimestamp),
            lastSeen: KubeFormat.computeAge(event.lastTimestamp),
            objectResource: root.resourceForKind(involved.kind || ""),
            objectName: involved.name || "",
            objectNamespace: involved.namespace || root.name
        }
    })

    readonly property int warningCount: root.events.filter(e => e.type === "Warning").length

    // An event's involved object kind ("Deployment", "Ingress") -> the resource name the catalog and
    // the backend use ("deployments", "ingresses").
    function resourceForKind(kind) {
        const k = kind.toLowerCase()
        if (k.length === 0) return ""
        if (k.endsWith("s")) return k + "es"
        return k + "s"
    }

    // Warning events are named and reasoned in orange, as in the dialog.
    function warningAware(v, row) {
        return row.type === "Warning" ? KubeFormat.warningColor : "#c4c9d1"
    }

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "namespace-details/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#namespace", "namespaces", "", root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.namespaceObject = ({})
        root.resourceQuotas = []
        root.limitRanges = []
        root.events = []
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#namespace") {
                root.loading = false
                root.namespaceObject = object
                kube.fetchItems(root.requestTag + "#quotas", "resourcequotas", root.name, "")
                kube.fetchItems(root.requestTag + "#limits", "limitranges", root.name, "")
                kube.fetchItems(root.requestTag + "#events", "events", root.name, "")
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#quotas") root.resourceQuotas = items
            else if (requestId === root.requestTag + "#limits") root.limitRanges = items
            else if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#namespace") {
                root.loading = false
                root.error = message
            }
            // Missing quotas, limit ranges or events are not worth an error on the page: the
            // sections just stay empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "namespaces" && name === root.name && ns === root.namespaceName && root.visible) root.back()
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
                    subtitle: "Namespace · cluster-scoped"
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
                        onClicked: root.actionRequested("edit", "namespaces", root.name, root.namespaceName, root.namespaceObject)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "namespaces", root.name, root.namespaceName, root.namespaceObject)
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
                    title: "Status"
                    value: root.phase || "—"
                    trend: root.metadata.deletionTimestamp ? "being deleted" : "phase"
                    trendUp: root.phase === "Active"
                    accent: KubeFormat.statusColor(root.phase)
                }
                StatCard {
                    title: "Resource Quotas"
                    value: String(root.resourceQuotas.length)
                    trend: root.limitRanges.length + " limit range(s)"
                    trendUp: true
                    accent: "#4f8cff"
                }
                StatCard {
                    title: "Events"
                    value: String(root.events.length)
                    trend: root.warningCount + " warning(s)"
                    trendUp: root.warningCount === 0
                    accent: root.warningCount > 0 ? KubeFormat.warningColor : "#9aa1ac"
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
                    DetailField { width: parent.cellWidth; label: "Status"; value: root.phase }
                }
            }

            Card {
                title: "Resource Quotas"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.quotaRows
                    emptyText: "There is nothing to display here. No resources found."
                    columns: [
                        { title: "Name", key: "name" },
                        { title: "Hard", key: "hard", fill: true, wrap: true },
                        { title: "Used", key: "used", fill: true, wrap: true }
                    ]
                }
            }

            Card {
                title: "Resource Limits"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.limitRows
                    emptyText: "There is nothing to display here. No resources found."
                    columns: [
                        { title: "Type", key: "type" },
                        { title: "Resource", key: "resource" },
                        { title: "Min", key: "min" },
                        { title: "Max", key: "max" },
                        { title: "Default", key: "defaultValue" },
                        { title: "Default Request", key: "defaultRequest" }
                    ]
                }
            }

            Card {
                title: "Events (" + root.events.length + ")"
                subtitle: "Click an event to open the object it is about, where that kind has a details page."
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.eventRows
                    emptyText: "No recent events."
                    rowsClickable: true
                    onRowClicked: (row) => {
                        if (row.objectName && ResourceCatalog.detailsRoute(row.objectResource).length > 0)
                            root.openDetails(row.objectResource, row.objectName, row.objectNamespace)
                    }
                    columns: [
                        { title: "Name", key: "name", colorFor: root.warningAware },
                        { title: "Reason", key: "reason", colorFor: root.warningAware },
                        { title: "Message", key: "message", fill: true, wrap: true },
                        { title: "Source", key: "source" },
                        { title: "Sub-object", key: "subObject" },
                        { title: "Count", key: "count" },
                        { title: "First Seen", key: "firstSeen" },
                        { title: "Last Seen", key: "lastSeen" }
                    ]
                }
            }
        }
    }
}
