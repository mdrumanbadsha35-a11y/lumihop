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
        window.visible = true
        window.raise()
        window.requestActivate()
        stackView.pop()

        if (error) {
            streamSegueErrorDialog.quitAfter = false
            streamSegueErrorDialog.text = error
            streamSegueErrorDialog.open()
        }
    }

    StackView.onActivated: {
        toolBar.visible = false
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

        toolBar.visible = true
        SdlGamepadKeyNavigation.enable()
    }

    Keys.onEscapePressed: StreamHost.closeAll()

    Column {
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
        text: qsTr("Press %1 in the stream for the menu").arg("Ctrl+Alt+Shift+Space")
        color: Theme.dim
        font.family: Theme.font
        font.pixelSize: 15
    }
}
