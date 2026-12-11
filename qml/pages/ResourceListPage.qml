import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// One resource kind's table - Pods, Deployments, Nodes, ... - configured by its ResourceCatalog
// entry. The API hands back the whole list in one response, so filtering, sorting and paging all
// happen here, on the rows in hand; sorting therefore covers every page, not just the visible one
// (sort by the health column and every error comes to the top).
Item {
    id: root

    property var entry: ({})
    property string namespaceName: "All namespaces"
    property bool loggedIn: false

    readonly property string resource: entry.resource || ""
    readonly property bool clusterScoped: entry.clusterScoped === true
    readonly property bool allNamespaces: root.namespaceName === "All namespaces" || root.namespaceName.length === 0

    property var allRows: []
    property bool loading: false
    property string error: ""
    property string lastUpdatedText: "—"
    property string filterText: ""
    property string matchType: "prefix"
    property string sortKey: entry.defaultSortKey || "name"
    property bool sortAscending: entry.defaultSortKey === undefined
    property int pageIndex: 0

    signal openDetails(string resource, string name, string namespaceName)
    signal openLogs(string resource, string name, string namespaceName)
    // "edit", "delete", "restart" or "scale" - carried out by Main.qml, which owns the dialogs.
    signal actionRequested(string action, string resource, string name, string namespaceName, var row)

    // The namespace column only says something when more than one namespace is listed.
    readonly property var columns: (entry.columns || []).map(function (col) {
        if (!col.namespaceColumn) return col
        return Object.assign({}, col, { hidden: root.clusterScoped || !root.allNamespaces })
    })

    readonly property var filteredRows: {
        const text = root.filterText
        let rows = root.allRows.filter(function (row) {
            if (root.resource === "events")
                return TextMatch.matchesAny([row.object, row.reason, row.message], text, root.matchType, true)
            return TextMatch.matches(row.name, text, root.matchType, true)
        })
        const key = root.sortKey
        const dir = root.sortAscending ? 1 : -1
        rows.sort(function (a, b) {
            const va = a[key], vb = b[key]
            if (typeof va === "number" && typeof vb === "number") return (va - vb) * dir
            return String(va === undefined ? "" : va).localeCompare(String(vb === undefined ? "" : vb)) * dir
        })
        return rows
    }

    readonly property int pageSize: appSettings.pageSize
    readonly property var pageRows: root.filteredRows.slice(root.pageIndex * root.pageSize, (root.pageIndex + 1) * root.pageSize)

    readonly property int errorCount: root.allRows.filter(r => r.health === 0).length
    readonly property int warningCount: root.allRows.filter(r => r.health === 1).length

    onFilteredRowsChanged: {
        const pages = Math.max(1, Math.ceil(root.filteredRows.length / root.pageSize))
        if (root.pageIndex >= pages) root.pageIndex = pages - 1
    }

    function refresh() {
        if (!root.loggedIn || root.resource.length === 0) return
        root.loading = true
        root.error = ""
        kube.fetchList(root.resource, root.clusterScoped ? "" : root.namespaceName)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNamespaceNameChanged: {
        root.pageIndex = 0
        if (visible && !root.clusterScoped) refresh()
    }

    Timer {
        interval: Math.max(5, appSettings.autoRefreshSeconds) * 1000
        running: appSettings.liveListUpdates && appSettings.autoRefreshSeconds > 0 && root.visible && root.loggedIn
        repeat: true
        onTriggered: root.refresh()
    }

    Connections {
        target: kube
        function onListLoaded(resource, ns, rows, elapsedMs) {
            if (resource !== root.resource) return
            if (!root.clusterScoped && ns !== root.namespaceName) return
            root.loading = false
            root.error = ""
            root.allRows = rows
            root.lastUpdatedText = Qt.formatDateTime(new Date(), "HH:mm:ss") + " · " + elapsedMs + " ms"
        }
        function onListFailed(resource, ns, message) {
            if (resource !== root.resource) return
            root.loading = false
            root.error = message
        }
        function onCurrentContextChanged() {
            root.allRows = []
            root.pageIndex = 0
        }
        // Whatever was changed through this page shows up without a manual refresh.
        function onDeleted(resource, name, ns) { if (resource === root.resource && root.visible) root.refresh() }
        function onRestarted(resource, name, ns) { if (resource === root.resource && root.visible) root.refresh() }
        function onScaled(resource, name, ns) { if (resource === root.resource && root.visible) root.refresh() }
        function onJobStarted(jobName, ns, fromResource, fromName) {
            if ((root.resource === "jobs" || root.resource === fromResource) && root.visible) root.refresh()
        }
        function onSuspendChanged(resource, name, ns) { if (resource === root.resource && root.visible) root.refresh() }
        function onApplied() { if (root.visible) root.refresh() }
    }

    function rowActions() {
        const actions = []
        if (root.entry.details)
            actions.push({ text: "Details", action: row => root.openDetails(root.resource, row.name, row.namespace) })
        if (root.entry.logs)
            actions.push({ text: "Logs", action: row => root.openLogs(root.resource, row.name, row.namespace) })
        if (root.entry.restartable)
            actions.push({ text: "Restart", action: row => root.actionRequested("restart", root.resource, row.name, row.namespace, row) })
        if (root.entry.scalable)
            actions.push({ text: "Scale…", action: row => root.actionRequested("scale", root.resource, row.name, row.namespace, row) })
        if (root.entry.startable)
            actions.push({ text: root.entry.startLabel, action: row => root.actionRequested("start", root.resource, row.name, row.namespace, row) })
        if (root.entry.suspendable) {
            actions.push({ text: "Suspend", enabled: row => !!row && row.suspend !== "Yes",
                           action: row => root.actionRequested("suspend", root.resource, row.name, row.namespace, row) })
            actions.push({ text: "Resume", enabled: row => !!row && row.suspend === "Yes",
                           action: row => root.actionRequested("resume", root.resource, row.name, row.namespace, row) })
        }
        if (!root.entry.readOnly) {
            actions.push({ text: "Edit YAML…", action: row => root.actionRequested("edit", root.resource, row.name, row.namespace, row) })
            actions.push({ text: "Delete", action: row => root.actionRequested("delete", root.resource, row.name, row.namespace, row) })
        }
        return actions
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

            SectionHeader {
                width: parent.width
                title: (root.entry.title || "") + " (" + root.allRows.length + ")"
                subtitle: {
                    const scope = root.clusterScoped ? "Cluster-wide" : (root.allNamespaces ? "All namespaces" : "Namespace " + root.namespaceName)
                    const parts = [scope]
                    if (root.errorCount > 0) parts.push(root.errorCount + " with errors")
                    if (root.warningCount > 0) parts.push(root.warningCount + " with warnings")
                    if (root.filterText.length > 0) parts.push(root.filteredRows.length + " matching the filter")
                    return parts.join(" · ")
                }
            }

            DataTable {
                width: parent.width
                columns: root.columns
                rows: root.pageRows
                totalCount: root.filteredRows.length
                pageSize: root.pageSize
                pageIndex: root.pageIndex
                loading: root.loading
                error: root.error
                lastUpdatedText: root.lastUpdatedText
                searchPlaceholder: root.resource === "events" ? "Filter by object, reason or message..." : "Filter by name..."
                matchType: root.matchType
                sortKey: root.sortKey
                sortAscending: root.sortAscending
                emptyText: root.loading ? "Loading…" : (root.filterText.length > 0 ? "Nothing matches the filter." : "No " + (root.entry.title || "objects").toLowerCase() + " found.")
                rowsClickable: !!root.entry.details
                contextMenuActions: root.rowActions()

                onRowClicked: (row) => root.openDetails(root.resource, row.name, row.namespace)
                onRefreshRequested: root.refresh()
                onSearchChanged: (text, matchType) => {
                    root.filterText = text
                    root.matchType = matchType
                    root.pageIndex = 0
                }
                onSortRequested: (key, ascending) => {
                    root.sortKey = key
                    root.sortAscending = ascending
                }
                onPageChanged: (index) => root.pageIndex = index
                onPageSizeRequested: (size) => {
                    appSettings.pageSize = size
                    root.pageIndex = 0
                }
            }
        }
    }
}
