pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.controlcenter
import qs.services

ColumnLayout {
    id: root
    spacing: 6

    signal itemTriggered

    readonly property var target: ScreenCast.dynamicCast?.target ?? null

    function describe(t): string {
        if (!t || t === "Nothing" || t.Nothing !== undefined) return "nothing";
        if (t.Output) return "monitor " + (t.Output.name ?? "");
        if (t.Window) return "window #" + t.Window.id;
        return "?";
    }

    function targetText(): string {
        if (!ScreenCast.active) return "No active screencast";
        if (!ScreenCast.dynamicCast) return "No dynamic cast (targets are fixed)";
        return "Sharing " + describe(target);
    }

    Text {
        text: root.targetText()
        color: Config.theme.color.text
        font.bold: true
    }

    CCButton {
        Layout.fillWidth: true
        visible: ScreenCast.dynamicCast !== null
        icon: "input-mouse-symbolic"
        text: "Select window…"
        onClicked: {
            root.itemTriggered();
            ScreenCast.pickTarget();
        }
    }

    Repeater {
        model: ScreenCast.dynamicCast ? Quickshell.screens : []
        delegate: CCButton {
            required property var modelData
            Layout.fillWidth: true
            icon: "video-display-symbolic"
            text: "Monitor " + modelData.name
            state: root.target?.Output?.name === modelData.name
            onClicked: ScreenCast.targetMonitor(modelData.name)
        }
    }

    CCButton {
        Layout.fillWidth: true
        visible: ScreenCast.dynamicCast !== null
        icon: "action-unavailable-symbolic"
        text: "Share nothing"
        onClicked: ScreenCast.targetNothing()
    }

    Repeater {
        model: ScreenCast.casts
        delegate: RowLayout {
            id: castRow
            required property var modelData
            Layout.fillWidth: true
            spacing: 6
            readonly property bool stoppable: modelData.kind === "PipeWire"

            Text {
                Layout.fillWidth: true
                color: Config.theme.color.textMuted
                elide: Text.ElideRight
                text: root.describe(castRow.modelData.target) + " (pid " + castRow.modelData.pid + ", " + castRow.modelData.kind + ")"
            }
            CCButton {
                visible: castRow.stoppable
                icon: "media-playback-stop-symbolic"
                text: "Stop"
                onClicked: ScreenCast.stop(castRow.modelData.session_id)
            }
        }
    }
}
