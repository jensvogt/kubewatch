import QtQuick

// The rounded panel every details page is built from: a title, optional controls on the right of
// it, and a column of content. The same look as euclid-rui's identity/access panels, made reusable
// because a Kubernetes object has many more sections than a euclid one.
//
// Children are laid out top to bottom; give them `width: parent.width` to fill the card.
Rectangle {
    id: root

    property string title: ""
    property string subtitle: ""
    default property alias content: body.data
    // Controls placed at the right of the title row (buttons, a count, a toggle).
    property alias headerContent: headerExtra.data

    width: parent ? parent.width : 400
    height: column.implicitHeight + 40
    radius: 14
    color: "#20242e"
    border.color: "#2c313c"
    border.width: 1

    Column {
        id: column
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 20
        spacing: 14

        Item {
            width: parent.width
            height: Math.max(titleColumn.implicitHeight, headerExtra.implicitHeight)
            visible: root.title.length > 0 || headerExtra.children.length > 0

            Column {
                id: titleColumn
                anchors.left: parent.left
                anchors.right: headerExtra.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    text: root.title
                    color: "white"
                    font.pixelSize: 15
                    font.bold: true
                }
                Text {
                    visible: root.subtitle.length > 0
                    width: parent.width
                    text: root.subtitle
                    color: "#6b7280"
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }

            Row {
                id: headerExtra
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
            }
        }

        Column {
            id: body
            width: parent.width
            spacing: 12
        }
    }
}
