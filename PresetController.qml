import QtQuick
import Quickshell.Io
import "PresetModel.js" as PresetModel
import "ProfileModel.js" as ProfileModel

Item {
    id: root

    property var displayController: null
    property bool busy: false
    property string runningPreset: ""

    property var activePreset: null
    property var steps: []
    property string phase: "" // "", "stepping", "barrier", "replan", "verify"
    property bool waitingForDiscovery: false
    property bool mirrorJustToggled: false
    property bool mirrorToggledOnce: false

    signal presetApplied(string name)
    signal presetFailed(string name, string reason)

    function isMirrored(monitors) {
        var list = Array.isArray(monitors) ? monitors : []
        for (let i = 0; i < list.length; i++) {
            let m = list[i]
            if (m && m.mirrorOf && m.mirrorOf !== "none") {
                return true
            }
        }
        return false
    }

    function apply(preset, mirrored) {
        if (root.busy) {
            return false
        }
        if (!root.displayController || !preset) {
            return false
        }

        var normalized = PresetModel.normalizePreset(preset)
        if (!normalized) {
            root.presetFailed(preset && preset.name ? String(preset.name) : "", "invalid preset")
            return false
        }

        var live = root.displayController.monitors || []
        var curMirrored = (mirrored !== undefined && mirrored !== null)
            ? Boolean(mirrored)
            : root.isMirrored(live)

        if (PresetModel.layoutMatches(normalized, live, curMirrored, ProfileModel.matchMonitors)) {
            console.log("[Battery Display Profiles] Preset already active:", normalized.name)
            Qt.callLater(function() {
                root.presetApplied(normalized.name)
            })
            return true
        }

        var plan = PresetModel.planApply(normalized, live, curMirrored, ProfileModel.matchMonitors)
        if (!plan) {
            console.warn("[Battery Display Profiles] Preset does not match connected monitors:", normalized.name)
            root.presetFailed(normalized.name, "monitor set does not match")
            return false
        }

        if (plan.length === 0) {
            Qt.callLater(function() {
                root.presetApplied(normalized.name)
            })
            return true
        }

        root.activePreset = normalized
        root.steps = plan
        root.runningPreset = normalized.name
        root.busy = true
        root.phase = ""
        root.waitingForDiscovery = false
        root.mirrorJustToggled = false
        root.mirrorToggledOnce = false

        console.log("[Battery Display Profiles] Applying preset:", normalized.name, "(" + plan.length + " step(s))")
        root.runNextStep()
        return true
    }

    function finish(ok, reason) {
        var name = root.runningPreset
        root.busy = false
        root.runningPreset = ""
        root.activePreset = null
        root.steps = []
        root.phase = ""
        root.waitingForDiscovery = false
        root.mirrorJustToggled = false
        root.mirrorToggledOnce = false

        if (ok) {
            console.log("[Battery Display Profiles] Preset applied and verified:", name)
            root.presetApplied(name)
        } else {
            console.warn("[Battery Display Profiles] Preset failed:", name, "(" + reason + ")")
            root.presetFailed(name, reason)
        }
    }

    function runNextStep() {
        if (!root.busy) return

        if (!root.steps || root.steps.length === 0) {
            root.phase = "verify"
            root.waitingForDiscovery = true
            root.displayController.discoverMonitors()
            return
        }

        var step = root.steps.shift()

        if (step.barrier) {
            root.phase = root.mirrorJustToggled ? "replan" : "barrier"
            root.mirrorJustToggled = false
            root.waitingForDiscovery = true
            root.displayController.discoverMonitors()
            return
        }

        if (step.layout) {
            let cmd = PresetModel.buildLayoutCommand(
                root.activePreset,
                root.displayController.monitors || [],
                ProfileModel.matchMonitors
            )
            if (!cmd) {
                root.runNextStep()
                return
            }
            root.phase = "stepping"
            console.log("[Battery Display Profiles] Preset step:", cmd.join(" "))
            stepProc.command = cmd
            stepProc.running = true
            return
        }

        if (step.command && Array.isArray(step.command) && step.command.length > 0) {
            if (step.command[0] === "omarchy-hyprland-monitor-internal-mirror") {
                if (root.mirrorToggledOnce) {
                    root.finish(false, "mirror toggle loop prevented")
                    return
                }
                root.mirrorJustToggled = true
                root.mirrorToggledOnce = true
            }
            root.phase = "stepping"
            console.log("[Battery Display Profiles] Preset step:", step.command.join(" "))
            stepProc.command = step.command
            stepProc.running = true
            return
        }

        root.runNextStep()
    }

    Connections {
        target: root.displayController

        function onDiscoveryCompleted(monitors) {
            if (!root.busy || !root.waitingForDiscovery) return
            root.waitingForDiscovery = false

            var curMirrored = root.isMirrored(monitors)

            if (root.phase === "replan") {
                if (curMirrored !== Boolean(root.activePreset.mirror)) {
                    root.finish(false, "mirror toggle did not take effect")
                    return
                }
                let replan = PresetModel.planApply(
                    root.activePreset,
                    monitors,
                    curMirrored,
                    ProfileModel.matchMonitors
                )
                if (!replan) {
                    root.finish(false, "monitor set changed during mirror toggle")
                    return
                }
                root.steps = replan
                root.runNextStep()
                return
            }

            if (root.phase === "barrier") {
                root.runNextStep()
                return
            }

            if (root.phase === "verify") {
                let matched = PresetModel.layoutMatches(
                    root.activePreset,
                    monitors,
                    curMirrored,
                    ProfileModel.matchMonitors
                )
                if (matched) {
                    root.finish(true, "")
                } else {
                    root.finish(false, "verification mismatch")
                }
            }
        }

        function onDiscoveryFailed(error) {
            if (!root.busy || !root.waitingForDiscovery) return
            root.finish(false, "discovery failed: " + error)
        }
    }

    Process {
        id: stepProc
        stdout: StdioCollector { waitForEnd: true }
        stderr: StdioCollector { id: stepStderr; waitForEnd: true }

        onExited: function(exitCode) {
            if (!root.busy || root.phase !== "stepping") return
            if (exitCode !== 0) {
                let err = stepStderr.text ? stepStderr.text.trim() : ""
                root.finish(false, err !== "" ? ("exit " + exitCode + ": " + err) : ("exit " + exitCode))
                return
            }
            root.runNextStep()
        }
    }
}
