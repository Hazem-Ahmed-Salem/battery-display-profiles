// Unit tests for DimModel.js and DisplayModel.js numbering/projection/safety helpers

const assert = require("assert");
const DimModel = require("../DimModel.js");
const DisplayModel = require("../DisplayModel.js");
const ProfileModel = require("../ProfileModel.js");

console.log("==> Running DimModel & Layout helper unit tests...");

// Test 1: Sanitizers & connector safety
{
    assert.strictEqual(DimModel.sanitizeDimMinutes(0), 1);
    assert.strictEqual(DimModel.sanitizeDimMinutes(500), 240);
    assert.strictEqual(DimModel.sanitizeDimMinutes("bad"), 10);
    assert.strictEqual(DimModel.sanitizeDimLevel(1), 5);
    assert.strictEqual(DimModel.sanitizeDimLevel(99), 90);
    assert.strictEqual(DimModel.sanitizeDimLevel(null), 25);

    assert.strictEqual(DimModel.isSafeConnector("eDP-1"), true);
    assert.strictEqual(DimModel.isSafeConnector("HDMI-A-5"), true);
    assert.strictEqual(DimModel.isSafeConnector('DP-1"); os.execute("id'), false);
    assert.strictEqual(DisplayModel.isSafeConnectorName("DP-2.1"), true);
    assert.strictEqual(DisplayModel.isSafeConnectorName("DP-1;rm -rf /"), false);

    assert.strictEqual(ProfileModel.sanitizeNightlightTemp(1000), 2500);
    assert.strictEqual(ProfileModel.sanitizeNightlightTemp(7000), 6000);
    assert.strictEqual(ProfileModel.sanitizeNightlightTemp(3960), 4000);
    assert.strictEqual(ProfileModel.sanitizeTab("layout"), "layout");
    assert.strictEqual(ProfileModel.sanitizeTab("other"), "display");
    console.log("  ✓ Test 1: Sanitizers and safe connector checks passed");
}

// Test 2: evaluateDimStep (idle deadlines, focus reset, pause, single monitor, restore)
{
    const now = 1000000;
    const mons = [
        { name: "eDP-1", disabled: false },
        { name: "HDMI-A-1", disabled: false }
    ];
    const settings = { enabled: true, minutes: 2, level: 25 };

    // First run seeds timestamps and schedules exact 2-min deadline
    const r1 = DimModel.evaluateDimStep(mons, "eDP-1", {}, {}, settings, now, false);
    assert.deepStrictEqual(r1.toDim, []);
    assert.deepStrictEqual(r1.toRestore, []);
    assert.strictEqual(r1.nextWaitMs, 120000);

    // 90 seconds later: 30 seconds left
    const r2 = DimModel.evaluateDimStep(mons, "eDP-1", r1.updatedLastFocused, {}, settings, now + 90000, false);
    assert.deepStrictEqual(r2.toDim, []);
    assert.strictEqual(r2.nextWaitMs, 30000);

    // 120 seconds later: HDMI-A-1 dims
    const r3 = DimModel.evaluateDimStep(mons, "eDP-1", r2.updatedLastFocused, {}, settings, now + 120000, false);
    assert.deepStrictEqual(r3.toDim, ["HDMI-A-1"]);
    assert.strictEqual(r3.nextWaitMs, -1);

    // Focusing HDMI-A-1 restores it immediately
    const r4 = DimModel.evaluateDimStep(mons, "HDMI-A-1", r3.updatedLastFocused, { "HDMI-A-1": 80 }, settings, now + 125000, false);
    assert.deepStrictEqual(r4.toRestore, ["HDMI-A-1"]);

    // Fullscreen boost pauses dimming and restores dimmed monitors
    const r5 = DimModel.evaluateDimStep(mons, "eDP-1", r3.updatedLastFocused, { "HDMI-A-1": 80 }, settings, now + 130000, true);
    assert.deepStrictEqual(r5.toDim, []);
    assert.deepStrictEqual(r5.toRestore, ["HDMI-A-1"]);
    assert.strictEqual(r5.nextWaitMs, -1);

    // Disabling feature restores dimmed monitors
    const r6 = DimModel.evaluateDimStep(mons, "eDP-1", r3.updatedLastFocused, { "HDMI-A-1": 80 }, { enabled: false, minutes: 2, level: 25 }, now + 130000, false);
    assert.deepStrictEqual(r6.toRestore, ["HDMI-A-1"]);

    // Single monitor never dims
    const r7 = DimModel.evaluateDimStep([{ name: "eDP-1", disabled: false }], "eDP-1", {}, { "HDMI-A-1": 80 }, settings, now + 200000, false);
    assert.deepStrictEqual(r7.toDim, []);
    assert.deepStrictEqual(r7.toRestore, ["HDMI-A-1"]);
    console.log("  ✓ Test 2: evaluateDimStep lifecycle passed");
}

// Test 3: buildOrientationLua (vertical workspace rules, tablet transform, hostile name ignored)
{
    assert.strictEqual(DimModel.buildOrientationLua([{ name: "eDP-1", transform: 0 }], {}), "");
    const lua = DimModel.buildOrientationLua(
        [
            { name: "eDP-1", transform: 0 },
            { name: "DP-2", transform: 1 },
            { name: 'bad");os.execute("x', transform: 3 }
        ],
        { tablet: "DP-2", touchdevice: "eDP-1" }
    );
    assert.ok(lua.includes('workspace = "m[DP-2]"'));
    assert.ok(lua.includes('orientation = "top", direction = "down"'));
    assert.ok(lua.includes("tablet = { transform = 1 }"));
    assert.ok(!lua.includes("touchdevice"));
    assert.ok(!lua.includes("os.execute"));
    console.log("  ✓ Test 3: buildOrientationLua passed");
}

// Test 4: DisplayModel.numberMonitors and projectionState
{
    const numbered = DisplayModel.numberMonitors([
        { name: "HDMI-A-1", x: 1920, y: 0, width: 1920, height: 1080, scale: 1, disabled: false },
        { name: "eDP-1", x: 0, y: 100, width: 1920, height: 1080, scale: 1, disabled: false },
        { name: "DP-9", x: 0, y: 0, width: 1920, height: 1080, scale: 1, disabled: true }
    ]);
    assert.strictEqual(numbered.byName["eDP-1"], 1);
    assert.strictEqual(numbered.byName["HDMI-A-1"], 2);
    assert.strictEqual(numbered.byName["DP-9"], undefined);

    const extRight = DisplayModel.projectionState([
        { name: "eDP-1", x: 0, y: 0, width: 2560, height: 1600, scale: 1.6, transform: 0, disabled: false, mirrorOf: "none" },
        { name: "HDMI-A-1", x: 1600, y: 0, width: 1920, height: 1080, scale: 1, transform: 0, disabled: false, mirrorOf: "none" }
    ]);
    assert.strictEqual(extRight.mode, "extend");
    assert.strictEqual(extRight.side, "right");
    assert.strictEqual(extRight.canSwitch, true);

    const mirrored = DisplayModel.projectionState([
        { name: "eDP-1", x: 0, y: 0, width: 2560, height: 1600, scale: 1, transform: 0, disabled: false, mirrorOf: "none" },
        { name: "HDMI-A-1", x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0, disabled: false, mirrorOf: "eDP-1" }
    ]);
    assert.strictEqual(mirrored.mode, "mirror");

    const externalOnly = DisplayModel.projectionState([
        { name: "eDP-1", x: 0, y: 0, width: 2560, height: 1600, scale: 1, transform: 0, disabled: true, mirrorOf: "none" },
        { name: "HDMI-A-1", x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0, disabled: false, mirrorOf: "none" }
    ]);
    assert.strictEqual(externalOnly.mode, "external");

    const internalOnly = DisplayModel.projectionState([
        { name: "eDP-1", x: 0, y: 0, width: 2560, height: 1600, scale: 1, transform: 0, disabled: false, mirrorOf: "none" },
        { name: "HDMI-A-1", x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0, disabled: true, mirrorOf: "none" }
    ]);
    assert.strictEqual(internalOnly.mode, "internal");

    const single = DisplayModel.projectionState([
        { name: "eDP-1", x: 0, y: 0, width: 2560, height: 1600, scale: 1, transform: 0, disabled: false, mirrorOf: "none" }
    ]);
    assert.strictEqual(single.mode, "single");
    assert.strictEqual(single.canSwitch, false);

    // FALLBACK virtual output must be ignored by isVirtualOutputName, numberMonitors, projectionState, and pruned by reconcileConfiguration
    assert.strictEqual(DisplayModel.isVirtualOutputName("FALLBACK"), true);
    assert.strictEqual(DisplayModel.isVirtualOutputName("fallback"), true);
    assert.strictEqual(DisplayModel.isVirtualOutputName("eDP-1"), false);
    const withFallback = DisplayModel.projectionState([
        { name: "eDP-1", x: 0, y: 0, width: 2560, height: 1600, scale: 1, transform: 0, disabled: false, mirrorOf: "none" },
        { name: "FALLBACK", x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0, disabled: false, mirrorOf: "none" }
    ]);
    assert.strictEqual(withFallback.mode, "single");
    assert.strictEqual(withFallback.canSwitch, false);
    const numberedFb = DisplayModel.numberMonitors([
        { name: "FALLBACK", x: 0, y: 0, width: 1920, height: 1080, scale: 1, disabled: false },
        { name: "eDP-1", x: 0, y: 0, width: 2560, height: 1600, scale: 2, disabled: false }
    ]);
    assert.strictEqual(numberedFb.byName["FALLBACK"], undefined);
    assert.strictEqual(numberedFb.byName["eDP-1"], 1);

    const rec = ProfileModel.reconcileConfiguration(
        { monitors: [
            { id: "BOE 0x0B38 0x00000003", name: "eDP-1", make: "BOE", model: "0x0B38", serial: "0x00000003", enabled: true, acMode: "2560x1600@165", batteryMode: "2560x1600@60" },
            { id: "FALLBACK", name: "FALLBACK", enabled: true, acMode: "1920x1080@60", batteryMode: "1920x1080@60" }
        ] },
        [{ name: "eDP-1", make: "BOE", model: "0x0B38", serial: "0x00000003", width: 2560, height: 1600, refreshRate: 165, availableModes: ["2560x1600@165.00Hz", "2560x1600@60.00Hz"] }],
        DisplayModel,
        { hasDiscoveredMonitors: true }
    );
    assert.strictEqual(rec.entries.length, 1);
    assert.strictEqual(rec.entries[0].name, "eDP-1");
    assert.strictEqual(rec.needsPersist, true);
    console.log("  ✓ Test 4: numberMonitors, projectionState, & FALLBACK filtering/pruning passed");
}

console.log("==> All DimModel & Layout helper tests passed successfully!");
