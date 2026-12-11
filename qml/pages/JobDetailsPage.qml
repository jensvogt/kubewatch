import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one job: its metadata, completions/parallelism and images, its conditions, how
// many pods run against how many it wants, the pods it created, and its events.
//
// The job is read first; its pods (the controller labels each with job-name=<job>) and its events
// go out once it is in.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var job: ({})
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

    readonly property var metadata: KubeFormat.get(root.job, "metadata", {})
    readonly property var spec: KubeFormat.get(root.job, "spec", {})
    readonly property var status: KubeFormat.get(root.job, "status", {})
    readonly property var images: KubeFormat.get(root.job, "spec.template.spec.containers", []).map(c => c.image)

    readonly property string completionsText: typeof root.spec.completions === "number" ? String(root.spec.completions) : "-"
    readonly property string parallelismText: typeof root.spec.parallelism === "number" ? String(root.spec.parallelism) : "-"
    // How many pods the job wants: its completions, or for a work-queue job without completions its
    // parallelism.
    readonly property string desired: typeof root.spec.completions === "number" ? String(root.spec.completions)
                                    : typeof root.spec.parallelism === "number" ? String(root.spec.parallelism) : "-"

    // The job's overall state: a true Complete/Failed condition decides it, otherwise it is still
    // running (or suspended).
    readonly property string jobStatus: {
        const conditions = root.status.conditions || []
        for (const c of conditions)
            if ((c.type === "Complete" || c.type === "Failed") && c.status === "True") return c.type
        if (root.spec.suspend) return "Suspended"
        if ((root.status.active || 0) > 0) return "Running"
        return root.metadata.name !== undefined ? "Pending" : "—"
    }

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "job-details/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#job", "jobs", root.namespaceName, root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.job = ({})
        root.pods = []
        root.events = []
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#job") {
                root.loading = false
                root.job = object
                kube.fetchItems(root.requestTag + "#pods", "pods", root.namespaceName,
                                "labelSelector=" + encodeURIComponent("job-name=" + root.name))
                kube.fetchItems(root.requestTag + "#events", "events", root.namespaceName,
                                "fieldSelector=involvedObject.name=" + root.name + ",involvedObject.kind=Job")
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#pods") root.pods = items
            else if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#job") {
                root.loading = false
                root.error = message
            }
            // Missing pods or events are not worth an error on the page: the sections just stay
            // empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "jobs" && name === root.name && ns === root.namespaceName && root.visible) root.back()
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
                    subtitle: "Job · namespace " + root.namespaceName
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
                        onClicked: root.openLogs("jobs", root.name, root.namespaceName)
                    }
                    Button {
                        text: "Run again"
                        Material.theme: Material.Dark
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: "Start a new Job with this Job's spec"
                        onClicked: root.actionRequested("start", "jobs", root.name, root.namespaceName, root.job)
                    }
                    Button {
                        text: "Edit YAML"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("edit", "jobs", root.name, root.namespaceName, root.job)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "jobs", root.name, root.namespaceName, root.job)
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
                    value: root.jobStatus
                    trend: (root.status.failed || 0) > 0 ? root.status.failed + " failed" : "no failures"
                    trendUp: (root.status.failed || 0) === 0
                    accent: KubeFormat.statusColor(root.jobStatus)
                }
                StatCard {
                    title: "Pods"
                    value: (root.status.active || 0) + "/" + root.desired
                    trend: "running / desired"
                    trendUp: true
                    accent: "#4f8cff"
                }
                StatCard {
                    title: "Succeeded"
                    value: (root.status.succeeded || 0) + "/" + root.completionsText
                    trend: "completions"
                    trendUp: true
                    accent: KubeFormat.okColor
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
                    DetailField { width: parent.cellWidth; label: "Completions"; value: root.completionsText }
                    DetailField { width: parent.cellWidth; label: "Parallelism"; value: root.parallelismText }
                    DetailField { width: parent.cellWidth; label: "Images"; value: root.images.join("\n"); multiline: true }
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
                        { title: "Last Probe", key: "lastProbeTime", formatter: v => KubeFormat.formatCreated(v) },
                        { title: "Last Transition", key: "lastTransitionTime", formatter: v => KubeFormat.formatCreated(v) },
                        { title: "Reason", key: "reason" },
                        { title: "Message", key: "message", fill: true, wrap: true }
                    ]
                }
            }

            Card {
                title: "Pods status"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Running"; value: String(root.status.active || 0) }
                    DetailField { width: parent.cellWidth; label: "Desired"; value: root.desired }
                }
            }

            Card {
                title: "Pods (" + root.pods.length + ")"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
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
