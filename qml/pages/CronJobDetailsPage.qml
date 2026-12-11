import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one CronJob: its schedule and when it runs next, its policies, the job it
// creates, the Jobs it has created (scheduled and manual runs, newest first) and its events.
//
// The CronJob is read first; the namespace's Jobs (filtered here to those it owns) and its events go
// out once it is in.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var cronJob: ({})
    property var jobs: []
    property var events: []
    property bool loading: false
    property string error: ""
    // Tags this page's requests, so replies for an object the page has since moved away from (or
    // another page's requests) are ignored.
    property string requestTag: ""
    // Ticks once a minute, so "next run in ..." and the upcoming runs move on without a refresh.
    property real now: Date.now()

    signal back()
    signal openDetails(string resource, string name, string namespaceName)
    signal actionRequested(string action, string resource, string name, string namespaceName, var row)

    readonly property var metadata: KubeFormat.get(root.cronJob, "metadata", {})
    readonly property var spec: KubeFormat.get(root.cronJob, "spec", {})
    readonly property var status: KubeFormat.get(root.cronJob, "status", {})
    readonly property var jobSpec: KubeFormat.get(root.cronJob, "spec.jobTemplate.spec", {})
    readonly property var podSpec: KubeFormat.get(root.cronJob, "spec.jobTemplate.spec.template.spec", {})
    readonly property bool loaded: root.metadata.name !== undefined
    readonly property bool suspended: !!root.spec.suspend
    readonly property int activeCount: (root.status.active || []).length

    // Without a time zone the controller uses its own, which on managed clusters is UTC. Other zones
    // cannot be converted reliably in QML's JavaScript, so their next runs are not worked out.
    readonly property string timeZone: root.spec.timeZone || ""
    readonly property bool utcSchedule: root.timeZone.length === 0 || ["UTC", "Etc/UTC", "Etc/GMT", "GMT"].indexOf(root.timeZone) >= 0
    readonly property var nextRuns: root.loaded && root.utcSchedule && !root.suspended
                                    ? KubeFormat.cronNextRuns(root.spec.schedule, 5, new Date(root.now)) : []
    readonly property string nextRunText: {
        if (!root.loaded) return "—"
        if (root.suspended) return "Suspended"
        if (!root.utcSchedule) return "—"
        return root.nextRuns.length > 0 ? KubeFormat.formatIn(root.nextRuns[0]) : "never"
    }

    // The Jobs this CronJob owns, newest first, shaped for the table.
    readonly property var ownedJobs: root.jobs
        .filter(job => KubeFormat.get(job, "metadata.ownerReferences", [])
                .some(o => o.kind === "CronJob" && (o.uid === root.metadata.uid || o.name === root.name)))
        .sort((a, b) => String(KubeFormat.get(b, "metadata.creationTimestamp", ""))
                        .localeCompare(String(KubeFormat.get(a, "metadata.creationTimestamp", ""))))
        .map(job => {
            const state = KubeFormat.jobState(job)
            const annotations = KubeFormat.get(job, "metadata.annotations", {})
            const completions = KubeFormat.get(job, "spec.completions", 1)
            return {
                name: KubeFormat.get(job, "metadata.name", ""),
                state: state,
                trigger: annotations["cronjob.kubernetes.io/instantiate"] === "manual" || annotations["kubewatch/rerun-of"] !== undefined
                         ? "manual" : "scheduled",
                succeeded: KubeFormat.get(job, "status.succeeded", 0) + "/" + completions,
                started: KubeFormat.get(job, "status.startTime", "") || KubeFormat.get(job, "metadata.creationTimestamp", ""),
                duration: KubeFormat.formatDuration(KubeFormat.get(job, "status.startTime", ""),
                                                    KubeFormat.get(job, "status.completionTime", "")
                                                    || (state === "Failed" ? root.failedAt(job) : ""))
            }
        })

    // When a failed Job gave up: its Failed condition's transition time.
    function failedAt(job) {
        for (const c of KubeFormat.get(job, "status.conditions", []))
            if (c.type === "Failed" && c.status === "True") return c.lastTransitionTime
        return ""
    }

    function stateColor(state) {
        if (state === "Complete") return KubeFormat.okColor
        if (state === "Failed") return KubeFormat.errorColor
        if (state === "Suspended") return KubeFormat.warningColor
        if (state === "Running") return "#4f8cff"
        return "#c4c9d1"
    }

    function sinceText(timestamp) {
        return timestamp ? KubeFormat.computeAge(timestamp) + " ago" : "never"
    }

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "cronjob-details/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        root.now = Date.now()
        kube.fetchObject(root.requestTag + "#cronjob", "cronjobs", root.namespaceName, root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.cronJob = ({})
        root.jobs = []
        root.events = []
        if (visible) refresh()
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.visible && root.loaded
        onTriggered: root.now = Date.now()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#cronjob") {
                root.loading = false
                root.cronJob = object
                kube.fetchItems(root.requestTag + "#jobs", "jobs", root.namespaceName, "")
                kube.fetchItems(root.requestTag + "#events", "events", root.namespaceName,
                                "fieldSelector=involvedObject.name=" + root.name + ",involvedObject.kind=CronJob")
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#jobs") root.jobs = items
            else if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#cronjob") {
                root.loading = false
                root.error = message
            }
            // Missing jobs or events are not worth an error on the page: the sections just stay
            // empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "cronjobs" && name === root.name && ns === root.namespaceName && root.visible) root.back()
            else if (resource === "jobs" && ns === root.namespaceName && root.visible) root.refresh()
        }
        function onSuspendChanged(resource, name, ns, suspended) {
            if (resource === "cronjobs" && name === root.name && ns === root.namespaceName && root.visible) root.refresh()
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
                    subtitle: "CronJob · namespace " + root.namespaceName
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
                        text: "Run now"
                        enabled: root.loaded
                        Material.theme: Material.Dark
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: "Start a Job now from this CronJob's template"
                        onClicked: root.actionRequested("start", "cronjobs", root.name, root.namespaceName, root.cronJob)
                    }
                    Button {
                        text: root.suspended ? "Resume" : "Suspend"
                        enabled: root.loaded
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested(root.suspended ? "resume" : "suspend", "cronjobs", root.name,
                                                        root.namespaceName, root.cronJob)
                    }
                    Button {
                        text: "Edit YAML"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("edit", "cronjobs", root.name, root.namespaceName, root.cronJob)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "cronjobs", root.name, root.namespaceName, root.cronJob)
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
                visible: root.loaded

                StatCard {
                    title: "Schedule"
                    value: root.spec.schedule || "—"
                    trend: root.timeZone.length > 0 ? root.timeZone : "controller time zone (UTC)"
                    trendUp: true
                    accent: "#4f8cff"
                    width: 300
                }
                StatCard {
                    title: "Next run"
                    value: root.nextRunText
                    trend: root.suspended ? "schedule paused"
                         : !root.utcSchedule ? "not computed for " + root.timeZone
                         : root.nextRuns.length > 0 ? KubeFormat.formatCreated(root.nextRuns[0].toISOString())
                         : "schedule never fires"
                    trendUp: !root.suspended
                    accent: root.suspended ? KubeFormat.warningColor : "#c56bff"
                    width: 300
                }
                StatCard {
                    title: "Active"
                    value: String(root.activeCount)
                    trend: root.activeCount === 1 ? "job running" : "jobs running"
                    trendUp: true
                    accent: root.activeCount > 0 ? "#4f8cff" : "#9aa1ac"
                }
                StatCard {
                    title: "Last schedule"
                    value: root.sinceText(root.status.lastScheduleTime)
                    trend: root.status.lastScheduleTime ? KubeFormat.formatCreated(root.status.lastScheduleTime) : "not run on schedule yet"
                    trendUp: true
                    accent: "#9aa1ac"
                    width: 300
                }
                StatCard {
                    title: "Last success"
                    value: root.sinceText(root.status.lastSuccessfulTime)
                    trend: root.status.lastSuccessfulTime ? KubeFormat.formatCreated(root.status.lastSuccessfulTime) : "no successful run yet"
                    trendUp: !!root.status.lastSuccessfulTime
                    accent: root.status.lastSuccessfulTime ? KubeFormat.okColor : KubeFormat.warningColor
                    width: 300
                }
            }

            Card {
                title: "Metadata"
                visible: root.loaded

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
                title: "Schedule and policy"
                visible: root.loaded

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Schedule"; value: root.spec.schedule || ""; copyable: true }
                    DetailField { width: parent.cellWidth; label: "Time Zone"; value: root.timeZone.length > 0 ? root.timeZone : "controller default (UTC)" }
                    DetailField { width: parent.cellWidth; label: "Suspended"; value: root.suspended ? "Yes" : "No" }
                    DetailField { width: parent.cellWidth; label: "Concurrency Policy"; value: root.spec.concurrencyPolicy || "Allow" }
                    DetailField {
                        width: parent.cellWidth
                        label: "Starting Deadline"
                        value: typeof root.spec.startingDeadlineSeconds === "number" ? root.spec.startingDeadlineSeconds + "s" : "none"
                    }
                    DetailField {
                        width: parent.cellWidth
                        label: "Successful Jobs Kept"
                        value: String(typeof root.spec.successfulJobsHistoryLimit === "number" ? root.spec.successfulJobsHistoryLimit : 3)
                    }
                    DetailField {
                        width: parent.cellWidth
                        label: "Failed Jobs Kept"
                        value: String(typeof root.spec.failedJobsHistoryLimit === "number" ? root.spec.failedJobsHistoryLimit : 1)
                    }
                }
            }

            Card {
                title: "Upcoming runs"
                subtitle: root.utcSchedule ? "Times shown in your local time." : ""
                visible: root.loaded

                Text {
                    width: parent.width
                    visible: root.nextRuns.length === 0
                    text: root.suspended ? "The CronJob is suspended; it starts no Jobs until it is resumed."
                        : !root.utcSchedule ? "Upcoming runs are not worked out for the time zone " + root.timeZone + "."
                        : "The schedule \"" + (root.spec.schedule || "") + "\" could not be read, or never fires."
                    color: "#9aa1ac"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }

                SimpleTable {
                    width: parent.width
                    visible: root.nextRuns.length > 0
                    rows: root.nextRuns.map(d => ({ when: KubeFormat.formatCreated(d.toISOString()), utc: d.toISOString().slice(0, 16).replace("T", " "),
                                                   inText: KubeFormat.formatIn(d) }))
                    columns: [
                        { title: "When", key: "when" },
                        { title: "UTC", key: "utc" },
                        { title: "", key: "inText", fill: true }
                    ]
                }
            }

            Card {
                title: "Job template"
                visible: root.loaded

                FieldGrid {
                    DetailField { width: parent.cellWidth; label: "Completions"; value: String(typeof root.jobSpec.completions === "number" ? root.jobSpec.completions : 1) }
                    DetailField { width: parent.cellWidth; label: "Parallelism"; value: String(typeof root.jobSpec.parallelism === "number" ? root.jobSpec.parallelism : 1) }
                    DetailField { width: parent.cellWidth; label: "Backoff Limit"; value: String(typeof root.jobSpec.backoffLimit === "number" ? root.jobSpec.backoffLimit : 6) }
                    DetailField {
                        width: parent.cellWidth
                        label: "Active Deadline"
                        value: typeof root.jobSpec.activeDeadlineSeconds === "number" ? root.jobSpec.activeDeadlineSeconds + "s" : "none"
                    }
                    DetailField {
                        width: parent.cellWidth
                        label: "Cleanup After Finish"
                        value: typeof root.jobSpec.ttlSecondsAfterFinished === "number" ? root.jobSpec.ttlSecondsAfterFinished + "s" : "never"
                    }
                    DetailField { width: parent.cellWidth; label: "Restart Policy"; value: root.podSpec.restartPolicy || "" }
                    DetailField { width: parent.cellWidth; label: "Service Account"; value: root.podSpec.serviceAccountName || "default" }
                }

                SimpleTable {
                    width: parent.width
                    rows: (root.podSpec.containers || []).map(c => ({
                        name: c.name,
                        image: c.image,
                        command: (c.command || []).concat(c.args || []).join(" "),
                        requests: KubeFormat.formatResourceList(KubeFormat.get(c, "resources.requests", {})),
                        limits: KubeFormat.formatResourceList(KubeFormat.get(c, "resources.limits", {}))
                    }))
                    columns: [
                        { title: "Container", key: "name" },
                        { title: "Image", key: "image", fill: true, wrap: true },
                        { title: "Command", key: "command", fill: true, wrap: true },
                        { title: "Requests", key: "requests" },
                        { title: "Limits", key: "limits" }
                    ]
                }
            }

            Card {
                title: "Jobs (" + root.ownedJobs.length + ")"
                subtitle: "Jobs this CronJob started, newest first. Older ones are removed according to the history limits."
                visible: root.loaded

                SimpleTable {
                    width: parent.width
                    rows: root.ownedJobs
                    emptyText: "No Jobs of this CronJob are left."
                    rowsClickable: true
                    onRowClicked: (row) => root.openDetails("jobs", row.name, root.namespaceName)
                    columns: [
                        { title: "Name", key: "name", fill: true },
                        { title: "Status", key: "state", colorFor: v => root.stateColor(v) },
                        { title: "Trigger", key: "trigger",
                          colorFor: v => v === "manual" ? "#c56bff" : "#c4c9d1" },
                        { title: "Succeeded", key: "succeeded" },
                        { title: "Started", key: "started", formatter: v => v ? KubeFormat.computeAge(v) + " ago" : "—" },
                        { title: "Duration", key: "duration" }
                    ]
                }
            }

            Card {
                title: "Events (" + root.events.length + ")"
                visible: root.loaded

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
