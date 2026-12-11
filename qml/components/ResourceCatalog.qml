pragma Singleton
import QtQuick

// Every resource kind KubeWatch lists, in one place: which group it sits under in the side
// navigation, the columns its table shows (keys are the row fields KubeRows.cpp produces), and what
// a row can do. Main.qml builds one list page per entry; SideNav builds its entries from `groups`.
//
// Adding a kind is one entry here (plus, if its columns need fields beyond name/age, a shaper in
// KubeRows.cpp). Kinds without a page of their own drill into the generic details page.
QtObject {
    id: catalog

    // The traffic light, leftmost on the kinds that have one. Sorted ascending it puts errors first.
    readonly property var healthColumn: ({
        title: "",
        key: "health",
        width: 14,
        tooltip: "Health: red = error, orange = warning, green = ok. Sort to bring problems to the top.",
        formatter: function (v) { return "●" },
        colorFor: function (v) { return KubeFormat.healthColor(v) }
    })
    readonly property var nameColumn: ({ title: "Name", key: "name", fill: true })
    readonly property var namespaceColumn: ({ title: "Namespace", key: "namespace", namespaceColumn: true })
    readonly property var ageColumn: ({
        title: "Age",
        key: "ageSeconds",
        tooltip: "Time since the object was created.",
        formatter: function (v, row) { return row.age }
    })
    readonly property var createdColumn: ({ title: "Created", key: "created" })

    function statusColumn(title) {
        return {
            title: title || "Status",
            key: "status",
            colorFor: function (v, row) {
                return row.health !== undefined ? KubeFormat.healthColor(row.health) : KubeFormat.statusColor(v)
            }
        }
    }

    readonly property var resources: [
        {
            resource: "pods", title: "Pods", group: "Workloads", icon: "◉",
            details: "pods", logs: true,
            columns: [catalog.healthColumn, catalog.nameColumn, catalog.namespaceColumn,
                      { title: "Ready", key: "ready" },
                      catalog.statusColumn(),
                      { title: "Restarts", key: "restarts",
                        colorFor: function (v) { return v > 0 ? KubeFormat.warningColor : "#c4c9d1" } },
                      { title: "Node", key: "node" },
                      catalog.ageColumn]
        },
        {
            resource: "deployments", title: "Deployments", group: "Workloads", icon: "▣",
            details: "deployments", restartable: true, scalable: true,
            columns: [catalog.healthColumn, catalog.nameColumn, catalog.namespaceColumn,
                      { title: "Pods", key: "pods", tooltip: "Ready replicas / desired replicas." },
                      catalog.ageColumn]
        },
        {
            resource: "replicasets", title: "ReplicaSets", group: "Workloads", icon: "▤",
            details: "replicasets", scalable: true,
            columns: [catalog.healthColumn, catalog.nameColumn, catalog.namespaceColumn,
                      { title: "Pods", key: "pods", tooltip: "Ready replicas / desired replicas." },
                      catalog.ageColumn]
        },
        {
            resource: "statefulsets", title: "StatefulSets", group: "Workloads", icon: "▥",
            details: "generic", restartable: true, scalable: true,
            columns: [catalog.nameColumn, catalog.namespaceColumn, catalog.ageColumn]
        },
        {
            resource: "daemonsets", title: "DaemonSets", group: "Workloads", icon: "▦",
            details: "daemonsets", restartable: true,
            columns: [catalog.nameColumn, catalog.namespaceColumn, catalog.ageColumn]
        },
        {
            resource: "jobs", title: "Jobs", group: "Workloads", icon: "⚑",
            details: "jobs", logs: true,
            // Newest first: with a default sort key the list starts descending.
            defaultSortKey: "created",
            // startable: offers starting a Job by hand (KubeClient.startJob), labelled startLabel.
            startable: true, startLabel: "Run again",
            columns: [catalog.healthColumn, catalog.nameColumn, catalog.namespaceColumn,
                      catalog.statusColumn(),
                      { title: "Pods", key: "pods", tooltip: "Active pods / requested completions." },
                      catalog.createdColumn, catalog.ageColumn]
        },
        {
            resource: "cronjobs", title: "CronJobs", group: "Workloads", icon: "◷",
            details: "cronjobs",
            startable: true, startLabel: "Run now",
            // suspendable: the row menu offers Suspend or Resume, by the row's "suspend" field.
            suspendable: true,
            columns: [catalog.healthColumn, catalog.nameColumn, catalog.namespaceColumn,
                      { title: "Schedule", key: "schedule" },
                      { title: "Suspended", key: "suspend",
                        colorFor: function (v) { return v === "Yes" ? KubeFormat.warningColor : "#c4c9d1" } },
                      { title: "Active", key: "active", tooltip: "Jobs of this CronJob running now." },
                      { title: "Last Schedule", key: "lastScheduleSeconds",
                        tooltip: "When the CronJob last started a Job on its schedule.",
                        formatter: function (v, row) { return row.lastSchedule } },
                      { title: "Last Success", key: "lastSuccessSeconds",
                        tooltip: "When a Job of this CronJob last completed successfully.",
                        formatter: function (v, row) { return row.lastSuccess } },
                      catalog.ageColumn]
        },
        {
            resource: "services", title: "Services", group: "Network", icon: "⇄",
            details: "services",
            columns: [catalog.nameColumn, catalog.namespaceColumn,
                      { title: "Type", key: "type" },
                      { title: "Cluster IP", key: "clusterIP" },
                      { title: "Ports", key: "ports" },
                      catalog.createdColumn, catalog.ageColumn]
        },
        {
            resource: "ingresses", title: "Ingresses", group: "Network", icon: "⇥",
            details: "ingresses",
            columns: [catalog.nameColumn, catalog.namespaceColumn,
                      { title: "Hosts", key: "hosts" },
                      catalog.ageColumn]
        },
        {
            resource: "configmaps", title: "ConfigMaps", group: "Config & Storage", icon: "≡",
            details: "generic",
            columns: [catalog.nameColumn, catalog.namespaceColumn, catalog.ageColumn]
        },
        {
            resource: "secrets", title: "Secrets", group: "Config & Storage", icon: "⚿",
            details: "generic",
            columns: [catalog.nameColumn, catalog.namespaceColumn, catalog.ageColumn]
        },
        {
            resource: "persistentvolumeclaims", title: "PersistentVolumeClaims", group: "Config & Storage", icon: "⛁",
            details: "generic",
            columns: [catalog.nameColumn, catalog.namespaceColumn, catalog.ageColumn]
        },
        {
            resource: "nodes", title: "Nodes", group: "Cluster", icon: "⬢", clusterScoped: true,
            details: "nodes",
            columns: [catalog.healthColumn, catalog.nameColumn,
                      catalog.statusColumn(),
                      { title: "Version", key: "version" },
                      { title: "Internal IP", key: "internalIp" },
                      { title: "CPU Requests", key: "cpuRequests",
                        tooltip: "Sum of the CPU requests of the non-terminated pods on the node.",
                        colorFor: function (v, row) {
                            return row.cpuRequestPercent >= 90 ? KubeFormat.errorColor
                                 : row.cpuRequestPercent >= 75 ? KubeFormat.warningColor : "#c4c9d1"
                        } },
                      { title: "CPU Limits", key: "cpuLimits" },
                      { title: "CPU Capacity", key: "cpuCapacity" },
                      { title: "Memory Requests", key: "memoryRequests" },
                      { title: "Pods", key: "pods", tooltip: "Non-terminated pods / allocatable pods." },
                      catalog.createdColumn]
        },
        {
            resource: "namespaces", title: "Namespaces", group: "Cluster", icon: "◫", clusterScoped: true,
            details: "namespaces",
            columns: [catalog.nameColumn, catalog.statusColumn(), catalog.ageColumn]
        },
        {
            resource: "events", title: "Events", group: "Cluster", icon: "⚡",
            details: "", readOnly: true, defaultSortKey: "lastSeenSeconds",
            columns: [catalog.healthColumn,
                      { title: "Type", key: "type", colorFor: function (v) { return KubeFormat.statusColor(v) } },
                      { title: "Reason", key: "reason" },
                      { title: "Object", key: "object" },
                      { title: "Message", key: "message", fill: true },
                      catalog.namespaceColumn,
                      { title: "Count", key: "count" },
                      { title: "Last Seen", key: "lastSeenSeconds", formatter: function (v, row) { return row.lastSeen } }]
        }
    ]

    readonly property var groups: ["Workloads", "Network", "Config & Storage", "Cluster"]

    function byResource(resource) {
        for (let i = 0; i < catalog.resources.length; i++)
            if (catalog.resources[i].resource === resource) return catalog.resources[i]
        return null
    }

    function inGroup(group) {
        return catalog.resources.filter(r => r.group === group)
    }

    function listRoute(resource) {
        return "list-" + resource
    }

    // The details route a row of `resource` opens, or "" if it has none.
    function detailsRoute(resource) {
        const entry = catalog.byResource(resource)
        if (!entry || !entry.details) return ""
        return "details-" + entry.details
    }
}
