pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../modules/displays/kdl.js" as Kdl

// Persistent display configuration: output blocks in niri's outputs.kdl (included from
// config.kdl) and output mirroring, which niri lacks and quickshell implements with a
// live screencopy (see modules/displays/Mirrors.qml).
Singleton {
    id: root

    readonly property string kdlPath: Quickshell.env("QS_NIRI_OUTPUTS") || Quickshell.env("HOME") + "/.config/niri/outputs.kdl"

    // Display settings window (modules/displays/DisplaySettings.qml).
    property bool settingsOpen: false

    // [{ source: outputName, target: outputName }]
    readonly property var mirrors: state.mirrors

    function mirrorSourceOf(target: string): string {
        return mirrors.find(m => m.target === target)?.source ?? "";
    }

    function setMirror(target: string, source: string) {
        const list = mirrors.filter(m => m.target !== target && m.source !== target);
        if (source && source !== target)
            list.push({ source, target });
        state.mirrors = list;
    }

    // configs: [{ keys: [connector, description], name: blockName, config: {…} }]
    // See kdl.js for the config fields. Outputs not listed are left untouched.
    function saveOutputs(configs) {
        const doc = Kdl.parse(kdlFile.text());
        for (const c of configs)
            Kdl.setOutput(doc, c.keys, c.name, c.config);
        kdlFile.setText(Kdl.serialize(doc));
    }

    function removeOutput(keys) {
        const doc = Kdl.parse(kdlFile.text());
        Kdl.removeOutput(doc, keys);
        kdlFile.setText(Kdl.serialize(doc));
    }

    // Saved config for an output, or null.
    function savedOutput(keys) {
        return Kdl.findBlock(Kdl.parse(kdlFile.text()), keys)?.config ?? null;
    }

    FileView {
        id: kdlFile
        path: root.kdlPath
        blockLoading: true
        atomicWrites: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    FileView {
        path: Quickshell.statePath("displays.json")
        blockLoading: true
        atomicWrites: true
        watchChanges: true
        printErrors: false
        onAdapterUpdated: writeAdapter()
        onFileChanged: reload()

        adapter: JsonAdapter {
            id: state
            property var mirrors: []
        }
    }
}
