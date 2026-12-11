import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The navigation on the left: Overview, one foldable group per resource category (built from
// ResourceCatalog), and Settings. Folds down to its icons like euclid-rui's; a folded group pops its
// entries out in a menu beside the icon.
Rectangle {
    id: root
    color: "#181b21"

    readonly property bool collapsed: appSettings.sideNavCollapsed
    readonly property int expandedWidth: 230
    readonly property int collapsedWidth: 64
    width: root.collapsed ? root.collapsedWidth : root.expandedWidth
    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    clip: true

    property string currentRoute: "overview"
    // The resource whose list or details page is showing, so its entry stays selected on a
    // details page too.
    property string currentResource: ""

    readonly property var groupIcons: ({ "Workloads": "▣", "Network": "⇄", "Config & Storage": "≡", "Cluster": "⬢" })

    // Groups the user folded shut. All open by default: there are only fourteen entries.
    property var closedGroups: ({})

    signal navigate(string route)
    signal aboutRequested()

    function groupSelected(group) {
        return ResourceCatalog.inGroup(group).some(r => r.resource === root.currentResource)
    }

    Flickable {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: sessionRow.top
        anchors.bottomMargin: 8
        contentHeight: navColumn.implicitHeight + 10
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: navColumn
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 10
            spacing: 16

            Item {
                width: parent.width
                height: 28

                Rectangle {
                    width: 28
                    height: 28
                    radius: 6
                    anchors.verticalCenter: parent.verticalCenter
                    x: root.collapsed ? (parent.width - width) / 2 : parent.width - width - 12
                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    color: collapseMouse.containsMouse ? "#22262f" : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: root.collapsed ? "»" : "«"
                        font.pixelSize: 16
                        color: collapseMouse.containsMouse ? "#4f8cff" : "#9aa1ac"
                    }

                    MouseArea {
                        id: collapseMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: appSettings.sideNavCollapsed = !appSettings.sideNavCollapsed
                    }

                    ToolTip.visible: collapseMouse.containsMouse
                    ToolTip.text: root.collapsed ? "Expand navigation" : "Collapse navigation"
                    ToolTip.delay: 400
                }
            }

            // The mark and the name, and the way to the About box.
            Item {
                anchors.left: parent.left
                anchors.leftMargin: 17
                width: brand.width
                height: brand.height

                Row {
                    id: brand
                    spacing: 10

                    Image {
                        source: "qrc:/KubeWatch/resources/common/kubewatch.png"
                        width: 30
                        height: 30
                        sourceSize.width: 60
                        sourceSize.height: 60
                        fillMode: Image.PreserveAspectFit
                        opacity: brandMouse.containsMouse ? 0.8 : 1.0
                    }
                    Text {
                        text: "KubeWatch"
                        opacity: root.collapsed ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        color: brandMouse.containsMouse ? "#4f8cff" : "white"
                        font.pixelSize: 17
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: brandMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.aboutRequested()
                }
            }

            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: root.collapsed ? 8 : 12
                anchors.rightMargin: root.collapsed ? 8 : 12
                spacing: 4

                NavButton {
                    collapsed: root.collapsed
                    icon: "⌂"
                    label: "Overview"
                    selected: root.currentRoute === "overview"
                    onClicked: root.navigate("overview")
                }

                Repeater {
                    model: ResourceCatalog.groups

                    Column {
                        id: groupColumn
                        required property string modelData
                        readonly property string group: modelData
                        readonly property bool open: !root.closedGroups[group]
                        readonly property bool selected: root.groupSelected(group)
                        width: parent.width
                        spacing: 2

                        Rectangle {
                            width: parent.width
                            height: 44
                            radius: 10
                            color: root.collapsed && groupColumn.selected ? "#2c3648"
                                   : (groupMouse.containsMouse ? "#22262f" : "transparent")
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Rectangle {
                                visible: groupColumn.selected
                                width: 3
                                height: 22
                                radius: 2
                                color: "#4f8cff"
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: root.collapsed ? (parent.width - groupIcon.width) / 2 : 18
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 14

                                Text {
                                    id: groupIcon
                                    text: root.groupIcons[groupColumn.group] || "▤"
                                    font.pixelSize: 16
                                    color: groupColumn.selected ? "#4f8cff" : "#9aa1ac"
                                }
                                Text {
                                    text: groupColumn.group
                                    visible: !root.collapsed
                                    font.pixelSize: 14
                                    color: groupColumn.selected ? "white" : "#c4c9d1"
                                }
                            }

                            Text {
                                visible: !root.collapsed
                                text: groupColumn.open ? "⌄" : "›"
                                color: "#6b7280"
                                font.pixelSize: 12
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            MouseArea {
                                id: groupMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.collapsed) {
                                        groupMenu.popup(parent, parent.width + 6, 0)
                                        return
                                    }
                                    const closed = Object.assign({}, root.closedGroups)
                                    closed[groupColumn.group] = groupColumn.open
                                    root.closedGroups = closed
                                }
                            }

                            ToolTip.visible: root.collapsed && groupMouse.containsMouse && !groupMenu.visible
                            ToolTip.text: groupColumn.group
                            ToolTip.delay: 400

                            Menu {
                                id: groupMenu
                                Material.theme: Material.Dark
                                Material.accent: "#4f8cff"

                                Repeater {
                                    model: ResourceCatalog.inGroup(groupColumn.group)
                                    MenuItem {
                                        required property var modelData
                                        text: modelData.title
                                        checkable: true
                                        checked: root.currentResource === modelData.resource
                                        onTriggered: root.navigate(ResourceCatalog.listRoute(modelData.resource))
                                    }
                                }
                            }
                        }

                        Item {
                            width: parent.width
                            height: entries.height
                            clip: true
                            Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                            Column {
                                id: entries
                                width: parent.width
                                spacing: 2
                                height: groupColumn.open && !root.collapsed ? implicitHeight : 0

                                Repeater {
                                    model: ResourceCatalog.inGroup(groupColumn.group)
                                    SubNavButton {
                                        required property var modelData
                                        label: modelData.title
                                        selected: root.currentResource === modelData.resource
                                        onClicked: root.navigate(ResourceCatalog.listRoute(modelData.resource))
                                    }
                                }
                            }
                        }
                    }
                }

                NavButton {
                    collapsed: root.collapsed
                    icon: "⚙"
                    label: "Settings"
                    selected: root.currentRoute === "settings"
                    onClicked: root.navigate("settings")
                }
            }
        }
    }

    // Which account the current context signs in to, and how long its session has left.
    Row {
        id: sessionRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.collapsed ? 14 : 18
        spacing: 12

        Rectangle {
            width: 36
            height: 36
            radius: 18
            color: kube.sessionValid ? "#2c3648" : "#3a2a2e"
            Text {
                anchors.centerIn: parent
                text: kube.accountKey.toUpperCase().substring(0, 4)
                color: kube.sessionValid ? "white" : "#ff6b6b"
                font.pixelSize: 11
                font.bold: true
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            visible: !root.collapsed
            spacing: 1
            Text {
                text: appSettings.oneLoginUser.length > 0 ? appSettings.oneLoginUser : "Not signed in"
                color: "white"
                font.pixelSize: 13
                elide: Text.ElideRight
                width: root.expandedWidth - 90
            }
            Text {
                text: kube.sessionValid ? "Account " + kube.accountKey + " · until " + kube.sessionExpiresText.substring(11, 16)
                                        : (kube.sessionExpiresText.length > 0 ? "Session expired" : "No session")
                color: kube.sessionValid ? "#9aa1ac" : "#ff6b6b"
                font.pixelSize: 11
            }
        }
    }
}
