import QtQuick
import Quickshell.Io
import "DisplayModel.js" as DisplayModel
import "ProfileModel.js" as ProfileModel

Item {
    id: root

    property var monitors: []
    property var allMonitors: []
    property bool pendingRediscovery: false

    readonly property bool busy:
        commandProcess.running || pendingRediscovery

    property string operation: ""

    property string pendingMonitorName: ""
    property string pendingMode: ""
    property var pendingVrr: null

    property var pendingDiscoveryMonitors: null
    property string pendingDiscoveryError: ""
    property int nextDiscoveryId: 0
    property int activeDiscoveryId: 0
    property int pendingRediscoveryId: 0

    signal discoveryCompleted(var monitors, int requestId)
    signal discoveryFailed(string error, int requestId)

    signal modeApplied(
        string monitorName,
        string mode
    )

    signal modeApplyFailed(
        string monitorName,
        string mode
    )

    /*
     * ---------------------------------------------------------
     * Monitor discovery
     * ---------------------------------------------------------
     */

    function discoverMonitors(requestedId) {
        var reqId = (requestedId !== undefined && Number(requestedId) > 0)
            ? Math.floor(Number(requestedId))
            : 0
        if (commandProcess.running) {
            if (!pendingRediscovery) {
                console.log(
                    "[Battery Display Profiles] Queuing follow-up discovery while",
                    operation || "another operation",
                    "is running"
                )
            }
            pendingRediscovery = true
            if (reqId > 0) {
                pendingRediscoveryId = reqId
            }
            return reqId > 0 ? reqId : true
        }

        pendingRediscovery = false
        pendingRediscoveryId = 0
        activeDiscoveryId = reqId > 0 ? reqId : ++nextDiscoveryId
        operation = "discover"
        pendingDiscoveryMonitors = null
        pendingDiscoveryError = ""

        commandProcess.command = ["hyprctl", "monitors", "all", "-j"]

        console.log("[Battery Display Profiles] Discovering monitors...")

        commandProcess.running = true
        return activeDiscoveryId
    }

    function flushPendingRediscovery() {
        if (pendingRediscovery && !commandProcess.running) {
            let nextId = pendingRediscoveryId
            pendingRediscovery = false
            pendingRediscoveryId = 0
            console.log("[Battery Display Profiles] Running queued follow-up discovery...")
            discoverMonitors(nextId)
        }
    }

    /*
     * ---------------------------------------------------------
     * Monitor lookup
     * ---------------------------------------------------------
     */

    function findMonitor(name) {
        for (
            let i = 0;
            i < monitors.length;
            i++
        ) {
            if (
                monitors[i].name === name
            ) {
                return monitors[i]
            }
        }

        return null
    }

    function autoDetectMonitor() {
        return DisplayModel.autoDetectMonitor(monitors)
    }

    /*
     * ---------------------------------------------------------
     * Delegated mode & resolution helpers (DisplayModel.js)
     * ---------------------------------------------------------
     */

    function modesForCurrentResolution(monitor) {
        return DisplayModel.modesForCurrentResolution(monitor)
    }

    function modeMatchesCurrentResolution(monitor, mode) {
        return DisplayModel.modeMatchesCurrentResolution(monitor, mode)
    }

    function highestMode(monitor) {
        return DisplayModel.highestMode(monitor)
    }

    function lowestMode(monitor) {
        return DisplayModel.lowestMode(monitor)
    }

    function gcd(a, b) {
        return DisplayModel.gcd(a, b)
    }

    function aspectRatio(width, height) {
        return DisplayModel.aspectRatio(width, height)
    }

    function availableResolutions(monitor) {
        return DisplayModel.availableResolutions(monitor)
    }

    function modesForResolution(monitor, width, height) {
        return DisplayModel.modesForResolution(monitor, width, height)
    }

    function highestModeForResolution(monitor, width, height) {
        return DisplayModel.highestModeForResolution(monitor, width, height)
    }

    function lowestModeForResolution(monitor, width, height) {
        return DisplayModel.lowestModeForResolution(monitor, width, height)
    }

    function normalizeMode(mode) {
        return DisplayModel.normalizeMode(mode)
    }

    function parseMode(mode) {
        return DisplayModel.parseMode(mode)
    }

    function formatRefreshRate(rate) {
        return DisplayModel.formatRefreshRate(rate)
    }

    function modesEquivalent(firstMode, secondMode) {
        return DisplayModel.modesEquivalent(firstMode, secondMode)
    }

    function currentMode(monitor) {
        return DisplayModel.currentMode(monitor)
    }

    function modeExists(monitor, requestedMode) {
        return DisplayModel.modeExists(monitor, requestedMode)
    }

    function validateMode(
        monitorName,
        requestedMode
    ) {
        var monitor =
            findMonitor(
                monitorName
            )

        if (!monitor) {
            console.warn(
                "[Battery Display Profiles] Monitor not found:",
                monitorName
            )

            return false
        }

        if (
            !modeExists(
                monitor,
                requestedMode
            )
        ) {
            console.warn(
                "[Battery Display Profiles] Mode not available:",
                requestedMode,
                "on",
                monitorName
            )

            return false
        }

        console.log(
            "[Battery Display Profiles] Mode validated:",
            monitorName,
            requestedMode
        )

        return true
    }

    /*
     * ---------------------------------------------------------
     * Lua string escaping
     * ---------------------------------------------------------
     */

    function escapeLuaString(value) {
        return ProfileModel.escapeLuaString(value)
    }

    /*
     * ---------------------------------------------------------
     * Apply display mode
     * ---------------------------------------------------------
     */

    function applyMode(
        monitorName,
        requestedMode,
        requestedVrr
    ) {
        if (
            commandProcess.running
        ) {
            console.warn(
                "[Battery Display Profiles] Cannot apply mode while another operation is running"
            )

            return false
        }

        var monitor =
            findMonitor(
                monitorName
            )

        if (!monitor) {
            console.warn(
                "[Battery Display Profiles] Cannot apply mode:",
                "monitor not found:",
                monitorName
            )

            modeApplyFailed(
                monitorName,
                requestedMode
            )

            return false
        }

        if (
            !modeExists(
                monitor,
                requestedMode
            )
        ) {
            console.warn(
                "[Battery Display Profiles] Refusing unavailable mode:",
                requestedMode,
                "on",
                monitorName
            )

            modeApplyFailed(
                monitorName,
                requestedMode
            )

            return false
        }

        var normalizedMode =
            normalizeMode(
                requestedMode
            )

        var targetVrr =
            ProfileModel.coerceVrr(
                requestedVrr
            )

        var lua =
            ProfileModel.buildMonitorLua(
                monitorName,
                normalizedMode,
                targetVrr
            )

        pendingMonitorName =
            monitorName

        pendingMode =
            normalizedMode

        pendingVrr =
            targetVrr

        operation = "apply"

        commandProcess.command = [
            "hyprctl",
            "eval",
            lua
        ]

        console.log(
            "[Battery Display Profiles] Applying mode:",
            monitorName,
            normalizedMode
        )

        console.log(
            "[Battery Display Profiles] Hyprland Lua:",
            lua
        )

        commandProcess.running = true

        return true
    }

    /*
     * ---------------------------------------------------------
     * Parse monitor discovery output
     *
     * IMPORTANT:
     *
     * We do NOT emit discoveryCompleted here.
     *
     * stdout finishing does not necessarily mean the
     * Process has emitted its exited signal yet.
     * We wait for onExited.
     * ---------------------------------------------------------
     */

    function handleDiscoveryData(
        data
    ) {
        var parsed

        try {
            parsed =
                JSON.parse(data)
        } catch (error) {
            let message =
                "Failed to parse hyprctl monitor JSON: " +
                error

            console.warn(
                "[Battery Display Profiles]",
                message
            )

            pendingDiscoveryError =
                message

            pendingDiscoveryMonitors =
                null

            return
        }

        if (
            !Array.isArray(parsed)
        ) {
            let message =
                "Unexpected monitor data from hyprctl"

            console.warn(
                "[Battery Display Profiles]",
                message
            )

            pendingDiscoveryError =
                message

            pendingDiscoveryMonitors =
                null

            return
        }

        pendingDiscoveryMonitors =
            parsed

        pendingDiscoveryError = ""

        console.log(
            "[Battery Display Profiles] Discovered",
            parsed.length,
            "monitor(s)"
        )

        for (
            let i = 0;
            i < parsed.length;
            i++
        ) {
            let monitor =
                parsed[i]

            console.log(
                "[Battery Display Profiles] Monitor:",
                monitor.name,
                monitor.width +
                    "x" +
                    monitor.height,
                "@" +
                    monitor.refreshRate +
                    "Hz",
                "scale=" +
                    monitor.scale
            )

            if (
                Array.isArray(
                    monitor.availableModes
                )
            ) {
                console.log(
                    "[Battery Display Profiles] Available modes:",
                    monitor.availableModes.join(
                        ", "
                    )
                )
            }
        }
    }

    /*
     * ---------------------------------------------------------
     * Complete monitor discovery
     * ---------------------------------------------------------
     */

    function completeDiscovery() {
        if (
            pendingDiscoveryMonitors === null
        ) {
            let error =
                pendingDiscoveryError

            if (
                error === ""
            ) {
                error =
                    "No monitor data received"
            }

            console.warn(
                "[Battery Display Profiles] Discovery failed:",
                error
            )

            pendingDiscoveryError =
                ""

            if (pendingMonitorName !== "") {
                let failedMonitor = pendingMonitorName
                let failedMode = pendingMode
                pendingMonitorName = ""
                pendingMode = ""
                pendingVrr = null
                modeApplyFailed(
                    failedMonitor,
                    failedMode
                )
            }

            discoveryFailed(
                error,
                activeDiscoveryId
            )

            return
        }

        var rawList = pendingDiscoveryMonitors
        var fullList = []
        var activeList = []
        for (let a = 0; a < rawList.length; a++) {
            let mon = rawList[a]
            if (!mon || DisplayModel.isVirtualOutputName(mon.name)) continue
            fullList.push(mon)
            if (mon.disabled !== true) {
                activeList.push(mon)
            }
        }

        allMonitors = fullList
        monitors = activeList

        pendingDiscoveryMonitors =
            null

        pendingDiscoveryError =
            ""

        console.log(
            "[Battery Display Profiles] Monitor discovery completed"
        )

        /*
         * If this discovery was triggered after applying a mode,
         * verify the target monitor's new mode before emitting
         * discoveryCompleted so listeners see the updated applied state.
         */
        if (pendingMonitorName !== "") {
            verifyAppliedMode()
        }

        /*
         * The Process has already exited at this point.
         *
         * It is now safe for listeners to start another
         * Process operation.
         */
        discoveryCompleted(
            monitors,
            activeDiscoveryId
        )
    }

    /*
     * ---------------------------------------------------------
     * Verify applied mode
     * ---------------------------------------------------------
     */

    function verifyAppliedMode() {
        var monitorName =
            pendingMonitorName

        var requestedMode =
            pendingMode

        var requestedVrr =
            pendingVrr

        var targetMonitor =
            findMonitor(
                monitorName
            )

        var actualMode =
            currentMode(
                targetMonitor
            )

        var verified =
            targetMonitor !== null &&
            modesEquivalent(
                actualMode,
                requestedMode
            )

        pendingMonitorName =
            ""

        pendingMode =
            ""

        pendingVrr =
            null

        if (verified) {
            if (requestedVrr === 0 && targetMonitor.vrr !== false) {
                console.warn(
                    "[Battery Display Profiles] VRR Off not honoured on",
                    monitorName,
                    "(vrr=" + targetMonitor.vrr + ")"
                )
            } else if (requestedVrr === 1 && targetMonitor.vrr !== true) {
                console.warn(
                    "[Battery Display Profiles] VRR not supported or not honoured on",
                    monitorName,
                    "(vrr=" + targetMonitor.vrr + ")"
                )
            } else if (requestedVrr === 2 || requestedVrr === 3) {
                console.log(
                    "[Battery Display Profiles] Conditional VRR mode",
                    requestedVrr,
                    "requested on",
                    monitorName,
                    "(hyprctl monitors -j only reports active boolean vrr=" + targetMonitor.vrr + "; accepted)"
                )
            }

            console.log(
                "[Battery Display Profiles] Mode change verified:",
                monitorName,
                requestedMode,
                requestedVrr !== null ? ("vrr=" + requestedVrr) : ""
            )

            modeApplied(
                monitorName,
                requestedMode
            )

            return
        }

        console.warn(
            "[Battery Display Profiles] Mode change could not be verified:",
            "expected =",
            requestedMode,
            "actual =",
            actualMode
        )

        modeApplyFailed(
            monitorName,
            requestedMode
        )
    }

    /*
     * ---------------------------------------------------------
     * Process completion
     * ---------------------------------------------------------
     */

    function handleCommandExit(
        exitCode,
        exitStatus
    ) {
        var completedOperation =
            operation

        operation = ""

        console.log(
            "[Battery Display Profiles] hyprctl exited:",
            "operation =",
            completedOperation,
            "code =",
            exitCode,
            "status =",
            exitStatus
        )

        if (
            exitCode !== 0
        ) {
            let error =
                stderrCollector.text

            if (
                error.length === 0
            ) {
                error =
                    "hyprctl exited with code " +
                    exitCode
            }

            console.warn(
                "[Battery Display Profiles] hyprctl failed:",
                error
            )

            if (
                completedOperation ===
                "discover"
            ) {
                pendingDiscoveryMonitors =
                    null

                pendingDiscoveryError =
                    error

                completeDiscovery()
                flushPendingRediscovery()

                return
            }

            if (
                completedOperation ===
                "apply"
            ) {
                let failedMonitor =
                    pendingMonitorName

                let failedMode =
                    pendingMode

                pendingMonitorName =
                    ""

                pendingMode =
                    ""

                pendingVrr =
                    null

                modeApplyFailed(
                    failedMonitor,
                    failedMode
                )
                flushPendingRediscovery()

                return
            }

            flushPendingRediscovery()
            return
        }

        /*
         * Discovery completed successfully.
         *
         * This is intentionally the ONLY place where
         * discoveryCompleted is emitted.
         */
        if (
            completedOperation ===
            "discover"
        ) {
            completeDiscovery()
            flushPendingRediscovery()

            return
        }

        /*
         * Mode application succeeded at the hyprctl
         * level. We now need a fresh monitor snapshot
         * before declaring success.
         */
        if (
            completedOperation ===
            "apply"
        ) {
            console.log(
                "[Battery Display Profiles] Mode command succeeded. Verifying..."
            )

            let verifyId = pendingRediscoveryId
            pendingRediscovery = false
            pendingRediscoveryId = 0
            discoverMonitors(verifyId)

            return
        }

        flushPendingRediscovery()
    }

    /*
     * ---------------------------------------------------------
     * Hyprland process
     * ---------------------------------------------------------
     */

    Process {
        id: commandProcess

        stdout: StdioCollector {
            id: stdoutCollector

            onStreamFinished: {
                if (
                    root.operation ===
                    "discover"
                ) {
                    root.handleDiscoveryData(
                        text
                    )

                    return
                }

                if (
                    root.operation ===
                    "apply"
                ) {
                    console.log(
                        "[Battery Display Profiles] hyprctl eval output:",
                        text.trim()
                    )
                }
            }
        }

        stderr: StdioCollector {
            id: stderrCollector
        }

        onExited: function(
            exitCode,
            exitStatus
        ) {
            root.handleCommandExit(
                exitCode,
                exitStatus
            )
        }
    }

    Component.onCompleted: {
        root.discoverMonitors()
    }
}