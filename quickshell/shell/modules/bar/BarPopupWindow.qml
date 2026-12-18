pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import Quickshell.Widgets
import qs.modules.common

Item {
    id: root

    property var parentWindow
    readonly property bool popupOpen: popup.visible

    function showPopup(anchor: Item, widget = null, properties = {}) {
        if (!widget) {
            return root.close();
        }
        // Toggle: clicking the same anchor while open closes the popup
        if (parentWindow === anchor && popup.visible) {
            return root.close();
        }
        parentWindow = anchor;
        popupLoader.sourceComponent = widget;
        popupLoader.active = true;
        if (properties) {
            for (var key in properties) {
                popupLoader.item[key] = properties[key];
            }
        }
        popup.open();
    }

    function close() {
        popup.close();
    }

    Popup {
        id: popup
        parent: root.parentWindow
        popupType: Popup.Window
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        onClosed: popupLoader.active = false
        onOpened: if (popupLoader.item) popupLoader.item.forceActiveFocus()

        contentWidth: popupPanel.implicitWidth
        // Fixed tall window, so content can grow without resizing the popup
        contentHeight: Math.max(1000, popupPanel.implicitHeight);
        topPadding: 0
        y: parent.height

        background: MouseArea {
            acceptedButtons: Qt.AllButtons
            onClicked: {
                popup.close();
            }
        }

        enter: Transition {
            NumberAnimation {
                properties: "opacity"
                from: 0
                to: 1
                duration: Config.theme.animationDuration
            }
        }
        exit: Transition {
            NumberAnimation {
                properties: "opacity"
                from: 1
                to: 0
                duration: Config.theme.animationDuration
            }
        }

        ClippingWrapperRectangle {
            id: popupPanel

            radius: Config.popup.radius
            color: Config.theme.color.surface
            margin: Config.popup.padding
            implicitHeight: popupLoader.implicitHeight + margin * 2
            implicitWidth: Math.max(popupLoader.implicitWidth + margin * 2, Config.popup.minWidth)
            border {
                width: Config.theme.borderWidth
                color: Config.theme.color.border
            }

            Loader {
                id: popupLoader
            }

            Connections {
                target: popupLoader.item
                ignoreUnknownSignals: true
                function onItemTriggered() {
                    popup.close();
                }
            }
        }
    }
}
