pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons

// Crisp line icons for projection modes built from rectangles so they follow
// theme colors and scale cleanly at any DPI.
Item {
    id: icon

    property string kind: "extend" // extend | mirror | internal | external
    property color color: Commons.Color.foreground
    property real unit: Style.space(1)

    implicitWidth: 34 * unit
    implicitHeight: 22 * unit

    readonly property real line: Math.max(1.5, unit * 1.4)

    component ScreenBox: Rectangle {
        color: "transparent"
        border.width: icon.line
        border.color: icon.color
    }
    component SolidBar: Rectangle {
        color: icon.color
    }

    Item {
        visible: icon.kind === "extend"
        anchors.fill: parent
        ScreenBox { x: 0; y: 4 * icon.unit; width: 15 * icon.unit; height: 12 * icon.unit }
        ScreenBox { x: 19 * icon.unit; y: 4 * icon.unit; width: 15 * icon.unit; height: 12 * icon.unit }
        SolidBar { x: 5 * icon.unit; y: 18 * icon.unit; width: 5 * icon.unit; height: icon.line }
        SolidBar { x: 24 * icon.unit; y: 18 * icon.unit; width: 5 * icon.unit; height: icon.line }
    }

    Item {
        visible: icon.kind === "mirror"
        anchors.fill: parent
        ScreenBox { x: 9 * icon.unit; y: 0; width: 24 * icon.unit; height: 15 * icon.unit; opacity: 0.55 }
        Rectangle {
            x: 0; y: 6 * icon.unit; width: 24 * icon.unit; height: 15 * icon.unit
            color: Util.alpha(icon.color, 0.14)
            border.width: icon.line
            border.color: icon.color
        }
    }

    Item {
        visible: icon.kind === "internal"
        anchors.fill: parent
        ScreenBox { x: 5 * icon.unit; y: 1 * icon.unit; width: 24 * icon.unit; height: 15 * icon.unit }
        SolidBar { x: 0; y: 18 * icon.unit; width: 34 * icon.unit; height: icon.line * 1.6 }
    }

    Item {
        visible: icon.kind === "external"
        anchors.fill: parent
        ScreenBox { x: 4 * icon.unit; y: 0; width: 26 * icon.unit; height: 16 * icon.unit }
        SolidBar { x: 15 * icon.unit; y: 16 * icon.unit; width: 4 * icon.unit; height: 3 * icon.unit }
        SolidBar { x: 10 * icon.unit; y: 19 * icon.unit; width: 14 * icon.unit; height: icon.line }
    }
}
