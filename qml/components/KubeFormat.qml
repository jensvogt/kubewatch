pragma Singleton
import QtQuick

// Formatting for raw Kubernetes objects on the details pages - the JavaScript twin of
// utils/KubeFormat.cpp, which shapes the list rows on the C++ side. Kept to the same rules so a
// value reads the same in a table and on the page it drills into.
QtObject {
    id: fmt

    readonly property color okColor: "#4cd97b"
    readonly property color warningColor: "#ffb545"
    readonly property color errorColor: "#ff6b6b"
    readonly property color mutedColor: "#6b7280"

    // Safe nested access: get(pod, "status.containerStatuses", []) never throws on a missing level.
    function get(obj, path, fallback) {
        let at = obj
        const parts = path.split(".")
        for (let i = 0; i < parts.length; i++) {
            if (at === undefined || at === null || typeof at !== "object") return fallback
            at = at[parts[i]]
        }
        return at === undefined || at === null ? fallback : at
    }

    function computeAge(timestamp) {
        if (!timestamp) return "—"
        const created = new Date(timestamp)
        if (isNaN(created.getTime())) return "—"
        const secs = Math.max(0, Math.floor((Date.now() - created.getTime()) / 1000))
        if (secs < 60) return secs + "s"
        if (secs < 3600) return Math.floor(secs / 60) + "m"
        if (secs < 86400) return Math.floor(secs / 3600) + "h"
        return Math.floor(secs / 86400) + "d"
    }

    function formatCreated(timestamp) {
        if (!timestamp) return "—"
        const date = new Date(timestamp)
        if (isNaN(date.getTime())) return String(timestamp)
        return Qt.formatDateTime(date, "yyyy-MM-dd HH:mm:ss")
    }

    // "500m" or "2" -> millicores.
    function parseCpuMillis(value) {
        if (!value) return 0
        const s = String(value)
        if (s.endsWith("m")) return parseInt(s.slice(0, -1), 10) || 0
        const cores = parseFloat(s)
        return isNaN(cores) ? 0 : Math.round(cores * 1000)
    }

    function formatCpuMillis(millis) {
        return millis % 1000 === 0 ? String(millis / 1000) : millis + "m"
    }

    // "128Mi", "2Gi", "512k", "1288490188800m" (milli-bytes), plain bytes -> bytes.
    function parseMemoryBytes(value) {
        if (!value) return 0
        const s = String(value)
        const suffixes = [["Ki", 1024], ["Mi", 1024 * 1024], ["Gi", 1024 * 1024 * 1024], ["Ti", 1024 * 1024 * 1024 * 1024],
                          ["K", 1e3], ["k", 1e3], ["M", 1e6], ["G", 1e9], ["T", 1e12]]
        for (const [suffix, factor] of suffixes) {
            if (s.endsWith(suffix)) return parseFloat(s.slice(0, -suffix.length)) * factor
        }
        // DecimalSI can serialise memory at milli scale - how the API server chose to print it.
        if (s.endsWith("m")) return parseFloat(s.slice(0, -1)) / 1000
        const bytes = parseFloat(s)
        return isNaN(bytes) ? 0 : bytes
    }

    // Whichever of Ki/Mi/Gi keeps the number readable.
    function formatMemoryBytes(bytes) {
        const ki = 1024, mi = ki * 1024, gi = mi * 1024
        if (bytes >= gi) return (bytes / gi).toFixed(1) + " Gi"
        if (bytes >= mi) return (bytes / mi).toFixed(0) + " Mi"
        if (bytes >= ki) return (bytes / ki).toFixed(0) + " Ki"
        return String(Math.round(bytes))
    }

    function formatMemoryGiB(bytes) {
        return (bytes / (1024 * 1024 * 1024)).toFixed(1) + " Gi"
    }

    // Succeeded/Failed pods linger in the API without holding node resources; resource sums leave
    // them out, as `kubectl describe node` does.
    function isTerminatedPodPhase(phase) {
        return phase === "Succeeded" || phase === "Failed"
    }

    // {a: "1", b: "2"} -> "a: 1\nb: 2", or "—" when empty.
    function joinKeyValues(obj) {
        if (!obj) return "—"
        const keys = Object.keys(obj)
        if (keys.length === 0) return "—"
        return keys.sort().map(k => k + ": " + obj[k]).join("\n")
    }

    // {cpu: "500m", memory: "1288490188800m"} -> "cpu: 500m, memory: 1.2 Gi".
    function formatResourceList(resources) {
        if (!resources) return "—"
        const keys = Object.keys(resources)
        if (keys.length === 0) return "—"
        return keys.map(k => k + ": " + (k === "memory" ? fmt.formatMemoryBytes(fmt.parseMemoryBytes(resources[k])) : resources[k]))
                   .join(", ")
    }

    function formatProbeEndpoint(probe) {
        if (!probe) return "—"
        if (probe.httpGet) {
            const host = probe.httpGet.host ? probe.httpGet.host : "[Pod IP]"
            return "HTTP GET " + host + ":" + probe.httpGet.port + (probe.httpGet.path || "")
        }
        if (probe.tcpSocket) return "TCP " + probe.tcpSocket.port
        if (probe.exec) return "Exec: " + (probe.exec.command || []).join(" ")
        if (probe.grpc) return "gRPC " + probe.grpc.port
        return "—"
    }

    function findByName(array, name) {
        if (!array) return ({})
        for (let i = 0; i < array.length; i++)
            if (array[i].name === name) return array[i]
        return ({})
    }

    // [type, source name] of a pod volume.
    function volumeSourceInfo(volume) {
        if (!volume) return ["—", "—"]
        if (volume.emptyDir) return ["EmptyDir", "—"]
        if (volume.secret) return ["Secret", volume.secret.secretName]
        if (volume.configMap) return ["ConfigMap", volume.configMap.name]
        if (volume.persistentVolumeClaim) return ["PersistentVolumeClaim", volume.persistentVolumeClaim.claimName]
        if (volume.projected) return ["Projected", "—"]
        if (volume.hostPath) return ["HostPath", volume.hostPath.path]
        return ["—", "—"]
    }

    // A container's environment as "KEY=value" lines; references are shown by source, never resolved.
    function envLines(container) {
        const lines = []
        for (const env of (container && container.env) || []) {
            if (env.value !== undefined) lines.push(env.name + "=" + env.value)
            else if (env.valueFrom) {
                const from = env.valueFrom
                if (from.secretKeyRef) lines.push(env.name + "=<secret:" + from.secretKeyRef.name + ">")
                else if (from.configMapKeyRef) lines.push(env.name + "=<configmap:" + from.configMapKeyRef.name + ">")
                else if (from.fieldRef) lines.push(env.name + "=<field:" + from.fieldRef.fieldPath + ">")
                else lines.push(env.name + "=<from>")
            } else lines.push(env.name + "=")
        }
        return lines
    }

    // Selector/matchLabels object -> "a=1,b=2", the form a labelSelector query takes.
    function selectorString(matchLabels) {
        if (!matchLabels) return ""
        return Object.keys(matchLabels).map(k => k + "=" + matchLabels[k]).join(",")
    }

    // Traffic-light colour for KubeRows' health values: 0 = error, 1 = warning, 2 = ok.
    function healthColor(health) {
        if (health === 0) return fmt.errorColor
        if (health === 1) return fmt.warningColor
        if (health === 2) return fmt.okColor
        return fmt.mutedColor
    }

    // Colour for a free-form status word ("Running", "Failed", "True", "Ready", ...).
    function statusColor(status) {
        const s = String(status || "")
        if (["Running", "Ready", "True", "Active", "Bound", "Complete", "Succeeded", "Normal", "Available"].indexOf(s) >= 0)
            return fmt.okColor
        if (["Pending", "Terminating", "Unknown", "Suspended", "Warning", "ContainerCreating"].indexOf(s) >= 0)
            return fmt.warningColor
        if (s.length === 0) return fmt.mutedColor
        if (["False", "Failed", "NotReady", "Error", "CrashLoopBackOff", "ImagePullBackOff", "ErrImagePull", "OOMKilled"].indexOf(s) >= 0)
            return fmt.errorColor
        return "#c4c9d1"
    }
}
