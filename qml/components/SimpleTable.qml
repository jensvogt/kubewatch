import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A plain table for the lists inside a details page - conditions, events, ports, mounts.
// DataTable is for whole-page listings and brings a filter box and a "last updated" footer with it;
// none of that belongs on a page that shows five conditions. Paging does: a table with more rows
// than pageSize shows them a page at a time, with a pager underneath. Column widths are measured
// over all rows, so they stay put while paging.
//
// Columns: [{ title, key, width?, fill?, wrap?, formatter(value, row)?, colorFor(value, row)? }]
//   width: fixed pixel width; fill: takes the remaining space (several share it equally);
//   neither: sized to the widest cell; wrap: long text wraps instead of eliding (fill columns).
Item {
    id: root

    property var columns: []
    property var rows: []
    property string emptyText: "There is nothing to display here."
    property bool rowsClickable: false
    property int columnSpacing: 18

    // Rows per page; 0 shows every row. Defaults to the size set for the resource lists.
    property int pageSize: appSettings.pageSize
    property int pageIndex: 0
    readonly property bool paged: root.pageSize > 0 && root.rows.length > root.pageSize
    readonly property int pageCount: root.paged ? Math.ceil(root.rows.length / root.pageSize) : 1
    readonly property var pageRows: root.paged
                                    ? root.rows.slice(root.pageIndex * root.pageSize, (root.pageIndex + 1) * root.pageSize)
                                    : root.rows

    signal rowClicked(var row)

    // A refresh keeps the page that is open, unless it no longer exists.
    function clampPage() {
        if (root.pageIndex > root.pageCount - 1) root.pageIndex = Math.max(0, root.pageCount - 1)
    }

    property var columnWidths: []

    function cellText(column, row) {
        const v = row[column.key]
        if (column.formatter) return String(column.formatter(v, row))
        return v === undefined || v === null || v === "" ? "—" : String(v)
    }

    function recomputeColumnWidths() {
        let widths = []
        let used = 0
        let fillCount = 0
        for (let i = 0; i < root.columns.length; i++) {
            const col = root.columns[i]
            if (col.fill) {
                widths.push(0)
                fillCount++
                continue
            }
            if (typeof col.width === "number") {
                widths.push(col.width)
                used += col.width
                continue
            }
            headerMetrics.text = col.title
            let maxW = headerMetrics.width
            for (let r = 0; r < root.rows.length; r++) {
                cellMetrics.text = root.cellText(col, root.rows[r])
                maxW = Math.max(maxW, cellMetrics.width)
            }
            const w = Math.min(Math.ceil(maxW) + 12, 420)
            widths.push(w)
            used += w
        }
        if (fillCount > 0) {
            const spacing = Math.max(0, root.columns.length - 1) * root.columnSpacing
            const share = Math.max(120, (root.width - 16 - used - spacing) / fillCount)
            for (let i = 0; i < widths.length; i++)
                if (root.columns[i].fill) widths[i] = share
        }
        root.columnWidths = widths
    }

    onColumnsChanged: recomputeColumnWidths()
    onRowsChanged: { recomputeColumnWidths(); clampPage() }
    onPageSizeChanged: clampPage()
    onWidthChanged: recomputeColumnWidths()
    Component.onCompleted: recomputeColumnWidths()

    TextMetrics { id: headerMetrics; font.pixelSize: 11; font.bold: true }
    TextMetrics { id: cellMetrics; font.pixelSize: 12 }

    implicitHeight: content.implicitHeight
    height: implicitHeight

    Column {
        id: content
        width: parent.width
        spacing: 4

        Text {
            visible: root.rows.length === 0
            text: root.emptyText
            color: "#6b7280"
            font.pixelSize: 12
        }

        Row {
            visible: root.rows.length > 0
            x: 8
            spacing: root.columnSpacing
            Repeater {
                model: root.columns
                Text {
                    required property var modelData
                    required property int index
                    width: root.columnWidths[index] || 0
                    text: modelData.title
                    color: "#6b7280"
                    font.pixelSize: 11
                    font.bold: true
                    elide: Text.ElideRight
                }
            }
        }

        Rectangle {
            visible: root.rows.length > 0
            width: parent.width
            height: 1
            color: "#2c313c"
        }

        Repeater {
            model: root.pageRows
            delegate: Rectangle {
                id: rowItem
                required property var modelData
                width: content.width
                height: cells.implicitHeight + 14
                radius: 6
                color: rowArea.containsMouse && root.rowsClickable ? "#262b35" : "transparent"

                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    hoverEnabled: root.rowsClickable
                    cursorShape: root.rowsClickable ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (root.rowsClickable) root.rowClicked(rowItem.modelData)
                }

                Row {
                    id: cells
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: root.columnSpacing
                    Repeater {
                        model: root.columns
                        Text {
                            required property var modelData
                            required property int index
                            width: root.columnWidths[index] || 0
                            text: root.cellText(modelData, rowItem.modelData)
                            color: modelData.colorFor ? modelData.colorFor(rowItem.modelData[modelData.key], rowItem.modelData)
                                                      : "#c4c9d1"
                            font.pixelSize: 12
                            textFormat: Text.PlainText
                            wrapMode: modelData.wrap ? Text.Wrap : Text.NoWrap
                            elide: modelData.wrap ? Text.ElideNone : Text.ElideRight
                        }
                    }
                }
            }
        }

        Row {
            visible: root.paged
            anchors.right: parent.right
            spacing: 4

            Button {
                text: "« First"
                flat: true
                enabled: root.pageIndex > 0
                Material.theme: Material.Dark
                onClicked: root.pageIndex = 0
            }
            Button {
                text: "‹ Prev"
                flat: true
                enabled: root.pageIndex > 0
                Material.theme: Material.Dark
                onClicked: root.pageIndex = root.pageIndex - 1
            }
            Text {
                text: (root.pageIndex * root.pageSize + 1) + "–"
                      + Math.min((root.pageIndex + 1) * root.pageSize, root.rows.length)
                      + " of " + root.rows.length
                color: "#9aa1ac"
                font.pixelSize: 12
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 6
                rightPadding: 6
            }
            Button {
                text: "Next ›"
                flat: true
                enabled: root.pageIndex < root.pageCount - 1
                Material.theme: Material.Dark
                onClicked: root.pageIndex = root.pageIndex + 1
            }
            Button {
                text: "Last »"
                flat: true
                enabled: root.pageIndex < root.pageCount - 1
                Material.theme: Material.Dark
                onClicked: root.pageIndex = root.pageCount - 1
            }
        }
    }
}
