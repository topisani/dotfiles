pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Services.SystemTray
import qs.modules.common
import qs.modules.common.utils
import qs.modules.controlcenter
import qs.services as Services

Item {
    id: root

    function open() {
        shouldShow = true;
    }
    function close() {
        shouldShow = false;
    }

    property bool shouldShow: false
    onShouldShowChanged: {
        if (!shouldShow)
            panel = "";
        lastStep = Date.now();
    }
    // Menu shown below the tiles: "network", "bluetooth", "drives", "tray:<item id>" or ""
    property string panel: ""
    function togglePanel(name: string) {
        panel = panel === name ? "" : name;
    }

    // Tray items in bar order (see SystemTrayWidget), including those hidden from the bar
    readonly property var trayItems: {
        const order = Config.state.systrayBarOrder;
        const othersIdx = order.indexOf("");
        const rank = id => {
            const i = order.indexOf(id);
            return i >= 0 ? i : othersIdx >= 0 ? othersIdx + 0.5 : order.length;
        };
        const items = SystemTray.items.values.filter(it => it.status !== Status.Passive);
        return items.map((it, i) => ({ it, i })).sort((a, b) => rank(a.it.id) - rank(b.it.id) || a.i - b.i).map(e => e.it);
    }
    readonly property var openTrayItem: panel.startsWith("tray:") ? trayItems.find(it => `tray:${it.id}` === panel) ?? null : null
    // Screen to open on; set by whoever opens it. Falls back to the niri-focused screen.
    property var screen: null

    // Slide progress, advanced on every drawn frame: with Qt's basic render loop (the default
    // on NVIDIA) animations only step every 16 ms, which is visible on fast displays.
    property real panelOpacity: 0
    property double lastStep: 0
    function step() {
        const target = shouldShow ? 1 : 0;
        if (panelOpacity === target)
            return;
        const now = Date.now();
        const delta = (now - lastStep) / Config.theme.animationDuration;
        lastStep = now;
        panelOpacity = shouldShow ? Math.min(1, panelOpacity + delta) : Math.max(0, panelOpacity - delta);
    }
    // Starts the slide, and finishes it even if no frames are drawn
    Timer {
        running: root.panelOpacity !== (root.shouldShow ? 1 : 0)
        interval: 16
        repeat: true
        onTriggered: root.step()
    }

    // Created once and kept: building it on every open is noticeably slow
    LazyLoader {
        id: loader
        loading: true

        PanelWindow {
            id: overlayPanel
            // Mapping the window takes longer than the slide-in, so it stays mapped: while
            // closed it is click-through and transparent, on the focused screen. Not on the
            // background layer: niri throttles covered surfaces to about a frame a second, which
            // delays the next open.
            readonly property bool shown: root.shouldShow || root.panelOpacity > 0
            screen: (shown ? root.screen : null) ?? Services.Niri.focusedScreen
            mask: shown ? null : noInput
            WlrLayershell.layer: shown ? WlrLayer.Overlay : WlrLayer.Top
            WlrLayershell.focusable: shown

            Region {
                id: noInput
            }

            anchors {
                top: true
                bottom: true
                right: true
                left: true
            }

            color: ColorUtils.transparentize(Config.cc.overlayColor, 1 - root.panelOpacity)

            Rectangle {
                id: cc

                Connections {
                    target: cc.Window.window
                    function onFrameSwapped() {
                        root.step();
                    }
                }

                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.rightMargin: -Config.cc.width * (1 - root.panelOpacity)
                implicitWidth: Config.cc.width

                color: Config.cc.backgroundColor
                layer.enabled: true
                opacity: root.panelOpacity

                layer.effect: MultiEffect {
                    shadowEnabled: true
                    // The vertical offset makes the shadow slightly more prominent
                    shadowVerticalOffset: 0
                    shadowHorizontalOffset: 0
                    shadowBlur: 1
                    blurMultiplier: 1
                    shadowColor: Config.theme.color.shadow
                }

                // Clicks on empty space close the open tile's menu
                MouseArea {
                    anchors.fill: parent
                    enabled: root.panel !== ""
                    onClicked: root.panel = ""
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 2 * Config.cc.padding
                    // Clear the bar, which stays on top while the control center is open
                    anchors.topMargin: Config.bar.size + 2 * Config.cc.padding
                    spacing: 2 * Config.cc.spacing

                    // Clock
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Config.cc.padding

                        SystemClock {
                            id: clock
                            precision: SystemClock.Minutes
                        }

                        Text {
                            text: Qt.formatDateTime(clock.date, "hh:mm")
                            color: Config.theme.color.text
                            font.family: Config.theme.font.family
                            font.pointSize: 26
                            font.features: { "tnum": 1 }
                            font.bold: true
                        }
                        ColumnLayout {
                            Layout.alignment: Qt.AlignBottom
                            Layout.bottomMargin: 4
                            spacing: 0
                            Text {
                                text: Qt.formatDateTime(clock.date, "dddd")
                                color: Config.theme.color.active
                                font: Config.cc.fontHeading
                            }
                            Text {
                                text: Qt.formatDateTime(clock.date, "d MMMM yyyy")
                                color: Config.theme.color.textMuted
                                font: Config.cc.fontSmall
                            }
                        }
                    }

                    // Controls: tiles, the open tile's menu and sliders
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Config.cc.spacing

                        // Quick actions and tray items, three per row; tiles with a menu open it in
                        // the card below.
                        GridLayout {
                            id: tiles
                            readonly property bool menuOpen: root.panel !== ""

                            // Cells of the visible tiles in order, and the row of the tile whose menu is
                            // open. Wide tiles (sliders) take whole rows after the others: tray tiles
                            // created later don't keep their place in `children`.
                            readonly property var cells: {
                                const list = [];
                                let row = 0, column = 0, openRow = -1;
                                const tiles = Array.from(children).filter(c => c !== menuCard && c.expanded !== undefined && c.visible);
                                const wide = c => (c.span ?? 1) >= columns;
                                for (const c of [...tiles.filter(c => !wide(c)), ...tiles.filter(wide)]) {
                                    const span = Math.min(c.span ?? 1, columns);
                                    if (column + span > columns) {
                                        row++;
                                        column = 0;
                                    }
                                    list.push({ item: c, row, column });
                                    if (c.expanded)
                                        openRow = row;
                                    column += span;
                                }
                                return { list, openRow };
                            }
                            // Rows from the menu's on move down one
                            function cellOf(item: Item): var {
                                const cell = cells.list.find(c => c.item === item);
                                if (!cell)
                                    return null;
                                return { row: cell.row + (menuCard.visible && cell.row >= menuCard.row ? 1 : 0), column: cell.column };
                            }
                            Layout.fillWidth: true
                            columns: 3
                            uniformCellWidths: true
                            rowSpacing: Config.cc.spacing
                            columnSpacing: Config.cc.spacing

                            // Menu of the open tile: a full-width row right below the tile's row
                            CCCard {
                                id: menuCard
                                // Kept while closing, so the card collapses in place
                                property int row: 0
                                readonly property int openRow: tiles.cells.openRow
                                onOpenRowChanged: if (openRow >= 0) row = openRow + 1
                                Layout.row: row
                                Layout.column: 0
                                Layout.columnSpan: tiles.columns
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                visible: animatedHeight > 0
                                implicitHeight: animatedHeight + 2 * margin
                                clip: true

                                property real animatedHeight: panelLoader.active ? panelLoader.implicitHeight : 0
                                Behavior on animatedHeight {
                                    NumberAnimation {
                                        duration: Config.theme.animationDuration
                                    }
                                }

                                Item {
                                    implicitHeight: panelLoader.implicitHeight

                                    Loader {
                                        id: panelLoader
                                        width: parent.width
                                        active: root.panel !== "" && (root.openTrayItem !== null || !root.panel.startsWith("tray:"))
                                        sourceComponent: {
                                            switch (root.panel) {
                                            case "network":
                                                return networkPanel;
                                            case "bluetooth":
                                                return bluetoothPanel;
                                            case "drives":
                                                return drivesPanel;
                                            case "inhibit":
                                                return inhibitPanel;
                                            case "tuned":
                                                return tunedPanel;
                                            case "audio":
                                                return audioPanel;
                                            case "brightness":
                                                return brightnessPanel;
                                            }
                                            return trayMenu;
                                        }

                                        Component {
                                            id: networkPanel
                                            NetworkPanel {}
                                        }
                                        Component {
                                            id: bluetoothPanel
                                            BluetoothPanel {}
                                        }
                                        Component {
                                            id: drivesPanel
                                            DrivesPanel {}
                                        }
                                        Component {
                                            id: inhibitPanel
                                            InhibitPanel {}
                                        }
                                        Component {
                                            id: tunedPanel
                                            TunedPanel {}
                                        }
                                        Component {
                                            id: audioPanel
                                            AudioPanel {}
                                        }
                                        Component {
                                            id: brightnessPanel
                                            BrightnessPanel {}
                                        }
                                        Component {
                                            id: trayMenu
                                            ColumnLayout {
                                                spacing: Config.cc.spacing
                                                PopupHeader {
                                                    icon: root.openTrayItem?.icon ?? ""
                                                    title: root.openTrayItem?.tooltipTitle || root.openTrayItem?.title || root.openTrayItem?.id || ""
                                                    subtitle: root.openTrayItem?.tooltipDescription ?? ""
                                                }
                                                SystrayMenu {
                                                    Layout.fillWidth: true
                                                    menu: root.openTrayItem?.menu ?? null
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            QuickAction {
                                readonly property var net: Services.Network
                                icon: net.wifi ? net.wifiIcon : net.icon
                                text: net.wifi ? "Wi-Fi" : "Network"
                                detail: net.wifi && !net.wifiEnabled ? "Off" : net.activeWifi?.name ?? (net.wiredConnected ? "Wired" : "Not connected")
                                checked: net.wifi ? net.wifiEnabled : net.connected
                                hasMenu: true
                                expanded: root.panel === "network"
                                onClicked: root.togglePanel("network")
                            }
                            QuickAction {
                                visible: Services.Bluetooth.available
                                icon: Services.Bluetooth.icon
                                text: "Bluetooth"
                                detail: !Services.Bluetooth.enabled ? "Off" : Services.Bluetooth.connectedDevices.length > 0 ? Services.Bluetooth.label : "On"
                                checked: Services.Bluetooth.enabled
                                hasMenu: true
                                expanded: root.panel === "bluetooth"
                                onClicked: root.togglePanel("bluetooth")
                            }
                            QuickAction {
                                readonly property var volumes: Services.Drives.volumes
                                readonly property int mounted: volumes.filter(v => v.mountPoints.length > 0).length
                                icon: "drive-removable-media-symbolic"
                                text: "Drives"
                                detail: mounted > 0 ? `${mounted} mounted` : volumes.length > 0 ? `${volumes.length} available` : Services.Drives.automount ? "Automount" : "Automount off"
                                checked: Services.Drives.automount
                                hasMenu: true
                                expanded: root.panel === "drives"
                                onClicked: root.togglePanel("drives")
                            }
                            QuickAction {
                                icon: "monitor-symbolic"
                                text: "Displays"
                                onClicked: {
                                    Services.Displays.settingsOpen = true;
                                    root.close();
                                }
                            }
                            QuickAction {
                                icon: Services.Notifications.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                                text: "Do not disturb"
                                checked: Services.Notifications.doNotDisturb
                                onClicked: Services.Notifications.doNotDisturb = !Services.Notifications.doNotDisturb
                            }
                            QuickAction {
                                readonly property var stayAwake: Services.StayAwake
                                icon: stayAwake.idle || stayAwake.sleep ? "view-visible-symbolic" : "view-visible-off-symbolic"
                                text: "Stay awake"
                                detail: stayAwake.idle ? "Screen on" : stayAwake.sleep ? "No suspend" : "Off"
                                checked: stayAwake.idle || stayAwake.sleep
                                hasMenu: true
                                expanded: root.panel === "inhibit"
                                onClicked: root.togglePanel("inhibit")
                            }
                            QuickAction {
                                readonly property var tuned: Services.Tuned
                                visible: tuned.available
                                icon: tuned.iconFor(tuned.active)
                                text: "Power profile"
                                detail: tuned.active || "None"
                                hasMenu: true
                                expanded: root.panel === "tuned"
                                onClicked: root.togglePanel("tuned")
                            }

                            Repeater {
                                model: root.trayItems

                                QuickAction {
                                    required property SystemTrayItem modelData
                                    readonly property string panelId: `tray:${modelData.id}`
                                    icon: modelData.icon
                                    text: modelData.tooltipTitle || modelData.title || modelData.id
                                    hasMenu: modelData.hasMenu
                                    expanded: root.panel === panelId
                                    onClicked: modelData.hasMenu ? root.togglePanel(panelId) : modelData.activate()
                                    onDoubleClicked: {
                                        modelData.activate();
                                        if (modelData.hasMenu)
                                            root.panel = panelId;
                                    }
                                    onMiddleClicked: modelData.secondaryActivate()
                                    onScrolled: delta => modelData.scroll(delta, false)
                                }
                            }

                            WideTile {
                                expanded: root.panel === "audio"
                                AudioMixer {
                                    shown: overlayPanel.shown
                                    Layout.fillWidth: true
                                    externalMenu: true
                                    menuOpen: root.panel === "audio"
                                    onMenuRequested: root.togglePanel("audio")
                                }
                            }
                            WideTile {
                                expanded: root.panel === "brightness"
                                BrightnessRow {
                                    // Reading brightness spawns processes: wait for the slide
                                    shown: root.panelOpacity === 1
                                    Layout.fillWidth: true
                                    menuOpen: root.panel === "brightness"
                                    onMenuRequested: root.togglePanel("brightness")
                                }
                            }
                        }

                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: Config.cc.spacing

                        SectionHeader {
                            readonly property int count: Services.Notifications.notifications.count
                            text: "Notifications"
                            detail: count > 0 ? String(count) : ""
                            actionText: count > 0 ? "Clear all" : ""
                            onAction: Services.Notifications.dismissAll()
                        }

                        NotificationCenter {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: Services.Notifications.notifications.count > 0
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: Services.Notifications.notifications.count === 0

                            EmptyState {
                                anchors.centerIn: parent
                                icon: "notifications-disabled-symbolic"
                                text: "No notifications"
                            }
                        }
                    }
                }
            }

            MouseArea {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.right: cc.left

                onClicked: root.close()
            }
        }
    }
}
