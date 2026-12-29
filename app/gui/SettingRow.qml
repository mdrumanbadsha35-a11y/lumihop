import QtQuick 2.9

// One setting: its name and an explanation, with the control beside it, or below it in narrow windows
Item {
    id: row

    property string title
    property string hint
    default property alias control: slot.data
    signal nameClicked()

    readonly property bool stacked: width < 520

    width: parent.width
    height: (stacked ? texts.height + slot.height + 10 : Math.max(texts.height, slot.height)) + 24

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.line
    }

    Column {
        id: texts
        anchors.top: parent.top
        anchors.topMargin: row.stacked || height >= slot.height ? 12 : 12 + (slot.height - height) / 2
        width: row.stacked ? parent.width : parent.width - slot.width - 24
        spacing: 3

        Text {
            width: parent.width
            text: row.title
            color: Theme.mist
            font.family: Theme.font
            font.pixelSize: 16
            wrapMode: Text.Wrap
        }

        Text {
            width: parent.width
            visible: text
            text: row.hint
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: 13
            lineHeight: 1.2
            wrapMode: Text.Wrap
        }
    }

    // The name belongs to the control, so it reacts to clicks too
    MouseArea {
        anchors.fill: texts
        onClicked: row.nameClicked()
    }

    Item {
        id: slot
        width: childrenRect.width
        height: childrenRect.height
        x: row.stacked ? 0 : parent.width - width
        y: row.stacked ? texts.y + texts.height + 10 : 12 + Math.max(0, (texts.height - height) / 2)
    }
}
