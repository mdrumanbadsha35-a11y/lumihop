import QtQuick

// Makes a page glide to where the wheel, a touchpad or the keyboard wants it.
// Put it inside of the Flickable that it is for.
WheelHandler {
    id: scroll

    required property Flickable view

    property real goal: 0
    property real place: 0
    readonly property bool moving: motion.running

    function clamp(y) {
        var top = view.originY - view.topMargin
        return Math.max(top, Math.min(y, view.originY + view.contentHeight + view.bottomMargin - view.height))
    }

    function to(y) {
        goal = clamp(y)
        if (!Theme.motion) {
            view.contentY = goal
        }
        else if (!motion.running) {
            place = view.contentY
            motion.start()
        }
    }

    function jump(y) {
        motion.stop()
        view.contentY = clamp(y)
    }

    target: null
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

    onWheel: function(event) {
        // Touchpads send many small steps, which add up in the same way
        var distance = event.pixelDelta.y !== 0 ? event.pixelDelta.y
                                                : event.angleDelta.y / 120 * Qt.styleHints.wheelScrollLines * 36
        if (distance !== 0) {
            to((motion.running ? goal : view.contentY) - distance)
        }
    }

    property FrameAnimation motion: FrameAnimation {
        onTriggered: {
            // Something else moved the page, like the scroll bar
            if (Math.abs(scroll.view.contentY - scroll.place) > 1) {
                stop()
                return
            }

            // Covers the same share of the remaining distance in the same time, at any refresh rate
            var next = scroll.place + (scroll.goal - scroll.place) * (1 - Math.exp(-Math.min(frameTime, 0.05) / 0.055))
            if (Math.abs(scroll.goal - next) < 0.4) {
                next = scroll.goal
                stop()
            }
            scroll.view.contentY = next
            scroll.place = scroll.view.contentY
        }
    }
}
