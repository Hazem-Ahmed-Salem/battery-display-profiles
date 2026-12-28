// Pure state machine for zero-polling inactive monitor auto-dimming and
// managed Hyprland orientation Lua generation. Shared between Service.qml
// and Node.js unit tests.

var DIM_MINUTE_OPTIONS = [2, 5, 10, 20, 30]
var DIM_LEVEL_OPTIONS = [10, 25, 40]
var DEFAULT_DIM_MINUTES = 10
var DEFAULT_DIM_LEVEL = 25
var SAFE_CONNECTOR_RE = /^[A-Za-z0-9._-]+$/
var INPUT_KINDS = ["tablet", "touchdevice"]

function sanitizeDimMinutes(val) {
    if (val === null || val === undefined || val === "") return DEFAULT_DIM_MINUTES
    var n = Number(val)
    if (!isFinite(n)) return DEFAULT_DIM_MINUTES
    n = Math.round(n)
    if (n < 1) return 1
    if (n > 240) return 240
    return n
}

function sanitizeDimLevel(val) {
    if (val === null || val === undefined || val === "") return DEFAULT_DIM_LEVEL
    var n = Number(val)
    if (!isFinite(n)) return DEFAULT_DIM_LEVEL
    n = Math.round(n)
    if (n < 5) return 5
    if (n > 90) return 90
    return n
}

function isSafeConnector(name) {
    return typeof name === "string" && SAFE_CONNECTOR_RE.test(name)
}

function isVerticalTransform(transform) {
    var t = Number(transform) || 0
    return ((Math.abs(Math.round(t)) % 2) === 1)
}

// Evaluates which inactive monitors should dim or restore right now and
// returns the exact delay (in ms) until the next idle deadline, or -1 if
// no one-shot timer is needed.
function evaluateDimStep(monitors, focusedName, lastFocusedByName, dimmedByName, settings, nowMs, paused) {
    var now = (nowMs === undefined || nowMs === null) ? Date.now() : Number(nowMs)
    var cfg = (settings && typeof settings === "object") ? settings : {}
    var enabled = cfg.enabled === true
    var minutes = sanitizeDimMinutes(cfg.minutes)
    var idleMs = minutes * 60000
    var focused = (typeof focusedName === "string" && isSafeConnector(focusedName)) ? focusedName : ""

    var activeNames = []
    var activeSet = {}
    var list = Array.isArray(monitors) ? monitors : []
    for (var i = 0; i < list.length; i++) {
        var m = list[i]
        if (!m || m.disabled === true) continue
        var name = String(m.name || "")
        if (!isSafeConnector(name)) continue
        if (!activeSet[name]) {
            activeSet[name] = true
            activeNames.push(name)
        }
    }

    var nextLast = {}
    var prevLast = (lastFocusedByName && typeof lastFocusedByName === "object") ? lastFocusedByName : {}
    for (var j = 0; j < activeNames.length; j++) {
        var nm = activeNames[j]
        var ts = Number(prevLast[nm])
        nextLast[nm] = (isFinite(ts) && ts > 0) ? ts : now
    }
    if (focused !== "" && activeSet[focused]) {
        nextLast[focused] = now
    }

    var dimmed = (dimmedByName && typeof dimmedByName === "object") ? dimmedByName : {}
    var dimmedKeys = Object.keys(dimmed)
    var toRestore = []
    for (var r = 0; r < dimmedKeys.length; r++) {
        var dn = dimmedKeys[r]
        var shouldRestore = !enabled || Boolean(paused) || activeNames.length < 2 ||
            !activeSet[dn] || dn === focused
        if (shouldRestore) {
            toRestore.push(dn)
        }
    }

    var toDim = []
    if (!enabled || Boolean(paused) || activeNames.length < 2) {
        return {
            toDim: toDim,
            toRestore: toRestore,
            nextWaitMs: -1,
            updatedLastFocused: nextLast
        }
    }

    var earliest = Infinity
    for (var k = 0; k < activeNames.length; k++) {
        var monName = activeNames[k]
        if (monName === focused) continue
        if (dimmed.hasOwnProperty(monName)) continue
        var lastAt = nextLast[monName]
        var remaining = (lastAt + idleMs) - now
        if (remaining <= 0) {
            toDim.push(monName)
        } else if (remaining < earliest) {
            earliest = remaining
        }
    }

    return {
        toDim: toDim,
        toRestore: toRestore,
        nextWaitMs: earliest === Infinity ? -1 : Math.ceil(earliest),
        updatedLastFocused: nextLast
    }
}

// Generates the managed Hyprland Lua snippet for vertical monitor workspace
// layout rules and bound tablet/touchdevice orientation transforms.
// Returns "" when nothing needs adapting.
function buildOrientationLua(monitors, boundInputs) {
    var list = Array.isArray(monitors) ? monitors : []
    var transforms = {}
    var lines = []

    for (var i = 0; i < list.length; i++) {
        var m = list[i]
        if (!m || m.disabled === true) continue
        var name = String(m.name || "")
        if (!isSafeConnector(name)) continue
        var t = Math.round(Number(m.transform) || 0)
        if (t < 0 || t > 7) t = 0
        transforms[name] = t
        if (isVerticalTransform(t)) {
            lines.push(
                'hl.workspace_rule({ workspace = "m[' + name + ']", ' +
                'layout_opts = { orientation = "top", direction = "down" } })'
            )
        }
    }

    var inputs = (boundInputs && typeof boundInputs === "object") ? boundInputs : {}
    for (var k = 0; k < INPUT_KINDS.length; k++) {
        var kind = INPUT_KINDS[k]
        var target = String(inputs[kind] || "")
        if (!isSafeConnector(target)) continue
        var tr = transforms[target] || 0
        if (tr > 0) {
            lines.push("hl.config({ input = { " + kind + " = { transform = " + tr + " } } })")
        }
    }

    if (lines.length === 0) return ""
    return [
        "-- Managed by hazem.battery.display (vertical orientation rules)",
        lines.join("\n")
    ].join("\n") + "\n"
}

if (typeof module !== "undefined") {
    module.exports = {
        DIM_MINUTE_OPTIONS: DIM_MINUTE_OPTIONS,
        DIM_LEVEL_OPTIONS: DIM_LEVEL_OPTIONS,
        DEFAULT_DIM_MINUTES: DEFAULT_DIM_MINUTES,
        DEFAULT_DIM_LEVEL: DEFAULT_DIM_LEVEL,
        isSafeConnector: isSafeConnector,
        isVerticalTransform: isVerticalTransform,
        sanitizeDimMinutes: sanitizeDimMinutes,
        sanitizeDimLevel: sanitizeDimLevel,
        evaluateDimStep: evaluateDimStep,
        buildOrientationLua: buildOrientationLua
    }
}
