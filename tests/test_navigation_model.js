// Unit tests for NavigationModel.js (two-tab keyboard cursor ordering, clamping, directional navigation)

const assert = require("assert");
const NavModel = require("../NavigationModel.js");

console.log("==> Running NavigationModel unit tests...");

const baseCtx = {
    currentView: "main",
    activeTab: "display",
    rotateMenuOpen: false,
    showDisplayPicker: true,
    configuredCount: 2,
    unconfiguredCount: 1,
    activeConfiguredIndex: 1,
    hasActiveMonitor: true,
    isActiveConnected: true,
    brightnessAvailable: true,
    nightlightEnabled: true,
    activeTransform: 2,
    activeScalesCount: 4,
    showResolutionSection: true,
    resolutionPillsCount: 2,
    awaitingRevertConfirmation: false,
    activeRefreshModesCount: 3,
    hasActiveManualOverride: true,
    overrideDurationCount: 4,
    hasNightlightToggle: true,
    canSwitchProjection: true,
    cursorEdgeCrossing: true,
    screenActionsCount: 3,
    layoutShown: true,
    mirrorAvailable: true,
    mirrorModesCount: 2,
    mirrorEnabled: true,
    layoutMovable: true,
    matchingPresetsCount: 2,
    editModeCount: 3,
    vrrOptionsCount: 5,
    thresholdCount: 5,
    brightnessCapCount: 5,
    feedbackOptionsCount: 3,
    boostOptionsCount: 3,
    fullscreenBoostOn: false,
    nightlightOptionsCount: 3,
    inactiveDimEnabled: false,
    dimMinutesCount: 5,
    dimLevelCount: 3,
    subViewCount: 2,
    prefActiveIndex: { feedback: 1, boost: 0, boostVrr: 4, nightlightAuto: 2, inactiveDimMinutes: 2, inactiveDimLevel: 1 }
};

// Test 1: Display tab & Layout tab mainSections, landingSection, sectionFirstIndex, clampCursor
{
    const displaySections = NavModel.mainSections(baseCtx);
    assert.deepStrictEqual(displaySections, [
        "displays", "tabs", "brightness", "orientation", "textsize", "scale",
        "resolution", "refresh", "override", "profiles", "nightlight",
        "nightlightTemp", "preferences"
    ]);
    assert.strictEqual(NavModel.landingSection(displaySections), "brightness");

    const layoutCtx = Object.assign({}, baseCtx, { activeTab: "layout" });
    const layoutSections = NavModel.mainSections(layoutCtx);
    assert.deepStrictEqual(layoutSections, [
        "displays", "tabs", "projectCards", "projectSides", "mirror",
        "layout", "screenActions", "edges", "presets", "preferences"
    ]);
    assert.strictEqual(NavModel.landingSection(layoutSections), "projectCards");
    assert.strictEqual(NavModel.sectionFirstIndex("tabs", layoutCtx), 1);
    assert.strictEqual(NavModel.sectionFirstIndex("orientation", baseCtx), 2);
    assert.strictEqual(NavModel.sectionFirstIndex("edges", layoutCtx), 1);
    assert.strictEqual(NavModel.sectionFirstIndex("displays", baseCtx), 1);
    assert.strictEqual(NavModel.sectionFirstIndex("mirror", layoutCtx), 1);
    assert.strictEqual(NavModel.sectionFirstIndex("override", baseCtx), 1);
    assert.strictEqual(NavModel.sectionItemCount("override", baseCtx), 6);
    assert.strictEqual(NavModel.sectionItemCount("displays", baseCtx), 3);

    const clampedMissing = NavModel.clampCursor({ cursorActive: true, focusSection: "nonexistent", selectedIndex: 4 }, baseCtx);
    assert.strictEqual(clampedMissing.focusSection, "displays");
    assert.strictEqual(clampedMissing.selectedIndex, 1);

    const clampedBright = NavModel.clampCursor({ cursorActive: true, focusSection: "brightness", selectedIndex: 2 }, baseCtx);
    assert.strictEqual(clampedBright.selectedIndex, -1);

    const clampedOob = NavModel.clampCursor({ cursorActive: true, focusSection: "scale", selectedIndex: 99 }, baseCtx);
    assert.strictEqual(clampedOob.selectedIndex, 0);
    console.log("  ✓ Test 1: two-tab mainSections, landingSection, sectionFirstIndex, clampCursor passed");
}

// Test 2: Main directional navigation + slider deltas (brightness, nightlightTemp, textsize) + displays
{
    let st = NavModel.moveCursor({ cursorActive: false, focusSection: "", selectedIndex: 0 }, 0, 1, baseCtx);
    assert.strictEqual(st.cursorActive, true);
    assert.strictEqual(st.focusSection, "brightness");
    assert.strictEqual(st.selectedIndex, -1);

    st = NavModel.moveCursor(st, 1, 0, baseCtx);
    assert.strictEqual(st.adjustBrightnessDelta, 1);

    st = NavModel.moveCursor(st, 0, 1, baseCtx);
    assert.strictEqual(st.focusSection, "orientation");
    assert.strictEqual(st.selectedIndex, 2);

    st = NavModel.moveCursor(st, 0, 1, baseCtx);
    assert.strictEqual(st.focusSection, "textsize");
    assert.strictEqual(st.selectedIndex, -1);
    st = NavModel.moveCursor(st, 1, 0, baseCtx);
    assert.strictEqual(st.adjustTextDelta, 1);

    st = NavModel.moveCursor({ cursorActive: true, focusSection: "profiles", selectedIndex: 0 }, 0, 1, baseCtx);
    assert.strictEqual(st.focusSection, "nightlight");

    st = NavModel.moveCursor(st, 0, 1, baseCtx);
    assert.strictEqual(st.focusSection, "nightlightTemp");
    assert.strictEqual(st.selectedIndex, -1);
    st = NavModel.moveCursor(st, -1, 0, baseCtx);
    assert.strictEqual(st.adjustNightlightDelta, -1);

    st = NavModel.moveCursor({ cursorActive: true, focusSection: "displays", selectedIndex: 1 }, -1, 0, baseCtx);
    assert.strictEqual(st.selectMonitorIndex, 0);
    console.log("  ✓ Test 2: slider deltas, visual order traversal, and monitor picker passed");
}

// Test 3: editMode, preferencesOrder (with boost & inactiveDim), and rotateMenu
{
    const editCtx = Object.assign({}, baseCtx, { currentView: "editMode", editingProfileKey: "lowBattery" });
    let st = NavModel.moveCursor({ cursorActive: false, focusSection: "", selectedIndex: 0 }, 0, 1, editCtx);
    assert.strictEqual(st.focusSection, "list");
    st = NavModel.moveCursor(st, 0, 1, editCtx);
    st = NavModel.moveCursor(st, 0, 1, editCtx);
    assert.strictEqual(st.selectedIndex, 2);
    st = NavModel.moveCursor(st, 0, 1, editCtx);
    assert.strictEqual(st.focusSection, "vrr");
    st = NavModel.moveCursor(st, 0, 1, editCtx);
    assert.strictEqual(st.focusSection, "threshold");
    st = NavModel.moveCursor(st, 0, 1, editCtx);
    assert.strictEqual(st.focusSection, "brightnessCap");
    st = NavModel.moveCursor(st, 2, 0, editCtx);
    assert.strictEqual(st.selectedIndex, 2);
    st = NavModel.moveCursor(st, 0, -1, editCtx);
    assert.strictEqual(st.focusSection, "threshold");

    const prefOff = Object.assign({}, baseCtx, { currentView: "preferences", fullscreenBoostOn: false, inactiveDimEnabled: false });
    assert.deepStrictEqual(NavModel.preferencesOrder(prefOff), [
        "badge", "shortcuts", "feedback", "boost", "nightlightAuto",
        "edges", "verticalRules", "verticalWallpaper", "autoIdentify", "inactiveDim"
    ]);
    const prefOn = Object.assign({}, baseCtx, { currentView: "preferences", fullscreenBoostOn: true, inactiveDimEnabled: true });
    assert.deepStrictEqual(NavModel.preferencesOrder(prefOn), [
        "badge", "shortcuts", "feedback", "boost", "boostVrr", "boostBattery", "nightlightAuto",
        "edges", "verticalRules", "verticalWallpaper", "autoIdentify", "inactiveDim",
        "inactiveDimMinutes", "inactiveDimLevel"
    ]);

    let pst = NavModel.moveCursor({ cursorActive: true, focusSection: "inactiveDim", selectedIndex: 0 }, 0, 1, prefOn);
    assert.strictEqual(pst.focusSection, "inactiveDimMinutes");
    assert.strictEqual(pst.selectedIndex, 2);

    const rotCtx = Object.assign({}, baseCtx, { rotateMenuOpen: true });
    assert.strictEqual(NavModel.moveCursor({ rotateMenuIndex: 3 }, 0, 1, rotCtx).rotateMenuIndex, 3);
    assert.strictEqual(NavModel.moveCursor({ rotateMenuIndex: 0 }, 0, -1, rotCtx).rotateMenuIndex, 0);
    console.log("  ✓ Test 3: editMode, preferences, and rotateMenu navigation passed");
}

console.log("==> All NavigationModel tests passed successfully!");
