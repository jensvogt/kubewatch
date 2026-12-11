#pragma once

// Qt includes
#include <QJsonArray>
#include <QString>
#include <QVariantList>

// Turns the raw Kubernetes list responses into the flat rows the QML list pages show - one
// QVariantMap per object, keyed by column. Ported from the former per-resource QTableWidget classes,
// so the columns and the health rules are the ones those tables used.
//
// Every row carries:
//   name, namespace       - identify the object (namespace empty for cluster-scoped kinds)
//   age, ageSeconds       - "5d" for display, seconds for sorting
//   created               - local "yyyy-MM-dd HH:mm:ss"
//   health, healthText    - only for kinds with a traffic light: 0 = error, 1 = warning, 2 = ok,
//                           ordered so an ascending sort puts the worst first
// plus the resource's own columns (see KubeRows.cpp).
namespace KubeRows {
    enum Health { Error = 0, Warning = 1, Ok = 2 };

    // The resources the list pages know how to shape. Anything else is listed with the generic
    // name/age columns.
    bool isKnownResource(const QString &resource);

    // `pods` is only used for "nodes", whose rows sum up the pods scheduled on each node.
    QVariantList toRows(const QString &resource, const QJsonArray &items, const QJsonArray &pods = {});
} // namespace KubeRows
