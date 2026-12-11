import QtQuick

// A grid of DetailFields - the label/value pairs details pages are mostly made of. Children size
// themselves with `width: parent.cellWidth` (or a multiple of it plus spacing for a wide field).
Grid {
    id: grid
    width: parent ? parent.width : 600
    columns: 3
    columnSpacing: 24
    rowSpacing: 16
    readonly property real cellWidth: (grid.width - (grid.columns - 1) * grid.columnSpacing) / grid.columns
}
