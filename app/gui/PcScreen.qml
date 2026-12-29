import QtQuick
import QtQuick.Controls

// One PC on the home screen, drawn as a screen that shows its last picture
FocusScope {
    id: pc

    property int number
    property bool big
    property double now

    signal moveFocus(int step)
    signal openRequested()
    signal wakeRequested()
    signal appsRequested(bool showHidden)
    signal pictureToggled()
    signal testRequested()
    signal renameRequested()
    signal removeRequested()
    signal detailsRequested()

    property bool waking: false
    // What grows into the window when this PC is opened
    readonly property Item screenItem: screen
    readonly property url pictureSource: picture.visible ? picture.source : ""
    readonly property color screenColor: face.color

    readonly property bool canWake: !model.online && !model.statusUnknown && model.wakeable

    height: screen.height + (big ? 72 : 56)

    function open() {
        if (model.online) {
            openRequested()
        }
        else if (canWake) {
            wake()
        }
        else {
            menu.open()
        }
    }

    function wake() {
        waking = true
        wakingTimer.restart()
        wakeRequested()
    }

    function statusText() {
        if (model.online) {
            if (!model.paired) {
                return qsTr("Not paired yet")
            }
            if (!model.lastUsed) {
                return qsTr("Ready")
            }
            var minutes = Math.floor((now - model.lastUsed) / 60000)
            if (minutes < 1) {
                return qsTr("Used just now")
            }
            if (minutes < 60) {
                return minutes === 1 ? qsTr("Used 1 minute ago") : qsTr("Used %1 minutes ago").arg(minutes)
            }
            var hours = Math.floor(minutes / 60)
            if (hours < 24) {
                return hours === 1 ? qsTr("Used 1 hour ago") : qsTr("Used %1 hours ago").arg(hours)
            }
            var days = Math.floor(hours / 24)
            return days === 1 ? qsTr("Used yesterday") : qsTr("Used %1 days ago").arg(days)
        }
        if (waking) {
            return qsTr("Waking up")
        }
        return model.statusUnknown ? qsTr("Checking") : qsTr("Offline")
    }

    // A PC that hasn't answered by now probably won't
    Timer {
        id: wakingTimer
        interval: 90000
        onTriggered: pc.waking = false
    }

    AbstractButton {
        id: screen
        focus: true
        activeFocusOnTab: true
        hoverEnabled: true
        width: parent.width
        height: Math.round(width * 9 / 16)

        scale: down ? 0.98 : 1
        Behavior on scale {
            enabled: !screen.down
            NumberAnimation { duration: Theme.steady; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
        }

        Accessible.name: model.name + ", " + pc.statusText()

        onClicked: pc.open()
        onPressAndHold: menu.popup()

        Keys.onLeftPressed: pc.moveFocus(-1)
        Keys.onUpPressed: pc.moveFocus(-1)
        Keys.onRightPressed: pc.moveFocus(1)
        Keys.onDownPressed: pc.moveFocus(1)
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        Keys.onMenuPressed: menu.open()
        Keys.onDeletePressed: pc.removeRequested()

        background: Rectangle {
            id: face
            radius: 4
            Behavior on color { ColorAnimation { duration: Theme.slow } }
            color: model.online && picture.visible ? "black"
                 : model.online ? Theme.screens[(pc.number - 1) % Theme.screens.length] : Theme.deck

            Image {
                id: picture
                anchors.fill: parent
                source: model.picture
                asynchronous: true
                // Keeps the old picture until the new one is there
                retainWhileLoading: true
                fillMode: Image.PreserveAspectCrop
                opacity: model.online ? 1 : 0.25
                Behavior on opacity { NumberAnimation { duration: Theme.slow } }
                visible: status === Image.Ready
            }

            // Without a picture, the number stands in for it
            Text {
                anchors.centerIn: parent
                visible: !picture.visible
                text: pc.number
                color: model.online ? Theme.mist : Theme.line
                font.family: Theme.font
                font.pixelSize: parent.height * 0.42
            }

            Rectangle {
                anchors.fill: parent
                radius: 4
                color: "transparent"
                border.width: screen.visualFocus ? 3 : 2
                border.color: Theme.moon
                opacity: screen.visualFocus || screen.hovered || screen.down ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.quick } }
            }

            BusyIndicator {
                anchors.centerIn: parent
                visible: model.statusUnknown || pc.waking
                running: visible
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: menu.popup()
        }
    }

    Rectangle {
        id: badge
        anchors.left: parent.left
        anchors.verticalCenter: nameText.verticalCenter
        width: 24
        height: 24
        radius: 4
        color: "transparent"
        border.color: Theme.line
        visible: pc.number <= 9

        Text {
            anchors.centerIn: parent
            text: pc.number
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: 13
        }
    }

    Text {
        id: nameText
        anchors.top: screen.bottom
        anchors.topMargin: pc.big ? 12 : 9
        anchors.left: badge.right
        anchors.leftMargin: 10
        anchors.right: actions.left
        anchors.rightMargin: 10
        text: model.name
        textFormat: Text.PlainText
        color: Theme.mist
        font.family: Theme.font
        font.pixelSize: pc.big ? 24 : 17
        elide: Text.ElideRight
    }

    Text {
        anchors.top: nameText.bottom
        anchors.topMargin: 2
        anchors.left: nameText.left
        anchors.right: nameText.right
        text: pc.statusText()
        color: Theme.dim
        font.family: Theme.font
        font.pixelSize: 13
        elide: Text.ElideRight
    }

    Row {
        id: actions
        anchors.right: parent.right
        anchors.top: screen.bottom
        anchors.topMargin: pc.big ? 14 : 10
        spacing: 8

        PcButton {
            visible: pc.big || !model.online || !model.paired
            enabled: visible && (model.online || (pc.canWake && !pc.waking))
            opacity: enabled ? 1 : 0
            width: enabled ? implicitWidth : 0
            primary: pc.big && model.online
            text: !model.online ? qsTr("Wake")
                                : !model.paired ? qsTr("Pair")
                                                : model.lastUsed ? qsTr("Continue") : qsTr("Open")
            onClicked: pc.open()
        }

        PcButton {
            id: moreButton
            width: 42
            text: "\u2022\u2022\u2022"
            Accessible.name: qsTr("More options for %1").arg(model.name)
            onClicked: menu.popup(moreButton, 0, moreButton.height + 4)
        }
    }

    NavigableMenu {
        id: menu
        initiator: screen

        NavigableMenuItem {
            text: qsTr("Games and apps")
            visible: model.online && model.paired
            onTriggered: pc.appsRequested(false)
        }
        NavigableMenuItem {
            text: qsTr("All apps, with hidden ones")
            visible: model.online && model.paired
            onTriggered: pc.appsRequested(true)
        }
        NavigableMenuItem {
            text: qsTr("Wake")
            visible: pc.canWake
            onTriggered: pc.wake()
        }
        NavigableMenuItem {
            text: model.pictureEnabled ? qsTr("Stop saving its picture") : qsTr("Show its last picture")
            visible: Qt.platform.os === "windows"
            onTriggered: pc.pictureToggled()
        }
        NavigableMenuItem {
            text: qsTr("Rename")
            onTriggered: pc.renameRequested()
        }
        NavigableMenuItem {
            text: qsTr("Test network")
            onTriggered: pc.testRequested()
        }
        NavigableMenuItem {
            text: qsTr("Details")
            onTriggered: pc.detailsRequested()
        }
        NavigableMenuItem {
            text: qsTr("Remove")
            onTriggered: pc.removeRequested()
        }
    }
}
