import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Window
import "components"
import "pages"

ApplicationWindow {
    id: window
    width: 1800
    height: 1150
    minimumWidth: 1000
    minimumHeight: 640
    visible: true
    title: "KubeWatch " + appVersion + (kube.currentContext.length > 0 ? " · " + kube.currentContext : "")

    Material.theme: Material.Dark
    Material.accent: "#4f8cff"
    Material.background: "#14161b"
    color: "#14161b"

    // Set by the first successful OneLogin login. Pages only query the cluster once it is, and while
    // the current context's session is still valid.
    property bool signedIn: false
    readonly property bool loggedIn: window.signedIn && kube.sessionValid

    // Set once from the saved route in Component.onCompleted, not bound: saving the route writes
    // appSettings.lastRoute, which a binding would read back.
    property string currentRoute: "overview"
    property string currentNamespace: appSettings.lastNamespace.length > 0 ? appSettings.lastNamespace : "All namespaces"

    // The object a details page shows, and the one the logs page shows.
    property string selectedResource: ""
    property string selectedName: ""
    property string selectedNamespace: ""
    property string logsResource: "pods"
    property string logsName: ""
    property string logsNamespace: ""

    // A manual "Check for updates" says so when there is none; the periodic one stays quiet.
    property bool manualUpdateCheck: false
    property bool loginPromptShown: false

    function initialRoute() {
        const saved = appSettings.lastRoute
        if (saved === "overview" || saved === "settings") return saved
        if (saved.indexOf("list-") === 0 && ResourceCatalog.byResource(saved.substring(5))) return saved
        return "overview"
    }

    // The resource the side navigation should show as selected.
    readonly property string currentResource: {
        if (window.currentRoute.indexOf("list-") === 0) return window.currentRoute.substring(5)
        if (window.currentRoute.indexOf("details-") === 0) return window.selectedResource
        if (window.currentRoute === "logs") return window.logsResource
        return ""
    }

    // Keeps the breadcrumb's idea of where the window is in step, and applies what it asks for.
    Binding { target: Nav; property: "current"; value: window.currentRoute }
    Connections {
        target: Nav
        function onRequested(route) { window.navigate(route) }
    }

    onCurrentRouteChanged: {
        if (currentRoute === "overview" || currentRoute === "settings" || currentRoute.indexOf("list-") === 0)
            appSettings.lastRoute = currentRoute
    }

    function navigate(route) {
        window.currentRoute = route
    }

    function openDetails(resource, name, namespaceName) {
        const route = ResourceCatalog.detailsRoute(resource)
        if (route.length === 0) return
        Nav.listRoute = window.currentRoute.indexOf("list-") === 0 && window.currentRoute.substring(5) === resource
                        ? window.currentRoute : ResourceCatalog.listRoute(resource)
        window.selectedResource = resource
        window.selectedName = name
        window.selectedNamespace = namespaceName || ""
        window.currentRoute = route
    }

    function openLogs(resource, name, namespaceName) {
        if (window.currentRoute.indexOf("details-") === 0) {
            Nav.detailsRoute = window.currentRoute
            Nav.detailsLabel = window.selectedName
        } else {
            Nav.detailsRoute = ""
            Nav.detailsLabel = ""
            Nav.listRoute = window.currentRoute.indexOf("list-") === 0 ? window.currentRoute : ResourceCatalog.listRoute(resource)
        }
        window.logsResource = resource
        window.logsName = name
        window.logsNamespace = namespaceName || ""
        window.currentRoute = "logs"
    }

    function backToList() {
        window.currentRoute = Nav.listRoute.length > 0 ? Nav.listRoute : "overview"
    }

    // Row and header actions from the list and details pages. The dialogs live here, once.
    function handleAction(action, resource, name, namespaceName, row) {
        const display = namespaceName && namespaceName.length > 0 ? namespaceName + "/" + name : name
        const kind = resource.replace(/s$/, "")
        if (action === "edit") {
            editDialog.edit(resource, name, namespaceName)
        } else if (action === "delete") {
            messageDialog.confirm("Delete " + kind, "Delete " + kind + " \"" + display + "\"?", "Delete",
                                  () => kube.deleteResource(resource, name, namespaceName))
        } else if (action === "restart") {
            messageDialog.confirm("Restart " + kind,
                                  "Restart all pods of " + kind + " \"" + display + "\"? They are replaced one by one "
                                  + "according to the rollout strategy.", "Restart",
                                  () => kube.restartResource(resource, name, namespaceName), false)
        } else if (action === "start") {
            if (resource === "cronjobs")
                messageDialog.confirm("Run CronJob now",
                                      "Start a Job now from the template of CronJob \"" + display + "\"? It runs in "
                                      + "addition to the schedule, which is left as it is.", "Run now",
                                      () => kube.startJob(resource, name, namespaceName), false)
            else
                messageDialog.confirm("Run Job again",
                                      "Start a new Job with the same spec as \"" + display + "\"? The original Job is "
                                      + "left as it is.", "Run again",
                                      () => kube.startJob(resource, name, namespaceName), false)
        } else if (action === "suspend") {
            messageDialog.confirm("Suspend CronJob",
                                  "Suspend CronJob \"" + display + "\"? It starts no Jobs until it is resumed; Jobs "
                                  + "already running keep running.", "Suspend",
                                  () => kube.setCronJobSuspended(name, namespaceName, true), false)
        } else if (action === "resume") {
            messageDialog.confirm("Resume CronJob",
                                  "Resume CronJob \"" + display + "\"? It starts Jobs on its schedule again.", "Resume",
                                  () => kube.setCronJobSuspended(name, namespaceName, false), false)
        } else if (action === "scale") {
            let replicas = -1
            if (row && row.replicas !== undefined) replicas = row.replicas
            else if (row && row.spec && row.spec.replicas !== undefined) replicas = row.spec.replicas
            scaleDialog.ask(resource, name, namespaceName, replicas)
        }
    }

    // Switching to a context whose account has a session is immediate; otherwise it goes through
    // the login, and the switch happens when (and only if) that succeeds.
    function switchContext(context) {
        if (context === kube.currentContext) return
        if (kube.hasValidSession(context)) {
            kube.setCurrentContext(context)
            kube.loadNamespaces()
            window.leaveObjectPages()
            window.refreshCurrentPage()
        } else {
            loginDialog.openLogin(context)
        }
    }

    // A details or logs page shows one object of one cluster; after a context switch it is gone.
    function leaveObjectPages() {
        if (window.currentRoute.indexOf("details-") === 0 || window.currentRoute === "logs")
            window.currentRoute = Nav.listRoute.length > 0 ? Nav.listRoute : "overview"
    }

    function refreshCurrentPage() {
        for (let i = 0; i < pageHost.children.length; ++i) {
            const page = pageHost.children[i]
            if (page.visible && typeof page.refresh === "function") {
                page.refresh()
                return
            }
        }
    }

    function toast(text) {
        toastText.text = text
        toastBox.opacity = 1
        toastTimer.restart()
    }

    Shortcut {
        sequences: [StandardKey.Refresh]
        enabled: window.currentRoute !== "logs"
        onActivated: window.refreshCurrentPage()
    }

    // --- Session ----------------------------------------------------------------------------------

    LoginDialog {
        id: loginDialog
        onLoggedIn: (accountKey, context, expiresText) => {
            window.signedIn = true
            kube.loadNamespaces()
            window.leaveObjectPages()
            window.refreshCurrentPage()
            window.toast("Signed in for account \"" + accountKey + "\". Session valid until " + expiresText + ".")
        }
    }

    Connections {
        target: kube
        // The first prompt waits for the contexts, so the picker has something in it.
        function onContextsChanged() {
            if (window.loginPromptShown) return
            window.loginPromptShown = true
            Qt.callLater(() => loginDialog.openLogin(kube.currentContext))
        }
        function onContextsFailed(message) {
            messageDialog.show("Cannot read kubeconfig", message + "\n\nKubeWatch reads its clusters from " + kube.kubeconfig
                               + " using kubectl, which must be installed and on the PATH.")
            if (!window.loginPromptShown) {
                window.loginPromptShown = true
                loginDialog.openLogin("")
            }
        }
        function onSessionExpired(accountKey) {
            if (!loginDialog.visible) loginDialog.openRelogin()
        }
        function onNamespacesChanged() {
            if (kube.namespaces.indexOf(window.currentNamespace) < 0 && kube.namespaces.length > 1)
                window.currentNamespace = "All namespaces"
        }
        function onNamespacesFailed(message) {
            window.toast("Could not load namespaces: " + message)
        }
        function onActionFailed(title, message) {
            if (!editDialog.visible) messageDialog.show(title, message)
        }
        function onDeleted(resource, name, ns) { window.toast("Deleted " + resource.replace(/s$/, "") + " " + name + ".") }
        function onRestarted(resource, name, ns) { window.toast("Restarting " + resource.replace(/s$/, "") + " " + name + ".") }
        function onScaled(resource, name, ns, replicas) { window.toast("Scaled " + name + " to " + replicas + " replicas.") }
        function onApplied() { window.toast("Changes applied.") }
        function onSuspendChanged(resource, name, ns, suspended) {
            window.toast((suspended ? "Suspended " : "Resumed ") + "CronJob " + name + ".")
        }
        // The new Job is what one wants to watch next, so its page opens.
        function onJobStarted(jobName, ns, fromResource, fromName) {
            window.toast("Started job " + jobName + ".")
            window.openDetails("jobs", jobName, ns)
        }
    }

    // --- Updates ----------------------------------------------------------------------------------

    Connections {
        target: updateChecker
        function onUpdateAvailable(ver) {
            if (ver.length === 0) {
                if (window.manualUpdateCheck) messageDialog.show("Check for updates", "You already have the latest version.")
                window.manualUpdateCheck = false
                return
            }
            window.manualUpdateCheck = false
            messageDialog.confirm("Update available", "KubeWatch " + ver + " is available. You are running " + appVersion + ".",
                                  "Download", () => Qt.openUrlExternally("https://jensvogt.github.io/kubewatch/"), false)
        }
    }

    function checkForUpdates() {
        window.manualUpdateCheck = true
        updateChecker.checkForUpdates()
    }

    Timer {
        interval: Math.max(3600, appSettings.updateCheckPeriod) * 1000
        running: appSettings.updateCheckPeriod > 0
        repeat: true
        onTriggered: updateChecker.checkForUpdatesNoNotification()
    }
    Component.onCompleted: {
        window.currentRoute = window.initialRoute()
        updateChecker.checkForUpdatesNoNotification()
    }

    // --- Dialogs ----------------------------------------------------------------------------------

    AboutDialog {
        id: aboutDialog
        onCheckForUpdatesRequested: {
            aboutDialog.close()
            window.checkForUpdates()
        }
    }
    MessageDialog { id: messageDialog }
    EditResourceDialog { id: editDialog }
    ScaleDialog { id: scaleDialog }

    // --- Layout -----------------------------------------------------------------------------------

    Row {
        anchors.fill: parent

        SideNav {
            id: sideNav
            height: parent.height
            currentRoute: window.currentRoute
            currentResource: window.currentResource
            onNavigate: (route) => window.navigate(route)
            onAboutRequested: aboutDialog.open()
        }

        Column {
            width: parent.width - sideNav.width
            height: parent.height

            // Top bar: which cluster and namespace everything below is about.
            Rectangle {
                id: topBar
                width: parent.width
                height: 64
                color: "#181b21"

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 28
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    Text { text: "Context"; color: "#9aa1ac"; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    ComboBox {
                        id: contextCombo
                        width: Math.min(520, Math.max(280, topBar.width * 0.32))
                        height: 36
                        model: kube.contexts
                        currentIndex: kube.contexts.indexOf(kube.currentContext)
                        displayText: currentIndex >= 0 ? currentText : "Select a context"
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                        onActivated: (index) => {
                            const wanted = kube.contexts[index]
                            // Snap back to the real current context; switchContext moves it if the
                            // switch goes through.
                            contextCombo.currentIndex = Qt.binding(() => kube.contexts.indexOf(kube.currentContext))
                            window.switchContext(wanted)
                        }
                    }

                    Text {
                        text: "Namespace"
                        color: "#9aa1ac"
                        font.pixelSize: 12
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 12
                    }
                    ComboBox {
                        id: namespaceCombo
                        width: 260
                        height: 36
                        model: kube.namespaces
                        currentIndex: Math.max(0, kube.namespaces.indexOf(window.currentNamespace))
                        enabled: window.loggedIn
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                        onActivated: (index) => {
                            window.currentNamespace = kube.namespaces[index]
                            appSettings.lastNamespace = window.currentNamespace
                            namespaceCombo.currentIndex = Qt.binding(() => Math.max(0, kube.namespaces.indexOf(window.currentNamespace)))
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Button {
                        text: "⟳"
                        flat: true
                        font.pixelSize: 20
                        Material.theme: Material.Dark
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: "Refresh (F5)"
                        onClicked: window.refreshCurrentPage()
                    }
                    Button {
                        text: "⇪"
                        flat: true
                        font.pixelSize: 18
                        Material.theme: Material.Dark
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: "Check for updates"
                        onClicked: window.checkForUpdates()
                    }
                    Button {
                        text: "☰"
                        flat: true
                        font.pixelSize: 16
                        checkable: true
                        checked: appSettings.logPanelVisible
                        Material.theme: Material.Dark
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: appSettings.logPanelVisible ? "Hide the log" : "Show the log"
                        onToggled: appSettings.logPanelVisible = checked
                    }

                    Rectangle {
                        id: accountButton
                        width: 40
                        height: 40
                        radius: 20
                        anchors.verticalCenter: parent.verticalCenter
                        color: accountMouse.containsMouse ? "#3a4763" : (kube.sessionValid ? "#2c3648" : "#3a2a2e")
                        Text {
                            anchors.centerIn: parent
                            text: kube.accountKey.toUpperCase().substring(0, 4)
                            color: kube.sessionValid ? "white" : "#ff6b6b"
                            font.pixelSize: 11
                            font.bold: true
                        }
                        MouseArea {
                            id: accountMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: accountMenu.popup(accountButton, accountButton.width - accountMenu.width, accountButton.height + 6)
                        }

                        Menu {
                            id: accountMenu
                            Material.theme: Material.Dark
                            width: 300

                            MenuItem {
                                enabled: false
                                text: kube.sessionValid ? appSettings.oneLoginUser + " · " + kube.accountKey
                                                        : "No valid session for " + kube.accountKey
                            }
                            MenuItem {
                                enabled: false
                                visible: kube.sessionValid
                                height: visible ? implicitHeight : 0
                                text: "Valid until " + kube.sessionExpiresText
                            }
                            MenuSeparator {}
                            MenuItem {
                                text: "Sign in again…"
                                onTriggered: loginDialog.openLogin(kube.currentContext)
                            }
                            MenuItem {
                                text: "About KubeWatch"
                                onTriggered: aboutDialog.open()
                            }
                        }
                    }
                }

                // Something is in flight: a thin bar rather than the old modal overlay, because
                // nothing here blocks the window any more.
                ProgressBar {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 2
                    indeterminate: true
                    visible: kube.busy
                    Material.accent: "#4f8cff"
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: "#2c313c"
                    visible: !kube.busy
                }
            }

            SplitView {
                width: parent.width
                height: parent.height - topBar.height
                orientation: Qt.Vertical

                handle: Rectangle {
                    implicitHeight: 5
                    color: SplitHandle.pressed ? "#4f8cff" : (SplitHandle.hovered ? "#2c3648" : "#181b21")
                }

                Item {
                    id: pageHost
                    SplitView.fillHeight: true
                    SplitView.minimumHeight: 300

                    OverviewPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "overview"
                        loggedIn: window.loggedIn
                        namespaceName: window.currentNamespace
                        onNavigate: (route) => window.navigate(route)
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                    }

                    Repeater {
                        model: ResourceCatalog.resources
                        ResourceListPage {
                            required property var modelData
                            anchors.fill: parent
                            entry: modelData
                            visible: window.currentRoute === ResourceCatalog.listRoute(modelData.resource)
                            loggedIn: window.loggedIn
                            namespaceName: window.currentNamespace
                            onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                            onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                            onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                        }
                    }

                    PodDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-pods"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "pods" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    DeploymentDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-deployments"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "deployments" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    ReplicaSetDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-replicasets"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "replicasets" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    DaemonSetDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-daemonsets"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "daemonsets" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    CronJobDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-cronjobs"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "cronjobs" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    JobDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-jobs"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "jobs" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    ServiceDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-services"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "services" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    IngressDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-ingresses"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "ingresses" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    NodeDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-nodes"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "nodes" ? window.selectedName : ""
                        namespaceName: ""
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    NamespaceDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-namespaces"
                        loggedIn: window.loggedIn
                        name: window.selectedResource === "namespaces" ? window.selectedName : ""
                        namespaceName: ""
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }
                    GenericDetailsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "details-generic"
                        loggedIn: window.loggedIn
                        resource: window.selectedResource
                        name: ResourceCatalog.detailsRoute(window.selectedResource) === "details-generic" ? window.selectedName : ""
                        namespaceName: window.selectedNamespace
                        onBack: window.backToList()
                        onOpenDetails: (resource, name, ns) => window.openDetails(resource, name, ns)
                        onOpenLogs: (resource, name, ns) => window.openLogs(resource, name, ns)
                        onActionRequested: (action, resource, name, ns, row) => window.handleAction(action, resource, name, ns, row)
                    }

                    LogsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "logs"
                        loggedIn: window.loggedIn
                        resource: window.logsResource
                        name: window.logsName
                        namespaceName: window.logsNamespace
                        onBack: Nav.detailsRoute.length > 0 ? window.navigate(Nav.detailsRoute) : window.backToList()
                    }

                    SettingsPage {
                        anchors.fill: parent
                        visible: window.currentRoute === "settings"
                    }

                    // Brief confirmations (signed in, deleted, scaled) - shown, then gone.
                    Rectangle {
                        id: toastBox
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 24
                        width: Math.min(520, toastText.implicitWidth + 40)
                        height: toastText.implicitHeight + 24
                        radius: 10
                        color: "#2c3648"
                        border.color: "#3a4763"
                        opacity: 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }

                        Text {
                            id: toastText
                            anchors.centerIn: parent
                            width: Math.min(480, implicitWidth)
                            color: "white"
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                        }

                        Timer {
                            id: toastTimer
                            interval: 4000
                            onTriggered: toastBox.opacity = 0
                        }
                    }
                }

                LogPanel {
                    visible: appSettings.logPanelVisible
                    SplitView.preferredHeight: 200
                    SplitView.minimumHeight: 80
                    onHideRequested: appSettings.logPanelVisible = false
                }
            }
        }
    }
}
