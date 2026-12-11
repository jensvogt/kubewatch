import QtQuick

Column {
    id: root
    property string label: ""
    property string value: ""
    // Shows a small clipboard icon that copies "value" on click - opt-in since most callers
    // (names, dates, regions) have no reason to be copied.
    property bool copyable: false
    // Wraps instead of eliding - for values that are lists (labels, annotations, images), one per
    // line. Long single tokens still break anywhere rather than run off the card.
    property bool multiline: false
    // Monospace, for values that are code-like (commands, YAML, env assignments).
    property bool monospace: false
    spacing: 1

    Text { text: root.label; color: "#6b7280"; font.pixelSize: 10 }

    Row {
        id: valueRow
        width: root.width
        spacing: 6

        Text {
            id: valueText
            // Hugs the text's natural width so the icon sits right next to it; only capped down
            // (triggering elide) if the value is too long to fit the field's allotted width.
            width: root.multiline
                   ? root.width - (root.copyable ? copyIcon.implicitWidth + valueRow.spacing : 0)
                   : Math.min(implicitWidth, root.width - (root.copyable ? copyIcon.implicitWidth + valueRow.spacing : 0))
            text: root.value.length > 0 ? root.value : "—"
            color: "#c4c9d1"
            font.pixelSize: 13
            font.family: root.monospace ? "Consolas" : defaultFont.font.family
            elide: root.multiline ? Text.ElideNone : Text.ElideMiddle
            wrapMode: root.multiline ? Text.WrapAnywhere : Text.NoWrap
            textFormat: Text.PlainText
        }

        Text {
            id: copyIcon
            visible: root.copyable
            text: copyArea.containsMouse ? "✓" : "⧉"
            color: copyArea.containsMouse ? "#4cd97b" : "#6b7280"
            font.pixelSize: 13
            anchors.verticalCenter: valueText.verticalCenter

            MouseArea {
                id: copyArea
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    clipboardHelper.text = root.value
                    clipboardHelper.selectAll()
                    clipboardHelper.copy()
                }
            }
        }
    }

    // Only read for its default font family, so the value can switch back from monospace.
    Text { id: defaultFont; visible: false }

    // Hidden TextEdit is the standard QML idiom for clipboard access - TextEdit.copy() reaches
    // the system clipboard directly, with no extra import needed beyond plain QtQuick.
    TextEdit {
        id: clipboardHelper
        visible: false
        text: ""
    }
}
