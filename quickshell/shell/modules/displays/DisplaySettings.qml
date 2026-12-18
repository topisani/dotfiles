pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import qs.modules.controlcenter
import qs.services
import "model.js" as Model
import "layout.js" as Geometry

// Display settings: arrange, configure, mirror and create outputs. Changes apply live
// and are written to niri's outputs.kdl once confirmed.
Scope {
    id: root

    property var drafts: []
    // What niri has, as far as this window knows.
    property var applied: []
    // State to go back to while a change awaits confirmation, or null.
    property var pending: null
    property int pendingSeconds: 0
    property string selected: ""
    property string message: ""
    property bool identifying: false

    readonly property var current: drafts.find(d => d.name === selected) ?? drafts[0] ?? null
    readonly property bool dirty: JSON.stringify(drafts) !== JSON.stringify(applied)

    function draftFor(o) {
        const d = Model.fromOutput(o, null);
        const saved = Displays.savedOutput(Model.keys(d));
        return Object.assign(Model.fromOutput(o, saved), { mirror: Displays.mirrorSourceOf(o.name) });
    }

    // Pick up added/removed outputs, keeping unapplied edits of the others.
    function sync(reset: bool) {
        const live = [];
        for (let i = 0; i < Niri.outputs.count; i++)
            live.push(Niri.outputs.get(i));
        const fresh = live.map(o => draftFor(o));
        const keep = (list, d) => (!reset && list.find(x => x.name === d.name)) || d;
        drafts = fresh.map(d => keep(drafts, d));
        applied = fresh.map(d => keep(applied, d));
        if (!drafts.some(d => d.name === selected))
            selected = Niri.focusedOutputName || drafts[0]?.name || "";
    }

    function update(name: string, changes) {
        const geometry = ["mode", "scale", "transform", "enabled"].some(k => k in changes);
        drafts = drafts.map(d => d.name === name ? Object.assign(Model.copy(d), changes) : d);
        if (geometry)
            relayout(name);
    }

    // Keep the layout connected and overlap-free after `name` moved or changed size.
    function relayout(name: string) {
        const others = drafts.filter(d => d.enabled && d.name !== name).map(d => Model.rect(d));
        const moved = drafts.find(d => d.name === name);
        let placed = drafts;
        if (moved?.enabled) {
            const r = Geometry.resolve(Model.rect(moved), others);
            placed = drafts.map(d => d.name === name ? Object.assign(Model.copy(d), { x: r.x, y: r.y }) : d);
        }
        const enabled = placed.filter(d => d.enabled);
        const norm = Geometry.normalize(enabled.map(d => Model.rect(d)));
        drafts = placed.map(d => {
            const i = enabled.indexOf(d);
            return i < 0 ? d : Object.assign(Model.copy(d), { x: norm[i].x, y: norm[i].y });
        });
    }

    function transition(from, to) {
        // Enable outputs before disabling others, so niri is never left without one.
        const order = to.slice().sort((a, b) => b.enabled - a.enabled);
        let errors = [];
        for (const d of order) {
            const f = from.find(x => x.name === d.name);
            if (f)
                errors = errors.concat(Model.apply(Niri, f, d));
            if (!f || f.mirror !== d.mirror)
                Displays.setMirror(d.name, d.mirror);
        }
        return errors;
    }

    function apply() {
        const errors = transition(applied, drafts);
        pending = applied;
        applied = drafts;
        pendingSeconds = 15;
        message = errors.length ? "Failed: " + errors.join(", ") : "";
    }

    function keep() {
        const configs = [];
        for (const d of drafts) {
            const keys = Model.keys(d);
            const saved = Displays.savedOutput(keys);
            if (!d.isVirtual || d.persist)
                configs.push({ keys, name: Model.blockName(d), config: Model.toConfig(d, saved) });
            else if (saved?.createVirtual)
                Displays.removeOutput(keys);
        }
        Displays.saveOutputs(configs);
        pending = null;
        message = "Saved to " + Displays.kdlPath.replace(Quickshell.env("HOME"), "~");
    }

    function revert() {
        if (!pending)
            return;
        transition(applied, pending);
        drafts = pending;
        applied = pending;
        pending = null;
        message = "Reverted";
    }

    function close() {
        revert();
        Displays.settingsOpen = false;
    }

    function createVirtual(name: string, width: int, height: int, refresh: int) {
        const created = Niri.createVirtualOutput(name, width, height, refresh);
        message = created ? "Created " + created : "Could not create virtual output";
        if (created)
            selected = created;
    }

    function removeVirtual(d) {
        for (const x of drafts.filter(x => x.mirror === d.name))
            Displays.setMirror(x.name, "");
        Displays.setMirror(d.name, "");
        const keys = Model.keys(d);
        if (Displays.savedOutput(keys)) {
            // niri refuses to remove configured outputs: drop the block, wait for the reload.
            Displays.removeOutput(keys);
            removal.name = d.name;
            removal.tries = 0;
            removal.restart();
        } else {
            message = Niri.removeVirtualOutput(d.name) ? "Removed " + d.name : "Could not remove " + d.name;
        }
    }

    Timer {
        id: removal
        property string name
        property int tries
        interval: 300
        onTriggered: {
            if (Niri.removeVirtualOutput(name))
                root.message = "Removed " + name;
            else if (++tries < 5)
                restart();
            else
                root.message = "Could not remove " + name;
        }
    }

    Connections {
        target: Niri.outputs
        enabled: Displays.settingsOpen
        function onCountChanged() {
            root.sync(false);
        }
    }

    Timer {
        running: root.pending !== null
        interval: 1000
        repeat: true
        onTriggered: {
            if (--root.pendingSeconds <= 0)
                root.revert();
        }
    }

    Timer {
        running: root.identifying
        interval: 2500
        onTriggered: root.identifying = false
    }

    IpcHandler {
        target: "displays"

        function toggle(): void {
            Displays.settingsOpen = !Displays.settingsOpen;
        }
    }

    // Output name on every screen.
    Variants {
        model: root.identifying ? Quickshell.screens : []

        PanelWindow {
            id: identify
            required property var modelData
            screen: modelData
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-identify"
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            color: "transparent"
            implicitWidth: label.implicitWidth + 4 * Config.theme.padding
            implicitHeight: label.implicitHeight + 2 * Config.theme.padding

            Rectangle {
                anchors.fill: parent
                radius: Config.theme.radius
                color: Config.theme.color.surface
                border.width: 2
                border.color: Config.theme.color.active

                Text {
                    id: label
                    anchors.centerIn: parent
                    text: identify.modelData.name
                    color: Config.theme.color.text
                    font.family: Config.theme.font.family
                    font.pointSize: 32
                    font.bold: true
                }
            }
        }
    }

    LazyLoader {
        active: Displays.settingsOpen
        onActiveChanged: if (active) root.sync(true)

        FloatingWindow {
            id: window
            title: "Displays"
            implicitWidth: 760
            implicitHeight: 700
            minimumSize: Qt.size(600, 560)
            color: Config.cc.backgroundColor
            onVisibleChanged: if (!visible) root.close()

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 2 * Config.theme.padding
                spacing: Config.theme.spacing

                OutputCanvas {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 200
                    drafts: root.drafts
                    selected: root.current?.name ?? ""
                    onSelectRequested: name => root.selected = name
                    onMoveRequested: (name, x, y) => {
                        root.update(name, { x, y });
                        root.relayout(name);
                    }
                }

                // All outputs, including disabled ones that aren't on the canvas.
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: root.drafts
                        CCButton {
                            required property var modelData
                            compact: true
                            text: modelData.name + (modelData.enabled ? "" : " (off)")
                            icon: modelData.isVirtual ? "video-display-symbolic" : "computer"
                            iconSize: 16
                            state: modelData.name === root.current?.name
                            onClicked: root.selected = modelData.name
                        }
                    }
                }

                OutputDetails {
                    Layout.fillWidth: true
                    visible: root.current !== null
                    draft: root.current
                    drafts: root.drafts
                    onChangeRequested: changes => root.update(root.current.name, changes)
                    onRemoveRequested: root.removeVirtual(root.current)
                }

                VirtualOutputForm {
                    Layout.fillWidth: true
                    visible: Niri.virtualOutputsSupported
                    onCreateRequested: (name, w, h, r) => root.createVirtual(name, w, h, r)
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Config.theme.color.border
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Config.theme.spacing

                    Text {
                        Layout.fillWidth: true
                        text: root.pending ? `Keep these settings? Reverting in ${root.pendingSeconds}s` : root.message
                        elide: Text.ElideRight
                        color: root.pending ? Config.theme.color.warning : Config.theme.color.textMuted
                        font: Config.cc.fontSmall
                    }

                    CCButton {
                        visible: !root.pending
                        compact: true
                        text: "Identify"
                        onClicked: root.identifying = true
                    }
                    CCButton {
                        visible: !root.pending && root.dirty
                        compact: true
                        text: "Reset"
                        onClicked: {
                            root.drafts = root.applied;
                            root.message = "";
                        }
                    }
                    CCButton {
                        visible: !root.pending
                        compact: true
                        state: root.dirty
                        text: "Apply"
                        onClicked: root.apply()
                    }
                    CCButton {
                        visible: root.pending !== null
                        compact: true
                        text: "Revert"
                        onClicked: root.revert()
                    }
                    CCButton {
                        visible: root.pending !== null
                        compact: true
                        state: true
                        text: "Keep"
                        onClicked: root.keep()
                    }
                }
            }
        }
    }
}
