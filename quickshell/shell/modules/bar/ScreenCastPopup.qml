pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.controlcenter
import qs.services

ColumnLayout {
    id: root
    spacing: Config.popup.spacing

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
        if (!ScreenCast.dynamicCast) return "Targets are chosen by the app";
        return "Sharing " + describe(target);
    }

    PopupHeader {
        icon: "media-record-symbolic"
        title: "Screen sharing"
        subtitle: root.targetText()
        accent: ScreenCast.streaming ? Config.theme.color.errorMuted : Config.theme.color.inactive
    }

    SectionHeader {
        Layout.topMargin: Config.popup.padding
        visible: ScreenCast.dynamicCast !== null
        text: "Share"
    }

    CCButton {
        Layout.fillWidth: true
        compact: true
        visible: ScreenCast.dynamicCast !== null
        state: root.target?.Window !== undefined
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
            compact: true
            icon: "monitor-symbolic"
            text: "Monitor " + modelData.name
            state: root.target?.Output?.name === modelData.name
            onClicked: ScreenCast.targetMonitor(modelData.name)
        }
    }

    CCButton {
        Layout.fillWidth: true
        compact: true
        visible: ScreenCast.dynamicCast !== null
        state: root.describe(root.target) === "nothing"
        icon: "action-unavailable-symbolic"
        text: "Share nothing"
        onClicked: ScreenCast.targetNothing()
    }

    SectionHeader {
        Layout.topMargin: Config.popup.padding
        visible: ScreenCast.casts.length > 0
        text: "Sessions"
    }

    Repeater {
        model: ScreenCast.casts
        delegate: RowLayout {
            id: castRow
            required property var modelData
            Layout.fillWidth: true
            spacing: Config.popup.spacing

            Rectangle {
                implicitWidth: 8
                implicitHeight: 8
                radius: 4
                color: castRow.modelData.is_active ? Config.theme.color.error : Config.theme.color.inactive
            }
            Text {
                Layout.fillWidth: true
                color: Config.theme.color.text
                font: Config.cc.fontSmall
                elide: Text.ElideRight
                text: root.describe(castRow.modelData.target) + (castRow.modelData.is_active ? "" : " (idle)")
            }
            Text {
                color: Config.theme.color.textMuted
                font: Config.cc.fontSmall
                text: (castRow.modelData.pid != null ? "pid " + castRow.modelData.pid + " · " : "") + castRow.modelData.kind
            }
            CCButton {
                visible: castRow.modelData.kind === "PipeWire"
                compact: true
                icon: "media-playback-stop-symbolic"
                text: "Stop"
                onClicked: ScreenCast.stop(castRow.modelData.session_id)
            }
        }
    }
}
