import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// "Overview › Pods › my-pod" at the top of every page, each step but the last a way back.
//
// The trail is worked out from the current route (Nav.current) and the catalog; a details page only
// says what its own crumb reads (`leaf`, usually the object's name).
Item {
    id: root

    // The last crumb's text, when the route's own label is not what it should say.
    property string leaf: ""

    function routeLabel(route) {
        if (route === "overview") return "Overview"
        if (route === "settings") return "Settings"
        if (route.indexOf("list-") === 0) {
            const entry = ResourceCatalog.byResource(route.substring(5))
            return entry ? entry.title : route
        }
        return ""
    }

    readonly property var crumbs: {
        const route = Nav.current
        const trail = []
        const home = { label: "Overview", action: () => Nav.go("overview") }
        if (route === "overview") return [{ label: "Overview" }]
        trail.push(home)

        if (route === "settings" || route.indexOf("list-") === 0) {
            trail.push({ label: root.routeLabel(route) })
            return trail
        }

        // Details and logs: back through the list they were opened from.
        if (Nav.listRoute.length > 0) {
            const listRoute = Nav.listRoute
            trail.push({ label: root.routeLabel(listRoute), action: () => Nav.go(listRoute) })
        }
        if (route === "logs") {
            if (Nav.detailsRoute.length > 0) {
                const detailsRoute = Nav.detailsRoute
                trail.push({ label: Nav.detailsLabel, action: () => Nav.go(detailsRoute) })
            }
            trail.push({ label: root.leaf.length > 0 ? root.leaf : "Logs" })
            return trail
        }
        trail.push({ label: root.leaf })
        return trail
    }

    implicitHeight: Math.max(20, crumbRow.implicitHeight)
    height: implicitHeight

    Row {
        id: crumbRow
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Repeater {
            model: root.crumbs

            delegate: Row {
                id: segment
                required property var modelData
                required property int index

                spacing: 8

                readonly property bool linked: !!segment.modelData.action && segment.index < root.crumbs.length - 1

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: segment.index > 0
                    text: "›"
                    color: "#4a5160"
                    font.pixelSize: 13
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: segment.modelData.label
                    color: !segment.linked ? "#e5e7eb" : (segmentArea.containsMouse ? "#4f8cff" : "#9aa1ac")
                    font.pixelSize: 13
                    font.bold: segment.index === root.crumbs.length - 1
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, 420)

                    MouseArea {
                        id: segmentArea
                        anchors.fill: parent
                        anchors.margins: -4
                        enabled: segment.linked
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: segment.modelData.action()
                    }
                }
            }
        }
    }
}
