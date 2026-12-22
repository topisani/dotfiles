pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.services as Services

// TuneD profile list: the common ones, and all on request.
ColumnLayout {
    id: root
    spacing: Config.cc.spacing

    readonly property var tuned: Services.Tuned
    property bool showAll: false

    PopupHeader {
        icon: root.tuned.iconFor(root.tuned.active)
        title: "Power profile"
        subtitle: root.tuned.pending ? `Switching to ${root.tuned.pending}…` : root.tuned.active || "None"
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Repeater {
            model: root.showAll ? root.tuned.profiles : root.tuned.common

            ListRow {
                required property var modelData
                readonly property bool current: modelData.name === root.tuned.active
                icon: root.tuned.iconFor(modelData.name)
                text: modelData.name
                detail: modelData.name === root.tuned.recommended ? "Recommended" : ""
                active: current
                busy: modelData.name === root.tuned.pending
                trailingIcons: current ? ["checkmark-symbolic"] : []
                onClicked: root.tuned.setProfile(modelData.name)
            }
        }
    }

    SectionHeader {
        visible: Services.Battery.chargeLimitSupported
        text: "Battery"
    }

    ListRow {
        visible: Services.Battery.chargeLimitSupported
        icon: "battery-full-charged-symbolic"
        text: "Only charge to 80%"
        detail: "Extends battery lifespan"
        active: Services.Battery.chargeLimit
        busy: Services.Battery.chargeLimitBusy
        trailingIcons: Services.Battery.chargeLimit ? ["checkmark-symbolic"] : []
        onClicked: Services.Battery.setChargeLimit(!Services.Battery.chargeLimit)
    }

    SectionHeader {
        visible: root.tuned.common.length < root.tuned.profiles.length
        actionText: root.showAll ? "Show fewer" : "Show all"
        onAction: root.showAll = !root.showAll
    }
}
