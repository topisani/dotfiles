pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services as Services
import "match.js" as Match

// Result sources and ranking for the launcher: niri windows, desktop applications (and
// their actions), system commands and a qalc calculator. Results are plain objects:
// { kind, key, title, subtitle, icon, score, ... }, activated with activate().
Scope {
    id: root

    property string query
    // "all" or "windows"
    property string mode: "all"
    // The window focused before the launcher took keyboard focus (niri then reports none).
    property var currentWindow: null
    // While the launcher is open; the qalc session lives only that long.
    property bool active: false
    // { entry, query }: an app whose actions are listed instead of the search results.
    property var menu: null

    function openMenu(entry) {
        menu = { entry, query };
        query = "";
    }
    function closeMenu() {
        const q = menu.query;
        menu = null;
        query = q;
    }

    readonly property string home: Quickshell.env("HOME")
    readonly property string trimmed: query.trim()

    readonly property var results: menu ? menuResults(trimmed, menu.entry) : compute(trimmed, mode, windows, focusTimes, store.usage, calc)

    // --- Windows, most recently focused first ---------------------------------------

    // window id -> focus time. Seeded from niri's focus timestamps at startup (all older
    // than live updates), then tracked from focus changes.
    property var focusTimes: ({})

    readonly property var windows: {
        const list = [];
        for (let i = 0; i < windowObjs.count; i++)
            list.push(windowObjs.objectAt(i));
        return list.filter(w => w);
    }

    Instantiator {
        id: windowObjs
        model: Services.Niri.windows
        delegate: QtObject {
            required property var model
            required property string title
            required property string appId
            required property string iconPath
            required property bool isFocused
            readonly property var wid: model.id
        }
    }

    Connections {
        target: Services.Niri
        function onFocusedWindowChanged() {
            const w = Services.Niri.focusedWindow;
            if (w)
                root.focusTimes = Object.assign({}, root.focusTimes, { [w.id]: Date.now() });
        }
    }

    Process {
        running: true
        command: ["niri", "msg", "--json", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seeded = {};
                for (const w of JSON.parse(text || "[]")) {
                    const t = w.focus_timestamp;
                    if (t)
                        seeded[w.id] = t.secs * 1000 + t.nanos / 1e6 - 1e13;
                }
                root.focusTimes = Object.assign(seeded, root.focusTimes);
            }
        }
    }

    // --- Frecency -----------------------------------------------------------------

    FileView {
        path: Quickshell.statePath("launcher.json")
        preload: true
        atomicWrites: true
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: store
            // key -> { score, last }
            property var usage: ({})
        }
    }

    function bump(key: string) {
        store.usage = Object.assign({}, store.usage, { [key]: Match.bump(store.usage[key], Date.now()) });
    }

    // --- Calculator (qalc) ----------------------------------------------------------

    // Expressions need a digit (or a leading "=") so plain words aren't read as units.
    readonly property string calcExpr: mode !== "windows" && !menu && (/\d/.test(trimmed) || trimmed.startsWith("=")) ? trimmed.replace(/^=\s*/, "") : ""
    property var calc: ({ expr: "", result: "" })
    // Started on the first expression, stopped when the launcher closes.
    property bool qalcWanted: false

    onActiveChanged: if (!active) {
        qalcWanted = false;
        menu = null;
    }
    onCalcExprChanged: if (calcExpr) {
        qalcWanted = true;
        calcDebounce.restart();
    }

    Timer {
        id: calcDebounce
        interval: 30
        onTriggered: qalc.send(root.calcExpr)
    }

    // An interactive qalc session fed one expression per line. It echoes each input as
    // "> expr", followed by the result.
    Process {
        id: qalc
        running: root.active && root.qalcWanted
        command: ["qalc", "-t", "-s", "color 0"]
        stdinEnabled: true
        property var sent: []
        property string current

        function send(expr: string) {
            if (!running || !expr || expr === root.calc.expr || expr === sent[sent.length - 1])
                return;
            sent.push(expr);
            write(expr + "\n");
        }

        onStarted: send(root.calcExpr)
        onRunningChanged: if (!running) {
            sent = [];
            current = "";
        }

        stdout: SplitParser {
            onRead: line => {
                const result = line.trim();
                if (result.startsWith(">")) {
                    qalc.current = qalc.sent.shift() ?? "";
                    return;
                }
                if (result && qalc.current)
                    // Currencies come out at full precision ("$115.6100000"): drop trailing decimal zeros.
                    root.calc = { expr: qalc.current, result: result.replace(/(\.\d*?)0+(?!\d)/g, "$1").replace(/\.(?!\d)/g, "") };
            }
        }
    }

    // --- Commands -------------------------------------------------------------------

    function niriAction(...args) {
        Quickshell.execDetached(["niri", "msg", "action", ...args]);
    }
    function shellIpc(fn: string) {
        Quickshell.execDetached(["quickshell", "ipc", "--pid", String(Quickshell.processId), "call", "shell", fn]);
    }

    // `destructive` commands only show for strong matches, never as a fuzzy accident.
    readonly property var commands: [
        { id: "lock", name: "Lock Screen", icon: "system-lock-screen", keywords: "lock", run: () => Quickshell.execDetached([home + "/.bin/lockscreen"]) },
        { id: "suspend", name: "Suspend", icon: "system-suspend", keywords: "sleep", run: () => Quickshell.execDetached(["systemctl", "suspend"]) },
        { id: "logout", name: "Log Out", icon: "system-log-out", keywords: "quit exit niri logout", destructive: true, run: () => niriAction("quit", "--skip-confirmation") },
        { id: "poweroff", name: "Power Off", icon: "system-shutdown", keywords: "shutdown", destructive: true, run: () => Quickshell.execDetached(["systemctl", "poweroff"]) },
        { id: "reboot", name: "Reboot", icon: "system-reboot", keywords: "restart", destructive: true, run: () => Quickshell.execDetached(["systemctl", "reboot"]) },
        { id: "monitors-off", name: "Turn Off Monitors", icon: "video-display", keywords: "screen dpms power", run: () => niriAction("power-off-monitors") },
        { id: "displays", name: "Display Settings", icon: "preferences-desktop-display", keywords: "monitor output screen resolution", run: () => Services.Displays.settingsOpen = true },
        { id: "bar", name: "Toggle Bar", icon: "view-visible", keywords: "panel hide show", run: () => shellIpc("toggleBar") },
        { id: "cc", name: "Control Center", icon: "preferences-system", keywords: "settings quick", run: () => shellIpc("toggleCC") },
        { id: "overview", name: "Overview", icon: "view-grid", keywords: "workspaces expose", run: () => niriAction("toggle-overview") },
        { id: "screenshot", name: "Screenshot", icon: "camera-photo", keywords: "capture region", run: () => niriAction("screenshot") },
        { id: "screenshot-screen", name: "Screenshot Screen", icon: "camera-photo", keywords: "capture monitor", run: () => niriAction("screenshot-screen") },
        { id: "screenshot-window", name: "Screenshot Window", icon: "camera-photo", keywords: "capture", run: () => niriAction("screenshot-window") },
        { id: "reload-niri", name: "Reload Niri Config", icon: "view-refresh", keywords: "kdl", run: () => niriAction("load-config-file") },
    ]

    // --- Ranking --------------------------------------------------------------------

    function appKey(entry, appId) {
        return "app:" + (entry?.id ?? appId);
    }

    function appMatch(q, e) {
        return Math.max(Match.score(q, e.name), 0.85 * Match.score(q, e.genericName), 0.75 * Match.score(q, e.keywords.join(" ")), 0.7 * Match.score(q, e.id));
    }

    function appItem(e, score) {
        return { kind: "app", key: appKey(e), title: e.name, subtitle: e.genericName || e.comment, icon: e.icon, entry: e, score };
    }

    // An app's own launch entry followed by its desktop actions.
    function menuResults(q, e) {
        const items = [{ kind: "app", key: appKey(e), title: "Launch", subtitle: e.name, icon: e.icon, entry: e }]
            .concat(e.actions.map(a => ({ kind: "action", key: "action:" + e.id + "/" + a.id, title: a.name, subtitle: e.name, icon: a.icon || e.icon, action: a })));
        return q ? items.filter(i => Match.score(q, i.title) > 0) : items;
    }

    function compute(q, mode, windows, focusTimes, use, calc) {
        const now = Date.now();
        const frec = key => Match.frecency(use[key], now);
        const apps = DesktopEntries.applications.values.filter(e => !e.noDisplay);

        // Most recently focused first; the current window last, so the top entry of an empty
        // query switches back to the previous window.
        const last = w => w.wid === root.currentWindow ? 1 : 0;
        const mru = windows.slice().sort((a, b) => last(a) - last(b) || (focusTimes[b.wid] ?? 0) - (focusTimes[a.wid] ?? 0));
        const out = [];
        const winApps = {};

        mru.forEach((w, rank) => {
            const entry = DesktopEntries.heuristicLookup(w.appId);
            const appName = entry?.name ?? w.appId;
            const key = appKey(entry, w.appId);
            let score = 1 / (1 + rank);
            if (q) {
                // Whatever finds the app finds its windows too.
                const m = Math.max(entry ? appMatch(q, entry) : 0, 0.9 * Match.score(q, w.title), 0.8 * Match.score(q, w.appId));
                if (!m)
                    return;
                // Among equal matches the more recent window wins.
                score = m * Match.boost(frec(key)) + 0.05 / (1 + rank);
            }
            winApps[key] = true;
            out.push({ kind: "window", key, title: w.title || appName, subtitle: appName, icon: w.iconPath || entry?.icon || w.appId, id: w.wid, entry, score });
        });

        if (mode === "windows")
            return q ? out.sort((a, b) => b.score - a.score) : out;

        if (!q) {
            // Frecent apps and commands below the windows.
            const recent = [];
            for (const e of apps) {
                const f = frec(appKey(e));
                if (f > 0.05)
                    recent.push(appItem(e, -1 / (1 + f)));
            }
            for (const c of commands) {
                const f = frec("cmd:" + c.id);
                if (f > 0.05)
                    recent.push({ kind: "command", key: "cmd:" + c.id, title: c.name, icon: c.icon, command: c, score: -1 / (1 + f) });
            }
            recent.sort((a, b) => b.score - a.score);
            return out.slice(0, 8).concat(recent.slice(0, 10));
        }

        for (const e of apps) {
            const m = appMatch(q, e);
            if (m)
                out.push(appItem(e, m * Match.boost(frec(appKey(e)))));
            for (const a of e.actions) {
                const m = Match.score(q, e.name + " " + a.name);
                if (m >= 0.6)
                    out.push({ kind: "action", key: "action:" + e.id + "/" + a.id, title: a.name, subtitle: e.name, icon: a.icon || e.icon, action: a, score: 0.8 * m * Match.boost(frec("action:" + e.id + "/" + a.id)) });
            }
        }

        for (const c of commands) {
            const name = Match.score(q, c.name), kw = Match.score(q, c.keywords);
            const m = Math.max(name, 0.8 * kw);
            if (m && (!c.destructive || (q.length >= 3 && Math.max(name, kw) >= 0.8)))
                out.push({ kind: "command", key: "cmd:" + c.id, title: c.name, icon: c.icon, command: c, score: (c.destructive ? 0.8 : 0.95) * m * Match.boost(frec("cmd:" + c.id)) });
        }

        const expr = q.replace(/^=\s*/, "");
        if (calc.expr === expr && calc.result && calc.result.replace(/\s/g, "") !== expr.replace(/\s/g, "")) {
            // Expressions that start like math go first; "2fa"-style names stay above.
            const mathy = /^[=\d.(+\-√]/.test(q) || /^\w+\(/.test(q);
            out.push({ kind: "calc", key: "calc", title: calc.result, subtitle: expr, icon: "accessories-calculator", score: mathy ? 100 : 0.5 });
        }

        out.sort((a, b) => b.score - a.score);
        // An open window is the better answer than launching another instance, which sits
        // right below the app's best window (above its other windows).
        for (const app of out.filter(r => r.kind === "app" && winApps[r.key] !== undefined)) {
            out.splice(out.indexOf(app), 1);
            out.splice(out.findIndex(r => r.kind === "window" && r.key === app.key) + 1, 0, app);
        }
        return out.slice(0, 50);
    }

    // --- Activation -----------------------------------------------------------------

    // Each launch gets its own systemd scope, named per the XDG/systemd convention
    // app-<launcher>-<app id>-<random>.scope, so apps are tracked, killed and OOM-handled
    // separately from quickshell and each other. `id` defaults to the executable's name.
    function launch(command, workingDirectory, id) {
        if (workingDirectory)
            command = ["sh", "-c", 'cd "$0" && exec "$@"', workingDirectory, ...command];
        const appId = (id || command.find(a => !a.startsWith("-") && a !== "sh") || "app").split("/").pop();
        // systemd-escape: "-" separates the name's fields, other unsafe characters become \xNN
        const escaped = appId.replace(/[^a-zA-Z0-9:_.]/g, c => "\\x" + c.charCodeAt(0).toString(16).padStart(2, "0"));
        const unit = `app-quickshell-${escaped}-${Math.random().toString(16).slice(2, 10)}.scope`;
        // Through niri, so apps get the compositor's environment rather than quickshell's.
        niriAction("spawn", "--", "systemd-run", "--user", "--scope", "--quiet", "--collect", "--slice=app-graphical.slice", `--unit=${unit}`, "--", ...command);
    }

    function launchEntry(e) {
        launch(e.runInTerminal ? ["ghostty", "-e", ...e.command] : e.command, e.workingDirectory, e.id);
        bump(appKey(e));
    }

    // `alt` (shift+enter) is the alternative: a new instance for windows, the actions
    // menu for apps, Qalculate for the calculator. Returns true to keep the launcher open.
    function activate(item, alt: bool): bool {
        switch (item.kind) {
        case "window":
            if (alt && item.entry)
                launchEntry(item.entry);
            else
                Services.Niri.focusWindow(item.id);
            break;
        case "app":
            if (alt && !menu && item.entry.actions.length) {
                openMenu(item.entry);
                return true;
            }
            launchEntry(item.entry);
            return false;
        case "action":
            launch(item.action.command, "");
            break;
        case "command":
            item.command.run();
            break;
        case "calc":
            if (alt)
                launch(["qalculate-qt", item.subtitle], "");
            else
                Quickshell.execDetached(["wl-copy", "--", item.title]);
            return false;
        }
        bump(item.key);
        return false;
    }
}
