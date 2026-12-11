pragma Singleton

import QtQuick

// Where the window is, and how anything that is not the window asks it to go somewhere else.
//
// The routes themselves stay in Main.qml, which owns `currentRoute` and the selection that goes
// with a page. This is only what a page cannot otherwise reach: the current route, the list and
// details page the current one was opened from (for the breadcrumb), and a way to request another.
QtObject {
    id: nav

    // Mirrors the window's currentRoute; Main.qml keeps it in step. Read, never written, elsewhere.
    property string current: ""

    // The list a details (or logs) page was opened from, e.g. "list-pods" - details routes are
    // shared by kind, so the trail back cannot be derived from the route alone.
    property string listRoute: ""
    // The details page the logs page was opened from, and the object's name for its crumb. Empty
    // when the logs were opened straight from a table row.
    property string detailsRoute: ""
    property string detailsLabel: ""

    // Asked for, not done: Main.qml applies it.
    signal requested(string route)

    function go(route) {
        if (route.length > 0 && route !== nav.current)
            nav.requested(route)
    }
}
