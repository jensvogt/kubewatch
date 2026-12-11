#include <kubectl/KubeRows.h>

#include <utils/KubeFormat.h>

#include <QDateTime>
#include <QHash>
#include <QJsonObject>
#include <QVariantMap>

namespace {
    using KubeRows::Health;

    qint64 ageSeconds(const QString &timestamp) {
        const QDateTime created = QDateTime::fromString(timestamp, Qt::ISODate);
        return created.isValid() ? created.secsTo(QDateTime::currentDateTimeUtc()) : -1;
    }

    // The columns every row has, from the object's metadata.
    QVariantMap baseRow(const QJsonObject &obj) {
        const QJsonObject metadata = obj["metadata"].toObject();
        const QString created = metadata["creationTimestamp"].toString();
        QVariantMap row;
        row["name"] = metadata["name"].toString();
        row["namespace"] = metadata["namespace"].toString();
        row["age"] = KubeFormat::computeAge(created);
        row["ageSeconds"] = ageSeconds(created);
        row["created"] = KubeFormat::formatCreated(created);
        return row;
    }

    void setHealth(QVariantMap &row, const Health health, const QString &text) {
        row["health"] = static_cast<int>(health);
        row["healthText"] = text;
    }

    // --- Pods -----------------------------------------------------------------------------------

    QVariantMap podRow(const QJsonObject &pod) {
        QVariantMap row = baseRow(pod);
        const QJsonObject metadata = pod["metadata"].toObject();
        const QJsonObject status = pod["status"].toObject();

        QString podStatus = status["phase"].toString();
        int restarts = 0;
        int readyContainers = 0;
        const QJsonArray containerStatuses = status["containerStatuses"].toArray();
        for (const auto &containerStatusValue: containerStatuses) {
            const QJsonObject containerStatus = containerStatusValue.toObject();
            restarts += containerStatus["restartCount"].toInt();
            if (containerStatus["ready"].toBool()) {
                ++readyContainers;
            }
            if (const QJsonObject waiting = containerStatus["state"].toObject()["waiting"].toObject(); !waiting.isEmpty()) {
                podStatus = waiting["reason"].toString();
            }
        }
        if (metadata.contains("deletionTimestamp")) {
            podStatus = "Terminating";
        }

        Health health = Health::Ok;
        QString healthText = podStatus == "Succeeded" ? "Completed successfully" : "Running and ready";
        if (podStatus == "Succeeded") {
            // Job/CronJob pods exit after completion, so 0 ready containers is expected.
            health = Health::Ok;
        } else if (podStatus != "Running") {
            health = Health::Error;
            healthText = "Pod is not running";
        } else if (readyContainers != containerStatuses.size()) {
            health = Health::Warning;
            healthText = "Not all containers are ready";
        }

        row["ready"] = QString("%1/%2").arg(readyContainers).arg(containerStatuses.size());
        row["status"] = podStatus;
        row["restarts"] = restarts;
        row["node"] = pod["spec"].toObject()["nodeName"].toString();
        setHealth(row, health, healthText);
        return row;
    }

    // --- Deployments / ReplicaSets ----------------------------------------------------------------

    QVariantMap replicatedRow(const QJsonObject &obj) {
        QVariantMap row = baseRow(obj);
        const int ready = obj["status"].toObject()["readyReplicas"].toInt();
        const int desired = obj["spec"].toObject()["replicas"].toInt(1);

        Health health = Health::Ok;
        QString healthText = "All pods are ready";
        if (desired > 0 && ready == 0) {
            health = Health::Error;
            healthText = "No pods are ready";
        } else if (ready < desired) {
            health = Health::Warning;
            healthText = "Not all pods are ready";
        }

        row["pods"] = QString("%1/%2").arg(ready).arg(desired);
        row["readyReplicas"] = ready;
        row["replicas"] = desired;
        setHealth(row, health, healthText);
        return row;
    }

    // --- Jobs ------------------------------------------------------------------------------------

    QString jobStatus(const QJsonObject &job) {
        QString result = "Running";
        for (const auto &conditionValue: job["status"].toObject()["conditions"].toArray()) {
            if (const QJsonObject condition = conditionValue.toObject(); condition["status"].toString() == "True") {
                result = condition["type"].toString();
            }
        }
        return result;
    }

    // --- CronJobs -------------------------------------------------------------------------------

    QVariantMap cronJobRow(const QJsonObject &cronJob) {
        QVariantMap row = baseRow(cronJob);
        const QJsonObject spec = cronJob["spec"].toObject();
        const QJsonObject status = cronJob["status"].toObject();

        QString schedule = spec["schedule"].toString();
        if (const QString timeZone = spec["timeZone"].toString(); !timeZone.isEmpty()) {
            schedule += " (" + timeZone + ")";
        }
        const bool suspended = spec["suspend"].toBool();
        const QString lastSchedule = status["lastScheduleTime"].toString();
        const QString lastSuccess = status["lastSuccessfulTime"].toString();

        row["schedule"] = schedule;
        row["suspend"] = suspended ? QStringLiteral("Yes") : QStringLiteral("No");
        row["active"] = static_cast<int>(status["active"].toArray().size());
        row["lastSchedule"] = lastSchedule.isEmpty() ? QStringLiteral("never") : KubeFormat::computeAge(lastSchedule) + " ago";
        row["lastScheduleSeconds"] = lastSchedule.isEmpty() ? -1 : ageSeconds(lastSchedule);
        row["lastSuccess"] = lastSuccess.isEmpty() ? QStringLiteral("never") : KubeFormat::computeAge(lastSuccess) + " ago";
        row["lastSuccessSeconds"] = lastSuccess.isEmpty() ? -1 : ageSeconds(lastSuccess);
        if (suspended) setHealth(row, Health::Warning, "CronJob is suspended");
        else setHealth(row, Health::Ok, "Scheduled");
        return row;
    }

    QVariantMap jobRow(const QJsonObject &job) {
        QVariantMap row = baseRow(job);
        const QJsonObject spec = job["spec"].toObject();
        const QString status = jobStatus(job);

        const int running = job["status"].toObject()["active"].toInt();
        const QJsonValue completions = spec["completions"];
        const QJsonValue parallelism = spec["parallelism"];
        const int requestedCount = completions.isDouble() ? completions.toInt() : parallelism.isDouble() ? parallelism.toInt() : -1;
        const QString requested = requestedCount >= 0 ? QString::number(requestedCount) : QStringLiteral("-");

        Health health = Health::Ok;
        if (status == "Failed") {
            health = Health::Error;
        } else if (status == "Complete") {
            // The job's pods have exited after completion, so 0 running is expected.
            health = Health::Ok;
        } else if (status == "Suspended") {
            health = Health::Warning;
        } else if (requestedCount >= 0 && running < requestedCount) {
            health = Health::Warning;
        }

        QString healthText;
        if (status == "Failed") healthText = "Job failed";
        else if (status == "Suspended") healthText = "Job is suspended";
        else if (status == "Complete") healthText = "Completed successfully";
        else healthText = health == Health::Warning ? "Not all pods are running" : "Running as expected";

        row["status"] = status;
        row["pods"] = QString("%1/%2").arg(running).arg(requested);
        setHealth(row, health, healthText);
        return row;
    }

    // --- Services --------------------------------------------------------------------------------

    QVariantMap serviceRow(const QJsonObject &service) {
        QVariantMap row = baseRow(service);
        const QJsonObject spec = service["spec"].toObject();
        row["type"] = spec["type"].toString();
        row["clusterIP"] = spec["clusterIP"].toString();
        QStringList ports;
        for (const auto &portValue: spec["ports"].toArray()) {
            const QJsonObject port = portValue.toObject();
            ports << QString("%1/%2").arg(port["port"].toInt()).arg(port["protocol"].toString("TCP"));
        }
        row["ports"] = ports.join(", ");
        return row;
    }

    // --- Ingresses -------------------------------------------------------------------------------

    QVariantMap ingressRow(const QJsonObject &ingress) {
        QVariantMap row = baseRow(ingress);
        QStringList hosts;
        for (const auto &ruleValue: ingress["spec"].toObject()["rules"].toArray()) {
            if (const QString host = ruleValue.toObject()["host"].toString(); !host.isEmpty()) hosts << host;
        }
        row["hosts"] = hosts.isEmpty() ? QStringLiteral("*") : hosts.join(", ");
        return row;
    }

    // --- Namespaces ------------------------------------------------------------------------------

    QVariantMap namespaceRow(const QJsonObject &ns) {
        QVariantMap row = baseRow(ns);
        row["status"] = ns["status"].toObject()["phase"].toString();
        return row;
    }

    // --- Events ----------------------------------------------------------------------------------

    QVariantMap eventRow(const QJsonObject &event) {
        QVariantMap row = baseRow(event);
        const QJsonObject metadata = event["metadata"].toObject();
        const QJsonObject involvedObject = event["involvedObject"].toObject();
        const QString type = event["type"].toString();

        // Prefer lastTimestamp (classic events), fall back to eventTime (events.k8s.io), then the
        // event's own creation time if neither is set.
        QString lastSeen = event["lastTimestamp"].toString();
        if (lastSeen.isEmpty()) lastSeen = event["eventTime"].toString();
        if (lastSeen.isEmpty()) lastSeen = metadata["creationTimestamp"].toString();

        row["type"] = type;
        row["reason"] = event["reason"].toString();
        row["object"] = involvedObject["kind"].toString() + "/" + involvedObject["name"].toString();
        row["message"] = event["message"].toString();
        row["count"] = event["count"].toInt(1);
        row["lastSeen"] = KubeFormat::computeAge(lastSeen);
        row["lastSeenSeconds"] = ageSeconds(lastSeen);
        setHealth(row, type == "Warning" ? Health::Warning : Health::Ok, type);
        return row;
    }

    // --- Nodes -----------------------------------------------------------------------------------

    QVariantList nodeRows(const QJsonArray &nodes, const QJsonArray &allPods) {
        QHash<QString, int> podCountByNode;
        QHash<QString, qint64> cpuRequestMillisByNode;
        QHash<QString, qint64> cpuLimitMillisByNode;
        QHash<QString, qint64> memoryRequestBytesByNode;
        for (const auto &podValue: allPods) {
            const QJsonObject pod = podValue.toObject();
            const QString nodeName = pod["spec"].toObject()["nodeName"].toString();
            if (nodeName.isEmpty() || KubeFormat::isTerminatedPodPhase(pod["status"].toObject()["phase"].toString())) continue;

            ++podCountByNode[nodeName];
            for (const auto &containerValue: pod["spec"].toObject()["containers"].toArray()) {
                const QJsonObject resources = containerValue.toObject()["resources"].toObject();
                cpuRequestMillisByNode[nodeName] += KubeFormat::parseCpuMillis(resources["requests"].toObject()["cpu"].toString());
                cpuLimitMillisByNode[nodeName] += KubeFormat::parseCpuMillis(resources["limits"].toObject()["cpu"].toString());
                memoryRequestBytesByNode[nodeName] += KubeFormat::parseMemoryBytes(resources["requests"].toObject()["memory"].toString());
            }
        }

        QVariantList rows;
        for (const auto &nodeValue: nodes) {
            const QJsonObject node = nodeValue.toObject();
            QVariantMap row = baseRow(node);
            const QString name = row["name"].toString();
            const QJsonObject status = node["status"].toObject();

            QString readyStatus = "Unknown";
            for (const auto &conditionValue: status["conditions"].toArray()) {
                if (const QJsonObject condition = conditionValue.toObject(); condition["type"].toString() == "Ready") {
                    readyStatus = condition["status"].toString() == "True" ? "Ready" : "NotReady";
                }
            }
            if (node["spec"].toObject()["unschedulable"].toBool()) readyStatus += ",SchedulingDisabled";

            QString internalIp;
            for (const auto &addressValue: status["addresses"].toArray()) {
                if (const QJsonObject address = addressValue.toObject(); address["type"].toString() == "InternalIP") {
                    internalIp = address["address"].toString();
                }
            }

            const int allocatablePods = status["allocatable"].toObject()["pods"].toString().toInt();
            const qint64 cpuCapacityMillis = KubeFormat::parseCpuMillis(status["capacity"].toObject()["cpu"].toString());
            const qint64 cpuRequestMillis = cpuRequestMillisByNode.value(name);

            row["status"] = readyStatus;
            row["version"] = status["nodeInfo"].toObject()["kubeletVersion"].toString();
            row["internalIp"] = internalIp;
            row["cpuRequests"] = KubeFormat::formatCpuMillis(cpuRequestMillis);
            row["cpuLimits"] = KubeFormat::formatCpuMillis(cpuLimitMillisByNode.value(name));
            row["cpuCapacity"] = status["capacity"].toObject()["cpu"].toString();
            row["cpuRequestPercent"] = cpuCapacityMillis > 0 ? static_cast<int>(cpuRequestMillis * 100 / cpuCapacityMillis) : -1;
            row["memoryRequests"] = KubeFormat::formatMemoryBytes(memoryRequestBytesByNode.value(name));
            row["memoryCapacity"] = KubeFormat::formatMemoryBytes(KubeFormat::parseMemoryBytes(status["capacity"].toObject()["memory"].toString()));
            row["pods"] = QString("%1/%2").arg(podCountByNode.value(name)).arg(allocatablePods);
            row["podCount"] = podCountByNode.value(name);
            setHealth(row, readyStatus.startsWith("Ready") ? Health::Ok : Health::Error, readyStatus);
            rows.append(row);
        }
        return rows;
    }
} // namespace

namespace KubeRows {
    bool isKnownResource(const QString &resource) {
        static const QStringList known = {"pods", "deployments", "replicasets", "statefulsets", "daemonsets", "jobs",
                                          "cronjobs",
                                          "services", "ingresses", "configmaps", "secrets", "persistentvolumeclaims",
                                          "nodes", "namespaces", "events"};
        return known.contains(resource);
    }

    QVariantList toRows(const QString &resource, const QJsonArray &items, const QJsonArray &pods) {
        if (resource == "nodes") return nodeRows(items, pods);

        QVariantList rows;
        rows.reserve(items.size());
        for (const auto &value: items) {
            const QJsonObject obj = value.toObject();
            if (resource == "pods") rows.append(podRow(obj));
            else if (resource == "deployments" || resource == "replicasets") rows.append(replicatedRow(obj));
            else if (resource == "jobs") rows.append(jobRow(obj));
            else if (resource == "cronjobs") rows.append(cronJobRow(obj));
            else if (resource == "services") rows.append(serviceRow(obj));
            else if (resource == "ingresses") rows.append(ingressRow(obj));
            else if (resource == "namespaces") rows.append(namespaceRow(obj));
            else if (resource == "events") rows.append(eventRow(obj));
            else rows.append(baseRow(obj));
        }
        return rows;
    }
} // namespace KubeRows
