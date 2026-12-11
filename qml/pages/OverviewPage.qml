import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// The landing page: how the cluster is doing at a glance, and what needs looking at. Reads the same
// lists the resource pages show (nodes, pods, deployments, jobs, events) and counts them up; every
// card leads to the list it counts. Refreshes itself on the auto-refresh interval - nothing here
// moves under the pointer the way a table row does.
Item {
    id: root
    property bool loggedIn: false
    property string namespaceName: "All namespaces"

    property var nodes: null
    property var pods: null
    property var deployments: null
    property var jobs: null
    property var events: null
    property string error: ""
    property string lastUpdatedText: "—"

    signal navigate(string route)
    signal openDetails(string resource, string name, string namespaceName)

    readonly property var watched: ["nodes", "pods", "deployments", "jobs", "events"]

    function count(list, predicate) {
        return list ? list.filter(predicate).length : -1
    }
    function shown(n) {
        return n < 0 ? "—" : String(n)
    }

    readonly property int readyNodes: root.count(root.nodes, n => n.health === 2)
    readonly property int runningPods: root.count(root.pods, p => p.status === "Running" || p.status === "Succeeded")
    readonly property int failingPods: root.count(root.pods, p => p.health === 0)
    readonly property int restartingPods: root.count(root.pods, p => p.restarts > 0)
    readonly property int healthyDeployments: root.count(root.deployments, d => d.health === 2)
    readonly property int failedJobs: root.count(root.jobs, j => j.status === "Failed")
    readonly property int activeJobs: root.count(root.jobs, j => j.status === "Running")
    readonly property int warningEvents: root.count(root.events, e => e.type === "Warning")

    // Everything not green, worst first: failing pods, degraded deployments, failed jobs, NotReady nodes.
    readonly property var problems: {
        const out = []
        const add = (list, resource, kind) => {
            for (const row of (list || []))
                if (row.health !== undefined && row.health < 2)
                    out.push({ resource: resource, kind: kind, name: row.name, namespace: row.namespace,
                               health: row.health, status: row.status || row.pods || "", detail: row.healthText })
        }
        add(root.nodes, "nodes", "Node")
        add(root.pods, "pods", "Pod")
        add(root.deployments, "deployments", "Deployment")
        add(root.jobs, "jobs", "Job")
        out.sort((a, b) => a.health - b.health)
        return out
    }

    readonly property var recentWarnings: (root.events || []).filter(e => e.type === "Warning")
                                                             .sort((a, b) => a.lastSeenSeconds - b.lastSeenSeconds)

    function refresh() {
        if (!root.loggedIn) return
        root.error = ""
        for (const resource of root.watched)
            kube.fetchList(resource, resource === "nodes" ? "" : root.namespaceName)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNamespaceNameChanged: if (visible) refresh()

    Timer {
        interval: Math.max(5, appSettings.autoRefreshSeconds) * 1000
        running: appSettings.autoRefreshSeconds > 0 && root.visible && root.loggedIn
        repeat: true
        onTriggered: root.refresh()
    }

    Connections {
        target: kube
        function onListLoaded(resource, ns, rows, elapsedMs) {
            if (root.watched.indexOf(resource) < 0) return
            if (resource !== "nodes" && ns !== root.namespaceName) return
            root[resource] = rows
            root.lastUpdatedText = Qt.formatDateTime(new Date(), "HH:mm:ss")
        }
        function onListFailed(resource, ns, message) {
            if (root.watched.indexOf(resource) >= 0 && root.visible) root.error = message
        }
        function onCurrentContextChanged() {
            root.nodes = null
            root.pods = null
            root.deployments = null
            root.jobs = null
            root.events = null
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

            Breadcrumb { width: parent.width }

            Item {
                width: parent.width
                height: header.implicitHeight

                SectionHeader {
                    id: header
                    anchors.left: parent.left
                    title: "Cluster overview"
                    subtitle: (kube.currentContext || "No context") + " · "
                              + (root.namespaceName === "All namespaces" ? "all namespaces" : "namespace " + root.namespaceName)
                              + " · updated " + root.lastUpdatedText
                }
                Button {
                    anchors.right: parent.right
                    anchors.verticalCenter: header.verticalCenter
                    text: "⟳"
                    flat: true
                    font.pixelSize: 20
                    Material.theme: Material.Dark
                    onClicked: root.refresh()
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

                StatCard {
                    title: "Nodes"
                    value: root.nodes ? root.readyNodes + " / " + root.nodes.length : "—"
                    trend: root.nodes ? (root.readyNodes === root.nodes.length ? "all ready" : (root.nodes.length - root.readyNodes) + " not ready") : "loading"
                    trendUp: !root.nodes || root.readyNodes === root.nodes.length
                    accent: "#4f8cff"
                    clickable: true
                    onClicked: root.navigate("list-nodes")
                }
                StatCard {
                    title: "Pods"
                    value: root.pods ? root.runningPods + " / " + root.pods.length : "—"
                    trend: root.failingPods > 0 ? root.failingPods + " failing" : "running or completed"
                    trendUp: root.failingPods <= 0
                    accent: root.failingPods > 0 ? KubeFormat.errorColor : KubeFormat.okColor
                    clickable: true
                    onClicked: root.navigate("list-pods")
                }
                StatCard {
                    title: "Restarting pods"
                    value: root.shown(root.restartingPods)
                    trend: "with at least one restart"
                    trendUp: root.restartingPods <= 0
                    accent: root.restartingPods > 0 ? KubeFormat.warningColor : "#9aa1ac"
                    clickable: true
                    onClicked: root.navigate("list-pods")
                }
                StatCard {
                    title: "Deployments"
                    value: root.deployments ? root.healthyDeployments + " / " + root.deployments.length : "—"
                    trend: root.deployments && root.healthyDeployments < root.deployments.length
                           ? (root.deployments.length - root.healthyDeployments) + " degraded" : "all pods ready"
                    trendUp: !root.deployments || root.healthyDeployments === root.deployments.length
                    accent: "#c56bff"
                    clickable: true
                    onClicked: root.navigate("list-deployments")
                }
                StatCard {
                    title: "Jobs"
                    value: root.shown(root.activeJobs)
                    trend: root.failedJobs > 0 ? root.failedJobs + " failed" : "running now, none failed"
                    trendUp: root.failedJobs <= 0
                    accent: root.failedJobs > 0 ? KubeFormat.errorColor : "#4cd97b"
                    clickable: true
                    onClicked: root.navigate("list-jobs")
                }
                StatCard {
                    title: "Warning events"
                    value: root.shown(root.warningEvents)
                    trend: "in the API's event window"
                    trendUp: root.warningEvents <= 0
                    accent: root.warningEvents > 0 ? KubeFormat.warningColor : "#9aa1ac"
                    clickable: true
                    onClicked: root.navigate("list-events")
                }
            }

            Card {
                title: "Needs attention (" + root.problems.length + ")"
                subtitle: "Nodes, pods, deployments and jobs that are not green, worst first."

                SimpleTable {
                    width: parent.width
                    rows: root.problems
                    emptyText: root.pods ? "Nothing - everything is healthy." : "Loading…"
                    rowsClickable: true
                    onRowClicked: (row) => root.openDetails(row.resource, row.name, row.namespace)
                    columns: [
                        { title: "", key: "health", width: 14, formatter: () => "●", colorFor: v => KubeFormat.healthColor(v) },
                        { title: "Kind", key: "kind" },
                        { title: "Name", key: "name", fill: true },
                        { title: "Namespace", key: "namespace" },
                        { title: "Status", key: "status" },
                        { title: "Why", key: "detail" }
                    ]
                }
            }

            Card {
                title: "Recent warnings"
                subtitle: "Warning events, newest first."

                SimpleTable {
                    width: parent.width
                    rows: root.recentWarnings
                    emptyText: root.events ? "No warning events." : "Loading…"
                    columns: [
                        { title: "Last Seen", key: "lastSeen" },
                        { title: "Object", key: "object" },
                        { title: "Reason", key: "reason", colorFor: () => KubeFormat.warningColor },
                        { title: "Message", key: "message", fill: true, wrap: true },
                        { title: "Count", key: "count" }
                    ]
                }
            }
        }
    }
}
