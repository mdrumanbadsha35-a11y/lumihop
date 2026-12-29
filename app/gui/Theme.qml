pragma Singleton
import QtQuick 2.9

import SystemProperties 1.0

QtObject {
    readonly property color ink: "#1d2b38"
    readonly property color deck: "#283a4a"
    readonly property color deckHover: "#34495b"
    readonly property color line: "#3f5568"
    readonly property color mist: "#e3ebf1"
    readonly property color dim: "#a9bac8"

    // Only for the main action and for what has the focus
    readonly property color moon: "#f3d582"
    readonly property color moonHover: "#ffe59d"
    readonly property color moonDown: "#d9b95f"
    readonly property color moonText: "#3a2d06"

    // Durations. Reactions to the mouse must feel immediate, so only their end is animated.
    readonly property bool motion: SystemProperties.animationsEnabled
    readonly property int quick: motion ? 110 : 0
    readonly property int steady: motion ? 190 : 0
    readonly property int slow: motion ? 320 : 0

    readonly property string font: Qt.fontFamilies().indexOf("Bahnschrift") >= 0 ? "Bahnschrift" : Qt.application.font.family

    // Screens without a picture get one of these, so that PCs still look different
    readonly property var screens: ["#4f7f9b", "#7d6b8f", "#5f8a72", "#9a7560", "#5d72a3", "#8a7f55"]
}
