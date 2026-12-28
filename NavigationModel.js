// Pure keyboard cursor navigation model shared between BarWidget.qml and Node.js unit tests.
// Keeps section ordering, bounds clamping, and directional transitions deterministic and testable.

function mainSections(ctx) {
    var c = (ctx && typeof ctx === "object") ? ctx : {}
    var tab = String(c.activeTab || "display")
    var list = []
    if (c.showDisplayPicker) list.push("displays")
    list.push("tabs")

    if (!c.hasActiveMonitor) {
        list.push("empty")
        list.push("preferences")
        return list
    }

    if (tab === "layout") {
        list.push("projectCards")
        if (c.canSwitchProjection) list.push("projectSides")
        if (c.layoutShown) {
            if (c.mirrorAvailable) list.push("mirror")
            if (c.layoutMovable) list.push("layout")
        }
        if (c.isActiveConnected) list.push("screenActions")
        if (c.layoutMovable) list.push("edges")
        list.push("presets")
        list.push("preferences")
        return list
    }

    // "display" tab — exact visual top-to-bottom order
    if (c.isActiveConnected && c.brightnessAvailable) list.push("brightness")
    if (c.isActiveConnected) list.push("orientation")
    list.push("textsize")
    if (c.isActiveConnected && (Number(c.activeScalesCount) || 0) > 0) list.push("scale")
    if (c.showResolutionSection) list.push("resolution")
    if (c.awaitingRevertConfirmation) list.push("revert")
    if (c.isActiveConnected && (Number(c.activeRefreshModesCount) || 0) > 0) {
        list.push("refresh")
        if (c.hasActiveManualOverride) list.push("override")
    }
    list.push("profiles")
    if (c.hasNightlightToggle) {
        list.push("nightlight")
        if (c.nightlightEnabled) list.push("nightlightTemp")
    }
    list.push("preferences")
    return list
}

function sectionItemCount(section, ctx) {
    var c = (ctx && typeof ctx === "object") ? ctx : {}
    if (section === "displays") {
        return (Number(c.configuredCount) || 0) + ((Number(c.unconfiguredCount) || 0) > 0 ? 1 : 0)
    }
    if (section === "tabs") return 2
    if (section === "brightness") return 0
    if (section === "nightlight") return 1
    if (section === "nightlightTemp") return 0
    if (section === "orientation") return 4
    if (section === "textsize") return 0
    if (section === "scale") return Number(c.activeScalesCount) || 0
    if (section === "resolution") {
        var pills = Number(c.resolutionPillsCount) || 0
        return pills > 1 ? pills : 1
    }
    if (section === "revert") return 2
    if (section === "refresh") return Number(c.activeRefreshModesCount) || 0
    if (section === "override") return 2 + (Number(c.overrideDurationCount) || 4)
    if (section === "profiles") return 5
    if (section === "projectCards") return 4
    if (section === "projectSides") return 4
    if (section === "mirror") return Number(c.mirrorModesCount) || 2
    if (section === "layout") return 1
    if (section === "screenActions") return Number(c.screenActionsCount) || 3
    if (section === "edges") return 2
    if (section === "presets") return (Number(c.matchingPresetsCount) || 0) + 1
    if (section === "preferences") return 1
    if (section === "empty") return 1
    return 0
}

function isSliderSection(section) {
    return section === "textsize" || section === "brightness" || section === "nightlightTemp"
}

function sectionFirstIndex(section, ctx) {
    var c = (ctx && typeof ctx === "object") ? ctx : {}
    if (isSliderSection(section)) return -1
    if (section === "tabs") return String(c.activeTab || "display") === "layout" ? 1 : 0
    if (section === "displays") {
        var activeIdx = Number(c.activeConfiguredIndex)
        return (isFinite(activeIdx) && activeIdx >= 0) ? activeIdx : 0
    }
    if (section === "orientation") {
        var tr = Number(c.activeTransform)
        return (isFinite(tr) && tr >= 0 && tr < 4) ? tr : 0
    }
    if (section === "edges") return c.cursorEdgeCrossing ? 1 : 0
    if (section === "mirror") return c.mirrorEnabled ? 1 : 0
    if (section === "override") return 1
    return 0
}

function landingSection(sections) {
    if (!Array.isArray(sections) || sections.length === 0) return ""
    var preferred = ["brightness", "orientation", "refresh", "projectCards", "layout", "scale", "textsize"]
    for (var i = 0; i < preferred.length; i++) {
        if (sections.indexOf(preferred[i]) >= 0) return preferred[i]
    }
    return sections[0]
}

function clampCursor(state, ctx) {
    var st = {
        cursorActive: Boolean(state && state.cursorActive),
        focusSection: String((state && state.focusSection) || ""),
        selectedIndex: Number(state && state.selectedIndex) || 0
    }
    var sections = mainSections(ctx)
    if (sections.length === 0) return st
    if (sections.indexOf(st.focusSection) < 0) {
        st.focusSection = sections[0]
        st.selectedIndex = sectionFirstIndex(st.focusSection, ctx)
        return st
    }
    if (isSliderSection(st.focusSection)) {
        st.selectedIndex = -1
    } else {
        var count = sectionItemCount(st.focusSection, ctx)
        if (st.selectedIndex < 0 || st.selectedIndex >= count) {
            st.selectedIndex = 0
        }
    }
    return st
}

function preferencesOrder(ctx) {
    var c = (ctx && typeof ctx === "object") ? ctx : {}
    var order = ["badge", "shortcuts", "feedback", "boost"]
    if (c.fullscreenBoostOn) {
        order.push("boostVrr")
        order.push("boostBattery")
    }
    order.push("nightlightAuto")
    order.push("edges")
    order.push("verticalRules")
    order.push("verticalWallpaper")
    order.push("autoIdentify")
    order.push("inactiveDim")
    if (c.inactiveDimEnabled) {
        order.push("inactiveDimMinutes")
        order.push("inactiveDimLevel")
    }
    return order
}

function moveCursor(state, dx, dy, ctx) {
    var c = (ctx && typeof ctx === "object") ? ctx : {}
    var view = String(c.currentView || "main")
    var out = {
        cursorActive: Boolean(state && state.cursorActive),
        focusSection: String((state && state.focusSection) || ""),
        selectedIndex: Number(state && state.selectedIndex) || 0,
        rotateMenuIndex: Number(state && state.rotateMenuIndex) || 0,
        adjustTextDelta: 0,
        adjustBrightnessDelta: 0,
        adjustNightlightDelta: 0,
        selectMonitorIndex: -1
    }

    if (c.rotateMenuOpen) {
        if (dy !== 0) {
            out.rotateMenuIndex = Math.max(0, Math.min(3, out.rotateMenuIndex + dy))
        }
        return out
    }

    if (view === "editMode") {
        var modeCount = Number(c.editModeCount) || 0
        var vrrCount = Number(c.vrrOptionsCount) || 5
        var threshCount = Number(c.thresholdCount) || 5
        var capCount = Number(c.brightnessCapCount) || 5
        var isLow = c.editingProfileKey === "lowBattery"

        if (!out.cursorActive) {
            out.cursorActive = true
            out.focusSection = modeCount > 0 ? "list" : "vrr"
            out.selectedIndex = 0
            return out
        }
        if (dy !== 0) {
            if (out.focusSection === "list") {
                if (out.selectedIndex + dy >= 0 && out.selectedIndex + dy < modeCount) {
                    out.selectedIndex += dy
                } else if (dy > 0) {
                    out.focusSection = "vrr"
                    out.selectedIndex = 0
                }
            } else if (out.focusSection === "vrr") {
                if (dy < 0 && modeCount > 0) {
                    out.focusSection = "list"
                    out.selectedIndex = modeCount - 1
                } else if (dy > 0 && isLow) {
                    out.focusSection = "threshold"
                    out.selectedIndex = 0
                }
            } else if (out.focusSection === "threshold") {
                if (dy < 0) {
                    out.focusSection = "vrr"
                    out.selectedIndex = 0
                } else if (dy > 0 && isLow) {
                    out.focusSection = "brightnessCap"
                    out.selectedIndex = 0
                }
            } else if (out.focusSection === "brightnessCap") {
                if (dy < 0) {
                    out.focusSection = "threshold"
                    out.selectedIndex = 0
                }
            }
        } else if (dx !== 0) {
            if (out.focusSection === "vrr") {
                out.selectedIndex = Math.max(0, Math.min(vrrCount - 1, out.selectedIndex + dx))
            } else if (out.focusSection === "threshold") {
                out.selectedIndex = Math.max(0, Math.min(threshCount - 1, out.selectedIndex + dx))
            } else if (out.focusSection === "brightnessCap") {
                out.selectedIndex = Math.max(0, Math.min(capCount - 1, out.selectedIndex + dx))
            }
        }
        return out
    }

    if (view === "preferences") {
        var prefOrder = preferencesOrder(c)
        if (!out.cursorActive) {
            out.cursorActive = true
            out.focusSection = "badge"
            out.selectedIndex = 0
            return out
        }
        var pIdx = prefOrder.indexOf(out.focusSection)
        if (pIdx < 0) pIdx = 0
        if (dy !== 0) {
            var nextPref = Math.max(0, Math.min(prefOrder.length - 1, pIdx + dy))
            out.focusSection = prefOrder[nextPref]
            var activeIdxBySection = c.prefActiveIndex || {}
            out.selectedIndex = (activeIdxBySection[out.focusSection] !== undefined && activeIdxBySection[out.focusSection] >= 0)
                ? activeIdxBySection[out.focusSection]
                : 0
        } else if (dx !== 0) {
            var maxBySection = {
                feedback: Number(c.feedbackOptionsCount) || 3,
                boost: Number(c.boostOptionsCount) || 3,
                boostVrr: Number(c.vrrOptionsCount) || 5,
                nightlightAuto: Number(c.nightlightOptionsCount) || 3,
                inactiveDimMinutes: Number(c.dimMinutesCount) || 5,
                inactiveDimLevel: Number(c.dimLevelCount) || 3
            }
            if (maxBySection[out.focusSection]) {
                out.selectedIndex = Math.max(0, Math.min(maxBySection[out.focusSection] - 1, out.selectedIndex + dx))
            }
        }
        return out
    }

    if (view !== "main") {
        var total = Number(c.subViewCount) || 0
        if (total <= 0) return out
        if (!out.cursorActive) {
            out.cursorActive = true
            out.focusSection = "list"
            out.selectedIndex = 0
            return out
        }
        if (dy !== 0) {
            out.selectedIndex = Math.max(0, Math.min(total - 1, out.selectedIndex + dy))
        }
        return out
    }

    var sections = mainSections(c)
    if (sections.length === 0) return out

    if (!out.cursorActive || sections.indexOf(out.focusSection) < 0) {
        out.cursorActive = true
        out.focusSection = landingSection(sections)
        out.selectedIndex = sectionFirstIndex(out.focusSection, c)
        return out
    }

    if (dy !== 0) {
        var sIdx = sections.indexOf(out.focusSection)
        var nextIdx = Math.max(0, Math.min(sections.length - 1, sIdx + dy))
        if (nextIdx !== sIdx) {
            out.focusSection = sections[nextIdx]
            out.selectedIndex = sectionFirstIndex(out.focusSection, c)
        }
        return out
    }

    if (dx !== 0) {
        if (out.focusSection === "textsize") {
            out.adjustTextDelta = dx
            return out
        }
        if (out.focusSection === "brightness") {
            out.adjustBrightnessDelta = dx
            return out
        }
        if (out.focusSection === "nightlightTemp") {
            out.adjustNightlightDelta = dx
            return out
        }
        if (out.focusSection === "displays") {
            var countDisp = sectionItemCount("displays", c)
            var nextDisp = Math.max(0, Math.min(countDisp - 1, out.selectedIndex + dx))
            out.selectedIndex = nextDisp
            if (nextDisp < (Number(c.configuredCount) || 0)) {
                out.selectMonitorIndex = nextDisp
            }
            return out
        }
        var count = sectionItemCount(out.focusSection, c)
        if (count > 1) {
            out.selectedIndex = Math.max(0, Math.min(count - 1, out.selectedIndex + dx))
        }
    }
    return out
}

if (typeof module !== "undefined") {
    module.exports = {
        mainSections: mainSections,
        sectionItemCount: sectionItemCount,
        isSliderSection: isSliderSection,
        sectionFirstIndex: sectionFirstIndex,
        landingSection: landingSection,
        clampCursor: clampCursor,
        preferencesOrder: preferencesOrder,
        moveCursor: moveCursor
    }
}
