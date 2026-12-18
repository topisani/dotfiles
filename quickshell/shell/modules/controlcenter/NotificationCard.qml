pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Notifications
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.utils as Qsu
import qs.modules.common.widgets

// Layout: app line (icon, name, time, close), then summary and body with an optional
// image on the right, an optional progress bar, and action buttons.
Rectangle {
    id: root
    required property Notifications.Notification notification
    // Close on click (after running the default action, if any).
    property bool dismissOnClick: false
    readonly property string image: Notifications.getImage(notification)
    readonly property string appIcon: Notifications.getAppIcon(notification)
    readonly property bool urgent: notification.urgency == NotificationUrgency.Critical
    readonly property var defaultAction: Array.from(root.notification.actions.values()).find(a => a.identifier == "default")
    readonly property var progressValue: root.notification.hints["value"]
    readonly property var visibleActions: Array.from(root.notification.actions.values()).filter(a => a.text != "" && a.identifier != "default")

    radius: Config.theme.radiusLarge
    implicitWidth: col.implicitWidth + 2 * col.anchors.margins
    implicitHeight: col.implicitHeight + 2 * col.anchors.margins
    border.color: urgent ? Config.theme.color.error : Config.theme.color.border
    border.width: Config.theme.borderWidth
    border.pixelAligned: true
    color: hover.hovered ? Config.theme.color.inactive : Config.theme.color.surface

    Behavior on color {
        ColorAnimation {
            duration: Config.theme.animationDuration
        }
    }

    function sendReply() {
        if (reply.text)
            root.notification.sendInlineReply(reply.text);
    }

    HoverHandler {
        id: hover
        enabled: root.defaultAction != null || root.dismissOnClick
    }

    TapHandler {
        enabled: hover.enabled
        onTapped: {
            const notification = root.notification;
            const action = root.defaultAction;
            action?.invoke();
            // Invoking an action already closes a non-resident notification.
            if (root.dismissOnClick && (!action || notification.resident))
                notification.dismiss();
        }
    }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: Config.cc.padding + 2
        spacing: Config.popup.spacing

        // App line
        RowLayout {
            Layout.fillWidth: true
            spacing: Config.popup.spacing

            SystemIcon {
                size: 16
                source: root.appIcon
                visible: isValid
            }
            Text {
                Layout.fillWidth: true
                text: root.notification.appName || "Notification"
                elide: Text.ElideRight
                font: Config.cc.fontSmall
                color: root.urgent ? Config.theme.color.error : Config.theme.color.textMuted
            }
            Text {
                text: Qsu.Utils.formatTimestamp(root.notification.timestamp)
                font: Config.cc.fontSmall
                color: Config.theme.color.textMuted
            }
            CloseButton {
                onClicked: root.notification.dismiss()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Config.cc.padding

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: root.notification.summary
                    font: Config.cc.fontHeading
                    color: Config.theme.color.text
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: text
                    text: root.notification.body.replace(/\n/g, '<br/>')
                    font: Config.cc.fontSmall
                    color: Qsu.ColorUtils.mix(Config.theme.color.text, Config.theme.color.textMuted, 0.3)
                    wrapMode: Text.Wrap
                    maximumLineCount: 6
                    elide: Text.ElideRight
                    onLinkActivated: link => Qt.openUrlExternally(link)
                }
            }

            ClippingRectangle {
                visible: root.image
                Layout.alignment: Qt.AlignTop
                implicitWidth: 56
                implicitHeight: 56
                radius: Config.theme.radius
                color: "transparent"

                Image {
                    anchors.fill: parent
                    source: root.image
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 112
                    sourceSize.height: 112
                }
            }
        }

        // Progress, for notifications with a "value" hint
        Rectangle {
            Layout.fillWidth: true
            visible: root.progressValue !== undefined
            implicitHeight: 4
            radius: 2
            color: Config.theme.color.inactive

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, (root.progressValue ?? 0) / 100))
                height: parent.height
                radius: parent.radius
                color: Config.theme.color.active
            }
        }

        // Inline reply (e.g. a pairing PIN)
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            visible: root.notification.hasInlineReply
            spacing: Config.popup.spacing

            CCTextField {
                id: reply
                Layout.fillWidth: true
                placeholderText: root.notification.inlineReplyPlaceholder || "Reply"
                font: Config.cc.fontSmall
                onAccepted: root.sendReply()
            }
            CCButton {
                compact: true
                state: true
                text: "Send"
                font: Config.cc.fontSmall
                onClicked: root.sendReply()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            visible: root.visibleActions.length > 0
            spacing: Config.popup.spacing
            uniformCellSizes: true

            Repeater {
                model: root.visibleActions
                CCButton {
                    required property NotificationAction modelData
                    Layout.fillWidth: true
                    compact: true
                    text: modelData.text
                    font: Config.cc.fontSmall
                    icon: root.notification.hasActionIcons ? modelData.identifier : ""
                    onClicked: modelData.invoke()
                }
            }
        }
    }

    component CloseButton: Rectangle {
        id: close
        signal clicked
        implicitWidth: 20
        implicitHeight: 20
        radius: Config.theme.radius
        color: closeArea.containsMouse ? Config.theme.color.hover : "transparent"

        SystemIcon {
            anchors.centerIn: parent
            size: 14
            source: "window-close-symbolic"
        }
        MouseArea {
            id: closeArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: close.clicked()
        }
    }
}
