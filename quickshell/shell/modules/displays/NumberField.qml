import QtQuick
import qs.modules.common

// Small text field; `value` is the committed number, `edited()` fires on Enter/focus loss.
Rectangle {
    id: root
    property int value: 0
    property int from: 1
    property int to: 16384
    property string placeholder: ""
    property alias text: input.text
    property alias validator: input.validator
    signal edited(int value)

    implicitWidth: 70
    implicitHeight: 30
    radius: Config.theme.radius
    color: Config.theme.color.inactive
    border.width: Config.theme.borderWidth
    border.color: input.activeFocus ? Config.theme.color.active : Config.theme.color.border

    onValueChanged: input.text = value ? String(value) : ""

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: Config.cc.compactPadding
        anchors.rightMargin: Config.cc.compactPadding
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        text: root.value ? String(root.value) : ""
        color: Config.theme.color.text
        font: Config.cc.fontSmall
        selectByMouse: true
        validator: IntValidator {
            bottom: root.from
            top: root.to
        }
        onEditingFinished: if (acceptableInput && +text !== root.value) root.edited(+text)

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: !input.text && !input.activeFocus
            text: root.placeholder
            color: Config.theme.color.textMuted
            font: Config.cc.fontSmall
        }
    }
}
