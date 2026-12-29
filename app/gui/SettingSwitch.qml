import QtQuick 2.9
import QtQuick.Controls 2.2

// A setting that is on or off
SettingRow {
    id: row

    property bool value
    property bool available: true
    signal changed(bool on)

    onNameClicked: {
        if (available) {
            control.toggle()
            control.toggled()
        }
    }

    Switch {
        id: control
        checked: row.value
        enabled: row.available
        Accessible.name: row.title
        onToggled: row.changed(checked)
        Keys.onReturnPressed: { toggle(); toggled() }
        Keys.onEnterPressed: { toggle(); toggled() }
    }
}
