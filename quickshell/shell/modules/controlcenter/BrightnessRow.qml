pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.services as Services

// Laid out like AudioMixer's volume row: a night light toggle, one brightness slider for all
// displays, and a chevron requesting the per-monitor menu (BrightnessPanel).
RowLayout {
    id: root
    spacing: Config.cc.spacing

    property bool menuOpen: false
    signal menuRequested

    readonly property var brightness: Services.Brightness.primary
    readonly property var nightLight: Services.NightLight

    // Values can change elsewhere (keys, other tools): re-read on every open
    readonly property bool shown: QsWindow.window?.visible ?? false
    onShownChanged: if (shown)
        Services.Brightness.refresh()

    CCButton {
        compact: true
        Layout.preferredWidth: Config.cc.tileHeight
        Layout.preferredHeight: Config.cc.tileHeight
        icon: root.nightLight.icon
        state: root.nightLight.enabled
        onClicked: root.nightLight.toggle()
    }

    CCSlider {
        Layout.fillWidth: true
        disabled: root.brightness === null
        text: root.brightness ? "Brightness" : "Brightness unavailable"
        rightText: root.brightness ? `${Math.round(root.brightness.value * 100)}%` : ""
        value: root.brightness?.value ?? 0
        // Only user input writes, so refreshes don't echo back to the displays
        onMoved: Services.Brightness.setAll(value)
    }

    CCButton {
        compact: true
        Layout.preferredWidth: Config.cc.tileHeight
        Layout.preferredHeight: Config.cc.tileHeight
        icon: root.menuOpen ? "arrow-up" : "arrow-down"
        state: root.menuOpen
        onClicked: root.menuRequested()
    }
}
