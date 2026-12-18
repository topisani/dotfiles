pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.services

Item {
    id: root
    required property var lock

    readonly property bool engaged: lock.password.length > 0 || lock.authenticating || lock.failed
    readonly property color textColor: Config.theme.color.text

    opacity: 0
    Component.onCompleted: opacity = 1
    Behavior on opacity {
        NumberAnimation {
            duration: 300
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Image {
        id: wallpaper
        anchors.fill: parent
        source: "file://" + Config.lock.wallpaper
        fillMode: Image.PreserveAspectCrop
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        source: wallpaper
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        blur: root.engaged ? 1 : 0
        brightness: root.engaged ? -0.3 : -0.15

        Behavior on blur {
            NumberAnimation {
                duration: 250
            }
        }
        Behavior on brightness {
            NumberAnimation {
                duration: 250
            }
        }
    }

    // Invisible, but kept outside the (sometimes hidden) field so it can always hold focus.
    TextInput {
        id: input
        opacity: 0
        focus: true
        echoMode: TextInput.Password
        readOnly: root.lock.authenticating
        text: root.lock.password
        onTextChanged: root.lock.password = text
        onAccepted: root.lock.submit()

        Keys.onPressed: event => {
            if (root.lock.graceActive) {
                root.lock.unlock();
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape) {
                root.lock.password = "";
                event.accepted = true;
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onPressed: {
            if (root.lock.graceActive)
                root.lock.unlock();
            else
                input.forceActiveFocus();
        }
    }

    Item {
        anchors.fill: parent

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowBlur: 0.8
            shadowColor: "#c0000000"
        }

        ColumnLayout {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.verticalCenter
            spacing: 0

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Qt.formatDateTime(clock.date, Config.lock.timeFormat)
                color: root.textColor
                font.family: Config.lock.fontFamily
                font.pixelSize: 128
                font.weight: Font.Light
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Qt.formatDateTime(clock.date, Config.lock.dateFormat)
                color: root.textColor
                font.family: Config.lock.fontFamily
                font.pixelSize: 26
            }
        }

        ColumnLayout {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.verticalCenter
            anchors.topMargin: 80
            spacing: 14

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Quickshell.env("USER")
                color: root.textColor
                font.family: Config.lock.fontFamily
                font.pixelSize: 18
            }

            Rectangle {
                id: field
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 320
                implicitHeight: 44
                radius: height / 2
                color: "#a0000000"
                border.width: 1
                border.color: root.lock.failed ? Config.theme.color.error : input.activeFocus ? Config.theme.color.active : "#40ffffff"
                visible: !root.lock.graceActive

                transform: Translate {
                    id: shake
                }

                SequentialAnimation {
                    id: shakeAnim
                    loops: 2
                    NumberAnimation { target: shake; property: "x"; to: -8; duration: 40 }
                    NumberAnimation { target: shake; property: "x"; to: 8; duration: 80 }
                    NumberAnimation { target: shake; property: "x"; to: 0; duration: 40 }
                }

                Connections {
                    target: root.lock
                    function onFailedChanged() {
                        if (root.lock.failed)
                            shakeAnim.restart();
                    }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    visible: root.lock.password.length > 0

                    Repeater {
                        model: Math.min(root.lock.password.length, 20)
                        Rectangle {
                            width: 10
                            height: 10
                            radius: 5
                            color: root.textColor
                            opacity: root.lock.authenticating ? 0.4 : 1
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.lock.password.length === 0
                    text: root.lock.authenticating ? "Authenticating…" : root.lock.message || "Enter password"
                    color: root.lock.failed ? Config.theme.color.error : Config.theme.color.textMuted
                    font.family: Config.lock.fontFamily
                    font.pixelSize: 15
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                visible: root.lock.graceActive
                text: {
                    const s = root.lock.graceRemaining;
                    return `Move the mouse or press a key to unlock · ${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
                }
                color: root.textColor
                font.family: Config.lock.fontFamily
                font.pixelSize: 16
            }
        }

        Text {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 24
            visible: Battery.available
            text: `${Math.round(Battery.percentage * 100)}%${Battery.isCharging ? " (charging)" : ""}`
            color: Battery.isLowAndNotCharging ? Config.theme.color.error : root.textColor
            font.family: Config.lock.fontFamily
            font.pixelSize: 16
        }
    }
}
