pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons

Item {
    id: root

    property string monitorName: ""
    property int currentTransform: 0
    property int menuIndex: 0
    property real menuX: 0
    property real menuY: 0

    signal dismissed()
    signal rotationSelected(string monitorName, int degrees)
    signal hoveredIndexChanged(int index)

    visible: root.monitorName !== ""
    anchors.fill: parent

    // Dismiss overlay
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: root.dismissed()
    }

    BorderSurface {
        id: rotateMenu
        width: Math.max(Style.space(140), rotateColumn.implicitWidth) + padding * 2
        height: rotateColumn.implicitHeight + padding * 2
        x: Math.max(0, Math.min(root.menuX, root.width - width))
        y: Math.max(0, Math.min(root.menuY, root.height - height))
        radius: Style.cornerRadius
        color: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
        padding: Style.spacing.sm

        Column {
            id: rotateColumn
            x: rotateMenu.contentLeftInset
            y: rotateMenu.contentTopInset
            width: rotateMenu.width - rotateMenu.contentLeftInset - rotateMenu.contentRightInset

            Repeater {
                model: [
                    [0, "Normal (0°)"],
                    [90, "Rotate 90°"],
                    [180, "Rotate 180°"],
                    [270, "Rotate 270°"]
                ]

                delegate: PopupMenuRow {
                    id: rotateRow
                    required property var modelData
                    required property int index

                    text: modelData[1]
                    checked: root.currentTransform === modelData[0] / 90
                    highlighted: root.menuIndex === index
                    HoverHandler { onHoveredChanged: if (hovered) root.hoveredIndexChanged(rotateRow.index) }
                    onTriggered: root.rotationSelected(root.monitorName, modelData[0])
                }
            }
        }
    }
}
