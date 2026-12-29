import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.2
import QtQuick.Window 2.2

import StreamingPreferences 1.0
import ComputerManager 1.0
import SdlGamepadKeyNavigation 1.0
import SystemProperties 1.0
import AutoUpdateChecker 1.0

FocusScope {
    id: settingsPage
    objectName: qsTr("Settings")

    signal languageChanged()

    property int group: 0
    readonly property var groupNames: [qsTr("Picture"), qsTr("Sound"), qsTr("Mouse and keys"), qsTr("Sharing"), qsTr("Controllers"), qsTr("Advanced")]

    // The group list moves to the top in narrow windows
    readonly property bool narrow: width < 760

    function showGroup(index) {
        if (index === group) {
            return
        }
        groupChange.direction = index > group ? 1 : -1
        // Running first, because the marker only moves for a change of the group
        groupChange.restart()
        group = index
        scroll.jump(0)
    }

    StackView.onActivated: {
        // This enables Tab and BackTab based navigation rather than arrow keys.
        // It is required to shift focus between controls on the settings page.
        SdlGamepadKeyNavigation.setUiNavMode(true)

        // Highlight the first item if a gamepad is connected
        if (SdlGamepadKeyNavigation.getConnectedGamepads() > 0) {
            groupButtons.itemAt(group).forceActiveFocus(Qt.TabFocusReason)
        }
    }

    StackView.onDeactivating: {
        SdlGamepadKeyNavigation.setUiNavMode(false)

        // Save the prefs so the Session can observe the changes
        StreamingPreferences.save()
    }

    Component.onDestruction: {
        // Also save preferences on destruction, since we won't get a
        // deactivating callback if the user just closes Moonlight
        StreamingPreferences.save()
    }

    // The new group comes from the side where its name is
    ParallelAnimation {
        id: groupChange
        property int direction: 1
        NumberAnimation { target: groupPages; property: "opacity"; from: 0; to: 1; duration: Theme.steady; easing.type: Easing.OutCubic }
        NumberAnimation { target: groupShift; property: "y"; from: 22 * groupChange.direction; to: 0; duration: Theme.steady; easing.type: Easing.OutCubic }
    }

    // Marks the current group, and moves to the next one
    Rectangle {
        readonly property Item place: groupButtons.count > settingsPage.group ? groupButtons.itemAt(settingsPage.group) : null

        x: groupList.x + (place ? place.x : 0)
        y: groupList.y + (place ? place.y : 0)
        width: place ? place.width : 0
        height: place ? place.height : 0
        radius: 4
        color: Theme.deck

        Behavior on x { enabled: groupChange.running; NumberAnimation { duration: Theme.steady; easing.type: Easing.OutCubic } }
        Behavior on y { enabled: groupChange.running; NumberAnimation { duration: Theme.steady; easing.type: Easing.OutCubic } }
        Behavior on width { enabled: groupChange.running; NumberAnimation { duration: Theme.steady; easing.type: Easing.OutCubic } }
    }

    Flow {
        id: groupList
        x: 24
        y: 20
        width: settingsPage.narrow ? parent.width - 48 : 190
        spacing: 4

        Repeater {
            id: groupButtons
            model: settingsPage.groupNames

            AbstractButton {
                id: groupButton
                readonly property bool current: settingsPage.group === index
                width: settingsPage.narrow ? groupLabel.implicitWidth : groupList.width
                height: 38
                focus: index === 0
                hoverEnabled: true
                activeFocusOnTab: true
                text: modelData
                Accessible.role: Accessible.PageTab

                onClicked: settingsPage.showGroup(index)
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()

                background: Rectangle {
                    radius: 4
                    color: groupButton.down ? Theme.deckHover : Theme.deck
                    opacity: groupButton.down ? 1 : groupButton.hovered && !groupButton.current ? 0.6 : groupButton.visualFocus ? 1 : 0
                    Behavior on opacity {
                        enabled: !groupButton.down
                        NumberAnimation { duration: Theme.quick }
                    }
                    border.width: groupButton.visualFocus ? 2 : 0
                    border.color: Theme.moon
                }

                contentItem: Text {
                    id: groupLabel
                    text: groupButton.text
                    leftPadding: 14
                    rightPadding: 14
                    color: groupButton.current || groupButton.down ? Theme.mist : Theme.dim
                    Behavior on color { ColorAnimation { duration: Theme.quick } }
                    font.family: Theme.font
                    font.pixelSize: 16
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    Flickable {
        id: page
        anchors.left: settingsPage.narrow ? parent.left : groupList.right
        anchors.leftMargin: settingsPage.narrow ? 24 : 40
        anchors.right: parent.right
        anchors.top: settingsPage.narrow ? groupList.bottom : parent.top
        anchors.topMargin: settingsPage.narrow ? 14 : 20
        anchors.bottom: parent.bottom
        clip: true
        contentHeight: groupPages.height + 40
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: ScrollBar {}

        SmoothScroll {
            id: scroll
            view: page
        }

        function isChildOfFlickable(item) {
            while (item) {
                if (item.parent === contentItem) {
                    return true
                }

                item = item.parent
            }
            return false
        }

        Window.onActiveFocusItemChanged: {
            var item = Window.activeFocusItem

            // Ignore elements outside of the page, like the toolbar buttons
            if (!item || !isChildOfFlickable(item)) {
                return
            }

            // Map the focus item's position into our content item's coordinate space
            var pos = item.mapToItem(contentItem, 0, 0)

            // Ensure some extra space is visible around the element we're scrolling to
            var scrollMargin = height > 100 ? 50 : 0

            if (pos.y - scrollMargin < contentY) {
                scroll.to(pos.y - scrollMargin)
            }
            else if (pos.y + item.height + scrollMargin > contentY + height) {
                scroll.to(pos.y + item.height + scrollMargin - height)
            }
        }

        // All groups exist all the time, because some settings affect others.
        // NB: That means that hidden settings must load their value too. Never
        // check "visible" for that, since it is false in every group but one.
        Column {
            id: groupPages
            width: Math.min(page.width - 24, 720)
            transform: Translate { id: groupShift }

            // Picture
            Column {
                width: parent.width
                visible: settingsPage.group === 0

                SettingRow {
                    title: qsTr("Resolution")
                    hint: qsTr("How sharp the picture is. A size too high for your PC or network causes stutter.")

                    AutoResizingComboBox {
                        property int lastIndexValue

                        function addDetectedResolution(friendlyNamePrefix, rect) {
                            var indexToAdd = 0
                            for (var j = 0; j < resolutionComboBox.count; j++) {
                                var existing_width = parseInt(resolutionListModel.get(j).video_width);
                                var existing_height = parseInt(resolutionListModel.get(j).video_height);

                                if (rect.width === existing_width && rect.height === existing_height) {
                                    // Duplicate entry, skip
                                    indexToAdd = -1
                                    break
                                }
                                else if (rect.width * rect.height > existing_width * existing_height) {
                                    // Candidate entrypoint after this entry
                                    indexToAdd = j + 1
                                }
                            }

                            // Insert this display's resolution if it's not a duplicate
                            if (indexToAdd >= 0) {
                                resolutionListModel.insert(indexToAdd,
                                                           {
                                                               "text": friendlyNamePrefix+" ("+rect.width+"x"+rect.height+")",
                                                               "video_width": ""+rect.width,
                                                               "video_height": ""+rect.height,
                                                               "is_custom": false
                                                           })
                            }
                        }

                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            // Refresh display data before using it to build the list
                            SystemProperties.refreshDisplays()

                            // Add native and safe area resolutions for all attached displays
                            var done = false
                            for (var displayIndex = 0; !done; displayIndex++) {
                                var screenRect = SystemProperties.getNativeResolution(displayIndex);
                                var safeAreaRect = SystemProperties.getSafeAreaResolution(displayIndex);

                                if (screenRect.width === 0) {
                                    // Exceeded max count of displays
                                    done = true
                                    break
                                }

                                addDetectedResolution(qsTr("Native"), screenRect)
                                addDetectedResolution(qsTr("Native (Excluding Notch)"), safeAreaRect)
                            }

                            // Prune resolutions that are over the decoder's maximum
                            var max_pixels = SystemProperties.maximumResolution.width * SystemProperties.maximumResolution.height;
                            if (max_pixels > 0) {
                                for (var j = 0; j < resolutionComboBox.count; j++) {
                                    var existing_width = parseInt(resolutionListModel.get(j).video_width);
                                    var existing_height = parseInt(resolutionListModel.get(j).video_height);

                                    if (existing_width * existing_height > max_pixels) {
                                        resolutionListModel.remove(j)
                                        j--
                                    }
                                }
                            }

                            // load the saved width/height, and iterate through the ComboBox until a match is found
                            // and set it to that index.
                            var saved_width = StreamingPreferences.width
                            var saved_height = StreamingPreferences.height
                            var index_set = false
                            for (var i = 0; i < resolutionListModel.count; i++) {
                                var el_width = parseInt(resolutionListModel.get(i).video_width);
                                var el_height = parseInt(resolutionListModel.get(i).video_height);

                                if (saved_width === el_width && saved_height === el_height) {
                                    currentIndex = i
                                    index_set = true
                                    break
                                }
                            }

                            if (!index_set) {
                                // We did not find a match. This must be a custom resolution.
                                resolutionListModel.append({
                                                               "text": qsTr("Custom")+" ("+StreamingPreferences.width+"x"+StreamingPreferences.height+")",
                                                               "video_width": ""+StreamingPreferences.width,
                                                               "video_height": ""+StreamingPreferences.height,
                                                               "is_custom": true
                                                           })
                                currentIndex = resolutionListModel.count - 1
                            }
                            else {
                                resolutionListModel.append({
                                                               "text": qsTr("Custom"),
                                                               "video_width": "",
                                                               "video_height": "",
                                                               "is_custom": true
                                                           })
                            }

                            // Since we don't call activate() here, we need to trigger
                            // width calculation manually
                            recalculateWidth()

                            lastIndexValue = currentIndex
                        }

                        id: resolutionComboBox
                        maximumWidth: 320
                        textRole: "text"
                        model: ListModel {
                            id: resolutionListModel
                            // Other elements may be added at runtime
                            // based on attached display resolution
                            ListElement {
                                text: qsTr("720p")
                                video_width: "1280"
                                video_height: "720"
                                is_custom: false
                            }
                            ListElement {
                                text: qsTr("1080p")
                                video_width: "1920"
                                video_height: "1080"
                                is_custom: false
                            }
                            ListElement {
                                text: qsTr("1440p")
                                video_width: "2560"
                                video_height: "1440"
                                is_custom: false
                            }
                            ListElement {
                                text: qsTr("4K")
                                video_width: "3840"
                                video_height: "2160"
                                is_custom: false
                            }
                        }

                        function updateBitrateForSelection() {
                            var selectedWidth = parseInt(resolutionListModel.get(currentIndex).video_width)
                            var selectedHeight = parseInt(resolutionListModel.get(currentIndex).video_height)

                            // Only modify the bitrate if the values actually changed
                            if (StreamingPreferences.width !== selectedWidth || StreamingPreferences.height !== selectedHeight) {
                                StreamingPreferences.width = selectedWidth
                                StreamingPreferences.height = selectedHeight

                                if (StreamingPreferences.autoAdjustBitrate) {
                                    StreamingPreferences.bitrateKbps = slider.defaultBitrateKbps
                                    slider.value = StreamingPreferences.bitrateKbps
                                }
                            }

                            lastIndexValue = currentIndex
                        }

                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated : {
                            if (resolutionListModel.get(currentIndex).is_custom) {
                                customResolutionDialog.open()
                            }
                            else {
                                updateBitrateForSelection()
                            }
                        }

                        NavigableDialog {
                            id: customResolutionDialog
                            standardButtons: Dialog.Ok | Dialog.Cancel
                            onOpened: {
                                // Force keyboard focus on the textbox so keyboard navigation works
                                widthField.forceActiveFocus()

                                // standardButton() was added in Qt 5.10, so we must check for it first
                                if (customResolutionDialog.standardButton) {
                                    customResolutionDialog.standardButton(Dialog.Ok).enabled = customResolutionDialog.isInputValid()
                                }
                            }

                            onClosed: {
                                widthField.clear()
                                heightField.clear()
                            }

                            onRejected: {
                                resolutionComboBox.currentIndex = resolutionComboBox.lastIndexValue
                            }

                            function isInputValid() {
                                // If we have text in either textbox that isn't valid,
                                // reject the input.
                                if ((!widthField.acceptableInput && widthField.text) ||
                                        (!heightField.acceptableInput && heightField.text)) {
                                    return false
                                }

                                // The textboxes need to have text or placeholder text
                                if ((!widthField.text && !widthField.placeholderText) ||
                                        (!heightField.text && !heightField.placeholderText)) {
                                    return false
                                }

                                return true
                            }

                            onAccepted: {
                                // Reject if there's invalid input
                                if (!isInputValid()) {
                                    reject()
                                    return
                                }

                                var width = widthField.text ? Number.fromLocaleString(Qt.locale(), widthField.text).toString() : widthField.placeholderText
                                var height = heightField.text ? Number.fromLocaleString(Qt.locale(), heightField.text).toString() : heightField.placeholderText

                                // Find and update the custom entry
                                for (var i = 0; i < resolutionListModel.count; i++) {
                                    if (resolutionListModel.get(i).is_custom) {
                                        resolutionListModel.setProperty(i, "video_width", width)
                                        resolutionListModel.setProperty(i, "video_height", height)
                                        resolutionListModel.setProperty(i, "text", qsTr("Custom")+" ("+width+"x"+height+")")

                                        // Now update the bitrate using the custom resolution
                                        resolutionComboBox.currentIndex = i
                                        resolutionComboBox.updateBitrateForSelection()

                                        // Update the combobox width too
                                        resolutionComboBox.recalculateWidth()
                                        break
                                    }
                                }
                            }

                            ColumnLayout {
                                Label {
                                    text: qsTr("Custom resolutions are not officially supported by GeForce Experience, so it will not set your host display resolution. You will need to set it manually while in game.") + "\n\n" +
                                          qsTr("Resolutions that are not supported by your client or host PC may cause streaming errors.") + "\n"
                                    wrapMode: Label.WordWrap
                                    Layout.maximumWidth: 300
                                }

                                Label {
                                    text: qsTr("Enter a custom resolution:")
                                    font.bold: true
                                }

                                RowLayout {
                                    TextField {
                                        id: widthField
                                        maximumLength: 5
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        placeholderText: resolutionListModel.get(resolutionComboBox.currentIndex).video_width
                                        validator: IntValidator{bottom:256; top:8192}
                                        focus: true

                                        onTextChanged: {
                                            // standardButton() was added in Qt 5.10, so we must check for it first
                                            if (customResolutionDialog.standardButton) {
                                                customResolutionDialog.standardButton(Dialog.Ok).enabled = customResolutionDialog.isInputValid()
                                            }
                                        }

                                        Keys.onReturnPressed: {
                                            customResolutionDialog.accept()
                                        }

                                        Keys.onEnterPressed: {
                                            customResolutionDialog.accept()
                                        }
                                    }

                                    Label {
                                        text: "x"
                                        font.bold: true
                                    }

                                    TextField {
                                        id: heightField
                                        maximumLength: 5
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        placeholderText: resolutionListModel.get(resolutionComboBox.currentIndex).video_height
                                        validator: IntValidator{bottom:256; top:8192}

                                        onTextChanged: {
                                            // standardButton() was added in Qt 5.10, so we must check for it first
                                            if (customResolutionDialog.standardButton) {
                                                customResolutionDialog.standardButton(Dialog.Ok).enabled = customResolutionDialog.isInputValid()
                                            }
                                        }

                                        Keys.onReturnPressed: {
                                            customResolutionDialog.accept()
                                        }

                                        Keys.onEnterPressed: {
                                            customResolutionDialog.accept()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                SettingRow {
                    title: qsTr("Smoothness")
                    hint: qsTr("Frames per second. More looks smoother and uses more data.")

                    AutoResizingComboBox {
                        property int lastIndexValue

                        function updateBitrateForSelection() {
                            // Only modify the bitrate if the values actually changed
                            var selectedFps = parseInt(model.get(fpsComboBox.currentIndex).video_fps)
                            if (StreamingPreferences.fps !== selectedFps) {
                                StreamingPreferences.fps = selectedFps

                                if (StreamingPreferences.autoAdjustBitrate) {
                                    StreamingPreferences.bitrateKbps = slider.defaultBitrateKbps
                                    slider.value = StreamingPreferences.bitrateKbps
                                }
                            }

                            lastIndexValue = currentIndex
                        }

                        NavigableDialog {
                            function isInputValid() {
                                // If we have text that isn't valid, reject the input.
                                if (!fpsField.acceptableInput && fpsField.text) {
                                    return false
                                }

                                // The textbox needs to have text or placeholder text
                                if (!fpsField.text && !fpsField.placeholderText) {
                                    return false
                                }

                                return true
                            }

                            id: customFpsDialog
                            standardButtons: Dialog.Ok | Dialog.Cancel
                            onOpened: {
                                // Force keyboard focus on the textbox so keyboard navigation works
                                fpsField.forceActiveFocus()

                                // standardButton() was added in Qt 5.10, so we must check for it first
                                if (customFpsDialog.standardButton) {
                                    customFpsDialog.standardButton(Dialog.Ok).enabled = customFpsDialog.isInputValid()
                                }
                            }

                            onClosed: {
                                fpsField.clear()
                            }

                            onRejected: {
                                fpsComboBox.currentIndex = fpsComboBox.lastIndexValue
                            }

                            onAccepted: {
                                // Reject if there's invalid input
                                if (!isInputValid()) {
                                    reject()
                                    return
                                }

                                var fps = fpsField.text ? Number.fromLocaleString(Qt.locale(), fpsField.text).toString() : fpsField.placeholderText

                                // Find and update the custom entry
                                for (var i = 0; i < fpsListModel.count; i++) {
                                    if (fpsListModel.get(i).is_custom) {
                                        fpsListModel.setProperty(i, "video_fps", fps)
                                        fpsListModel.setProperty(i, "text", qsTr("Custom (%1 FPS)").arg(fps))

                                        // Now update the bitrate using the custom resolution
                                        fpsComboBox.currentIndex = i
                                        fpsComboBox.updateBitrateForSelection()

                                        // Update the combobox width too
                                        fpsComboBox.recalculateWidth()
                                        break
                                    }
                                }
                            }

                            ColumnLayout {
                                Label {
                                    text: qsTr("Enter a custom frame rate:")
                                    font.bold: true
                                }

                                RowLayout {
                                    TextField {
                                        id: fpsField
                                        maximumLength: 4
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        placeholderText: fpsListModel.get(fpsComboBox.currentIndex).video_fps
                                        validator: IntValidator{bottom:10; top:9999}
                                        focus: true

                                        onTextChanged: {
                                            // standardButton() was added in Qt 5.10, so we must check for it first
                                            if (customFpsDialog.standardButton) {
                                                customFpsDialog.standardButton(Dialog.Ok).enabled = customFpsDialog.isInputValid()
                                            }
                                        }

                                        Keys.onReturnPressed: {
                                            customFpsDialog.accept()
                                        }

                                        Keys.onEnterPressed: {
                                            customFpsDialog.accept()
                                        }
                                    }
                                }
                            }
                        }

                        function addRefreshRateOrdered(fpsListModel, refreshRate, description, custom) {
                            var indexToAdd = 0
                            for (var j = 0; j < fpsListModel.count; j++) {
                                var existing_fps = parseInt(fpsListModel.get(j).video_fps);

                                if (refreshRate === existing_fps || (custom && fpsListModel.get(j).is_custom)) {
                                    // Duplicate entry, skip
                                    indexToAdd = -1
                                    break
                                }
                                else if (refreshRate > existing_fps) {
                                    // Candidate entrypoint after this entry
                                    indexToAdd = j + 1
                                }
                            }

                            // Insert this frame rate if it's not a duplicate
                            if (indexToAdd >= 0) {
                                // Custom values always go at the end of the list
                                if (custom) {
                                    indexToAdd = fpsListModel.count
                                }

                                fpsListModel.insert(indexToAdd,
                                                    {
                                                        "text": description,
                                                        "video_fps": ""+refreshRate,
                                                        "is_custom": custom
                                                    })
                            }

                            return indexToAdd
                        }

                        function reinitialize() {
                            // Add native refresh rate for all attached displays
                            var done = false
                            for (var displayIndex = 0; !done; displayIndex++) {
                                var refreshRate = SystemProperties.getRefreshRate(displayIndex);
                                if (refreshRate === 0) {
                                    // Exceeded max count of displays
                                    done = true
                                    break
                                }

                                addRefreshRateOrdered(fpsListModel, refreshRate, qsTr("%1 FPS").arg(refreshRate), false)
                            }

                            var saved_fps = StreamingPreferences.fps
                            var found = false
                            for (var i = 0; i < model.count; i++) {
                                var el_fps = parseInt(model.get(i).video_fps);

                                // Look for a matching frame rate
                                if (saved_fps === el_fps) {
                                    currentIndex = i
                                    found = true
                                    break
                                }
                            }

                            // If we didn't find one, add a custom frame rate for the current value
                            if (!found) {
                                currentIndex = addRefreshRateOrdered(model, saved_fps, qsTr("Custom (%1 FPS)").arg(saved_fps), true)
                            }
                            else {
                                addRefreshRateOrdered(model, "", qsTr("Custom"), true)
                            }

                            recalculateWidth()

                            lastIndexValue = currentIndex
                        }

                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            reinitialize()
                            languageChanged.connect(reinitialize)
                        }

                        model: ListModel {
                            id: fpsListModel
                            // Other elements may be added at runtime
                            ListElement {
                                text: qsTr("30 FPS")
                                video_fps: "30"
                                is_custom: false
                            }
                            ListElement {
                                text: qsTr("60 FPS")
                                video_fps: "60"
                                is_custom: false
                            }
                        }

                        id: fpsComboBox
                        maximumWidth: 320
                        textRole: "text"
                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated : {
                            if (model.get(currentIndex).is_custom) {
                                customFpsDialog.open()
                            }
                            else {
                                updateBitrateForSelection()
                            }
                        }
                    }
                }

                SettingRow {
                    title: qsTr("Data speed: %1 Mbps").arg(slider.value / 1000.0)
                    hint: qsTr("Raise it for a clearer picture. Lower it if your connection is slow.")

                    Column {
                        spacing: 6

                        Slider {
                            id: slider

                            property int defaultBitrateKbps: Math.max(from, Math.min(StreamingPreferences.getDefaultBitrate(StreamingPreferences.width,
                                                                                                                             StreamingPreferences.height,
                                                                                                                             StreamingPreferences.fps,
                                                                                                                             StreamingPreferences.enableYUV444),
                                                                                     to))

                            value: StreamingPreferences.bitrateKbps

                            stepSize: 500
                            from : 500
                            to: StreamingPreferences.unlockBitrate ? 500000 : 150000

                            snapMode: "SnapOnRelease"
                            width: 300
                            Accessible.name: qsTr("Data speed")

                            onValueChanged: {
                                StreamingPreferences.bitrateKbps = value
                            }

                            onMoved: {
                                StreamingPreferences.autoAdjustBitrate = false
                            }
                        }

                        PcButton {
                            id: resetBitrateButton
                            anchors.right: parent.right
                            text: qsTr("Use recommended (%1 Mbps)").arg(slider.defaultBitrateKbps / 1000.0)
                            visible: !StreamingPreferences.autoAdjustBitrate || StreamingPreferences.bitrateKbps !== slider.defaultBitrateKbps
                            onClicked: {
                                StreamingPreferences.bitrateKbps = slider.defaultBitrateKbps
                                StreamingPreferences.autoAdjustBitrate = true
                                slider.value = slider.defaultBitrateKbps
                            }
                        }
                    }
                }

                SettingRow {
                    title: qsTr("Window")
                    hint: qsTr("Full screen usually performs best. Borderless works better with Alt+Tab and screenshots.")
                    visible: SystemProperties.hasDesktopEnvironment

                    AutoResizingComboBox {
                        // This is used on initialization and upon retranslation
                        function reinitialize() {
                            if (!SystemProperties.hasDesktopEnvironment) {
                                // Do nothing if the control won't even be visible
                                return
                            }

                            windowModeListModel.clear()
                            windowModeListModel.append({
                                                           text: qsTr("Fullscreen"),
                                                           val: StreamingPreferences.WM_FULLSCREEN
                                                       })

                            windowModeListModel.append({
                                                           text: qsTr("Borderless windowed"),
                                                           val: StreamingPreferences.WM_FULLSCREEN_DESKTOP
                                                       })

                            windowModeListModel.append({
                                                           text: qsTr("Windowed"),
                                                           val: StreamingPreferences.WM_WINDOWED
                                                       })

                            // Set the recommended option based on the OS
                            for (var i = 0; i < windowModeListModel.count; i++) {
                                var thisWm = windowModeListModel.get(i).val;
                                if (thisWm === StreamingPreferences.recommendedFullScreenMode) {
                                    windowModeListModel.get(i).text += " " + qsTr("(Recommended)")
                                    windowModeListModel.move(i, 0, 1)
                                    break
                                }
                            }

                            currentIndex = 0

                            // Set the current value based on the saved preferences
                            var savedWm = StreamingPreferences.windowMode
                            for (i = 0; i < windowModeListModel.count; i++) {
                                 thisWm = windowModeListModel.get(i).val;
                                 if (savedWm === thisWm) {
                                     currentIndex = i
                                     break
                                 }
                            }

                            activated(currentIndex)
                        }

                        Component.onCompleted: {
                            reinitialize()
                            languageChanged.connect(reinitialize)
                        }

                        id: windowModeComboBox
                        enabled: !SystemProperties.rendererAlwaysFullScreen
                        hoverEnabled: true
                        textRole: "text"
                        model: ListModel {
                            id: windowModeListModel
                        }
                        onActivated: {
                            StreamingPreferences.windowMode = windowModeListModel.get(currentIndex).val
                        }
                    }
                }

                SettingSwitch {
                    title: qsTr("Prevent tearing")
                    hint: qsTr("V-Sync. Turning it off reduces delay a little, but the picture can tear.")
                    value: StreamingPreferences.enableVsync
                    onChanged: function(on) { StreamingPreferences.enableVsync = on }
                }

                SettingSwitch {
                    title: qsTr("Even out motion")
                    hint: qsTr("Frame pacing. Reduces small stutters by holding back frames that arrive early. Needs tearing prevention.")
                    available: StreamingPreferences.enableVsync
                    value: StreamingPreferences.enableVsync && StreamingPreferences.framePacing
                    onChanged: function(on) { StreamingPreferences.framePacing = on }
                }

                SettingSwitch {
                    title: qsTr("HDR colors")
                    hint: SystemProperties.supportsHdr ? qsTr("Brighter, richer colors. Some games also need an HDR monitor on the other PC.") : qsTr("This PC can't show HDR streams.")
                    available: SystemProperties.supportsHdr
                    value: SystemProperties.supportsHdr && StreamingPreferences.enableHdr
                    onChanged: function(on) { StreamingPreferences.enableHdr = on }
                }
            }

            // Sound
            Column {
                width: parent.width
                visible: settingsPage.group === 1

                SettingRow {
                    title: qsTr("Speakers")
                    hint: qsTr("Choose surround sound only if this PC has the speakers for it.")

                    AutoResizingComboBox {
                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            var saved_audio = StreamingPreferences.audioConfig
                            currentIndex = 0
                            for (var i = 0; i < audioListModel.count; i++) {
                                var el_audio = audioListModel.get(i).val;
                                if (saved_audio === el_audio) {
                                    currentIndex = i
                                    break
                                }
                            }
                            activated(currentIndex)
                        }

                        id: audioComboBox
                        textRole: "text"
                        model: ListModel {
                            id: audioListModel
                            ListElement {
                                text: qsTr("Stereo")
                                val: StreamingPreferences.AC_STEREO
                            }
                            ListElement {
                                text: qsTr("5.1 surround sound")
                                val: StreamingPreferences.AC_51_SURROUND
                            }
                            ListElement {
                                text: qsTr("7.1 surround sound")
                                val: StreamingPreferences.AC_71_SURROUND
                            }
                        }
                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated : {
                            StreamingPreferences.audioConfig = audioListModel.get(currentIndex).val
                        }
                    }
                }

                SettingSwitch {
                    title: qsTr("Mute the other PC while streaming")
                    hint: qsTr("You still hear its sound here. Restart a running game for this to take effect.")
                    value: !StreamingPreferences.playAudioOnHost
                    onChanged: function(on) { StreamingPreferences.playAudioOnHost = !on }
                }

                SettingSwitch {
                    title: qsTr("Mute in the background")
                    hint: qsTr("Silences the stream while you use another window on this PC.")
                    visible: SystemProperties.hasDesktopEnvironment
                    value: StreamingPreferences.muteOnFocusLoss
                    onChanged: function(on) { StreamingPreferences.muteOnFocusLoss = on }
                }
            }

            // Mouse and keys
            Column {
                width: parent.width
                visible: settingsPage.group === 2

                SettingSwitch {
                    title: qsTr("Desktop mouse")
                    hint: qsTr("Best for work: the pointer moves freely in and out of the stream. Turn it off for games. Ctrl+Alt+Shift+M switches while streaming.")
                    value: StreamingPreferences.absoluteMouseMode
                    onChanged: function(on) { StreamingPreferences.absoluteMouseMode = on }
                }

                SettingRow {
                    title: qsTr("Send Alt+Tab and the Windows key")
                    hint: qsTr("They then act on the other PC. Ctrl+Alt+Del always stays on this one.")
                    visible: SystemProperties.hasDesktopEnvironment

                    AutoResizingComboBox {
                        id: captureSysKeysComboBox
                        textRole: "text"
                        model: ListModel {
                            id: captureSysKeysModeListModel
                            ListElement {
                                text: qsTr("No")
                                val: StreamingPreferences.CSK_OFF
                            }
                            ListElement {
                                text: qsTr("In full screen")
                                val: StreamingPreferences.CSK_FULLSCREEN
                            }
                            ListElement {
                                text: qsTr("Always")
                                val: StreamingPreferences.CSK_ALWAYS
                            }
                        }

                        Component.onCompleted: {
                            for (var i = 0; i < captureSysKeysModeListModel.count; i++) {
                                if (StreamingPreferences.captureSysKeysMode === captureSysKeysModeListModel.get(i).val) {
                                    currentIndex = i
                                    break
                                }
                            }
                            recalculateWidth()
                        }

                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated: {
                            StreamingPreferences.captureSysKeysMode = captureSysKeysModeListModel.get(currentIndex).val
                        }
                    }
                }

                SettingSwitch {
                    title: qsTr("Swap left and right mouse buttons")
                    value: StreamingPreferences.swapMouseButtons
                    onChanged: function(on) { StreamingPreferences.swapMouseButtons = on }
                }

                SettingSwitch {
                    title: qsTr("Reverse scrolling")
                    value: StreamingPreferences.reverseScrollDirection
                    onChanged: function(on) { StreamingPreferences.reverseScrollDirection = on }
                }

                SettingSwitch {
                    title: qsTr("Use the touchscreen as a trackpad")
                    hint: qsTr("When off, touching the screen moves the pointer right there.")
                    value: !StreamingPreferences.absoluteTouchMode
                    onChanged: function(on) { StreamingPreferences.absoluteTouchMode = !on }
                }
            }

            // Sharing
            Column {
                width: parent.width
                visible: settingsPage.group === 3

                SettingSwitch {
                    title: qsTr("Share copied text")
                    hint: qsTr("Copy on one PC and paste on the other. Text that a password manager marks as private is never sent. Turn this off if you copy other sensitive text. The other PC needs a version of Sunshine that supports it.")
                    visible: Qt.platform.os === "windows"
                    value: StreamingPreferences.clipboardSync
                    onChanged: function(on) { StreamingPreferences.clipboardSync = on }
                }

                SettingSwitch {
                    title: qsTr("Show what you stream on Discord")
                    hint: qsTr("Your Discord status shows the name of the game or app.")
                    visible: SystemProperties.hasDiscordIntegration
                    value: StreamingPreferences.richPresence
                    onChanged: function(on) { StreamingPreferences.richPresence = on }
                }
            }

            // Controllers
            Column {
                width: parent.width
                visible: settingsPage.group === 4

                SettingSwitch {
                    title: qsTr("Swap A/B and X/Y")
                    hint: qsTr("For controllers with a Nintendo button layout.")
                    value: StreamingPreferences.swapFaceButtons
                    onChanged: function(on) { StreamingPreferences.swapFaceButtons = on }
                }

                SettingSwitch {
                    title: qsTr("Move the mouse with a controller")
                    hint: qsTr("Hold Start to switch between controller and mouse.")
                    value: StreamingPreferences.gamepadMouse
                    onChanged: function(on) { StreamingPreferences.gamepadMouse = on }
                }

                SettingSwitch {
                    title: qsTr("Use controllers in the background")
                    hint: qsTr("They keep working in the stream while another window is in front.")
                    visible: SystemProperties.hasDesktopEnvironment
                    value: StreamingPreferences.backgroundGamepad
                    onChanged: function(on) { StreamingPreferences.backgroundGamepad = on }
                }

                SettingSwitch {
                    title: qsTr("Always report one controller")
                    hint: qsTr("Only for games that ignore a controller connected after they start.")
                    value: !StreamingPreferences.multiController
                    onChanged: function(on) { StreamingPreferences.multiController = !on }
                }
            }

            // Advanced
            Column {
                width: parent.width
                visible: settingsPage.group === 5

                SettingHeading {
                    text: qsTr("Video")
                }

                SettingRow {
                    title: qsTr("Video decoder")
                    hint: qsTr("Automatic is right for almost every PC.")

                    AutoResizingComboBox {
                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            var saved_vds = StreamingPreferences.videoDecoderSelection
                            currentIndex = 0
                            for (var i = 0; i < decoderListModel.count; i++) {
                                var el_vds = decoderListModel.get(i).val;
                                if (saved_vds === el_vds) {
                                    currentIndex = i
                                    break
                                }
                            }
                            activated(currentIndex)
                        }

                        id: decoderComboBox
                        textRole: "text"
                        model: ListModel {
                            id: decoderListModel
                            ListElement {
                                text: qsTr("Automatic (Recommended)")
                                val: StreamingPreferences.VDS_AUTO
                            }
                            ListElement {
                                text: qsTr("Force software decoding")
                                val: StreamingPreferences.VDS_FORCE_SOFTWARE
                            }
                            ListElement {
                                text: qsTr("Force hardware decoding")
                                val: StreamingPreferences.VDS_FORCE_HARDWARE
                            }
                        }
                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated: {
                            if (enabled) {
                                StreamingPreferences.videoDecoderSelection = decoderListModel.get(currentIndex).val
                            }
                        }
                    }
                }

                SettingRow {
                    title: qsTr("Video format")
                    hint: qsTr("Automatic picks the best one that both PCs support.")

                    AutoResizingComboBox {
                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            var saved_vcc = StreamingPreferences.videoCodecConfig

                            // Default to Automatic (relevant if HDR is enabled,
                            // where we will match none of the codecs in the list)
                            currentIndex = 0

                            for(var i = 0; i < codecListModel.count; i++) {
                                var el_vcc = codecListModel.get(i).val;
                                if (saved_vcc === el_vcc) {
                                    currentIndex = i
                                    break
                                }
                            }

                            activated(currentIndex)
                        }

                        id: codecComboBox
                        textRole: "text"
                        model: ListModel {
                            id: codecListModel
                            ListElement {
                                text: qsTr("Automatic (Recommended)")
                                val: StreamingPreferences.VCC_AUTO
                            }
                            ListElement {
                                text: qsTr("H.264")
                                val: StreamingPreferences.VCC_FORCE_H264
                            }
                            ListElement {
                                text: qsTr("HEVC (H.265)")
                                val: StreamingPreferences.VCC_FORCE_HEVC
                            }
                            ListElement {
                                text: qsTr("AV1")
                                val: StreamingPreferences.VCC_FORCE_AV1
                            }
                        }
                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated : {
                            if (enabled) {
                                StreamingPreferences.videoCodecConfig = codecListModel.get(currentIndex).val
                            }
                        }
                    }
                }

                SettingRow {
                    title: qsTr("Renderer")
                    visible: SystemProperties.isDarwin

                    AutoResizingComboBox {
                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            var saved_rs = StreamingPreferences.rendererSelection

                            // Default to Automatic
                            currentIndex = 0

                            for(var i = 0; i < rendererListModel.count; i++) {
                                var el_rs = rendererListModel.get(i).val;
                                if (saved_rs === el_rs) {
                                    currentIndex = i
                                    break
                                }
                            }

                            activated(currentIndex)
                        }

                        id: rendererComboBox
                        textRole: "text"
                        model: ListModel {
                            id: rendererListModel
                            ListElement {
                                text: qsTr("Automatic (Recommended)")
                                val: StreamingPreferences.RS_AUTO
                            }
                            ListElement {
                                text: "Vulkan"
                                val: StreamingPreferences.RS_VULKAN
                            }
                            ListElement {
                                text: "Metal"
                                val: StreamingPreferences.RS_METAL
                            }
                            ListElement {
                                text: "AVSampleBufferDisplayLayer"
                                val: StreamingPreferences.RS_AVSBDL
                            }
                        }
                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated : {
                            StreamingPreferences.rendererSelection = rendererListModel.get(currentIndex).val
                        }
                    }
                }

                SettingSwitch {
                    title: qsTr("Sharper colored text")
                    hint: qsTr("YUV 4:4:4. Good for desktop work and small text. Not for fast games.")
                    value: StreamingPreferences.enableYUV444
                    onChanged: function(on) {
                        StreamingPreferences.enableYUV444 = on
                        if (StreamingPreferences.autoAdjustBitrate) {
                            StreamingPreferences.bitrateKbps = slider.defaultBitrateKbps
                            slider.value = StreamingPreferences.bitrateKbps
                        }
                    }
                }

                SettingSwitch {
                    title: qsTr("Allow very high data speeds")
                    hint: qsTr("Experimental. Raises the limit from 150 to 500 Mbps. Only for wired networks and PCs with Sunshine.")
                    value: StreamingPreferences.unlockBitrate
                    onChanged: function(on) {
                        StreamingPreferences.unlockBitrate = on
                        if (StreamingPreferences.autoAdjustBitrate) {
                            StreamingPreferences.bitrateKbps = slider.defaultBitrateKbps
                        }
                        else {
                            StreamingPreferences.bitrateKbps = Math.min(StreamingPreferences.bitrateKbps, slider.to)
                        }
                        slider.value = StreamingPreferences.bitrateKbps
                    }
                }

                SettingHeading {
                    text: qsTr("While streaming")
                }

                SettingSwitch {
                    title: qsTr("Show stream statistics")
                    hint: qsTr("Speed and delay on top of the picture. Ctrl+Alt+Shift+S switches while streaming.")
                    value: StreamingPreferences.showPerformanceOverlay
                    onChanged: function(on) { StreamingPreferences.showPerformanceOverlay = on }
                }

                SettingSwitch {
                    title: qsTr("Warn about a poor connection")
                    value: StreamingPreferences.connectionWarnings
                    onChanged: function(on) { StreamingPreferences.connectionWarnings = on }
                }

                SettingSwitch {
                    title: qsTr("Keep this screen awake")
                    value: StreamingPreferences.keepAwake
                    onChanged: function(on) { StreamingPreferences.keepAwake = on }
                }

                SettingSwitch {
                    title: qsTr("Adjust game settings for streaming")
                    hint: qsTr("Lets the other PC change a game's settings to suit the stream.")
                    value: StreamingPreferences.gameOptimizations
                    onChanged: function(on) { StreamingPreferences.gameOptimizations = on }
                }

                SettingSwitch {
                    title: qsTr("Close the app when you leave")
                    hint: qsTr("Closes the app or game on the other PC. You lose unsaved work.")
                    value: StreamingPreferences.quitAppAfter
                    onChanged: function(on) { StreamingPreferences.quitAppAfter = on }
                }

                SettingHeading {
                    text: qsTr("Finding PCs")
                }

                SettingSwitch {
                    title: qsTr("Find PCs on this network")
                    hint: qsTr("Turn it off to only use PCs that you add yourself.")
                    value: StreamingPreferences.enableMdns
                    onChanged: function(on) {
                        StreamingPreferences.enableMdns = on

                        // Restart polling so the mDNS change takes effect
                        if (window.pollingActive) {
                            ComputerManager.stopPollingAsync()
                            ComputerManager.startPolling()
                        }
                    }
                }

                SettingSwitch {
                    title: qsTr("Check for blocked connections")
                    hint: qsTr("Tells you when a network stops LumiHop from connecting.")
                    value: StreamingPreferences.detectNetworkBlocking
                    onChanged: function(on) { StreamingPreferences.detectNetworkBlocking = on }
                }

                SettingHeading {
                    text: qsTr("LumiHop itself")
                }

                SettingRow {
                    title: qsTr("Updates")
                    hint: {
                        switch (AutoUpdateChecker.state) {
                        case AutoUpdateChecker.Checking:
                            return qsTr("Looking for a new version")
                        case AutoUpdateChecker.UpToDate:
                            return qsTr("Version %1 is the newest.").arg(SystemProperties.versionString)
                        case AutoUpdateChecker.CheckFailed:
                            return qsTr("Couldn't reach GitHub. Check your internet connection.")
                        case AutoUpdateChecker.Available:
                            return qsTr("Version %1 is available. You have %2.").arg(AutoUpdateChecker.version).arg(SystemProperties.versionString)
                        case AutoUpdateChecker.Downloading:
                            return qsTr("Downloading %1%").arg(AutoUpdateChecker.progress)
                        case AutoUpdateChecker.Installing:
                            return qsTr("LumiHop restarts in a moment.")
                        case AutoUpdateChecker.InstallFailed:
                            return qsTr("LumiHop wasn't updated.") + " " + AutoUpdateChecker.error
                        default:
                            return qsTr("You have version %1.").arg(SystemProperties.versionString)
                        }
                    }

                    PcButton {
                        readonly property bool found: AutoUpdateChecker.version !== "" && AutoUpdateChecker.state >= AutoUpdateChecker.Available
                        enabled: AutoUpdateChecker.state !== AutoUpdateChecker.Checking
                                 && AutoUpdateChecker.state !== AutoUpdateChecker.Downloading
                                 && AutoUpdateChecker.state !== AutoUpdateChecker.Installing
                        opacity: enabled ? 1 : 0.5
                        text: found ? qsTr("Update and restart") : qsTr("Check for updates")
                        onClicked: found ? window.installUpdate() : AutoUpdateChecker.check()
                    }
                }

                SettingSwitch {
                    title: qsTr("Get test versions")
                    hint: qsTr("New features sooner, but less tested.")
                    value: AutoUpdateChecker.testVersions
                    onChanged: function(on) { AutoUpdateChecker.testVersions = on }
                }

                SettingRow {
                    title: qsTr("Language")

                    AutoResizingComboBox {
                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            var saved_language = StreamingPreferences.language
                            currentIndex = 0
                            for (var i = 0; i < languageListModel.count; i++) {
                                var el_language = languageListModel.get(i).val;
                                if (saved_language === el_language) {
                                    currentIndex = i
                                    break
                                }
                            }

                            activated(currentIndex)
                        }

                        id: languageComboBox
                        // Measuring names in 30 scripts loads a font for each, which froze this page for half a second
                        knownWidth: 240
                        textRole: "text"
                        model: ListModel {
                            id: languageListModel
                            ListElement {
                                text: qsTr("Automatic")
                                val: StreamingPreferences.LANG_AUTO
                            }
                            ListElement {
                                text: "Deutsch" // German
                                val: StreamingPreferences.LANG_DE
                            }
                            ListElement {
                                text: "English"
                                val: StreamingPreferences.LANG_EN
                            }
                            ListElement {
                                text: "Français" // French
                                val: StreamingPreferences.LANG_FR
                            }
                            ListElement {
                                text: "简体中文" // Simplified Chinese
                                val: StreamingPreferences.LANG_ZH_CN
                            }
                            ListElement {
                                text: "Norwegian Bokmål"
                                val: StreamingPreferences.LANG_NB_NO
                            }
                            ListElement {
                                text: "русский" // Russian
                                val: StreamingPreferences.LANG_RU
                            }
                            ListElement {
                                text: "Español" // Spanish
                                val: StreamingPreferences.LANG_ES
                            }
                            ListElement {
                                text: "日本語" // Japanese
                                val: StreamingPreferences.LANG_JA
                            }
                            ListElement {
                                text: "Tiếng Việt" // Vietnamese
                                val: StreamingPreferences.LANG_VI
                            }
                            ListElement {
                                text: "ภาษาไทย" // Thai
                                val: StreamingPreferences.LANG_TH
                            }
                            ListElement {
                                text: "한국어" // Korean
                                val: StreamingPreferences.LANG_KO
                            }
                            ListElement {
                                text: "Magyar" // Hungarian
                                val: StreamingPreferences.LANG_HU
                            }
                            ListElement {
                                text: "Nederlands" // Dutch
                                val: StreamingPreferences.LANG_NL
                            }
                            ListElement {
                                text: "Svenska" // Swedish
                                val: StreamingPreferences.LANG_SV
                            }
                            ListElement {
                                text: "Türkçe" // Turkish
                                val: StreamingPreferences.LANG_TR
                            }
                            /* ListElement {
                                text: "Українська" // Ukrainian
                                val: StreamingPreferences.LANG_UK
                            } */
                            ListElement {
                                text: "繁體中文" // Traditional Chinese
                                val: StreamingPreferences.LANG_ZH_TW
                            }
                            ListElement {
                                text: "Português" // Portuguese
                                val: StreamingPreferences.LANG_PT
                            }
                            ListElement {
                                text: "Português do Brasil" // Brazilian Portuguese
                                val: StreamingPreferences.LANG_PT_BR
                            }
                            ListElement {
                                text: "Ελληνικά" // Greek
                                val: StreamingPreferences.LANG_EL
                            }
                            ListElement {
                                text: "Italiano" // Italian
                                val: StreamingPreferences.LANG_IT
                            }
                            /* ListElement {
                                text: "हिन्दी, हिंदी" // Hindi
                                val: StreamingPreferences.LANG_HI
                            } */
                            ListElement {
                                text: "Język polski" // Polish
                                val: StreamingPreferences.LANG_PL
                            }
                            ListElement {
                                text: "Čeština" // Czech
                                val: StreamingPreferences.LANG_CS
                            }
                            /* ListElement {
                                text: "עִבְרִית" // Hebrew
                                val: StreamingPreferences.LANG_HE
                            } */
                            /* ListElement {
                                text: "کرمانجیی خواروو" // Central Kurdish
                                val: StreamingPreferences.LANG_CKB
                            } */
                            /* ListElement {
                                text: "Lietuvių kalba" // Lithuanian
                                val: StreamingPreferences.LANG_LT
                            } */
                            /* ListElement {
                                text: "Eesti" // Estonian
                                val: StreamingPreferences.LANG_ET
                            } */
                            ListElement {
                                text: "Български" // Bulgarian
                                val: StreamingPreferences.LANG_BG
                            }
                            /* ListElement {
                                text: "Esperanto"
                                val: StreamingPreferences.LANG_EO
                            } */
                            ListElement {
                                text: "தமிழ்" // Tamil
                                val: StreamingPreferences.LANG_TA
                            }
                        }
                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated : {
                            // Retranslating is expensive, so only do it if the language actually changed
                            var new_language = languageListModel.get(currentIndex).val
                            if (StreamingPreferences.language !== new_language) {
                                StreamingPreferences.language = languageListModel.get(currentIndex).val
                                if (!StreamingPreferences.retranslate()) {
                                    ToolTip.show(qsTr("You must restart LumiHop for this change to take effect"), 5000)
                                }
                                else {
                                    // Force the back operation to pop any AppView pages that exist.
                                    // The AppView stops working after retranslate() for some reason.
                                    window.clearOnBack = true

                                    // Signal other controls to adjust their text
                                    languageChanged()
                                }
                            }
                        }
                    }
                }

                SettingRow {
                    title: qsTr("Open LumiHop as")
                    visible: SystemProperties.hasDesktopEnvironment

                    AutoResizingComboBox {
                        // ignore setting the index at first, and actually set it when the component is loaded
                        Component.onCompleted: {
                            if (!SystemProperties.hasDesktopEnvironment) {
                                // Do nothing if the control won't even be visible
                                return
                            }

                            var saved_uidisplaymode = StreamingPreferences.uiDisplayMode
                            currentIndex = 0
                            for (var i = 0; i < uiDisplayModeListModel.count; i++) {
                                var el_uidisplaymode = uiDisplayModeListModel.get(i).val;
                                if (saved_uidisplaymode === el_uidisplaymode) {
                                    currentIndex = i
                                    break
                                }
                            }

                            activated(currentIndex)
                        }

                        id: uiDisplayModeComboBox
                        textRole: "text"
                        model: ListModel {
                            id: uiDisplayModeListModel
                            ListElement {
                                text: qsTr("Windowed")
                                val: StreamingPreferences.UI_WINDOWED
                            }
                            ListElement {
                                text: qsTr("Maximized")
                                val: StreamingPreferences.UI_MAXIMIZED
                            }   
                            ListElement {
                                text: qsTr("Fullscreen")
                                val: StreamingPreferences.UI_FULLSCREEN
                            }
                        }
                        // ::onActivated must be used, as it only listens for when the index is changed by a human
                        onActivated : {
                            StreamingPreferences.uiDisplayMode = uiDisplayModeListModel.get(currentIndex).val
                        }
                    }
                }

                SettingSwitch {
                    title: qsTr("Warn about setup problems")
                    hint: qsTr("For example a missing video decoder.")
                    value: StreamingPreferences.configurationWarnings
                    onChanged: function(on) { StreamingPreferences.configurationWarnings = on }
                }
            }
        }
    }
}
