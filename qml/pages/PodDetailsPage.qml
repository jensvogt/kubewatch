import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one pod: its metadata, where and how it runs, its conditions, what controls it,
// its events, and per container the image, state, last termination, environment, mounts, probes
// and resources.
//
// The pod is read first; its events and its owner are read once it is in, since the owner's kind
// and name come from the pod itself.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var pod: ({})
    property var events: []
    property var owner: ({})
    property bool loading: false
    property string error: ""
    // Tags this page's requests, so replies for an object the page has since moved away from (or
    // another page's requests) are ignored.
    property string requestTag: ""

    signal back()
    signal openDetails(string resource, string name, string namespaceName)
    signal openLogs(string resource, string name, string namespaceName)
    signal actionRequested(string action, string resource, string name, string namespaceName, var row)

    readonly property var metadata: KubeFormat.get(root.pod, "metadata", {})
    readonly property var spec: KubeFormat.get(root.pod, "spec", {})
    readonly property var status: KubeFormat.get(root.pod, "status", {})
    readonly property var containerStatuses: KubeFormat.get(root.pod, "status.containerStatuses", [])
    readonly property var ownerRef: KubeFormat.get(root.pod, "metadata.ownerReferences", [])[0] || null

    readonly property int totalRestarts: root.containerStatuses.reduce((sum, c) => sum + (c.restartCount || 0), 0)
    readonly property int readyContainers: root.containerStatuses.filter(c => c.ready).length

    // The status `kubectl get pods` shows: a waiting container's reason wins over the phase.
    readonly property string podStatus: {
        let s = root.status.phase || ""
        for (const c of root.containerStatuses) {
            const waiting = KubeFormat.get(c, "state.waiting", null)
            if (waiting && waiting.reason) s = waiting.reason
        }
        if (root.metadata.deletionTimestamp) s = "Terminating"
        return s
    }

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "pod-details/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#pod", "pods", root.namespaceName, root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.pod = ({})
        root.events = []
        root.owner = ({})
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#pod") {
                root.loading = false
                root.pod = object
                kube.fetchItems(root.requestTag + "#events", "events", root.namespaceName,
                                "fieldSelector=involvedObject.name=" + root.name + ",involvedObject.kind=Pod")
                const ref = KubeFormat.get(object, "metadata.ownerReferences", [])[0]
                if (ref) kube.fetchObject(root.requestTag + "#owner", ref.kind.toLowerCase() + "s", root.namespaceName, ref.name)
                else root.owner = ({})
            } else if (requestId === root.requestTag + "#owner") {
                root.owner = object
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#pod") {
                root.loading = false
                root.error = message
            }
            // A missing owner or events list is not worth an error on the page: the sections just
            // stay empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "pods" && name === root.name && ns === root.namespaceName && root.visible) root.back()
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
                    subtitle: "Pod · namespace " + root.namespaceName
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
                        text: "Logs"
                        Material.theme: Material.Dark
                        onClicked: root.openLogs("pods", root.name, root.namespaceName)
                    }
                    Button {
                        text: "Edit YAML"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("edit", "pods", root.name, root.namespaceName, root.pod)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "pods", root.name, root.namespaceName, root.pod)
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
                    value: root.podStatus || "—"
                    trend: root.status.phase ? "phase " + root.status.phase : ""
                    trendUp: KubeFormat.statusColor(root.podStatus) !== KubeFormat.errorColor
                    accent: KubeFormat.statusColor(root.podStatus)
                }
                StatCard {
                    title: "Ready"
                    value: root.readyContainers + "/" + root.containerStatuses.length
                    trend: "containers ready"
                    trendUp: root.readyContainers === root.containerStatuses.length
                    accent: "#4f8cff"
                }
                StatCard {
                    title: "Restarts"
                    value: String(root.totalRestarts)
                    trend: "across all containers"
                    trendUp: root.totalRestarts === 0
                    accent: root.totalRestarts > 0 ? KubeFormat.warningColor : "#9aa1ac"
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
                    DetailField { width: parent.cellWidth; label: "Node"; value: root.spec.nodeName || "" }
                    DetailField { width: parent.cellWidth; label: "Status"; value: root.status.phase || "" }
                    DetailField { width: parent.cellWidth; label: "Pod IP"; value: root.status.podIP || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "QoS Class"; value: root.status.qosClass || "" }
                    DetailField { width: parent.cellWidth; label: "Restarts"; value: String(root.totalRestarts) }
                    DetailField { width: parent.cellWidth; label: "Service Account"; value: root.spec.serviceAccountName || "" }
                    DetailField {
                        width: parent.cellWidth
                        label: "Image Pull Secrets"
                        value: (root.spec.imagePullSecrets || []).map(s => s.name).join(", ")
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
                        { title: "Status", key: "status", colorFor: v => KubeFormat.statusColor(v) },
                        { title: "Last Probe", key: "lastProbeTime", formatter: v => v ? KubeFormat.formatCreated(v) : "—" },
                        { title: "Last Transition", key: "lastTransitionTime", formatter: v => KubeFormat.formatCreated(v) },
                        { title: "Reason", key: "reason" },
                        { title: "Message", key: "message", fill: true, wrap: true }
                    ]
                }
            }

            Card {
                title: "Controlled by"
                visible: root.metadata.name !== undefined

                Text {
                    visible: !root.ownerRef
                    text: "Not controlled by another resource."
                    color: "#6b7280"
                    font.pixelSize: 12
                }

                FieldGrid {
                    id: ownerGrid
                    visible: !!root.ownerRef
                    readonly property var ownerMeta: KubeFormat.get(root.owner, "metadata", {})
                    readonly property var ownerSpec: KubeFormat.get(root.owner, "spec", {})
                    readonly property var ownerStatus: KubeFormat.get(root.owner, "status", {})
                    readonly property string ownerResource: root.ownerRef ? root.ownerRef.kind.toLowerCase() + "s" : ""

                    Column {
                        width: parent.cellWidth
                        spacing: 1
                        Text { text: "Name"; color: "#6b7280"; font.pixelSize: 10 }
                        Text {
                            readonly property bool linked: ResourceCatalog.detailsRoute(ownerGrid.ownerResource).length > 0
                            width: parent.width
                            text: root.ownerRef ? root.ownerRef.name : ""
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
                                onClicked: root.openDetails(ownerGrid.ownerResource, root.ownerRef.name, root.namespaceName)
                            }
                        }
                    }
                    DetailField { width: parent.cellWidth; label: "Kind"; value: root.ownerRef ? root.ownerRef.kind : "" }
                    DetailField {
                        width: parent.cellWidth
                        label: "Pods"
                        value: {
                            const s = parent.ownerSpec, st = parent.ownerStatus
                            const desired = s.replicas !== undefined ? s.replicas : (s.completions !== undefined ? s.completions : "-")
                            const ready = st.readyReplicas !== undefined ? st.readyReplicas : (st.succeeded !== undefined ? st.succeeded : "-")
                            return root.owner.metadata ? ready + " / " + desired : "—"
                        }
                    }
                    DetailField { width: parent.cellWidth; label: "Age"; value: KubeFormat.computeAge(parent.ownerMeta.creationTimestamp) }
                    DetailField {
                        width: parent.cellWidth * 2 + parent.columnSpacing
                        label: "Images"
                        multiline: true
                        value: KubeFormat.get(parent.ownerSpec, "template.spec.containers", []).map(c => c.image).join("\n")
                    }
                    DetailField {
                        width: parent.width
                        label: "Labels"
                        multiline: true
                        value: KubeFormat.joinKeyValues(parent.ownerMeta.labels)
                    }
                }
            }

            Card {
                title: "Persistent Volume Claims"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    rows: (root.spec.volumes || []).filter(v => v.persistentVolumeClaim)
                                                   .map(v => ({ name: v.name, claimName: v.persistentVolumeClaim.claimName }))
                    columns: [
                        { title: "Volume", key: "name" },
                        { title: "Claim Name", key: "claimName", fill: true }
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
                        { title: "Count", key: "count", formatter: v => v === undefined ? "1" : String(v) },
                        { title: "First Seen", key: "firstTimestamp", formatter: v => KubeFormat.computeAge(v) },
                        { title: "Last Seen", key: "lastTimestamp", formatter: v => KubeFormat.computeAge(v) }
                    ]
                }
            }

            Repeater {
                model: root.spec.containers || []

                Card {
                    id: containerCard
                    required property var modelData
                    readonly property var container: modelData
                    readonly property var containerStatus: KubeFormat.findByName(root.containerStatuses, container.name)
                    readonly property var lastTerminated: KubeFormat.get(containerStatus, "lastState.terminated", null)
                    readonly property var containerResources: container.resources || {}

                    title: "Container: " + container.name
                    subtitle: container.image

                    headerContent: Button {
                        text: "Logs"
                        flat: true
                        Material.theme: Material.Dark
                        onClicked: root.openLogs("pods", root.name, root.namespaceName)
                    }

                    FieldGrid {
                        columns: 4
                        DetailField { width: parent.cellWidth; label: "Ready"; value: String(!!containerCard.containerStatus.ready) }
                        DetailField { width: parent.cellWidth; label: "Started"; value: String(!!containerCard.containerStatus.started) }
                        DetailField { width: parent.cellWidth; label: "Restart Count"; value: String(containerCard.containerStatus.restartCount || 0) }
                        DetailField {
                            width: parent.cellWidth
                            label: "Started At"
                            value: KubeFormat.formatCreated(KubeFormat.get(containerCard.containerStatus, "state.running.startedAt", ""))
                        }
                        DetailField { width: parent.cellWidth * 2 + parent.columnSpacing; label: "Image"; value: containerCard.container.image || ""; copyable: true }
                        DetailField { width: parent.cellWidth; label: "Limits"; value: KubeFormat.formatResourceList(containerCard.containerResources.limits) }
                        DetailField { width: parent.cellWidth; label: "Requests"; value: KubeFormat.formatResourceList(containerCard.containerResources.requests) }
                    }

                    // The most useful signal for "the pod restarted but the app's own logs show
                    // nothing": kills the process never got to log (OOMKilled, a failed liveness
                    // probe, a node-triggered SIGKILL/SIGTERM).
                    Rectangle {
                        width: parent.width
                        visible: !!containerCard.lastTerminated
                        height: visible ? terminationColumn.implicitHeight + 24 : 0
                        radius: 10
                        color: "#2a2226"
                        border.color: "#4a2e33"

                        Column {
                            id: terminationColumn
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 12
                            spacing: 10
                            readonly property var t: containerCard.lastTerminated || {}

                            Text { text: "Last Termination"; color: "#ff9b9b"; font.pixelSize: 13; font.bold: true }
                            FieldGrid {
                                columns: 4
                                DetailField { width: parent.cellWidth; label: "Reason"; value: terminationColumn.t.reason || "" }
                                DetailField {
                                    width: parent.cellWidth
                                    label: "Exit Code"
                                    value: terminationColumn.t.exitCode !== undefined ? String(terminationColumn.t.exitCode) : ""
                                }
                                DetailField { width: parent.cellWidth; label: "Started At"; value: KubeFormat.formatCreated(terminationColumn.t.startedAt) }
                                DetailField { width: parent.cellWidth; label: "Finished At"; value: KubeFormat.formatCreated(terminationColumn.t.finishedAt) }
                                DetailField {
                                    width: parent.cellWidth
                                    visible: (terminationColumn.t.signal || 0) !== 0
                                    label: "Signal"
                                    value: String(terminationColumn.t.signal || "")
                                }
                            }
                            DetailField {
                                width: parent.width
                                visible: !!terminationColumn.t.message
                                label: "Message"
                                value: terminationColumn.t.message || ""
                                multiline: true
                            }
                        }
                    }

                    DetailField {
                        width: parent.width
                        visible: KubeFormat.envLines(containerCard.container).length > 0
                        label: "Environment Variables"
                        value: KubeFormat.envLines(containerCard.container).join("\n")
                        multiline: true
                        monospace: true
                    }

                    Column {
                        width: parent.width
                        spacing: 6
                        visible: (containerCard.container.volumeMounts || []).length > 0
                        Text { text: "Mounts"; color: "#6b7280"; font.pixelSize: 10 }
                        SimpleTable {
                            width: parent.width
                            rows: (containerCard.container.volumeMounts || []).map(function (m) {
                                const info = KubeFormat.volumeSourceInfo(KubeFormat.findByName(root.spec.volumes, m.name))
                                return { name: m.name, readOnly: String(!!m.readOnly), mountPath: m.mountPath,
                                         subPath: m.subPath || "—", sourceType: info[0], sourceName: info[1] || "—" }
                            })
                            columns: [
                                { title: "Name", key: "name" },
                                { title: "Read Only", key: "readOnly" },
                                { title: "Mount Path", key: "mountPath", fill: true },
                                { title: "Sub Path", key: "subPath" },
                                { title: "Source Type", key: "sourceType" },
                                { title: "Source Name", key: "sourceName" }
                            ]
                        }
                    }

                    Repeater {
                        model: [["Liveness Probe", "livenessProbe"], ["Readiness Probe", "readinessProbe"], ["Startup Probe", "startupProbe"]]
                                .filter(p => !!containerCard.container[p[1]])

                        Column {
                            id: probeColumn
                            required property var modelData
                            readonly property var probe: containerCard.container[modelData[1]] || {}
                            width: parent.width
                            spacing: 8

                            Text { text: modelData[0]; color: "white"; font.pixelSize: 13; font.bold: true }
                            FieldGrid {
                                columns: 6
                                DetailField { width: parent.cellWidth; label: "Initial Delay (s)"; value: String(probeColumn.probe.initialDelaySeconds || 0) }
                                DetailField { width: parent.cellWidth; label: "Timeout (s)"; value: String(probeColumn.probe.timeoutSeconds || 1) }
                                DetailField { width: parent.cellWidth; label: "Period (s)"; value: String(probeColumn.probe.periodSeconds || 10) }
                                DetailField { width: parent.cellWidth; label: "Success Threshold"; value: String(probeColumn.probe.successThreshold || 1) }
                                DetailField { width: parent.cellWidth; label: "Failure Threshold"; value: String(probeColumn.probe.failureThreshold || 3) }
                                DetailField { width: parent.cellWidth; label: "Endpoint"; value: KubeFormat.formatProbeEndpoint(probeColumn.probe) }
                            }
                        }
                    }
                }
            }
        }
    }
}
