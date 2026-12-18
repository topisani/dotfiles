pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.controlcenter
import "model.js" as Model

// Settings of one output draft.
GridLayout {
    id: root

    required property var draft
    required property var drafts
    signal changeRequested(var changes)
    signal removeRequested

    readonly property var d: draft ?? Model.fromOutput({ modes: [] }, null)
    readonly property var resolutions: Model.resolutions(d.modes)
    readonly property var rates: Model.refreshRates(d.modes, d.mode.width, d.mode.height)
    readonly property var scales: Model.SCALES.includes(d.scale) ? Model.SCALES : Model.SCALES.concat([d.scale]).sort((a, b) => a - b)
    // Outputs this one can mirror: enabled, not itself, not already mirroring it.
    readonly property var mirrorSources: drafts.filter(x => x.enabled && x.name !== d.name && x.mirror !== d.name).map(x => x.name)
    readonly property bool lastEnabled: d.enabled && drafts.filter(x => x.enabled).length === 1

    columns: 2
    columnSpacing: 2 * Config.theme.spacing
    rowSpacing: 6

    component Label: Text {
        color: Config.theme.color.textMuted
        font: Config.cc.fontSmall
        Layout.alignment: Qt.AlignVCenter
    }

    Text {
        Layout.columnSpan: 2
        Layout.fillWidth: true
        text: Model.label(root.d) + (root.d.isVirtual ? "  · virtual" : `  · ${root.d.name}`)
        elide: Text.ElideRight
        color: Config.theme.color.text
        font: Config.cc.fontHeading
    }

    Label { text: "Enabled" }
    RowLayout {
        CCButton {
            compact: true
            text: root.d.enabled ? "On" : "Off"
            state: root.d.enabled
            opacity: root.lastEnabled ? 0.5 : 1
            onClicked: if (!root.lastEnabled) root.changeRequested({ enabled: !root.d.enabled })
        }
        Label {
            visible: root.lastEnabled
            text: "last enabled output"
        }
    }

    Label {
        text: "Resolution"
        visible: !root.d.isVirtual
    }
    DropDown {
        visible: !root.d.isVirtual
        Layout.preferredWidth: 220
        model: root.resolutions.map(r => `${r.width} × ${r.height}`)
        currentIndex: root.resolutions.findIndex(r => r.width === root.d.mode.width && r.height === root.d.mode.height)
        onActivated: i => {
            const r = root.resolutions[i];
            root.changeRequested({ mode: { width: r.width, height: r.height, refresh: Model.refreshRates(root.d.modes, r.width, r.height)[0] } });
        }
    }

    Label {
        text: "Refresh rate"
        visible: !root.d.isVirtual
    }
    DropDown {
        visible: !root.d.isVirtual
        Layout.preferredWidth: 220
        model: root.rates.map(r => `${Model.hz(r)} Hz`)
        currentIndex: root.rates.indexOf(root.d.mode.refresh)
        onActivated: i => root.changeRequested({ mode: Object.assign({}, root.d.mode, { refresh: root.rates[i] }) })
    }

    Label {
        text: "Size"
        visible: root.d.isVirtual
    }
    RowLayout {
        visible: root.d.isVirtual
        spacing: 6
        NumberField {
            value: root.d.mode.width
            onEdited: v => root.changeRequested({ mode: Object.assign({}, root.d.mode, { width: v }) })
        }
        Label { text: "×" }
        NumberField {
            value: root.d.mode.height
            onEdited: v => root.changeRequested({ mode: Object.assign({}, root.d.mode, { height: v }) })
        }
        Label { text: "@" }
        NumberField {
            implicitWidth: 50
            to: 1000
            value: Model.hz(root.d.mode.refresh)
            onEdited: v => root.changeRequested({ mode: Object.assign({}, root.d.mode, { refresh: v * 1000 }) })
        }
        Label { text: "Hz" }
    }

    Label { text: "Scale" }
    DropDown {
        Layout.preferredWidth: 220
        model: root.scales.map(s => `${s}×`)
        currentIndex: root.scales.indexOf(root.d.scale)
        onActivated: i => root.changeRequested({ scale: root.scales[i] })
    }

    Label { text: "Rotation" }
    DropDown {
        Layout.preferredWidth: 220
        model: Model.TRANSFORM_LABELS
        currentIndex: Model.TRANSFORMS.indexOf(root.d.transform)
        onActivated: i => root.changeRequested({ transform: Model.TRANSFORMS[i] })
    }

    Label {
        text: "Variable refresh"
        visible: root.d.vrrSupported
    }
    CCButton {
        visible: root.d.vrrSupported
        compact: true
        text: root.d.vrr ? "On" : "Off"
        state: root.d.vrr
        onClicked: root.changeRequested({ vrr: !root.d.vrr })
    }

    Label { text: "Mirror" }
    DropDown {
        Layout.preferredWidth: 220
        model: ["Off"].concat(root.mirrorSources.map(n => "Show " + n))
        currentIndex: root.d.mirror ? root.mirrorSources.indexOf(root.d.mirror) + 1 : 0
        onActivated: i => root.changeRequested({ mirror: i === 0 ? "" : root.mirrorSources[i - 1] })
    }

    Label {
        text: "Virtual output"
        visible: root.d.isVirtual
    }
    RowLayout {
        visible: root.d.isVirtual
        spacing: 6
        CCButton {
            compact: true
            text: "Create at startup"
            icon: root.d.persist ? "checkbox" : "box"
            iconSize: 16
            state: root.d.persist
            onClicked: root.changeRequested({ persist: !root.d.persist })
        }
        CCButton {
            compact: true
            text: "Remove"
            icon: "edit-delete"
            iconSize: 16
            onClicked: root.removeRequested()
        }
    }
}
