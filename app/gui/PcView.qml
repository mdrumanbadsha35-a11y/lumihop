import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

import ComputerModel 1.0

import ComputerManager 1.0
import StreamHost 1.0
import StreamingPreferences 1.0
import SystemProperties 1.0
import SdlGamepadKeyNavigation 1.0

Flickable {
    id: pcView

    property ComputerModel computerModel : createModel()

    // The PC used last gets the big screen
    property int heroIndex: 0

    // Layout. With enough room, the first two other PCs go beside the big screen.
    readonly property int count: screens.count
    readonly property real margin: Math.max(24, (width - 1360) / 2)
    readonly property real gap: 28
    readonly property real space: width - 2 * margin
    readonly property bool hasSide: count > 1 && space >= 760
    readonly property real sideWidth: hasSide ? Math.min((space - gap) * 0.36, 420) : 0
    readonly property real heroWidth: Math.min(hasSide ? space - gap - sideWidth : space, 940,
                                               Math.max(320, (height - 150) * 16 / 9))
    readonly property int columns: Math.max(1, Math.floor((space + gap) / (240 + gap)))
    readonly property real tileWidth: Math.min((space - (columns - 1) * gap) / columns, 420)
    readonly property real tileHeight: tileWidth * 9 / 16 + 56
    readonly property real sideTileWidth: Math.min(sideWidth, (heroWidth * 9 / 16 + 72 - gap / 2 - 112) / 2 * 16 / 9)
    readonly property real sideTileHeight: sideTileWidth * 9 / 16 + 56
    readonly property real heroHeight: heroWidth * 9 / 16 + 72
    readonly property int sideCount: hasSide ? 2 : 0
    readonly property int rows: Math.ceil(Math.max(0, count - 1 - sideCount) / columns)
    readonly property real groupWidth: hasSide ? heroWidth + gap + sideTileWidth : heroWidth
    readonly property real startX: rows > 0 ? margin : (width - groupWidth) / 2

    focus: true
    activeFocusOnTab: true
    contentWidth: width
    contentHeight: 28 + heroHeight + rows * (tileHeight + gap) + 28
    boundsBehavior: Flickable.StopAtBounds
    objectName: qsTr("Your PCs")

    // Position in the layout: 0 is the big screen, then the others in their usual order
    function placeOf(index) {
        return index === heroIndex ? 0 : (index < heroIndex ? index + 1 : index)
    }

    function indexAt(place) {
        return place === 0 ? heroIndex : (place <= heroIndex ? place - 1 : place)
    }

    function placeY(place) {
        if (place === 0) {
            return 28
        }
        if (place <= sideCount) {
            return 28 + (place - 1) * (sideTileHeight + gap / 2)
        }
        return 28 + heroHeight + gap + Math.floor((place - 1 - sideCount) / columns) * (tileHeight + gap)
    }

    function focusPlace(place, reason) {
        if (place < 0) {
            // Above the first PC is the toolbar
            settingsButton.forceActiveFocus(Qt.TabFocusReason)
        }
        else if (place < count) {
            var item = screens.itemAt(indexAt(place))
            item.forceActiveFocus(reason === undefined ? Qt.TabFocusReason : reason)
            // Where it is going to be, because it may be moving
            var top = placeY(place)
            var bottom = top + (place === 0 ? heroHeight : place <= sideCount ? sideTileHeight : tileHeight)
            if (top < contentY) {
                scroll.to(top - 28)
            }
            else if (bottom > contentY + height) {
                scroll.to(bottom - height + 28)
            }
        }
    }

    // PCs only move when their order changes, and not with the size of the window
    property bool arranging: false

    function updateOrder() {
        var index = computerModel.getMostRecentIndex()
        if (index !== heroIndex) {
            // Nobody saw the old order if the window was hidden
            if (window.visible) {
                arranging = true
                arrangingTimer.restart()
            }
            heroIndex = index
        }
    }

    Timer {
        id: arrangingTimer
        interval: Theme.slow + 50
        onTriggered: arranging = false
    }

    function updateScreens() {
        computerModel.refresh()
        updateOrder()
    }

    onActiveFocusChanged: {
        if (activeFocus && count > 0) {
            // The outline is only useful without a mouse
            focusPlace(0, SdlGamepadKeyNavigation.getConnectedGamepads() > 0 ? Qt.TabFocusReason : Qt.OtherFocusReason)
        }
    }

    Keys.onPressed: function(event) {
        // The number on each screen opens it
        var number = event.key - Qt.Key_1
        if (event.modifiers === Qt.NoModifier && number >= 0 && number < 9 && number < count) {
            screens.itemAt(number).open()
            event.accepted = true
        }
    }

    // Note: Any initialization done here that is critical for streaming must
    // also be done in CliStartStreamSegue.qml, since this code does not run
    // for command-line initiated streams.
    StackView.onActivated: {
        // Setup signals on CM
        ComputerManager.computerAddCompleted.connect(addComplete)

        // A stream may just have ended
        updateScreens()
    }

    StackView.onDeactivating: {
        ComputerManager.computerAddCompleted.disconnect(addComplete)
    }

    Connections {
        target: computerModel
        function onModelReset() { heroIndex = computerModel.getMostRecentIndex() }
        function onRowsRemoved() { updateOrder() }
    }

    function pairingComplete(error)
    {
        // Ignore stale pairing completions if the dialog was already cancelled
        if (!pairDialog.pairingInProgress) {
            return
        }

        // Close the PIN dialog
        pairDialog.close()

        // Display a failed dialog if we got an error
        if (error !== undefined) {
            errorDialog.text = error
            errorDialog.helpText = ""
            errorDialog.open()
        }
    }

    function addComplete(success, detectedPortBlocking)
    {
        if (!success) {
            errorDialog.text = qsTr("Unable to connect to the specified PC.")

            if (detectedPortBlocking) {
                errorDialog.text += "\n\n" + qsTr("This PC's Internet connection is blocking Moonlight. Streaming over the Internet may not work while connected to this network.")
                errorDialog.helpText = ""
            }
            else {
                errorDialog.helpText = qsTr("Click the Help button for possible solutions.")
            }

            errorDialog.open()
        }
    }

    function createModel()
    {
        var model = Qt.createQmlObject('import ComputerModel 1.0; ComputerModel {}', pcView, '')
        model.initialize(ComputerManager)
        model.pairingCompleted.connect(pairingComplete)
        model.connectionTestCompleted.connect(testConnectionDialog.connectionTestComplete)
        return model
    }

    // Opens the PC's desktop, or whatever is already running there
    function openPc(index, uuid, name, screen)
    {
        if (pcView.StackView.status !== StackView.Active) {
            return
        }

        var appName = computerModel.getDefaultAppName(index)
        if (!appName) {
            openApps(uuid, name, false)
            return
        }

        if (StreamHost.available) {
            var origin = screen.screenItem.mapToItem(null, 0, 0)
            stackView.growing = true
            stackView.push("qrc:/gui/StreamHostSegue.qml", {
                               "computerUuid": uuid,
                               "name": name,
                               "origin": Qt.rect(origin.x, origin.y, screen.screenItem.width, screen.screenItem.height),
                               "picture": screen.pictureSource,
                               "number": screen.number,
                               "color": screen.screenColor
                           })
            stackView.growing = false
            return
        }

        var component = Qt.createComponent("StreamSegue.qml")
        stackView.push(component, {
                           "appName": name,
                           "session": computerModel.createDefaultSession(index)
                       })
    }

    function openApps(uuid, name, showHidden)
    {
        if (pcView.StackView.status !== StackView.Active) {
            return
        }

        var component = Qt.createComponent("AppView.qml")
        // showGames keeps the app list open instead of launching the direct launch app
        stackView.push(component, {"computerUuid": uuid, "objectName": name, "showGames": true, "showHiddenGames": showHidden})
    }

    function startPairing(index)
    {
        if (!pairDialog.pairingInProgress) {
            var pin = computerModel.generatePinString()

            // Kick off pairing in the background
            computerModel.pairComputer(index, pin)

            // Display the pairing dialog
            pairDialog.pin = pin
            pairDialog.open()
        }
    }

    Column {
        width: Math.min(parent.width - 48, 460)
        x: (pcView.width - width) / 2
        y: Math.max(40, (pcView.height - height) / 2 - 30)
        spacing: 14
        visible: pcView.count === 0

        Text {
            width: parent.width
            text: StreamingPreferences.enableMdns ? qsTr("Looking for PCs on your network") : qsTr("Add your first PC")
            color: Theme.mist
            font.family: Theme.font
            font.pixelSize: 26
            wrapMode: Text.Wrap
        }

        Text {
            width: parent.width
            text: qsTr("PCs that run Sunshine appear here by themselves. If yours is somewhere else, for example on Tailscale, add it by its address.")
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: 15
            lineHeight: 1.3
            wrapMode: Text.Wrap
        }

        PcButton {
            text: qsTr("Add PC")
            primary: true
            onClicked: addPcDialog.open()
        }
    }

    Timer {
        id: clock
        property double now: Date.now()
        interval: 30000
        repeat: true
        running: pcView.visible
        triggeredOnStart: true
        onTriggered: now = Date.now()
    }

    Repeater {
        id: screens
        model: computerModel

        delegate: PcScreen {
            readonly property int place: pcView.placeOf(index)
            readonly property int tile: place - 1 - pcView.sideCount

            number: index + 1
            now: clock.now
            big: place === 0
            x: place === 0 ? pcView.startX
                           : tile < 0 ? pcView.startX + pcView.heroWidth + pcView.gap
                                      : pcView.margin + (tile % pcView.columns) * (pcView.tileWidth + pcView.gap)
            y: pcView.placeY(place)
            width: place === 0 ? pcView.heroWidth : tile < 0 ? pcView.sideTileWidth : pcView.tileWidth
            // The one that becomes big passes in front of the others
            z: big ? 1 : 0

            Behavior on x { enabled: pcView.arranging; NumberAnimation { duration: Theme.slow; easing.type: Easing.InOutCubic } }
            Behavior on y { enabled: pcView.arranging; NumberAnimation { duration: Theme.slow; easing.type: Easing.InOutCubic } }
            Behavior on width { enabled: pcView.arranging; NumberAnimation { duration: Theme.slow; easing.type: Easing.InOutCubic } }

            onMoveFocus: function(step) { pcView.focusPlace(place + step) }

            onOpenRequested: {
                if (!model.serverSupported) {
                    errorDialog.text = qsTr("The version of GeForce Experience on %1 is not supported by this build of Moonlight. You must update Moonlight to stream from %1.").arg(model.name)
                    errorDialog.helpText = ""
                    errorDialog.open()
                }
                else if (model.paired) {
                    pcView.openPc(index, model.uuid, model.name, this)
                }
                else {
                    pcView.startPairing(index)
                }
            }
            onWakeRequested: computerModel.wakeComputer(index)
            onAppsRequested: function(showHidden) { pcView.openApps(model.uuid, model.name, showHidden) }
            onPictureToggled: computerModel.setPictureEnabled(model.uuid, !model.pictureEnabled)
            onTestRequested: {
                computerModel.testConnectionForComputer(index)
                testConnectionDialog.open()
            }
            onRenameRequested: {
                renamePcDialog.pcUuid = model.uuid
                renamePcDialog.originalName = model.name
                renamePcDialog.open()
            }
            onRemoveRequested: {
                deletePcDialog.pcUuid = model.uuid
                deletePcDialog.pcName = model.name
                deletePcDialog.open()
            }
            onDetailsRequested: {
                showPcDetailsDialog.pcDetails = model.details
                showPcDetailsDialog.open()
            }
        }
    }

    ErrorMessageDialog {
        id: errorDialog

        // Using Setup-Guide here instead of Troubleshooting because it's likely that users
        // will arrive here by forgetting to enable GameStream or not forwarding ports.
        helpUrl: "https://github.com/moonlight-stream/moonlight-docs/wiki/Setup-Guide"
    }

    NavigableMessageDialog {
        id: pairDialog
        closePolicy: Popup.CloseOnEscape

        // don't allow edits to the rest of the window while open
        property string pin : "0000"
        property bool pairingInProgress : false
        text:qsTr("Please enter %1 on your host PC. This dialog will close when pairing is completed.").arg(pin)+"\n\n"+
             qsTr("If your host PC is running Sunshine, navigate to the Sunshine web UI to enter the PIN.")
        standardButtons: Dialog.Cancel
        onAboutToShow: {
            pairingInProgress = true
        }
        onAboutToHide: {
            pairingInProgress = false
        }
        onRejected: {
            // FIXME: We should interrupt pairing here
        }
    }

    NavigableMessageDialog {
        id: deletePcDialog
        // don't allow edits to the rest of the window while open
        property string pcUuid : ""
        property string pcName : ""
        text: qsTr("Are you sure you want to remove '%1'?").arg(pcName)
        standardButtons: Dialog.Yes | Dialog.No

        onAccepted: {
            computerModel.deleteComputer(pcUuid)
        }
    }

    NavigableMessageDialog {
        id: testConnectionDialog
        closePolicy: Popup.CloseOnEscape
        standardButtons: Dialog.Ok

        onAboutToShow: {
            testConnectionDialog.text = qsTr("Moonlight is testing your network connection to determine if any required ports are blocked.") + "\n\n" + qsTr("This may take a few seconds…")
            showSpinner = true
        }

        function connectionTestComplete(result, blockedPorts)
        {
            if (result === -1) {
                text = qsTr("The network test could not be performed because none of Moonlight's connection testing servers were reachable from this PC. Check your Internet connection or try again later.")
                imageSrc = "qrc:/res/baseline-warning-24px.svg"
            }
            else if (result === 0) {
                text = qsTr("This network does not appear to be blocking Moonlight. If you still have trouble connecting, check your PC's firewall settings.") + "\n\n" + qsTr("If you are trying to stream over the Internet, install the Moonlight Internet Hosting Tool on your gaming PC and run the included Internet Streaming Tester to check your gaming PC's Internet connection.")
                imageSrc = "qrc:/res/baseline-check_circle_outline-24px.svg"
            }
            else {
                text = qsTr("Your PC's current network connection seems to be blocking Moonlight. Streaming over the Internet may not work while connected to this network.") + "\n\n" + qsTr("The following network ports were blocked:") + "\n"
                text += blockedPorts
                imageSrc = "qrc:/res/baseline-error_outline-24px.svg"
            }

            // Stop showing the spinner and show the image instead
            showSpinner = false
        }
    }

    NavigableDialog {
        id: renamePcDialog
        property string label: qsTr("Enter the new name for this PC:")
        property string originalName
        property string pcUuid : ""

        standardButtons: Dialog.Ok | Dialog.Cancel

        onOpened: {
            // Force keyboard focus on the textbox so keyboard navigation works
            editText.forceActiveFocus()
        }

        onClosed: {
            editText.clear()
        }

        onAccepted: {
            if (editText.text) {
                computerModel.renameComputer(pcUuid, editText.text)
            }
        }

        ColumnLayout {
            Label {
                text: renamePcDialog.label
                font.bold: true
            }

            TextField {
                id: editText
                placeholderText: renamePcDialog.originalName
                Layout.fillWidth: true
                focus: true

                Keys.onReturnPressed: {
                    renamePcDialog.accept()
                }

                Keys.onEnterPressed: {
                    renamePcDialog.accept()
                }
            }
        }
    }

    NavigableMessageDialog {
        id: showPcDetailsDialog
        property string pcDetails : "";
        text: showPcDetailsDialog.pcDetails
        imageSrc: "qrc:/res/baseline-help_outline-24px.svg"
        standardButtons: Dialog.Ok
    }

    ScrollBar.vertical: ScrollBar {}
    SmoothScroll {
        id: scroll
        view: pcView
    }
}
