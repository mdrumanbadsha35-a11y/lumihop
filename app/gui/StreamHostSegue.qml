import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Window 2.2

import ComputerManager 1.0
import SdlGamepadKeyNavigation 1.0
import StreamHost 1.0
import SystemProperties 1.0

// Shown while the first stream connects. The streams have their own windows, and
// StreamHost switches between them until the user leaves.
FocusScope {
    id: segue

    property string computerUuid
    property string name
    property int appId: 0
    property string progress: ""

    // The PC on the home screen that this page grows out of, in the window
    property rect origin
    property url picture
    property int number: 0
    property color color: Theme.ink
    readonly property bool grows: origin.width > 0

    function stageChanged(text) {
        progress = text
    }

    function streamShown() {
        spinner.visible = false
        window.visible = false
    }

    function reconnecting(pcName) {
        name = pcName
        progress = ""
        spinner.visible = true
        window.visible = true
    }

    function warning(text) {
        ToolTip.show(text, 4000)
    }

    function exitRequested() {
        Qt.quit()
    }

    function streamsClosed(error) {
        // After a stream, the window must come back with the PCs already in it
        if (window.visible) {
            stackView.pop()
        }
        else {
            stackView.pop(StackView.Immediate)
            window.visible = true
        }
        window.raise()
        window.requestActivate()

        if (error) {
            streamSegueErrorDialog.quitAfter = false
            streamSegueErrorDialog.text = error
            streamSegueErrorDialog.open()
        }
    }

    // Not when the page has arrived, because connecting shouldn't wait for an animation
    StackView.onActivating: {
        // It keeps its place, so that nothing jumps when it goes
        toolBar.opacity = 0
        toolBar.enabled = false
        forceActiveFocus()

        // The stream uses the gamepads now
        SystemProperties.waitForAsyncLoad()
        SdlGamepadKeyNavigation.disable()

        StreamHost.stageChanged.connect(stageChanged)
        StreamHost.streamShown.connect(streamShown)
        StreamHost.reconnecting.connect(reconnecting)
        StreamHost.warning.connect(warning)
        StreamHost.exitRequested.connect(exitRequested)
        StreamHost.streamsClosed.connect(streamsClosed)
        StreamHost.open(ComputerManager, computerUuid, appId, Screen.virtualX, Screen.virtualY)
    }

    StackView.onDeactivating: {
        StreamHost.stageChanged.disconnect(stageChanged)
        StreamHost.streamShown.disconnect(streamShown)
        StreamHost.reconnecting.disconnect(reconnecting)
        StreamHost.warning.disconnect(warning)
        StreamHost.exitRequested.disconnect(exitRequested)
        StreamHost.streamsClosed.disconnect(streamsClosed)

        toolBar.opacity = 1
        toolBar.enabled = true
        SdlGamepadKeyNavigation.enable()
    }

    Keys.onEscapePressed: StreamHost.closeAll()

    Rectangle {
        id: screen
        readonly property real toolBarSpace: segue.Window.height - segue.height
        property real progress: segue.grows ? 0 : 1

        // Covers the whole window at the end, with the place of the toolbar
        x: segue.origin.x * (1 - progress)
        y: segue.origin.y * (1 - progress) - toolBarSpace
        width: segue.origin.width + (segue.width - segue.origin.width) * progress
        height: segue.origin.height + (segue.height + toolBarSpace - segue.origin.height) * progress
        radius: 4 * (1 - progress)
        color: segue.color
        visible: segue.grows

        Image {
            anchors.fill: parent
            source: segue.picture
            fillMode: Image.PreserveAspectCrop
        }

        Text {
            anchors.centerIn: parent
            visible: segue.picture == ""
            text: segue.number
            color: Theme.mist
            opacity: Math.max(0, 1 - screen.progress * 1.4)
            font.family: Theme.font
            font.pixelSize: segue.origin.height * 0.42
        }

        // Dims the picture for the text on top of it
        Rectangle {
            anchors.fill: parent
            color: Theme.ink
            opacity: 0.82 * screen.progress
        }

        NumberAnimation on progress {
            running: segue.grows
            from: 0
            to: 1
            duration: Theme.slow
            easing.type: Easing.OutCubic
        }
    }

    Column {
        id: status
        opacity: segue.grows ? screen.progress * screen.progress : 1
        anchors.centerIn: parent
        spacing: 14

        BusyIndicator {
            id: spinner
            anchors.horizontalCenter: parent.horizontalCenter
            running: visible
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Connecting to %1").arg(segue.name)
            textFormat: Text.PlainText
            color: Theme.mist
            font.family: Theme.font
            font.pixelSize: 24
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: segue.progress ? segue.progress : " "
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: 14
        }

        PcButton {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Cancel")
            onClicked: StreamHost.closeAll()
        }
    }

    Text {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 40
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: status.opacity
        text: qsTr("Press %1 in the stream for the menu").arg("Ctrl+Alt+Shift+Space")
        color: Theme.dim
        font.family: Theme.font
        font.pixelSize: 15
    }
}
