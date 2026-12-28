pragma ComponentBehavior: Bound
import QtQuick

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "PresetModel.js" as PresetModel
import "ProfileModel.js" as ProfileModel

Column {
    id: root

    property bool active: false
    property color fg: Commons.Color.foreground
    property color dimFg: Qt.darker(fg, 1.4)
    property color accentColor: Commons.Color.accent
    property color selectedColor: Commons.Color.accent
    property string uiFontFamily: Style.font.family

    property var presetsList: []
    property var liveMonitors: []
    property var allLiveMonitors: []
    property string activePresetName: ""
    property bool presetBusy: false
    property string presetNameInput: ""
    property bool saveDisableInternal: false
    property bool saveLockProfile: false
    property bool canCaptureExternalOnly: false
    property string presetStatusMessage: ""
    property string pendingDeletePresetName: ""
    property string renamingPresetName: ""
    property string renameInput: ""

    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    signal nameInputChanged(string text)
    signal inputFocusChanged(bool focused)
    signal saveRequested()
    signal saveDisableInternalToggled()
    signal saveLockProfileToggled()
    signal applyRequested(string name)
    signal autoApplyToggled(string name, bool enabled)
    signal renameStarted(string name)
    signal renameTextEdited(string text)
    signal renameCommitted(string oldName, string newName)
    signal renameCancelled()
    signal duplicateRequested(string name)
    signal deleteRequested(string name)
    signal hoveredItem(string section, int index)
    signal cursorItemFocused(Item item)

    function focusNameField() {
        presetNameField.forceActiveFocus()
    }

    function isPresetExactMatch(preset) {
        var pool = (root.allLiveMonitors && root.allLiveMonitors.length > 0) ? root.allLiveMonitors : root.liveMonitors
        return PresetModel.resolvePreset(preset, pool, ProfileModel.matchMonitors).exact
    }

    function thumbnailFor(preset) {
        var pool = (root.allLiveMonitors && root.allLiveMonitors.length > 0) ? root.allLiveMonitors : root.liveMonitors
        return PresetModel.buildThumbnailModel(preset, pool, ProfileModel.matchMonitors)
    }

    width: parent ? parent.width : 0
    visible: root.active
    spacing: Style.space(10)

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "SAVE CURRENT LAYOUT"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Row {
        width: parent.width
        spacing: Style.spacing.xs

        TextField {
            id: presetNameField
            width: parent.width - savePresetBtn.implicitWidth - parent.spacing
            placeholderText: "Preset name (e.g. Desk)"
            text: root.presetNameInput
            maximumLength: PresetModel.MAX_NAME_LENGTH
            foreground: root.fg
            accent: root.accentColor
            onTextChanged: root.nameInputChanged(text)
            onActiveFocusChanged: root.inputFocusChanged(activeFocus)
            onAccepted: root.saveRequested()
        }

        Button {
            id: savePresetBtn
            text: "Save"
            iconText: "󰆓"
            foreground: root.fg
            accent: root.accentColor
            fontFamily: root.uiFontFamily
            fontSize: Style.font.bodySmall
            bordered: true
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.saveRequested()
        }
    }

    Flow {
        width: parent.width
        spacing: Style.spacing.xs

        Button {
            visible: root.canCaptureExternalOnly
            text: "External only"
            iconText: "󰌢"
            selected: root.saveDisableInternal
            foreground: root.fg
            accent: root.accentColor
            fontFamily: root.uiFontFamily
            fontSize: Style.font.caption
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            bordered: true
            onClicked: root.saveDisableInternalToggled()
        }

        Button {
            text: "Lock Hz / VRR"
            iconText: "󰌾"
            selected: root.saveLockProfile
            foreground: root.fg
            accent: root.accentColor
            fontFamily: root.uiFontFamily
            fontSize: Style.font.caption
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            bordered: true
            onClicked: root.saveLockProfileToggled()
        }
    }

    Flow {
        width: parent.width
        spacing: Style.spacing.xs

        Repeater {
            model: PresetModel.SUGGESTED_NAMES

            delegate: Button {
                required property string modelData
                text: modelData
                foreground: root.dimFg
                accent: root.accentColor
                fontFamily: root.uiFontFamily
                fontSize: Style.font.caption
                horizontalPadding: Style.space(8)
                verticalPadding: Style.space(4)
                bordered: true
                onClicked: root.nameInputChanged(modelData)
            }
        }
    }

    Text {
        visible: root.presetStatusMessage !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: root.presetStatusMessage
        color: root.selectedColor
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
    }

    PanelSeparator {
        foreground: root.fg
    }

    PanelSectionHeader {
        text: "SAVED PRESETS"
        foreground: root.fg
        fontFamily: root.uiFontFamily
    }

    Text {
        visible: root.presetsList.length === 0
        width: parent.width
        textFormat: Text.PlainText
        text: "No layout presets saved yet. Save your current arrangement to switch or auto-apply it later."
        color: root.dimFg
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.WordWrap
    }

    Column {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
            model: root.active ? root.presetsList : []

            delegate: CursorSurface {
                id: savedPresetRow
                required property var modelData
                required property int index

                readonly property bool exactMatch: root.isPresetExactMatch(modelData)
                readonly property bool isActivePreset: root.activePresetName !== "" &&
                    root.activePresetName.toLowerCase() === String(modelData.name || "").toLowerCase()
                readonly property bool confirmingDelete: root.pendingDeletePresetName !== "" &&
                    root.pendingDeletePresetName.toLowerCase() === String(modelData.name || "").toLowerCase()
                readonly property bool isRenaming: root.renamingPresetName !== "" &&
                    root.renamingPresetName.toLowerCase() === String(modelData.name || "").toLowerCase()
                readonly property var thumbModel: root.thumbnailFor(modelData)

                width: parent.width
                implicitHeight: savedPresetCol.implicitHeight + Style.space(14)
                foreground: root.fg
                accent: root.accentColor
                current: isActivePreset
                hasCursor: root.cursorActive && root.focusSection === "list" && root.selectedIndex === index
                onHasCursorChanged: if (hasCursor) root.cursorItemFocused(savedPresetRow)

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: savedPresetRow.exactMatch && !savedPresetRow.isRenaming ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onEntered: root.hoveredItem("list", savedPresetRow.index)
                    onClicked: {
                        if (!savedPresetRow.isRenaming && savedPresetRow.exactMatch && !root.presetBusy) {
                            root.applyRequested(savedPresetRow.modelData.name)
                        }
                    }
                }

                Column {
                    id: savedPresetCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(6)

                    Item {
                        width: parent.width
                        implicitHeight: Math.max(thumbFrame.height, Math.max(savedPresetInfo.implicitHeight, savedPresetAutoRow.implicitHeight))

                        Rectangle {
                            id: thumbFrame
                            width: Style.space(72)
                            height: Style.space(38)
                            radius: Style.cornerRadius > 0 ? Style.space(4) : 0
                            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.04)
                            border.width: 1
                            border.color: savedPresetRow.isActivePreset
                                ? root.accentColor
                                : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.14)
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            clip: true

                            LayoutMap {
                                anchors.fill: parent
                                anchors.margins: Style.space(4)
                                compact: true
                                showLabels: false
                                maxHeight: parent.height - Style.space(8)
                                shownRects: savedPresetRow.thumbModel.rects
                                mirroredBy: savedPresetRow.thumbModel.mirroredBy
                                fg: root.fg
                                accentColor: root.accentColor
                                uiFontFamily: root.uiFontFamily
                            }

                            Text {
                                visible: savedPresetRow.thumbModel.disabledBuiltIn
                                textFormat: Text.PlainText
                                text: "󰌢"
                                color: root.dimFg
                                font.family: root.uiFontFamily
                                font.pixelSize: Math.max(8, Style.font.caption - 2)
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.rightMargin: Style.space(3)
                                anchors.bottomMargin: Style.space(1)
                                opacity: 0.75
                            }
                        }

                        Column {
                            id: savedPresetInfo
                            anchors.left: thumbFrame.right
                            anchors.leftMargin: Style.space(10)
                            anchors.right: savedPresetAutoRow.left
                            anchors.rightMargin: Style.space(8)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(2)

                            Text {
                                visible: !savedPresetRow.isRenaming
                                width: parent.width
                                textFormat: Text.PlainText
                                text: savedPresetRow.modelData.name
                                color: savedPresetRow.isActivePreset ? root.selectedColor : root.fg
                                font.family: root.uiFontFamily
                                font.pixelSize: Style.font.body
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            TextField {
                                id: renameField
                                visible: savedPresetRow.isRenaming
                                width: parent.width
                                text: root.renameInput
                                maximumLength: PresetModel.MAX_NAME_LENGTH
                                foreground: root.fg
                                accent: root.accentColor
                                onTextChanged: {
                                    if (savedPresetRow.isRenaming && text !== root.renameInput) {
                                        root.renameTextEdited(text)
                                    }
                                }
                                onActiveFocusChanged: root.inputFocusChanged(activeFocus)
                                onAccepted: root.renameCommitted(savedPresetRow.modelData.name, text)
                                onVisibleChanged: {
                                    if (visible) {
                                        Qt.callLater(function() {
                                            renameField.forceActiveFocus()
                                            renameField.selectAll()
                                        })
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                textFormat: Text.PlainText
                                text: PresetModel.describePreset(savedPresetRow.modelData) +
                                    (savedPresetRow.exactMatch ? "" : " · Not connected")
                                color: root.dimFg
                                font.family: root.uiFontFamily
                                font.pixelSize: Style.font.caption
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            id: savedPresetAutoRow
                            visible: !savedPresetRow.isRenaming
                            spacing: Style.space(6)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                textFormat: Text.PlainText
                                text: "Auto"
                                color: savedPresetRow.modelData.autoApply ? root.selectedColor : root.dimFg
                                font.family: root.uiFontFamily
                                font.pixelSize: Style.font.caption
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            ToggleSwitch {
                                checked: savedPresetRow.modelData.autoApply === true
                                trackHeight: Math.round(Style.font.caption * 1.25)
                                foreground: root.fg
                                anchors.verticalCenter: parent.verticalCenter
                                onToggled: root.autoApplyToggled(savedPresetRow.modelData.name, !savedPresetRow.modelData.autoApply)
                            }
                        }
                    }

                    Flow {
                        width: parent.width
                        spacing: Style.spacing.xs

                        Button {
                            visible: savedPresetRow.isRenaming
                            text: "Save Name"
                            iconText: "󰄬"
                            selected: true
                            foreground: root.fg
                            accent: root.accentColor
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(10)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.renameCommitted(savedPresetRow.modelData.name, root.renameInput)
                        }

                        Button {
                            visible: savedPresetRow.isRenaming
                            text: "Cancel"
                            foreground: root.dimFg
                            accent: root.accentColor
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(10)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.renameCancelled()
                        }

                        Button {
                            visible: !savedPresetRow.isRenaming && savedPresetRow.exactMatch
                            text: savedPresetRow.isActivePreset ? "Active" : "Apply"
                            selected: savedPresetRow.isActivePreset
                            enabled: !root.presetBusy
                            foreground: root.fg
                            accent: root.accentColor
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(8)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.applyRequested(savedPresetRow.modelData.name)
                        }

                        Button {
                            visible: !savedPresetRow.isRenaming
                            text: "Rename"
                            iconText: "󰑕"
                            foreground: root.dimFg
                            accent: root.accentColor
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(8)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.renameStarted(savedPresetRow.modelData.name)
                        }

                        Button {
                            visible: !savedPresetRow.isRenaming && root.presetsList.length < PresetModel.MAX_PRESETS
                            text: "Copy"
                            iconText: "󰆏"
                            foreground: root.dimFg
                            accent: root.accentColor
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(8)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.duplicateRequested(savedPresetRow.modelData.name)
                        }

                        Button {
                            visible: !savedPresetRow.isRenaming
                            text: savedPresetRow.confirmingDelete ? "Confirm" : "Delete"
                            iconText: "󰆴"
                            selected: savedPresetRow.confirmingDelete
                            foreground: Commons.Color.urgent
                            accent: Commons.Color.urgent
                            fontFamily: root.uiFontFamily
                            fontSize: Style.font.caption
                            horizontalPadding: Style.space(8)
                            verticalPadding: Style.space(4)
                            bordered: true
                            onClicked: root.deleteRequested(savedPresetRow.modelData.name)
                        }
                    }
                }
            }
        }
    }

    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: "j/k move · Enter apply · a auto · r rename · c copy · d delete · n name · Esc back"
        color: Qt.darker(root.fg, 1.55)
        font.family: root.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
    }
}
