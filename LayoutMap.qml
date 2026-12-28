pragma ComponentBehavior: Bound
import QtQuick

import qs.Commons
import qs.Commons as Commons

Item {
    id: map

    property bool hasCursor: false
    property bool compact: false
    property real maxHeight: Style.space(100)
    property bool showLabels: !compact
    property var shownRects: []
    property var mirroredBy: ({})
    property var monitorNumbers: ({})
    property bool layoutMovable: false
    property bool hasPendingRects: false
    property string activeMonitorName: ""
    property color fg: Commons.Color.foreground
    property color accentColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    signal layoutDropped(string name, real x, real y, real snap)
    signal monitorClicked(string name)
    signal rotateRequested(string name, Item sourceItem, real x, real y)

    readonly property var bounds: {
        var rects = map.shownRects || []
        var b = { x: 0, y: 0, w: 1, h: 1 }
        if (rects.length === 0) return b
        var right = -Infinity
        var bottom = -Infinity
        b.x = Infinity
        b.y = Infinity
        for (let i = 0; i < rects.length; i++) {
            b.x = Math.min(b.x, rects[i].x)
            b.y = Math.min(b.y, rects[i].y)
            right = Math.max(right, rects[i].x + rects[i].w)
            bottom = Math.max(bottom, rects[i].y + rects[i].h)
        }
        b.w = Math.max(1, right - b.x)
        b.h = Math.max(1, bottom - b.y)
        return b
    }

    readonly property real ratio: Math.min(
        width * (map.compact ? 0.92 : 0.8) / bounds.w,
        map.maxHeight / bounds.h
    )
    readonly property real stackStep: map.compact ? Style.space(3) : Style.space(6)
    readonly property int stackDepth: {
        var rects = map.shownRects || []
        var depth = 0
        for (let i = 0; i < rects.length; i++) {
            depth = Math.max(depth, (map.mirroredBy[rects[i].name] || []).length)
        }
        return depth
    }

    implicitHeight: bounds.h * ratio + stackDepth * stackStep
    readonly property real offsetX: (width - bounds.w * ratio - stackDepth * stackStep) / 2
    readonly property real offsetY: (height - bounds.h * ratio + stackDepth * stackStep) / 2

    Repeater {
        model: map.shownRects

        Rectangle {
            id: screenRect
            required property var modelData

            readonly property bool isCurrent: map.layoutMovable && map.activeMonitorName !== "" && map.activeMonitorName === modelData.name
            property real dragX: 0
            property real dragY: 0
            property real pressX: 0
            property real pressY: 0
            readonly property bool dragging: dragX !== 0 || dragY !== 0

            x: map.offsetX + (modelData.x - map.bounds.x) * map.ratio + dragX
            y: map.offsetY + (modelData.y - map.bounds.y) * map.ratio + dragY
            width: Math.max(4, modelData.w * map.ratio - 2)
            height: Math.max(4, modelData.h * map.ratio - 2)
            z: dragging ? 1 : 0
            radius: Style.cornerRadius > 0 ? Style.space(3) : 0
            color: isCurrent
                ? Style.selectedFillFor(map.fg, map.accentColor)
                : Style.hoverFillFor(map.fg, map.accentColor)
            border.width: isCurrent && map.hasCursor ? 2 : 1
            border.color: isCurrent ? map.accentColor : Qt.darker(map.fg, 1.6)

            Rectangle {
                anchors.fill: parent
                z: -1
                radius: parent.radius
                color: Commons.Color.popups.background
            }

            Repeater {
                model: map.mirroredBy[screenRect.modelData.name] || []

                Rectangle {
                    required property int index
                    x: (index + 1) * map.stackStep
                    y: -(index + 1) * map.stackStep
                    z: -2 - index
                    width: screenRect.width
                    height: screenRect.height
                    radius: screenRect.radius
                    color: Commons.Color.popups.background
                    border.width: 1
                    border.color: Qt.darker(map.fg, 1.6)

                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: Style.hoverFillFor(map.fg, map.accentColor)
                    }
                }
            }

            Rectangle {
                readonly property int screenNum: Number((map.monitorNumbers || {})[screenRect.modelData.name]) || 0
                visible: !map.compact && screenNum > 0
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: Style.space(4)
                width: Math.max(Style.space(16), numLabel.implicitWidth + Style.space(6))
                height: Style.space(16)
                radius: Style.cornerRadius > 0 ? Style.space(2) : 0
                color: screenRect.isCurrent ? map.accentColor : Util.alpha(map.fg, 0.22)

                Text {
                    id: numLabel
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(parent.screenNum)
                    color: screenRect.isCurrent ? Commons.Color.background : map.fg
                    font.family: map.uiFontFamily
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                }
            }

            Text {
                visible: map.showLabels && screenRect.width >= Style.space(26)
                anchors.centerIn: parent
                width: parent.width - Style.space(6)
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: [screenRect.modelData.name].concat(map.mirroredBy[screenRect.modelData.name] || []).join(" + ")
                color: map.fg
                font.family: map.uiFontFamily
                font.pixelSize: Style.font.caption
                font.bold: screenRect.isCurrent
                elide: Text.ElideRight
            }

            MouseArea {
                readonly property bool canDrag: !map.compact && map.layoutMovable && !map.hasPendingRects
                enabled: !map.compact
                visible: !map.compact
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: !canDrag ? Qt.ArrowCursor : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                preventStealing: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: function(mouse) {
                    if (mouse.button === Qt.RightButton) {
                        map.rotateRequested(screenRect.modelData.name, screenRect, mouse.x, mouse.y)
                        return
                    }
                    var point = mapToItem(map, mouse.x, mouse.y)
                    screenRect.pressX = point.x
                    screenRect.pressY = point.y
                }
                onPositionChanged: function(mouse) {
                    if (!canDrag || !(pressedButtons & Qt.LeftButton)) return
                    var point = mapToItem(map, mouse.x, mouse.y)
                    screenRect.dragX = point.x - screenRect.pressX
                    screenRect.dragY = point.y - screenRect.pressY
                }
                onReleased: function(mouse) {
                    if (mouse.button === Qt.RightButton) return
                    var name = screenRect.modelData.name
                    var moved = Math.abs(screenRect.dragX) + Math.abs(screenRect.dragY) > 3
                    var x = map.bounds.x + (screenRect.x - map.offsetX) / map.ratio
                    var y = map.bounds.y + (screenRect.y - map.offsetY) / map.ratio
                    screenRect.dragX = 0
                    screenRect.dragY = 0
                    var snap = Style.space(8) / map.ratio
                    if (moved) {
                        map.layoutDropped(name, x, y, snap)
                    } else {
                        map.monitorClicked(name)
                    }
                }
                onCanceled: {
                    screenRect.dragX = 0
                    screenRect.dragY = 0
                }
            }
        }
    }
}
