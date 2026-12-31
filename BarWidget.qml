pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

import Quickshell
import Quickshell.Services.UPower

import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "DisplayModel.js" as DisplayModel
import "ProfileModel.js" as ProfileModel
import "PresetModel.js" as PresetModel
import "NavigationModel.js" as NavModel
import "DimModel.js" as DimModel

Panel {
    id: root
    moduleName: "hazem.battery.display"
    ipcTarget: "hazem.battery.display"
    manageIpc: false

    implicitWidth: iconButton.implicitWidth
    implicitHeight: iconButton.implicitHeight

    // Array of configured monitor entries (ProfileModel schema)
    property var configuredMonitors: []
    property var matchedLiveById: ({})
    property string activeMonitorId: ""
    readonly property string activeMonitorName: activeConfiguredMonitor
        ? activeConfiguredMonitor.name
        : (activeLiveMonitor ? activeLiveMonitor.name : "")
    property int lowBatteryThreshold: ProfileModel.DEFAULT_LOW_BATTERY_THRESHOLD
    property bool hasDiscoveredMonitors: false
    property var pluginService: null
    property bool useFallbackDisplayController: false

    // Sub-views: "main", "editMode", "addMonitor", "selectResolution", "presets", "preferences"
    property string currentView: "main"
    // Two-tab main view: "display" | "layout"
    property string activeTab: "display"
    property bool linkBrightness: false
    property real pendingLiveBrightness: -1
    property real pendingNightlightTemp: -1
    // When editing mode: "ac", "battery", or "lowBattery"
    property string editingProfileKey: ""

    // Presets & UX shortcut state
    property string presetNameInput: ""
    property bool saveDisableInternal: false
    property bool saveLockProfile: false
    property string presetStatusMessage: ""
    property string pendingDeletePresetName: ""
    property string renamingPresetName: ""
    property string renameInput: ""
    property real wheelAccumulator: 0
    property bool presetInputFocused: false

    // Safety revert properties for resolution changes
    property string preChangeMode: ""
    property string revertMonitorId: ""
    property string revertMonitorName: ""
    property var pendingResolutionModes: null
    property int revertCountdown: 15
    property bool awaitingRevertConfirmation: false

    // Shared keyboard + mouse cursor state
    property bool cursorActive: false
    property string focusSection: ""
    property int selectedIndex: 0

    // Scale presets matching omarchy-hyprland-monitor-scaling
    readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]

    // Delegated sequential Omarchy monitor CLI & text-size controller
    LayoutActionController {
        id: layoutActions
        onDiscoveryRequested: function(requestId) {
            root.triggerMonitorDiscovery(requestId)
        }
        onActionFailed: function(label, error) {
            root.svc("showManualOsd", label + " failed", "󰀦")
        }
    }

    readonly property var textSizeStops: layoutActions.textSizeStops
    readonly property bool reflowingText: layoutActions.reflowingText
    readonly property bool actionBusy: layoutActions.busy || (root.pluginService ? Boolean(root.pluginService.layoutActionBusy) : false)
    readonly property var pendingRects: (root.pluginService && root.pluginService.layoutPendingRects)
        ? root.pluginService.layoutPendingRects
        : layoutActions.pendingRects
    readonly property string pendingMirror: (root.pluginService && root.pluginService.layoutPendingMirror !== "")
        ? root.pluginService.layoutPendingMirror
        : layoutActions.pendingMirror
    readonly property string actionErrorMessage: layoutActions.actionErrorMessage !== ""
        ? layoutActions.actionErrorMessage
        : (root.pluginService ? String(root.pluginService.layoutActionError || "") : "")
    readonly property bool recoveryFailed: layoutActions.recoveryFailed ||
        (root.pluginService ? Boolean(root.pluginService.layoutRecoveryFailed) : false)
    readonly property string recoveryStatus: {
        if (layoutActions.recoveryStatus !== "" && layoutActions.recoveryStatus !== "recovered") {
            return layoutActions.recoveryStatus
        }
        if (root.pluginService && String(root.pluginService.layoutRecoveryStatus || "") !== "") {
            return String(root.pluginService.layoutRecoveryStatus)
        }
        return layoutActions.recoveryStatus
    }
    readonly property bool isPartialRecovery: root.recoveryFailed && root.recoveryStatus === "partial"
    readonly property string displayedErrorMessage: {
        if (root.actionErrorMessage !== "") return root.actionErrorMessage
        if (!root.recoveryFailed) return ""
        if (root.recoveryStatus === "partial") {
            return "Partial display recovery: a physical output is active, but some external outputs failed to restore."
        }
        return "Display recovery failed: the display configuration may be unusable."
    }

    // First-party Omarchy Night Light service handle (if available)
    readonly property var nightlightService: (root.bar && root.bar.shell && typeof root.bar.shell.serviceFor === "function")
        ? root.bar.shell.serviceFor("nightlight")
        : null
    readonly property bool nightlightEnabled: root.nightlightService ? Boolean(root.nightlightService.enabled) : false
    readonly property string nightlightAuto: root.pluginService
        ? String(root.pluginService.nightlightAuto || "off")
        : ProfileModel.sanitizeNightlightAuto(root.setting("nightlightAuto", "off"))
    readonly property int nightlightTemp: root.pluginService
        ? Number(root.pluginService.nightlightTemp || 4000)
        : 4000

    readonly property bool cursorEdgeCrossing: root.pluginService
        ? Boolean(root.pluginService.cursorEdgeCrossing)
        : (root.setting("cursorEdgeCrossing", false) === true)
    readonly property bool verticalOrientationRules: root.pluginService
        ? Boolean(root.pluginService.verticalOrientationRules)
        : (root.setting("verticalOrientationRules", true) !== false)
    readonly property bool verticalWallpaper: root.pluginService
        ? Boolean(root.pluginService.verticalWallpaper)
        : (root.setting("verticalWallpaper", false) === true)
    readonly property string verticalWallpaperFolder: root.pluginService
        ? String(root.pluginService.verticalWallpaperFolder || "")
        : ""
    readonly property int verticalWallpaperCount: root.pluginService
        ? Number(root.pluginService.verticalWallpaperCount || 0)
        : 0
    readonly property bool autoIdentifyOnOpen: root.pluginService
        ? Boolean(root.pluginService.autoIdentifyOnOpen)
        : (root.setting("autoIdentifyOnOpen", false) === true)
    readonly property bool inactiveDimEnabled: root.pluginService
        ? Boolean(root.pluginService.inactiveDimEnabled)
        : (root.setting("inactiveDimEnabled", false) === true)
    readonly property int inactiveDimMinutes: root.pluginService
        ? Number(root.pluginService.inactiveDimMinutes || DimModel.DEFAULT_DIM_MINUTES)
        : DimModel.sanitizeDimMinutes(root.setting("inactiveDimMinutes", DimModel.DEFAULT_DIM_MINUTES))
    readonly property int inactiveDimLevel: root.pluginService
        ? Number(root.pluginService.inactiveDimLevel || DimModel.DEFAULT_DIM_LEVEL)
        : DimModel.sanitizeDimLevel(root.setting("inactiveDimLevel", DimModel.DEFAULT_DIM_LEVEL))

    readonly property var liveBrightnessByMonitor: root.pluginService
        ? (root.pluginService.liveBrightnessByMonitor || ({}))
        : ({})
    readonly property var activeBrightnessVal: root.activeLiveMonitor
        ? root.liveBrightnessByMonitor[root.activeLiveMonitor.name]
        : null
    readonly property bool brightnessAvailable: typeof root.activeBrightnessVal === "number"
    readonly property int brightnessPercent: root.brightnessAvailable ? Math.round(root.activeBrightnessVal) : 0
    readonly property int readableBrightnessCount: {
        var map = root.liveBrightnessByMonitor || {}
        var count = 0
        for (let k in map) {
            if (typeof map[k] === "number") count++
        }
        return count
    }
    readonly property bool canLinkBrightness: root.brightnessAvailable && root.readableBrightnessCount > 1

    readonly property var monitorNumbers: root.pluginService
        ? (root.pluginService.monitorNumbers || ({}))
        : DisplayModel.numberMonitors(root.liveMonitors).byName
    readonly property var projectionInfo: root.pluginService
        ? (root.pluginService.projectionInfo || DisplayModel.projectionState(root.allLiveMonitors))
        : DisplayModel.projectionState(root.allLiveMonitors)
    readonly property var allLiveMonitors: (root.pluginService && root.pluginService.allLiveMonitors)
        ? root.pluginService.allLiveMonitors
        : root.liveMonitors
    readonly property var screenActionsList: [
        { id: "identify", label: "Identify", icon: "󰋼" },
        { id: "window", label: "Send window", icon: "󰖲" },
        { id: "workspace", label: "Move WS", icon: "󰕮" }
    ]

    // One-shot non-repeating debounce timers for smooth slider dragging.
    Timer {
        id: brightnessDragDebounce
        interval: 120
        repeat: false
        onTriggered: {
            if (root.pendingLiveBrightness >= 0 && root.activeLiveMonitor) {
                let v = root.pendingLiveBrightness
                root.pendingLiveBrightness = -1
                root.svc("setLiveBrightness", root.activeLiveMonitor.name, v, root.linkBrightness)
            }
        }
    }

    Timer {
        id: nightlightTempDebounce
        interval: 120
        repeat: false
        onTriggered: {
            if (root.pendingNightlightTemp >= 0) {
                let v = root.pendingNightlightTemp
                root.pendingNightlightTemp = -1
                root.svc("setNightlightTemp", v)
            }
        }
    }

    // Rotate context menu state
    property string rotateMenuName: ""
    property int rotateMenuIndex: 0
    property real rotateMenuX: 0
    property real rotateMenuY: 0

    // Theme helpers
    readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
    readonly property color dimFg: Qt.darker(fg, 1.4)
    readonly property color accentColor: Commons.Color.accent
    readonly property color selectedColor: Style.selectedStateColor(fg, accentColor)
    readonly property string uiFontFamily: root.bar ? root.bar.fontFamily : Style.font.family
    readonly property string chevronGlyph: Commons.I18n.rightToLeft ? "󰄽" : "󰄾"
    readonly property string backGlyph: Commons.I18n.rightToLeft ? "󰁔" : "󰁍"

    Timer {
        id: revertTimer
        interval: 1000
        repeat: true
        running: root.awaitingRevertConfirmation && root.revertCountdown > 0
        onTriggered: {
            root.revertCountdown--
            if (root.revertCountdown <= 0) {
                root.revertResolution()
            }
        }
    }

    readonly property real batteryPercent:
        (UPower.displayDevice && UPower.displayDevice.isPresent)
            ? Number(UPower.displayDevice.percentage) * 100
            : -1

    readonly property string activePowerTier: {
        if (root.pluginService && root.pluginService.powerTier) {
            return String(root.pluginService.powerTier)
        }
        return ProfileModel.resolvePowerTier(
            UPower.onBattery,
            root.batteryPercent,
            root.lowBatteryThreshold,
            "ac"
        )
    }

    readonly property string powerState: {
        if (activePowerTier === "lowBattery") return "Low Battery"
        if (activePowerTier === "battery") return "Battery"
        return "AC"
    }

    readonly property var activeConfiguredMonitor: {
        for (let i = 0; i < configuredMonitors.length; i++) {
            if (configuredMonitors[i].id === activeMonitorId) {
                return configuredMonitors[i]
            }
        }
        return null
    }

    // Shared DisplayController owned by Service.qml; lazy fallback only when Service is unavailable
    Loader {
        id: fallbackDisplayLoader
        active: root.useFallbackDisplayController
        sourceComponent: DisplayController {}
    }

    readonly property var displayController: root.pluginService
        ? root.pluginService.displayController
        : fallbackDisplayLoader.item

    readonly property var liveMonitors: root.displayController
        ? (root.displayController.monitors || [])
        : []

    readonly property var activeLiveMonitor: {
        var _m = root.liveMonitors
        if (activeMonitorId !== "" && matchedLiveById[activeMonitorId]) {
            return matchedLiveById[activeMonitorId]
        }
        return activeMonitorName !== "" ? root.findLiveMonitor(activeMonitorName) : null
    }

    readonly property var activeManualOverride: {
        if (!root.pluginService || !root.pluginService.manualOverrides || activeMonitorId === "") {
            return null
        }
        var ov = root.pluginService.manualOverrides[activeMonitorId]
        if (!ov || !ProfileModel.isOverrideActive(ov, root.activePowerTier, Date.now())) return null
        return ov
    }

    readonly property bool hasActiveManualOverride: activeManualOverride !== null

    readonly property var activeFullscreenBoostInfo: {
        if (!root.pluginService || !root.pluginService.fullscreenBoostByMonitor || activeMonitorName === "") {
            return null
        }
        return root.pluginService.fullscreenBoostByMonitor[activeMonitorName] || null
    }

    readonly property string activePresetLockName: {
        if (!root.pluginService || !root.pluginService.presetProfileLock || activeMonitorId === "") {
            return ""
        }
        var lock = root.pluginService.presetProfileLock
        if (!lock.presetName || !lock.byEntryId || !lock.byEntryId[activeMonitorId]) return ""
        return String(lock.presetName)
    }

    readonly property bool isAutoSwitchPaused: {
        if (!configuredMonitors || configuredMonitors.length === 0) return false
        var connectedCount = 0
        var enabledConnectedCount = 0
        var enabledTotalCount = 0
        for (let i = 0; i < configuredMonitors.length; i++) {
            let cm = configuredMonitors[i]
            if (cm.enabled) enabledTotalCount++
            if (matchedLiveById[cm.id]) {
                connectedCount++
                if (cm.enabled) enabledConnectedCount++
            }
        }
        return connectedCount > 0 ? (enabledConnectedCount === 0) : (enabledTotalCount === 0)
    }

    readonly property bool isLowBatteryTier: root.activePowerTier === "lowBattery"

    readonly property bool hasAnyOverrideOrBoost: {
        if (!root.pluginService) return false
        var now = Date.now()
        var ovMap = root.pluginService.manualOverrides || {}
        var fsMap = root.pluginService.fullscreenBoostByMonitor || {}
        var lockMap = (root.pluginService.presetProfileLock && root.pluginService.presetProfileLock.byEntryId) || {}
        for (let i = 0; i < configuredMonitors.length; i++) {
            let cm = configuredMonitors[i]
            let live = matchedLiveById[cm.id]
            if (!live) continue
            if (ovMap[cm.id] && ProfileModel.isOverrideActive(ovMap[cm.id], root.activePowerTier, now)) return true
            if (fsMap[live.name]) return true
            if (lockMap[cm.id]) return true
        }
        return false
    }

    readonly property bool isActiveConnected: activeLiveMonitor !== null

    readonly property string activeCurrentMode: {
        var _m = root.liveMonitors
        return DisplayModel.currentMode(activeLiveMonitor)
    }

    readonly property var activeRefreshModes: {
        var _m = root.liveMonitors
        if (!activeLiveMonitor) return []
        var curModes = DisplayModel.modesForCurrentResolution(activeLiveMonitor)
        return curModes.slice().sort(function(a, b) {
            return a.parsed.refreshRate - b.parsed.refreshRate
        }).map(function(m) { return m.raw })
    }

    readonly property var activeResolutions: {
        var _m = root.liveMonitors
        if (!activeLiveMonitor) return []
        return DisplayModel.availableResolutions(activeLiveMonitor)
    }

    readonly property var activeResolutionPills: {
        var _m = root.liveMonitors
        if (!activeLiveMonitor) return []
        return DisplayModel.resolutionOptions(
            activeLiveMonitor.availableModes,
            activeLiveMonitor.width,
            activeLiveMonitor.height
        )
    }

    readonly property var activeScales: {
        var _m = root.liveMonitors
        if (!activeLiveMonitor) return []
        return DisplayModel.availableScales(
            scalePresets,
            activeLiveMonitor.width,
            activeLiveMonitor.height
        )
    }

    readonly property int activeScaleIndex: {
        var _m = root.liveMonitors
        if (!activeLiveMonitor) return -1
        return DisplayModel.matchingScaleIndex(
            activeScales,
            activeLiveMonitor.scale,
            activeLiveMonitor.width,
            activeLiveMonitor.height
        )
    }

    readonly property var editModeList: {
        var _m = root.liveMonitors
        if (!activeLiveMonitor) return []
        var curModes = DisplayModel.modesForCurrentResolution(activeLiveMonitor)
        var base = curModes.length > 0
            ? curModes.map(function(m) { return m.raw })
            : (activeLiveMonitor.availableModes || [])
        if (root.editingProfileKey === "lowBattery") {
            return ["__LOW_OFF__"].concat(base)
        }
        return base
    }

    readonly property var lowBatteryThresholdPresets: ProfileModel.LOW_BATTERY_THRESHOLD_PRESETS

    readonly property var unconfiguredDiscoveredMonitors: {
        var _m = root.liveMonitors
        var _c = configuredMonitors
        var res = ProfileModel.matchMonitors(_c, _m)
        return res.unmatched
    }

    // ---- Layout & Mirror derived state ----

    readonly property var layoutDisplays: {
        var list = root.liveMonitors
        if (pendingMirror !== "on") return list
        var internal = ""
        for (let i = 0; i < list.length; i++) {
            if (list[i] && DisplayModel.isBuiltInName(list[i].name)) {
                internal = list[i].name
                break
            }
        }
        if (!internal) return list
        var out = []
        for (let j = 0; j < list.length; j++) {
            let entry = list[j]
            if (entry && !DisplayModel.isBuiltInName(entry.name)) {
                let copy = {}
                for (let key in entry) copy[key] = entry[key]
                copy.mirrorOf = internal
                entry = copy
            }
            out.push(entry)
        }
        return out
    }

    readonly property var layoutRects: {
        var list = []
        for (let i = 0; i < layoutDisplays.length; i++) {
            let display = layoutDisplays[i]
            if (!display || !(display.width > 0)) continue
            if (display.mirrorOf && display.mirrorOf !== "none") continue
            list.push(DisplayModel.logicalRect(display))
        }
        return list
    }

    readonly property var shownRects: pendingRects || layoutRects

    readonly property var mirroredBy: {
        var map = {}
        for (let i = 0; i < layoutDisplays.length; i++) {
            let display = layoutDisplays[i]
            if (!display || !display.mirrorOf || display.mirrorOf === "none") continue
            if (!map[display.mirrorOf]) map[display.mirrorOf] = []
            map[display.mirrorOf].push(display.name)
        }
        return map
    }

    readonly property bool mirroredNow: {
        var list = root.liveMonitors
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].mirrorOf && list[i].mirrorOf !== "none") return true
        }
        return false
    }

    readonly property bool mirrorEnabled: pendingMirror !== "" ? pendingMirror === "on" : mirroredNow

    readonly property bool mirrorAvailable: {
        var list = root.liveMonitors
        var hasInternal = false
        var hasExternal = false
        for (let i = 0; i < list.length; i++) {
            if (!list[i]) continue
            if (DisplayModel.isBuiltInName(list[i].name)) hasInternal = true
            else hasExternal = true
        }
        return hasInternal && hasExternal
    }

    readonly property bool layoutMovable: layoutRects.length > 1
    readonly property bool layoutShown: layoutMovable || mirrorAvailable
    readonly property var mirrorModes: ["mirror", "extend"]

    readonly property int rotateMenuTransform: {
        var list = root.liveMonitors
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === rotateMenuName) return Number(list[i].transform) || 0
        }
        return 0
    }

    readonly property bool showDisplayPicker:
        configuredMonitors.length > 1 || unconfiguredDiscoveredMonitors.length > 0

    readonly property bool showResolutionSection:
        activeConfiguredMonitor !== null && isActiveConnected &&
        (activeResolutionPills.length > 1 || activeResolutions.length > 1)

    // ---- Preferences & Layout Presets derived state ----

    readonly property bool showHzBadge: root.pluginService
        ? Boolean(root.pluginService.showHzBadge)
        : (root.setting("showHzBadge", false) === true)

    readonly property bool shortcutsOn: root.pluginService
        ? Boolean(root.pluginService.barShortcuts)
        : (root.setting("barShortcuts", true) !== false)

    readonly property string switchFeedback: root.pluginService
        ? String(root.pluginService.switchFeedback || "off")
        : ProfileModel.sanitizeFeedback(root.setting("switchFeedback", "off"))

    readonly property string fullscreenBoost: root.pluginService
        ? String(root.pluginService.fullscreenBoost || "off")
        : ProfileModel.sanitizeFullscreenBoost(root.setting("fullscreenBoost", "off"))

    readonly property var fullscreenBoostVrr: root.pluginService
        ? root.pluginService.fullscreenBoostVrr
        : (root.setting("fullscreenBoostVrr", 3))

    readonly property bool fullscreenBoostOnBattery: root.pluginService
        ? Boolean(root.pluginService.fullscreenBoostOnBattery)
        : (root.setting("fullscreenBoostOnBattery", true) !== false)

    readonly property var presetsList: root.pluginService
        ? (root.pluginService.presets || [])
        : PresetModel.parsePresetList(root.settings)

    readonly property var liveForPresets: {
        if (root.pluginService && Array.isArray(root.pluginService.liveMonitors) && root.pluginService.liveMonitors.length > 0) {
            return root.pluginService.liveMonitors
        }
        return root.liveMonitors
    }

    readonly property var allLiveForPresets: {
        if (root.pluginService && Array.isArray(root.pluginService.allLiveMonitors) && root.pluginService.allLiveMonitors.length > 0) {
            return root.pluginService.allLiveMonitors
        }
        if (root.displayController && Array.isArray(root.displayController.allMonitors) && root.displayController.allMonitors.length > 0) {
            return root.displayController.allMonitors
        }
        return root.liveForPresets
    }

    readonly property bool canCaptureExternalOnly: {
        var list = root.allLiveForPresets || []
        var hasBuiltIn = false
        var hasExternal = false
        for (let i = 0; i < list.length; i++) {
            let m = list[i]
            if (!m) continue
            if (PresetModel.isBuiltInName(m.name)) hasBuiltIn = true
            else if (m.disabled !== true) hasExternal = true
        }
        return hasBuiltIn && hasExternal
    }

    readonly property bool mirroredForPresets: root.pluginService
        ? Boolean(root.pluginService.mirroredNow)
        : root.mirroredNow

    readonly property var matchingPresets: {
        var out = []
        var list = root.presetsList || []
        for (let i = 0; i < list.length; i++) {
            if (PresetModel.resolvePreset(list[i], root.allLiveForPresets, ProfileModel.matchMonitors).exact) {
                out.push(list[i])
            }
        }
        return out
    }

    readonly property string activePresetName:
        PresetModel.activePresetName(root.presetsList, root.allLiveForPresets, root.mirroredForPresets, ProfileModel.matchMonitors)

    readonly property bool presetBusy: root.pluginService ? Boolean(root.pluginService.presetBusy) : false
    readonly property string runningPresetName: root.pluginService ? String(root.pluginService.runningPresetName || "") : ""

    readonly property string barScreenName: (iconButton.QsWindow && iconButton.QsWindow.window && iconButton.QsWindow.window.screen)
        ? String(iconButton.QsWindow.window.screen.name || "")
        : ""

    readonly property var barLiveMonitor: {
        var list = root.liveForPresets || []
        if (root.barScreenName !== "") {
            for (let i = 0; i < list.length; i++) {
                if (list[i] && list[i].name === root.barScreenName) return list[i]
            }
        }
        return root.activeLiveMonitor
    }

    readonly property string computedHzBadgeText: (root.showHzBadge && root.barLiveMonitor)
        ? formatChipRate(DisplayModel.currentMode(root.barLiveMonitor))
        : ""

    // Non-readonly so `omarchy agent look plugin --set hzBadgeText=165` can preview it cleanly.
    property string hzBadgeText: root.computedHzBadgeText

    readonly property var feedbackOptions: [
        { value: "off", label: "Off" },
        { value: "osd", label: "OSD" },
        { value: "notification", label: "Notification" }
    ]

    readonly property string barTooltipText: {
        var base = "Display Profiles · " + powerState
        if (activeCurrentMode !== "") {
            base += " · " + modeLabel(activeCurrentMode)
        }
        if (root.isAutoSwitchPaused) {
            base += " · Paused"
        } else if (hasActiveManualOverride) {
            let exp = Number(activeManualOverride.expiresAt) || 0
            if (exp > 0) {
                base += " · Boost until " + ProfileModel.formatExpiryClock(exp)
            } else {
                base += " · Override"
            }
        } else if (activeFullscreenBoostInfo) {
            base += activeFullscreenBoostInfo.isGame ? " · Game Boost" : " · Fullscreen Boost"
        } else if (activePresetLockName !== "") {
            base += " · Locked (" + activePresetLockName + ")"
        }
        if (root.shortcutsOn) {
            base += " · Right-click: AC/Battery · Scroll: Hz"
        }
        return PresetModel.neutralizeMarkup(base)
    }

    Connections {
        target: root.pluginService
        function onProfileApplied(entryId, monitorName, mode) {
            root.syncConfiguration()
        }
        function onPresetApplied(name) {
            root.presetStatusMessage = "Applied \"" + name + "\""
        }
        function onPresetFailed(name, reason) {
            root.presetStatusMessage = "Failed \"" + name + "\": " + reason
        }
        function onPanelRequested(action) {
            if (action === "open") root.open()
            else if (action === "close") root.close()
            else root.toggle()
        }
    }

    Connections {
        target: root.displayController

        function onDiscoveryCompleted(monitors, requestId) {
            root.hasDiscoveredMonitors = true
            root.syncConfiguration()
            layoutActions.handleDiscoveryCompleted(root.layoutRects, requestId)
            root.clampCursor()
        }

        function onDiscoveryFailed(error, requestId) {
            layoutActions.handleDiscoveryFailed(requestId)
        }

        function onModeApplied(monitorName, mode) {
            console.log(
                "[Battery Display Profiles] Mode applied:",
                monitorName,
                mode
            )
        }

        function onModeApplyFailed(monitorName, mode) {
            console.warn(
                "[Battery Display Profiles] Mode change failed:",
                monitorName,
                mode
            )
        }
    }

    /*
     * ---------------------------------------------------------
     * Helpers & Configuration sync
     * ---------------------------------------------------------
     */

    function findLiveMonitor(name) {
        var list = root.liveMonitors
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === name) return list[i]
        }
        return null
    }

    function triggerMonitorDiscovery(requestId) {
        root.resolvePluginService()
        var reqId = (requestId !== undefined && Number(requestId) > 0) ? Math.floor(Number(requestId)) : 0
        if (root.pluginService && typeof root.pluginService.refreshMonitors === "function") {
            root.pluginService.refreshMonitors(reqId)
        } else if (root.displayController) {
            root.displayController.discoverMonitors(reqId)
        }
    }

    function applyDisplayMode(monitorName, mode) {
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.applyDisplayMode === "function") {
            return root.pluginService.applyDisplayMode(monitorName, mode, null)
        } else if (root.displayController) {
            return root.displayController.applyMode(monitorName, mode, null)
        }
        return false
    }

    function resolvePluginService() {
        if (root.bar && root.bar.shell && typeof root.bar.shell.serviceFor === "function") {
            let svcObj = root.bar.shell.serviceFor(root.moduleName || "hazem.battery.display")
            if (svcObj && svcObj !== root.pluginService) {
                root.pluginService = svcObj
                root.pluginService.uiAttached = true
                root.useFallbackDisplayController = false
                if (svcObj.hasDiscoveredMonitors) {
                    root.hasDiscoveredMonitors = true
                }
                root.syncConfiguration()
            }
        }
    }

    function svc(methodName) {
        root.resolvePluginService()
        if (!root.pluginService || typeof root.pluginService[methodName] !== "function") {
            return "error: service unavailable"
        }
        var args = Array.prototype.slice.call(arguments, 1)
        return root.pluginService[methodName].apply(root.pluginService, args)
    }

    function barTarget() {
        if (root.barScreenName !== "") return root.barScreenName
        if (root.activeMonitorName !== "") return root.activeMonitorName
        return "focused"
    }

    function savePresetFromUi() {
        root.pendingDeletePresetName = ""
        root.renamingPresetName = ""
        var clean = PresetModel.sanitizeName(root.presetNameInput)
        if (clean === "") {
            root.presetStatusMessage = "Enter a preset name first"
            return
        }
        var opts = {
            disableInternal: root.saveDisableInternal && root.canCaptureExternalOnly,
            lockProfile: root.saveLockProfile
        }
        var res = root.svc("saveCurrentAsPreset", clean, opts)
        if (res.indexOf("updated:") === 0) {
            root.presetStatusMessage = "Updated \"" + clean + "\""
            root.presetNameInput = ""
        } else if (res.indexOf("saved:") === 0) {
            root.presetStatusMessage = "Saved \"" + clean + "\""
            root.presetNameInput = ""
        } else {
            root.presetStatusMessage = res
        }
    }

    function startRenamePreset(name) {
        root.pendingDeletePresetName = ""
        root.renamingPresetName = String(name || "")
        root.renameInput = String(name || "")
        root.presetStatusMessage = ""
    }

    function commitRenamePreset(oldName, newName) {
        var res = root.svc("renamePreset", oldName, newName)
        if (res.indexOf("renamed:") === 0) {
            let finalName = res.slice("renamed:".length).trim()
            root.renamingPresetName = ""
            root.renameInput = ""
            root.presetStatusMessage = "Renamed to \"" + finalName + "\""
            if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
        } else {
            root.presetStatusMessage = res
        }
    }

    function cancelRenamePreset() {
        root.renamingPresetName = ""
        root.renameInput = ""
        root.presetInputFocused = false
        if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
    }

    function duplicatePresetFromUi(name) {
        root.pendingDeletePresetName = ""
        root.renamingPresetName = ""
        var res = root.svc("duplicatePreset", name)
        if (res.indexOf("duplicated:") === 0) {
            let copyName = res.slice("duplicated:".length).trim()
            root.presetStatusMessage = "Duplicated as \"" + copyName + "\""
        } else {
            root.presetStatusMessage = res
        }
    }

    function applyPresetFromUi(name) {
        root.pendingDeletePresetName = ""
        root.renamingPresetName = ""
        var res = root.svc("applyPresetByName", name)
        if (res.indexOf("error:") === 0 || res.indexOf("busy:") === 0) {
            root.presetStatusMessage = res
        } else {
            root.presetStatusMessage = "Applying \"" + name + "\"…"
        }
    }

    function requestDeletePreset(name) {
        if (!name || name === "") return
        root.renamingPresetName = ""
        if (root.pendingDeletePresetName !== "" &&
            root.pendingDeletePresetName.toLowerCase() === String(name).toLowerCase()) {
            root.pendingDeletePresetName = ""
            let res = root.svc("deletePreset", name)
            if (res.indexOf("deleted:") === 0) {
                root.presetStatusMessage = "Deleted \"" + name + "\""
                if (root.selectedIndex >= root.presetsList.length) {
                    root.selectedIndex = Math.max(0, root.presetsList.length - 1)
                }
            } else {
                root.presetStatusMessage = res
            }
            return
        }
        root.pendingDeletePresetName = String(name)
        root.presetStatusMessage = "Press d or click Confirm to delete \"" + name + "\""
    }

    function isPresetExactMatch(preset) {
        return PresetModel.resolvePreset(preset, root.allLiveForPresets, ProfileModel.matchMonitors).exact
    }

    function preferencesSummaryText() {
        var parts = []
        if (root.showHzBadge) parts.push("Hz badge")
        if (root.switchFeedback === "osd") parts.push("OSD")
        else if (root.switchFeedback === "notification") parts.push("Notify")
        if (root.fullscreenBoost === "games") parts.push("Game boost")
        else if (root.fullscreenBoost === "all") parts.push("FS boost")
        if (root.cursorEdgeCrossing) parts.push("Edges")
        if (root.verticalWallpaper) parts.push("Wallpaper")
        if (root.autoIdentifyOnOpen) parts.push("Auto-ID")
        if (root.nightlightAuto !== "off") parts.push("Night light")
        if (root.inactiveDimEnabled) parts.push("Dim")
        return parts.length > 0 ? parts.join(" · ") : "Off"
    }

    function overrideBannerLabel() {
        var ov = root.activeManualOverride
        if (!ov) return ""
        var exp = Number(ov.expiresAt) || 0
        if (exp > 0) {
            return "Timed boost · ends " + ProfileModel.formatExpiryClock(exp)
        }
        return ProfileModel.powerSource(root.activePowerTier) === "ac"
            ? "Manual override · until unplugged"
            : "Manual override · until plugged in"
    }

    onBarChanged: {
        resolvePluginService()
    }

    function displayGlyph(name) {
        if (!name || name === "") return Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
        return DisplayModel.isBuiltInName(name) ? "󰌢" : "󰍹"
    }

    function monitorDisplayTitle(entryOrName) {
        if (entryOrName && typeof entryOrName === "object") {
            let liveById = root.matchedLiveById[entryOrName.id]
            if (liveById) return DisplayModel.displayTitle(liveById, "Built-in Display")
            if (ProfileModel.hasIdentity(entryOrName)) {
                return DisplayModel.displayTitle(entryOrName, "Built-in Display")
            }
            return entryOrName.name || "Display Profiles"
        }
        var live = root.findLiveMonitor(entryOrName)
        if (live) return DisplayModel.displayTitle(live, "Built-in Display")
        return entryOrName || "Display Profiles"
    }

    function heroTitleText() {
        if (currentView === "addMonitor") return "Add Monitor"
        if (currentView === "selectResolution") return "Change Resolution"
        if (currentView === "presets") return "Layout Presets"
        if (currentView === "preferences") return "Preferences"
        if (currentView === "editMode") {
            if (editingProfileKey === "ac") return "Power Profile"
            if (editingProfileKey === "lowBattery") return "Low Battery Profile"
            return "Battery Profile"
        }
        if (activeLiveMonitor) return DisplayModel.displayTitle(activeLiveMonitor, "Built-in Display")
        if (activeConfiguredMonitor && ProfileModel.hasIdentity(activeConfiguredMonitor)) {
            return DisplayModel.displayTitle(activeConfiguredMonitor, "Built-in Display")
        }
        if (activeMonitorName !== "") return activeMonitorName
        return "Display Profiles"
    }

    function heroMetaText() {
        if (currentView === "addMonitor") return "SELECT AN OUTPUT TO CONFIGURE"
        if (currentView === "selectResolution") return "CHOOSE RESOLUTION · " + activeMonitorName.toUpperCase()
        if (currentView === "presets") {
            if (root.presetBusy) return "APPLYING " + root.runningPresetName.toUpperCase() + "…"
            if (root.presetStatusMessage !== "") return root.presetStatusMessage.toUpperCase()
            return root.activePresetName !== ""
                ? (root.activePresetName.toUpperCase() + " ACTIVE")
                : "SAVE OR APPLY MULTI-MONITOR LAYOUTS"
        }
        if (currentView === "preferences") return "BAR, FEEDBACK, ORIENTATION & DIMMING"
        if (currentView === "editMode") {
            let tierMeta = editingProfileKey === "ac"
                ? "WHEN ON POWER"
                : (editingProfileKey === "lowBattery"
                    ? ("WHEN BATTERY ≤ " + root.lowBatteryThreshold + "%")
                    : "WHEN ON BATTERY")
            return tierMeta + " · " + activeMonitorName.toUpperCase()
        }
        if (activeLiveMonitor) {
            return DisplayModel.displaySpecs(activeLiveMonitor) +
                (activePowerTier === "lowBattery" ? " · LOW BATTERY" : "")
        }
        if (activeConfiguredMonitor && !isActiveConnected) {
            return activeMonitorName.toUpperCase() + " · DISCONNECTED"
        }
        return powerState.toUpperCase() + " POWER ACTIVE"
    }

    function formatChipRate(modeStr) {
        return DisplayModel.formatChipRate(modeStr)
    }

    function formatProfileRate(modeStr) {
        if (!modeStr) return "Unset"
        var p = DisplayModel.parseMode(modeStr)
        return p ? DisplayModel.formatRefreshRate(p.refreshRate) : modeStr
    }

    function formatProfilePillText(label, modeStr, vrrVal, unsetLabel) {
        if (!modeStr) return label + " · " + (unsetLabel || "Unset")
        var vrrCoerced = ProfileModel.coerceVrr(vrrVal)
        var rate = vrrCoerced !== null ? formatChipRate(modeStr) : formatProfileRate(modeStr)
        return label + " · " + rate + (vrrCoerced !== null ? " · VRR" : "")
    }

    function formatProfileTooltip(title, modeStr, vrrVal, fallbackMsg) {
        if (!modeStr) return title + " · " + (fallbackMsg || "Not configured")
        return title + " · " + formatProfileRate(modeStr) + " · VRR: " + ProfileModel.vrrLabel(vrrVal)
    }

    function currentEditedVrr() {
        var conf = activeConfiguredMonitor
        if (!conf) return null
        if (editingProfileKey === "ac") return ProfileModel.coerceVrr(conf.acVrr)
        if (editingProfileKey === "lowBattery") return ProfileModel.coerceVrr(conf.lowBatteryVrr)
        return ProfileModel.coerceVrr(conf.batteryVrr)
    }

    function powerHintText() {
        var conf = activeConfiguredMonitor
        if (!conf) return ""
        var batRate = formatProfileRate(conf.batteryMode) + (conf.batteryVrr !== null ? " (" + ProfileModel.vrrShortLabel(conf.batteryVrr) + ")" : "")
        var acRate = formatProfileRate(conf.acMode) + (conf.acVrr !== null ? " (" + ProfileModel.vrrShortLabel(conf.acVrr) + ")" : "")
        var lowText = conf.lowBatteryMode !== ""
            ? (formatProfileRate(conf.lowBatteryMode) + (conf.lowBatteryVrr !== null ? " (" + ProfileModel.vrrShortLabel(conf.lowBatteryVrr) + ")" : ""))
            : ""
        if (conf.enabled) {
            return "On power, switches to " + acRate +
                " · On battery, " + batRate +
                (lowText !== "" ? (" · Below " + root.lowBatteryThreshold + "%, " + lowText) : "") + "."
        }
        return "Auto-switch is paused (Power: " + acRate +
            " · Battery: " + batRate +
            (lowText !== "" ? (" · ≤" + root.lowBatteryThreshold + "%: " + lowText) : "") + ")."
    }

    function syncConfiguration() {
        var reconciled = ProfileModel.reconcileConfiguration(
            settings,
            root.liveMonitors,
            DisplayModel,
            {
                hasDiscoveredMonitors: root.hasDiscoveredMonitors,
                skipEntryId: root.awaitingRevertConfirmation ? root.revertMonitorId : ""
            }
        )
        root.lowBatteryThreshold = reconciled.threshold

        if (!root.hasDiscoveredMonitors) {
            root.configuredMonitors = reconciled.entries
            if (reconciled.entries.length > 0 && root.activeMonitorId === "") {
                root.activeMonitorId = reconciled.entries[0].id || reconciled.entries[0].name
            }
            return
        }

        var parsed = reconciled.entries
        var byId = reconciled.byId
        var needsPersist = reconciled.needsPersist

        if (root.awaitingRevertConfirmation && root.pendingResolutionModes) {
            let pending = root.pendingResolutionModes
            for (let pi = 0; pi < parsed.length; pi++) {
                if (parsed[pi].id === pending.entryId) {
                    parsed[pi].acMode = pending.acMode
                    parsed[pi].batteryMode = pending.batteryMode
                    if (parsed[pi].lowBatteryMode !== "") {
                        parsed[pi].lowBatteryMode = pending.lowBatteryMode
                    }
                    break
                }
            }
        }

        root.matchedLiveById = byId
        root.configuredMonitors = parsed

        if (parsed.length > 0) {
            let found = false
            for (let k = 0; k < parsed.length; k++) {
                if (parsed[k].id === root.activeMonitorId) {
                    found = true
                    break
                }
            }
            if (!found) {
                let preferred = DisplayModel.autoDetectMonitor(root.liveMonitors)
                let preferredId = ""
                if (preferred) {
                    for (let m = 0; m < parsed.length; m++) {
                        if (byId[parsed[m].id] === preferred) {
                            preferredId = parsed[m].id
                            break
                        }
                    }
                }
                root.activeMonitorId = preferredId !== "" ? preferredId : parsed[0].id
            }
        } else {
            root.activeMonitorId = ""
        }

        // Only auto-persist from BarWidget if Service.qml is unavailable;
        // otherwise Service.qml is the single writer on discovery.
        if (needsPersist && !root.pluginService) {
            root.persistSettings()
        }
    }

    onActiveMonitorIdChanged: {
        brightnessDragDebounce.stop()
        root.pendingLiveBrightness = -1
        if (root.opened && root.activeLiveMonitor) {
            root.svc("refreshLiveBrightness", root.activeLiveMonitor.name)
        }
    }

    onSettingsChanged: {
        root.syncConfiguration()
    }

    Component.onCompleted: {
        root.resolvePluginService()
        if (!root.pluginService) {
            root.useFallbackDisplayController = true
        } else if (root.pluginService.hasDiscoveredMonitors) {
            root.hasDiscoveredMonitors = true
        }
        root.syncConfiguration()
    }

    Component.onDestruction: {
        if (root.pluginService) {
            root.pluginService.uiAttached = false
        }
    }

    function persistSettings() {
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.saveMonitorConfig === "function") {
            root.pluginService.saveMonitorConfig(root.configuredMonitors, root.lowBatteryThreshold)
            return
        }

        var entry = {}
        if (root.settings && typeof root.settings === "object") {
            for (let key in root.settings) {
                if (key !== "id" && key !== "monitors" && key !== "monitor" && key !== "acMode" && key !== "batteryMode" && key !== "lowBatteryThreshold") {
                    entry[key] = root.settings[key]
                }
            }
        }

        entry.monitors = root.configuredMonitors
        entry.lowBatteryThreshold = ProfileModel.sanitizeThreshold(root.lowBatteryThreshold)

        if (root.configuredMonitors.length > 0) {
            entry.monitor = root.configuredMonitors[0].name
            entry.acMode = root.configuredMonitors[0].acMode
            entry.batteryMode = root.configuredMonitors[0].batteryMode
        } else {
            entry.monitor = ""
            entry.acMode = ""
            entry.batteryMode = ""
        }

        root.settings = entry

        var modName = root.moduleName || "hazem.battery.display"
        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(modName, entry)
        }
    }

    function clearTransientActionError() {
        layoutActions.clearError()
        root.svc("clearLayoutActionError")
    }

    function open() {
        root.resolvePluginService()
        root.closeRotateMenu()
        root.currentView = "main"
        root.editingProfileKey = ""
        root.pendingDeletePresetName = ""
        root.renamingPresetName = ""
        root.renameInput = ""
        root.clearTransientActionError()
        root.cursorActive = false
        root.focusSection = landingSection()
        root.selectedIndex = sectionFirstIndex(root.focusSection)
        root.triggerMonitorDiscovery()
        root.svc("refreshLiveBrightness", "")
        root.svc("refreshNightlightTemp")
        if (root.autoIdentifyOnOpen && root.liveMonitors.length > 1) {
            root.svc("identifyMonitors")
        }
        root.controller.show()
    }

    function close() {
        brightnessDragDebounce.stop()
        root.pendingLiveBrightness = -1
        nightlightTempDebounce.stop()
        root.pendingNightlightTemp = -1
        root.closeRotateMenu()
        root.currentView = "main"
        root.editingProfileKey = ""
        root.pendingDeletePresetName = ""
        root.renamingPresetName = ""
        root.renameInput = ""
        root.clearTransientActionError()
        root.cursorActive = false
        layoutActions.resetPreviewIfIdle()
        root.controller.hide()
    }

    function navigateTo(view, profileKey) {
        root.closeRotateMenu()
        root.currentView = view
        root.editingProfileKey = profileKey || ""
        root.presetStatusMessage = ""
        root.pendingDeletePresetName = ""
        root.renamingPresetName = ""
        root.renameInput = ""
        root.clearTransientActionError()
        root.presetInputFocused = false
        root.cursorActive = false
        if (view === "main") {
            root.focusSection = landingSection()
            root.selectedIndex = sectionFirstIndex(root.focusSection)
        } else if (view === "presets") {
            root.focusSection = "list"
            root.selectedIndex = 0
        } else if (view === "preferences") {
            root.focusSection = "badge"
            root.selectedIndex = 0
        } else {
            root.focusSection = "list"
            root.selectedIndex = 0
        }
    }

    function modeLabel(mode) {
        return DisplayModel.modeLabel(mode)
    }

    function isCurrentMode(mode) {
        return DisplayModel.modesEquivalent(mode, root.activeCurrentMode)
    }

    function selectMode(mode) {
        if (isCurrentMode(mode) || !root.isActiveConnected) return
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.setManualOverride === "function" &&
            root.activeConfiguredMonitor && root.activeConfiguredMonitor.enabled) {
            root.pluginService.setManualOverride(root.activeMonitorId, mode)
        } else {
            root.applyDisplayMode(root.activeMonitorName, mode)
        }
    }

    function clearActiveOverride() {
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.clearManualOverride === "function") {
            root.pluginService.clearManualOverride(root.activeMonitorId)
        }
    }

    function promoteActiveOverride() {
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.promoteOverrideToTier === "function") {
            root.pluginService.promoteOverrideToTier(root.activeMonitorId)
        }
    }

    function setActiveOverrideDuration(mins) {
        root.resolvePluginService()
        if (root.pluginService && typeof root.pluginService.setOverrideDuration === "function") {
            root.pluginService.setOverrideDuration(root.activeMonitorId, mins)
        }
    }

    function updateConfiguredEntry(entryId, mutator) {
        var list = []
        var updated = false
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            let copy = ProfileModel.cloneEntry(root.configuredMonitors[i])
            if (copy.id === entryId) {
                mutator(copy)
                updated = true
            }
            list.push(copy)
        }
        if (updated) {
            root.configuredMonitors = list
        }
        return updated
    }

    function applyResolutionDims(targetW, targetH) {
        if (!root.activeConfiguredMonitor || !root.activeLiveMonitor) return

        var targetMode = ProfileModel.powerSource(root.activePowerTier) === "battery"
            ? DisplayModel.lowestModeForResolution(root.activeLiveMonitor, targetW, targetH)
            : DisplayModel.highestModeForResolution(root.activeLiveMonitor, targetW, targetH)

        if (!targetMode || isCurrentMode(targetMode)) {
            if (root.currentView !== "main") root.navigateTo("main")
            return
        }

        var newAcMode = DisplayModel.highestModeForResolution(root.activeLiveMonitor, targetW, targetH)
        var newBatMode = DisplayModel.lowestModeForResolution(root.activeLiveMonitor, targetW, targetH)

        root.preChangeMode = root.activeCurrentMode
        root.revertMonitorId = root.activeMonitorId
        root.revertMonitorName = root.activeMonitorName
        root.pendingResolutionModes = {
            entryId: root.activeMonitorId,
            acMode: newAcMode,
            batteryMode: newBatMode,
            lowBatteryMode: newBatMode
        }
        root.revertCountdown = 15
        root.awaitingRevertConfirmation = true

        root.svc("setPreviewRevertEntry", root.activeMonitorId)
        root.applyDisplayMode(root.activeMonitorName, targetMode)

        root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            copy.acMode = newAcMode
            copy.batteryMode = newBatMode
            if (copy.lowBatteryMode !== "") {
                copy.lowBatteryMode = newBatMode
            }
        })
        if (root.currentView !== "main") root.navigateTo("main")
    }

    function selectResolution(resItem) {
        if (!resItem) return
        applyResolutionDims(resItem.width, resItem.height)
    }

    function selectResolutionString(resStr) {
        var match = /^(\d+)x(\d+)$/.exec(String(resStr || ""))
        if (!match) return
        applyResolutionDims(Number(match[1]), Number(match[2]))
    }

    function confirmKeepResolution() {
        var pending = root.pendingResolutionModes
        root.pendingResolutionModes = null
        root.awaitingRevertConfirmation = false
        root.preChangeMode = ""
        root.revertMonitorId = ""
        root.revertMonitorName = ""
        root.svc("setPreviewRevertEntry", "")
        if (pending) {
            root.updateConfiguredEntry(pending.entryId, function(copy) {
                copy.acMode = pending.acMode
                copy.batteryMode = pending.batteryMode
                if (copy.lowBatteryMode !== "") {
                    copy.lowBatteryMode = pending.lowBatteryMode
                }
            })
        }
        root.persistSettings()
    }

    function revertResolution() {
        var targetId = root.revertMonitorId
        var targetMon = root.revertMonitorName
        var targetMode = root.preChangeMode

        root.pendingResolutionModes = null
        root.awaitingRevertConfirmation = false
        root.preChangeMode = ""
        root.revertMonitorId = ""
        root.revertMonitorName = ""
        root.svc("setPreviewRevertEntry", "")

        if (targetMon !== "" && targetMode !== "") {
            root.applyDisplayMode(targetMon, targetMode)

            let parsed = DisplayModel.parseMode(targetMode)
            if (parsed) {
                let live = (targetId !== "" && root.matchedLiveById[targetId])
                    ? root.matchedLiveById[targetId]
                    : root.findLiveMonitor(targetMon)
                if (live) {
                    let oldAc = DisplayModel.highestModeForResolution(live, parsed.width, parsed.height)
                    let oldBat = DisplayModel.lowestModeForResolution(live, parsed.width, parsed.height)

                    let updated = root.updateConfiguredEntry(targetId, function(copy) {
                        copy.acMode = oldAc
                        copy.batteryMode = oldBat
                        if (copy.lowBatteryMode !== "") {
                            copy.lowBatteryMode = oldBat
                        }
                    })
                    if (updated) {
                        root.persistSettings()
                    }
                }
            }
        }
    }

    function toggleActiveMonitorEnabled() {
        if (!root.activeConfiguredMonitor) return
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            copy.enabled = !copy.enabled
        })) {
            root.persistSettings()
        }
    }

    function toggleActiveBrightnessMemory() {
        if (!root.activeConfiguredMonitor) return
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            copy.brightnessMemory = !copy.brightnessMemory
        })) {
            root.persistSettings()
        }
    }

    function removeActiveMonitor() {
        if (!root.activeConfiguredMonitor) return
        var list = []
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            if (root.configuredMonitors[i].id !== root.activeMonitorId) {
                list.push(root.configuredMonitors[i])
            }
        }
        root.configuredMonitors = list
        root.activeMonitorId = list.length > 0 ? list[0].id : ""
        root.persistSettings()
    }

    function addDiscoveredMonitor(mon) {
        if (!mon || !mon.name) return
        var list = []
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            list.push(ProfileModel.cloneEntry(root.configuredMonitors[i]))
        }
        var newEntry = ProfileModel.createEntryFromMonitor(
            mon,
            DisplayModel.highestMode(mon),
            DisplayModel.lowestMode(mon)
        )
        list.push(newEntry)
        var idRes = ProfileModel.ensureIds(list)
        var addedEntry = idRes.entries[idRes.entries.length - 1]
        root.configuredMonitors = idRes.entries
        root.activeMonitorId = addedEntry.id
        root.navigateTo("main")
        root.persistSettings()
    }

    function saveEditedMode(mode) {
        if (!root.activeConfiguredMonitor || root.editingProfileKey === "") return
        var norm = (mode === "__LOW_OFF__") ? "" : DisplayModel.normalizeMode(mode)
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            if (root.editingProfileKey === "ac") copy.acMode = norm
            else if (root.editingProfileKey === "battery") copy.batteryMode = norm
            else if (root.editingProfileKey === "lowBattery") copy.lowBatteryMode = norm
        })) {
            root.navigateTo("main")
            root.persistSettings()
        }
    }

    function saveEditedVrr(vrrVal) {
        if (!root.activeConfiguredMonitor || root.editingProfileKey === "") return
        var coerced = ProfileModel.coerceVrr(vrrVal)
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            if (root.editingProfileKey === "ac") copy.acVrr = coerced
            else if (root.editingProfileKey === "battery") copy.batteryVrr = coerced
            else if (root.editingProfileKey === "lowBattery") copy.lowBatteryVrr = coerced
        })) {
            root.persistSettings()
        }
    }

    function saveLowBatteryThreshold(pct) {
        var next = ProfileModel.sanitizeThreshold(pct)
        if (next === root.lowBatteryThreshold) return
        root.lowBatteryThreshold = next
        root.persistSettings()
    }

    function saveLowBatteryBrightnessCap(cap) {
        if (!root.activeConfiguredMonitor) return
        var next = ProfileModel.sanitizeBrightnessCap(cap)
        if (root.updateConfiguredEntry(root.activeMonitorId, function(copy) {
            copy.lowBatteryBrightnessCap = next
        })) {
            root.persistSettings()
        }
    }

    /*
     * ---------------------------------------------------------
     * Delegated Text size, Scale & Layout Actions
     * ---------------------------------------------------------
     */

    function currentTextIndex() { return layoutActions.currentTextIndex() }
    function displayedTextPx() { return layoutActions.displayedTextPx() }
    function applyTextSizeStop(idx) { layoutActions.applyTextSizeStop(idx) }
    function adjustTextSize(deltaSteps) { layoutActions.adjustTextSize(deltaSteps) }
    function setScale(name, scale) {
        if (root.pluginService && typeof root.pluginService.setScale === "function") {
            root.pluginService.setScale(name, scale)
            return
        }
        layoutActions.setScale(name, scale)
    }
    function setMirror(enabled) {
        if (root.pluginService && typeof root.pluginService.setMirror === "function") {
            root.pluginService.setMirror(enabled, root.mirrorEnabled)
            return
        }
        layoutActions.setMirror(enabled, root.mirrorEnabled)
    }
    function setRotation(name, degrees) {
        if (root.pluginService && typeof root.pluginService.setRotation === "function") {
            root.pluginService.setRotation(name, degrees)
            return
        }
        layoutActions.setRotation(name, degrees)
    }
    function applyLayout(place) { layoutActions.applyLayout(place, root.layoutRects) }
    function placeShown(side) {
        if (!activeLiveMonitor || !layoutMovable) return
        if (root.pluginService && typeof root.pluginService.placeShown === "function") {
            root.pluginService.placeShown(activeLiveMonitor.name, side)
            return
        }
        layoutActions.placeShown(activeLiveMonitor.name, side, root.layoutRects)
    }
    function dropLayout(name, x, y, snap) {
        if (root.pluginService && typeof root.pluginService.dropLayout === "function") {
            root.pluginService.dropLayout(name, x, y, snap)
            return
        }
        root.applyLayout(function() { return DisplayModel.dropDisplay(root.layoutRects, name, x, y, snap) })
    }

    function openRotateMenu(name, item, x, y) {
        var content = panel.loadedContent
        if (!content || !item) return
        var spot = item.mapToItem(content, x, y)
        rotateMenuName = name
        rotateMenuX = spot.x
        rotateMenuY = spot.y
        rotateMenuIndex = rotateMenuTransform % 4
    }

    function openRotateMenuForShown() {
        var content = panel.loadedContent
        if (!activeLiveMonitor || !content) return
        var map = content.layoutMap
        if (map && map.visible) openRotateMenu(activeLiveMonitor.name, map, map.width / 2, map.height / 2)
        else openRotateMenu(activeLiveMonitor.name, content, content.width / 2, Style.space(60))
    }

    function applyRotateMenu() {
        if (rotateMenuName !== "") {
            setRotation(rotateMenuName, rotateMenuIndex * 90)
            closeRotateMenu()
        }
    }

    function closeRotateMenu() {
        rotateMenuName = ""
    }

    /*
     * ---------------------------------------------------------
     * Unified keyboard + mouse cursor navigation (NavigationModel.js)
     * ---------------------------------------------------------
     */

    function navContext() {
        var activeCfgIdx = 0
        for (let i = 0; i < configuredMonitors.length; i++) {
            if (configuredMonitors[i].id === activeMonitorId) {
                activeCfgIdx = i
                break
            }
        }
        return {
            currentView: root.currentView,
            activeTab: root.activeTab,
            rotateMenuOpen: root.rotateMenuName !== "",
            editingProfileKey: root.editingProfileKey,
            showDisplayPicker: root.showDisplayPicker,
            configuredCount: root.configuredMonitors.length,
            unconfiguredCount: root.unconfiguredDiscoveredMonitors.length,
            activeConfiguredIndex: activeCfgIdx,
            hasActiveMonitor: root.activeConfiguredMonitor !== null,
            isActiveConnected: root.isActiveConnected,
            brightnessAvailable: root.brightnessAvailable,
            nightlightEnabled: root.nightlightEnabled,
            activeTransform: root.activeLiveMonitor ? (Number(root.activeLiveMonitor.transform) || 0) : 0,
            activeScalesCount: root.activeScales.length,
            showResolutionSection: root.showResolutionSection,
            resolutionPillsCount: root.activeResolutionPills.length,
            awaitingRevertConfirmation: root.awaitingRevertConfirmation,
            activeRefreshModesCount: root.activeRefreshModes.length,
            hasActiveManualOverride: root.hasActiveManualOverride,
            overrideDurationCount: ProfileModel.OVERRIDE_DURATION_OPTIONS.length,
            hasNightlightToggle: root.nightlightService !== null,
            canSwitchProjection: root.projectionInfo.canSwitch,
            cursorEdgeCrossing: root.cursorEdgeCrossing,
            screenActionsCount: root.screenActionsList.length,
            layoutShown: root.layoutShown,
            mirrorAvailable: root.mirrorAvailable,
            mirrorModesCount: root.mirrorModes.length,
            mirrorEnabled: root.mirrorEnabled,
            layoutMovable: root.layoutMovable,
            matchingPresetsCount: root.matchingPresets.length,
            editModeCount: root.editModeList.length,
            vrrOptionsCount: ProfileModel.VRR_OPTIONS.length,
            thresholdCount: root.lowBatteryThresholdPresets.length,
            brightnessCapCount: ProfileModel.LOW_BATTERY_BRIGHTNESS_CAPS.length,
            feedbackOptionsCount: root.feedbackOptions.length,
            boostOptionsCount: ProfileModel.FULLSCREEN_BOOST_OPTIONS.length,
            fullscreenBoostOn: root.fullscreenBoost !== "off",
            nightlightOptionsCount: ProfileModel.NIGHTLIGHT_AUTO_OPTIONS.length,
            inactiveDimEnabled: root.inactiveDimEnabled,
            dimMinutesCount: DimModel.DIM_MINUTE_OPTIONS.length,
            dimLevelCount: DimModel.DIM_LEVEL_OPTIONS.length,
            subViewCount: root.subViewItemCount(),
            prefActiveIndex: {
                feedback: Math.max(0, root.feedbackOptions.map(function(o) { return o.value }).indexOf(root.switchFeedback)),
                boost: Math.max(0, ProfileModel.FULLSCREEN_BOOST_OPTIONS.map(function(o) { return o.value }).indexOf(root.fullscreenBoost)),
                boostVrr: Math.max(0, ProfileModel.VRR_OPTIONS.map(function(o) { return o.value }).indexOf(ProfileModel.coerceVrr(root.fullscreenBoostVrr))),
                nightlightAuto: Math.max(0, ProfileModel.NIGHTLIGHT_AUTO_OPTIONS.map(function(o) { return o.value }).indexOf(root.nightlightAuto)),
                inactiveDimMinutes: Math.max(0, DimModel.DIM_MINUTE_OPTIONS.indexOf(root.inactiveDimMinutes)),
                inactiveDimLevel: Math.max(0, DimModel.DIM_LEVEL_OPTIONS.indexOf(root.inactiveDimLevel))
            }
        }
    }

    readonly property var mainSections: NavModel.mainSections(root.navContext())
    function sectionItemCount(section) { return NavModel.sectionItemCount(section, root.navContext()) }
    function sectionFirstIndex(section) { return NavModel.sectionFirstIndex(section, root.navContext()) }
    function landingSection() { return NavModel.landingSection(root.mainSections) }

    function clampCursor() {
        if (currentView !== "main") return
        var clamped = NavModel.clampCursor({
            cursorActive: root.cursorActive,
            focusSection: root.focusSection,
            selectedIndex: root.selectedIndex
        }, root.navContext())
        root.focusSection = clamped.focusSection
        root.selectedIndex = clamped.selectedIndex
    }

    function subViewItemCount() {
        if (currentView === "editMode") return editModeList.length
        if (currentView === "selectResolution") return activeResolutions.length
        if (currentView === "addMonitor") return unconfiguredDiscoveredMonitors.length
        if (currentView === "presets") return presetsList.length
        if (currentView === "preferences") {
            return NavModel.preferencesOrder({
                fullscreenBoostOn: root.fullscreenBoost !== "off",
                inactiveDimEnabled: root.inactiveDimEnabled
            }).length
        }
        return 0
    }

    function pointAt(section, index) {
        if (root.reflowingText) return
        if (root.pendingDeletePresetName !== "" && (root.focusSection !== section || root.selectedIndex !== index)) {
            root.pendingDeletePresetName = ""
            root.presetStatusMessage = ""
        }
        root.cursorActive = true
        root.focusSection = section
        root.selectedIndex = index
    }

    function moveCursor(dx, dy) {
        if (root.pendingDeletePresetName !== "") {
            root.pendingDeletePresetName = ""
            root.presetStatusMessage = ""
        }
        var next = NavModel.moveCursor({
            cursorActive: root.cursorActive,
            focusSection: root.focusSection,
            selectedIndex: root.selectedIndex,
            rotateMenuIndex: root.rotateMenuIndex
        }, dx, dy, root.navContext())
        root.cursorActive = next.cursorActive
        root.focusSection = next.focusSection
        root.selectedIndex = next.selectedIndex
        root.rotateMenuIndex = next.rotateMenuIndex
        if (next.adjustTextDelta !== 0) {
            root.adjustTextSize(next.adjustTextDelta)
        }
        if (next.adjustBrightnessDelta !== 0 && root.activeLiveMonitor && root.brightnessAvailable) {
            root.svc("setLiveBrightness", root.activeLiveMonitor.name, root.brightnessPercent + next.adjustBrightnessDelta * 5, root.linkBrightness)
        }
        if (next.adjustNightlightDelta !== 0 && root.nightlightEnabled) {
            root.svc("setNightlightTemp", root.nightlightTemp + next.adjustNightlightDelta * 100)
        }
        if (next.selectMonitorIndex >= 0 && next.selectMonitorIndex < configuredMonitors.length) {
            root.activeMonitorId = configuredMonitors[next.selectMonitorIndex].id
        }
    }

    function activateCursor() {
        if (rotateMenuName !== "") {
            applyRotateMenu()
            return
        }
        if (!cursorActive) return

        if (currentView === "editMode") {
            if (focusSection === "list" && selectedIndex >= 0 && selectedIndex < editModeList.length) {
                saveEditedMode(editModeList[selectedIndex])
            } else if (focusSection === "vrr" && selectedIndex >= 0 && selectedIndex < ProfileModel.VRR_OPTIONS.length) {
                saveEditedVrr(ProfileModel.VRR_OPTIONS[selectedIndex].value)
            } else if (focusSection === "threshold" && selectedIndex >= 0 && selectedIndex < lowBatteryThresholdPresets.length) {
                saveLowBatteryThreshold(lowBatteryThresholdPresets[selectedIndex])
            } else if (focusSection === "brightnessCap" && selectedIndex >= 0 && selectedIndex < ProfileModel.LOW_BATTERY_BRIGHTNESS_CAPS.length) {
                saveLowBatteryBrightnessCap(ProfileModel.LOW_BATTERY_BRIGHTNESS_CAPS[selectedIndex])
            }
            return
        }
        if (currentView === "selectResolution") {
            if (selectedIndex >= 0 && selectedIndex < activeResolutions.length) {
                selectResolution(activeResolutions[selectedIndex])
            }
            return
        }
        if (currentView === "addMonitor") {
            if (selectedIndex >= 0 && selectedIndex < unconfiguredDiscoveredMonitors.length) {
                addDiscoveredMonitor(unconfiguredDiscoveredMonitors[selectedIndex])
            }
            return
        }

        if (currentView === "presets") {
            if (selectedIndex >= 0 && selectedIndex < presetsList.length) {
                let chosen = presetsList[selectedIndex]
                if (root.isPresetExactMatch(chosen)) {
                    root.applyPresetFromUi(chosen.name)
                }
            }
            return
        }
        if (currentView === "preferences") {
            if (focusSection === "badge") {
                root.svc("setShowHzBadge", !root.showHzBadge)
            } else if (focusSection === "shortcuts") {
                root.svc("setBarShortcuts", !root.shortcutsOn)
            } else if (focusSection === "feedback" && selectedIndex >= 0 && selectedIndex < root.feedbackOptions.length) {
                root.svc("setSwitchFeedback", root.feedbackOptions[selectedIndex].value)
            } else if (focusSection === "boost" && selectedIndex >= 0 && selectedIndex < ProfileModel.FULLSCREEN_BOOST_OPTIONS.length) {
                root.svc("setFullscreenBoost", ProfileModel.FULLSCREEN_BOOST_OPTIONS[selectedIndex].value)
            } else if (focusSection === "boostVrr" && selectedIndex >= 0 && selectedIndex < ProfileModel.VRR_OPTIONS.length) {
                root.svc("setFullscreenBoostVrr", ProfileModel.VRR_OPTIONS[selectedIndex].value)
            } else if (focusSection === "boostBattery") {
                root.svc("setFullscreenBoostOnBattery", !root.fullscreenBoostOnBattery)
            } else if (focusSection === "nightlightAuto" && selectedIndex >= 0 && selectedIndex < ProfileModel.NIGHTLIGHT_AUTO_OPTIONS.length) {
                root.svc("setNightlightAuto", ProfileModel.NIGHTLIGHT_AUTO_OPTIONS[selectedIndex].value)
            } else if (focusSection === "edges") {
                root.svc("setCursorEdgeCrossing", !root.cursorEdgeCrossing)
            } else if (focusSection === "verticalRules") {
                root.svc("setVerticalOrientationRules", !root.verticalOrientationRules)
            } else if (focusSection === "verticalWallpaper") {
                root.svc("setVerticalWallpaper", !root.verticalWallpaper)
            } else if (focusSection === "autoIdentify") {
                root.svc("setAutoIdentifyOnOpen", !root.autoIdentifyOnOpen)
            } else if (focusSection === "inactiveDim") {
                root.svc("setInactiveDimEnabled", !root.inactiveDimEnabled)
            } else if (focusSection === "inactiveDimMinutes" && selectedIndex >= 0 && selectedIndex < DimModel.DIM_MINUTE_OPTIONS.length) {
                root.svc("setInactiveDimMinutes", DimModel.DIM_MINUTE_OPTIONS[selectedIndex])
            } else if (focusSection === "inactiveDimLevel" && selectedIndex >= 0 && selectedIndex < DimModel.DIM_LEVEL_OPTIONS.length) {
                root.svc("setInactiveDimLevel", DimModel.DIM_LEVEL_OPTIONS[selectedIndex])
            }
            return
        }

        if (focusSection === "displays") {
            if (selectedIndex >= 0 && selectedIndex < configuredMonitors.length) {
                root.activeMonitorId = configuredMonitors[selectedIndex].id
            } else if (unconfiguredDiscoveredMonitors.length > 0 && selectedIndex === configuredMonitors.length) {
                root.navigateTo("addMonitor")
            }
        } else if (focusSection === "tabs") {
            root.switchTab(selectedIndex === 1 ? "layout" : "display")
        } else if (focusSection === "orientation") {
            if (activeLiveMonitor && selectedIndex >= 0 && selectedIndex < DisplayModel.ORIENTATIONS.length) {
                root.setRotation(activeLiveMonitor.name, DisplayModel.ORIENTATIONS[selectedIndex].degrees)
            }
        } else if (focusSection === "projectCards") {
            let pModes = ["extend", "mirror", "internal", "external"]
            if (selectedIndex >= 0 && selectedIndex < pModes.length) {
                root.applyProjectionMode(pModes[selectedIndex], root.projectionInfo.side)
            }
        } else if (focusSection === "projectSides") {
            let pSides = ["left", "right", "up", "down"]
            if (selectedIndex >= 0 && selectedIndex < pSides.length) {
                root.applyProjectionMode("extend", pSides[selectedIndex])
            }
        } else if (focusSection === "screenActions") {
            let act = root.screenActionsList[selectedIndex]
            if (act) root.runScreenAction(act.id)
        } else if (focusSection === "edges") {
            root.svc("setCursorEdgeCrossing", selectedIndex === 1)
        } else if (focusSection === "scale") {
            if (activeLiveMonitor && selectedIndex >= 0 && selectedIndex < activeScales.length) {
                setScale(activeLiveMonitor.name, activeScales[selectedIndex])
            }
        } else if (focusSection === "resolution") {
            if (activeResolutionPills.length > 1 && selectedIndex >= 0 && selectedIndex < activeResolutionPills.length) {
                selectResolutionString(activeResolutionPills[selectedIndex])
            } else {
                navigateTo("selectResolution")
            }
        } else if (focusSection === "revert") {
            if (selectedIndex === 0) confirmKeepResolution()
            else if (selectedIndex === 1) revertResolution()
        } else if (focusSection === "refresh") {
            if (selectedIndex >= 0 && selectedIndex < activeRefreshModes.length) {
                selectMode(activeRefreshModes[selectedIndex])
            }
        } else if (focusSection === "override") {
            if (selectedIndex === 0) promoteActiveOverride()
            else if (selectedIndex === 1) clearActiveOverride()
            else {
                let dIdx = selectedIndex - 2
                if (dIdx >= 0 && dIdx < ProfileModel.OVERRIDE_DURATION_OPTIONS.length) {
                    setActiveOverrideDuration(ProfileModel.OVERRIDE_DURATION_OPTIONS[dIdx].value)
                }
            }
        } else if (focusSection === "profiles") {
            if (selectedIndex === 0) navigateTo("editMode", "ac")
            else if (selectedIndex === 1) navigateTo("editMode", "battery")
            else if (selectedIndex === 2) navigateTo("editMode", "lowBattery")
            else if (selectedIndex === 3) toggleActiveMonitorEnabled()
            else if (selectedIndex === 4) toggleActiveBrightnessMemory()
        } else if (focusSection === "nightlight") {
            root.svc("toggleNightlight")
        } else if (focusSection === "mirror") {
            if (selectedIndex >= 0 && selectedIndex < mirrorModes.length) {
                setMirror(mirrorModes[selectedIndex] === "mirror")
            }
        } else if (focusSection === "presets") {
            if (selectedIndex >= 0 && selectedIndex < matchingPresets.length) {
                root.applyPresetFromUi(matchingPresets[selectedIndex].name)
            } else {
                root.navigateTo("presets")
            }
        } else if (focusSection === "preferences") {
            root.navigateTo("preferences")
        } else if (focusSection === "empty") {
            navigateTo("addMonitor")
        }
    }

    function switchTab(tab) {
        var next = ProfileModel.sanitizeTab(tab)
        if (root.activeTab === next) return
        root.activeTab = next
        if (next === "display") {
            root.svc("refreshLiveBrightness", "")
            root.svc("refreshNightlightTemp")
        }
        root.focusSection = landingSection()
        root.selectedIndex = sectionFirstIndex(root.focusSection)
    }

    function applyProjectionMode(mode, side) {
        if (root.pluginService && typeof root.pluginService.applyProjection === "function") {
            root.pluginService.applyProjection(mode, side)
            return
        }
        layoutActions.applyProjection(mode, side, root.allLiveMonitors)
    }

    function runScreenAction(actionId) {
        if (actionId === "identify") {
            root.svc("identifyMonitors")
        } else if (actionId === "window" && root.activeLiveMonitor) {
            if (root.pluginService && typeof root.pluginService.sendWindowToTarget === "function") {
                root.pluginService.sendWindowToTarget(root.activeLiveMonitor.name)
            } else {
                layoutActions.sendActiveWindow(root.activeLiveMonitor.name)
            }
        } else if (actionId === "workspace" && root.activeLiveMonitor) {
            if (root.pluginService && typeof root.pluginService.sendWorkspaceToTarget === "function") {
                root.pluginService.sendWorkspaceToTarget(root.activeLiveMonitor.name)
            } else {
                layoutActions.moveCurrentWorkspace(root.activeLiveMonitor.name)
            }
        }
    }

    function ensureCursorVisible(item) {
        var scrollArea = panel.loadedContent ? panel.loadedContent.scrollArea : null
        if (!item || !scrollArea) return
        var flick = scrollArea.contentItem
        if (!flick || flick.contentY === undefined) return
        var pt = item.mapToItem(flick.contentItem || flick, 0, 0)
        var top = pt.y
        var bottom = top + (item.height || 0)
        var viewTop = flick.contentY
        var viewBottom = viewTop + flick.height
        var margin = Style.space(6)
        var maxY = Math.max(0, flick.contentHeight - flick.height)
        if (top < viewTop + margin) flick.contentY = Math.max(0, top - margin)
        else if (bottom > viewBottom - margin) flick.contentY = Math.min(maxY, bottom + margin - flick.height)
    }

    /*
     * ---------------------------------------------------------
     * Bar button
     * ---------------------------------------------------------
     */

    BarIconButton {
        id: iconButton

        anchors.fill: parent
        bar: root.bar

        text: Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
        labelText: root.hzBadgeText
        tooltipText: root.barTooltipText
        dimmed: root.isAutoSwitchPaused
        active: root.isLowBatteryTier && !root.isAutoSwitchPaused
        activeColor: Commons.Color.urgent

        Rectangle {
            id: statusDot
            visible: root.hasAnyOverrideOrBoost
            width: Style.space(5)
            height: Style.space(5)
            radius: width / 2
            color: root.isLowBatteryTier ? Commons.Color.urgent : root.accentColor
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: Style.space(4)
            anchors.rightMargin: Style.space(4)
            z: 2
        }

        onPressed: function(button) {
            if (button === Qt.RightButton && root.shortcutsOn) {
                root.svc("toggleTierRate", root.barTarget())
            } else {
                root.toggle()
            }
        }

        onWheelMoved: function(delta) {
            if (!root.shortcutsOn) return
            var w = Util.wheelSteps(root.wheelAccumulator, delta)
            root.wheelAccumulator = w.remainder
            if (w.steps !== 0) {
                root.svc("stepHz", root.barTarget(), w.steps, false)
            }
        }
    }

    /*
     * ---------------------------------------------------------
     * Panel
     * ---------------------------------------------------------
     */

    KeyboardPanel {
        id: panel

        anchorItem: iconButton
        owner: root
        bar: root.bar
        open: root.opened
        focusTarget: panel.loadedContent

        contentWidth: panel.fittedContentWidth(Style.space(380))
        contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(860))

        content: PanelKeyCatcher {
            id: keyCatcher
            property alias scrollArea: scrollArea
            property alias layoutMap: layoutMap
            property alias presetsView: presetsViewItem
            anchors.fill: parent
            implicitHeight: panelColumn.implicitHeight

            reorderable: root.rotateMenuName === "" && root.cursorActive && root.focusSection === "layout"
            reorderableSideways: reorderable
            onReorderRequested: function(dy) { root.placeShown(dy < 0 ? "above" : "below") }
            onReorderSidewaysRequested: function(dx) { root.placeShown(dx < 0 ? "left" : "right") }
            onTextKey: function(t) {
                if (root.presetInputFocused) return
                if ((t === "r" || t === "R") && root.currentView === "main" && root.rotateMenuName === "") {
                    root.openRotateMenuForShown()
                    return
                }
                if ((t === "[" || t === "]") && root.currentView === "main" && root.rotateMenuName === "") {
                    root.switchTab(t === "[" ? "display" : "layout")
                    return
                }
                if (root.currentView === "presets") {
                    if (t === "n" || t === "N") {
                        root.pendingDeletePresetName = ""
                        presetsView.focusNameField()
                        return
                    }
                    if (!root.cursorActive || root.focusSection !== "list") return
                    if ((t === "a" || t === "A") && root.selectedIndex >= 0 && root.selectedIndex < root.presetsList.length) {
                        root.pendingDeletePresetName = ""
                        let pAuto = root.presetsList[root.selectedIndex]
                        root.svc("setPresetAutoApply", pAuto.name, !pAuto.autoApply)
                    } else if ((t === "r" || t === "R") && root.selectedIndex >= 0 && root.selectedIndex < root.presetsList.length) {
                        let pRen = root.presetsList[root.selectedIndex]
                        root.startRenamePreset(pRen.name)
                    } else if ((t === "c" || t === "C") && root.selectedIndex >= 0 && root.selectedIndex < root.presetsList.length) {
                        let pDup = root.presetsList[root.selectedIndex]
                        root.duplicatePresetFromUi(pDup.name)
                    } else if ((t === "d" || t === "D") && root.selectedIndex >= 0 && root.selectedIndex < root.presetsList.length) {
                        let pDel = root.presetsList[root.selectedIndex]
                        root.requestDeletePreset(pDel.name)
                    }
                }
            }
            onMoveRequested: function(dx, dy) {
                if (root.presetInputFocused) return
                root.moveCursor(dx, dy)
            }
            onActivateRequested: {
                if (root.presetInputFocused) {
                    if (root.renamingPresetName !== "") {
                        root.commitRenamePreset(root.renamingPresetName, root.renameInput)
                    } else {
                        root.savePresetFromUi()
                    }
                    return
                }
                root.activateCursor()
            }
            onCloseRequested: {
                if (root.renamingPresetName !== "") {
                    root.cancelRenamePreset()
                } else if (root.presetInputFocused) {
                    keyCatcher.forceActiveFocus()
                } else if (root.pendingDeletePresetName !== "") {
                    root.pendingDeletePresetName = ""
                    root.presetStatusMessage = ""
                } else if (root.rotateMenuName !== "") {
                    root.closeRotateMenu()
                } else if (root.currentView !== "main") {
                    root.navigateTo("main")
                } else {
                    root.close()
                }
            }
            onTabRequested: function(direction) { root.switchPanel(direction) }

            ScrollView {
                id: scrollArea
                anchors.fill: parent
                clip: true

                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                Binding {
                    target: scrollArea.contentItem
                    property: "interactive"
                    value: panelColumn.implicitHeight > scrollArea.height
                }

                Column {
                    id: panelColumn
                    width: scrollArea.availableWidth
                    spacing: Style.space(14)

                    readonly property real sliderInset: Math.round((textSizeRow.height - textSizeSlider.trackHeight) / 2)

                    /*
                     * -------------------------------------------------
                     * Hero Header (Display title, specs, icon picker)
                     * -------------------------------------------------
                     */

                    Item {
                        width: parent.width
                        implicitHeight: Math.max(
                            heroIcon.implicitHeight,
                            heroLabels.implicitHeight,
                            heroTrailing.implicitHeight
                        )

                        PlainText {
                            id: heroIcon
                            text: root.currentView === "main"
                                ? root.displayGlyph(root.activeMonitorName)
                                : (root.currentView === "editMode"
                                    ? (root.editingProfileKey === "ac" ? "󰚥" : (root.editingProfileKey === "lowBattery" ? "󰂃" : "󰂁"))
                                    : (root.currentView === "addMonitor" ? "󰐕"
                                        : (root.currentView === "presets" ? "󰍺"
                                            : (root.currentView === "preferences" ? "󰒓" : "󰍹"))))
                            font.pixelSize: Style.font.display
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Column {
                            id: heroLabels
                            anchors.left: heroIcon.right
                            anchors.leftMargin: Style.heroTitleInset(heroIcon.width)
                            anchors.right: heroTrailing.visible ? heroTrailing.left : parent.right
                            anchors.rightMargin: Style.space(8)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(2)

                            PlainText {
                                width: parent.width
                                text: root.heroTitleText()
                                font.pixelSize: Style.font.title
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            PlainText {
                                width: parent.width
                                visible: text !== ""
                                text: root.heroMetaText()
                                color: root.dimFg
                                font.pixelSize: Style.font.caption
                                font.bold: true
                                font.letterSpacing: 1.2
                                elide: Text.ElideRight
                            }
                        }

                        Item {
                            id: heroTrailing
                            visible: root.currentView !== "main" || root.showDisplayPicker
                            anchors.right: parent.right
                            anchors.rightMargin: root.currentView === "main" ? Style.space(6) : 0
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: root.currentView === "main" ? pickerRow.implicitWidth : heroBackBtn.implicitWidth
                            implicitHeight: root.currentView === "main" ? pickerRow.implicitHeight : heroBackBtn.implicitHeight

                            // Sleek icon switcher matching omarchy.monitor
                            Row {
                                id: pickerRow
                                visible: root.currentView === "main" && root.showDisplayPicker
                                spacing: Style.space(14)

                                Repeater {
                                    model: root.configuredMonitors

                                    Item {
                                        id: pickSlot
                                        required property var modelData
                                        required property int index

                                        readonly property bool isSelected: modelData.id === root.activeMonitorId
                                        readonly property bool isConn: {
                                            var _m = root.liveMonitors
                                            return !!root.matchedLiveById[modelData.id]
                                        }
                                        readonly property bool picked: root.cursorActive && root.focusSection === "displays" && root.selectedIndex === index
                                        readonly property bool hot: pickMouse.containsMouse || picked
                                        onPickedChanged: if (picked) root.ensureCursorVisible(pickSlot)

                                        implicitWidth: pickGlyph.implicitWidth
                                        implicitHeight: pickGlyph.implicitHeight

                                        PlainText {
                                            id: pickGlyph
                                            text: root.displayGlyph(pickSlot.modelData.name)
                                            color: pickSlot.isSelected
                                                ? root.accentColor
                                                : (pickSlot.hot ? root.fg : Qt.darker(root.fg, pickSlot.isConn ? 1.55 : 2.1))
                                            font.pixelSize: Style.font.icon
                                        }

                                        MouseArea {
                                            id: pickMouse
                                            anchors.fill: parent
                                            anchors.margins: -Style.space(6)
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.activeMonitorId = pickSlot.modelData.id
                                            onContainsMouseChanged: if (containsMouse) root.pointAt("displays", pickSlot.index)
                                        }

                                        PanelToolTip {
                                            visible: pickMouse.containsMouse
                                            fontFamily: root.uiFontFamily
                                            text: root.monitorDisplayTitle(pickSlot.modelData) +
                                                " · " + pickSlot.modelData.name +
                                                (pickSlot.isConn ? "" : " (Disconnected)")
                                        }
                                    }
                                }

                                // Compact "+" glyph when an unconfigured external display is plugged in
                                Item {
                                    id: addPickSlot
                                    visible: root.unconfiguredDiscoveredMonitors.length > 0
                                    readonly property bool picked: root.cursorActive && root.focusSection === "displays" && root.selectedIndex === root.configuredMonitors.length
                                    readonly property bool hot: addPickMouse.containsMouse || picked
                                    onPickedChanged: if (picked) root.ensureCursorVisible(addPickSlot)

                                    implicitWidth: addPickGlyph.implicitWidth
                                    implicitHeight: addPickGlyph.implicitHeight

                                    PlainText {
                                        id: addPickGlyph
                                        text: "󰐕"
                                        color: addPickSlot.hot ? root.accentColor : root.dimFg
                                        font.pixelSize: Style.font.icon
                                    }

                                    MouseArea {
                                        id: addPickMouse
                                        anchors.fill: parent
                                        anchors.margins: -Style.space(6)
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.navigateTo("addMonitor")
                                        onContainsMouseChanged: if (containsMouse) root.pointAt("displays", root.configuredMonitors.length)
                                    }

                                    PanelToolTip {
                                        visible: addPickMouse.containsMouse
                                        fontFamily: root.uiFontFamily
                                        text: "Add discovered display"
                                    }
                                }
                            }

                            // Back action button on sub-views
                            PanelActionButton {
                                id: heroBackBtn
                                visible: root.currentView !== "main"
                                iconText: root.backGlyph
                                tooltipText: "Back (Esc)"
                                foreground: root.fg
                                fontFamily: root.uiFontFamily
                                bordered: true
                                onClicked: root.navigateTo("main")
                            }
                        }
                    }

                    /*
                     * =================================================
                     * MAIN VIEW
                     * =================================================
                     */

                    Column {
                        width: parent.width
                        visible: root.currentView === "main"
                        spacing: Style.space(14)

                        // Two-Tab Switcher (Display / Layout)
                        Grid {
                            id: tabBar
                            width: parent.width
                            columns: 2
                            spacing: Style.spacing.xs
                            readonly property real cellWidth: (width - spacing) / 2

                            Repeater {
                                model: [
                                    { id: "display", label: "Display", icon: "󰍹" },
                                    { id: "layout", label: "Layout", icon: "󰍺" }
                                ]

                                delegate: Button {
                                    id: tabBtn
                                    required property var modelData
                                    required property int index

                                    width: tabBar.cellWidth
                                    iconText: modelData.icon
                                    text: modelData.label
                                    selected: root.activeTab === modelData.id
                                    foreground: root.fg
                                    accent: root.accentColor
                                    fontFamily: root.uiFontFamily
                                    fontSize: Style.font.bodySmall
                                    bordered: true
                                    hasCursor: root.cursorActive && root.focusSection === "tabs" && root.selectedIndex === index
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(tabBtn)
                                    onHovered: function(h) { if (h) root.pointAt("tabs", index) }
                                    onClicked: root.switchTab(modelData.id)
                                }
                            }
                        }

                        // Inline action error / recovery status banner (scale / rotate / layout / mirror CLI failures)
                        Rectangle {
                            visible: root.displayedErrorMessage !== ""
                            width: parent.width
                            implicitHeight: actionErrRow.implicitHeight + Style.space(14)
                            radius: Style.cornerRadius
                            color: Qt.alpha(root.isPartialRecovery ? root.accent : Commons.Color.urgent, 0.14)
                            border.width: 1
                            border.color: Qt.alpha(root.isPartialRecovery ? root.accent : Commons.Color.urgent, 0.45)

                            Row {
                                id: actionErrRow
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Style.space(10)
                                anchors.rightMargin: Style.space(8)
                                spacing: Style.space(8)

                                PlainText {
                                    id: actionErrGlyph
                                    text: root.isPartialRecovery ? "󰀪" : "󰀦"
                                    color: root.isPartialRecovery ? root.accent : Commons.Color.urgent
                                    font.pixelSize: Style.font.body
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                PlainText {
                                    width: parent.width - actionErrGlyph.implicitWidth - actionErrDismiss.implicitWidth - parent.spacing * 2
                                    text: root.displayedErrorMessage
                                    color: root.fg
                                    font.pixelSize: Style.font.caption
                                    wrapMode: Text.WordWrap
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Button {
                                    id: actionErrDismiss
                                    text: root.actionErrorMessage !== "" ? "Dismiss" : "Clear"
                                    fontSize: Style.font.caption
                                    foreground: root.isPartialRecovery ? root.accent : Commons.Color.urgent
                                    accent: root.isPartialRecovery ? root.accent : Commons.Color.urgent
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.space(8)
                                    verticalPadding: Style.space(3)
                                    bordered: true
                                    anchors.verticalCenter: parent.verticalCenter
                                    onClicked: {
                                        if (root.actionErrorMessage !== "") {
                                            root.clearTransientActionError()
                                        } else if (root.recoveryFailed) {
                                            layoutActions.clearRecoveryState()
                                            root.svc("clearLayoutRecoveryState")
                                        }
                                    }
                                }
                            }
                        }

                        // ---------- Brightness Slider (Live + Linked) ----------
                        PanelSeparator {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected && root.brightnessAvailable
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected && root.brightnessAvailable
                            width: parent.width
                            spacing: Style.space(6)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(brHeader.implicitHeight, brVal.implicitHeight)

                                PanelSectionHeader {
                                    id: brHeader
                                    text: "BRIGHTNESS"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Button {
                                    visible: root.canLinkBrightness
                                    anchors.right: brVal.left
                                    anchors.rightMargin: Style.space(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.linkBrightness ? "Linked" : "Single"
                                    iconText: root.linkBrightness ? "󰌷" : "󰌸"
                                    fontSize: Style.font.caption
                                    foreground: root.fg
                                    accent: root.accentColor
                                    fontFamily: root.uiFontFamily
                                    bordered: true
                                    selected: root.linkBrightness
                                    horizontalPadding: Style.space(7)
                                    verticalPadding: Style.space(2)
                                    onClicked: root.linkBrightness = !root.linkBrightness
                                }

                                PlainText {
                                    id: brVal
                                    text: Math.round(brSlider.dragging ? brSlider.liveValue : root.brightnessPercent) + "%"
                                    color: root.dimFg
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            CursorSurface {
                                id: brRow
                                width: parent.width
                                height: brSlider.implicitHeight + Style.spacing.controlGap
                                hasCursor: root.cursorActive && root.focusSection === "brightness" && root.selectedIndex === -1
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(brRow)
                                foreground: root.fg
                                outline: true

                                PanelSlider {
                                    id: brSlider
                                    bar: root.bar
                                    anchors.fill: parent
                                    anchors.leftMargin: Style.space(6)
                                    anchors.rightMargin: Style.space(6)
                                    minimum: 1
                                    maximum: 100
                                    step: 1
                                    integer: true
                                    value: root.brightnessPercent
                                    onMoved: function(v) {
                                        root.pendingLiveBrightness = Math.round(v)
                                        brightnessDragDebounce.restart()
                                    }
                                    onReleased: function(v) {
                                        brightnessDragDebounce.stop()
                                        root.pendingLiveBrightness = -1
                                        if (root.activeLiveMonitor) {
                                            root.svc("setLiveBrightness", root.activeLiveMonitor.name, Math.round(v), root.linkBrightness)
                                        }
                                    }
                                }

                                HoverHandler {
                                    onHoveredChanged: if (hovered) root.pointAt("brightness", -1)
                                }
                            }
                        }

                        // ---------- Orientation (0° / 90° / 180° / 270°) ----------
                        PanelSeparator {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected
                            foreground: root.fg
                        }

                        OrientationSection {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected
                            currentTransform: root.activeLiveMonitor ? (Number(root.activeLiveMonitor.transform) || 0) : 0
                            busy: root.actionBusy
                            verticalWallpaperEnabled: root.verticalWallpaper
                            verticalImageCount: root.verticalWallpaperCount
                            verticalFolderPath: root.verticalWallpaperFolder
                            fg: root.fg
                            dimFg: root.dimFg
                            accentColor: root.accentColor
                            uiFontFamily: root.uiFontFamily
                            cursorActive: root.cursorActive
                            focusSection: root.focusSection
                            selectedIndex: root.selectedIndex
                            onRotationSelected: function(degrees) {
                                if (root.activeLiveMonitor) root.setRotation(root.activeLiveMonitor.name, degrees)
                            }
                            onHoveredItem: function(section, index) { root.pointAt(section, index) }
                            onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                        }

                        // ---------- Text Size ----------
                        PanelSeparator {
                            visible: root.activeTab === "display"
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "display"
                            width: parent.width
                            spacing: Style.space(6)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(textSizeHeader.implicitHeight, textSizePx.implicitHeight)

                                PanelSectionHeader {
                                    id: textSizeHeader
                                    text: "TEXT SIZE"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                PlainText {
                                    id: textSizePx
                                    text: (textSizeSlider.dragging
                                        ? root.textSizeStops[Math.round(textSizeSlider.liveValue)]
                                        : root.displayedTextPx()) + "px"
                                    color: root.dimFg
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            CursorSurface {
                                id: textSizeRow
                                width: parent.width
                                height: textSizeSlider.implicitHeight + Style.spacing.controlGap
                                hasCursor: root.cursorActive && root.focusSection === "textsize" && root.selectedIndex === -1
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(textSizeRow)
                                foreground: root.fg
                                outline: true

                                PanelSlider {
                                    id: textSizeSlider
                                    bar: root.bar
                                    anchors.fill: parent
                                    anchors.leftMargin: Style.space(6)
                                    anchors.rightMargin: Style.space(6)
                                    minimum: 0
                                    maximum: root.textSizeStops.length - 1
                                    step: 1
                                    integer: true
                                    tickCount: root.textSizeStops.length
                                    value: root.currentTextIndex()
                                    onReleased: function(v) { root.applyTextSizeStop(v) }
                                }

                                HoverHandler {
                                    onHoveredChanged: if (hovered) root.pointAt("textsize", -1)
                                }
                            }
                        }

                        // ---------- Scale ----------
                        PanelSeparator {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeScales.length > 0
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeScales.length > 0
                            width: parent.width
                            spacing: Style.space(6) + panelColumn.sliderInset
                            bottomPadding: panelColumn.sliderInset

                            PanelSectionHeader {
                                text: "SCALE"
                                foreground: root.fg
                                fontFamily: root.uiFontFamily
                            }

                            Grid {
                                id: scaleGrid
                                width: parent.width
                                columns: Math.max(1, root.activeScales.length)
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Repeater {
                                    model: root.activeScales

                                    Button {
                                        id: scalePill
                                        required property string modelData
                                        required property int index

                                        width: scaleGrid.cellWidth
                                        text: root.activeLiveMonitor
                                            ? DisplayModel.cleanScale(modelData, root.activeLiveMonitor.width, root.activeLiveMonitor.height) + "x"
                                            : modelData + "x"
                                        fontSize: Style.font.caption
                                        foreground: root.fg
                                        fontFamily: root.uiFontFamily
                                        horizontalPadding: Style.spacing.sm
                                        verticalPadding: Style.spacing.controlPaddingY
                                        bordered: true
                                        active: root.activeScaleIndex === index
                                        hasCursor: root.cursorActive && root.focusSection === "scale" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(scalePill)

                                        onClicked: if (root.activeLiveMonitor) root.setScale(root.activeLiveMonitor.name, modelData)
                                        onHovered: function(h) { if (h) root.pointAt("scale", index) }
                                    }
                                }
                            }
                        }

                        // ---------- Resolution ----------
                        PanelSeparator {
                            visible: root.activeTab === "display" && root.showResolutionSection
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "display" && root.showResolutionSection
                            width: parent.width
                            spacing: Style.space(6) + panelColumn.sliderInset
                            bottomPadding: panelColumn.sliderInset

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(resHeader.implicitHeight, resTrailingRow.implicitHeight)

                                PanelSectionHeader {
                                    id: resHeader
                                    text: "RESOLUTION"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Row {
                                    id: resTrailingRow
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Style.space(8)

                                    PlainText {
                                        text: root.activeLiveMonitor
                                            ? (root.activeLiveMonitor.width + "×" + root.activeLiveMonitor.height)
                                            : ""
                                        color: root.dimFg
                                        font.pixelSize: Style.font.caption
                                        font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        visible: root.activeResolutions.length > root.activeResolutionPills.length || root.activeResolutionPills.length <= 1
                                        text: "All " + root.chevronGlyph
                                        color: allResMouse.containsMouse ? root.accentColor : root.dimFg
                                        font.pixelSize: Style.font.caption
                                        font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter

                                        MouseArea {
                                            id: allResMouse
                                            anchors.fill: parent
                                            anchors.margins: -Style.space(4)
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.navigateTo("selectResolution")
                                        }
                                    }
                                }
                            }

                            Grid {
                                id: resolutionGrid
                                visible: root.activeResolutionPills.length > 1
                                width: parent.width
                                columns: Math.max(1, root.activeResolutionPills.length)
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Repeater {
                                    model: root.activeResolutionPills

                                    Button {
                                        id: resPill
                                        required property string modelData
                                        required property int index

                                        readonly property string curRes: root.activeLiveMonitor
                                            ? (root.activeLiveMonitor.width + "x" + root.activeLiveMonitor.height)
                                            : ""

                                        width: resolutionGrid.cellWidth
                                        text: DisplayModel.resolutionLabel(modelData)
                                        fontSize: Style.font.caption
                                        foreground: root.fg
                                        fontFamily: root.uiFontFamily
                                        horizontalPadding: Style.spacing.sm
                                        verticalPadding: Style.spacing.controlPaddingY
                                        bordered: true
                                        active: curRes === modelData
                                        hasCursor: root.cursorActive && root.focusSection === "resolution" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(resPill)

                                        onClicked: root.selectResolutionString(modelData)
                                        onHovered: function(h) { if (h) root.pointAt("resolution", index) }
                                    }
                                }
                            }
                        }

                        // ---------- 15-Second Safety Revert Banner (smooth collapse) ----------
                        Item {
                            id: revertBannerClip
                            width: parent.width
                            clip: height < revertBannerSurface.implicitHeight
                            visible: height > 0
                            height: root.awaitingRevertConfirmation ? revertBannerSurface.implicitHeight : 0
                            opacity: root.awaitingRevertConfirmation ? 1 : 0

                            Behavior on height {
                                NumberAnimation {
                                    duration: Style.duration(180)
                                    easing.type: Easing.Bezier
                                    easing.bezierCurve: Style.easeOut
                                }
                            }
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Style.duration(160)
                                    easing.type: Easing.OutCubic
                                }
                            }

                            BorderSurface {
                                id: revertBannerSurface
                                width: parent.width
                                implicitHeight: revertBannerCol.implicitHeight + Style.space(20)
                                radius: Style.cornerRadius
                                color: Util.alpha(Commons.Color.warning, 0.12)
                                borderSpec: Border.controlSpec("normal", Commons.Color.warning, Commons.Color.warning)

                                Column {
                                    id: revertBannerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Style.space(10)
                                    spacing: Style.space(10)

                                    Row {
                                        width: parent.width
                                        spacing: Style.space(8)

                                        PlainText {
                                            id: revertWarnGlyph
                                            text: "󰀦"
                                            color: Commons.Color.warning
                                            font.pixelSize: Style.font.title
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        Column {
                                            width: parent.width - revertWarnGlyph.implicitWidth - parent.spacing
                                            spacing: Style.space(2)

                                            PlainText {
                                                width: parent.width
                                                text: "Keep new resolution?"
                                                font.pixelSize: Style.font.body
                                                font.bold: true
                                            }

                                            PlainText {
                                                width: parent.width
                                                text: "Reverting in " + root.revertCountdown + "s if not confirmed..."
                                                color: Commons.Color.warning
                                                font.pixelSize: Style.font.caption
                                            }
                                        }
                                    }

                                    Row {
                                        anchors.right: parent.right
                                        spacing: Style.spacing.md

                                        Button {
                                            id: keepResBtn
                                            text: "Keep Changes"
                                            fontSize: Style.font.caption
                                            foreground: root.fg
                                            fontFamily: root.uiFontFamily
                                            bordered: true
                                            selected: true
                                            hasCursor: root.cursorActive && root.focusSection === "revert" && root.selectedIndex === 0
                                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(keepResBtn)
                                            onHovered: function(h) { if (h) root.pointAt("revert", 0) }
                                            onClicked: root.confirmKeepResolution()
                                        }

                                        Button {
                                            id: revertResBtn
                                            text: "Revert"
                                            fontSize: Style.font.caption
                                            foreground: Commons.Color.urgent
                                            accent: Commons.Color.urgent
                                            fontFamily: root.uiFontFamily
                                            bordered: true
                                            hasCursor: root.cursorActive && root.focusSection === "revert" && root.selectedIndex === 1
                                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(revertResBtn)
                                            onHovered: function(h) { if (h) root.pointAt("revert", 1) }
                                            onClicked: root.revertResolution()
                                        }
                                    }
                                }
                            }
                        }

                        // ---------- Refresh Rate ----------
                        PanelSeparator {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeRefreshModes.length > 0
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null && root.isActiveConnected && root.activeRefreshModes.length > 0
                            width: parent.width
                            spacing: Style.space(6) + panelColumn.sliderInset
                            bottomPadding: panelColumn.sliderInset

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(refreshHeader.implicitHeight, refreshLiveValue.implicitHeight)

                                PanelSectionHeader {
                                    id: refreshHeader
                                    text: "REFRESH RATE"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                PlainText {
                                    id: refreshLiveValue
                                    text: {
                                        var p = DisplayModel.parseMode(root.activeCurrentMode)
                                        return p ? DisplayModel.formatRefreshRate(p.refreshRate) : ""
                                    }
                                    color: root.dimFg
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Grid {
                                id: refreshGrid
                                width: parent.width
                                columns: Math.max(1, Math.min(4, root.activeRefreshModes.length))
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Repeater {
                                    model: root.activeRefreshModes

                                    Button {
                                        id: hzPill
                                        required property var modelData
                                        required property int index

                                        width: refreshGrid.cellWidth
                                        text: root.formatChipRate(modelData)
                                        fontSize: Style.font.caption
                                        foreground: root.fg
                                        fontFamily: root.uiFontFamily
                                        horizontalPadding: Style.spacing.sm
                                        verticalPadding: Style.spacing.controlPaddingY
                                        bordered: true
                                        active: root.isCurrentMode(modelData)
                                        hasCursor: root.cursorActive && root.focusSection === "refresh" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(hzPill)

                                        onClicked: root.selectMode(modelData)
                                        onHovered: function(h) { if (h) root.pointAt("refresh", index) }
                                    }
                                }
                            }

                            // Manual override banner (smooth collapse)
                            Item {
                                id: overrideBannerClip
                                width: parent.width
                                clip: height < overrideBannerSurface.implicitHeight
                                visible: height > 0
                                height: root.hasActiveManualOverride ? overrideBannerSurface.implicitHeight : 0
                                opacity: root.hasActiveManualOverride ? 1 : 0

                                Behavior on height {
                                    NumberAnimation {
                                        duration: Style.duration(180)
                                        easing.type: Easing.Bezier
                                        easing.bezierCurve: Style.easeOut
                                    }
                                }
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Style.duration(160)
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                BorderSurface {
                                    id: overrideBannerSurface
                                    width: parent.width
                                    implicitHeight: overrideBannerCol.implicitHeight + Style.space(14)
                                    radius: Style.cornerRadius
                                    color: Style.selectedFillFor(root.fg, root.accentColor)
                                    borderSpec: Border.controlSpec("selected", root.fg, root.accentColor)

                                    Column {
                                        id: overrideBannerCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: Style.space(10)
                                        anchors.rightMargin: Style.space(8)
                                        spacing: Style.space(8)

                                        Row {
                                            id: overrideBannerRow
                                            width: parent.width
                                            spacing: Style.space(6)

                                            PlainText {
                                                id: overrideIcon
                                                text: (root.activeManualOverride && (Number(root.activeManualOverride.expiresAt) || 0) > 0) ? "󰔛" : "󰒲"
                                                color: root.accentColor
                                                font.pixelSize: Style.font.body
                                                anchors.verticalCenter: parent.verticalCenter
                                            }

                                            PlainText {
                                                width: parent.width - overrideIcon.implicitWidth - overrideSaveBtn.implicitWidth - overrideResetBtn.implicitWidth - parent.spacing * 3
                                                text: root.overrideBannerLabel()
                                                color: root.fg
                                                font.pixelSize: Style.font.caption
                                                wrapMode: Text.WordWrap
                                                anchors.verticalCenter: parent.verticalCenter
                                            }

                                            PanelActionButton {
                                                id: overrideSaveBtn
                                                iconText: "󰆓"
                                                tooltipText: "Save as " + ProfileModel.tierDisplayLabel(root.activePowerTier) + " default"
                                                foreground: root.fg
                                                hoverColor: root.accentColor
                                                fontFamily: root.uiFontFamily
                                                anchors.verticalCenter: parent.verticalCenter
                                                hasCursor: root.cursorActive && root.focusSection === "override" && root.selectedIndex === 0
                                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(overrideSaveBtn)
                                                onHovered: function(h) { if (h) root.pointAt("override", 0) }
                                                onClicked: root.promoteActiveOverride()
                                            }

                                            PanelActionButton {
                                                id: overrideResetBtn
                                                iconText: "󰑓"
                                                tooltipText: "Reset to active profile"
                                                foreground: root.fg
                                                hoverColor: root.accentColor
                                                fontFamily: root.uiFontFamily
                                                anchors.verticalCenter: parent.verticalCenter
                                                hasCursor: root.cursorActive && root.focusSection === "override" && root.selectedIndex === 1
                                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(overrideResetBtn)
                                                onHovered: function(h) { if (h) root.pointAt("override", 1) }
                                                onClicked: root.clearActiveOverride()
                                            }
                                        }

                                        Grid {
                                            id: overrideDurationGrid
                                            width: parent.width
                                            columns: ProfileModel.OVERRIDE_DURATION_OPTIONS.length
                                            spacing: Style.spacing.xs
                                            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                            Repeater {
                                                model: ProfileModel.OVERRIDE_DURATION_OPTIONS

                                                Button {
                                                    id: durPill
                                                    required property var modelData
                                                    required property int index

                                                    readonly property bool isCurrentDur: {
                                                        var ov = root.activeManualOverride
                                                        if (!ov) return false
                                                        var d = Number(ov.durationMinutes) || 0
                                                        return modelData.value === 0 ? ((Number(ov.expiresAt) || 0) <= 0) : (d === modelData.value && (Number(ov.expiresAt) || 0) > 0)
                                                    }

                                                    width: overrideDurationGrid.cellWidth
                                                    text: modelData.label
                                                    fontSize: Math.max(9, Style.font.caption - 1)
                                                    foreground: root.fg
                                                    accent: root.accentColor
                                                    fontFamily: root.uiFontFamily
                                                    horizontalPadding: Style.space(4)
                                                    verticalPadding: Style.space(3)
                                                    bordered: true
                                                    selected: isCurrentDur
                                                    hasCursor: root.cursorActive && root.focusSection === "override" && root.selectedIndex === (2 + index)
                                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(durPill)
                                                    onHovered: function(h) { if (h) root.pointAt("override", 2 + index) }
                                                    onClicked: root.setActiveOverrideDuration(modelData.value)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Fullscreen Boost / Preset Lock status banner
                            BorderSurface {
                                visible: !root.hasActiveManualOverride && (root.activeFullscreenBoostInfo !== null || root.activePresetLockName !== "")
                                width: parent.width
                                implicitHeight: lockBannerRow.implicitHeight + Style.space(10)
                                radius: Style.cornerRadius
                                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.08)
                                borderSpec: Border.controlSpec("normal", root.fg, root.accentColor)

                                Row {
                                    id: lockBannerRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: Style.space(10)
                                    anchors.rightMargin: Style.space(6)
                                    spacing: Style.space(8)

                                    PlainText {
                                        id: lockBannerIcon
                                        text: root.activeFullscreenBoostInfo !== null ? "󰊴" : "󰌾"
                                        color: root.accentColor
                                        font.pixelSize: Style.font.body
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        width: parent.width - lockBannerIcon.implicitWidth - (unlockPresetBtn.visible ? unlockPresetBtn.implicitWidth + parent.spacing : 0) - parent.spacing
                                        text: root.activeFullscreenBoostInfo !== null
                                            ? (root.activeFullscreenBoostInfo.isGame ? "Game boost active · max Hz" : "Fullscreen boost active · max Hz")
                                            : ("Locked by \"" + root.activePresetLockName + "\" preset")
                                        color: root.fg
                                        font.pixelSize: Style.font.caption
                                        wrapMode: Text.WordWrap
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PanelActionButton {
                                        id: unlockPresetBtn
                                        visible: root.activeFullscreenBoostInfo === null && root.activePresetLockName !== ""
                                        iconText: "󰌿"
                                        tooltipText: "Unlock preset Hz/VRR"
                                        foreground: root.fg
                                        hoverColor: root.accentColor
                                        fontFamily: root.uiFontFamily
                                        anchors.verticalCenter: parent.verticalCenter
                                        onClicked: root.svc("clearPresetLock", false)
                                    }
                                }
                            }
                        }

                        // ---------- Power Profiles & Auto-Switch Hint ----------
                        PanelSeparator {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "display" && root.activeConfiguredMonitor !== null
                            width: parent.width
                            spacing: Style.space(8)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(profilesHeader.implicitHeight, profileHeaderControls.implicitHeight)

                                PanelSectionHeader {
                                    id: profilesHeader
                                    text: "POWER PROFILES"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Row {
                                    id: profileHeaderControls
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(4)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Style.space(8)

                                    ToggleSwitch {
                                        id: autoSwitchToggle
                                        checked: root.activeConfiguredMonitor ? root.activeConfiguredMonitor.enabled : false
                                        trackHeight: Math.round(Style.font.caption * 1.25)
                                        cursorPad: Style.space(3)
                                        hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 3
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(autoSwitchToggle)
                                        foreground: root.fg
                                        anchors.verticalCenter: parent.verticalCenter
                                        onHovered: function(h) { if (h) root.pointAt("profiles", 3) }
                                        onToggled: root.toggleActiveMonitorEnabled()
                                    }

                                    PanelActionButton {
                                        id: removeMonBtn
                                        visible: !root.isActiveConnected || root.configuredMonitors.length > 1
                                        iconText: "󰆴"
                                        tooltipText: "Remove " + root.activeMonitorName
                                        foreground: root.dimFg
                                        hoverColor: Commons.Color.urgent
                                        fontFamily: root.uiFontFamily
                                        anchors.verticalCenter: parent.verticalCenter
                                        onClicked: root.removeActiveMonitor()
                                    }
                                }
                            }

                            Grid {
                                id: profilePillRow
                                width: parent.width
                                columns: 3
                                spacing: Style.spacing.xs

                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Button {
                                    id: acProfileBtn
                                    width: profilePillRow.cellWidth
                                    iconText: "󰚥"
                                    iconSize: Style.font.body
                                    text: root.formatProfilePillText(
                                        "Power",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acVrr : null,
                                        "Unset"
                                    )
                                    fontSize: Style.font.caption
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.spacing.sm
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.activePowerTier === "ac" && (root.activeConfiguredMonitor && root.activeConfiguredMonitor.enabled)
                                    hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 0
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(acProfileBtn)
                                    tooltipText: root.formatProfileTooltip(
                                        "Power (AC)",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.acVrr : null,
                                        "Unset"
                                    )
                                    onHovered: function(h) { if (h) root.pointAt("profiles", 0) }
                                    onClicked: root.navigateTo("editMode", "ac")
                                }

                                Button {
                                    id: batteryProfileBtn
                                    width: profilePillRow.cellWidth
                                    iconText: "󰂁"
                                    iconSize: Style.font.body
                                    text: root.formatProfilePillText(
                                        "Battery",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryVrr : null,
                                        "Unset"
                                    )
                                    fontSize: Style.font.caption
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.spacing.sm
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.activePowerTier === "battery" && (root.activeConfiguredMonitor && root.activeConfiguredMonitor.enabled)
                                    hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 1
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(batteryProfileBtn)
                                    tooltipText: root.formatProfileTooltip(
                                        "Battery",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.batteryVrr : null,
                                        "Unset"
                                    )
                                    onHovered: function(h) { if (h) root.pointAt("profiles", 1) }
                                    onClicked: root.navigateTo("editMode", "battery")
                                }

                                Button {
                                    id: lowBatteryProfileBtn
                                    width: profilePillRow.cellWidth
                                    iconText: "󰂃"
                                    iconSize: Style.font.body
                                    text: root.formatProfilePillText(
                                        root.lowBatteryThreshold > 0 ? ("≤" + root.lowBatteryThreshold + "%") : "Low",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryVrr : null,
                                        "Off"
                                    )
                                    fontSize: Style.font.caption
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.spacing.sm
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.activePowerTier === "lowBattery" &&
                                        root.activeConfiguredMonitor !== null &&
                                        root.activeConfiguredMonitor.enabled &&
                                        root.activeConfiguredMonitor.lowBatteryMode !== ""
                                    hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 2
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(lowBatteryProfileBtn)
                                    tooltipText: root.formatProfileTooltip(
                                        "Low Battery (≤" + root.lowBatteryThreshold + "%)",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryMode : "",
                                        root.activeConfiguredMonitor ? root.activeConfiguredMonitor.lowBatteryVrr : null,
                                        "Same as Battery"
                                    )
                                    onHovered: function(h) { if (h) root.pointAt("profiles", 2) }
                                    onClicked: root.navigateTo("editMode", "lowBattery")
                                }
                            }

                            // Explanatory hint text for battery vs. power refresh rate switching
                            PlainText {
                                width: parent.width
                                text: root.powerHintText()
                                color: root.dimFg
                                font.pixelSize: Style.font.caption
                                wrapMode: Text.WordWrap
                            }

                            Toggle {
                                id: brightnessMemoryToggle
                                width: parent.width
                                label: "Remember brightness"
                                description: "Restore last brightness per power source"
                                checked: root.activeConfiguredMonitor ? root.activeConfiguredMonitor.brightnessMemory : false
                                foreground: root.fg
                                accent: root.accentColor
                                fontFamily: root.uiFontFamily
                                titleSize: Style.font.caption
                                hasCursor: root.cursorActive && root.focusSection === "profiles" && root.selectedIndex === 4
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(brightnessMemoryToggle)
                                onHovered: function(h) { if (h) root.pointAt("profiles", 4) }
                                onClicked: root.toggleActiveBrightnessMemory()
                            }

                            Toggle {
                                id: nightlightQuickToggle
                                visible: root.nightlightService !== null
                                width: parent.width
                                label: "Night Light"
                                description: root.nightlightEnabled
                                    ? ("Warm filter active · " + Math.round(nlTempSlider.dragging ? nlTempSlider.liveValue : root.nightlightTemp) + " K")
                                    : (root.nightlightAuto === "off" ? "Off" : ("Auto on " + (root.nightlightAuto === "lowBattery" ? "Low Battery" : "Battery")))
                                checked: root.nightlightEnabled
                                foreground: root.fg
                                accent: root.accentColor
                                fontFamily: root.uiFontFamily
                                titleSize: Style.font.caption
                                hasCursor: root.cursorActive && root.focusSection === "nightlight" && root.selectedIndex === 0
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(nightlightQuickToggle)
                                onHovered: function(h) { if (h) root.pointAt("nightlight", 0) }
                                onClicked: root.svc("toggleNightlight")
                            }

                            CursorSurface {
                                id: nlTempRow
                                visible: root.nightlightService !== null && root.nightlightEnabled
                                width: parent.width
                                height: nlTempSlider.implicitHeight + Style.spacing.controlGap
                                hasCursor: root.cursorActive && root.focusSection === "nightlightTemp" && root.selectedIndex === -1
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(nlTempRow)
                                foreground: root.fg
                                outline: true

                                PanelSlider {
                                    id: nlTempSlider
                                    bar: root.bar
                                    anchors.fill: parent
                                    anchors.leftMargin: Style.space(6)
                                    anchors.rightMargin: Style.space(6)
                                    minimum: 2500
                                    maximum: 6000
                                    step: 100
                                    integer: true
                                    value: root.nightlightTemp
                                    onMoved: function(v) {
                                        root.pendingNightlightTemp = Math.round(v)
                                        nightlightTempDebounce.restart()
                                    }
                                    onReleased: function(v) {
                                        nightlightTempDebounce.stop()
                                        root.pendingNightlightTemp = -1
                                        root.svc("setNightlightTemp", Math.round(v))
                                    }
                                }

                                HoverHandler {
                                    onHoveredChanged: if (hovered) root.pointAt("nightlightTemp", -1)
                                }
                            }

                            // Disconnected notice when viewing an unplugged monitor
                            PlainText {
                                visible: !root.isActiveConnected
                                width: parent.width
                                text: "Display is disconnected. Profiles will apply automatically when reconnected."
                                color: Commons.Color.warning
                                font.pixelSize: Style.font.caption
                                wrapMode: Text.WordWrap
                            }
                        }

                        // ---------- Project Cards (Layout Tab) ----------
                        PanelSeparator {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null
                            width: parent.width
                            spacing: Style.space(8)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(projectHeader.implicitHeight, projectOverlayBtn.implicitHeight)

                                PanelSectionHeader {
                                    id: projectHeader
                                    text: "PROJECT"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Button {
                                    id: projectOverlayBtn
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconText: "󰍺"
                                    text: "Fullscreen"
                                    fontSize: Style.font.caption
                                    foreground: root.dimFg
                                    accent: root.accentColor
                                    fontFamily: root.uiFontFamily
                                    horizontalPadding: Style.space(8)
                                    verticalPadding: Style.space(2)
                                    bordered: true
                                    onClicked: {
                                        root.close()
                                        root.svc("projectPress")
                                    }
                                }
                            }

                            LayoutCards {
                                width: parent.width
                                big: false
                                canSwitch: root.projectionInfo.canSwitch
                                current: root.projectionInfo.mode
                                side: root.projectionInfo.side
                                cursorIndex: (root.cursorActive && root.focusSection === "projectCards") ? root.selectedIndex : -1
                                sideCursorIndex: (root.cursorActive && root.focusSection === "projectSides") ? root.selectedIndex : -1
                                foreground: root.fg
                                accent: root.accentColor
                                fontFamily: root.uiFontFamily
                                onCardHovered: function(idx) { root.pointAt("projectCards", idx) }
                                onSideHovered: function(idx) { root.pointAt("projectSides", idx) }
                                onLayoutChosen: function(mode) { root.applyProjectionMode(mode, root.projectionInfo.side) }
                                onSideChosen: function(s) { root.applyProjectionMode("extend", s) }
                            }
                        }

                        // ---------- Layout ----------
                        PanelSeparator {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null && root.layoutShown
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null && root.layoutShown
                            width: parent.width
                            spacing: Style.space(6)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(layoutHeader.implicitHeight, mirrorRow.visible ? mirrorRow.implicitHeight : 0)

                                PanelSectionHeader {
                                    id: layoutHeader
                                    text: "LAYOUT"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Row {
                                    id: mirrorRow
                                    visible: root.mirrorAvailable
                                    spacing: Style.space(14)
                                    anchors.right: parent.right
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter

                                    MirrorLink { mode: "mirror"; modeIndex: 0 }
                                    MirrorLink { mode: "extend"; modeIndex: 1 }
                                }
                            }

                            Item {
                                id: layoutRow
                                readonly property bool hasCursor: root.layoutMovable && root.cursorActive && root.focusSection === "layout"
                                width: parent.width
                                height: layoutMap.implicitHeight + panelColumn.sliderInset * 2
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(layoutRow)

                                LayoutMap {
                                    id: layoutMap
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: Style.space(6)
                                    anchors.rightMargin: Style.space(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: implicitHeight
                                    hasCursor: layoutRow.hasCursor
                                    shownRects: root.shownRects
                                    mirroredBy: root.mirroredBy
                                    monitorNumbers: root.monitorNumbers
                                    layoutMovable: root.layoutMovable
                                    hasPendingRects: !!root.pendingRects
                                    activeMonitorName: root.activeLiveMonitor ? root.activeLiveMonitor.name : ""
                                    fg: root.fg
                                    accentColor: root.accentColor
                                    uiFontFamily: root.uiFontFamily
                                    onRotateRequested: function(name, sourceItem, x, y) {
                                        root.openRotateMenu(name, sourceItem, x, y)
                                    }
                                    onLayoutDropped: function(name, x, y, snap) {
                                        root.dropLayout(name, x, y, snap)
                                    }
                                    onMonitorClicked: function(name) {
                                        for (let c = 0; c < root.configuredMonitors.length; c++) {
                                            let entry = root.configuredMonitors[c]
                                            let live = root.matchedLiveById[entry.id]
                                            if ((live && live.name === name) || entry.name === name) {
                                                root.activeMonitorId = entry.id
                                                break
                                            }
                                        }
                                    }
                                }

                                HoverHandler {
                                    enabled: root.layoutMovable
                                    onHoveredChanged: if (hovered) root.pointAt("layout", 0)
                                }

                                HoverHandler { id: layoutHover }
                            }

                            PlainText {
                                readonly property bool shown: layoutHover.hovered || (root.cursorActive &&
                                    (root.focusSection === "layout" || (!root.layoutMovable && root.focusSection === "mirror")))
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: root.layoutMovable
                                    ? "Drag to arrange · Right-click to rotate · Ctrl+arrows"
                                    : "Right-click or press R to rotate"
                                color: Qt.darker(root.fg, 1.55)
                                font.pixelSize: Style.font.caption
                                opacity: shown ? 1 : 0
                            }
                        }

                        // ---------- Quick Screen Actions & Edge Crossing (Layout Tab) ----------
                        PanelSeparator {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null && root.isActiveConnected
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null && root.isActiveConnected
                            width: parent.width
                            spacing: Style.space(8)

                            PanelSectionHeader {
                                text: "SCREEN ACTIONS"
                                foreground: root.fg
                                fontFamily: root.uiFontFamily
                            }

                            Grid {
                                id: screenActionsGrid
                                width: parent.width
                                columns: root.screenActionsList.length
                                spacing: Style.spacing.xs
                                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                                Repeater {
                                    model: root.screenActionsList

                                    delegate: Button {
                                        id: scrActBtn
                                        required property var modelData
                                        required property int index

                                        width: screenActionsGrid.cellWidth
                                        iconText: modelData.icon
                                        text: modelData.label
                                        fontSize: Style.font.caption
                                        foreground: root.fg
                                        accent: root.accentColor
                                        fontFamily: root.uiFontFamily
                                        horizontalPadding: Style.space(6)
                                        verticalPadding: Style.space(5)
                                        bordered: true
                                        hasCursor: root.cursorActive && root.focusSection === "screenActions" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(scrActBtn)
                                        onHovered: function(h) { if (h) root.pointAt("screenActions", index) }
                                        onClicked: root.runScreenAction(modelData.id)
                                    }
                                }
                            }

                            Column {
                                visible: root.layoutMovable
                                width: parent.width
                                spacing: Style.space(6)

                                PanelSectionHeader {
                                    text: "CURSOR AT EDGES"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                }

                                Grid {
                                    id: edgeModeGrid
                                    width: parent.width
                                    columns: 2
                                    spacing: Style.spacing.xs
                                    readonly property real cellWidth: (width - spacing) / 2

                                    Repeater {
                                        model: [
                                            { cross: false, label: "Stops at edge" },
                                            { cross: true, label: "Crosses over" }
                                        ]

                                        delegate: Button {
                                            id: edgePill
                                            required property var modelData
                                            required property int index

                                            width: edgeModeGrid.cellWidth
                                            text: modelData.label
                                            selected: root.cursorEdgeCrossing === modelData.cross
                                            fontSize: Style.font.caption
                                            foreground: root.fg
                                            accent: root.accentColor
                                            fontFamily: root.uiFontFamily
                                            bordered: true
                                            hasCursor: root.cursorActive && root.focusSection === "edges" && root.selectedIndex === index
                                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(edgePill)
                                            onHovered: function(h) { if (h) root.pointAt("edges", index) }
                                            onClicked: root.svc("setCursorEdgeCrossing", modelData.cross)
                                        }
                                    }
                                }
                            }
                        }

                        // ---------- Empty state if no monitor configured ----------
                        PanelSeparator {
                            visible: root.configuredMonitors.length === 0
                            foreground: root.fg
                        }

                        Column {
                            width: parent.width
                            visible: root.configuredMonitors.length === 0
                            spacing: Style.space(10)

                            PlainText {
                                width: parent.width
                                text: "No monitors currently configured."
                                color: root.dimFg
                                font.pixelSize: Style.font.bodySmall
                            }

                            Button {
                                id: emptyAddBtn
                                width: parent.width
                                iconText: "󰐕"
                                text: "Add Discovered Monitor"
                                foreground: root.fg
                                fontFamily: root.uiFontFamily
                                bordered: true
                                hasCursor: root.cursorActive && root.focusSection === "empty" && root.selectedIndex === 0
                                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(emptyAddBtn)
                                onHovered: function(h) { if (h) root.pointAt("empty", 0) }
                                onClicked: root.navigateTo("addMonitor")
                            }
                        }

                        // ---------- Layout Presets ----------
                        PanelSeparator {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null
                            foreground: root.fg
                        }

                        Column {
                            visible: root.activeTab === "layout" && root.activeConfiguredMonitor !== null
                            width: parent.width
                            spacing: Style.space(6)

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(presetsHeader.implicitHeight, presetsMetaText.implicitHeight)

                                PanelSectionHeader {
                                    id: presetsHeader
                                    text: "PRESETS"
                                    foreground: root.fg
                                    fontFamily: root.uiFontFamily
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                PlainText {
                                    id: presetsMetaText
                                    text: root.presetBusy
                                        ? "APPLYING…"
                                        : (root.activePresetName !== ""
                                            ? (root.activePresetName.toUpperCase() + " ACTIVE")
                                            : "UNSAVED LAYOUT")
                                    color: root.presetBusy
                                        ? root.dimFg
                                        : (root.activePresetName !== "" ? root.selectedColor : root.dimFg)
                                    font.pixelSize: Style.font.caption
                                    font.bold: true
                                    font.letterSpacing: 1.0
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Flow {
                                id: presetsFlow
                                width: parent.width
                                spacing: Style.spacing.xs
                                opacity: root.presetBusy ? 0.55 : 1.0

                                Repeater {
                                    model: root.matchingPresets

                                    delegate: Button {
                                        id: presetChip
                                        required property var modelData
                                        required property int index

                                        text: modelData.name
                                        selected: root.activePresetName !== "" &&
                                            root.activePresetName.toLowerCase() === String(modelData.name || "").toLowerCase()
                                        foreground: root.fg
                                        accent: root.accentColor
                                        fontFamily: root.uiFontFamily
                                        fontSize: Style.font.bodySmall
                                        horizontalPadding: Style.space(10)
                                        verticalPadding: Style.space(5)
                                        bordered: true
                                        enabled: !root.presetBusy
                                        hasCursor: root.cursorActive && root.focusSection === "presets" && root.selectedIndex === index
                                        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(presetChip)
                                        onHovered: function(h) { if (h) root.pointAt("presets", index) }
                                        onClicked: root.applyPresetFromUi(modelData.name)
                                    }
                                }

                                Button {
                                    id: managePresetsBtn
                                    text: "Manage"
                                    iconText: "󰒓"
                                    foreground: root.dimFg
                                    accent: root.accentColor
                                    fontFamily: root.uiFontFamily
                                    fontSize: Style.font.bodySmall
                                    horizontalPadding: Style.space(10)
                                    verticalPadding: Style.space(5)
                                    bordered: true
                                    hasCursor: root.cursorActive && root.focusSection === "presets" && root.selectedIndex === root.matchingPresets.length
                                    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(managePresetsBtn)
                                    onHovered: function(h) { if (h) root.pointAt("presets", root.matchingPresets.length) }
                                    onClicked: root.navigateTo("presets")
                                }
                            }
                        }

                        // ---------- Preferences Link ----------
                        PanelSeparator {
                            foreground: root.fg
                        }

                        CursorSurface {
                            id: prefsRow
                            width: parent.width
                            implicitHeight: prefsRowContent.implicitHeight + Style.space(12)
                            foreground: root.fg
                            accent: root.accentColor
                            hasCursor: root.cursorActive && root.focusSection === "preferences" && root.selectedIndex === 0
                            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(prefsRow)

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.pointAt("preferences", 0)
                                onClicked: root.navigateTo("preferences")
                            }

                            Item {
                                id: prefsRowContent
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Style.space(8)
                                anchors.rightMargin: Style.space(8)
                                anchors.verticalCenter: parent.verticalCenter
                                implicitHeight: Math.max(prefsLabel.implicitHeight, prefsTrailing.implicitHeight)

                                Row {
                                    spacing: Style.space(8)
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter

                                    PlainText {
                                        text: "󰒓"
                                        font.pixelSize: Style.font.body
                                        color: root.dimFg
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        id: prefsLabel
                                        text: "Preferences"
                                        font.pixelSize: Style.font.bodySmall
                                        font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                Row {
                                    id: prefsTrailing
                                    spacing: Style.space(6)
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter

                                    PlainText {
                                        text: root.preferencesSummaryText()
                                        color: root.dimFg
                                        font.pixelSize: Style.font.caption
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    PlainText {
                                        text: root.chevronGlyph
                                        color: root.dimFg
                                        font.pixelSize: Style.font.bodySmall
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }
                    }

                    /*
                     * =================================================
                     * EXTRACTED SUB-VIEWS
                     * =================================================
                     */

                    PresetsView {
                        id: presetsViewItem
                        active: root.currentView === "presets"
                        fg: root.fg
                        dimFg: root.dimFg
                        accentColor: root.accentColor
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        presetsList: root.presetsList
                        liveMonitors: root.liveForPresets
                        allLiveMonitors: root.allLiveForPresets
                        activePresetName: root.activePresetName
                        presetBusy: root.presetBusy
                        presetNameInput: root.presetNameInput
                        saveDisableInternal: root.saveDisableInternal
                        saveLockProfile: root.saveLockProfile
                        canCaptureExternalOnly: root.canCaptureExternalOnly
                        presetStatusMessage: root.presetStatusMessage
                        pendingDeletePresetName: root.pendingDeletePresetName
                        renamingPresetName: root.renamingPresetName
                        renameInput: root.renameInput
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onNameInputChanged: function(text) { root.presetNameInput = text }
                        onInputFocusChanged: function(focused) { root.presetInputFocused = focused }
                        onSaveRequested: root.savePresetFromUi()
                        onSaveDisableInternalToggled: root.saveDisableInternal = !root.saveDisableInternal
                        onSaveLockProfileToggled: root.saveLockProfile = !root.saveLockProfile
                        onApplyRequested: function(name) { root.applyPresetFromUi(name) }
                        onAutoApplyToggled: function(name, enabled) {
                            root.pendingDeletePresetName = ""
                            root.svc("setPresetAutoApply", name, enabled)
                        }
                        onRenameStarted: function(name) { root.startRenamePreset(name) }
                        onRenameTextEdited: function(text) { root.renameInput = text }
                        onRenameCommitted: function(oldName, newName) { root.commitRenamePreset(oldName, newName) }
                        onRenameCancelled: root.cancelRenamePreset()
                        onDuplicateRequested: function(name) { root.duplicatePresetFromUi(name) }
                        onDeleteRequested: function(name) {
                            root.requestDeletePreset(name)
                        }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    PreferencesView {
                        active: root.currentView === "preferences"
                        fg: root.fg
                        dimFg: root.dimFg
                        accentColor: root.accentColor
                        uiFontFamily: root.uiFontFamily
                        showHzBadge: root.showHzBadge
                        shortcutsOn: root.shortcutsOn
                        switchFeedback: root.switchFeedback
                        feedbackOptions: root.feedbackOptions
                        fullscreenBoost: root.fullscreenBoost
                        fullscreenBoostVrr: root.fullscreenBoostVrr
                        fullscreenBoostOnBattery: root.fullscreenBoostOnBattery
                        nightlightAuto: root.nightlightAuto
                        cursorEdgeCrossing: root.cursorEdgeCrossing
                        verticalOrientationRules: root.verticalOrientationRules
                        verticalWallpaper: root.verticalWallpaper
                        verticalWallpaperFolder: root.verticalWallpaperFolder
                        autoIdentifyOnOpen: root.autoIdentifyOnOpen
                        inactiveDimEnabled: root.inactiveDimEnabled
                        inactiveDimMinutes: root.inactiveDimMinutes
                        inactiveDimLevel: root.inactiveDimLevel
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onShowHzBadgeToggled: root.svc("setShowHzBadge", !root.showHzBadge)
                        onBarShortcutsToggled: root.svc("setBarShortcuts", !root.shortcutsOn)
                        onSwitchFeedbackSelected: function(mode) { root.svc("setSwitchFeedback", mode) }
                        onFullscreenBoostSelected: function(mode) { root.svc("setFullscreenBoost", mode) }
                        onFullscreenBoostVrrSelected: function(vrrValue) { root.svc("setFullscreenBoostVrr", vrrValue) }
                        onFullscreenBoostOnBatteryToggled: root.svc("setFullscreenBoostOnBattery", !root.fullscreenBoostOnBattery)
                        onNightlightAutoSelected: function(mode) { root.svc("setNightlightAuto", mode) }
                        onCursorEdgeCrossingToggled: root.svc("setCursorEdgeCrossing", !root.cursorEdgeCrossing)
                        onVerticalOrientationRulesToggled: root.svc("setVerticalOrientationRules", !root.verticalOrientationRules)
                        onVerticalWallpaperToggled: root.svc("setVerticalWallpaper", !root.verticalWallpaper)
                        onAutoIdentifyOnOpenToggled: root.svc("setAutoIdentifyOnOpen", !root.autoIdentifyOnOpen)
                        onInactiveDimEnabledToggled: root.svc("setInactiveDimEnabled", !root.inactiveDimEnabled)
                        onInactiveDimMinutesSelected: function(minutes) { root.svc("setInactiveDimMinutes", minutes) }
                        onInactiveDimLevelSelected: function(level) { root.svc("setInactiveDimLevel", level) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    EditModeView {
                        active: root.currentView === "editMode"
                        fg: root.fg
                        dimFg: root.dimFg
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        editingProfileKey: root.editingProfileKey
                        activeConfiguredMonitor: root.activeConfiguredMonitor
                        activeLiveMonitor: root.activeLiveMonitor
                        editModeList: root.editModeList
                        lowBatteryThreshold: root.lowBatteryThreshold
                        lowBatteryThresholdPresets: root.lowBatteryThresholdPresets
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onModeSelected: function(mode) { root.saveEditedMode(mode) }
                        onVrrSelected: function(vrrValue) { root.saveEditedVrr(vrrValue) }
                        onThresholdSelected: function(percent) { root.saveLowBatteryThreshold(percent) }
                        onBrightnessCapSelected: function(cap) { root.saveLowBatteryBrightnessCap(cap) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    AddMonitorView {
                        active: root.currentView === "addMonitor"
                        fg: root.fg
                        dimFg: root.dimFg
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        unconfiguredMonitors: root.unconfiguredDiscoveredMonitors
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onMonitorSelected: function(monitor) { root.addDiscoveredMonitor(monitor) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }

                    ResolutionView {
                        active: root.currentView === "selectResolution"
                        fg: root.fg
                        dimFg: root.dimFg
                        accentColor: root.accentColor
                        selectedColor: root.selectedColor
                        uiFontFamily: root.uiFontFamily
                        activeResolutions: root.activeResolutions
                        cursorActive: root.cursorActive
                        focusSection: root.focusSection
                        selectedIndex: root.selectedIndex
                        onResolutionSelected: function(resItem) { root.selectResolution(resItem) }
                        onHoveredItem: function(section, index) { root.pointAt(section, index) }
                        onCursorItemFocused: function(item) { root.ensureCursorVisible(item) }
                    }
                }
            }

            // Right-click / 'R' rotation context menu
            RotateMenu {
                monitorName: root.rotateMenuName
                currentTransform: root.rotateMenuTransform
                menuIndex: root.rotateMenuIndex
                menuX: root.rotateMenuX
                menuY: root.rotateMenuY
                onDismissed: root.closeRotateMenu()
                onHoveredIndexChanged: function(index) { root.rotateMenuIndex = index }
                onRotationSelected: function(monitorName, degrees) {
                    root.setRotation(monitorName, degrees)
                    root.closeRotateMenu()
                }
            }
        }
    }

    /*
     * ---------------------------------------------------------
     * Local Reusable Components
     * ---------------------------------------------------------
     */

    component PlainText: Text {
        textFormat: Text.PlainText
        color: root.fg
        font.family: root.uiFontFamily
    }

    component MirrorLink: PlainText {
        id: mirrorLink
        property string mode: ""
        property int modeIndex: 0
        readonly property bool isCurrent: root.mirrorEnabled === (mode === "mirror")
        readonly property bool picked: root.cursorActive && root.focusSection === "mirror" && root.selectedIndex === modeIndex
        readonly property bool hot: linkMouse.containsMouse || picked
        onPickedChanged: if (picked) root.ensureCursorVisible(mirrorLink)

        text: mode === "mirror" ? "Mirror" : "Extend"
        color: isCurrent ? root.accentColor : (hot ? root.fg : Qt.darker(root.fg, 1.55))
        font.pixelSize: Style.font.caption
        font.bold: isCurrent || hot
        font.underline: isCurrent && picked

        MouseArea {
            id: linkMouse
            anchors.fill: parent
            anchors.margins: -Style.space(4)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setMirror(mirrorLink.mode === "mirror")
            onContainsMouseChanged: if (containsMouse) root.pointAt("mirror", mirrorLink.modeIndex)
        }
    }

}
