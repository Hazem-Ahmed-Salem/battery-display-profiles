import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons as Commons
import "DisplayModel.js" as DisplayModel
import "ProfileModel.js" as ProfileModel
import "PresetModel.js" as PresetModel
import "DimModel.js" as DimModel

Item {
    id: root

    property string shellConfigPath:
        Quickshell.env("HOME") + "/.config/omarchy/shell.json"

    property string stateDirPath:
        (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) +
        "/hazem.battery.display"

    property string brightnessStatePath:
        stateDirPath + "/brightness.json"

    property string dimmedStatePath:
        stateDirPath + "/dimmed.json"

    property string hyprTogglesDir:
        (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) +
        "/omarchy/toggles/hypr"

    property string edgesScriptPath:
        String(Qt.resolvedUrl("edges.lua")).replace(/^file:\/\//, "")

    property string edgesTogglePath:
        hyprTogglesDir + "/hazem-battery-display-edges.lua"

    property string orientationTogglePath:
        hyprTogglesDir + "/hazem-battery-display-orientation.lua"

    property bool configLoaded: false
    property bool configValid: false
    property bool hasDiscoveredMonitors: false

    // Array of configured monitor entries (ProfileModel schema)
    property var configuredMonitors: []
    property int lowBatteryThreshold: ProfileModel.DEFAULT_LOW_BATTERY_THRESHOLD

    // Layout presets & UX preferences (single-writer owned by Service via omarchy bar set)
    property var presets: []
    property bool showHzBadge: false
    property string switchFeedback: "off" // "off" | "osd" | "notification"
    property bool barShortcuts: true
    property string nightlightAuto: "off" // "off" | "battery" | "lowBattery"
    property bool nightlightAutoEngaged: false
    property int nightlightTemp: 4000
    property int pendingNightlightTempTarget: -1

    // Multi-monitor & orientation extras (single-writer owned by Service)
    property bool cursorEdgeCrossing: false
    property bool verticalOrientationRules: true
    property bool verticalWallpaper: false
    property bool autoIdentifyOnOpen: false

    // Inactive monitor auto-dimming (zero-polling QML + one-shot Timer)
    property bool inactiveDimEnabled: false
    property int inactiveDimMinutes: DimModel.DEFAULT_DIM_MINUTES
    property int inactiveDimLevel: DimModel.DEFAULT_DIM_LEVEL
    property var lastFocusedByMonitor: ({})
    property var dimmedMonitors: ({})
    property bool dimmedLoaded: false

    // Live brightness values per monitor connector name (for slider UI & dimming)
    property var liveBrightnessByMonitor: ({})
    property bool edgesToggleSynced: false
    property bool orientationToggleSynced: false
    property string lastOrientationLua: ""
    property var lastOrientationInputKinds: []
    property var pendingToggleWrites: []
    property string pendingDimmedWriteText: ""
    readonly property bool layoutActionBusy: svcLayoutActions.busy
    readonly property string layoutActionError: svcLayoutActions.actionErrorMessage
    readonly property bool layoutRecoveryFailed: svcLayoutActions.recoveryFailed
    readonly property string layoutRecoveryStatus: svcLayoutActions.recoveryStatus
    readonly property var layoutPendingRects: svcLayoutActions.pendingRects
    readonly property string layoutPendingMirror: svcLayoutActions.pendingMirror

    readonly property var monitorNumbers: DisplayModel.numberMonitors(root.liveMonitors).byName
    readonly property var projectionInfo: DisplayModel.projectionState(root.allLiveMonitors)
    readonly property string verticalWallpaperFolder: verticalWallpaperLayer.verticalFolderPath
    readonly property int verticalWallpaperCount: verticalWallpaperLayer.verticalImageCount

    // Whether a BarWidget instance is currently mounted (for open/close/toggle IPC forwarding)
    property bool uiAttached: false

    // Pre-dim brightness saved per entryId while inside lowBattery brightness cap
    property var preLowCapBrightness: ({})

    // Fullscreen / Game smart boost preferences (single-writer owned by Service)
    property string fullscreenBoost: "off" // "off" | "games" | "all"
    property var fullscreenBoostVrr: 3     // null | 0..3 (default: 3 = Games)
    property bool fullscreenBoostOnBattery: true
    property bool fullscreenBoostSkipLowBattery: true

    // Runtime fullscreen boost map: { [monitorName]: { title, wmClass, isGame } }
    property var fullscreenBoostByMonitor: ({})

    // Runtime preset Hz/VRR lock: { presetName: string, byEntryId: { [entryId]: { mode, vrr } } }
    property var presetProfileLock: ({ presetName: "", byEntryId: ({}) })

    // Live monitor snapshot & shared controller exposed for BarWidget and preset matching
    readonly property alias displayController: displayCtrl
    readonly property var liveMonitors: displayCtrl.monitors
    readonly property var allLiveMonitors: displayCtrl.allMonitors
    readonly property bool mirroredNow: {
        var list = displayCtrl.monitors || []
        for (let i = 0; i < list.length; i++) {
            let m = list[i]
            if (m && m.mirrorOf && m.mirrorOf !== "none") return true
        }
        return false
    }
    readonly property string activePresetName:
        PresetModel.activePresetName(root.presets, root.allLiveMonitors, root.mirroredNow, ProfileModel.matchMonitors)
    readonly property bool presetBusy: presetController.busy
    readonly property string runningPresetName: presetController.runningPreset

    // Auto-apply topology tracking (one-shot settle timer, never periodic)
    property string lastTopologySignature: ""
    property bool autoApplyArmed: false
    property string pendingPresetName: ""

    // Coalesced feedback report for automatic power-tier switches
    property var switchReport: null
    property var pendingFeedbackCmd: null

    // Reactive power state from Quickshell UPower. No polling.
    property bool onBattery: UPower.onBattery
    readonly property real batteryPercent:
        (UPower.displayDevice && UPower.displayDevice.isPresent)
            ? Number(UPower.displayDevice.percentage) * 100
            : -1
    property string powerTier: "ac"

    // React to monitor hotplug events without polling
    readonly property int screenCount: Quickshell.screens.length
    onScreenCountChanged: {
        console.log("[Battery Display Profiles] Screen count changed to:", screenCount)
        displayCtrl.discoverMonitors()
    }

    // Matched live hyprctl monitor objects keyed by entry.id
    property var matchedLiveById: ({})

    // Per-monitor applied state: { [entryId]: { tier: string, mode: string, vrr: var } }
    property var appliedState: ({})

    // Last successfully applied numeric VRR mode (0..3) per entryId in this session
    // (needed because hyprctl monitors -j only exposes active boolean vrr, not mode 2/3)
    property var lastAppliedVrrById: ({})

    // Connected entry IDs from previous reconciliation (used to detect monitor reconnects)
    property var lastConnectedIds: ({})

    // Entry ID currently in a 15-second resolution revert preview in BarWidget
    property string previewRevertEntryId: ""

    // Runtime-only manual overrides: { [entryId]: { mode: string, tier: string } }
    property var manualOverrides: ({})

    // Queue of pending profile applications: [ { entryId, monitorName, mode, vrr, tier } ]
    property var pendingQueue: []
    property bool processingQueue: false

    // Brightness memory state: { [entryId]: { ac?: int, battery?: int } }
    property var brightnessState: ({})
    property bool brightnessLoaded: false
    property bool stateDirReady: false
    property string pendingBrightnessWriteText: ""
    property var pendingBrightnessRestores: ({})

    // Queued settings persistence shell commands if cliPersistProcess is busy
    property var pendingPersistQueue: []
    property bool pendingConfigReload: false

    signal profileApplied(string entryId, string monitorName, string mode)
    signal presetApplied(string name)
    signal presetFailed(string name, string reason)
    signal panelRequested(string action)

    // Single headless IPC handler hosted in Service.qml (keepLoaded: true)
    // so keybindings & scripts work even if the bar widget is removed.
    Commons.ShellIpc {
        target: "hazem.battery.display"

        function open(): string { return root.requestPanel("open") }
        function close(): string { return root.requestPanel("close") }
        function show(): string { return root.requestPanel("open") }
        function hide(): string { return root.requestPanel("close") }
        function toggle(): string { return root.requestPanel("toggle") }
        function state(): string { return root.stateJson() }
        function diagnose(): string { return root.diagnoseJson() }
        function doctor(): string { return root.diagnoseJson() }
        function exportConfig(): string { return root.exportConfigJson() }
        function cycleHz(monitor: string): string { return root.cycleHz(monitor) }
        function stepHz(monitor: string, delta: int): string { return root.stepHz(monitor, delta, false) }
        function toggleHz(monitor: string): string { return root.toggleTierRate(monitor) }
        function resetHz(monitor: string): string { return root.resetHz(monitor) }
        function boostHz(monitor: string, minutes: int): string { return root.boostHz(monitor, minutes) }
        function applyProfile(tier: string): string { return root.applyTierProfile(tier) }
        function toggleMirror(): string { return root.toggleMirror() }
        function toggleNightlight(): string { return root.toggleNightlight() }
        function setNightlightTemp(kelvin: int): string { return root.setNightlightTemp(kelvin) }
        function identify(): string { return root.identifyMonitors() }
        function project(): string { return root.projectPress() }
        function projectCommit(): string { return root.projectCommit() }
        function projectMode(mode: string, side: string): string { return root.applyProjection(mode, side) }
        function rotate(target: string, degrees: int): string { return root.rotateTarget(target, degrees) }
        function sendWindow(target: string): string { return root.sendWindowToTarget(target) }
        function sendWorkspace(target: string): string { return root.sendWorkspaceToTarget(target) }
        function setBrightness(target: string, percent: int): string { return root.setBrightnessTarget(target, percent) }
        function setEdgesCrossing(enabled: string): string { return root.setCursorEdgeCrossing(enabled === "true" || enabled === "1" || enabled === "on") }
        function applyPreset(name: string): string { return root.applyPresetByName(name) }
        function savePreset(name: string): string { return root.saveCurrentAsPreset(name) }
        function renamePreset(oldName: string, newName: string): string { return root.renamePreset(oldName, newName) }
        function duplicatePreset(name: string): string { return root.duplicatePreset(name) }
        function deletePreset(name: string): string { return root.deletePreset(name) }
        function unlockPreset(): string { return root.clearPresetLock(false) ? "ok: unlocked" : "ok: no preset lock" }
        function listPresets(): string { return root.presetsJson() }
    }

    DisplayController {
        id: displayCtrl

        onDiscoveryCompleted: function(monitors, requestId) {
            console.log(
                "[Battery Display Profiles] Service monitor discovery completed (" +
                (Array.isArray(monitors) ? monitors.length : 0) + " monitors discovered)"
            )
            root.hasDiscoveredMonitors = true

            svcLayoutActions.handleDiscoveryCompleted(root.activeLayoutRects(monitors), requestId)

            if (presetController.busy && presetController.waitingForDiscovery) {
                return
            }

            root.loadConfiguration()

            var sig = PresetModel.topologySignature(monitors, ProfileModel.isWeakSerial)
            if (sig !== root.lastTopologySignature) {
                root.lastTopologySignature = sig
                if (root.presetProfileLock && root.presetProfileLock.presetName !== "") {
                    let lockPreset = PresetModel.findPresetByName(root.presets, root.presetProfileLock.presetName)
                    if (!lockPreset || !PresetModel.resolvePreset(lockPreset, displayCtrl.allMonitors, ProfileModel.matchMonitors).exact) {
                        root.clearPresetLock(true)
                    }
                }
                if (!presetController.busy) {
                    root.autoApplyArmed = false
                    settleTimer.restart()
                }
            } else if (root.autoApplyArmed && !presetController.busy && !root.processingQueue && !displayCtrl.busy) {
                root.autoApplyArmed = false
                root.maybeAutoApplyPreset(monitors)
            }

            if (root.fullscreenBoost !== "off") {
                root.evaluateFullscreenBoost()
            }

            if (root.verticalOrientationRules || !root.orientationToggleSynced) {
                root.syncOrientationToggle()
            }
            if (root.inactiveDimEnabled) {
                root.evaluateInactiveDim()
            }

            if (!presetController.busy) {
                root.tryApplyProfiles()
            }
        }

        onDiscoveryFailed: function(error, requestId) {
            svcLayoutActions.handleDiscoveryFailed(requestId)
            console.warn(
                "[Battery Display Profiles] Service monitor discovery failed:",
                error
            )
        }

        onModeApplied: function(monitorName, mode) {
            console.log(
                "[Battery Display Profiles] Profile applied successfully:",
                monitorName,
                mode
            )

            if (root.pendingQueue.length > 0 && root.pendingQueue[0].monitorName === monitorName) {
                let item = root.pendingQueue[0]
                let nextState = Object.assign({}, root.appliedState)
                nextState[item.entryId] = {
                    tier: item.tier,
                    mode: mode,
                    vrr: item.vrr
                }
                root.appliedState = nextState
                if (item.vrr !== null) {
                    let nextVrr = Object.assign({}, root.lastAppliedVrrById)
                    nextVrr[item.entryId] = item.vrr
                    root.lastAppliedVrrById = nextVrr
                }
                root.pendingQueue.shift()
                if (root.switchReport && item.tier === root.switchReport.tier && !item.manual) {
                    let replaced = false
                    for (let si = 0; si < root.switchReport.items.length; si++) {
                        if (root.switchReport.items[si].name === monitorName) {
                            root.switchReport.items[si].mode = mode
                            replaced = true
                            break
                        }
                    }
                    if (!replaced) {
                        root.switchReport.items.push({ name: monitorName, mode: mode })
                    }
                }
                root.profileApplied(item.entryId, monitorName, mode)
            }

            root.processingQueue = false
            root.processNextQueueItem()
        }

        onModeApplyFailed: function(monitorName, mode) {
            console.warn(
                "[Battery Display Profiles] Mode application failed for:",
                monitorName,
                mode
            )

            if (root.pendingQueue.length > 0 && root.pendingQueue[0].monitorName === monitorName) {
                root.pendingQueue.shift()
            }

            root.processingQueue = false
            root.processNextQueueItem()
        }
    }

    BrightnessController {
        id: brightnessController

        onBrightnessRead: function(entryId, monitorName, source, percent) {
            if (monitorName) {
                let nextLive = Object.assign({}, root.liveBrightnessByMonitor)
                nextLive[monitorName] = percent
                root.liveBrightnessByMonitor = nextLive
            }
            if (source === "ui") {
                return
            }
            if (source === "dimRead") {
                if (!root.inactiveDimEnabled || root.isDimPaused()) return
                if (percent <= root.inactiveDimLevel) {
                    let nextLast = Object.assign({}, root.lastFocusedByMonitor)
                    nextLast[monitorName] = Date.now()
                    root.lastFocusedByMonitor = nextLast
                    root.evaluateInactiveDim()
                    return
                }
                let nextDimmed = Object.assign({}, root.dimmedMonitors)
                nextDimmed[monitorName] = percent
                root.saveDimmedState(nextDimmed)
                brightnessController.writeMonitorOnce(monitorName, "dimWrite", root.inactiveDimLevel)
                return
            }
            if (source === "preLowCap") {
                let nextPre = Object.assign({}, root.preLowCapBrightness)
                nextPre[entryId] = percent
                root.preLowCapBrightness = nextPre
                if (root.powerTier === "lowBattery") {
                    for (let c = 0; c < root.configuredMonitors.length; c++) {
                        let conf = root.configuredMonitors[c]
                        if (conf.id !== entryId) continue
                        let cap = ProfileModel.sanitizeBrightnessCap(conf.lowBatteryBrightnessCap)
                        let live = root.matchedLiveById[entryId]
                        if (conf.enabled && cap > 0 && live && percent > cap) {
                            console.log("[Battery Display Profiles] Eco Battery capping brightness for", live.name, "from", percent + "% to", cap + "%")
                            brightnessController.enqueueWrite(entryId, live.name, "lowCap", cap)
                        }
                        break
                    }
                }
                return
            }
            var nextMap = Object.assign({}, root.brightnessState)
            var entryMap = Object.assign({}, nextMap[entryId] || {})
            entryMap[source] = percent
            nextMap[entryId] = entryMap
            root.saveBrightnessState(nextMap)
        }

        onBrightnessWritten: function(entryId, monitorName, source, percent) {
            if (monitorName) {
                let nextLive = Object.assign({}, root.liveBrightnessByMonitor)
                nextLive[monitorName] = percent
                root.liveBrightnessByMonitor = nextLive
            }
        }

        onBrightnessFailed: function(entryId, monitorName, op, error) {
            if (monitorName && op === "read") {
                let nextLive = Object.assign({}, root.liveBrightnessByMonitor)
                if (nextLive[monitorName] === undefined) {
                    nextLive[monitorName] = null
                    root.liveBrightnessByMonitor = nextLive
                }
            }
        }

        onQueueDrained: {
            root.flushPendingBrightnessRestores()
        }
    }

    LayoutActionController {
        id: svcLayoutActions
        onDiscoveryRequested: function(requestId) {
            displayCtrl.discoverMonitors(requestId)
        }
        onActionFailed: function(label, error) {
            root.showManualOsd(label + " failed", "󰀦")
        }
    }

    IdentifyOverlay {
        id: identifyOverlay
        displays: root.liveMonitors
        monitorNumbers: root.monitorNumbers
        foreground: Commons.Color.foreground
        accent: Commons.Color.accent
    }

    ProjectOverlay {
        id: projectOverlay
        current: root.projectionInfo.mode
        side: root.projectionInfo.side
        canSwitch: root.projectionInfo.canSwitch
        foreground: Commons.Color.foreground
        accent: Commons.Color.accent
        onChosen: function(mode, chosenSide) {
            root.applyProjection(mode, chosenSide)
        }
    }

    VerticalWallpaper {
        id: verticalWallpaperLayer
        active: root.verticalWallpaper
    }

    PresetController {
        id: presetController
        displayController: displayCtrl

        onPresetApplied: function(name) {
            var appliedPreset = PresetModel.findPresetByName(root.presets, name)
            if (appliedPreset && appliedPreset.lockProfile === true) {
                root.applyPresetLock(appliedPreset)
            } else {
                root.clearPresetLock(true)
            }
            root.presetApplied(name)
            if (root.pendingPresetName === name) {
                root.pendingPresetName = ""
            }
            if (root.switchFeedback !== "off") {
                root.showManualOsd(name, "󰍺")
            }
            root.tryApplyProfiles()
        }

        onPresetFailed: function(name, reason) {
            root.presetFailed(name, reason)
            if (root.pendingPresetName === name) {
                root.pendingPresetName = ""
            }
            if (root.switchFeedback !== "off") {
                root.showManualOsd("Layout failed", "󰍺")
            }
            root.tryApplyProfiles()
        }
    }

    // One-shot non-repeating settle timer so docks finish enumerating before auto-apply.
    // Never polls power state or displays; only restarted on a topology signature change.
    Timer {
        id: settleTimer
        interval: 1500
        repeat: false
        onTriggered: {
            root.autoApplyArmed = true
            if (!presetController.busy) {
                displayCtrl.discoverMonitors()
            }
        }
    }

    // One-shot non-repeating debounce timer to coalesce bursty shell.json inotify events
    // (including trailing writes arriving right after cliPersistProcess exits).
    Timer {
        id: configReloadDebounce
        interval: 120
        repeat: false
        onTriggered: {
            if (cliPersistProcess.running || root.pendingPersistQueue.length > 0) {
                root.pendingConfigReload = true
                return
            }
            console.log(
                "[Battery Display Profiles] shell.json changed; reloading configuration"
            )
            shellConfig.reload()
        }
    }

    // Event-driven Hyprland IPC listener for Game / Fullscreen Smart Boost and
    // inactive monitor auto-dimming (zero-polling).
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            var ev = event.name
            if (root.fullscreenBoost !== "off") {
                switch (ev) {
                case "fullscreen":
                case "activewindowv2":
                case "closewindow":
                case "movewindowv2":
                case "workspacev2":
                case "focusedmonv2":
                case "activespecialv2":
                    fullscreenDebounce.restart()
                    break
                }
            }
            if (root.inactiveDimEnabled) {
                switch (ev) {
                case "focusedmon":
                case "focusedmonv2":
                case "activewindow":
                case "activewindowv2":
                case "workspace":
                case "workspacev2":
                case "monitoradded":
                case "monitoraddedv2":
                case "monitorremoved":
                case "monitorremovedv2":
                    dimEventDebounce.restart()
                    break
                }
            }
        }
    }

    // One-shot non-repeating debounce timer for Hyprland focus events affecting inactive dimming.
    Timer {
        id: dimEventDebounce
        interval: 200
        repeat: false
        onTriggered: {
            displayCtrl.discoverMonitors()
            root.evaluateInactiveDim()
        }
    }

    // One-shot non-repeating timer armed only for the exact remaining idle deadline
    // of the next unfocused monitor while inactive monitor dimming is enabled.
    Timer {
        id: inactiveDimTimer
        interval: 60000
        repeat: false
        onTriggered: root.evaluateInactiveDim()
    }

    // One-shot non-repeating debounce/settle timers for Hyprland fullscreen event bursts.
    Timer {
        id: fullscreenDebounce
        interval: 150
        repeat: false
        onTriggered: {
            Hyprland.refreshMonitors()
            Hyprland.refreshWorkspaces()
            Hyprland.refreshToplevels()
            fullscreenSettle.restart()
        }
    }

    Timer {
        id: fullscreenSettle
        interval: 150
        repeat: false
        onTriggered: {
            root.evaluateFullscreenBoost()
        }
    }

    // One-shot non-repeating timer armed only while a timed manual override is active.
    Timer {
        id: overrideExpiryTimer
        interval: 60000
        repeat: false
        onTriggered: {
            root.clearExpiredOverrides()
        }
    }

    function scheduleConfigReload() {
        configReloadDebounce.restart()
    }

    Process {
        id: feedbackProc
        onRunningChanged: {
            if (!running && root.pendingFeedbackCmd) {
                let nextCmd = root.pendingFeedbackCmd
                root.pendingFeedbackCmd = null
                feedbackProc.command = nextCmd
                feedbackProc.running = true
            }
        }
    }

    Process {
        id: mirrorProc
        onExited: function(exitCode) {
            if (exitCode === 0) {
                root.showManualOsd("Mirror toggled", "󰍺")
                displayCtrl.discoverMonitors()
            } else {
                root.showManualOsd("Mirror failed", "󰍺")
            }
        }
    }

    Process {
        id: nightlightProc
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                console.warn("[Battery Display Profiles] Nightlight command failed (exit " + exitCode + ")")
            }
        }
    }

    Process {
        id: nightlightTempReadProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                var m = String(text || "").match(/\d+/)
                if (m) {
                    let parsed = parseInt(m[0], 10)
                    if (isFinite(parsed) && parsed >= 2500 && parsed < 6000) {
                        root.nightlightTemp = ProfileModel.sanitizeNightlightTemp(parsed)
                    }
                }
            }
        }
    }

    Process {
        id: nightlightTempWriteProc
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                console.warn("[Battery Display Profiles] Failed to set Night Light temperature (exit " + exitCode + ")")
            }
            if (root.pendingNightlightTempTarget >= 0) {
                let nextTarget = root.pendingNightlightTempTarget
                root.pendingNightlightTempTarget = -1
                root.dispatchNightlightTemp(nextTarget)
            }
        }
    }

    Process {
        id: toggleWriteProc
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                console.warn("[Battery Display Profiles] Failed to update Hyprland toggle file (exit " + exitCode + ")")
            }
            if (root.pendingToggleWrites.length > 0) {
                let nextCmd = root.pendingToggleWrites[0]
                root.pendingToggleWrites = root.pendingToggleWrites.slice(1)
                toggleWriteProc.command = nextCmd
                toggleWriteProc.running = true
            }
        }
    }

    Process {
        id: boundInputQueryProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                var inputs = {}
                var lines = String(text || "").split("\n")
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split(":")
                    if (parts.length >= 2) {
                        let kind = parts[0].trim()
                        let target = parts.slice(1).join(":").trim()
                        if (DimModel.isSafeConnector(target)) inputs[kind] = target
                    }
                }
                root.applyOrientationLuaWithInputs(inputs)
            }
        }
    }

    FileView {
        id: dimmedFile
        path: root.dimmedStatePath
        watchChanges: false
        atomicWrites: true
        printErrors: false
        onLoaded: root.loadDimmedState()
        onLoadFailed: {
            root.dimmedMonitors = ({})
            root.dimmedLoaded = true
        }
    }

    FileView {
        id: shellConfig

        path: root.shellConfigPath
        watchChanges: true
        printErrors: true

        onLoaded: {
            root.loadConfiguration()
        }

        onFileChanged: {
            if (cliPersistProcess.running || root.pendingPersistQueue.length > 0) {
                if (!root.pendingConfigReload) {
                    console.log(
                        "[Battery Display Profiles] shell.json changed during persist; deferring reload"
                    )
                }
                root.pendingConfigReload = true
                return
            }
            root.scheduleConfigReload()
        }

        onLoadFailed: function(error) {
            console.warn(
                "[Battery Display Profiles] Failed to load shell.json:",
                error
            )
            root.configLoaded = false
            root.configValid = false
        }
    }

    FileView {
        id: brightnessFile

        path: root.brightnessStatePath
        watchChanges: false
        atomicWrites: true
        printErrors: false

        onLoaded: {
            root.loadBrightnessState()
        }

        onLoadFailed: {
            root.brightnessState = ({})
            root.brightnessLoaded = true
            root.flushPendingBrightnessRestores()
        }
    }

    Process {
        id: stateDirProcess
        onExited: function(exitCode) {
            if (exitCode === 0) {
                root.stateDirReady = true
                if (root.pendingBrightnessWriteText !== "") {
                    let text = root.pendingBrightnessWriteText
                    root.pendingBrightnessWriteText = ""
                    brightnessFile.setText(text)
                }
                if (root.pendingDimmedWriteText !== "") {
                    let dText = root.pendingDimmedWriteText
                    root.pendingDimmedWriteText = ""
                    dimmedFile.setText(dText)
                }
            } else {
                console.warn(
                    "[Battery Display Profiles] Failed to create state directory:",
                    root.stateDirPath,
                    "(exit " + exitCode + ")"
                )
                root.pendingBrightnessWriteText = ""
                root.pendingDimmedWriteText = ""
            }
        }
    }

    Process {
        id: cliPersistProcess
        onRunningChanged: {
            if (running) return
            if (root.pendingPersistQueue.length > 0) {
                root.runNextPersistCommand()
                return
            }
            if (root.pendingConfigReload) {
                root.pendingConfigReload = false
                root.scheduleConfigReload()
            }
        }
    }

    function loadBrightnessState() {
        var raw = brightnessFile.text()
        if (typeof raw !== "string" || raw.trim() === "") {
            root.brightnessState = ({})
            root.brightnessLoaded = true
            root.flushPendingBrightnessRestores()
            return
        }
        try {
            let parsed = JSON.parse(raw)
            root.brightnessState = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
        } catch (e) {
            console.warn("[Battery Display Profiles] Failed to parse brightness.json:", e)
            root.brightnessState = ({})
        }
        root.brightnessLoaded = true
        root.flushPendingBrightnessRestores()
    }

    function saveBrightnessState(nextMap) {
        root.brightnessState = nextMap
        var text = JSON.stringify(nextMap, null, 2) + "\n"
        if (!root.stateDirReady) {
            root.pendingBrightnessWriteText = text
            root.ensureStateDir()
            return
        }
        brightnessFile.setText(text)
    }

    function ensureStateDir() {
        if (!stateDirProcess.running) {
            stateDirProcess.command = ["mkdir", "-p", root.stateDirPath]
            stateDirProcess.running = true
        }
    }

    function refreshMonitors(requestId) {
        return displayCtrl.discoverMonitors(requestId)
    }

    function applyDisplayMode(monitorName, mode, vrr) {
        return displayCtrl.applyMode(monitorName, mode, vrr === undefined ? null : vrr)
    }

    function setPreviewRevertEntry(entryId) {
        var next = String(entryId || "")
        if (root.previewRevertEntryId === next) return
        root.previewRevertEntryId = next
        if (next === "" && !presetController.busy) {
            root.tryApplyProfiles()
        }
    }

    function saveMonitorConfig(monitorsList, threshold) {
        var list = Array.isArray(monitorsList) ? monitorsList : []
        var nextThreshold = ProfileModel.sanitizeThreshold(threshold)

        var nextAppliedState = Object.assign({}, root.appliedState)
        var nextOverrides = Object.assign({}, root.manualOverrides)
        var nextLastVrr = Object.assign({}, root.lastAppliedVrrById)
        var presentIds = {}

        for (let i = 0; i < list.length; i++) {
            let newMon = list[i]
            presentIds[newMon.id] = true
            let oldMon = null
            for (let o = 0; o < root.configuredMonitors.length; o++) {
                if (root.configuredMonitors[o].id === newMon.id) {
                    oldMon = root.configuredMonitors[o]
                    break
                }
            }
            if (!oldMon || (!oldMon.brightnessMemory && newMon.brightnessMemory) ||
                ((oldMon.lowBatteryBrightnessCap || 0) === 0 && (newMon.lowBatteryBrightnessCap || 0) > 0)) {
                brightnessController.clearFailed(newMon.id)
            }
            if (!oldMon || ProfileModel.entryProfileChanged(oldMon, newMon)) {
                delete nextAppliedState[newMon.id]
                delete nextOverrides[newMon.id]
            }
        }
        for (let appId in nextAppliedState) {
            if (nextAppliedState.hasOwnProperty(appId) && !presentIds[appId]) delete nextAppliedState[appId]
        }
        for (let ovId in nextOverrides) {
            if (nextOverrides.hasOwnProperty(ovId) && !presentIds[ovId]) delete nextOverrides[ovId]
        }
        for (let vrrId in nextLastVrr) {
            if (nextLastVrr.hasOwnProperty(vrrId) && !presentIds[vrrId]) delete nextLastVrr[vrrId]
        }

        root.lowBatteryThreshold = nextThreshold
        root.appliedState = nextAppliedState
        root.manualOverrides = nextOverrides
        root.rescheduleOverrideExpiryTimer()
        root.lastAppliedVrrById = nextLastVrr
        root.configuredMonitors = list
        root.configValid = list.length > 0

        root.persistSettingsCli(list, nextThreshold)
        root.updatePowerTier(true)
        root.tryApplyProfiles()
        return true
    }

    function desiredPowerState() {
        return ProfileModel.powerSource(root.powerTier)
    }

    function setManualOverride(entryId, mode, durationMinutes) {
        var targetEntry = null
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            if (root.configuredMonitors[i].id === entryId) {
                targetEntry = root.configuredMonitors[i]
                break
            }
        }
        if (!targetEntry || !targetEntry.enabled) {
            return false
        }

        var live = root.matchedLiveById[entryId] || displayCtrl.findMonitor(targetEntry.name)
        if (!live || !displayCtrl.modeExists(live, mode)) {
            return false
        }

        var mins = (durationMinutes === undefined || durationMinutes === null) ? 0 : Math.max(0, Math.round(Number(durationMinutes) || 0))
        var expiresAt = mins > 0 ? (Date.now() + mins * 60000) : 0
        var normalizedMode = displayCtrl.normalizeMode(mode)
        var nextOverrides = Object.assign({}, root.manualOverrides)
        nextOverrides[entryId] = {
            mode: normalizedMode,
            tier: root.powerTier,
            durationMinutes: mins,
            expiresAt: expiresAt
        }
        root.manualOverrides = nextOverrides
        root.rescheduleOverrideExpiryTimer()

        var nextApplied = Object.assign({}, root.appliedState)
        delete nextApplied[entryId]
        root.appliedState = nextApplied

        console.log(
            "[Battery Display Profiles] Manual override set for",
            targetEntry.name + ":",
            normalizedMode,
            "(tier=" + root.powerTier + (mins > 0 ? (", duration=" + mins + "m") : "") + ")"
        )

        root.tryApplyProfiles()
        return true
    }

    function setOverrideDuration(entryId, durationMinutes) {
        var existing = root.manualOverrides[entryId]
        if (!existing || !existing.mode) return false
        var mins = Math.max(0, Math.round(Number(durationMinutes) || 0))
        var expiresAt = mins > 0 ? (Date.now() + mins * 60000) : 0
        var nextOverrides = Object.assign({}, root.manualOverrides)
        nextOverrides[entryId] = {
            mode: existing.mode,
            tier: root.powerTier,
            durationMinutes: mins,
            expiresAt: expiresAt
        }
        root.manualOverrides = nextOverrides
        root.rescheduleOverrideExpiryTimer()
        if (mins > 0) {
            root.showManualOsd("Hold " + (mins >= 60 ? ((mins / 60) + "h") : (mins + "m")), "󰔛")
        }
        return true
    }

    function rescheduleOverrideExpiryTimer() {
        var nextMs = ProfileModel.nextOverrideExpiryMs(root.manualOverrides, Date.now())
        if (nextMs < 0) {
            overrideExpiryTimer.stop()
            return
        }
        if (nextMs === 0) {
            Qt.callLater(root.clearExpiredOverrides)
            return
        }
        overrideExpiryTimer.interval = Math.max(250, Math.min(2147483647, Math.ceil(nextMs)))
        overrideExpiryTimer.restart()
    }

    function clearExpiredOverrides() {
        var now = Date.now()
        var nextOverrides = Object.assign({}, root.manualOverrides)
        var nextApplied = Object.assign({}, root.appliedState)
        var clearedAny = false
        var keys = Object.keys(nextOverrides)
        for (let i = 0; i < keys.length; i++) {
            let id = keys[i]
            let ov = nextOverrides[id]
            if (ov && (Number(ov.expiresAt) || 0) > 0 && now >= Number(ov.expiresAt)) {
                delete nextOverrides[id]
                delete nextApplied[id]
                clearedAny = true
                console.log("[Battery Display Profiles] Timed override expired for", id)
            }
        }
        if (clearedAny) {
            root.manualOverrides = nextOverrides
            root.appliedState = nextApplied
            root.showManualOsd("Boost ended · Auto", ProfileModel.tierIcon(root.powerTier))
            root.tryApplyProfiles()
        }
        root.rescheduleOverrideExpiryTimer()
    }

    function promoteOverrideToTier(entryId) {
        var ov = root.manualOverrides[entryId]
        if (!ov || !ProfileModel.isOverrideActive(ov, root.powerTier, Date.now())) {
            return false
        }
        var tier = root.powerTier
        var nextList = []
        var found = false
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            let copy = ProfileModel.cloneEntry(root.configuredMonitors[i])
            if (copy.id === entryId) {
                if (tier === "ac") copy.acMode = ov.mode
                else if (tier === "lowBattery") copy.lowBatteryMode = ov.mode
                else copy.batteryMode = ov.mode
                found = true
            }
            nextList.push(copy)
        }
        if (!found) return false

        var nextOverrides = Object.assign({}, root.manualOverrides)
        delete nextOverrides[entryId]
        root.manualOverrides = nextOverrides
        root.rescheduleOverrideExpiryTimer()

        root.saveMonitorConfig(nextList, root.lowBatteryThreshold)
        root.showManualOsd("Saved · " + ProfileModel.tierShortLabel(tier), "󰆓")
        return true
    }

    function clearManualOverride(entryId) {
        if (!root.manualOverrides[entryId]) {
            return false
        }

        var nextOverrides = Object.assign({}, root.manualOverrides)
        delete nextOverrides[entryId]
        root.manualOverrides = nextOverrides
        root.rescheduleOverrideExpiryTimer()

        var nextApplied = Object.assign({}, root.appliedState)
        delete nextApplied[entryId]
        root.appliedState = nextApplied

        console.log(
            "[Battery Display Profiles] Manual override cleared for",
            entryId
        )

        root.tryApplyProfiles()
        return true
    }

    function loadConfiguration() {
        var raw = shellConfig.text()

        if (typeof raw !== "string" || raw.trim() === "") {
            console.warn(
                "[Battery Display Profiles] shell.json is empty"
            )
            root.configLoaded = false
            root.configValid = false
            return
        }

        var parsed
        try {
            parsed = JSON.parse(raw)
        } catch (error) {
            console.warn(
                "[Battery Display Profiles] Invalid shell.json:",
                error
            )
            root.configLoaded = false
            root.configValid = false
            return
        }

        var entry = root.findPluginBarEntry(parsed)

        if (!entry) {
            console.warn(
                "[Battery Display Profiles] Plugin is not configured in shell.json"
            )
            root.configuredMonitors = []
            root.matchedLiveById = ({})
            root.configLoaded = true
            root.configValid = false
            root.appliedState = ({})
            root.manualOverrides = ({})
            return
        }

        root.presets = PresetModel.parsePresetList(entry)
        root.showHzBadge = entry.showHzBadge === true
        root.barShortcuts = entry.barShortcuts !== false
        root.switchFeedback = ProfileModel.sanitizeFeedback(entry.switchFeedback)
        root.nightlightAuto = ProfileModel.sanitizeNightlightAuto(entry.nightlightAuto)
        root.fullscreenBoost = ProfileModel.sanitizeFullscreenBoost(entry.fullscreenBoost)
        var coercedFsVrr = ProfileModel.coerceVrr(entry.fullscreenBoostVrr)
        root.fullscreenBoostVrr = (entry.fullscreenBoostVrr === null) ? null : (coercedFsVrr !== null ? coercedFsVrr : 3)
        root.fullscreenBoostOnBattery = entry.fullscreenBoostOnBattery !== false
        root.fullscreenBoostSkipLowBattery = entry.fullscreenBoostSkipLowBattery !== false
        if (root.fullscreenBoost === "off" && Object.keys(root.fullscreenBoostByMonitor).length > 0) {
            root.fullscreenBoostByMonitor = ({})
        }

        var nextEdges = entry.cursorEdgeCrossing === true
        var edgesChanged = !root.edgesToggleSynced || nextEdges !== root.cursorEdgeCrossing
        root.cursorEdgeCrossing = nextEdges
        root.verticalOrientationRules = entry.verticalOrientationRules !== false
        root.verticalWallpaper = entry.verticalWallpaper === true
        root.autoIdentifyOnOpen = entry.autoIdentifyOnOpen === true
        var nextDimEnabled = entry.inactiveDimEnabled === true
        var dimWasEnabled = root.inactiveDimEnabled
        root.inactiveDimEnabled = nextDimEnabled
        root.inactiveDimMinutes = DimModel.sanitizeDimMinutes(entry.inactiveDimMinutes)
        root.inactiveDimLevel = DimModel.sanitizeDimLevel(entry.inactiveDimLevel)
        if (edgesChanged && root.hasDiscoveredMonitors) {
            root.syncEdgesToggle(root.cursorEdgeCrossing)
        }
        if (dimWasEnabled && !nextDimEnabled) {
            root.restoreAllDimmed()
        } else if (nextDimEnabled && root.hasDiscoveredMonitors) {
            root.evaluateInactiveDim()
        }

        var reconciled = ProfileModel.reconcileConfiguration(
            entry,
            displayCtrl.monitors,
            DisplayModel,
            {
                hasDiscoveredMonitors: root.hasDiscoveredMonitors,
                skipEntryId: root.previewRevertEntryId
            }
        )
        var nextThreshold = reconciled.threshold

        // Defer identity matching and persistence until initial monitor discovery completes
        if (!root.hasDiscoveredMonitors) {
            root.lowBatteryThreshold = nextThreshold
            root.configuredMonitors = reconciled.entries
            root.configLoaded = true
            root.configValid = reconciled.entries.length > 0
            displayCtrl.discoverMonitors()
            return
        }

        var parsedMonitors = reconciled.entries
        var byId = reconciled.byId
        var configNeedsPersist = reconciled.needsPersist

        for (let ci = 0; ci < reconciled.changes.length; ci++) {
            console.log("[Battery Display Profiles]", reconciled.changes[ci])
        }

        // Detect per-monitor configuration changes and invalidate appliedState + stale overrides
        var nextAppliedState = Object.assign({}, root.appliedState)
        var nextOverrides = Object.assign({}, root.manualOverrides)
        var nextLastVrr = Object.assign({}, root.lastAppliedVrrById)
        var nextConnectedIds = {}
        var presentIds = {}

        for (let p = 0; p < parsedMonitors.length; p++) {
            let newMon = parsedMonitors[p]
            presentIds[newMon.id] = true

            if (byId[newMon.id]) {
                nextConnectedIds[newMon.id] = true
                if (!root.lastConnectedIds[newMon.id]) {
                    brightnessController.clearFailed(newMon.id)
                }
            }

            let oldMon = null
            for (let o = 0; o < root.configuredMonitors.length; o++) {
                if (root.configuredMonitors[o].id === newMon.id) {
                    oldMon = root.configuredMonitors[o]
                    break
                }
            }

            if (!oldMon || (!oldMon.brightnessMemory && newMon.brightnessMemory) ||
                ((oldMon.lowBatteryBrightnessCap || 0) === 0 && (newMon.lowBatteryBrightnessCap || 0) > 0)) {
                brightnessController.clearFailed(newMon.id)
            }

            if (!oldMon || ProfileModel.entryProfileChanged(oldMon, newMon)) {
                delete nextAppliedState[newMon.id]
                if (nextOverrides[newMon.id]) {
                    delete nextOverrides[newMon.id]
                    console.log(
                        "[Battery Display Profiles] Profile changed for",
                        newMon.name + "; cleared manual override"
                    )
                }
                console.log(
                    "[Battery Display Profiles] Profile changed for",
                    newMon.name + "; invalidated applied state for immediate re-application"
                )
            } else if (nextOverrides[newMon.id]) {
                let matchedLive = byId[newMon.id]
                if (matchedLive && !displayCtrl.modeExists(matchedLive, nextOverrides[newMon.id].mode)) {
                    delete nextOverrides[newMon.id]
                    delete nextAppliedState[newMon.id]
                    console.log(
                        "[Battery Display Profiles] Overridden mode no longer available on",
                        newMon.name + "; cleared manual override"
                    )
                }
            }
        }

        // Prune removed or disconnected entries from runtime maps
        for (let appId in nextAppliedState) {
            if (nextAppliedState.hasOwnProperty(appId) && !presentIds[appId]) {
                delete nextAppliedState[appId]
            }
        }
        for (let ovId in nextOverrides) {
            if (nextOverrides.hasOwnProperty(ovId) && !presentIds[ovId]) {
                delete nextOverrides[ovId]
            }
        }
        for (let vrrId in nextLastVrr) {
            if (nextLastVrr.hasOwnProperty(vrrId) && (!presentIds[vrrId] || !nextConnectedIds[vrrId])) {
                delete nextLastVrr[vrrId]
            }
        }

        root.lowBatteryThreshold = nextThreshold
        root.matchedLiveById = byId
        root.appliedState = nextAppliedState
        root.manualOverrides = nextOverrides
        root.rescheduleOverrideExpiryTimer()
        root.lastAppliedVrrById = nextLastVrr
        root.lastConnectedIds = nextConnectedIds
        root.configuredMonitors = parsedMonitors
        root.configLoaded = true
        root.configValid = parsedMonitors.length > 0

        console.log(
            "[Battery Display Profiles] Configuration loaded with",
            parsedMonitors.length,
            "monitor(s) (lowBatteryThreshold=" + nextThreshold + "%)"
        )
        for (let k = 0; k < parsedMonitors.length; k++) {
            let cm = parsedMonitors[k]
            console.log(
                "  - " + cm.id + " [" + cm.name + "]" +
                " (enabled=" + cm.enabled +
                ", AC=" + cm.acMode + (cm.acVrr !== null ? " vrr=" + cm.acVrr : "") +
                ", Battery=" + cm.batteryMode + (cm.batteryVrr !== null ? " vrr=" + cm.batteryVrr : "") +
                (cm.lowBatteryMode !== "" ? ", Low=" + cm.lowBatteryMode + (cm.lowBatteryVrr !== null ? " vrr=" + cm.lowBatteryVrr : "") : "") +
                (cm.brightnessMemory ? ", brightnessMemory=true" : "") + ")"
            )
        }

        if (configNeedsPersist) {
            root.persistSettingsCli(parsedMonitors, nextThreshold)
        }

        // Re-evaluate power tier in case lowBatteryThreshold changed
        root.updatePowerTier(true)
        root.tryApplyProfiles()
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'"
    }

    function enqueuePersistCommand(cmdStr) {
        if (!cmdStr || cmdStr === "") return
        if (cliPersistProcess.running) {
            root.pendingPersistQueue = root.pendingPersistQueue.concat([cmdStr])
            return
        }
        cliPersistProcess.command = ["sh", "-c", cmdStr]
        cliPersistProcess.running = true
    }

    function runNextPersistCommand() {
        if (cliPersistProcess.running || root.pendingPersistQueue.length === 0) return
        var cmdStr = root.pendingPersistQueue[0]
        root.pendingPersistQueue = root.pendingPersistQueue.slice(1)
        cliPersistProcess.command = ["sh", "-c", cmdStr]
        cliPersistProcess.running = true
    }

    function persistKey(key, value, isJson) {
        var encoded = isJson ? JSON.stringify(value) : String(value)
        var cmd = "omarchy bar set hazem.battery.display " + root.shellQuote(key) + " " +
            root.shellQuote(encoded) + (isJson ? " --json" : "")
        console.log("[Battery Display Profiles] Persisting key via omarchy bar set:", key)
        root.enqueuePersistCommand(cmd)
    }

    function persistSettingsCli(monitorsList, threshold) {
        var list = Array.isArray(monitorsList) ? monitorsList : []
        var primary = list.length > 0 ? list[0] : null
        var jsonStr = JSON.stringify(list)
        var thresholdVal = ProfileModel.sanitizeThreshold(threshold)

        console.log(
            "[Battery Display Profiles] Persisting displays via omarchy bar set"
        )

        var cmd =
            "omarchy bar set hazem.battery.display monitor " + root.shellQuote(primary ? primary.name : "") + " && " +
            "omarchy bar set hazem.battery.display acMode " + root.shellQuote(primary ? primary.acMode : "") + " && " +
            "omarchy bar set hazem.battery.display batteryMode " + root.shellQuote(primary ? primary.batteryMode : "") + " && " +
            "omarchy bar set hazem.battery.display lowBatteryThreshold " + thresholdVal + " --json && " +
            "omarchy bar set hazem.battery.display monitors " + root.shellQuote(jsonStr) + " --json"

        root.enqueuePersistCommand(cmd)
    }

    // ---- Feedback helpers ----

    function sendFeedbackCommand(cmd) {
        if (!Array.isArray(cmd) || cmd.length === 0) return
        if (feedbackProc.running) {
            root.pendingFeedbackCmd = cmd
            return
        }
        feedbackProc.command = cmd
        feedbackProc.running = true
    }

    function showManualOsd(text, icon) {
        if (root.switchFeedback === "off" || !text || text === "") return
        var glyph = (icon && String(icon) !== "") ? String(icon) : "display"
        root.sendFeedbackCommand(["omarchy-osd", "-i", glyph, "-m", String(text), "-d", "1500"])
    }

    function flushSwitchReport() {
        var report = root.switchReport
        root.switchReport = null
        if (!report || !Array.isArray(report.items) || report.items.length === 0) return
        if (root.switchFeedback === "off") return

        if (root.switchFeedback === "osd") {
            let osdText = ProfileModel.formatOsdReport(report.tier, report.items)
            if (osdText === "") return
            root.sendFeedbackCommand([
                "omarchy-osd",
                "-i", ProfileModel.tierIcon(report.tier),
                "-m", osdText,
                "-d", "1800"
            ])
        } else if (root.switchFeedback === "notification") {
            let notifText = ProfileModel.formatSwitchReport(report.tier, report.items)
            if (notifText === "") return
            root.sendFeedbackCommand([
                "omarchy-notification-send",
                "-g", ProfileModel.tierIcon(report.tier),
                "--transient",
                "-t", "3500",
                "Display Profiles",
                notifText
            ])
        }
    }

    // ---- Auto-apply preset helper ----

    function maybeAutoApplyPreset(monitors) {
        var pool = (displayCtrl.allMonitors && displayCtrl.allMonitors.length > 0) ? displayCtrl.allMonitors : monitors
        var preset = PresetModel.findAutoPreset(root.presets, pool, ProfileModel.matchMonitors)
        if (!preset) return
        var curMirrored = presetController.isMirrored(pool)
        if (PresetModel.layoutMatches(preset, pool, curMirrored, ProfileModel.matchMonitors)) {
            return
        }
        console.log("[Battery Display Profiles] Auto-applying preset:", preset.name)
        presetController.apply(preset, curMirrored)
    }

    // ---- Preset Hz/VRR Lock helpers ----

    function applyPresetLock(preset) {
        if (!preset || preset.lockProfile !== true || !Array.isArray(preset.outputs)) {
            root.clearPresetLock(true)
            return
        }
        var pool = (displayCtrl.allMonitors && displayCtrl.allMonitors.length > 0) ? displayCtrl.allMonitors : displayCtrl.monitors
        var resolved = PresetModel.resolvePreset(preset, pool, ProfileModel.matchMonitors)
        if (!resolved.exact) return
        var byEntryId = {}
        for (let i = 0; i < preset.outputs.length; i++) {
            let out = preset.outputs[i]
            let live = resolved.byIndex[i]
            if (!live) continue
            let entryId = ""
            for (let c = 0; c < root.configuredMonitors.length; c++) {
                let conf = root.configuredMonitors[c]
                let matched = root.matchedLiveById[conf.id]
                if ((matched && matched.name === live.name) || conf.name === live.name) {
                    entryId = conf.id
                    break
                }
            }
            if (entryId !== "" && out.mode && out.mode !== "") {
                byEntryId[entryId] = { mode: out.mode, vrr: out.vrr }
            }
        }
        root.presetProfileLock = { presetName: preset.name, byEntryId: byEntryId }
        root.appliedState = ({})
        console.log("[Battery Display Profiles] Applied preset Hz/VRR lock:", preset.name)
    }

    function clearPresetLock(silent) {
        if (!root.presetProfileLock || root.presetProfileLock.presetName === "") return false
        console.log("[Battery Display Profiles] Cleared preset Hz/VRR lock:", root.presetProfileLock.presetName)
        root.presetProfileLock = ({ presetName: "", byEntryId: ({}) })
        root.appliedState = ({})
        if (!silent) {
            root.showManualOsd("Preset unlocked", "󰌿")
            root.tryApplyProfiles()
        }
        return true
    }

    // ---- Fullscreen / Game Smart Boost evaluation ----

    function fullscreenBoostAllowedForTier(tier) {
        if (root.fullscreenBoost === "off") return false
        if (tier === "ac") return true
        if (tier === "lowBattery" && root.fullscreenBoostSkipLowBattery) return false
        return root.fullscreenBoostOnBattery
    }

    function evaluateFullscreenBoost() {
        var nextMap = ({})
        if (root.fullscreenBoostAllowedForTier(root.powerTier)) {
            let toplevels = Hyprland.toplevels ? Hyprland.toplevels.values : []
            nextMap = ProfileModel.detectFullscreenBoostMonitors(
                toplevels,
                displayCtrl.monitors || [],
                root.fullscreenBoost
            )
        }

        var prevKeys = Object.keys(root.fullscreenBoostByMonitor || {})
        var nextKeys = Object.keys(nextMap)
        var changed = prevKeys.length !== nextKeys.length
        if (!changed) {
            for (let i = 0; i < nextKeys.length; i++) {
                let k = nextKeys[i]
                if (!root.fullscreenBoostByMonitor[k]) {
                    changed = true
                    break
                }
            }
        }
        if (!changed) return

        root.fullscreenBoostByMonitor = nextMap
        if (root.inactiveDimEnabled) {
            root.evaluateInactiveDim()
        }
        var nextApplied = Object.assign({}, root.appliedState)
        var affected = prevKeys.concat(nextKeys)
        for (let j = 0; j < affected.length; j++) {
            let monName = affected[j]
            for (let c = 0; c < root.configuredMonitors.length; c++) {
                let conf = root.configuredMonitors[c]
                let live = root.matchedLiveById[conf.id]
                if ((live && live.name === monName) || conf.name === monName) {
                    delete nextApplied[conf.id]
                }
            }
        }
        root.appliedState = nextApplied
        if (nextKeys.length > 0 && prevKeys.length === 0) {
            let info = nextMap[nextKeys[0]]
            console.log("[Battery Display Profiles] Fullscreen boost active on:", nextKeys.join(", "), info ? info.wmClass : "")
            root.showManualOsd((info && info.isGame) ? "Game Boost" : "Fullscreen Boost", "󰊴")
        } else if (nextKeys.length === 0 && prevKeys.length > 0) {
            console.log("[Battery Display Profiles] Fullscreen boost ended")
        }
        root.tryApplyProfiles()
    }

    // ---- Actions API (used by BarWidget shortcuts, panel UI, and IPC) ----

    function resolveTargets(target) {
        var key = String(target === null || target === undefined ? "" : target).trim()
        if (key === "" || key.toLowerCase() === "focused") {
            let liveList = displayCtrl.monitors || []
            let focusedLive = null
            for (let f = 0; f < liveList.length; f++) {
                if (liveList[f] && liveList[f].focused === true) {
                    focusedLive = liveList[f]
                    break
                }
            }
            if (!focusedLive && liveList.length > 0) focusedLive = liveList[0]
            if (!focusedLive) return []
            for (let c = 0; c < root.configuredMonitors.length; c++) {
                let entry = root.configuredMonitors[c]
                if (!entry.enabled) continue
                let matched = root.matchedLiveById[entry.id]
                if ((matched && matched.name === focusedLive.name) || entry.name === focusedLive.name) {
                    return [entry]
                }
            }
            return []
        }

        if (key.toLowerCase() === "all") {
            let all = []
            for (let i = 0; i < root.configuredMonitors.length; i++) {
                let conf = root.configuredMonitors[i]
                if (!conf.enabled) continue
                if (root.matchedLiveById[conf.id] || displayCtrl.findMonitor(conf.name)) {
                    all.push(conf)
                }
            }
            return all
        }

        for (let j = 0; j < root.configuredMonitors.length; j++) {
            let item = root.configuredMonitors[j]
            if (!item.enabled) continue
            let live = root.matchedLiveById[item.id]
            if (item.id === key || item.name === key || (live && live.name === key)) {
                return [item]
            }
        }
        return []
    }

    function modesForEntryAtCurrentRes(entry) {
        var live = root.matchedLiveById[entry.id] || displayCtrl.findMonitor(entry.name)
        if (!live) return []
        var curModes = displayCtrl.modesForCurrentResolution(live)
        return curModes.map(function(m) { return m.raw })
    }

    function formatTargetRateMsg(name, mode) {
        var p = DisplayModel.parseMode(mode)
        return name + " · " + (p ? (DisplayModel.formatChipRate(mode) + " Hz") : mode)
    }

    function formatShortRateOsd(mode, suffix) {
        var p = DisplayModel.parseMode(mode)
        var hz = p ? (DisplayModel.formatChipRate(mode) + " Hz") : String(mode || "")
        return suffix ? (hz + " · " + suffix) : hz
    }

    function stepHz(target, delta, wrap) {
        var targets = root.resolveTargets(target)
        if (targets.length === 0) return "error: no matching monitor"
        var messages = []
        var osdLabel = ""
        var shouldWrap = wrap === true
        for (let i = 0; i < targets.length; i++) {
            let entry = targets[i]
            let modes = root.modesForEntryAtCurrentRes(entry)
            if (modes.length === 0) continue
            let live = root.matchedLiveById[entry.id] || displayCtrl.findMonitor(entry.name)
            let currentEff = ProfileModel.effectiveTarget(entry, root.powerTier, root.manualOverrides[entry.id])
            let baseMode = currentEff.mode || (live ? displayCtrl.currentMode(live) : "")
            let nextMode = ProfileModel.stepRate(modes, baseMode, delta, shouldWrap)
            if (nextMode === "" || displayCtrl.modesEquivalent(nextMode, baseMode)) {
                messages.push(root.formatTargetRateMsg(live ? live.name : entry.name, baseMode))
                if (osdLabel === "") osdLabel = root.formatShortRateOsd(baseMode, "")
                continue
            }
            if (root.setManualOverride(entry.id, nextMode)) {
                messages.push(root.formatTargetRateMsg(live ? live.name : entry.name, nextMode))
                if (osdLabel === "") osdLabel = root.formatShortRateOsd(nextMode, "")
            }
        }
        if (messages.length === 0) return "error: no refresh modes available"
        root.showManualOsd(osdLabel || messages[0], "display")
        return messages.join(", ")
    }

    function cycleHz(target) {
        return root.stepHz(target, 1, true)
    }

    function toggleTierRate(target) {
        var targets = root.resolveTargets(target)
        if (targets.length === 0) return "error: no matching monitor"
        var messages = []
        var osdLabel = ""
        var osdIcon = "display"
        for (let i = 0; i < targets.length; i++) {
            let entry = targets[i]
            let live = root.matchedLiveById[entry.id] || displayCtrl.findMonitor(entry.name)
            let monName = live ? live.name : entry.name
            let plan = ProfileModel.toggleTierTargetMode(entry, root.powerTier, root.manualOverrides[entry.id])
            if (plan.action === "clear") {
                root.clearManualOverride(entry.id)
                messages.push(root.formatTargetRateMsg(monName, plan.mode) + " (Auto)")
                if (osdLabel === "") {
                    osdLabel = root.formatShortRateOsd(plan.mode, "Auto")
                    osdIcon = ProfileModel.tierIcon(root.powerTier)
                }
            } else if (plan.action === "override" && plan.mode !== "") {
                if (root.setManualOverride(entry.id, plan.mode)) {
                    messages.push(root.formatTargetRateMsg(monName, plan.mode))
                    if (osdLabel === "") {
                        let otherTier = ProfileModel.powerSource(root.powerTier) === "ac" ? "battery" : "ac"
                        osdLabel = root.formatShortRateOsd(plan.mode, ProfileModel.tierShortLabel(otherTier))
                        osdIcon = ProfileModel.tierIcon(otherTier)
                    }
                }
            }
        }
        if (messages.length === 0) return "error: no alternate mode configured"
        root.showManualOsd(osdLabel || messages[0], osdIcon)
        return messages.join(", ")
    }

    function resetHz(target) {
        var targets = root.resolveTargets(target)
        if (targets.length === 0) return "error: no matching monitor"
        var messages = []
        var osdLabel = ""
        for (let i = 0; i < targets.length; i++) {
            let entry = targets[i]
            let live = root.matchedLiveById[entry.id] || displayCtrl.findMonitor(entry.name)
            let monName = live ? live.name : entry.name
            root.clearManualOverride(entry.id)
            let base = ProfileModel.targetForTier(entry, root.powerTier)
            messages.push(root.formatTargetRateMsg(monName, base.mode) + " (Auto)")
            if (osdLabel === "") osdLabel = root.formatShortRateOsd(base.mode, "Auto")
        }
        root.showManualOsd(osdLabel || "Auto", ProfileModel.tierIcon(root.powerTier))
        return messages.join(", ")
    }

    function applyTierProfile(tier) {
        var t = String(tier === null || tier === undefined ? "" : tier).trim()
        var lower = t.toLowerCase()
        if (lower === "auto") {
            let cleared = 0
            for (let i = 0; i < root.configuredMonitors.length; i++) {
                if (root.clearManualOverride(root.configuredMonitors[i].id)) cleared++
            }
            root.clearPresetLock(true)
            let autoMsg = "Profile: Auto (" + ProfileModel.tierDisplayLabel(root.powerTier) + ")"
            root.showManualOsd("Auto · " + ProfileModel.tierShortLabel(root.powerTier), ProfileModel.tierIcon(root.powerTier))
            return autoMsg
        }
        var resolvedTier = lower === "lowbattery" || lower === "low" ? "lowBattery"
            : (lower === "battery" ? "battery" : (lower === "ac" ? "ac" : ""))
        if (resolvedTier === "") {
            return "error: unknown profile (use ac, battery, lowBattery, or auto)"
        }
        var messages = []
        var firstMode = ""
        for (let j = 0; j < root.configuredMonitors.length; j++) {
            let entry = root.configuredMonitors[j]
            if (!entry.enabled) continue
            let target = ProfileModel.targetForTier(entry, resolvedTier)
            if (target.mode && root.setManualOverride(entry.id, target.mode)) {
                let live = root.matchedLiveById[entry.id]
                messages.push(root.formatTargetRateMsg(live ? live.name : entry.name, target.mode))
                if (firstMode === "") firstMode = target.mode
            }
        }
        var summary = "Profile: " + ProfileModel.tierDisplayLabel(resolvedTier) +
            (messages.length > 0 ? (" · " + messages.join(", ")) : "")
        var osdText = firstMode !== ""
            ? root.formatShortRateOsd(firstMode, ProfileModel.tierShortLabel(resolvedTier))
            : ProfileModel.tierShortLabel(resolvedTier)
        root.showManualOsd(osdText, ProfileModel.tierIcon(resolvedTier))
        return summary
    }

    function toggleMirror() {
        if (mirrorProc.running) return "busy: mirror toggle in progress"
        mirrorProc.command = ["omarchy-hyprland-monitor-internal-mirror", "toggle"]
        mirrorProc.running = true
        return "ok: toggling mirror"
    }

    function applyPresetByName(name) {
        var preset = PresetModel.findPresetByName(root.presets, name)
        if (!preset) return "error: preset not found"
        if (presetController.busy) return "busy: applying " + presetController.runningPreset
        if (root.processingQueue || displayCtrl.busy) return "busy: display operation in progress"
        root.pendingPresetName = preset.name
        var started = presetController.apply(preset, root.mirroredNow)
        if (!started) {
            root.pendingPresetName = ""
            return "error: preset does not match connected monitors"
        }
        return "ok: applying " + preset.name
    }

    function boostHz(target, minutes) {
        var mins = Math.max(0, Math.round(Number(minutes) || 60))
        var targets = root.resolveTargets(target)
        if (targets.length === 0) return "error: no matching monitor"
        var messages = []
        var osdLabel = ""
        for (let i = 0; i < targets.length; i++) {
            let entry = targets[i]
            let live = root.matchedLiveById[entry.id] || displayCtrl.findMonitor(entry.name)
            if (!live) continue
            let highMode = displayCtrl.highestMode(live)
            if (highMode && root.setManualOverride(entry.id, highMode, mins)) {
                messages.push(root.formatTargetRateMsg(live.name, highMode) + (mins > 0 ? (" (" + mins + "m)") : ""))
                if (osdLabel === "") osdLabel = root.formatShortRateOsd(highMode, mins > 0 ? (mins >= 60 ? (Math.round(mins / 60) + "h") : (mins + "m")) : "Hold")
            }
        }
        if (messages.length === 0) return "error: could not apply boost"
        root.showManualOsd(osdLabel || messages[0], "󰔛")
        return messages.join(", ")
    }

    function saveCurrentAsPreset(name, options) {
        var cleanName = PresetModel.sanitizeName(name)
        if (cleanName === "") return "error: invalid preset name"
        var opts = (options && typeof options === "object") ? Object.assign({}, options) : {}
        if (opts.lockProfile === true) {
            let modesByName = {}
            let vrrByName = {}
            let liveList = displayCtrl.monitors || []
            for (let m = 0; m < liveList.length; m++) {
                let lm = liveList[m]
                if (!lm || !lm.name) continue
                modesByName[lm.name] = displayCtrl.currentMode(lm)
                for (let c = 0; c < root.configuredMonitors.length; c++) {
                    let conf = root.configuredMonitors[c]
                    let matched = root.matchedLiveById[conf.id]
                    if ((matched && matched.name === lm.name) || conf.name === lm.name) {
                        let eff = ProfileModel.effectiveTarget(conf, root.powerTier, root.manualOverrides[conf.id])
                        vrrByName[lm.name] = eff.vrr
                        break
                    }
                }
            }
            opts.modesByName = modesByName
            opts.vrrByName = vrrByName
        }
        var captured = PresetModel.captureLayout(cleanName, displayCtrl.monitors || [], root.mirroredNow, opts)
        if (!captured) {
            return opts.disableInternal ? "error: connect an external display first" : "error: no active displays to capture"
        }
        var existing = PresetModel.findPresetByName(root.presets, cleanName)
        if (existing) {
            captured.autoApply = existing.autoApply
        }
        var nextList = PresetModel.upsertPreset(root.presets, captured)
        if (nextList.length === root.presets.length && !existing) {
            return "error: preset limit reached (" + PresetModel.MAX_PRESETS + ")"
        }
        root.presets = nextList
        root.persistKey("presets", nextList, true)
        var msg = (existing ? "updated: " : "saved: ") + captured.name
        root.showManualOsd((existing ? "Updated: " : "Saved: ") + captured.name, "󰍺")
        return msg
    }

    function renamePreset(oldName, newName) {
        var existing = PresetModel.findPresetByName(root.presets, oldName)
        if (!existing) return "error: preset not found"
        var cleanNew = PresetModel.sanitizeName(newName)
        if (cleanNew === "") return "error: invalid preset name"
        var collide = PresetModel.findPresetByName(root.presets, cleanNew)
        if (collide && collide.name.toLowerCase() !== existing.name.toLowerCase()) {
            return "error: name already exists"
        }
        var nextList = PresetModel.renamePreset(root.presets, existing.name, cleanNew)
        root.presets = nextList
        if (root.presetProfileLock && root.presetProfileLock.presetName.toLowerCase() === existing.name.toLowerCase()) {
            root.presetProfileLock = Object.assign({}, root.presetProfileLock, { presetName: cleanNew })
        }
        root.persistKey("presets", nextList, true)
        return "renamed: " + cleanNew
    }

    function duplicatePreset(name) {
        var existing = PresetModel.findPresetByName(root.presets, name)
        if (!existing) return "error: preset not found"
        if (root.presets.length >= PresetModel.MAX_PRESETS) {
            return "error: preset limit reached (" + PresetModel.MAX_PRESETS + ")"
        }
        var copyName = PresetModel.nextCopyName(root.presets, existing.name)
        var nextList = PresetModel.duplicatePreset(root.presets, existing.name)
        if (nextList.length === root.presets.length) return "error: could not duplicate preset"
        root.presets = nextList
        root.persistKey("presets", nextList, true)
        return "duplicated: " + copyName
    }

    function setPresetFlags(name, flags) {
        var existing = PresetModel.findPresetByName(root.presets, name)
        if (!existing) return "error: preset not found"
        var nextList = PresetModel.setPresetFlags(root.presets, existing.name, flags)
        root.presets = nextList
        root.persistKey("presets", nextList, true)
        return "ok: updated " + existing.name
    }

    function deletePreset(name) {
        var existing = PresetModel.findPresetByName(root.presets, name)
        if (!existing) return "error: preset not found"
        var nextList = PresetModel.removePreset(root.presets, existing.name)
        root.presets = nextList
        if (root.presetProfileLock && root.presetProfileLock.presetName.toLowerCase() === existing.name.toLowerCase()) {
            root.clearPresetLock(true)
        }
        root.persistKey("presets", nextList, true)
        return "deleted: " + existing.name
    }

    function requestPanel(action) {
        if (!root.uiAttached) {
            return "error: bar widget not active"
        }
        var act = String(action || "toggle")
        if (act !== "close" && projectOverlay.opened) {
            projectOverlay.close()
        }
        root.panelRequested(act)
        return "ok"
    }

    function runNightlightAction(action) {
        var act = String(action || "toggle")
        if (act !== "enable" && act !== "disable" && act !== "toggle") act = "toggle"
        var cmd = act === "toggle"
            ? "omarchy-shell nightlight toggle >/dev/null 2>&1 || omarchy-toggle-nightlight"
            : ("omarchy-shell nightlight " + act + " >/dev/null 2>&1")
        if (!nightlightProc.running) {
            nightlightProc.command = ["sh", "-c", cmd]
            nightlightProc.running = true
        }
    }

    function toggleNightlight() {
        root.nightlightAutoEngaged = false
        root.runNightlightAction("toggle")
        root.showManualOsd("Night Light toggled", "󰖔")
        return "ok: toggling nightlight"
    }

    function setNightlightAuto(mode) {
        var next = ProfileModel.sanitizeNightlightAuto(mode)
        root.nightlightAuto = next
        root.persistKey("nightlightAuto", next, false)
        root.applyNightlightForTier(root.powerTier)
        return "ok: nightlightAuto=" + next
    }

    function applyNightlightForTier(tier) {
        var shouldEnable = (root.nightlightAuto === "battery" && (tier === "battery" || tier === "lowBattery")) ||
            (root.nightlightAuto === "lowBattery" && tier === "lowBattery")
        if (shouldEnable) {
            if (!root.nightlightAutoEngaged) {
                root.nightlightAutoEngaged = true
                root.runNightlightAction("enable")
            }
        } else if (root.nightlightAutoEngaged) {
            root.nightlightAutoEngaged = false
            root.runNightlightAction("disable")
        }
    }

    function setPresetAutoApply(name, enabled) {
        var existing = PresetModel.findPresetByName(root.presets, name)
        if (!existing) return "error: preset not found"
        var nextList = PresetModel.setAutoApply(root.presets, existing.name, enabled, ProfileModel.matchMonitors, ProfileModel.isWeakSerial)
        root.presets = nextList
        root.persistKey("presets", nextList, true)
        return "ok: " + existing.name + " auto=" + (enabled ? "on" : "off")
    }

    function setShowHzBadge(enabled) {
        var next = Boolean(enabled)
        root.showHzBadge = next
        root.persistKey("showHzBadge", next, true)
        return "ok: showHzBadge=" + next
    }

    function setBarShortcuts(enabled) {
        var next = Boolean(enabled)
        root.barShortcuts = next
        root.persistKey("barShortcuts", next, true)
        return "ok: barShortcuts=" + next
    }

    function setSwitchFeedback(mode) {
        var next = ProfileModel.sanitizeFeedback(mode)
        root.switchFeedback = next
        root.persistKey("switchFeedback", next, false)
        return "ok: switchFeedback=" + next
    }

    function setFullscreenBoost(mode) {
        var next = ProfileModel.sanitizeFullscreenBoost(mode)
        root.fullscreenBoost = next
        root.persistKey("fullscreenBoost", next, false)
        if (next === "off") {
            if (Object.keys(root.fullscreenBoostByMonitor).length > 0) {
                root.fullscreenBoostByMonitor = ({})
                root.appliedState = ({})
                root.tryApplyProfiles()
            }
        } else {
            fullscreenDebounce.restart()
        }
        return "ok: fullscreenBoost=" + next
    }

    function setFullscreenBoostVrr(vrrVal) {
        var coerced = ProfileModel.coerceVrr(vrrVal)
        root.fullscreenBoostVrr = coerced
        root.persistKey("fullscreenBoostVrr", coerced, true)
        if (Object.keys(root.fullscreenBoostByMonitor).length > 0) {
            root.appliedState = ({})
            root.tryApplyProfiles()
        }
        return "ok: fullscreenBoostVrr=" + String(coerced)
    }

    function setFullscreenBoostOnBattery(enabled) {
        var next = Boolean(enabled)
        root.fullscreenBoostOnBattery = next
        root.persistKey("fullscreenBoostOnBattery", next, true)
        if (root.fullscreenBoost !== "off") {
            root.evaluateFullscreenBoost()
        }
        return "ok: fullscreenBoostOnBattery=" + next
    }

    // ---- Overlays, Projection, Orientation, Live Brightness, Edges & Dimming ----

    function activeLayoutRects(monitorsList) {
        var activeRects = []
        var dList = Array.isArray(monitorsList) ? monitorsList : (root.liveMonitors || [])
        for (let r = 0; r < dList.length; r++) {
            let dm = dList[r]
            if (dm && dm.width > 0 && (!dm.mirrorOf || dm.mirrorOf === "none")) {
                activeRects.push(DisplayModel.logicalRect(dm))
            }
        }
        return activeRects
    }

    function clearLayoutActionError() {
        svcLayoutActions.clearError()
    }

    function clearLayoutRecoveryState() {
        svcLayoutActions.clearRecoveryState()
    }

    function setScale(name, scale) {
        svcLayoutActions.setScale(name, scale)
    }

    function setMirror(enabled, currentMirrorEnabled) {
        svcLayoutActions.setMirror(enabled, currentMirrorEnabled)
    }

    function setRotation(name, degrees) {
        svcLayoutActions.setRotation(name, degrees)
    }

    function placeShown(monitorName, side) {
        var current = root.activeLayoutRects(root.liveMonitors)
        if (!monitorName || current.length <= 1) return
        svcLayoutActions.applyLayout(
            function() { return DisplayModel.placeDisplay(root.activeLayoutRects(root.liveMonitors), monitorName, side) },
            current
        )
    }

    function dropLayout(monitorName, x, y, snap) {
        var current = root.activeLayoutRects(root.liveMonitors)
        if (!monitorName || current.length <= 1) return
        svcLayoutActions.applyLayout(
            function() { return DisplayModel.dropDisplay(root.activeLayoutRects(root.liveMonitors), monitorName, x, y, snap) },
            current
        )
    }

    function identifyMonitors() {
        if ((root.liveMonitors || []).length === 0) {
            displayCtrl.discoverMonitors()
        }
        identifyOverlay.flash()
        return "ok: identifying"
    }

    function projectPress() {
        if (root.uiAttached && !projectOverlay.opened) {
            root.panelRequested("close")
        }
        projectOverlay.press()
        return "ok: project"
    }

    function projectCommit() {
        projectOverlay.commit()
        return "ok: commit"
    }

    function applyProjection(mode, side) {
        var cleanMode = String(mode || "").trim().toLowerCase()
        var cleanSide = String(side || root.projectionInfo.side || "right").trim().toLowerCase()
        var ok = svcLayoutActions.applyProjection(cleanMode, cleanSide, root.allLiveMonitors)
        if (!ok) return "error: projection unavailable"
        root.showManualOsd("Layout: " + cleanMode, "󰍺")
        return "ok: " + cleanMode
    }

    function resolveLiveConnector(target) {
        var key = String(target === null || target === undefined ? "" : target).trim()
        var list = root.liveMonitors || []
        if (key === "" || key.toLowerCase() === "focused") {
            for (let i = 0; i < list.length; i++) {
                if (list[i] && list[i].focused) return String(list[i].name || "")
            }
            return list.length > 0 ? String(list[0].name || "") : ""
        }
        for (let j = 0; j < list.length; j++) {
            if (list[j] && list[j].name === key) return key
        }
        for (let c = 0; c < root.configuredMonitors.length; c++) {
            let conf = root.configuredMonitors[c]
            if (conf.id === key || conf.name === key) {
                let live = root.matchedLiveById[conf.id]
                if (live && live.name) return String(live.name)
            }
        }
        return ""
    }

    function rotateTarget(target, degrees) {
        if (degrees === null || degrees === undefined || String(degrees).trim() === "") {
            return "error: degrees must be 0, 90, 180, or 270"
        }
        var deg = Number(degrees)
        if (!isFinite(deg) || (deg !== 0 && deg !== 90 && deg !== 180 && deg !== 270)) {
            return "error: degrees must be 0, 90, 180, or 270"
        }
        var connector = root.resolveLiveConnector(target)
        if (!DisplayModel.isSafeConnectorName(connector)) return "error: no matching monitor"
        if (!svcLayoutActions.setRotation(connector, deg)) return "error: invalid rotation"
        root.showManualOsd(connector + " · " + deg + "°", "󰑵")
        return "ok: " + connector + " " + deg
    }

    function sendWindowToTarget(target) {
        var connector = root.resolveLiveConnector(target)
        if (!DisplayModel.isSafeConnectorName(connector)) return "error: no matching monitor"
        if (!svcLayoutActions.sendActiveWindow(connector)) return "error: failed to move window"
        root.showManualOsd("Window → " + connector, "󰖲")
        return "ok: window -> " + connector
    }

    function sendWorkspaceToTarget(target) {
        var connector = root.resolveLiveConnector(target)
        if (!DisplayModel.isSafeConnectorName(connector)) return "error: no matching monitor"
        if (!svcLayoutActions.moveCurrentWorkspace(connector)) return "error: failed to move workspace"
        root.showManualOsd("Workspace → " + connector, "󰕮")
        return "ok: workspace -> " + connector
    }

    function refreshLiveBrightness(monitorName) {
        if (monitorName && DisplayModel.isSafeConnectorName(monitorName)) {
            brightnessController.readMonitorOnce(monitorName, "ui")
            return
        }
        var list = root.liveMonitors || []
        for (let i = 0; i < list.length; i++) {
            if (list[i] && DisplayModel.isSafeConnectorName(list[i].name)) {
                brightnessController.readMonitorOnce(list[i].name, "ui")
            }
        }
    }

    function setLiveBrightness(monitorName, percent, linked) {
        var pct = Math.max(1, Math.min(100, Math.round(Number(percent))))
        if (!isFinite(pct)) return false
        var targets = []
        if (linked === true) {
            let list = root.liveMonitors || []
            for (let i = 0; i < list.length; i++) {
                let nm = list[i] ? String(list[i].name || "") : ""
                if (DisplayModel.isSafeConnectorName(nm) && typeof root.liveBrightnessByMonitor[nm] === "number") {
                    targets.push(nm)
                }
            }
        } else if (DisplayModel.isSafeConnectorName(String(monitorName || ""))) {
            targets.push(String(monitorName))
        }
        if (targets.length === 0) return false
        var nextLive = Object.assign({}, root.liveBrightnessByMonitor)
        var nextDimmed = Object.assign({}, root.dimmedMonitors)
        var dimChanged = false
        for (let t = 0; t < targets.length; t++) {
            let nm = targets[t]
            nextLive[nm] = pct
            if (nextDimmed.hasOwnProperty(nm)) {
                delete nextDimmed[nm]
                dimChanged = true
            }
            brightnessController.writeMonitorOnce(nm, linked === true ? "uiLinked" : "ui", pct)
        }
        root.liveBrightnessByMonitor = nextLive
        if (dimChanged) root.saveDimmedState(nextDimmed)
        return true
    }

    function setBrightnessTarget(target, percent) {
        var connector = root.resolveLiveConnector(target)
        if (!DisplayModel.isSafeConnectorName(connector)) return "error: no matching monitor"
        if (!root.setLiveBrightness(connector, percent, false)) return "error: invalid brightness"
        return "ok: " + connector + " " + Math.max(1, Math.min(100, Math.round(Number(percent)))) + "%"
    }

    function refreshNightlightTemp() {
        if (!nightlightTempReadProc.running) {
            nightlightTempReadProc.command = ["hyprctl", "hyprsunset", "temperature"]
            nightlightTempReadProc.running = true
        }
    }

    function dispatchNightlightTemp(target) {
        var script = 'command -v hyprsunset >/dev/null || exit 1; ' +
            'if ! pgrep -x hyprsunset >/dev/null 2>&1; then ' +
            '  (setsid uwsm-app -- hyprsunset >/dev/null 2>&1 || setsid hyprsunset >/dev/null 2>&1) & ' +
            '  sleep 0.3; ' +
            'fi; ' +
            'hyprctl hyprsunset temperature "$1" >/dev/null 2>&1; ' +
            'omarchy-shell -q nightlight refresh >/dev/null 2>&1 || true'
        nightlightTempWriteProc.command = ["bash", "-c", script, "nightlight-temp", String(target)]
        nightlightTempWriteProc.running = true
    }

    function setNightlightTemp(kelvin) {
        var target = ProfileModel.sanitizeNightlightTemp(kelvin)
        root.nightlightTemp = target
        if (nightlightTempWriteProc.running) {
            root.pendingNightlightTempTarget = target
            return "ok: queued " + target + "K"
        }
        root.pendingNightlightTempTarget = -1
        root.dispatchNightlightTemp(target)
        return "ok: " + target + "K"
    }

    function writeManagedToggle(targetPath, content, liveEvalLua) {
        if (!targetPath) return
        var dir = root.hyprTogglesDir
        var script =
            'dir="$1"; path="$2"; content="$3"; eval_lua="$4"; ' +
            'mkdir -p "$dir" || exit 1; ' +
            '[[ -d "$dir" && ! -L "$dir" && -O "$dir" ]] || exit 1; ' +
            'if [[ -n "$content" ]]; then ' +
            '  if [[ -e "$path" || -L "$path" ]]; then [[ -f "$path" && ! -L "$path" && -O "$path" ]] || exit 1; fi; ' +
            '  tmp=$(mktemp "$dir/.hazem-display.XXXXXX") || exit 1; ' +
            '  printf "%s" "$content" >"$tmp" && mv -f "$tmp" "$path" || { rm -f "$tmp"; exit 1; }; ' +
            'else ' +
            '  rm -f "$path"; ' +
            'fi; ' +
            'if [[ -n "$eval_lua" ]]; then hyprctl eval "$eval_lua" >/dev/null 2>&1 || true; fi'
        var cmd = ["bash", "-c", script, "toggle-write", dir, targetPath, String(content || ""), String(liveEvalLua || "")]
        if (toggleWriteProc.running) {
            root.pendingToggleWrites = root.pendingToggleWrites.concat([cmd])
            return
        }
        toggleWriteProc.command = cmd
        toggleWriteProc.running = true
    }

    function syncEdgesToggle(enabled) {
        root.edgesToggleSynced = true
        var scriptPath = root.edgesScriptPath
        if (enabled && /^\/[^"\\\x00-\x1f\x7f]{1,1024}$/.test(scriptPath)) {
            let content = '-- Managed by hazem.battery.display (cursor edge crossing)\npcall(dofile, "' + scriptPath + '")\n'
            let liveLua = 'pcall(dofile, "' + scriptPath + '")'
            root.writeManagedToggle(root.edgesTogglePath, content, liveLua)
        } else {
            let stopLua = 'if hazem_display_edges_timer then hazem_display_edges_timer:set_enabled(false); hazem_display_edges_timer = nil end'
            root.writeManagedToggle(root.edgesTogglePath, "", stopLua)
        }
    }

    function setCursorEdgeCrossing(enabled) {
        var next = Boolean(enabled)
        root.cursorEdgeCrossing = next
        root.persistKey("cursorEdgeCrossing", next, true)
        root.syncEdgesToggle(next)
        return "ok: cursorEdgeCrossing=" + next
    }

    function syncOrientationToggle() {
        var firstSync = !root.orientationToggleSynced
        root.orientationToggleSynced = true
        if (!root.verticalOrientationRules) {
            if (firstSync || root.lastOrientationLua !== "") {
                let hadWorkspaceRules = root.lastOrientationLua.indexOf("hl.workspace_rule") >= 0
                let resetParts = []
                let touched = Array.isArray(root.lastOrientationInputKinds) ? root.lastOrientationInputKinds : []
                for (let k = 0; k < touched.length; k++) {
                    resetParts.push("hl.config({ input = { " + touched[k] + " = { transform = 0 } } })")
                }
                root.lastOrientationLua = ""
                root.lastOrientationInputKinds = []
                root.writeManagedToggle(root.orientationTogglePath, "", resetParts.join("\n"))
                if (!firstSync && hadWorkspaceRules) {
                    root.showManualOsd("Reload Hyprland to clear vertical rules", "󰑵")
                }
            }
            return
        }
        var anyRotated = false
        var list = root.liveMonitors || []
        for (let i = 0; i < list.length; i++) {
            if (list[i] && Number(list[i].transform) > 0) {
                anyRotated = true
                break
            }
        }
        if (!anyRotated) {
            if (firstSync || root.lastOrientationLua !== "") {
                root.lastOrientationLua = ""
                root.writeManagedToggle(root.orientationTogglePath, "", "")
            }
            return
        }
        if (!boundInputQueryProc.running) {
            let q = 'for k in tablet touchdevice; do ' +
                'v=$(hyprctl getoption "input:$k:output" -j 2>/dev/null | jq -r ".str // empty"); ' +
                'echo "$k:$v"; done'
            boundInputQueryProc.command = ["bash", "-c", q]
            boundInputQueryProc.running = true
        }
    }

    function applyOrientationLuaWithInputs(inputs) {
        var lua = DimModel.buildOrientationLua(root.liveMonitors || [], inputs || {})
        if (lua === root.lastOrientationLua) return
        root.lastOrientationLua = lua
        var touched = []
        for (let k = 0; k < DimModel.INPUT_KINDS.length; k++) {
            let kind = DimModel.INPUT_KINDS[k]
            if (lua.indexOf(kind + " = { transform =") >= 0) {
                touched.push(kind)
            }
        }
        root.lastOrientationInputKinds = touched
        root.writeManagedToggle(root.orientationTogglePath, lua, lua)
    }

    function setVerticalOrientationRules(enabled) {
        var next = Boolean(enabled)
        root.verticalOrientationRules = next
        root.persistKey("verticalOrientationRules", next, true)
        root.syncOrientationToggle()
        return "ok: verticalOrientationRules=" + next
    }

    function setVerticalWallpaper(enabled) {
        var next = Boolean(enabled)
        root.verticalWallpaper = next
        root.persistKey("verticalWallpaper", next, true)
        return "ok: verticalWallpaper=" + next
    }

    function setAutoIdentifyOnOpen(enabled) {
        var next = Boolean(enabled)
        root.autoIdentifyOnOpen = next
        root.persistKey("autoIdentifyOnOpen", next, true)
        return "ok: autoIdentifyOnOpen=" + next
    }

    function loadDimmedState() {
        var raw = dimmedFile.text()
        if (typeof raw !== "string" || raw.trim() === "") {
            root.dimmedMonitors = ({})
            root.dimmedLoaded = true
            return
        }
        try {
            let parsed = JSON.parse(raw)
            root.dimmedMonitors = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
        } catch (e) {
            root.dimmedMonitors = ({})
        }
        root.dimmedLoaded = true
        if (!root.inactiveDimEnabled && Object.keys(root.dimmedMonitors).length > 0) {
            root.restoreAllDimmed()
        }
    }

    function saveDimmedState(nextMap) {
        root.dimmedMonitors = nextMap
        var text = JSON.stringify(nextMap, null, 2) + "\n"
        if (!root.stateDirReady) {
            root.pendingDimmedWriteText = text
            root.ensureStateDir()
            return
        }
        dimmedFile.setText(text)
    }

    function isDimPaused() {
        return Object.keys(root.fullscreenBoostByMonitor || {}).length > 0
    }

    function restoreAllDimmed() {
        inactiveDimTimer.stop()
        var names = Object.keys(root.dimmedMonitors || {})
        if (names.length === 0) return
        var old = root.dimmedMonitors
        root.saveDimmedState({})
        for (let i = 0; i < names.length; i++) {
            let nm = names[i]
            let prev = Number(old[nm])
            if (DisplayModel.isSafeConnectorName(nm) && isFinite(prev) && prev >= 1 && prev <= 100) {
                brightnessController.writeMonitorOnce(nm, "dimRestore", prev)
            }
        }
    }

    function evaluateInactiveDim() {
        var monitors = root.liveMonitors || []
        var focusedName = ""
        for (let i = 0; i < monitors.length; i++) {
            if (monitors[i] && monitors[i].focused) {
                focusedName = String(monitors[i].name || "")
                break
            }
        }
        var res = DimModel.evaluateDimStep(
            monitors,
            focusedName,
            root.lastFocusedByMonitor,
            root.dimmedMonitors,
            {
                enabled: root.inactiveDimEnabled,
                minutes: root.inactiveDimMinutes,
                level: root.inactiveDimLevel
            },
            Date.now(),
            root.isDimPaused()
        )
        root.lastFocusedByMonitor = res.updatedLastFocused

        if (res.toRestore.length > 0) {
            let nextDimmed = Object.assign({}, root.dimmedMonitors)
            for (let r = 0; r < res.toRestore.length; r++) {
                let nm = res.toRestore[r]
                let prev = Number(nextDimmed[nm])
                delete nextDimmed[nm]
                if (DisplayModel.isSafeConnectorName(nm) && isFinite(prev) && prev >= 1 && prev <= 100) {
                    brightnessController.writeMonitorOnce(nm, "dimRestore", prev)
                }
            }
            root.saveDimmedState(nextDimmed)
        }

        for (let d = 0; d < res.toDim.length; d++) {
            let dName = res.toDim[d]
            if (DisplayModel.isSafeConnectorName(dName)) {
                brightnessController.readMonitorOnce(dName, "dimRead")
            }
        }

        if (res.nextWaitMs > 0) {
            inactiveDimTimer.interval = Math.max(500, Math.min(2147483647, res.nextWaitMs))
            inactiveDimTimer.restart()
        } else {
            inactiveDimTimer.stop()
        }
    }

    function setInactiveDimEnabled(enabled) {
        var next = Boolean(enabled)
        root.inactiveDimEnabled = next
        root.persistKey("inactiveDimEnabled", next, true)
        if (!next) {
            root.restoreAllDimmed()
        } else {
            root.evaluateInactiveDim()
        }
        return "ok: inactiveDimEnabled=" + next
    }

    function setInactiveDimMinutes(minutes) {
        var next = DimModel.sanitizeDimMinutes(minutes)
        root.inactiveDimMinutes = next
        root.persistKey("inactiveDimMinutes", next, true)
        if (root.inactiveDimEnabled) root.evaluateInactiveDim()
        return "ok: inactiveDimMinutes=" + next
    }

    function setInactiveDimLevel(level) {
        var next = DimModel.sanitizeDimLevel(level)
        root.inactiveDimLevel = next
        root.persistKey("inactiveDimLevel", next, true)
        if (root.inactiveDimEnabled && !root.isDimPaused()) {
            let dimmedNames = Object.keys(root.dimmedMonitors || {})
            for (let i = 0; i < dimmedNames.length; i++) {
                let nm = dimmedNames[i]
                if (DisplayModel.isSafeConnectorName(nm)) {
                    brightnessController.writeMonitorOnce(nm, "dimWrite", next)
                }
            }
        }
        return "ok: inactiveDimLevel=" + next
    }

    function presetsJson() {
        return JSON.stringify(root.presets)
    }

    function diagnoseJson() {
        return JSON.stringify(ProfileModel.buildDiagnostics({
            configuredMonitors: root.configuredMonitors,
            matchedLiveById: root.matchedLiveById,
            failedBrightness: brightnessController.failedMonitors,
            manualOverrides: root.manualOverrides,
            fullscreenBoostByMonitor: root.fullscreenBoostByMonitor,
            powerTier: root.powerTier,
            uiAttached: root.uiAttached,
            configLoaded: root.configLoaded,
            configValid: root.configValid,
            lowBatteryThreshold: root.lowBatteryThreshold,
            fullscreenBoost: root.fullscreenBoost,
            nightlightAuto: root.nightlightAuto,
            presets: root.presets,
            activePresetName: root.activePresetName,
            presetLockName: root.presetProfileLock ? root.presetProfileLock.presetName : "",
            nowMs: Date.now()
        }), null, 2)
    }

    function exportConfigJson() {
        return JSON.stringify({
            monitors: root.configuredMonitors,
            lowBatteryThreshold: root.lowBatteryThreshold,
            presets: root.presets,
            showHzBadge: root.showHzBadge,
            barShortcuts: root.barShortcuts,
            switchFeedback: root.switchFeedback,
            fullscreenBoost: root.fullscreenBoost,
            fullscreenBoostVrr: root.fullscreenBoostVrr,
            fullscreenBoostOnBattery: root.fullscreenBoostOnBattery,
            nightlightAuto: root.nightlightAuto,
            cursorEdgeCrossing: root.cursorEdgeCrossing,
            verticalOrientationRules: root.verticalOrientationRules,
            verticalWallpaper: root.verticalWallpaper,
            autoIdentifyOnOpen: root.autoIdentifyOnOpen,
            inactiveDimEnabled: root.inactiveDimEnabled,
            inactiveDimMinutes: root.inactiveDimMinutes,
            inactiveDimLevel: root.inactiveDimLevel
        }, null, 2)
    }

    function stateJson() {
        var now = Date.now()
        var monitorsOut = []
        var anyEnabled = false
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            let conf = root.configuredMonitors[i]
            let live = root.matchedLiveById[conf.id] || null
            if (live && conf.enabled) anyEnabled = true
            let curMode = live ? displayCtrl.currentMode(live) : ""
            let parsed = DisplayModel.parseMode(curMode)
            let ov = root.manualOverrides[conf.id] || null
            let ovActive = ov && ProfileModel.isOverrideActive(ov, root.powerTier, now)
            monitorsOut.push({
                id: conf.id,
                name: live ? live.name : conf.name,
                connected: live !== null,
                enabled: conf.enabled,
                mode: curMode,
                hz: parsed ? Number(DisplayModel.formatChipRate(curMode)) : null,
                override: ovActive ? ov.mode : null,
                overrideExpiresAt: (ovActive && Number(ov.expiresAt) > 0) ? Number(ov.expiresAt) : null,
                fullscreenBoost: live ? Boolean(root.fullscreenBoostByMonitor[live.name]) : false,
                lowBatteryBrightnessCap: ProfileModel.sanitizeBrightnessCap(conf.lowBatteryBrightnessCap)
            })
        }
        return JSON.stringify({
            tier: root.powerTier,
            uiAttached: root.uiAttached,
            paused: root.configuredMonitors.length > 0 && !anyEnabled,
            mirror: root.mirroredNow,
            activePreset: root.activePresetName,
            presetBusy: root.presetBusy,
            presetLock: root.presetProfileLock ? root.presetProfileLock.presetName : "",
            showHzBadge: root.showHzBadge,
            barShortcuts: root.barShortcuts,
            switchFeedback: root.switchFeedback,
            nightlightAuto: root.nightlightAuto,
            nightlightTemp: root.nightlightTemp,
            cursorEdgeCrossing: root.cursorEdgeCrossing,
            verticalOrientationRules: root.verticalOrientationRules,
            verticalWallpaper: root.verticalWallpaper,
            autoIdentifyOnOpen: root.autoIdentifyOnOpen,
            inactiveDimEnabled: root.inactiveDimEnabled,
            inactiveDimMinutes: root.inactiveDimMinutes,
            inactiveDimLevel: root.inactiveDimLevel,
            dimmedMonitors: Object.keys(root.dimmedMonitors || {}),
            projection: root.projectionInfo,
            liveBrightness: root.liveBrightnessByMonitor,
            fullscreenBoost: root.fullscreenBoost,
            fullscreenBoostVrr: root.fullscreenBoostVrr,
            fullscreenBoostOnBattery: root.fullscreenBoostOnBattery,
            fullscreenBoostActive: Object.keys(root.fullscreenBoostByMonitor || {}),
            monitors: monitorsOut,
            presets: root.presets.map(function(p) {
                return {
                    name: p.name,
                    autoApply: p.autoApply,
                    mirror: p.mirror,
                    disableInternal: p.disableInternal === true,
                    lockProfile: p.lockProfile === true,
                    outputs: p.outputs.length
                }
            })
        })
    }

    function findPluginBarEntry(config) {
        if (!config || typeof config !== "object") {
            return null
        }

        if (config.bar && config.bar.layout) {
            let sections = Object.keys(config.bar.layout)

            for (let sectionIndex = 0; sectionIndex < sections.length; sectionIndex++) {
                let section = config.bar.layout[sections[sectionIndex]]

                if (!Array.isArray(section)) {
                    continue
                }

                for (let itemIndex = 0; itemIndex < section.length; itemIndex++) {
                    let item = section[itemIndex]

                    if (
                        item &&
                        (item.id === "hazem.battery.display" || item.id === "battery-display-profiles")
                    ) {
                        return item
                    }
                }
            }
        }

        if (Array.isArray(config.plugins)) {
            for (let pluginIndex = 0; pluginIndex < config.plugins.length; pluginIndex++) {
                let plugin = config.plugins[pluginIndex]

                if (
                    plugin &&
                    (plugin.id === "hazem.battery.display" || plugin.id === "battery-display-profiles")
                ) {
                    return plugin
                }
            }
        }

        return null
    }

    function tryApplyProfiles() {
        if (!root.configLoaded || !root.configValid || !root.hasDiscoveredMonitors) {
            return
        }
        if (presetController.busy) {
            return
        }

        var tier = root.powerTier

        for (let i = 0; i < root.configuredMonitors.length; i++) {
            let conf = root.configuredMonitors[i]
            let entryId = conf.id
            let monitor = root.matchedLiveById[entryId] || null

            if (!conf.enabled) {
                continue
            }

            if (root.previewRevertEntryId !== "" && entryId === root.previewRevertEntryId) {
                console.log(
                    "[Battery Display Profiles] Skipping profile apply during resolution preview:",
                    entryId
                )
                continue
            }

            if (!monitor) {
                console.log(
                    "[Battery Display Profiles] Configured monitor is disconnected (skipped safely):",
                    entryId
                )
                continue
            }

            let monitorName = monitor.name
            let fsBoostObj = null
            if (root.fullscreenBoostByMonitor && root.fullscreenBoostByMonitor[monitorName] &&
                root.fullscreenBoostAllowedForTier(tier)) {
                let highMode = displayCtrl.highestMode(monitor)
                if (highMode && highMode !== "") {
                    fsBoostObj = { mode: highMode, vrr: root.fullscreenBoostVrr }
                }
            }
            let presetLockObj = (root.presetProfileLock && root.presetProfileLock.byEntryId &&
                root.presetProfileLock.byEntryId[entryId]) ? root.presetProfileLock.byEntryId[entryId] : null
            let target = ProfileModel.effectiveTarget(conf, tier, root.manualOverrides[entryId], {
                nowMs: Date.now(),
                fullscreenBoost: fsBoostObj,
                presetLock: presetLockObj
            })
            let targetMode = target.mode
            let targetVrr = target.vrr

            if (!targetMode || targetMode === "") {
                console.warn(
                    "[Battery Display Profiles] Missing mode for",
                    monitorName,
                    "in power tier:",
                    tier
                )
                continue
            }

            if (!displayCtrl.validateMode(monitorName, targetMode)) {
                console.warn(
                    "[Battery Display Profiles] Refusing unavailable mode for",
                    monitorName + ":",
                    targetMode
                )
                continue
            }

            let normalizedTarget = displayCtrl.normalizeMode(targetMode)
            let currentMode = displayCtrl.currentMode(monitor)

            // Check if already recorded as applied for this tier, mode, and VRR
            let lastState = root.appliedState[entryId]
            if (
                lastState &&
                lastState.tier === tier &&
                displayCtrl.modesEquivalent(lastState.mode, normalizedTarget) &&
                displayCtrl.modesEquivalent(currentMode, normalizedTarget) &&
                lastState.vrr === targetVrr
            ) {
                continue
            }

            // Check if physical monitor is already at the desired mode and VRR
            let vrrAlreadyMatches = (targetVrr === null) ||
                (targetVrr === 0 && monitor.vrr === false) ||
                (targetVrr === 1 && monitor.vrr === true) ||
                ((targetVrr === 2 || targetVrr === 3) && root.lastAppliedVrrById[entryId] === targetVrr)

            if (displayCtrl.modesEquivalent(currentMode, normalizedTarget) && vrrAlreadyMatches) {
                console.log(
                    "[Battery Display Profiles] Monitor",
                    monitorName,
                    "is already in desired state:",
                    normalizedTarget,
                    "(" + tier + (targetVrr !== null ? ", vrr=" + targetVrr : "") + ")"
                )
                let nextState = Object.assign({}, root.appliedState)
                nextState[entryId] = {
                    tier: tier,
                    mode: normalizedTarget,
                    vrr: targetVrr
                }
                root.appliedState = nextState
                continue
            }

            // Needs mode or VRR change — update queued item or append
            let updatedExisting = false
            for (let q = 0; q < root.pendingQueue.length; q++) {
                if (root.pendingQueue[q].entryId === entryId) {
                    if (q === 0 && root.processingQueue) {
                        // Already applying the exact same target — don't push a duplicate
                        let activeItem = root.pendingQueue[0]
                        if (activeItem.monitorName === monitorName &&
                            displayCtrl.modesEquivalent(activeItem.mode, normalizedTarget) &&
                            activeItem.vrr === targetVrr &&
                            activeItem.tier === tier) {
                            updatedExisting = true
                            break
                        }
                        // Otherwise keep looking for a later queued entry to update
                        continue
                    }
                    root.pendingQueue[q].monitorName = monitorName
                    root.pendingQueue[q].mode = normalizedTarget
                    root.pendingQueue[q].vrr = targetVrr
                    root.pendingQueue[q].tier = tier
                    root.pendingQueue[q].manual = target.overridden === true
                    updatedExisting = true
                    break
                }
            }

            if (!updatedExisting) {
                root.pendingQueue.push({
                    entryId: entryId,
                    monitorName: monitorName,
                    mode: normalizedTarget,
                    vrr: targetVrr,
                    tier: tier,
                    manual: target.overridden === true
                })
            }
        }

        root.processNextQueueItem()
    }

    function processNextQueueItem() {
        if (root.processingQueue) {
            return
        }
        if (root.pendingQueue.length === 0) {
            root.flushSwitchReport()
            root.flushPendingBrightnessRestores()
            return
        }

        var item = root.pendingQueue[0]
        root.processingQueue = true

        console.log(
            "[Battery Display Profiles] Applying profile for",
            item.monitorName + ":",
            "tier =", item.tier,
            "mode =", item.mode,
            item.vrr !== null ? ("vrr = " + item.vrr) : ""
        )

        var started = displayCtrl.applyMode(item.monitorName, item.mode, item.vrr)
        if (!started) {
            console.warn(
                "[Battery Display Profiles] Failed to initiate mode change for",
                item.monitorName
            )
            root.pendingQueue.shift()
            root.processingQueue = false
            root.processNextQueueItem()
        }
    }

    function flushPendingBrightnessRestores() {
        if (!root.brightnessLoaded) {
            return
        }
        if (root.processingQueue || root.pendingQueue.length > 0 || displayCtrl.busy) {
            return
        }
        if (brightnessController.busy) {
            return
        }

        var pendingIds = Object.keys(root.pendingBrightnessRestores)
        if (pendingIds.length === 0) {
            return
        }

        var restores = root.pendingBrightnessRestores
        root.pendingBrightnessRestores = ({})

        for (let i = 0; i < pendingIds.length; i++) {
            let entryId = pendingIds[i]
            let targetSource = restores[entryId]
            let entry = null
            for (let c = 0; c < root.configuredMonitors.length; c++) {
                if (root.configuredMonitors[c].id === entryId) {
                    entry = root.configuredMonitors[c]
                    break
                }
            }
            if (!entry || !entry.enabled || !entry.brightnessMemory) continue

            let live = root.matchedLiveById[entryId]
            if (!live) continue

            let perDisplay = root.brightnessState[entryId]
            let savedPct = perDisplay ? perDisplay[targetSource] : undefined
            if (typeof savedPct === "number" && isFinite(savedPct)) {
                brightnessController.enqueueWrite(entryId, live.name, targetSource, savedPct)
            }
        }
    }

    function updatePowerTier(skipDiscover) {
        var next = ProfileModel.resolvePowerTier(
            root.onBattery,
            root.batteryPercent,
            root.lowBatteryThreshold,
            root.powerTier
        )
        if (next === root.powerTier) {
            return false
        }

        var prev = root.powerTier
        root.powerTier = next
        console.log(
            "[Battery Display Profiles] Power tier changed:",
            prev, "->", next,
            "(onBattery=" + root.onBattery +
            ", percent=" + Math.round(root.batteryPercent) + "%" +
            ", threshold=" + root.lowBatteryThreshold + "%)"
        )

        var nextOverrides = Object.assign({}, root.manualOverrides)
        var overridesChanged = false
        for (let i = 0; i < root.configuredMonitors.length; i++) {
            let conf = root.configuredMonitors[i]
            if (nextOverrides[conf.id] && !ProfileModel.overrideSurvivesTierChange(conf, prev, next, nextOverrides[conf.id])) {
                delete nextOverrides[conf.id]
                overridesChanged = true
                console.log(
                    "[Battery Display Profiles] Cleared manual override for",
                    conf.name,
                    "on tier change (" + prev + " -> " + next + ")"
                )
            }
        }
        if (overridesChanged) {
            root.manualOverrides = nextOverrides
            root.rescheduleOverrideExpiryTimer()
        }
        if (root.fullscreenBoost !== "off") {
            root.evaluateFullscreenBoost()
        }

        var oldSource = ProfileModel.powerSource(prev)
        var newSource = ProfileModel.powerSource(next)
        var nextRestores = Object.assign({}, root.pendingBrightnessRestores)
        if (oldSource !== newSource) {
            for (let j = 0; j < root.configuredMonitors.length; j++) {
                let entry = root.configuredMonitors[j]
                if (!entry.enabled || !entry.brightnessMemory) continue
                let live = root.matchedLiveById[entry.id]
                if (!live) continue
                brightnessController.enqueueRead(entry.id, live.name, oldSource)
                nextRestores[entry.id] = newSource
            }
            root.pendingBrightnessRestores = nextRestores
        }

        // Eco Battery low-battery brightness cap (read before capping; restore on exit)
        if (next === "lowBattery" && prev !== "lowBattery") {
            for (let lc = 0; lc < root.configuredMonitors.length; lc++) {
                let capEntry = root.configuredMonitors[lc]
                if (!capEntry.enabled) continue
                let cap = ProfileModel.sanitizeBrightnessCap(capEntry.lowBatteryBrightnessCap)
                if (cap <= 0) continue
                let capLive = root.matchedLiveById[capEntry.id]
                if (!capLive) continue
                brightnessController.enqueueRead(capEntry.id, capLive.name, "preLowCap")
            }
        } else if (prev === "lowBattery" && next !== "lowBattery") {
            let nextPre = Object.assign({}, root.preLowCapBrightness)
            let preChanged = false
            for (let rc = 0; rc < root.configuredMonitors.length; rc++) {
                let rEntry = root.configuredMonitors[rc]
                if (!nextPre.hasOwnProperty(rEntry.id)) continue
                let savedPre = nextPre[rEntry.id]
                delete nextPre[rEntry.id]
                preChanged = true
                // Skip restoring pre-dim if brightnessMemory is already restoring AC brightness
                if (oldSource !== newSource && nextRestores[rEntry.id]) continue
                let rLive = root.matchedLiveById[rEntry.id]
                if (rEntry.enabled && rLive && typeof savedPre === "number" && isFinite(savedPre)) {
                    brightnessController.enqueueWrite(rEntry.id, rLive.name, "lowCapRestore", savedPre)
                }
            }
            if (preChanged) root.preLowCapBrightness = nextPre
        }

        // Optional Night Light auto-tier hook
        root.applyNightlightForTier(next)

        root.appliedState = ({})
        root.switchReport = { tier: next, items: [] }
        if (!skipDiscover) {
            displayCtrl.discoverMonitors()
        }
        return true
    }

    onOnBatteryChanged: {
        console.log(
            "[Battery Display Profiles] UPower onBattery changed:",
            root.onBattery
        )
        root.updatePowerTier(false)
    }

    onBatteryPercentChanged: {
        root.updatePowerTier(false)
    }

    Component.onCompleted: {
        root.powerTier = ProfileModel.resolvePowerTier(
            root.onBattery,
            root.batteryPercent,
            root.lowBatteryThreshold,
            "ac"
        )
        root.ensureStateDir()
        console.log("[Battery Display Profiles] Service started.")
        console.log(
            "[Battery Display Profiles] Initial onBattery =",
            root.onBattery,
            "percent =", Math.round(root.batteryPercent) + "%",
            "tier =", root.powerTier
        )
        console.log("[Battery Display Profiles] Reading:", root.shellConfigPath)
    }

    Component.onDestruction: {
        if (Object.keys(root.dimmedMonitors || {}).length > 0) {
            root.restoreAllDimmed()
        }
    }
}
