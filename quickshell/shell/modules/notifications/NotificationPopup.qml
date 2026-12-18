pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQml.Models
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.utils
import qs.modules.controlcenter
import qs.services

Item {
    id: root

    property real panelOpacity: root.shouldShow ? 1.0 : 0
    property bool shouldShow: hasPopupNotifications && Notifications.showPopups && !Notifications.doNotDisturb
    
    property bool hasPopupNotifications: {
        for (let i = 0; i < Notifications.notifications.count; i++) {
            if (Notifications.notifications.get(i).modelData.showPopup) {
                return true
            }
        }
        return false
    }

    Behavior on panelOpacity {
        NumberAnimation {
            duration: Config.theme.animationDuration
        }
    }

    LazyLoader {
        id: loader
        active: (root.hasPopupNotifications && root.shouldShow) || root.panelOpacity > 0

        PanelWindow {
            id: overlayPanel
            screen: Niri.focusedScreen
            WlrLayershell.layer: WlrLayer.Overlay
            // Keyboard input (on click) only while a reply field is shown, e.g. a pairing PIN.
            focusable: {
                for (let i = 0; i < cards.count; i++) {
                    const card = cards.itemAt(i);
                    if (card?.visible && card.notification.hasInlineReply)
                        return true;
                }
                return false;
            }

            anchors {
                top: true
                right: true
            }

            implicitHeight: panel.height + 100
            implicitWidth: panel.width + 100

            color: "transparent"

            // The window has room around the cards for their shadows; only the cards take input.
            mask: Region {
                regions: {
                    const r = [];
                    for (let i = 0; i < cards.count; i++) {
                        const card = cards.itemAt(i);
                        if (card?.visible) r.push(card.inputRegion);
                    }
                    return r;
                }
            }

            ColumnLayout {
                id: panel
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 2 * Config.theme.spacing
                width: Config.notifications.popupWidth
                spacing: Config.theme.spacing
                opacity: root.panelOpacity
                
                Repeater {
                    id: cards
                    model: Notifications.notifications
                    
                    NotificationCard {
                        id: item
                        required property Notifications.Notification modelData;
                        readonly property Region inputRegion: Region { item: item }
                        notification: modelData
                        visible: modelData.showPopup
                        Layout.fillWidth: true
                        
                        TapHandler {
                            onTapped: {
                                item.modelData.dismissPopup()
                            }
                        }

                        layer.enabled: true
                        layer.effect: MultiEffect {
                            shadowEnabled: true
                            // The vertical offset makes the shadow slightly more prominent
                            shadowVerticalOffset: 0
                            shadowHorizontalOffset: 0
                            shadowBlur: 1
                            blurMultiplier: 1
                            shadowColor: Config.theme.color.shadowSoft
                        }
                    }
                }
            }
        }
    }
}
