pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.services as Services

// Stay awake toggles (idle and suspend) and the system's active idle/sleep inhibitors.
ColumnLayout {
    id: root
    spacing: Config.cc.spacing

    readonly property var stayAwake: Services.StayAwake
    // Others' inhibitors; ours are shown by the toggles
    readonly property var others: stayAwake.inhibitors.filter(i => i.who !== "Quickshell")

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: 3000
        onTriggered: root.stayAwake.refresh()
    }

    PopupHeader {
        icon: root.stayAwake.idle || root.stayAwake.sleep ? "view-visible-symbolic" : "view-visible-off-symbolic"
        title: "Stay awake"
        subtitle: root.stayAwake.idle ? "Screen stays on" : root.stayAwake.sleep ? "No automatic suspend" : "Off"
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        ListRow {
            icon: "view-visible-symbolic"
            text: "Keep screen on"
            detail: "No screen blanking or locking when idle"
            active: root.stayAwake.idle
            onClicked: root.stayAwake.setIdle(!root.stayAwake.idle)
            trailingIcons: root.stayAwake.idle ? ["checkmark-symbolic"] : []
        }
        ListRow {
            icon: "system-suspend-symbolic"
            text: "No suspend"
            detail: "The system doesn't sleep on its own"
            active: root.stayAwake.sleep
            onClicked: root.stayAwake.setSleep(!root.stayAwake.sleep)
            trailingIcons: root.stayAwake.sleep ? ["checkmark-symbolic"] : []
        }
    }

    SectionHeader {
        visible: root.others.length > 0
        text: "Also inhibiting"
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Repeater {
            model: root.others

            ListRow {
                required property var modelData
                icon: modelData.what.includes("sleep") ? "system-suspend-symbolic" : "view-visible-symbolic"
                text: modelData.who
                detail: `${modelData.what.filter(w => w === "idle" || w === "sleep").join(", ")} · ${modelData.why}`
                active: true
            }
        }
    }
}
