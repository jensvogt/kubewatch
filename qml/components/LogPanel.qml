import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The application log along the bottom of the window: every kubectl call, REST failure and login
// step, as the old widget version showed it. Keeps the newest 5000 lines.
Rectangle {
    id: root
    color: "#111317"

    property bool autoScroll: true
    readonly property int maxLines: 5000

    signal hideRequested()

    ListModel { id: lines }

    Connections {
        target: logSignaler
        function onNewLog(msg) {
            lines.append({ line: msg })
            if (lines.count > root.maxLines) lines.remove(0, lines.count - root.maxLines)
            if (root.autoScroll) Qt.callLater(list.positionViewAtEnd)
        }
    }

    function allText() {
        let out = []
        for (let i = 0; i < lines.count; i++) out.push(lines.get(i).line)
        return out.join("\n")
    }

    Rectangle { width: parent.width; height: 1; color: "#2c313c" }

    Item {
        id: toolbar
        width: parent.width
        height: 32

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: "Log  ·  " + lines.count + " lines"
            color: "#9aa1ac"
            font.pixelSize: 11
            font.bold: true
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            component ToolButtonText: Button {
                property string tip: ""
                flat: true
                height: 28
                font.pixelSize: 12
                topInset: 0
                bottomInset: 0
                Material.theme: Material.Dark
                ToolTip.visible: hovered && tip.length > 0
                ToolTip.text: tip
                ToolTip.delay: 400
            }

            ToolButtonText {
                text: root.autoScroll ? "⤓ Auto-scroll" : "⤓ Paused"
                tip: "Keep the newest line in view"
                checkable: true
                checked: root.autoScroll
                onToggled: {
                    root.autoScroll = checked
                    if (checked) list.positionViewAtEnd()
                }
            }
            ToolButtonText {
                text: "⧉ Copy"
                tip: "Copy the whole log to the clipboard"
                onClicked: {
                    clipboardHelper.text = root.allText()
                    clipboardHelper.selectAll()
                    clipboardHelper.copy()
                }
            }
            ToolButtonText {
                text: "✕ Clear"
                onClicked: lines.clear()
            }
            ToolButtonText {
                text: "⌄"
                tip: "Hide the log"
                onClicked: root.hideRequested()
            }
        }
    }

    ListView {
        id: list
        anchors.top: toolbar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 16
        anchors.rightMargin: 8
        // Room under the last line, so it does not sit on the window's bottom edge.
        anchors.bottomMargin: 12
        clip: true
        model: lines
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        // Scrolling up to read stops following the tail; scrolling back to the end resumes it.
        onMovementEnded: root.autoScroll = atYEnd

        delegate: Text {
            required property string line
            width: list.width - 12
            text: line
            color: line.indexOf("[error]") >= 0 || line.indexOf("[fatal]") >= 0 ? "#ff6b6b"
                   : line.indexOf("[warn]") >= 0 ? "#ffb545"
                   : line.indexOf("[debug]") >= 0 ? "#6b7280" : "#c4c9d1"
            font.family: "Consolas"
            font.pixelSize: 11
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }
    }

    TextEdit {
        id: clipboardHelper
        visible: false
    }
}
