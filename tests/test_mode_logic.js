// Unit tests for DisplayModel.js and ProfileModel.js (single source of truth)

const assert = require("assert");
const DisplayModel = require("../DisplayModel.js");
const ProfileModel = require("../ProfileModel.js");

const {
    normalizeMode,
    parseMode,
    formatRefreshRate,
    formatChipRate,
    modeLabel,
    modesEquivalent,
    currentMode,
    modeExists,
    modesForCurrentResolution,
    modeMatchesCurrentResolution,
    highestMode,
    lowestMode,
    aspectRatio,
    availableResolutions,
    modesForResolution,
    highestModeForResolution,
    lowestModeForResolution,
    autoDetectMonitor
} = DisplayModel;

// -------------------------------------------------------------
// Tests
// -------------------------------------------------------------

console.log("==> Running DisplayController logic tests...");

// Test 1: Laptop internal display (2560x1600 @ 165Hz / 60Hz)
{
    const mon = {
        name: "eDP-1",
        width: 2560,
        height: 1600,
        refreshRate: 165.002,
        availableModes: ["2560x1600@165.00Hz", "2560x1600@60.00Hz"]
    };
    assert.strictEqual(highestMode(mon), "2560x1600@165", "AC mode must be 2560x1600@165");
    assert.strictEqual(lowestMode(mon), "2560x1600@60", "Battery mode must be 2560x1600@60");
    assert.strictEqual(modeMatchesCurrentResolution(mon, "2560x1600@165"), true);
    assert.strictEqual(modeMatchesCurrentResolution(mon, "1920x1080@60"), false);
    console.log("  ✓ Test 1: Laptop internal display passed");
}

// Test 2: External 4K display running at 1080p
{
    const mon = {
        name: "HDMI-A-1",
        width: 1920,
        height: 1080,
        refreshRate: 144.0,
        availableModes: [
            "3840x2160@144.00Hz",
            "3840x2160@60.00Hz",
            "2560x1440@144.00Hz",
            "1920x1080@144.00Hz",
            "1920x1080@120.00Hz",
            "1920x1080@60.00Hz",
            "640x480@60.00Hz"
        ]
    };
    assert.strictEqual(highestMode(mon), "1920x1080@144", "AC mode must not change to 4K");
    assert.strictEqual(lowestMode(mon), "1920x1080@60", "Battery mode must not change to 640x480");
    console.log("  ✓ Test 2: External multi-resolution display passed (resolution preserved)");
}

// Test 3: Rotated display (portrait 1080x1920)
{
    const mon = {
        name: "DP-2",
        width: 1080,
        height: 1920,
        refreshRate: 144.0,
        availableModes: [
            "1920x1080@144.00Hz",
            "1920x1080@60.00Hz",
            "640x480@60.00Hz"
        ]
    };
    assert.strictEqual(highestMode(mon), "1920x1080@144", "Rotated AC mode must match physical 1080p");
    assert.strictEqual(lowestMode(mon), "1920x1080@60", "Rotated Battery mode must match physical 1080p");
    assert.strictEqual(modeMatchesCurrentResolution(mon, "1920x1080@144"), true);
    console.log("  ✓ Test 3: Rotated display passed");
}

// Test 4: TV / HDMI display with 24Hz/30Hz/60Hz modes
{
    const mon = {
        name: "HDMI-A-2",
        width: 3840,
        height: 2160,
        refreshRate: 60.0,
        availableModes: [
            "3840x2160@60.00Hz",
            "3840x2160@50.00Hz",
            "3840x2160@30.00Hz",
            "3840x2160@24.00Hz"
        ]
    };
    assert.strictEqual(highestMode(mon), "3840x2160@60");
    assert.strictEqual(lowestMode(mon), "3840x2160@60", "Battery mode on TV must pick 60Hz instead of 24Hz slideshow");
    console.log("  ✓ Test 4: TV HDMI display avoided 24/30Hz");
}

// Test 5: Auto-detection multi-monitor reconciliation
{
    const liveMonitors = [
        {
            name: "eDP-1",
            width: 2560,
            height: 1600,
            refreshRate: 165.0,
            availableModes: ["2560x1600@165.00Hz", "2560x1600@60.00Hz"]
        },
        {
            name: "DP-1",
            width: 1920,
            height: 1080,
            refreshRate: 144.0,
            availableModes: ["1920x1080@144.00Hz", "1920x1080@60.00Hz"]
        }
    ];

    // Initial empty config
    const configured = [];

    // Reconcile
    for (const m of liveMonitors) {
        configured.push({
            name: m.name,
            enabled: true,
            acMode: highestMode(m),
            batteryMode: lowestMode(m)
        });
    }

    assert.strictEqual(configured.length, 2);
    assert.strictEqual(configured[0].name, "eDP-1");
    assert.strictEqual(configured[0].acMode, "2560x1600@165");
    assert.strictEqual(configured[0].batteryMode, "2560x1600@60");
    assert.strictEqual(configured[1].name, "DP-1");
    assert.strictEqual(configured[1].acMode, "1920x1080@144");
    assert.strictEqual(configured[1].batteryMode, "1920x1080@60");
    console.log("  ✓ Test 5: Auto-detection multi-monitor reconciliation passed");
}

// Test 6: Available resolutions grouping, aspect ratios, and sorting
{
    const mon = {
        name: "HDMI-A-5",
        width: 1920,
        height: 1080,
        refreshRate: 165.003,
        availableModes: [
            "1920x1080@60.00Hz",
            "3840x2160@59.94Hz",
            "3840x2160@29.97Hz",
            "1920x1080@165.00Hz",
            "1920x1080@143.98Hz",
            "1280x720@60.00Hz",
            "1280x720@50.00Hz",
            "2560x1600@60.00Hz"
        ]
    };

    const resList = availableResolutions(mon);
    assert.ok(resList.length >= 4, "Should have at least 4 unique resolutions");

    // Sorted descending by pixelCount
    assert.strictEqual(resList[0].width, 3840);
    assert.strictEqual(resList[0].height, 2160);
    assert.strictEqual(resList[0].aspect, "16:9");
    assert.strictEqual(resList[0].isCurrent, false);
    assert.strictEqual(resList[0].refreshRates.length, 2);

    assert.strictEqual(resList[1].width, 2560);
    assert.strictEqual(resList[1].height, 1600);
    assert.strictEqual(resList[1].aspect, "16:10");

    assert.strictEqual(resList[2].width, 1920);
    assert.strictEqual(resList[2].height, 1080);
    assert.strictEqual(resList[2].aspect, "16:9");
    assert.strictEqual(resList[2].isCurrent, true);
    assert.strictEqual(resList[2].refreshRates.length, 3);
    assert.strictEqual(Math.round(resList[2].refreshRates[0]), 165);

    console.log("  ✓ Test 6: Available resolutions grouping, aspect ratios, and sorting passed");
}

// Test 7: Resolution selection and profile adaptation
{
    const mon = {
        name: "HDMI-A-5",
        width: 1920,
        height: 1080,
        refreshRate: 165.003,
        availableModes: [
            "3840x2160@60.00Hz",
            "3840x2160@30.00Hz",
            "1920x1080@165.00Hz",
            "1920x1080@60.00Hz",
            "1280x720@120.00Hz",
            "1280x720@60.00Hz"
        ]
    };

    // Switch to 4K
    const ac4k = highestModeForResolution(mon, 3840, 2160);
    const bat4k = lowestModeForResolution(mon, 3840, 2160);
    assert.strictEqual(ac4k, "3840x2160@60");
    assert.strictEqual(bat4k, "3840x2160@60", "Must avoid 30Hz on battery for 4K");

    // Switch to 720p
    const ac720 = highestModeForResolution(mon, 1280, 720);
    const bat720 = lowestModeForResolution(mon, 1280, 720);
    assert.strictEqual(ac720, "1280x720@120");
    assert.strictEqual(bat720, "1280x720@60");

    console.log("  ✓ Test 7: Resolution selection and profile adaptation passed");
}

// Test 8: Unrounded refresh rates, 59.94Hz vs 60.00Hz separation, and sorting
{
    const mon = {
        name: "HDMI-A-5",
        width: 1920,
        height: 1080,
        refreshRate: 165.00301,
        availableModes: [
            "1920x1080@60.00Hz",
            "3840x2160@59.94Hz",
            "3840x2160@29.97Hz",
            "3840x2160@23.98Hz",
            "1920x1080@165.00Hz",
            "1920x1080@143.98Hz",
            "1920x1080@119.88Hz",
            "1920x1080@59.94Hz",
            "1920x1080@50.00Hz",
            "1920x1080@23.98Hz"
        ]
    };

    // 1. Current mode canonical resolution (maps 165.00301 to 165)
    assert.strictEqual(currentMode(mon), "1920x1080@165");

    // 2. Format refresh rate tests
    assert.strictEqual(formatRefreshRate(60), "60 Hz");
    assert.strictEqual(formatRefreshRate(59.94), "59.94 Hz");
    assert.strictEqual(formatRefreshRate(165), "165 Hz");
    assert.strictEqual(formatRefreshRate(165.00301), "165 Hz");
    assert.strictEqual(formatRefreshRate(143.98), "143.98 Hz");
    assert.strictEqual(formatRefreshRate(119.88), "119.88 Hz");
    assert.strictEqual(formatRefreshRate(23.98), "23.98 Hz");
    assert.strictEqual(formatRefreshRate(50), "50 Hz");

    // 3. Modes for current resolution must be sorted descending and include both 60 and 59.94
    const curModes = modesForCurrentResolution(mon);
    assert.strictEqual(curModes.length, 7);
    const formattedRates = curModes.map(m => formatRefreshRate(m.parsed.refreshRate));
    assert.deepStrictEqual(formattedRates, [
        "165 Hz",
        "143.98 Hz",
        "119.88 Hz",
        "60 Hz",
        "59.94 Hz",
        "50 Hz",
        "23.98 Hz"
    ]);

    // Ensure all formatted rates are distinct - no duplicate "60 Hz" pills!
    const uniqueFormatted = Array.from(new Set(formattedRates));
    assert.strictEqual(uniqueFormatted.length, formattedRates.length, "All refresh rate pill labels must be unique");

    // 4. Mode equivalence must strictly separate 60 from 59.94
    assert.strictEqual(modesEquivalent("1920x1080@60", "1920x1080@59.94"), false, "60Hz and 59.94Hz must not be equivalent");
    assert.strictEqual(modesEquivalent("1920x1080@144", "1920x1080@143.98"), false, "144Hz and 143.98Hz must not be equivalent");
    assert.strictEqual(modesEquivalent("1920x1080@24", "1920x1080@23.98"), false, "24Hz and 23.98Hz must not be equivalent");

    // But accommodate PLL clock jitter (~0.003)
    assert.strictEqual(modesEquivalent("1920x1080@165", "1920x1080@165.00301"), true);
    assert.strictEqual(modesEquivalent("1920x1080@165", "1920x1080@165.00200"), true);

    // 5. Switching to 59.94 maps correctly
    const mon59 = Object.assign({}, mon, { refreshRate: 59.94002 });
    assert.strictEqual(currentMode(mon59), "1920x1080@59.94");

    // 6. Available resolutions lists both 60 and 59.94
    const resList = availableResolutions(mon);
    const fhd = resList.find(r => r.width === 1920 && r.height === 1080);
    assert.ok(fhd, "1080p must be found");
    assert.strictEqual(fhd.refreshRates.length, 7);
    assert.ok(fhd.refreshRates.includes(60));
    assert.ok(fhd.refreshRates.includes(59.94));

    console.log("  ✓ Test 8: Unrounded refresh rates, 59.94Hz vs 60.00Hz separation, and sorting passed");
}

// Test 9: DisplayModel.js metadata, scaling, resolution presets, and layout geometry
{
    const DisplayModel = require("../DisplayModel.js");

    // 1. Title & specs (including PPI calculation)
    const laptop = {
        name: "eDP-1",
        make: "BOE",
        model: "0x0B38",
        width: 2560,
        height: 1600,
        refreshRate: 165.002,
        scale: 2,
        transform: 0,
        x: 0,
        y: 0,
        physicalWidth: 340,
        physicalHeight: 210
    };
    const external = {
        name: "HDMI-A-5",
        make: "Acer Technologies",
        model: "VG252Q",
        width: 1920,
        height: 1080,
        refreshRate: 165.003,
        scale: 1.25,
        transform: 0,
        x: -1536,
        y: 0,
        physicalWidth: 540,
        physicalHeight: 300,
        availableModes: [
            "1920x1080@60.00Hz",
            "3840x2160@59.94Hz",
            "1920x1080@165.00Hz",
            "1280x720@60.00Hz"
        ]
    };

    assert.strictEqual(DisplayModel.displayTitle(laptop, "Built-in Display"), "Built-in Display");
    assert.strictEqual(DisplayModel.displayTitle(external, "Built-in Display"), "VG252Q");
    assert.strictEqual(DisplayModel.displaySpecs(external), "1920×1080 · 165 Hz · 91 ppi");
    assert.strictEqual(DisplayModel.displaySpecs(laptop), "2560×1600 · 165 Hz · 192 ppi");

    // 2. Scaling normalization and matching
    const presets = ["1", "1.25", "1.6", "2", "3", "4"];
    const fhdScales = DisplayModel.availableScales(presets, 1920, 1080);
    assert.ok(fhdScales.includes("1"));
    assert.ok(fhdScales.includes("1.25"));
    assert.strictEqual(DisplayModel.matchingScaleIndex(fhdScales, 1.25, 1920, 1080), fhdScales.indexOf("1.25"));

    const edpScales = DisplayModel.availableScales(presets, 2560, 1600);
    assert.strictEqual(DisplayModel.matchingScaleIndex(edpScales, 2, 2560, 1600), edpScales.indexOf("2"));

    // 3. Resolution options & labels
    const resOpts = DisplayModel.resolutionOptions(external.availableModes, 1920, 1080);
    assert.deepStrictEqual(resOpts, ["1920x1080", "3840x2160"]);
    assert.strictEqual(DisplayModel.resolutionLabel("1920x1080"), "1080p");
    assert.strictEqual(DisplayModel.resolutionLabel("3840x2160"), "4K");

    // 4. Layout logicalRect (including rotated) & snapping
    const rects = [DisplayModel.logicalRect(external), DisplayModel.logicalRect(laptop)];
    assert.deepStrictEqual(rects, [
        { name: "HDMI-A-5", x: -1536, y: 0, w: 1536, h: 864 },
        { name: "eDP-1", x: 0, y: 0, w: 1280, h: 800 }
    ]);

    const rotated = DisplayModel.logicalRect({ name: "DP-1", width: 1920, height: 1080, scale: 1, transform: 1, x: 0, y: 0 });
    assert.deepStrictEqual(rotated, { name: "DP-1", x: 0, y: 0, w: 1080, h: 1920 });

    const placedRight = DisplayModel.placeDisplay(rects, "HDMI-A-5", "right");
    assert.strictEqual(placedRight[1].x, 0);
    assert.strictEqual(placedRight[0].x, 1280);
    assert.strictEqual(DisplayModel.sameLayout(rects, DisplayModel.normalizeLayout(rects)), false);

    console.log("  ✓ Test 9: DisplayModel.js metadata, scaling, resolution presets, and layout geometry passed");
}

// Test 10: ProfileModel.js identity matching, weak serials, and migration
{
    const ProfileModel = require("../ProfileModel.js");

    // 1. Weak vs strong serials
    assert.strictEqual(ProfileModel.isWeakSerial(""), true);
    assert.strictEqual(ProfileModel.isWeakSerial("0"), true);
    assert.strictEqual(ProfileModel.isWeakSerial("0x00000000"), true);
    assert.strictEqual(ProfileModel.isWeakSerial("0x00000003"), true);
    assert.strictEqual(ProfileModel.isWeakSerial("16843009"), true); // 0x01010101
    assert.strictEqual(ProfileModel.isWeakSerial("Unknown"), true);
    assert.strictEqual(ProfileModel.isWeakSerial("TH6EE0078556"), false);
    assert.strictEqual(ProfileModel.isWeakSerial("H4ZT500123"), false);

    // 2. Port swap: strong serial follows across DP-3 -> DP-5
    const acerSaved = ProfileModel.normalizeEntry({
        id: "Acer Technologies VG252Q TH6EE0078556",
        name: "DP-3",
        make: "Acer Technologies",
        model: "VG252Q",
        serial: "TH6EE0078556",
        acMode: "1920x1080@165",
        batteryMode: "1920x1080@60"
    });
    const acerLiveDock = {
        name: "DP-5",
        make: "Acer Technologies",
        model: "VG252Q",
        serial: "TH6EE0078556"
    };
    const swapRes = ProfileModel.matchMonitors([acerSaved], [acerLiveDock]);
    assert.strictEqual(swapRes.changed, true);
    assert.strictEqual(swapRes.entries[0].name, "DP-5");
    assert.strictEqual(swapRes.byId[acerSaved.id], acerLiveDock);
    assert.strictEqual(swapRes.unmatched.length, 0);

    // 3. No hijack: Dell plugged into DP-3 must NOT inherit Acer's profile
    const dellLive = {
        name: "DP-3",
        make: "Dell Inc.",
        model: "DELL U2723QE",
        serial: "DL998877"
    };
    const noHijackRes = ProfileModel.matchMonitors([acerSaved], [dellLive]);
    assert.strictEqual(noHijackRes.changed, false);
    assert.strictEqual(noHijackRes.entries[0].name, "DP-3");
    assert.strictEqual(noHijackRes.byId[acerSaved.id], undefined);
    assert.strictEqual(noHijackRes.unmatched.length, 1);
    assert.strictEqual(noHijackRes.unmatched[0], dellLive);

    // 4. Legacy v0.5 migration fills identity and assigns id
    const legacyEntry = ProfileModel.normalizeEntry({
        name: "eDP-1",
        enabled: true,
        acMode: "2560x1600@165",
        batteryMode: "2560x1600@60"
    });
    const boeLive = {
        name: "eDP-1",
        make: "BOE",
        model: "0x0B38",
        serial: "0x00000003"
    };
    const migRes = ProfileModel.matchMonitors([legacyEntry], [boeLive]);
    assert.strictEqual(migRes.changed, true);
    assert.strictEqual(migRes.entries[0].id, "BOE 0x0B38 0x00000003");
    assert.strictEqual(migRes.entries[0].make, "BOE");
    assert.strictEqual(migRes.entries[0].model, "0x0B38");
    assert.strictEqual(migRes.entries[0].serial, "0x00000003");
    assert.strictEqual(migRes.byId["BOE 0x0B38 0x00000003"], boeLive);

    // 5. Weak serial unique: BOE with changed weak serial and connector still matches uniquely
    const boeMoved = {
        name: "eDP-2",
        make: "BOE",
        model: "0x0B38",
        serial: "0x00000004"
    };
    const weakRes = ProfileModel.matchMonitors(migRes.entries, [boeMoved]);
    assert.strictEqual(weakRes.changed, true);
    assert.strictEqual(weakRes.entries[0].name, "eDP-2");
    assert.strictEqual(weakRes.entries[0].serial, "0x00000003"); // Weak serial does not churn
    assert.strictEqual(weakRes.byId["BOE 0x0B38 0x00000003"], boeMoved);

    // 6. Identical twins (same make+model, weak serial) resolve via connector tie-breaker without cross-assign
    const twinA = ProfileModel.normalizeEntry({
        id: "Dell P2422H 0x00000001",
        name: "DP-1",
        make: "Dell",
        model: "P2422H",
        serial: "0x00000001",
        acMode: "1920x1080@75",
        batteryMode: "1920x1080@60"
    });
    const twinB = ProfileModel.normalizeEntry({
        id: "Dell P2422H 0x00000001 #2",
        name: "DP-2",
        make: "Dell",
        model: "P2422H",
        serial: "0x00000001",
        acMode: "1920x1080@60",
        batteryMode: "1920x1080@60"
    });
    const liveTwinBOnDp2 = { name: "DP-2", make: "Dell", model: "P2422H", serial: "0x00000001" };
    const liveTwinUnknownOnDp4 = { name: "DP-4", make: "Dell", model: "P2422H", serial: "0x00000001" };
    const twinRes = ProfileModel.matchMonitors([twinA, twinB], [liveTwinBOnDp2]);
    assert.strictEqual(twinRes.byId[twinB.id], liveTwinBOnDp2);
    assert.strictEqual(twinRes.byId[twinA.id], undefined);

    const twinAmbiguous = ProfileModel.matchMonitors([twinA, twinB], [liveTwinUnknownOnDp4]);
    assert.strictEqual(twinAmbiguous.byId[twinA.id], undefined);
    assert.strictEqual(twinAmbiguous.byId[twinB.id], undefined);
    assert.strictEqual(twinAmbiguous.unmatched.length, 1);

    // 7. ensureIds deduplication
    const dupes = ProfileModel.ensureIds([
        ProfileModel.normalizeEntry({ name: "DP-1", make: "Dell", model: "U2723QE", serial: "0" }),
        ProfileModel.normalizeEntry({ name: "DP-2", make: "Dell", model: "U2723QE", serial: "0" })
    ]);
    assert.strictEqual(dupes.entries[0].id, "Dell U2723QE 0");
    assert.strictEqual(dupes.entries[1].id, "Dell U2723QE 0 #2");

    console.log("  ✓ Test 10: ProfileModel.js identity matching, weak serials, twins, and migration passed");
}

// Test 11: ProfileModel.js power tiers, VRR targets, manual overrides, and Lua builder
{
    const ProfileModel = require("../ProfileModel.js");

    // 1. Power tier & hysteresis
    assert.strictEqual(ProfileModel.resolvePowerTier(false, 10, 30, "lowBattery"), "ac");
    assert.strictEqual(ProfileModel.resolvePowerTier(true, -1, 30, "battery"), "battery");
    assert.strictEqual(ProfileModel.resolvePowerTier(true, 10, 0, "battery"), "battery");
    assert.strictEqual(ProfileModel.resolvePowerTier(true, 31, 30, "battery"), "battery");
    assert.strictEqual(ProfileModel.resolvePowerTier(true, 30, 30, "battery"), "lowBattery");
    assert.strictEqual(ProfileModel.resolvePowerTier(true, 31, 30, "lowBattery"), "lowBattery");
    assert.strictEqual(ProfileModel.resolvePowerTier(true, 32, 30, "lowBattery"), "lowBattery");
    assert.strictEqual(ProfileModel.resolvePowerTier(true, 33, 30, "lowBattery"), "battery");

    // 2. Targets & lowBattery fallback
    const monWithLow = ProfileModel.normalizeEntry({
        id: "edp",
        name: "eDP-1",
        acMode: "2560x1600@165",
        batteryMode: "2560x1600@120",
        lowBatteryMode: "2560x1600@60",
        acVrr: 2,
        batteryVrr: 0,
        lowBatteryVrr: null
    });
    const monNoLow = ProfileModel.normalizeEntry({
        id: "hdmi",
        name: "HDMI-A-5",
        acMode: "1920x1080@165",
        batteryMode: "1920x1080@60"
    });

    assert.deepStrictEqual(ProfileModel.targetForTier(monWithLow, "ac"), { mode: "2560x1600@165", vrr: 2 });
    assert.deepStrictEqual(ProfileModel.targetForTier(monWithLow, "lowBattery"), { mode: "2560x1600@60", vrr: 0 });
    assert.deepStrictEqual(ProfileModel.targetForTier(monNoLow, "lowBattery"), { mode: "1920x1080@60", vrr: null });

    // 3. Manual override effectiveTarget & survival rules
    const override = { mode: "2560x1600@165", tier: "battery" };
    assert.deepStrictEqual(
        ProfileModel.effectiveTarget(monWithLow, "battery", override),
        { mode: "2560x1600@165", vrr: 0, overridden: true, source: "manual" }
    );
    assert.deepStrictEqual(
        ProfileModel.effectiveTarget(monWithLow, "lowBattery", override),
        { mode: "2560x1600@60", vrr: 0, overridden: false, source: "tier" }
    );

    assert.strictEqual(ProfileModel.overrideSurvivesTierChange(monWithLow, "ac", "battery"), false);
    assert.strictEqual(ProfileModel.overrideSurvivesTierChange(monWithLow, "battery", "ac"), false);
    assert.strictEqual(ProfileModel.overrideSurvivesTierChange(monWithLow, "battery", "lowBattery"), false);
    assert.strictEqual(ProfileModel.overrideSurvivesTierChange(monNoLow, "battery", "lowBattery"), true);

    // 4. Lua builder
    assert.strictEqual(
        ProfileModel.buildMonitorLua("eDP-1", "2560x1600@165", null),
        'hl.monitor({ output = "eDP-1", mode = "2560x1600@165" })'
    );
    assert.strictEqual(
        ProfileModel.buildMonitorLua("eDP-1", "2560x1600@165", 2),
        'hl.monitor({ output = "eDP-1", mode = "2560x1600@165", vrr = 2 })'
    );
    assert.strictEqual(
        ProfileModel.buildMonitorLua('DP-"1', "1920x1080@60", 99),
        'hl.monitor({ output = "DP-\\"1", mode = "1920x1080@60" })'
    );

    console.log("  ✓ Test 11: ProfileModel.js power tiers, VRR targets, manual overrides, and Lua builder passed");
}

// Test 12: ProfileModel.js rate stepping, cycling, tier toggle, and switch report formatting
{
    const ProfileModel = require("../ProfileModel.js");

    // 1. stepRate & cycleRate (unsorted input, fractional equivalence, clamp vs wrap)
    const modes = ["2560x1600@165.00Hz", "2560x1600@60.00Hz", "2560x1600@120.00Hz", "2560x1600@165.002Hz"];
    assert.strictEqual(ProfileModel.stepRate(modes, "2560x1600@60", 1, false), "2560x1600@120.00");
    assert.strictEqual(ProfileModel.stepRate(modes, "2560x1600@120", 1, false), "2560x1600@165.00");
    assert.strictEqual(ProfileModel.stepRate(modes, "2560x1600@165.002", 1, false), "2560x1600@165.00"); // clamped
    assert.strictEqual(ProfileModel.stepRate(modes, "2560x1600@60", -1, false), "2560x1600@60.00");    // clamped
    assert.strictEqual(ProfileModel.cycleRate(modes, "2560x1600@165.002"), "2560x1600@60.00");        // wrapped
    assert.strictEqual(ProfileModel.stepRate(modes, "2560x1600@60", -1, true), "2560x1600@165.00");   // wrapped backwards
    assert.strictEqual(ProfileModel.stepRate([], "2560x1600@60", 1, true), "");

    // 2. toggleTierTargetMode
    const entry = ProfileModel.normalizeEntry({
        id: "edp",
        name: "eDP-1",
        acMode: "2560x1600@165",
        batteryMode: "2560x1600@60"
    });
    assert.deepStrictEqual(
        ProfileModel.toggleTierTargetMode(entry, "ac", null),
        { action: "override", mode: "2560x1600@60" }
    );
    assert.deepStrictEqual(
        ProfileModel.toggleTierTargetMode(entry, "battery", null),
        { action: "override", mode: "2560x1600@165" }
    );
    assert.deepStrictEqual(
        ProfileModel.toggleTierTargetMode(entry, "ac", { tier: "ac", mode: "2560x1600@60" }),
        { action: "clear", mode: "2560x1600@165" }
    );

    // 3. formatSwitchReport & sanitizeFeedback
    assert.strictEqual(
        ProfileModel.formatSwitchReport("battery", [{ name: "eDP-1", mode: "2560x1600@60.00" }]),
        "eDP-1 · 60 Hz (Battery)"
    );
    assert.strictEqual(
        ProfileModel.formatSwitchReport("ac", [
            { name: "eDP-1", mode: "2560x1600@165.002" },
            { name: "HDMI-A-5", mode: "1920x1080@59.94" }
        ]),
        "eDP-1 · 165 Hz, HDMI-A-5 · 59.94 Hz (AC)"
    );
    assert.strictEqual(
        ProfileModel.formatSwitchReport("lowBattery", [{ name: "eDP-1", mode: "2560x1600@48" }]),
        "eDP-1 · 48 Hz (Low Battery)"
    );
    // Deduplicates repeated monitor names cleanly
    assert.strictEqual(
        ProfileModel.formatSwitchReport("ac", [
            { name: "eDP-1", mode: "2560x1600@165" },
            { name: "eDP-1", mode: "2560x1600@165" }
        ]),
        "eDP-1 · 165 Hz (AC)"
    );
    assert.strictEqual(ProfileModel.formatSwitchReport("ac", []), "");

    // Compact OSD report formatting (fits Omarchy's 190px OSD card without truncation)
    assert.strictEqual(
        ProfileModel.formatOsdReport("ac", [{ name: "eDP-1", mode: "2560x1600@165.002" }]),
        "165 Hz · AC"
    );
    assert.strictEqual(
        ProfileModel.formatOsdReport("battery", [
            { name: "eDP-1", mode: "2560x1600@60" },
            { name: "HDMI-A-5", mode: "1920x1080@60" }
        ]),
        "60 Hz · Battery"
    );
    assert.strictEqual(
        ProfileModel.formatOsdReport("ac", [
            { name: "eDP-1", mode: "2560x1600@165" },
            { name: "HDMI-A-5", mode: "1920x1080@60" }
        ]),
        "165/60 Hz · AC"
    );
    assert.strictEqual(
        ProfileModel.formatOsdReport("lowBattery", [{ name: "eDP-1", mode: "2560x1600@48" }]),
        "48 Hz · Low Bat"
    );
    assert.strictEqual(ProfileModel.tierIcon("ac"), "󰚥");
    assert.strictEqual(ProfileModel.tierIcon("battery"), "󰂁");
    assert.strictEqual(ProfileModel.tierIcon("lowBattery"), "󰂃");

    assert.strictEqual(ProfileModel.sanitizeFeedback("osd"), "osd");
    assert.strictEqual(ProfileModel.sanitizeFeedback("NOTIFICATION"), "notification");
    assert.strictEqual(ProfileModel.sanitizeFeedback("invalid"), "off");
    assert.strictEqual(ProfileModel.sanitizeFeedback(null), "off");

    console.log("  ✓ Test 12: ProfileModel.js rate stepping, cycling, tier toggle, and feedback formatting passed");
}



// Test 13: DisplayModel modeExists, formatChipRate, modeLabel, autoDetectMonitor
{
    const mon = {
        name: "HDMI-A-5",
        width: 1920,
        height: 1080,
        refreshRate: 165.002,
        focused: true,
        availableModes: ["1920x1080@165.00Hz", "1920x1080@59.94Hz", "1920x1080@60.00Hz"]
    };
    assert.strictEqual(modeExists(mon, "1920x1080@165"), true);
    assert.strictEqual(modeExists(mon, "1920x1080@59.94"), true);
    assert.strictEqual(modeExists(mon, "1920x1080@144"), false);
    assert.strictEqual(formatChipRate("1920x1080@165.002"), "165");
    assert.strictEqual(formatChipRate("1920x1080@59.94"), "59.94");
    assert.strictEqual(modeLabel("1920x1080@165.00Hz"), "1920×1080 · 165 Hz");
    assert.strictEqual(modeLabel("1920x1080@59.94Hz"), "1920×1080 · 59.94 Hz");

    const edp = { name: "eDP-1", width: 2560, height: 1600, refreshRate: 60, focused: false };
    assert.strictEqual(autoDetectMonitor([mon, edp]), edp, "Should prefer internal display");
    assert.strictEqual(autoDetectMonitor([{ name: "DP-1", focused: false }, mon]), mon, "Should prefer focused external display");
    assert.strictEqual(autoDetectMonitor([]), null);

    console.log("  ✓ Test 13: DisplayModel modeExists, formatChipRate, modeLabel, autoDetectMonitor passed");
}

// Test 14: ProfileModel.reconcileConfiguration (self-healing, alignment, skipEntryId, auto-detect)
{
    const liveEdp = {
        name: "eDP-1",
        make: "BOE",
        model: "0x0B38",
        serial: "0x00000003",
        width: 2560,
        height: 1600,
        refreshRate: 165.0,
        availableModes: [
            "2560x1600@165.00Hz",
            "2560x1600@60.00Hz",
            "1920x1080@120.00Hz",
            "1920x1080@60.00Hz"
        ]
    };
    const liveExt = {
        name: "DP-1",
        make: "Acer",
        model: "VG252Q",
        serial: "TH6EE0078556",
        width: 1920,
        height: 1080,
        refreshRate: 144.0,
        availableModes: ["1920x1080@144.00Hz", "1920x1080@60.00Hz"]
    };

    // 1. Deferred before discovery completes
    const pre = ProfileModel.reconcileConfiguration(
        { lowBatteryThreshold: 25, monitors: [{ name: "eDP-1", acMode: "bad", batteryMode: "bad" }] },
        [],
        DisplayModel,
        { hasDiscoveredMonitors: false }
    );
    assert.strictEqual(pre.threshold, 25);
    assert.strictEqual(pre.needsPersist, false);
    assert.strictEqual(pre.entries.length, 1);

    // 2. Self-heals invalid AC mode, aligns mismatched Battery/LowBattery resolution, auto-detects DP-1
    const healed = ProfileModel.reconcileConfiguration(
        {
            lowBatteryThreshold: 20,
            monitors: [{
                id: "BOE 0x0B38 0x00000003",
                name: "eDP-1",
                make: "BOE",
                model: "0x0B38",
                serial: "0x00000003",
                acMode: "9999x9999@60",
                batteryMode: "1920x1080@60",
                lowBatteryMode: "1920x1080@120"
            }]
        },
        [liveEdp, liveExt],
        DisplayModel,
        { hasDiscoveredMonitors: true }
    );
    assert.strictEqual(healed.needsPersist, true);
    assert.strictEqual(healed.entries.length, 2);
    assert.strictEqual(healed.entries[0].acMode, "2560x1600@165");
    assert.strictEqual(healed.entries[0].batteryMode, "2560x1600@60");
    assert.strictEqual(healed.entries[0].lowBatteryMode, "2560x1600@60");
    assert.strictEqual(healed.entries[1].name, "DP-1");
    assert.strictEqual(healed.entries[1].acMode, "1920x1080@144");
    assert.strictEqual(healed.entries[1].batteryMode, "1920x1080@60");
    assert.ok(healed.changes.length >= 3);

    // 3. skipEntryId preserves entry untouched during revert confirmation
    const skipped = ProfileModel.reconcileConfiguration(
        {
            monitors: [{
                id: "BOE 0x0B38 0x00000003",
                name: "eDP-1",
                make: "BOE",
                model: "0x0B38",
                serial: "0x00000003",
                acMode: "1920x1080@120",
                batteryMode: "2560x1600@60"
            }]
        },
        [liveEdp],
        DisplayModel,
        { hasDiscoveredMonitors: true, skipEntryId: "BOE 0x0B38 0x00000003" }
    );
    assert.strictEqual(skipped.needsPersist, false);
    assert.strictEqual(skipped.entries[0].acMode, "1920x1080@120");
    assert.strictEqual(skipped.entries[0].batteryMode, "2560x1600@60");

    console.log("  ✓ Test 14: ProfileModel.reconcileConfiguration passed");
}

// Test 15: 4-level precedence, timed override expiry, and fullscreen/game boost detection
{
    const entry = ProfileModel.normalizeEntry({
        id: "edp",
        name: "eDP-1",
        acMode: "2560x1600@165",
        batteryMode: "2560x1600@60",
        acVrr: 0,
        batteryVrr: 0
    });

    // Tier default
    assert.deepStrictEqual(
        ProfileModel.effectiveTarget(entry, "battery", null, {}),
        { mode: "2560x1600@60", vrr: 0, overridden: false, source: "tier" }
    );

    // Preset lock overrides tier default
    assert.deepStrictEqual(
        ProfileModel.effectiveTarget(entry, "battery", null, {
            presetLock: { mode: "2560x1600@120", vrr: 2 }
        }),
        { mode: "2560x1600@120", vrr: 2, overridden: false, source: "preset" }
    );

    // Fullscreen boost overrides preset lock
    assert.deepStrictEqual(
        ProfileModel.effectiveTarget(entry, "battery", null, {
            presetLock: { mode: "2560x1600@120", vrr: 2 },
            fullscreenBoost: { mode: "2560x1600@165", vrr: 3 }
        }),
        { mode: "2560x1600@165", vrr: 3, overridden: false, source: "fullscreen" }
    );

    // Manual override beats everything
    const now = 1000000;
    const timedOv = { mode: "2560x1600@120", tier: "ac", expiresAt: now + 60000 };
    assert.deepStrictEqual(
        ProfileModel.effectiveTarget(entry, "battery", timedOv, {
            nowMs: now,
            presetLock: { mode: "2560x1600@60", vrr: 0 },
            fullscreenBoost: { mode: "2560x1600@165", vrr: 3 }
        }),
        { mode: "2560x1600@120", vrr: 0, overridden: true, source: "manual" }
    );
    // Timed override survives power tier changes while unexpired
    assert.strictEqual(ProfileModel.overrideSurvivesTierChange(entry, "ac", "battery", timedOv), true);
    assert.strictEqual(ProfileModel.isOverrideActive(timedOv, "battery", now + 60001), false);
    assert.strictEqual(ProfileModel.nextOverrideExpiryMs({ a: timedOv, b: { expiresAt: now + 10000 } }, now), 10000);
    assert.strictEqual(ProfileModel.nextOverrideExpiryMs({ a: { mode: "x", tier: "ac" } }, now), -1);

    // Expired override falls through to fullscreen boost
    assert.deepStrictEqual(
        ProfileModel.effectiveTarget(entry, "battery", timedOv, {
            nowMs: now + 65000,
            fullscreenBoost: { mode: "2560x1600@165", vrr: 3 }
        }),
        { mode: "2560x1600@165", vrr: 3, overridden: false, source: "fullscreen" }
    );

    // Fullscreen & game detection
    assert.strictEqual(ProfileModel.sanitizeFullscreenBoost("GAMES"), "games");
    assert.strictEqual(ProfileModel.sanitizeFullscreenBoost("bad"), "off");
    assert.strictEqual(ProfileModel.isGameClient({ contentType: "game", class: "foo" }), true);
    assert.strictEqual(ProfileModel.isGameClient({ tearingHint: true, class: "foo" }), true);
    assert.strictEqual(ProfileModel.isGameClient({ class: "steam_app_730" }), true);
    assert.strictEqual(ProfileModel.isGameClient({ class: "gamescope" }), true);
    assert.strictEqual(ProfileModel.isGameClient({ class: "firefox", title: "YouTube" }), false);

    const liveMons = [
        { id: 0, name: "eDP-1", disabled: false, activeWorkspace: { id: 1, name: "1" } },
        { id: 1, name: "HDMI-A-5", disabled: false, activeWorkspace: { id: 2, name: "2" } }
    ];
    const clients = [
        { workspace: { id: 1, name: "1" }, monitor: 0, lastIpcObject: { fullscreen: 1, class: "steam_app_730", title: "CS2" } }, // maximized only (bit 1)
        { workspace: { id: 2, name: "2" }, monitor: 1, lastIpcObject: { fullscreen: 2, class: "firefox", title: "Video" } }     // real fullscreen (bit 2), non-game
    ];
    assert.deepStrictEqual(ProfileModel.detectFullscreenBoostMonitors(clients, liveMons, "off"), {});
    assert.deepStrictEqual(ProfileModel.detectFullscreenBoostMonitors(clients, liveMons, "games"), {});
    const allFs = ProfileModel.detectFullscreenBoostMonitors(clients, liveMons, "all");
    assert.ok(allFs["HDMI-A-5"]);
    assert.strictEqual(allFs["HDMI-A-5"].isGame, false);
    assert.strictEqual(allFs["eDP-1"], undefined); // maximized bit 1 ignored

    const gameClients = [
        { workspace: { id: 1, name: "1" }, monitor: 0, lastIpcObject: { fullscreen: 2, class: "steam_app_730", title: "CS2" } }
    ];
    const gameFs = ProfileModel.detectFullscreenBoostMonitors(gameClients, liveMons, "games");
    assert.ok(gameFs["eDP-1"]);
    assert.strictEqual(gameFs["eDP-1"].isGame, true);

    console.log("  ✓ Test 15: precedence, timed overrides, and fullscreen/game detection passed");
}

// Test 16: Eco Battery brightness cap, Night Light auto-tier, and buildDiagnostics
{
    assert.strictEqual(ProfileModel.sanitizeBrightnessCap(0), 0);
    assert.strictEqual(ProfileModel.sanitizeBrightnessCap(-10), 0);
    assert.strictEqual(ProfileModel.sanitizeBrightnessCap(5), 10);
    assert.strictEqual(ProfileModel.sanitizeBrightnessCap(40.4), 40);
    assert.strictEqual(ProfileModel.sanitizeBrightnessCap(150), 100);
    assert.strictEqual(ProfileModel.sanitizeBrightnessCap("bad"), 0);

    assert.strictEqual(ProfileModel.sanitizeNightlightAuto("LOWBATTERY"), "lowBattery");
    assert.strictEqual(ProfileModel.sanitizeNightlightAuto("low"), "lowBattery");
    assert.strictEqual(ProfileModel.sanitizeNightlightAuto("battery"), "battery");
    assert.strictEqual(ProfileModel.sanitizeNightlightAuto("invalid"), "off");

    const a = ProfileModel.normalizeEntry({ id: "edp", name: "eDP-1", make: "BOE", model: "0x0B38", serial: "0x00000003", lowBatteryBrightnessCap: 40 });
    const b = ProfileModel.normalizeEntry({ id: "edp", name: "eDP-1", make: "BOE", model: "0x0B38", serial: "0x00000003", lowBatteryBrightnessCap: 50 });
    assert.strictEqual(a.lowBatteryBrightnessCap, 40);
    assert.strictEqual(ProfileModel.entryEquals(a, b), false);

    const diag = ProfileModel.buildDiagnostics({
        configuredMonitors: [a],
        matchedLiveById: {
            edp: { name: "eDP-1", vrr: false, hardwareDetails: { vrrCapable: true } }
        },
        failedBrightness: { edp: true },
        powerTier: "lowBattery",
        uiAttached: true,
        configLoaded: true,
        configValid: true,
        lowBatteryThreshold: 30,
        fullscreenBoost: "games",
        nightlightAuto: "lowBattery",
        presets: [{ name: "Desk" }],
        activePresetName: "Desk"
    });
    assert.strictEqual(diag.tier, "lowBattery");
    assert.strictEqual(diag.uiAttached, true);
    assert.strictEqual(diag.nightlightAuto, "lowBattery");
    assert.strictEqual(diag.monitors.length, 1);
    assert.strictEqual(diag.monitors[0].identityQuality, "weak-serial");
    assert.strictEqual(diag.monitors[0].brightnessBackend, "backlight");
    assert.strictEqual(diag.monitors[0].brightnessLockedOut, true);
    assert.strictEqual(diag.monitors[0].lowBatteryBrightnessCap, 40);
    assert.strictEqual(diag.monitors[0].vrrCapable, true);

    console.log("  ✓ Test 16: Eco Battery cap, Night Light auto, and diagnostics passed");
}

console.log("==> All tests passed successfully!");
