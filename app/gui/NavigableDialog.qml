import QtQuick 2.0
import QtQuick.Controls 2.5
import QtQuick.Controls.Material 2.2

Dialog {
    // Also colors the button row
    Material.background: Theme.deck

    background: Rectangle {
        radius: 8
        color: Theme.deck
        border.color: Theme.line
    }

    Overlay.modal: Rectangle {
        color: "#c0101a24"
        Behavior on opacity { NumberAnimation { duration: Theme.steady } }
    }

    modal: true
    anchors.centerIn: Overlay.overlay

    onClosed: {
        // We must force focus back to the last item. If we don't,
        // gamepad and keyboard navigation will break after a
        // dialog appears.
        stackView.forceActiveFocus()
    }
}
