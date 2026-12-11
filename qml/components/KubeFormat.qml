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

    // --- Cron schedules ----------------------------------------------------------------------------

    // The allowed values of one cron field ("*/15", "1-5", "MON,WED", ...), as a lookup array, or
    // null if the field cannot be read. `names` maps the month or weekday names to numbers.
    function parseCronField(field, min, max, names) {
        const allowed = []
        for (let i = 0; i <= max; i++) allowed.push(false)
        const value = function (text) {
            const upper = text.toUpperCase()
            if (names && names[upper] !== undefined) return names[upper]
            return /^\d+$/.test(text) ? parseInt(text, 10) : NaN
        }
        for (const part of field.split(",")) {
            const stepParts = part.split("/")
            if (stepParts.length > 2) return null
            const step = stepParts.length === 2 ? parseInt(stepParts[1], 10) : 1
            if (!(step > 0)) return null
            let from = min
            let to = max
            if (stepParts[0] !== "*" && stepParts[0] !== "?") {
                const range = stepParts[0].split("-")
                if (range.length > 2) return null
                from = value(range[0])
                // "5/10" means 5, 15, 25, ... up to the field's maximum.
                to = range.length === 2 ? value(range[1]) : (stepParts.length === 2 ? max : from)
            }
            if (isNaN(from) || isNaN(to) || from < min || to > max || from > to) return null
            for (let v = from; v <= to; v += step) allowed[v] = true
        }
        return allowed
    }

    // The next `count` times (Date objects) a CronJob schedule fires after `after` (a Date, now if
    // left out), computed in UTC. An empty list if the schedule cannot be read.
    function cronNextRuns(expression, count, after) {
        const macros = { "@yearly": "0 0 1 1 *", "@annually": "0 0 1 1 *", "@monthly": "0 0 1 * *",
                         "@weekly": "0 0 * * 0", "@daily": "0 0 * * *", "@midnight": "0 0 * * *",
                         "@hourly": "0 * * * *" }
        let text = String(expression || "").trim()
        // A CRON_TZ=/TZ= prefix inside the schedule is not supported by the CronJob API; skip it.
        if (macros[text.toLowerCase()]) text = macros[text.toLowerCase()]
        const fields = text.split(/\s+/)
        if (fields.length !== 5) return []
        const months = { JAN: 1, FEB: 2, MAR: 3, APR: 4, MAY: 5, JUN: 6, JUL: 7, AUG: 8, SEP: 9, OCT: 10, NOV: 11, DEC: 12 }
        const days = { SUN: 0, MON: 1, TUE: 2, WED: 3, THU: 4, FRI: 5, SAT: 6 }
        const minute = fmt.parseCronField(fields[0], 0, 59)
        const hour = fmt.parseCronField(fields[1], 0, 23)
        const dom = fmt.parseCronField(fields[2], 1, 31)
        const month = fmt.parseCronField(fields[3], 1, 12, months)
        const dow = fmt.parseCronField(fields[4], 0, 7, days)
        if (!minute || !hour || !dom || !month || !dow) return []
        if (dow[7]) dow[0] = true
        // As in cron: when both day fields are restricted, a day matching either one counts.
        const domAny = fields[2] === "*" || fields[2] === "?"
        const dowAny = fields[4] === "*" || fields[4] === "?"
        const dayMatches = function (d) {
            const byDom = dom[d.getUTCDate()]
            const byDow = dow[d.getUTCDay()]
            if (domAny && dowAny) return true
            if (domAny) return byDow
            if (dowAny) return byDom
            return byDom || byDow
        }

        const runs = []
        const t = new Date((after || new Date()).getTime())
        t.setUTCSeconds(0, 0)
        t.setUTCMinutes(t.getUTCMinutes() + 1)
        // Jumps a month, day or hour at a time where those do not match, so even a once-a-year
        // schedule takes a few hundred steps; the limit only guards against "Feb 30th".
        for (let guard = 0; runs.length < count && guard < 100000; guard++) {
            if (!month[t.getUTCMonth() + 1]) {
                t.setUTCMonth(t.getUTCMonth() + 1, 1)
                t.setUTCHours(0, 0, 0, 0)
            } else if (!dayMatches(t)) {
                t.setUTCDate(t.getUTCDate() + 1)
                t.setUTCHours(0, 0, 0, 0)
            } else if (!hour[t.getUTCHours()]) {
                t.setUTCHours(t.getUTCHours() + 1, 0, 0, 0)
            } else if (!minute[t.getUTCMinutes()]) {
                t.setUTCMinutes(t.getUTCMinutes() + 1, 0, 0)
            } else {
                runs.push(new Date(t.getTime()))
                t.setUTCMinutes(t.getUTCMinutes() + 1, 0, 0)
            }
        }
        return runs
    }

    // "in 3h 20m" / "in 45s" for a time ahead.
    function formatIn(date) {
        const secs = Math.max(0, Math.floor((date.getTime() - Date.now()) / 1000))
        if (secs < 60) return "in " + secs + "s"
        if (secs < 3600) return "in " + Math.floor(secs / 60) + "m"
        if (secs < 86400) return "in " + Math.floor(secs / 3600) + "h " + Math.floor((secs % 3600) / 60) + "m"
        return "in " + Math.floor(secs / 86400) + "d " + Math.floor((secs % 86400) / 3600) + "h"
    }

    // How long something ran: from start to end, or to now while it still runs.
    function formatDuration(startTimestamp, endTimestamp) {
        if (!startTimestamp) return "—"
        const start = new Date(startTimestamp).getTime()
        const end = endTimestamp ? new Date(endTimestamp).getTime() : Date.now()
        if (isNaN(start) || isNaN(end)) return "—"
        const secs = Math.max(0, Math.floor((end - start) / 1000))
        if (secs < 60) return secs + "s"
        if (secs < 3600) return Math.floor(secs / 60) + "m " + (secs % 60) + "s"
        if (secs < 86400) return Math.floor(secs / 3600) + "h " + Math.floor((secs % 3600) / 60) + "m"
        return Math.floor(secs / 86400) + "d " + Math.floor((secs % 86400) / 3600) + "h"
    }

    // A Job's state from its raw object: a true Complete/Failed condition decides it, otherwise it
    // is running, suspended or pending.
    function jobState(job) {
        const conditions = fmt.get(job, "status.conditions", [])
        for (const c of conditions)
            if ((c.type === "Complete" || c.type === "Failed") && c.status === "True") return c.type
        if (fmt.get(job, "spec.suspend", false)) return "Suspended"
        if (fmt.get(job, "status.active", 0) > 0) return "Running"
        return "Pending"
    }
}
