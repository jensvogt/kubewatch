import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one node: its metadata, provider ID and addresses, system information, how
// much of its allocatable CPU, memory and pod slots the pods on it request, its conditions, the
// pods running on it, and its events.
//
// The node is read first; its pods and events once it is in. Nodes are cluster-scoped, so
// namespaceName is "" and the pod and event queries span all namespaces.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var node: ({})
    property var pods: []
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

    readonly property var metadata: KubeFormat.get(root.node, "metadata", {})
    readonly property var spec: KubeFormat.get(root.node, "spec", {})
    readonly property var status: KubeFormat.get(root.node, "status", {})
    readonly property var nodeInfo: KubeFormat.get(root.status, "nodeInfo", {})
    readonly property var capacity: KubeFormat.get(root.status, "capacity", {})
    readonly property var allocatable: KubeFormat.get(root.status, "allocatable", {})

    // Ready / NotReady / Unknown, from the Ready condition, as `kubectl get nodes` shows it.
    readonly property string nodeStatus: {
        const ready = (root.status.conditions || []).find(c => c.type === "Ready")
        if (!ready) return "Unknown"
        return ready.status === "True" ? "Ready" : (ready.status === "False" ? "NotReady" : "Unknown")
    }

    // Requests and limits summed over every container of the (non-terminated) pods on the node.
    readonly property var allocation: {
        let cpuRequestMillis = 0, cpuLimitMillis = 0, memRequestBytes = 0, memLimitBytes = 0
        for (const pod of root.pods) {
            for (const container of KubeFormat.get(pod, "spec.containers", [])) {
                const resources = container.resources || {}
                cpuRequestMillis += KubeFormat.parseCpuMillis(KubeFormat.get(resources, "requests.cpu", ""))
                cpuLimitMillis += KubeFormat.parseCpuMillis(KubeFormat.get(resources, "limits.cpu", ""))
                memRequestBytes += KubeFormat.parseMemoryBytes(KubeFormat.get(resources, "requests.memory", ""))
                memLimitBytes += KubeFormat.parseMemoryBytes(KubeFormat.get(resources, "limits.memory", ""))
            }
        }
        const cpuCapacityMillis = KubeFormat.parseCpuMillis(root.allocatable.cpu || "")
        const memCapacityBytes = KubeFormat.parseMemoryBytes(root.allocatable.memory || "")
        const podsCapacity = parseInt(root.allocatable.pods || "0", 10) || 0
        const gib = 1024 * 1024 * 1024
        return {
            cpuRequestMillis: cpuRequestMillis,
            cpuLimitMillis: cpuLimitMillis,
            memRequestBytes: memRequestBytes,
            memLimitBytes: memLimitBytes,
            podsCapacity: podsCapacity,
            cpuRequestPct: cpuCapacityMillis > 0 ? 100.0 * cpuRequestMillis / cpuCapacityMillis : 0.0,
            cpuLimitPct: cpuCapacityMillis > 0 ? 100.0 * cpuLimitMillis / cpuCapacityMillis : 0.0,
            memRequestPct: memCapacityBytes > 0 ? 100.0 * memRequestBytes / memCapacityBytes : 0.0,
            memLimitPct: memCapacityBytes > 0 ? 100.0 * memLimitBytes / memCapacityBytes : 0.0,
            podsPct: podsCapacity > 0 ? 100.0 * root.pods.length / podsCapacity : 0.0,
            cpuRequestCaption: "Cores: " + (cpuRequestMillis / 1000.0).toFixed(2),
            cpuLimitCaption: "Cores: " + (cpuLimitMillis / 1000.0).toFixed(2),
            memRequestCaption: "GiB: " + (memRequestBytes / gib).toFixed(1),
            memLimitCaption: "GiB: " + (memLimitBytes / gib).toFixed(1),
            podsCaption: "Pods: " + root.pods.length
        }
    }

    readonly property var podRows: root.pods.map(function (pod) {
        const containerStatuses = KubeFormat.get(pod, "status.containerStatuses", [])
        return {
            name: KubeFormat.get(pod, "metadata.name", ""),
            namespace: KubeFormat.get(pod, "metadata.namespace", ""),
            images: KubeFormat.get(pod, "spec.containers", []).map(c => c.image).join(", "),
            labels: KubeFormat.joinKeyValues(KubeFormat.get(pod, "metadata.labels", {})),
            node: KubeFormat.get(pod, "spec.nodeName", ""),
            status: KubeFormat.get(pod, "status.phase", ""),
            restarts: String(containerStatuses.reduce((sum, c) => sum + (c.restartCount || 0), 0)),
            // No metrics API is read, so usage stays "-" as it did in the dialog.
            cpuUsage: "-",
            memoryUsage: "-",
            created: KubeFormat.computeAge(KubeFormat.get(pod, "metadata.creationTimestamp", ""))
        }
    })

    // Green below 60 %, orange below 90 %, red above - the thresholds of the dialog's gauges.
    function usageColor(percent) {
        return percent < 60 ? "#4caf50" : (percent < 90 ? "#ff9800" : "#e53935")
    }

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "node-details/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#node", "nodes", "", root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.node = ({})
        root.pods = []
        root.events = []
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#node") {
                root.loading = false
                root.node = object
                kube.fetchItems(root.requestTag + "#pods", "pods", "",
                                "fieldSelector=spec.nodeName=" + encodeURIComponent(root.name))
                kube.fetchItems(root.requestTag + "#events", "events", "",
                                "fieldSelector=involvedObject.name=" + encodeURIComponent(root.name) + ",involvedObject.kind=Node")
            }
        }
        function onItemsLoaded(requestId, items) {
            // Excludes Succeeded/Failed pods (e.g. completed Job pods still lingering on the node)
            // to match kubectl describe node / the Kubernetes Dashboard.
            if (requestId === root.requestTag + "#pods")
                root.pods = items.filter(p => !KubeFormat.isTerminatedPodPhase(KubeFormat.get(p, "status.phase", "")))
            else if (requestId === root.requestTag + "#events")
                root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#node") {
                root.loading = false
                root.error = message
            }
            // A missing pod or events list is not worth an error on the page: the sections just
            // stay empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "nodes" && name === root.name && ns === root.namespaceName && root.visible) root.back()
        }
        function onApplied() { if (root.visible) root.refresh() }
    }

    // One gauge of the Allocation section: a label, the percentage, a bar filled to it (colored by
    // threshold) and a caption such as "Cores: 2.95" below.
    component UsageBar: Column {
        id: usageBar
        property string label: ""
        property real percent: 0
        property string caption: ""
        spacing: 4

        Item {
            width: usageBar.width
            height: usageLabel.implicitHeight
            Text { id: usageLabel; text: usageBar.label; color: "#9aa1ac"; font.pixelSize: 12 }
            Text {
                anchors.right: parent.right
                text: usageBar.percent.toFixed(1) + "%"
                color: "white"
                font.pixelSize: 12
                font.bold: true
            }
        }
        Rectangle {
            width: usageBar.width
            height: 8
            radius: 4
            color: "#2c313c"
            Rectangle {
                width: parent.width * Math.max(0, Math.min(usageBar.percent, 100)) / 100
                height: parent.height
                radius: 4
                // Same thresholds as root.usageColor - an inline component cannot see root's id.
                color: usageBar.percent < 60 ? "#4caf50" : (usageBar.percent < 90 ? "#ff9800" : "#e53935")
            }
        }
        Text { text: usageBar.caption; color: "#6b7280"; font.pixelSize: 11 }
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
                    subtitle: "Node · cluster-scoped"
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
                        onClicked: root.actionRequested("edit", "nodes", root.name, root.namespaceName, root.node)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "nodes", root.name, root.namespaceName, root.node)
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
                    value: root.nodeStatus
                    trend: root.spec.unschedulable ? "scheduling disabled" : (root.nodeInfo.kubeletVersion || "")
                    trendUp: root.nodeStatus === "Ready" && !root.spec.unschedulable
                    accent: KubeFormat.statusColor(root.nodeStatus)
                }
                StatCard {
                    title: "CPU requested"
                    value: root.allocation.cpuRequestPct.toFixed(1) + "%"
                    trend: root.allocation.cpuRequestCaption + " of " + (root.allocatable.cpu || "—")
                    trendUp: root.allocation.cpuRequestPct < 90
                    accent: root.usageColor(root.allocation.cpuRequestPct)
                }
                StatCard {
                    title: "Memory requested"
                    value: root.allocation.memRequestPct.toFixed(1) + "%"
                    trend: root.allocation.memRequestCaption + " of "
                           + KubeFormat.formatMemoryGiB(KubeFormat.parseMemoryBytes(root.allocatable.memory || ""))
                    trendUp: root.allocation.memRequestPct < 90
                    accent: root.usageColor(root.allocation.memRequestPct)
                }
                StatCard {
                    title: "Pods"
                    value: root.pods.length + "/" + root.allocation.podsCapacity
                    trend: "non-terminated / allocatable"
                    trendUp: root.allocation.podsPct < 90
                    accent: root.usageColor(root.allocation.podsPct)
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
                    DetailField { width: parent.cellWidth; label: "Provider ID"; value: root.spec.providerID || ""; copyable: true }
                    DetailField {
                        width: parent.cellWidth * 2 + parent.columnSpacing
                        label: "Addresses"
                        multiline: true
                        value: {
                            const addresses = (root.status.addresses || []).map(a => (a.type || "") + ": " + (a.address || ""))
                            return addresses.length > 0 ? addresses.join("\n") : "-"
                        }
                    }
                }
            }

            Card {
                title: "System information"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Machine ID"; value: root.nodeInfo.machineID || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "System UUID"; value: root.nodeInfo.systemUUID || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "Boot ID"; value: root.nodeInfo.bootID || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "Kernel Version"; value: root.nodeInfo.kernelVersion || "" }
                    DetailField { width: parent.cellWidth; label: "OS Image"; value: root.nodeInfo.osImage || "" }
                    DetailField { width: parent.cellWidth; label: "Container Runtime Version"; value: root.nodeInfo.containerRuntimeVersion || "" }
                    DetailField { width: parent.cellWidth; label: "Kubelet Version"; value: root.nodeInfo.kubeletVersion || "" }
                    DetailField { width: parent.cellWidth; label: "Operating System"; value: root.nodeInfo.operatingSystem || "" }
                    DetailField { width: parent.cellWidth; label: "Architecture"; value: root.nodeInfo.architecture || "" }
                    DetailField { width: parent.cellWidth; label: "CPU Capacity"; value: root.capacity.cpu || "" }
                    DetailField {
                        width: parent.cellWidth
                        label: "Memory Capacity"
                        value: KubeFormat.formatMemoryGiB(KubeFormat.parseMemoryBytes(root.capacity.memory || ""))
                    }
                    DetailField { width: parent.cellWidth; label: "Pods Capacity"; value: root.capacity.pods || "" }
                }
            }

            Card {
                title: "Allocation"
                subtitle: "Requests and limits of the non-terminated pods on the node, against its allocatable resources."
                visible: root.metadata.name !== undefined

                Row {
                    id: allocationRow
                    width: parent.width
                    spacing: 32
                    readonly property real columnWidth: (width - 2 * spacing) / 3

                    Column {
                        width: allocationRow.columnWidth
                        spacing: 10
                        Text { text: "CPU"; color: "white"; font.pixelSize: 13; font.bold: true }
                        UsageBar {
                            width: parent.width
                            label: "Requests"
                            percent: root.allocation.cpuRequestPct
                            caption: root.allocation.cpuRequestCaption
                        }
                        UsageBar {
                            width: parent.width
                            label: "Limits"
                            percent: root.allocation.cpuLimitPct
                            caption: root.allocation.cpuLimitCaption
                        }
                    }
                    Column {
                        width: allocationRow.columnWidth
                        spacing: 10
                        Text { text: "Memory"; color: "white"; font.pixelSize: 13; font.bold: true }
                        UsageBar {
                            width: parent.width
                            label: "Requests"
                            percent: root.allocation.memRequestPct
                            caption: root.allocation.memRequestCaption
                        }
                        UsageBar {
                            width: parent.width
                            label: "Limits"
                            percent: root.allocation.memLimitPct
                            caption: root.allocation.memLimitCaption
                        }
                    }
                    Column {
                        width: allocationRow.columnWidth
                        spacing: 10
                        Text { text: "Pods"; color: "white"; font.pixelSize: 13; font.bold: true }
                        UsageBar {
                            width: parent.width
                            label: "Allocation"
                            percent: root.allocation.podsPct
                            caption: root.allocation.podsCaption
                        }
                    }
                }
            }

            Card {
                title: "Conditions"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: root.status.conditions || []
                    columns: [
                        { title: "Type", key: "type" },
                        // For a node, True is bad for every condition but Ready (MemoryPressure,
                        // DiskPressure, PIDPressure, NetworkUnavailable).
                        { title: "Status", key: "status",
                          colorFor: (v, row) => row.type === "Ready" ? KubeFormat.statusColor(v)
                                              : v === "True" ? KubeFormat.warningColor
                                              : v === "False" ? KubeFormat.okColor
                                              : KubeFormat.statusColor(v) },
                        { title: "Last Probe", key: "lastHeartbeatTime", formatter: v => KubeFormat.computeAge(v) },
                        { title: "Last Transition", key: "lastTransitionTime", formatter: v => KubeFormat.computeAge(v) },
                        { title: "Reason", key: "reason" },
                        { title: "Message", key: "message", fill: true, wrap: true }
                    ]
                }
            }

            Card {
                title: "Pods (" + root.pods.length + ")"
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
                        { title: "Labels", key: "labels", fill: true, wrap: true },
                        { title: "Node", key: "node" },
                        { title: "Status", key: "status", colorFor: v => KubeFormat.statusColor(v) },
                        { title: "Restarts", key: "restarts" },
                        { title: "CPU Usage (cores)", key: "cpuUsage" },
                        { title: "Memory Usage (bytes)", key: "memoryUsage" },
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
