pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

// Time tracking through the invoice app's API
Singleton {
    id: root

    readonly property string baseUrl: "https://invoice.macaw-torino.ts.net"

    property var running: null
    property var todayEntries: []
    property var recent: []
    property var tasks: []
    property var clients: []
    property var unbilled: []
    property bool reachable: false
    property real now: Date.now()

    readonly property real runningHours: running ? Math.max(0, (now - Date.parse(running.start)) / 3600000) : 0
    readonly property real todayHours: todayEntries.reduce((sum, e) => sum + (e.end ? e.hours : 0), 0) + runningHours

    function formatHours(h: real): string {
        const m = Math.floor(h * 60);
        return Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0");
    }

    function shortHours(h: real): string { return (+h.toFixed(1)) + "h"; }

    // "1.5", "1,5", "1:30" or "90m" -> hours, NaN if invalid
    function parseHours(s: string): real {
        s = s.trim();
        let m = s.match(/^(\d+):(\d{1,2})$/);
        if (m) return +m[1] + m[2] / 60;
        m = s.match(/^(\d+)m$/);
        if (m) return m[1] / 60;
        m = s.match(/^(\d+(?:[.,]\d+)?)h?$/);
        return m ? +m[1].replace(",", ".") : NaN;
    }

    function label(e): string {
        if (e.task) return e.task.name;
        return e.clientKey + (e.project ? "/" + e.project : "") + (e.description ? " · " + e.description : "");
    }

    function request(method: string, path: string, body, cb) {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            root.reachable = xhr.status >= 200 && xhr.status < 300;
            if (!root.reachable) {
                if (xhr.status) console.warn("TimeTracker: " + method + " " + path + " -> " + xhr.status + " " + xhr.responseText);
                return;
            }
            if (cb) cb(JSON.parse(xhr.responseText));
        };
        xhr.open(method, baseUrl + path);
        if (method !== "GET") xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(body === undefined ? null : JSON.stringify(body));
    }

    function isoDate(d): string { return Qt.formatDate(d, "yyyy-MM-dd"); }

    function refresh() {
        now = Date.now();
        const today = isoDate(new Date());
        request("GET", "/api/time/running", undefined, r => root.running = r);
        request("GET", "/api/time?from=" + today + "&to=" + today, undefined, r => root.todayEntries = r);
        request("GET", "/api/tasks?status=open", undefined, r => root.tasks = r);
        request("GET", "/api/clients", undefined, r => root.clients = r);
        request("GET", "/api/time/summary?unbilled=true", undefined, r => root.unbilled = r);
        const since = isoDate(new Date(Date.now() - 14 * 86400000));
        request("GET", "/api/time?from=" + since, undefined, entries => {
            const seen = {};
            root.recent = entries
                .sort((a, b) => Date.parse(b.start) - Date.parse(a.start))
                .filter(e => {
                    const key = [e.clientKey, e.project, e.description, e.task?.id].join("\u0000");
                    if (seen[key]) return false;
                    return seen[key] = true;
                })
                .slice(0, 8);
        });
    }

    // Start a timer like an earlier entry (stops any running one)
    function resume(e) {
        const body = e.task ? { taskId: e.task.id } : { clientKey: e.clientKey, project: e.project };
        body.description = e.description ?? "";
        request("POST", "/api/time", body, () => refresh());
    }

    function startTask(t) {
        request("POST", "/api/time", { taskId: t.id }, () => refresh());
    }

    // New timer, or a finished entry ending now when hours > 0
    function track(clientKey: string, project: string, description: string, hours: real) {
        const body = { clientKey: clientKey, description: description };
        if (project) body.project = project;
        if (hours > 0) {
            body.start = Qt.formatDateTime(new Date(Date.now() - hours * 3600000), "yyyy-MM-dd'T'hh:mm");
            body.hours = hours;
        }
        request("POST", "/api/time", body, () => refresh());
    }

    function stop() {
        request("POST", "/api/time/stop", {}, () => refresh());
    }

    function openBrowser() {
        Quickshell.execDetached(["xdg-open", baseUrl]);
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    Timer {
        interval: 10000
        running: root.running !== null
        repeat: true
        onTriggered: root.now = Date.now()
    }
}
