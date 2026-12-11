import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// Everything about one deployment: its metadata, rollout strategy, pod counts and conditions, the
// replica set of the current revision and the older ones kept for rollback, the horizontal pod
// autoscalers that target it, and its events.
//
// The deployment is read first; replica sets, autoscalers and events go out once it is in. The
// replica sets of the namespace are matched to this deployment by owner reference, and split by
// the "deployment.kubernetes.io/revision" annotation: the one carrying the deployment's own
// revision is the new replica set, every other one is an old replica set.
Item {
    id: root
    property bool loggedIn: false
    property string name: ""
    property string namespaceName: ""

    property var deployment: ({})
    property var replicaSets: []
    property var horizontalPodAutoscalers: []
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

    readonly property var metadata: KubeFormat.get(root.deployment, "metadata", {})
    readonly property var spec: KubeFormat.get(root.deployment, "spec", {})
    readonly property var status: KubeFormat.get(root.deployment, "status", {})
    readonly property var strategy: KubeFormat.get(root.deployment, "spec.strategy", {})

    readonly property int desiredReplicas: root.spec.replicas !== undefined ? root.spec.replicas : 1
    readonly property int readyReplicas: root.status.readyReplicas || 0

    function revisionOf(obj) {
        return KubeFormat.get(obj, "metadata.annotations", {})["deployment.kubernetes.io/revision"] || ""
    }

    function ownedByDeployment(replicaSet) {
        return KubeFormat.get(replicaSet, "metadata.ownerReferences", [])
                .some(o => o.kind === "Deployment" && o.name === root.name)
    }

    function replicaSetPods(replicaSet) {
        return (KubeFormat.get(replicaSet, "status.readyReplicas", 0)) + "/" + (KubeFormat.get(replicaSet, "spec.replicas", 0))
    }

    function replicaSetImages(replicaSet) {
        return KubeFormat.get(replicaSet, "spec.template.spec.containers", []).map(c => c.image)
    }

    readonly property string currentRevision: root.revisionOf(root.deployment)
    readonly property var ownedReplicaSets: root.replicaSets.filter(rs => root.ownedByDeployment(rs))
    readonly property var newReplicaSet: {
        if (root.currentRevision.length === 0) return null
        return root.ownedReplicaSets.find(rs => root.revisionOf(rs) === root.currentRevision) || null
    }
    readonly property var oldReplicaSets: root.ownedReplicaSets.filter(
        rs => !root.newReplicaSet || KubeFormat.get(rs, "metadata.uid", "") !== KubeFormat.get(root.newReplicaSet, "metadata.uid", ""))
    readonly property var matchingHpas: root.horizontalPodAutoscalers.filter(function (hpa) {
        const target = KubeFormat.get(hpa, "spec.scaleTargetRef", {})
        return target.kind === "Deployment" && target.name === root.name
    })

    // The condition that says whether the deployment serves traffic at all.
    readonly property string availableStatus: {
        const c = (root.status.conditions || []).find(c => c.type === "Available")
        return c ? (c.status === "True" ? "Available" : "Unavailable") : "—"
    }

    function refresh() {
        if (!root.loggedIn || root.name.length === 0) return
        root.requestTag = "deployment-details/" + root.namespaceName + "/" + root.name + "/" + Date.now()
        root.loading = true
        root.error = ""
        kube.fetchObject(root.requestTag + "#deployment", "deployments", root.namespaceName, root.name)
    }

    onVisibleChanged: if (visible) refresh()
    onLoggedInChanged: if (loggedIn && visible) refresh()
    onNameChanged: {
        root.deployment = ({})
        root.replicaSets = []
        root.horizontalPodAutoscalers = []
        root.events = []
        if (visible) refresh()
    }

    Connections {
        target: kube
        function onObjectLoaded(requestId, object) {
            if (requestId === root.requestTag + "#deployment") {
                root.loading = false
                root.deployment = object
                kube.fetchItems(root.requestTag + "#replicasets", "replicasets", root.namespaceName, "")
                kube.fetchItems(root.requestTag + "#hpas", "horizontalpodautoscalers", root.namespaceName, "")
                kube.fetchItems(root.requestTag + "#events", "events", root.namespaceName,
                                "fieldSelector=involvedObject.name=" + root.name + ",involvedObject.kind=Deployment")
            }
        }
        function onItemsLoaded(requestId, items) {
            if (requestId === root.requestTag + "#replicasets") root.replicaSets = items
            else if (requestId === root.requestTag + "#hpas") root.horizontalPodAutoscalers = items
            else if (requestId === root.requestTag + "#events") root.events = items
        }
        function onRequestFailed(requestId, message) {
            if (requestId === root.requestTag + "#deployment") {
                root.loading = false
                root.error = message
            }
            // Missing replica sets, autoscalers or events are not worth an error on the page: the
            // sections just stay empty, and the log panel has the reason.
        }
        function onDeleted(resource, name, ns) {
            if (resource === "deployments" && name === root.name && ns === root.namespaceName && root.visible) root.back()
        }
        function onApplied() { if (root.visible) root.refresh() }
        function onRestarted(resource, name, ns) {
            if (resource === "deployments" && name === root.name && ns === root.namespaceName && root.visible) root.refresh()
        }
        function onScaled(resource, name, ns, replicas) {
            if (resource === "deployments" && name === root.name && ns === root.namespaceName && root.visible) root.refresh()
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
                    subtitle: "Deployment · namespace " + root.namespaceName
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
                        text: "Restart"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("restart", "deployments", root.name, root.namespaceName, root.deployment)
                    }
                    Button {
                        text: "Scale…"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("scale", "deployments", root.name, root.namespaceName, root.deployment)
                    }
                    Button {
                        text: "Edit YAML"
                        Material.theme: Material.Dark
                        onClicked: root.actionRequested("edit", "deployments", root.name, root.namespaceName, root.deployment)
                    }
                    Button {
                        text: "Delete"
                        highlighted: true
                        Material.theme: Material.Dark
                        Material.accent: "#ff6b6b"
                        onClicked: root.actionRequested("delete", "deployments", root.name, root.namespaceName, root.deployment)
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
                    title: "Pods"
                    value: root.readyReplicas + "/" + root.desiredReplicas
                    trend: "ready / desired"
                    trendUp: root.readyReplicas >= root.desiredReplicas
                    accent: "#4f8cff"
                }
                StatCard {
                    title: "Status"
                    value: root.availableStatus
                    trend: (root.status.updatedReplicas || 0) + " updated"
                    trendUp: root.availableStatus !== "Unavailable"
                    accent: KubeFormat.statusColor(root.availableStatus === "Unavailable" ? "False" : root.availableStatus)
                }
                StatCard {
                    title: "Strategy"
                    value: root.strategy.type || "—"
                    trend: root.currentRevision ? "revision " + root.currentRevision : ""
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
                    DetailField { width: parent.cellWidth; label: "Strategy"; value: root.strategy.type || "" }
                    DetailField { width: parent.cellWidth; label: "Min ready seconds"; value: String(root.spec.minReadySeconds || 0) }
                    DetailField { width: parent.cellWidth; label: "Revision history limit"; value: String(root.spec.revisionHistoryLimit || 0) }
                }
                DetailField {
                    width: parent.width
                    label: "Selector"
                    value: KubeFormat.joinKeyValues(KubeFormat.get(root.spec, "selector.matchLabels", {}))
                    multiline: true
                }
            }

            Card {
                title: "Rolling update strategy"
                visible: root.metadata.name !== undefined

                Text {
                    visible: root.strategy.type !== "RollingUpdate"
                    text: "Not applicable for the '" + (root.strategy.type || "") + "' strategy."
                    color: "#6b7280"
                    font.pixelSize: 12
                }
                FieldGrid {
                    visible: root.strategy.type === "RollingUpdate"
                    readonly property var rollingUpdate: root.strategy.rollingUpdate || {}
                    DetailField {
                        width: parent.cellWidth
                        label: "Max surge"
                        value: parent.rollingUpdate.maxSurge !== undefined ? String(parent.rollingUpdate.maxSurge) : ""
                    }
                    DetailField {
                        width: parent.cellWidth
                        label: "Max unavailable"
                        value: parent.rollingUpdate.maxUnavailable !== undefined ? String(parent.rollingUpdate.maxUnavailable) : ""
                    }
                }
            }

            Card {
                title: "Pods status"
                visible: root.metadata.name !== undefined

                FieldGrid {
                    columns: 6
                    DetailField { width: parent.cellWidth; label: "Desired"; value: String(root.desiredReplicas) }
                    DetailField { width: parent.cellWidth; label: "Current"; value: String(root.status.replicas || 0) }
                    DetailField { width: parent.cellWidth; label: "Updated"; value: String(root.status.updatedReplicas || 0) }
                    DetailField { width: parent.cellWidth; label: "Ready"; value: String(root.status.readyReplicas || 0) }
                    DetailField { width: parent.cellWidth; label: "Available"; value: String(root.status.availableReplicas || 0) }
                    DetailField { width: parent.cellWidth; label: "Unavailable"; value: String(root.status.unavailableReplicas || 0) }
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
                        { title: "Last Update", key: "lastUpdateTime", formatter: v => KubeFormat.formatCreated(v) },
                        { title: "Last Transition", key: "lastTransitionTime", formatter: v => KubeFormat.formatCreated(v) },
                        { title: "Reason", key: "reason" },
                        { title: "Message", key: "message", fill: true, wrap: true }
                    ]
                }
            }

            Card {
                title: "New Replica Set"
                visible: root.metadata.name !== undefined

                Text {
                    visible: !root.newReplicaSet
                    text: "No new replica set found."
                    color: "#6b7280"
                    font.pixelSize: 12
                }

                FieldGrid {
                    id: newRsGrid
                    visible: !!root.newReplicaSet
                    readonly property var rsMeta: KubeFormat.get(root.newReplicaSet, "metadata", {})

                    Column {
                        width: parent.cellWidth
                        spacing: 1
                        Text { text: "Name"; color: "#6b7280"; font.pixelSize: 10 }
                        Text {
                            readonly property bool linked: ResourceCatalog.detailsRoute("replicasets").length > 0
                            width: parent.width
                            text: newRsGrid.rsMeta.name || ""
                            color: linked ? (newRsLink.containsMouse ? "#7aa7ff" : "#4f8cff") : "#c4c9d1"
                            font.pixelSize: 13
                            font.underline: linked && newRsLink.containsMouse
                            elide: Text.ElideMiddle
                            MouseArea {
                                id: newRsLink
                                anchors.fill: parent
                                enabled: parent.linked
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openDetails("replicasets", newRsGrid.rsMeta.name, root.namespaceName)
                            }
                        }
                    }
                    DetailField { width: parent.cellWidth; label: "Namespace"; value: newRsGrid.rsMeta.namespace || "" }
                    DetailField { width: parent.cellWidth; label: "Age"; value: KubeFormat.computeAge(newRsGrid.rsMeta.creationTimestamp) }
                    DetailField { width: parent.cellWidth; label: "Pods"; value: root.newReplicaSet ? root.replicaSetPods(root.newReplicaSet) : "" }
                    DetailField {
                        width: parent.cellWidth * 2 + parent.columnSpacing
                        label: "Images"
                        multiline: true
                        value: root.newReplicaSet ? root.replicaSetImages(root.newReplicaSet).join("\n") : ""
                    }
                    DetailField {
                        width: parent.width
                        label: "Labels"
                        multiline: true
                        value: KubeFormat.joinKeyValues(newRsGrid.rsMeta.labels)
                    }
                }
            }

            Card {
                title: "Old Replica Sets"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    emptyText: "There is nothing to display here. No resources found."
                    rowsClickable: ResourceCatalog.detailsRoute("replicasets").length > 0
                    onRowClicked: (row) => root.openDetails("replicasets", row.name, root.namespaceName)
                    rows: root.oldReplicaSets.map(rs => ({
                        name: KubeFormat.get(rs, "metadata.name", ""),
                        pods: root.replicaSetPods(rs),
                        images: root.replicaSetImages(rs).join(", "),
                        age: KubeFormat.computeAge(KubeFormat.get(rs, "metadata.creationTimestamp", ""))
                    }))
                    columns: [
                        { title: "Name", key: "name" },
                        { title: "Pods", key: "pods" },
                        { title: "Images", key: "images", fill: true, wrap: true },
                        { title: "Age", key: "age" }
                    ]
                }
            }

            Card {
                title: "Horizontal Pod Autoscalers (" + root.matchingHpas.length + ")"
                visible: root.metadata.name !== undefined

                SimpleTable {
                    width: parent.width
                    emptyText: "There is nothing to display here. No resources found."
                    rows: root.matchingHpas.map(hpa => ({
                        name: KubeFormat.get(hpa, "metadata.name", ""),
                        minReplicas: String(KubeFormat.get(hpa, "spec.minReplicas", 1)),
                        maxReplicas: String(KubeFormat.get(hpa, "spec.maxReplicas", 0)),
                        currentReplicas: String(KubeFormat.get(hpa, "status.currentReplicas", 0)),
                        age: KubeFormat.computeAge(KubeFormat.get(hpa, "metadata.creationTimestamp", ""))
                    }))
                    columns: [
                        { title: "Name", key: "name", fill: true },
                        { title: "Min Pods", key: "minReplicas" },
                        { title: "Max Pods", key: "maxReplicas" },
                        { title: "Current Replicas", key: "currentReplicas" },
                        { title: "Age", key: "age" }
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
