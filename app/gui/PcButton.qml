import QtQuick 2.9
import QtQuick.Controls 2.2

// A text button in the style of the home screen
AbstractButton {
    id: control
    property bool primary: false

    implicitWidth: label.implicitWidth + 28
    implicitHeight: 34
    hoverEnabled: true
    activeFocusOnTab: true

    // Goes down at once, and springs back when it is let go
    scale: down ? 0.95 : 1
    Behavior on scale {
        enabled: !control.down
        NumberAnimation { duration: Theme.steady; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
    }

    background: Rectangle {
        radius: 4
        color: control.primary ? (control.down ? Theme.moonDown : control.hovered ? Theme.moonHover : Theme.moon)
                               : (control.down ? Theme.line : control.hovered ? Theme.deckHover : Theme.deck)
        Behavior on color {
            enabled: !control.down
            ColorAnimation { duration: Theme.quick }
        }
        border.width: control.visualFocus ? 2 : 0
        border.color: control.primary ? Theme.mist : Theme.moon
    }

    contentItem: Text {
        id: label
        text: control.text
        color: control.primary ? Theme.moonText : Theme.mist
        font.family: Theme.font
        font.pixelSize: 15
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
}
