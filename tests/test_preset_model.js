// Unit tests for PresetModel.js (layout presets, exact-set matching, apply planning, auto-apply)

const assert = require("assert");
const PresetModel = require("../PresetModel.js");
const ProfileModel = require("../ProfileModel.js");

const matchFn = ProfileModel.matchMonitors;

const edpLive = {
    name: "eDP-1",
    make: "BOE",
    model: "0x0B38",
    serial: "0x00000003",
    width: 2560,
    height: 1600,
    refreshRate: 165.002,
    x: 1536,
    y: 0,
    scale: 2,
    transform: 0,
    mirrorOf: "none",
    disabled: false
};

const hdmiLive = {
    name: "HDMI-A-5",
    make: "Acer Technologies",
    model: "VG252Q",
    serial: "TH6EE0078556",
    width: 1920,
    height: 1080,
    refreshRate: 165.003,
    x: 0,
    y: 0,
    scale: 1.25,
    transform: 0,
    mirrorOf: "none",
    disabled: false
};

console.log("==> Running PresetModel unit tests...");

// Test 1: Name sanitizing & markup safety
{
    assert.strictEqual(PresetModel.sanitizeName("  Desk  "), "Desk");
    assert.strictEqual(PresetModel.sanitizeName("Desk\n\t\x00"), "Desk");
    assert.strictEqual(PresetModel.sanitizeName("   \x1f  "), "");
    assert.strictEqual(PresetModel.sanitizeName("A".repeat(50)).length, 32);

    // Markup-shaped names survive as literal text (rendered with Text.PlainText)
    // and neutralizeMarkup escapes them for shared Omarchy tooltip sinks.
    const xss = '<img src="https://example.invalid/x">';
    assert.strictEqual(PresetModel.sanitizeName(xss), xss.slice(0, 32));
    assert.strictEqual(
        PresetModel.neutralizeMarkup('<img src="x"> & <b>y</b>'),
        '&lt;img src="x"&gt; &amp; &lt;b&gt;y&lt;/b&gt;'
    );
    console.log("  ✓ Test 1: sanitizeName and markup handling passed");
}

// Test 2: parsePresetList (array, JSON string, dedupe, cap at MAX_PRESETS)
{
    const baseOut = [{ name: "eDP-1", make: "BOE", model: "0x0B38", serial: "0x00000003", position: "0x0", scale: 2, transform: 0 }];
    const parsedArr = PresetModel.parsePresetList({
        presets: [
            { name: "Desk", autoApply: true, mirror: false, outputs: baseOut },
            { name: "desk", autoApply: false, mirror: true, outputs: baseOut }, // duplicate (case-insensitive)
            { name: "", outputs: baseOut },                                     // invalid empty name
            { name: "Empty", outputs: [] }                                      // invalid empty outputs
        ]
    });
    assert.strictEqual(parsedArr.length, 1);
    assert.strictEqual(parsedArr[0].name, "Desk");
    assert.strictEqual(parsedArr[0].autoApply, true);

    const parsedJson = PresetModel.parsePresetList({
        presets: JSON.stringify([{ name: "Travel", autoApply: false, mirror: false, outputs: baseOut }])
    });
    assert.strictEqual(parsedJson.length, 1);
    assert.strictEqual(parsedJson[0].name, "Travel");

    // Cap at MAX_PRESETS
    const many = [];
    for (let i = 0; i < 25; i++) {
        many.push({ name: "Preset " + i, outputs: baseOut });
    }
    assert.strictEqual(PresetModel.parsePresetList({ presets: many }).length, PresetModel.MAX_PRESETS);
    console.log("  ✓ Test 2: parsePresetList array/JSON/dedupe/cap passed");
}

// Test 3: captureLayout (extended pair, mirrored pair, single laptop, ignores disabled)
{
    const desk = PresetModel.captureLayout("Desk", [edpLive, hdmiLive], false);
    assert.strictEqual(desk.name, "Desk");
    assert.strictEqual(desk.mirror, false);
    assert.strictEqual(desk.outputs.length, 2);
    assert.strictEqual(desk.outputs[0].position, "1536x0");
    assert.strictEqual(desk.outputs[0].scale, 2);
    assert.strictEqual(desk.outputs[1].position, "0x0");
    assert.strictEqual(desk.outputs[1].scale, 1.25);

    const mirroredHdmi = Object.assign({}, hdmiLive, { mirrorOf: "eDP-1" });
    const pres = PresetModel.captureLayout("Presentation", [edpLive, mirroredHdmi], true);
    assert.strictEqual(pres.mirror, true);
    assert.strictEqual(pres.outputs[0].position, "1536x0");
    assert.strictEqual(pres.outputs[0].scale, 2);
    assert.strictEqual(pres.outputs[1].position, null);
    assert.strictEqual(pres.outputs[1].scale, null);
    assert.strictEqual(pres.outputs[1].transform, null);

    const disabledExt = Object.assign({}, hdmiLive, { disabled: true });
    const travel = PresetModel.captureLayout("Travel", [edpLive, disabledExt], false);
    assert.strictEqual(travel.outputs.length, 1);
    assert.strictEqual(travel.outputs[0].name, "eDP-1");
    console.log("  ✓ Test 3: captureLayout extended/mirrored/clamshell passed");
}

// Test 4: Exact-set matching, connector rename, weak-serial twins
{
    const desk = PresetModel.captureLayout("Desk", [edpLive, hdmiLive], false);
    // Subset rejected
    assert.strictEqual(PresetModel.resolvePreset(desk, [edpLive], matchFn).exact, false);
    // Superset rejected
    const third = { name: "DP-2", make: "LG", model: "27GP850", serial: "XYZ999", x: 0, y: 0, scale: 1, transform: 0, disabled: false };
    assert.strictEqual(PresetModel.resolvePreset(desk, [edpLive, hdmiLive, third], matchFn).exact, false);

    // Connector rename (HDMI-A-5 -> DP-3) still matches by identity
    const hdmiRenamed = Object.assign({}, hdmiLive, { name: "DP-3" });
    const renamedRes = PresetModel.resolvePreset(desk, [edpLive, hdmiRenamed], matchFn);
    assert.strictEqual(renamedRes.exact, true);
    assert.strictEqual(renamedRes.byIndex[1].name, "DP-3");

    // Weak-serial twins tie-broken by connector name
    const twin1 = { name: "DP-1", make: "Dell", model: "P2422H", serial: "0x00000001", x: 0, y: 0, scale: 1, transform: 0, disabled: false };
    const twin2 = { name: "DP-2", make: "Dell", model: "P2422H", serial: "0x00000001", x: 1920, y: 0, scale: 1, transform: 0, disabled: false };
    const twinPreset = PresetModel.captureLayout("Twins", [twin1, twin2], false);
    const twinRes = PresetModel.resolvePreset(twinPreset, [twin2, twin1], matchFn);
    assert.strictEqual(twinRes.exact, true);
    assert.strictEqual(twinRes.byIndex[0].name, "DP-1");
    assert.strictEqual(twinRes.byIndex[1].name, "DP-2");
    console.log("  ✓ Test 4: exact-set matching, connector rename, twins passed");
}

// Test 5: layoutMatches & scale tolerance
{
    const desk = PresetModel.captureLayout("Desk", [edpLive, hdmiLive], false);
    assert.strictEqual(PresetModel.layoutMatches(desk, [edpLive, hdmiLive], false, matchFn), true);
    assert.strictEqual(PresetModel.activePresetName([desk], [edpLive, hdmiLive], false, matchFn), "Desk");

    // Tiny float drift within 0.001 still matches
    const drifted = Object.assign({}, hdmiLive, { scale: 1.2504 });
    assert.strictEqual(PresetModel.layoutMatches(desk, [edpLive, drifted], false, matchFn), true);

    // Moved position does not match
    const moved = Object.assign({}, hdmiLive, { x: 2816 });
    assert.strictEqual(PresetModel.layoutMatches(desk, [edpLive, moved], false, matchFn), false);

    // Mirror mismatch does not match
    assert.strictEqual(PresetModel.layoutMatches(desk, [edpLive, hdmiLive], true, matchFn), false);
    console.log("  ✓ Test 5: layoutMatches and scale tolerance passed");
}

// Test 6: planApply ordering, no-op when matching, unsafe connector guard, transform >= 4
{
    const desk = PresetModel.captureLayout("Desk", [edpLive, hdmiLive], false);
    // Already matching -> no steps
    assert.deepStrictEqual(PresetModel.planApply(desk, [edpLive, hdmiLive], false, matchFn), []);

    // Mirror off + scale + rotate + layout ordering
    const changedEdp = Object.assign({}, edpLive, { scale: 1.5, transform: 1 });
    const changedHdmi = Object.assign({}, hdmiLive, { x: 2000, mirrorOf: "eDP-1" });
    const steps = PresetModel.planApply(desk, [changedEdp, changedHdmi], true, matchFn);
    assert.deepStrictEqual(steps[0], { command: ["omarchy-hyprland-monitor-internal-mirror", "off"] });
    assert.deepStrictEqual(steps[1], { barrier: true });
    assert.deepStrictEqual(steps[2], { command: ["omarchy-hyprland-monitor-scaling", "--monitor", "eDP-1", "2"] });
    assert.deepStrictEqual(steps[3], { command: ["omarchy-hyprland-monitor-rotate", "--monitor", "eDP-1", "0"] });
    assert.deepStrictEqual(steps[4], { barrier: true });
    assert.deepStrictEqual(steps[5], { layout: true });

    // Unsafe connector name skipped
    const badLive = Object.assign({}, hdmiLive, { name: "HDMI-1;rm -rf /", scale: 1 });
    const badPreset = PresetModel.captureLayout("Bad", [badLive], false);
    badPreset.outputs[0].scale = 2;
    assert.deepStrictEqual(PresetModel.planApply(badPreset, [badLive], false, matchFn), []);

    // Flipped transform >= 4 is not rotated
    const flipPreset = PresetModel.captureLayout("Flip", [edpLive], false);
    flipPreset.outputs[0].transform = 5;
    assert.deepStrictEqual(PresetModel.planApply(flipPreset, [edpLive], false, matchFn), []);

    // Layout command builder uses fresh connector name
    const hdmiRenamed = Object.assign({}, hdmiLive, { name: "DP-3" });
    assert.deepStrictEqual(
        PresetModel.buildLayoutCommand(desk, [edpLive, hdmiRenamed], matchFn),
        ["omarchy-hyprland-monitor-layout", "eDP-1=1536x0", "DP-3=0x0"]
    );
    console.log("  ✓ Test 6: planApply ordering, guards, and layout builder passed");
}

// Test 7: upsert, setAutoApply (one per topology), remove, describe
{
    const desk = PresetModel.captureLayout("Desk", [edpLive, hdmiLive], false);
    const deskAlt = PresetModel.captureLayout("Desk Alt", [edpLive, hdmiLive], true);
    const travel = PresetModel.captureLayout("Travel", [edpLive], false);

    let list = [];
    list = PresetModel.upsertPreset(list, desk);
    list = PresetModel.upsertPreset(list, deskAlt);
    list = PresetModel.upsertPreset(list, travel);
    assert.strictEqual(list.length, 3);

    list = PresetModel.setAutoApply(list, "Desk", true, matchFn);
    list = PresetModel.setAutoApply(list, "Travel", true, matchFn);
    assert.strictEqual(PresetModel.findPresetByName(list, "Desk").autoApply, true);
    assert.strictEqual(PresetModel.findPresetByName(list, "Travel").autoApply, true);

    // Turning autoApply on for Desk Alt disables Desk (same topology), keeps Travel
    list = PresetModel.setAutoApply(list, "Desk Alt", true, matchFn);
    assert.strictEqual(PresetModel.findPresetByName(list, "Desk").autoApply, false);
    assert.strictEqual(PresetModel.findPresetByName(list, "Desk Alt").autoApply, true);
    assert.strictEqual(PresetModel.findPresetByName(list, "Travel").autoApply, true);

    assert.strictEqual(PresetModel.findAutoPreset(list, [edpLive, hdmiLive], matchFn).name, "Desk Alt");
    assert.strictEqual(PresetModel.findAutoPreset(list, [edpLive], matchFn).name, "Travel");

    assert.strictEqual(PresetModel.describePreset(PresetModel.findPresetByName(list, "Desk Alt")), "2 displays · Mirror · Auto");
    assert.strictEqual(PresetModel.describePreset(PresetModel.findPresetByName(list, "Desk")), "2 displays · Extend");

    // Case-insensitive replace via upsert
    const deskUpdated = PresetModel.captureLayout("desk", [edpLive, hdmiLive], false);
    list = PresetModel.upsertPreset(list, deskUpdated);
    assert.strictEqual(list.length, 3);

    list = PresetModel.removePreset(list, "DESK ALT");
    assert.strictEqual(list.length, 2);
    // Test 8: Thumbnail model, rename, duplicate, flags, clamshell, lockProfile
    console.log("  ✓ Test 7: upsert, setAutoApply, findAutoPreset, remove, describe passed");
}

// Test 8: Clamshell (disableInternal) matching, layoutMatches, planApply, and re-enabling internal panel
{
    const edpDisabled = Object.assign({}, edpLive, { disabled: true });
    const extOnly = PresetModel.captureLayout("Docked", [edpLive, hdmiLive], false, { disableInternal: true });
    assert.strictEqual(extOnly.disableInternal, true);
    assert.strictEqual(extOnly.mirror, false);
    assert.strictEqual(extOnly.outputs.length, 1);
    assert.strictEqual(extOnly.outputs[0].name, "HDMI-A-5");
    assert.strictEqual(PresetModel.describePreset(extOnly), "1 display · External only");

    // Cannot create disableInternal preset with zero external displays
    assert.strictEqual(PresetModel.captureLayout("Bad", [edpLive], false, { disableInternal: true }), null);

    // Matches even while built-in panel is active, and plans internal off
    assert.strictEqual(PresetModel.resolvePreset(extOnly, [edpLive, hdmiLive], matchFn).exact, true);
    assert.strictEqual(PresetModel.layoutMatches(extOnly, [edpLive, hdmiLive], false, matchFn), false);
    const disableSteps = PresetModel.planApply(extOnly, [edpLive, hdmiLive], false, matchFn);
    assert.deepStrictEqual(disableSteps[0], { command: ["omarchy-hyprland-monitor-internal", "off"] });
    assert.deepStrictEqual(disableSteps[1], { barrier: true });

    // If mirrored first, disables mirror before disabling internal panel
    const mirrorThenDisable = PresetModel.planApply(extOnly, [edpLive, hdmiLive], true, matchFn);
    assert.deepStrictEqual(mirrorThenDisable[0], { command: ["omarchy-hyprland-monitor-internal-mirror", "off"] });
    assert.deepStrictEqual(mirrorThenDisable[1], { barrier: true });
    assert.deepStrictEqual(mirrorThenDisable[2], { command: ["omarchy-hyprland-monitor-internal", "off"] });
    assert.deepStrictEqual(mirrorThenDisable[3], { barrier: true });

    // Once built-in panel is disabled, layoutMatches returns true
    assert.strictEqual(PresetModel.layoutMatches(extOnly, [edpDisabled, hdmiLive], false, matchFn), true);
    assert.deepStrictEqual(PresetModel.planApply(extOnly, [edpDisabled, hdmiLive], false, matchFn), []);

    // Switching back to a dual preset sees disabled built-in panel and re-enables it
    const dual = PresetModel.captureLayout("Dual", [edpLive, hdmiLive], false);
    assert.strictEqual(PresetModel.resolvePreset(dual, [edpDisabled, hdmiLive], matchFn).exact, true);
    assert.strictEqual(PresetModel.layoutMatches(dual, [edpDisabled, hdmiLive], false, matchFn), false);
    const enableSteps = PresetModel.planApply(dual, [edpDisabled, hdmiLive], false, matchFn);
    assert.deepStrictEqual(enableSteps[0], { command: ["omarchy-hyprland-monitor-internal", "on"] });
    assert.deepStrictEqual(enableSteps[1], { barrier: true });

    console.log("  ✓ Test 8: clamshell disableInternal matching and apply planning passed");
}

// Test 9: lockProfile mode/vrr capture, renamePreset, duplicatePreset, setPresetFlags, buildThumbnailModel
{
    const gaming = PresetModel.captureLayout("Gaming", [edpLive, hdmiLive], false, {
        lockProfile: true,
        modesByName: { "eDP-1": "2560x1600@165", "HDMI-A-5": "1920x1080@165" },
        vrrByName: { "eDP-1": 3, "HDMI-A-5": 1 }
    });
    assert.strictEqual(gaming.lockProfile, true);
    assert.strictEqual(gaming.outputs[0].mode, "2560x1600@165");
    assert.strictEqual(gaming.outputs[0].vrr, 3);
    assert.strictEqual(gaming.outputs[0].width, 2560);
    assert.strictEqual(gaming.outputs[0].height, 1600);
    assert.strictEqual(gaming.outputs[1].vrr, 1);
    assert.strictEqual(PresetModel.describePreset(gaming), "2 displays · Extend · Locked Hz");

    // Rename & collision rejection
    let list = [gaming];
    list = PresetModel.duplicatePreset(list, "Gaming");
    assert.strictEqual(list.length, 2);
    assert.strictEqual(list[1].name, "Gaming Copy");
    assert.strictEqual(list[1].autoApply, false);

    // Second duplicate gets "Copy 2"
    list = PresetModel.duplicatePreset(list, "Gaming");
    assert.strictEqual(list.length, 3);
    assert.strictEqual(list[2].name, "Gaming Copy 2");

    // Rename succeeds
    list = PresetModel.renamePreset(list, "Gaming Copy", "FPS");
    assert.ok(PresetModel.findPresetByName(list, "FPS"));
    assert.strictEqual(PresetModel.findPresetByName(list, "Gaming Copy"), null);

    // Rename collision rejected
    const beforeCollision = list.map(p => p.name);
    list = PresetModel.renamePreset(list, "FPS", "gaming");
    assert.deepStrictEqual(list.map(p => p.name), beforeCollision);

    // setPresetFlags toggles disableInternal and clears mirror
    const mirrorPreset = PresetModel.captureLayout("Mir", [edpLive, hdmiLive], true);
    const flagged = PresetModel.setPresetFlags([mirrorPreset], "Mir", { disableInternal: true, lockProfile: true });
    assert.strictEqual(flagged[0].disableInternal, true);
    assert.strictEqual(flagged[0].mirror, false);
    assert.strictEqual(flagged[0].lockProfile, true);

    // buildThumbnailModel: extended, rotated, mirrored stack
    const rotatedExt = Object.assign({}, hdmiLive, { transform: 1 });
    const rotPreset = PresetModel.captureLayout("Portrait", [edpLive, rotatedExt], false);
    const rotThumb = PresetModel.buildThumbnailModel(rotPreset, [], matchFn);
    assert.strictEqual(rotThumb.rects.length, 2);
    assert.strictEqual(rotThumb.disabledBuiltIn, false);
    // Rotated 1920x1080 @ 1.25 -> 1536x864 swapped to 864x1536
    assert.strictEqual(rotThumb.rects[1].w, 864);
    assert.strictEqual(rotThumb.rects[1].h, 1536);

    const mirThumb = PresetModel.buildThumbnailModel(mirrorPreset, [], matchFn);
    assert.strictEqual(mirThumb.rects.length, 1);
    assert.deepStrictEqual(mirThumb.mirroredBy["eDP-1"], ["HDMI-A-5"]);

    const clampedThumb = PresetModel.buildThumbnailModel(
        PresetModel.captureLayout("Ext", [edpLive, hdmiLive], false, { disableInternal: true }),
        [],
        matchFn
    );
    assert.strictEqual(clampedThumb.disabledBuiltIn, true);
    assert.strictEqual(clampedThumb.rects.length, 1);

    console.log("  ✓ Test 9: lockProfile, rename, duplicate, flags, and thumbnail model passed");
}

console.log("==> All PresetModel tests passed successfully!");
