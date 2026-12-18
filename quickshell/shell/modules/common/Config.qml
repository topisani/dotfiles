pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import qs.modules.common
import qs.modules.common.utils

Singleton {
    id: root
    // Global theme. Source of default and base values for all components.
    readonly property var theme: QtObject {
        readonly property var color: QtObject {
            readonly property color active: "#178ca6"
            readonly property color inactive: "#021c2d" // #112126"
            readonly property color hover: ColorUtils.mix(Config.theme.color.inactive, Config.theme.color.active, 0.25)
            readonly property color text: "#FEFBFC"
            readonly property color textMuted: "#999999"
            readonly property color foreground: "#FFFFFF"
            readonly property color background: "#000000"
            readonly property color background2: "#090a0f"
            readonly property color surface: "#0d1016" // popups, menus and cards
            readonly property color surfaceRaised: "#141922" // rows and inputs on a surface
            readonly property color border: Config.theme.color.inactive
            readonly property color ok: "#1A7F39"
            readonly property color error: "#F24130"
            readonly property color errorMuted: "#3A1E1B" // "#9E453C"
            readonly property color warning: "#E5BF00"
            readonly property color shadow: "#D0000000"
            readonly property color shadowSoft: "#40000000"
            readonly property color scrim: "#80000000" // behind modal dialogs
        }
        readonly property var font: QtObject {
            readonly property string family: "sans-serif"
            // Bar text and tooltips
            readonly property string mono: "Monospace"
            readonly property real pointSize: 10
        }
        readonly property var widget: QtObject {
            // Size in pixels of all widgets. The actual size of
            // individual widgets will be proportial to this value.
            readonly property real size: 18
        }

        readonly property real radius: 6 // buttons, inputs, rows
        readonly property real radiusLarge: 10 // cards, popups, dialogs
        readonly property real padding: 10
        readonly property real spacing: 10
        readonly property real borderWidth: 1
        readonly property real animationDuration: 100
    }

    readonly property var bar: QtObject {
        readonly property int size: 20
        readonly property int spacing: 10
        readonly property real iconSize: 16
        // Horizontal padding of bar buttons with text
        readonly property real padding: 4
        readonly property real radius: 3
        readonly property var font: QtObject {
            readonly property string family: root.theme.font.mono
            readonly property real pointSize: 10
            readonly property int weight: 500
        }
        
        readonly property var systrayItems: []
    }

    // Popups anchored to the bar
    readonly property var popup: QtObject {
        readonly property real padding: 14
        // Between rows of popup content
        readonly property real spacing: 6
        readonly property real minWidth: 380
        readonly property real radius: root.theme.radiusLarge
    }

    readonly property var cc: QtObject {
        readonly property color backgroundColor: root.theme.color.background2
        readonly property color menuBackground: root.theme.color.surface
        readonly property color overlayColor: "#20000000"
        readonly property color buttonColor: root.theme.color.inactive
        readonly property color borderColor: root.theme.color.border
        readonly property color borderColorUrgent: root.theme.color.error
        readonly property real iconSize: 24
        readonly property real padding: root.theme.padding
        readonly property real spacing: root.theme.spacing
        readonly property real width: 600
        readonly property real radius: root.theme.radius
        readonly property real borderWidth: root.theme.borderWidth
        // Compact buttons, used in popups and dialogs
        readonly property real compactIconSize: 18
        readonly property real compactPadding: 8
        // Grid tiles (including slider rows), and rows in menus and popups
        readonly property real tileHeight: 40
        readonly property real rowHeight: 34
        readonly property var font: QtObject {
            readonly property string family: root.theme.font.family
            readonly property real pointSize: 11
        }
        readonly property var fontSmall: QtObject {
            readonly property string family: root.theme.font.family
            readonly property real pointSize: 10
        }
        readonly property var fontHeading: QtObject {
            readonly property string family: root.theme.font.family
            readonly property real pointSize: 11
            readonly property bool bold: true
        }
        // Popup and dialog titles
        readonly property var fontTitle: QtObject {
            readonly property string family: root.theme.font.family
            readonly property real pointSize: 13
            readonly property bool bold: true
        }
        // Small uppercase section labels
        readonly property var fontLabel: QtObject {
            readonly property string family: root.theme.font.family
            readonly property real pointSize: 8
            readonly property bool bold: true
            readonly property real letterSpacing: 1
            readonly property int capitalization: Font.AllUppercase
        }
    }

    readonly property var notifications: QtObject {
        readonly property real popupExpireSeconds: 20
        readonly property real popupWidth: 400
    }

    readonly property var menu: QtObject {
        readonly property int iconSize: 18
        readonly property color hoverBackground: root.theme.color.hover // "#12161e"
        readonly property color disabledColor: root.theme.color.textMuted
        readonly property color separatorColor: "#15161e"
        readonly property int spacing: 0
        readonly property int colSpacing: 10
        readonly property int padding: 6
        readonly property var font: QtObject {
            readonly property string family: root.theme.font.family
            readonly property real pointSize: 10
        }
    }

    readonly property var osd: QtObject {
        readonly property color backgroundColor: root.theme.color.surface
        readonly property color progressTrackColor: root.theme.color.inactive
        readonly property color progressBarColor: root.theme.color.active
        readonly property color textColor: root.theme.color.text
        readonly property real width: 360
        readonly property var font: QtObject {
            readonly property string family: root.theme.font.family
            readonly property real pointSize: 11
            readonly property int weight: 600
        }
    }

    readonly property var focusedWindow: QtObject {
        readonly property bool enabled: true
        readonly property var icon: QtObject {
            readonly property bool enabled: false
            readonly property real scale: 0.9
        }
        readonly property var title: QtObject {
            readonly property bool enabled: true
        }
        readonly property var font: root.bar.font
    }

    readonly property var battery: QtObject {
        readonly property bool enabled: true
        readonly property real scale: 1.5
        readonly property int low: 20
        readonly property int critical: 10
        readonly property int suspend: 5
        readonly property bool automaticSuspend: true
        readonly property bool showPercentage: false
    }

    readonly property var datetime: QtObject {
        readonly property bool enabled: true
        readonly property real scale: 1
        readonly property var time: QtObject {
            readonly property bool enabled: true
            readonly property string format: "hh:mm"
        }
        readonly property var date: QtObject {
            readonly property bool enabled: false
            readonly property string format: "yyyy-MM-dd"
        }
    }

    readonly property var workspaces: QtObject {
        readonly property bool enabled: true
        readonly property var icon: QtObject {
            readonly property real scale: 0.7
            readonly property real radius: 1
        }

        readonly property color inactiveColor: "#333333"
    }

    readonly property var systray: QtObject {
        readonly property bool enabled: true
    }

    readonly property var lock: QtObject {
        readonly property string wallpaper: Quickshell.env("HOME") + "/.config/wallpapers/whale.png"
        // Seconds after an idle lock during which any input unlocks without a password.
        readonly property int graceSeconds: 60
        readonly property string timeFormat: "hh:mm"
        readonly property string dateFormat: "dddd d MMMM"
        readonly property string fontFamily: "Cantarell"
    }

    FileView {
        id: stateFile
        path: Quickshell.statePath("state.json")
        preload: true
        blockLoading: true
        atomicWrites: true
        watchChanges: true

        adapter: JsonAdapter {
            id: stateAdapter
            property var hiddenBarSystrayIds: []
            property var systrayBarOrder: [""]
        }

        // Coalesce writes: a write while another is in flight would reload the older file contents
        onAdapterUpdated: Qt.callLater(writeAdapter)
        onFileChanged: reload()
    }

    readonly property var state: QtObject {
        readonly property var hiddenBarSystrayIds: stateAdapter.hiddenBarSystrayIds
        readonly property var systrayBarOrder: stateAdapter.systrayBarOrder

        function isSystrayItemHiddenInBar(id: string): bool {
            if (hiddenBarSystrayIds.indexOf(id) >= 0) return true;
            // Unknown items inherit "" (Others) visibility
            if (systrayBarOrder.indexOf(id) < 0 && hiddenBarSystrayIds.indexOf("") >= 0) return true;
            return false;
        }

        function toggleSystrayItemInBar(id: string) {
            let ids = hiddenBarSystrayIds.slice();
            const idx = ids.indexOf(id);
            if (idx >= 0) {
                ids.splice(idx, 1);
            } else {
                ids.push(id);
            }
            stateAdapter.hiddenBarSystrayIds = ids;
        }

        function setSystrayBarOrder(order) {
            stateAdapter.systrayBarOrder = order;
        }
    }

    function audioIcon(volume, muted) {
        if (muted) {
            return "audio-volume-muted"
        }
        if (volume < 0.33) {
            return "audio-volume-low"
        }
        if (volume < 0.66) {
            return "audio-volume-medium"
        }
        if (volume <= 1.00) {
            return "audio-volume-high"
        }
        return "audio-volume-overamplified"
    }

    function checkboxIcon(state) {
        if (state == Qt.Checked || state === true) {
            return "checkbox"
        }
        if (state == Qt.PartiallyChecked) {
            return "checkbox-partially-checked"
        }
        return "box"
    }

    function radioButtonIcon(state) {
        if (state == Qt.Checked || state === true) {
            return "checkbox"
        }
        if (state == Qt.PartiallyChecked) {
            return "draw-half-circle-symbolic"
        }
        return "draw-circle-symbolic"
    }
}
