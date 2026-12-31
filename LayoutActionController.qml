import QtQuick
import Quickshell.Io
import qs.Commons
import "DisplayModel.js" as DisplayModel

Item {
    id: root

    // Text size slider stops matching omarchy-display-text-size
    readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]
    property int textSizePreviewIndex: -1
    property int pendingTextSize: -1
    property bool reflowingText: false

    // Sequential queue for Omarchy monitor CLI actions (scale, layout, mirror, rotate)
    property var queuedActions: []
    property bool awaitingFreshDiscovery: false
    property int discoveryRequestId: 0
    property int awaitedDiscoveryRequestId: 0
    readonly property bool busy:
        actionProc.running ||
        recoveryProc.running ||
        queuedActions.length > 0 ||
        awaitingFreshDiscovery
    property var pendingRects: null
    property string pendingMirror: ""
    property string currentActionLabel: ""
    property string actionErrorMessage: ""
    // Dedicated recovery state: not cleared by clearError() or discovery completion.
    // recoveryStatus is "", "recovering", "recovered", "partial", or "failed".
    property bool recoveryFailed: false
    property string recoveryStatus: ""
    property string pendingRecoveryScript: ""

    signal discoveryRequested(int requestId)
    signal actionFailed(string label, string error)

    // Clears hover suppression briefly after a text-size reflow lands.
    Timer {
        id: reflowSettle
        interval: 300
        repeat: false
        onTriggered: root.reflowingText = false
    }

    Connections {
        target: Style
        function onFontBaseSizeChanged() {
            root.markReflowing()
            if (root.textSizePreviewIndex >= 0 &&
                root.nearestTextStop(Style.font.baseSize) === root.textSizePreviewIndex) {
                root.textSizePreviewIndex = -1
            }
        }
    }

    function markReflowing() {
        root.reflowingText = true
        reflowSettle.restart()
    }

    function nearestTextStop(px) {
        var best = 0
        var bestDist = 1e9
        for (let i = 0; i < textSizeStops.length; i++) {
            let d = Math.abs(textSizeStops[i] - px)
            if (d < bestDist) {
                bestDist = d
                best = i
            }
        }
        return best
    }

    function currentTextIndex() {
        return textSizePreviewIndex >= 0 ? textSizePreviewIndex : nearestTextStop(Style.font.baseSize)
    }

    function displayedTextPx() {
        return textSizePreviewIndex >= 0 ? textSizeStops[textSizePreviewIndex] : Style.font.baseSize
    }

    function resetPreviewIfIdle() {
        if (!textScaleProc.running) {
            root.textSizePreviewIndex = -1
        }
    }

    function setTextSize(px) {
        if (textScaleProc.running) {
            pendingTextSize = px
            return
        }
        pendingTextSize = -1
        textScaleProc.command = ["omarchy-display-text-size", String(px)]
        textScaleProc.running = true
    }

    function applyTextSizeStop(idx) {
        idx = Math.max(0, Math.min(textSizeStops.length - 1, Math.round(idx)))
        markReflowing()
        textSizePreviewIndex = idx
        setTextSize(textSizeStops[idx])
    }

    function adjustTextSize(deltaSteps) {
        applyTextSizeStop(currentTextIndex() + deltaSteps)
    }

    function clearError() {
        root.actionErrorMessage = ""
    }

    function clearRecoveryState() {
        root.recoveryFailed = false
        root.recoveryStatus = ""
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'"
    }

    function runAction(command, label, recoveryScript, meta) {
        var actionLabel = label || "Display action"
        var recovery = typeof recoveryScript === "string" ? recoveryScript : ""
        var actionMeta = (meta && typeof meta === "object") ? meta : null
        if (root.busy) {
            queuedActions = queuedActions.concat([{ command: command, label: actionLabel, recoveryScript: recovery, meta: actionMeta }])
            return
        }
        root.actionErrorMessage = ""
        root.currentActionLabel = actionLabel
        root.pendingRecoveryScript = recovery
        if (actionMeta) {
            if (actionMeta.pendingMirror !== undefined) root.pendingMirror = actionMeta.pendingMirror
            if (actionMeta.pendingRects !== undefined) root.pendingRects = actionMeta.pendingRects
        }
        actionProc.command = command
        actionProc.running = true
    }

    function runNextAction() {
        if (actionProc.running || recoveryProc.running || awaitingFreshDiscovery) return
        if (queuedActions.length === 0) {
            root.discoveryRequested(0)
            return
        }
        var next = queuedActions[0]
        if (next.layout) {
            awaitingFreshDiscovery = true
            discoveryRequestId += 1
            awaitedDiscoveryRequestId = discoveryRequestId
            root.discoveryRequested(awaitedDiscoveryRequestId)
            return
        }
        queuedActions = queuedActions.slice(1)
        root.currentActionLabel = next.label || "Display action"
        root.pendingRecoveryScript = typeof next.recoveryScript === "string" ? next.recoveryScript : ""
        if (next.meta && typeof next.meta === "object") {
            if (next.meta.pendingMirror !== undefined) root.pendingMirror = next.meta.pendingMirror
            if (next.meta.pendingRects !== undefined) root.pendingRects = next.meta.pendingRects
        }
        actionProc.command = next.command
        actionProc.running = true
    }

    function handleDiscoveryCompleted(layoutRects, requestId) {
        if (root.awaitingFreshDiscovery) {
            if (typeof requestId !== "number" || requestId <= 0 || requestId !== root.awaitedDiscoveryRequestId) return
            root.placeQueuedLayout(layoutRects)
        } else if (!root.busy) {
            root.pendingRects = null
            root.pendingMirror = ""
        }
    }

    function handleDiscoveryFailed(requestId) {
        if (!root.awaitingFreshDiscovery) return
        if (typeof requestId !== "number" || requestId <= 0 || requestId !== root.awaitedDiscoveryRequestId) return

        root.awaitingFreshDiscovery = false
        root.awaitedDiscoveryRequestId = 0
        root.pendingRects = null
        root.pendingMirror = ""

        if (root.queuedActions.length > 0 && root.queuedActions[0] && root.queuedActions[0].layout) {
            root.queuedActions = root.queuedActions.slice(1)
            root.actionErrorMessage = "Layout failed: unable to discover monitors."
            console.warn(
                "[Battery Display Profiles] Monitor discovery failed for queued layout."
            )
        }

        Qt.callLater(root.runNextAction)
    }

    function layoutCommand(rects) {
        var args = ["omarchy-hyprland-monitor-layout"]
        for (let i = 0; i < rects.length; i++) {
            args.push(rects[i].name + "=" + rects[i].x + "x" + rects[i].y)
        }
        return args
    }

    function placeQueuedLayout(layoutRects) {
        awaitingFreshDiscovery = false
        awaitedDiscoveryRequestId = 0
        if (queuedActions.length === 0) return

        var next = queuedActions[0]
        queuedActions = queuedActions.slice(1)

        if (!next || typeof next.layout !== "function") {
            root.pendingRects = null
            root.actionErrorMessage = "Layout failed: invalid queued layout action."
            console.warn("[Battery Display Profiles] Invalid queued layout action.")
            Qt.callLater(root.runNextAction)
            return
        }

        if (!Array.isArray(layoutRects)) {
            root.pendingRects = null
            root.actionErrorMessage = "Layout failed: invalid monitor discovery data."
            console.warn("[Battery Display Profiles] Invalid discovery data for queued layout.")
            Qt.callLater(root.runNextAction)
            return
        }

        var rects = null
        try {
            rects = next.layout()
        } catch (err) {
            root.pendingRects = null
            root.actionErrorMessage = "Layout failed: " + String(err)
            console.warn("[Battery Display Profiles] Exception computing queued layout:", err)
            Qt.callLater(root.runNextAction)
            return
        }

        if (rects && !DisplayModel.sameLayout(rects, DisplayModel.normalizeLayout(DisplayModel.copyRects(layoutRects)))) {
            pendingRects = rects
            root.currentActionLabel = "Layout"
            root.pendingRecoveryScript = ""
            actionProc.command = layoutCommand(rects)
            actionProc.running = true
        } else {
            runNextAction()
        }
    }

    function setScale(name, scale) {
        var connector = String(name || "")
        if (!DisplayModel.isSafeConnectorName(connector)) return false
        if (scale === null || scale === undefined || String(scale).trim() === "") {
            root.actionErrorMessage = "Scale failed: invalid scale value."
            return false
        }

        var value = Number(scale)
        // omarchy-hyprland-monitor-scaling accepts decimal numbers in [1, 4].
        if (!isFinite(value) || value < 1 || value > 4) {
            root.actionErrorMessage = "Scale failed: value must be between 1 and 4."
            return false
        }

        runAction(
            ["omarchy-hyprland-monitor-scaling", "--monitor", connector, String(value)],
            "Scale"
        )
        return true
    }

    function setMirror(enabled, currentMirrorEnabled) {
        if (enabled === currentMirrorEnabled) return
        runAction(
            ["omarchy-hyprland-monitor-internal-mirror", enabled ? "on" : "off"],
            "Mirror",
            "",
            { pendingMirror: enabled ? "on" : "off" }
        )
    }

    function setRotation(name, degrees) {
        var connector = String(name || "")
        if (!DisplayModel.isSafeConnectorName(connector)) return false
        if (degrees === null || degrees === undefined || String(degrees).trim() === "") {
            root.actionErrorMessage = "Rotation failed: invalid rotation angle."
            return false
        }
        var deg = Number(degrees)
        // omarchy-hyprland-monitor-rotate accepts exactly 0, 90, 180, or 270.
        if (!isFinite(deg) || (deg !== 0 && deg !== 90 && deg !== 180 && deg !== 270)) {
            root.actionErrorMessage = "Rotation failed: angle must be 0, 90, 180, or 270."
            return false
        }
        runAction(["omarchy-hyprland-monitor-rotate", "--monitor", connector, String(deg)], "Rotate")
        return true
    }

    function reenableMonitorLua(mon, position) {
        var name = String(mon && mon.name ? mon.name : "")
        if (!DisplayModel.isSafeConnectorName(name)) return ""
        var pos = String(position || "auto")
        var mode = (mon.width > 0 && mon.height > 0 && mon.refreshRate > 0)
            ? (mon.width + "x" + mon.height + "@" + mon.refreshRate)
            : "preferred"
        var scaleVal = (Number(mon.scale) > 0) ? String(mon.scale) : '"auto"'
        var transformVal = Math.max(0, Math.min(7, Math.round(Number(mon.transform) || 0)))
        return 'hl.monitor({ output = "' + name + '", mode = "' + mode +
            '", position = "' + pos + '", scale = ' + scaleVal +
            ', transform = ' + transformVal + ', disabled = false })'
    }

    function applyProjection(mode, side, allMonitors) {
        var proj = DisplayModel.projectionState(allMonitors)
        if (!proj.canSwitch && mode !== "internal") return false
        var cleanMode = String(mode || "").toLowerCase()
        var cleanSide = (side === "left" || side === "right" || side === "up" || side === "down") ? side : "right"
        var internal = proj.internalName
        var ext = proj.externalNames.length > 0 ? proj.externalNames[0] : ""
        if (!DisplayModel.isSafeConnectorName(internal) && cleanMode !== "external") return false
        if (cleanMode !== "internal" && !DisplayModel.isSafeConnectorName(ext)) return false

        var list = Array.isArray(allMonitors) ? allMonitors : []
        var extMon = null
        for (let k = 0; k < list.length; k++) {
            if (list[k] && list[k].name === ext) {
                extMon = list[k]
                break
            }
        }

        // Single reload-safe bash transition script with bounded wait_active barriers
        // (max 2s per wait) so Hyprland never sees 0 active outputs (no FALLBACK) and
        // async `hyprctl reload` from Omarchy toggles never races the next monitor rule.
        var helpers =
            'set -u\n' +
            'wait_active() {\n' +
            '  local out="$1" i=0\n' +
            '  while (( i < 20 )); do\n' +
            '    if hyprctl monitors all -j 2>/dev/null | jq -e --arg n "$out" "any(.[]; .name == \\$n and .disabled == false)" >/dev/null 2>&1; then\n' +
            '      return 0\n' +
            '    fi\n' +
            '    sleep 0.1; i=$((i + 1))\n' +
            '  done\n' +
            '  return 1\n' +
            '}\n' +
            'mirror_flag="$HOME/.local/state/omarchy/toggles/hypr/internal-monitor-mirror.lua"\n' +
            'disable_flag="$HOME/.local/state/omarchy/toggles/hypr/internal-monitor-disable.lua"\n' +
            'clear_mirror() { if [[ -f "$mirror_flag" ]]; then omarchy-hyprland-monitor-internal-mirror off; sleep 0.25; fi; }\n' +
            'ensure_internal() {\n' +
            '  local had_disable=0\n' +
            '  [[ -f "$disable_flag" ]] && had_disable=1\n' +
            '  omarchy-hyprland-monitor-internal on || { echo "Failed to enable internal monitor" >&2; return 1; }\n' +
            '  wait_active "$INT_MON" || { echo "Internal monitor did not activate" >&2; return 1; }\n' +
            '  if (( had_disable )); then\n' +
            '    sleep 0.3\n' +
            '    wait_active "$INT_MON" || { echo "Internal monitor did not stay active" >&2; return 1; }\n' +
            '  fi\n' +
            '}\n' +
            'INT_MON="$1"; EXT_MON="$2"; SIDE="$3"; EXT_LUA="$4"\n'

        if (cleanMode === "mirror") {
            let extPos = (extMon && isFinite(Number(extMon.x)) && isFinite(Number(extMon.y)))
                ? (Math.round(Number(extMon.x)) + "x" + Math.round(Number(extMon.y)))
                : "auto"
            let extLua = extMon ? reenableMonitorLua(extMon, extPos) : ""
            let mirrorScript = helpers +
                'if [[ -n "$EXT_LUA" ]]; then hyprctl eval "$EXT_LUA" >/dev/null || exit 1; wait_active "$EXT_MON" || exit 1; fi\n' +
                'ensure_internal || exit 1\n' +
                'omarchy-hyprland-monitor-internal-mirror on\n'
            runAction(["bash", "-c", mirrorScript, "proj-mirror", internal, ext, cleanSide, extLua], "Mirror", "", { pendingMirror: "on" })
            return true
        }

        if (cleanMode === "internal") {
            let disableLines = ""
            let restoreCalls = ""
            let disabledCount = 0
            for (let i = 0; i < proj.externalNames.length; i++) {
                let en = proj.externalNames[i]
                if (!DisplayModel.isSafeConnectorName(en)) continue
                let em = null
                for (let j = 0; j < list.length; j++) {
                    if (list[j] && typeof list[j].name === "string" && list[j].name === en) { em = list[j]; break }
                }
                if (!em || em.disabled === true) continue
                let emPos = (isFinite(Number(em.x)) && isFinite(Number(em.y)))
                    ? (Math.round(Number(em.x)) + "x" + Math.round(Number(em.y)))
                    : "auto"
                let restoreLua = reenableMonitorLua(em, emPos)
                if (restoreLua !== "") {
                    restoreCalls += '  restore_one ' + shellQuote(en) + ' ' + shellQuote(restoreLua) + '\n'
                }
                disableLines += 'hyprctl eval \'hl.monitor({ output = "' + en + '", disabled = true })\' >/dev/null || { restore_externals; exit 1; }\n'
                disabledCount++
            }
            let restoreHelpers =
                'is_active() {\n' +
                '  local out="$1"\n' +
                '  hyprctl monitors all -j 2>/dev/null | jq -e --arg n "$out" \'any(.[]; .name == $n and .disabled == false)\' >/dev/null 2>&1\n' +
                '}\n' +
                'restore_failed=0\n' +
                'restore_ok=0\n' +
                'failed_outputs=""\n' +
                'restore_one() {\n' +
                '  local output="$1"\n' +
                '  local lua="$2"\n' +
                '  if is_active "$output"; then\n' +
                '    restore_ok=$((restore_ok + 1))\n' +
                '    return 0\n' +
                '  fi\n' +
                '  if ! hyprctl eval "$lua" >/dev/null 2>&1; then\n' +
                '    echo "Failed to issue restore command for $output" >&2\n' +
                '    restore_failed=1\n' +
                '    failed_outputs="${failed_outputs:+$failed_outputs, }$output"\n' +
                '    return 1\n' +
                '  fi\n' +
                '  if ! wait_active "$output"; then\n' +
                '    echo "Output $output did not become active" >&2\n' +
                '    restore_failed=1\n' +
                '    failed_outputs="${failed_outputs:+$failed_outputs, }$output"\n' +
                '    return 1\n' +
                '  fi\n' +
                '  restore_ok=$((restore_ok + 1))\n' +
                '  return 0\n' +
                '}\n'
            let restoreFn =
                'restore_externals() {\n' +
                '  restore_failed=0\n' +
                '  restore_ok=0\n' +
                '  failed_outputs=""\n' +
                (restoreCalls !== "" ? restoreCalls : '  :\n') +
                '  return "$restore_failed"\n' +
                '}\n'
            let postCheck = disabledCount > 0
                ? ('sleep 0.25\n' +
                   'if ! wait_active "$INT_MON"; then\n' +
                   '  if ! restore_externals; then\n' +
                   '    echo "Failed to restore external outputs: $failed_outputs" >&2\n' +
                   '  fi\n' +
                   '  echo "Internal monitor did not stay active after disabling external displays" >&2\n' +
                   '  exit 1\n' +
                   'fi\n')
                : ""
            let internalScript = helpers +
                restoreHelpers +
                restoreFn +
                'clear_mirror\n' +
                'ensure_internal || exit 1\n' +
                disableLines +
                postCheck
            let recoveryScript =
                'set -u\n' +
                'wait_active() {\n' +
                '  local out="$1" i=0\n' +
                '  while (( i < 20 )); do\n' +
                '    if hyprctl monitors all -j 2>/dev/null | jq -e --arg n "$out" \'any(.[]; .name == $n and .disabled == false)\' >/dev/null 2>&1; then\n' +
                '      return 0\n' +
                '    fi\n' +
                '    sleep 0.1; i=$((i + 1))\n' +
                '  done\n' +
                '  return 1\n' +
                '}\n' +
                '# Hyprland exposes FALLBACK as its sole virtual output when no physical display is active.\n' +
                'physical_active() {\n' +
                '  local out\n' +
                '  out=$(hyprctl monitors all -j 2>/dev/null) || return 1\n' +
                '  printf \'%s\' "$out" | jq -e \'any(.[]; (.name // "") != "" and ((.name // "") | ascii_upcase) != "FALLBACK" and .disabled == false)\' >/dev/null 2>&1\n' +
                '}\n' +
                restoreHelpers +
                restoreFn +
                'restore_rc=0\n' +
                (restoreCalls !== ""
                    ? ('echo "Verifying and restoring previously active external outputs." >&2\n' +
                       'restore_externals || restore_rc=$?\n')
                    : 'echo "No previously active external outputs to restore." >&2\n') +
                'phys_ok=0\n' +
                'i=0\n' +
                'while (( i < 30 )); do\n' +
                '  if physical_active; then\n' +
                '    phys_ok=1\n' +
                '    break\n' +
                '  fi\n' +
                '  sleep 0.1; i=$((i + 1))\n' +
                'done\n' +
                'if (( phys_ok == 0 )); then\n' +
                '  echo "CRITICAL: Unable to restore or verify a physical output." >&2\n' +
                '  exit 1\n' +
                'fi\n' +
                'if (( restore_rc != 0 )); then\n' +
                '  if (( restore_ok > 0 )); then\n' +
                '    echo "PARTIAL: Physical output is active; restored $restore_ok external output(s), failed: $failed_outputs" >&2\n' +
                '  else\n' +
                '    echo "PARTIAL: Physical output is active, but no required external outputs could be restored: $failed_outputs" >&2\n' +
                '  fi\n' +
                '  exit 2\n' +
                'fi\n' +
                'exit 0\n'
            runAction(["bash", "-c", internalScript, "proj-internal", internal, ext, cleanSide, ""], "Laptop only", recoveryScript, { pendingMirror: "off" })
            return true
        }

        if (cleanMode === "external") {
            let extPos = (extMon && isFinite(Number(extMon.x)) && isFinite(Number(extMon.y)))
                ? (Math.round(Number(extMon.x)) + "x" + Math.round(Number(extMon.y)))
                : "auto"
            let enableExtLua = extMon ? reenableMonitorLua(extMon, extPos) : ""
            let externalScript = helpers +
                'clear_mirror\n' +
                'if [[ -n "$EXT_LUA" ]]; then hyprctl eval "$EXT_LUA" >/dev/null || exit 1; fi\n' +
                'wait_active "$EXT_MON" || { echo "External monitor did not activate" >&2; exit 1; }\n' +
                'omarchy-hyprland-monitor-internal off || exit 1\n' +
                'sleep 0.25\n' +
                'if ! wait_active "$EXT_MON"; then\n' +
                '  echo "External monitor $EXT_MON became inactive; restoring internal display" >&2\n' +
                '  if ! ensure_internal || ! wait_active "$INT_MON"; then\n' +
                '    echo "CRITICAL: Failed to restore internal display $INT_MON after Screen-only failure" >&2\n' +
                '    exit 1\n' +
                '  fi\n' +
                '  echo "Screen-only transition failed; internal display $INT_MON was restored" >&2\n' +
                '  exit 1\n' +
                'fi\n'
            runAction(["bash", "-c", externalScript, "proj-external", internal, ext, cleanSide, enableExtLua], "Screen only", "", { pendingMirror: "off" })
            return true
        }

        if (cleanMode === "extend") {
            let extendLua = extMon ? reenableMonitorLua(extMon, "auto-" + cleanSide) : ""
            let extendScript = helpers +
                'clear_mirror\n' +
                'ensure_internal || exit 1\n' +
                'if ! hyprctl monitors all -j 2>/dev/null | jq -e --arg n "$EXT_MON" "any(.[]; .name == \\$n and .disabled == false)" >/dev/null 2>&1; then\n' +
                '  if [[ -n "$EXT_LUA" ]]; then hyprctl eval "$EXT_LUA" >/dev/null || exit 1; fi\n' +
                'fi\n' +
                'wait_active "$EXT_MON" || { echo "External monitor did not activate" >&2; exit 1; }\n' +
                'layout_args=$(hyprctl monitors -j | jq -r --arg int "$INT_MON" --arg ext "$EXT_MON" --arg side "$SIDE" \'\n' +
                '  (.[] | select(.name == $int)) as $i |\n' +
                '  (.[] | select(.name == $ext)) as $e |\n' +
                '  if ($i == null or $e == null) then empty else\n' +
                '    (if (($i.transform // 0) % 2) == 1 then ($i.height / $i.scale | round) else ($i.width / $i.scale | round) end) as $iw |\n' +
                '    (if (($i.transform // 0) % 2) == 1 then ($i.width / $i.scale | round) else ($i.height / $i.scale | round) end) as $ih |\n' +
                '    (if (($e.transform // 0) % 2) == 1 then ($e.height / $e.scale | round) else ($e.width / $e.scale | round) end) as $ew |\n' +
                '    (if (($e.transform // 0) % 2) == 1 then ($e.width / $e.scale | round) else ($e.height / $e.scale | round) end) as $eh |\n' +
                '    (if $side == "left" then [{n:$e.name,x:0,y:0},{n:$i.name,x:$ew,y:0}]\n' +
                '     elif $side == "right" then [{n:$i.name,x:0,y:0},{n:$e.name,x:$iw,y:0}]\n' +
                '     elif $side == "up" then [{n:$e.name,x:0,y:0},{n:$i.name,x:0,y:$eh}]\n' +
                '     else [{n:$i.name,x:0,y:0},{n:$e.name,x:0,y:$ih}] end) as $t |\n' +
                '    if ($t[0].x == $i.x and $t[0].y == $i.y and $t[0].n == $i.name and $t[1].x == $e.x and $t[1].y == $e.y and $t[1].n == $e.name)\n' +
                '    or ($t[0].x == $e.x and $t[0].y == $e.y and $t[0].n == $e.name and $t[1].x == $i.x and $t[1].y == $i.y and $t[1].n == $i.name)\n' +
                '    then empty else ($t | map("\\(.n)=\\(.x)x\\(.y)") | join(" ")) end\n' +
                '  end\')\n' +
                'if [[ -n "$layout_args" ]]; then\n' +
                '  # shellcheck disable=SC2086\n' +
                '  omarchy-hyprland-monitor-layout $layout_args || exit 1\n' +
                'fi\n'
            runAction(["bash", "-c", extendScript, "proj-extend", internal, ext, cleanSide, extendLua], "Extend", "", { pendingMirror: "off" })
            return true
        }

        return false
    }

    function sendActiveWindow(monitorName) {
        if (!DisplayModel.isSafeConnectorName(String(monitorName || ""))) return false
        var script = 'addr=$(hyprctl activewindow -j | jq -r ".address // empty"); ' +
            '[[ -n $addr && $addr =~ ^0x[0-9a-fA-F]+$ ]] || { echo "No active window" >&2; exit 1; }; ' +
            'hyprctl eval "hl.dispatch(hl.dsp.window.move({ monitor = \\"$1\\", window = \\"address:$addr\\" }))" >/dev/null'
        runAction(["bash", "-c", script, "send-window", String(monitorName)], "Send window")
        return true
    }

    function moveCurrentWorkspace(monitorName) {
        if (!DisplayModel.isSafeConnectorName(String(monitorName || ""))) return false
        runAction(["hyprctl", "eval", 'hl.dispatch(hl.dsp.workspace.move({ monitor = "' + monitorName + '" }))'], "Move workspace")
        return true
    }

    function applyLayout(place, layoutRects) {
        var rects = place()
        if (!rects || DisplayModel.sameLayout(rects, DisplayModel.normalizeLayout(DisplayModel.copyRects(layoutRects)))) return
        if (root.busy) queuedActions = queuedActions.concat([{ layout: place, label: "Layout" }])
        else runAction(layoutCommand(rects), "Layout", "", { pendingRects: rects })
    }

    function placeShown(monitorName, side, layoutRects) {
        if (!monitorName || !Array.isArray(layoutRects) || layoutRects.length <= 1) return
        applyLayout(function() { return DisplayModel.placeDisplay(layoutRects, monitorName, side) }, layoutRects)
    }

    Process {
        id: actionProc
        stdout: StdioCollector { waitForEnd: true }
        stderr: StdioCollector { id: actionStderr; waitForEnd: true }
        onExited: function(exitCode) {
            var label = root.currentActionLabel || "Display action"
            var recoveryScript = root.pendingRecoveryScript
            root.currentActionLabel = ""
            root.pendingRecoveryScript = ""
            if (exitCode !== 0) {
                let err = String(actionStderr.text || "").trim()
                if (err === "") err = "exit code " + exitCode
                console.warn(
                    "[Battery Display Profiles] " + label + " failed:",
                    err
                )
                root.actionErrorMessage = label + " failed: " + err
                root.queuedActions = []
                root.awaitingFreshDiscovery = false
                root.awaitedDiscoveryRequestId = 0
                root.pendingRects = null
                root.pendingMirror = ""
                root.actionFailed(label, err)
                if (recoveryScript !== "") {
                    if (!recoveryProc.running) {
                        root.recoveryStatus = "recovering"
                        recoveryProc.command = ["bash", "-c", recoveryScript, "display-recovery"]
                        recoveryProc.running = true
                    }
                    return
                }
                Qt.callLater(function() { root.discoveryRequested(0) })
                return
            }
            root.actionErrorMessage = ""
            Qt.callLater(root.runNextAction)
        }
    }

    Process {
        id: recoveryProc
        stdout: StdioCollector { waitForEnd: true }
        stderr: StdioCollector { id: recoveryStderr; waitForEnd: true }
        onExited: function(exitCode) {
            if (exitCode === 0) {
                root.recoveryFailed = false
                root.recoveryStatus = "recovered"
                Qt.callLater(function() {
                    if (root.queuedActions.length > 0) {
                        root.runNextAction()
                    } else {
                        root.discoveryRequested(0)
                    }
                })
                return
            }

            var recoveryError = String(recoveryStderr.text || "").trim()
            if (recoveryError === "") {
                recoveryError = "exit code " + exitCode
            }

            root.recoveryFailed = true
            if (exitCode === 2) {
                root.recoveryStatus = "partial"
                root.actionErrorMessage =
                    "Display recovery was partial. A physical output is active, but some external outputs failed to restore: " +
                    recoveryError
                console.warn(
                    "[Battery Display Profiles] Display recovery partial:",
                    recoveryError
                )
            } else {
                root.recoveryStatus = "failed"
                root.actionErrorMessage =
                    "Display recovery failed. The display configuration may be unusable: " +
                    recoveryError
                console.warn(
                    "[Battery Display Profiles] Display recovery failed:",
                    recoveryError
                )
            }

            root.queuedActions = []
            root.awaitingFreshDiscovery = false
            root.awaitedDiscoveryRequestId = 0
            root.pendingRects = null
            root.pendingMirror = ""

            Qt.callLater(function() {
                root.discoveryRequested(0)
            })
        }
    }

    Process {
        id: textScaleProc
        stdout: StdioCollector { waitForEnd: true }
        onExited: function(exitCode) {
            if (exitCode !== 0 && root.pendingTextSize < 0) root.textSizePreviewIndex = -1
        }
        onRunningChanged: {
            if (running) return
            if (root.pendingTextSize >= 0) {
                let next = root.pendingTextSize
                root.pendingTextSize = -1
                root.setTextSize(next)
            } else if (root.textSizePreviewIndex >= 0 &&
                       root.nearestTextStop(Style.font.baseSize) === root.textSizePreviewIndex) {
                root.textSizePreviewIndex = -1
            }
        }
    }
}
