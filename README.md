# Battery Display Profiles

<p align="center">
  <img src="preview.png" alt="Battery Display Profiles Hero" width="840" />
</p>

<p align="center">
  <a href="https://github.com/Hazem-Ahmed-Salem/battery-display-profiles/releases"><img src="https://img.shields.io/badge/version-0.8.0-blue.svg?style=flat-square" alt="Version 0.8.0" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green.svg?style=flat-square" alt="MIT License" /></a>
  <a href="https://omarchy.org"><img src="https://img.shields.io/badge/Omarchy-4%20(Quattro)-8A2BE2.svg?style=flat-square" alt="Omarchy 4 Quattro" /></a>
  <a href="https://hyprland.org"><img src="https://img.shields.io/badge/Hyprland-Native%20Lua-00bcd4.svg?style=flat-square" alt="Hyprland" /></a>
</p>

A native **Omarchy 4** plugin and status bar widget that automatically manages display refresh rates, VRR, and brightness memory across power tiers, while adding full interactive display controls (text size, scaling, resolution, rotation, mirroring, layout presets, and keyboard navigation) right in your status bar:

- 󰚥 **AC Power (Plugged In)** ➔ `acMode` (+ optional `acVrr`)
- 󰂁 **Battery (Unplugged)** ➔ `batteryMode` (+ optional `batteryVrr`)
- 󰂃 **Low Battery (≤ Threshold)** ➔ optional `lowBatteryMode` (+ optional `lowBatteryVrr`) with 3% hysteresis

Features zero-touch display auto-detection, physical monitor identity matching across docks/ports, strict resolution preservation, zero-polling reactive power & battery tracking, optional brightness memory, interactive multi-monitor layout management with saved presets, and a keyboard-friendly status bar widget.

---

## Visual Overview

<div align="center">

| Display Tab (`eDP-1`) | Layout Tab (`eDP-1` + `HDMI-A-5`) |
| :---: | :---: |
| <img src="Preview/panel-primary-display.png" width="320" alt="Display Tab — Built-in Display (eDP-1)" /> | <img src="Preview/panel-layout-tab.png" width="320" alt="Layout Tab — Projection, Map, Screen Actions & Edge Crossing" /> |
| *Built-in display (`2560×1600 · 165 Hz · 192 ppi`) with live Brightness, Orientation (`0°`/`90°`/`180°`/`270°`), Text Size, Scale, Refresh Rate, 3-tier Power Profiles, and Remember brightness.* | *Projection cards, Second Screen Side picker, numbered drag-to-arrange map, Identify / Send window / Move WS actions, cursor edge crossing, and Presets.* |

<br/>

| External Monitor (`HDMI-A-5` · `VG252Q`) | Preferences Sub-View |
| :---: | :---: |
| <img src="Preview/panel-multimonitor-display.png" width="320" alt="External Monitor (HDMI-A-5 / VG252Q)" /> | <img src="Preview/panel-preferences.png" width="320" alt="Preferences Sub-View" /> |
| *External monitor (`1920×1080 · 165 Hz · 91 ppi`) with quick Resolution pills (`1080p` / `4K` + `All »`), full unrounded Hz spectrum, and independent power profiles.* | *Bar Hz badge, mouse shortcuts, OSD/Notification feedback, Fullscreen & Game Boost, Auto Night Light, edge crossing, vertical orientation rules, and portrait wallpapers.* |

</div>

<p align="center">
  <img src="Preview/projection-overlay.png" width="760" alt="Super+P Frosted Projection Overlay" /><br/>
  <em><b><code>Super+P</code> Projection Overlay:</b> Full-screen frosted-glass picker (<code>Extend</code>, <code>Mirror</code>, <code>Laptop only</code>, <code>Screen only</code>) with second-screen side arrows and keyboard navigation.</em>
</p>

<p align="center">
  <img src="Preview/identify-overlay.png" width="320" alt="Numbered Monitor Identify Overlay" /><br/>
  <em><b>Identify Overlay:</b> Flashes matching monitor numbers, connector names, model labels, and active <code>res @ Hz</code> on every screen.</em>
</p>

<p align="center">
  <img src="Preview/bar-icon.png" width="62" height="35" alt="Bar Widget Glyph with Hz Badge" valign="middle" />
  &nbsp;&nbsp;<b>Dynamic Bar Glyph & Optional Hz Badge</b>: Adapts automatically between single and stacked multi-monitor icons, with an optional live refresh rate badge next to it.
</p>

---

## Installation & Uninstallation

### Option 1: Using Omarchy Plugin Commands (Recommended)

#### Install
```bash
# Add and enable the plugin directly into the right bar section
omarchy plugin add https://github.com/Hazem-Ahmed-Salem/battery-display-profiles.git --enable --yes
```

If you prefer to specify the bar section manually:
```bash
omarchy plugin add https://github.com/Hazem-Ahmed-Salem/battery-display-profiles.git --yes
omarchy plugin enable hazem.battery.display right
```

#### Update
```bash
omarchy plugin update hazem.battery.display --yes
```

#### Uninstall
```bash
# Disable and remove the plugin completely
omarchy plugin disable hazem.battery.display
omarchy plugin remove hazem.battery.display --yes
```

---

### Option 2: Manual Installation & Uninstallation

#### Manual Install
```bash
# 1. Clone into your local Omarchy plugins directory
git clone https://github.com/Hazem-Ahmed-Salem/battery-display-profiles.git ~/.config/omarchy/plugins/battery-display-profiles

# 2. Rescan plugins to register the new plugin
omarchy-shell shell rescanPlugins

# 3. Enable the bar widget (left, center, or right)
omarchy plugin enable hazem.battery.display right
```

#### Manual Uninstall
```bash
# 1. Disable the plugin
omarchy plugin disable hazem.battery.display

# 2. Delete the plugin folder
rm -rf ~/.config/omarchy/plugins/hazem.battery.display

# 3. Rescan plugins to refresh shell registry
omarchy-shell shell rescanPlugins
```

---

## Key Features

### Power Profiles & Refresh Rate Automation
- **Zero-Touch Display Auto-Detection**: Automatically discovers internal laptop panels (`eDP`), HDMI, DisplayPort, and USB-C monitors at startup and hotplug, assigning sensible defaults out of the box (highest Hz on AC; lowest smooth Hz $\ge 59\,\text{Hz}$ on Battery to avoid 24/30 Hz cinema modes).
- **3-Tier Power Profiles & Low-Battery Eco Cap**: Tracks `UPower.onBattery` and `UPower.displayDevice.percentage` (with 3% hysteresis) across **Power**, **Battery**, and **Low Battery** ($\le$ threshold, default `30%`). Optional per-tier brightness cap (`30%`/`40%`/`50%`/`60%`) dims gently in `lowBattery` and restores on exit.
- **Per-Tier VRR (Adaptive Sync)**: Independently set Hyprland VRR (`0` Off, `1` On, `2` Fullscreen, `3` Games) for each power tier, or leave it `Unchanged`.
- **Fullscreen & Game Smart Boost**: Zero-polling boost via `Quickshell.Hyprland` (`Hyprland.onRawEvent`) raises refresh rate to max at the current resolution (plus configurable VRR, default `Games`) for fullscreen apps/games, pausing automatically in `lowBattery`.
- **Timed Manual Overrides & One-Click Promote**: Picking a Hz pill creates a temporary override with hold durations (`Until power`, `30m`, `1h`, `2h`), inline **Save as default** promote, and **Reset**.
- **Optional Brightness Memory & Auto Night Light**: Per-monitor brightness memory across AC ↔ Battery transitions via `omarchy-brightness-display` (`brightnessctl` / `ddcutil`, stored in `~/.local/state/hazem.battery.display/brightness.json`), plus optional Night Light auto-enable on `battery` or `lowBattery`.
- **Zero-Polling Inactive Monitor Auto-Dimming**: Event-driven QML dimming (`DimModel.js` + one-shot timer) dims unfocused secondary monitors after 2–30 minutes and restores instantly on focus, unplug, fullscreen boost, or disable.

### Display Controls & Overlays
- **Two-Tab Panel (`Display` / `Layout`)**: **Display** houses live brightness, Night Light temperature, orientation, text size, scale, resolution, refresh rate, and power profiles; **Layout** houses projection cards, drag-to-arrange monitor map, quick window/workspace actions, cursor edge crossing, and presets.
- **Live Brightness (+ Linked Mode) & Night Light Temp**: Interactive 1–100% brightness slider with multi-monitor linked mode, plus a `2500K–6000K` `hyprsunset` temperature slider under Night Light.
- **First-Class Orientation / Rotation (`0°` / `90°` / `180°` / `270°`)**: Visual 4-pill monitor diagram in the **Display** tab (single-monitor and multi-monitor) backed by `omarchy-hyprland-monitor-rotate`.
- **`Super+P` Frosted Projection Overlay**: Full-screen frosted-glass (`ScreencopyView` + blur) layout picker (`Extend`, `Mirror`, `Laptop only`, `Screen only` + side picker) with keyboard cycling, 10 s idle auto-close, and headless `project` IPC.
- **Numbered Monitor Identify Overlays**: Flashes matching numbers (`1`, `2`, …), connector names, model labels, and active `res @ Hz` on every screen (with optional auto-identify on panel open).
- **Safe Resolution Switching & Text/Scale Controls**: Grouped resolutions with aspect ratios (`16:9`, `16:10`, `4:3`, `21:9`), exact unrounded Hz pills, global text size slider (`9px`–`20px`), and clean fractional scale presets (`1x`–`4x`).
- **Dynamic Bar Icon & Unified Keyboard Navigation**: Optional live Hz badge, status signifiers (dimmed when paused, urgent tint in `lowBattery`, dot during override/boost/preset lock), mouse shortcuts, and full `j`/`k`/`Enter`/`Esc` keyboard navigation across every view.

### Multi-Monitor Layout & Vertical Screens
- **Interactive Layout Map & Quick Actions**: Drag-to-arrange monitor map with edge snapping, **Mirror / Extend** toggle, right-click rotation menu, and one-click **Send window** / **Move WS** actions.
- **Saved Layout Presets**: Kanshi-style presets with mini preview thumbnails, inline rename/copy/delete, auto-apply on dock hotplug, **External only** (clamshell) mode, and optional **Lock Hz & VRR**.
- **Cursor Edge Crossing**: Optional opt-in `edges.lua` toggle lets the cursor cross overhanging borders between differently sized monitors (pauses in fullscreen; never edits `monitors.lua`).
- **Vertical Monitor Extras**: Portrait-aware resolution handling, optional vertical wallpapers (`~/.config/omarchy/backgrounds/<theme>/vertical/` via `inotifywait`), and managed vertical workspace/tablet orientation rules written atomically under `~/.local/state/omarchy/toggles/hypr/`.

### Safety, Reliability & Integration
- **Physical EDID Identity Matching**: Matches monitors by `make`, `model`, and `serial` across docks/ports (`DP-3` ➔ `DP-5`) with weak-serial fallback and connector `name` only as a tie-breaker for identical twins.
- **15-Second Safety Revert & Self-Healing**: New resolutions automatically revert after 15 s unless confirmed; profiles are validated against hardware modes and synced to the active resolution.
- **Strict Hyprland Isolation**: Dynamic mode switches use `hyprctl eval 'hl.monitor({ output = "...", mode = "..." })'` targeting only `output`, `mode`, and optional `vrr`—never clobbering scale, transforms, positions, or workspaces.
- **Zero-Polling & Immediate Reactivity**: Driven purely by `Quickshell.Services.UPower`, `Quickshell.screens`, `Quickshell.Hyprland`, and `shell.json` file watchers; disconnected monitors are preserved safely in config.
- **Headless IPC, Diagnostics & Completions**: `Service.qml` (`keepLoaded: true`) owns the single `hazem.battery.display` IPC target (`state`, `diagnose`/`doctor`, `exportConfig`, `cycleHz`, `boostHz`, `project`, `applyPreset`, etc.) with Bash and Zsh completions.

---

## Architecture

```text
  ┌────────────────────────────────┐       ┌────────────────────────────────┐
  │   Quickshell.Services.UPower   │       │       Quickshell.screens       │
  │     (Power State Changes)      │       │     (Monitor Plug/Unplug)      │
  └───────────────┬────────────────┘       └───────────────┬────────────────┘
                  │                                        │
                  ▼                                        ▼
  ┌─────────────────────────────────────────────────────────────────────────┐
  │                               Service.qml                               │
  │  - Reconciles live screens against configured profiles                  │
  │  - Auto-assigns default AC & Battery modes matching current resolution │
  │  - Manages sequential per-monitor application queue                     │
  │  - In-memory applied state tracking & cache invalidation                │
  └───────────────────────────────────┬─────────────────────────────────────┘
                                      │
                                      ▼
  ┌─────────────────────────────────────────────────────────────────────────┐
  │                          DisplayController.qml                          │
  │  - Mode normalization with numeric tolerance (~0.1 Hz)                  │
  │  - Resolution-preserving mode filtering (modesForCurrentResolution)     │
  │  - Safe Lua mode dispatch: hyprctl eval 'hl.monitor(...)'               │
  │  - Post-switch hardware verification: hyprctl monitors -j              │
  └───────────────────────────────────┬─────────────────────────────────────┘
                                      │
                                      ▼
                         ┌─────────────────────────┐
                         │   Hyprland Compositor   │
                         └─────────────────────────┘
```

### Component Breakdown

| Component | Responsibility |
| :--- | :--- |
| **`Service.qml`** | Background headless service (`keepLoaded: true`). Owns the single `ShellIpc` target (`hazem.battery.display`), power tiers, identity matching, timed overrides, fullscreen/game boost (`Hyprland.onRawEvent`), Eco Battery brightness cap, Night Light auto-tier hook, preset Hz/VRR lock, diagnostics, and safe CLI persistence. |
| **`DisplayController.qml`** | Hyprland interface. Queries `hyprctl monitors all -j` (filtering active outputs for `monitors` while keeping disabled built-ins in `allMonitors` for clamshell presets), normalizes refresh rates with numeric tolerance (~0.1 Hz), filters modes matching active resolution, validates and applies mode + VRR via Lua, and verifies switches. |
| **`BrightnessController.qml`** | Sequential brightness queue wrapping `omarchy-brightness-display` for built-in backlight and external DDC/CI monitors, with one-shot retry for transient DDC/CI errors. |
| **`PresetController.qml`** | Sequential runner for multi-monitor layout presets using Omarchy's monitor CLIs (including `omarchy-hyprland-monitor-internal` for clamshell presets) with discovery barriers and loop guards. |
| **`LayoutActionController.qml`** | Sequential runner for Omarchy monitor CLI actions (scale, mirror, rotate, layout) and the global text-size slider (`omarchy-display-text-size`). |
| **`DisplayModel.js`** | Pure display metadata, clean fractional scaling, resolution pill grouping, pixel density (`ppi`), mode formatting, and layout geometry helpers shared with unit tests. |
| **`ProfileModel.js`** | Pure identity matching, power tier hysteresis, 4-level `effectiveTarget` precedence, timed override expiry, fullscreen/game client detection, Eco Battery cap, diagnostics builder, feedback formatting, and Lua builder logic shared with unit tests. |
| **`PresetModel.js`** | Pure kanshi-style preset sanitization, exact-set identity matching, clamshell & `lockProfile` apply planning, thumbnail geometry builder, rename/duplicate helpers, and auto-apply conflict resolution shared with unit tests. |
| **`NavigationModel.js`** | Pure keyboard cursor section ordering, bounds clamping, and directional transitions across all views shared with unit tests. |
| **`BarWidget.qml`** | Interactive Omarchy Quattro panel widget. Status-signifier bar icon, Hz badge, mouse shortcuts, display header/specs, text size slider, scale selector, quick overrides with hold duration & promote, Night Light quick toggle, 3-tier profile pills, and unified keyboard navigation forwarding IPC panel commands via `panelRequested`. |
| **`LayoutMap.qml`** / **`RotateMenu.qml`** | Interactive multi-monitor arrangement map (also supports compact read-only thumbnail mode for preset cards) with drag-to-snap positioning, click selection, and right-click rotation context menu (`0°`/`90°`/`180°`/`270°`). |
| **`ResolutionView.qml`** | Dedicated sub-view listing all available resolutions grouped with aspect ratios and supported refresh rates. |
| **`EditModeView.qml`** | Sub-view for editing a tier's target mode, optional VRR setting (`0`–`3` or Unchanged), low-battery threshold presets, and Eco Battery brightness cap. |
| **`AddMonitorView.qml`** | Sub-view listing unconfigured discovered displays so they can be added to profiles. |
| **`PresetsView.qml`** | Sub-view with mini `LayoutMap` preview thumbnails, inline rename/copy/delete, auto-apply toggle, and **External only** / **Lock Hz & VRR** save options. |
| **`PreferencesView.qml`** | Sub-view for bar Hz badge, mouse shortcuts, power-switch feedback (`Off` / `OSD` / `Notification`), **Fullscreen & Game Boost** (`Off` / `Games` / `All Fullscreen`, VRR mode, battery toggle), and **Auto Night Light** (`Off` / `Battery` / `Low Bat`). |
| **`completions/`** | Bash (`omarchy-battery-display.bash`) and Zsh (`_omarchy-battery-display`) completions for `omarchy-shell hazem.battery.display`. |
| **`manifest.json`** | Plugin manifest declaring kinds (`service`, `bar-widget`), schema, defaults, and entry points. |

---

## Configuration

Settings are saved in `~/.config/omarchy/shell.json` under your bar configuration:

```json
{
  "id": "hazem.battery.display",
  "lowBatteryThreshold": 30,
  "monitors": [
    {
      "id": "BOE 0x0B38 0x00000003",
      "name": "eDP-1",
      "make": "BOE",
      "model": "0x0B38",
      "serial": "0x00000003",
      "enabled": true,
      "acMode": "2560x1600@165",
      "batteryMode": "2560x1600@60",
      "lowBatteryMode": "2560x1600@60",
      "acVrr": 2,
      "batteryVrr": 0,
      "lowBatteryVrr": null,
      "brightnessMemory": true,
      "lowBatteryBrightnessCap": 40
    },
    {
      "id": "Acer Technologies VG252Q TH6EE0078556",
      "name": "HDMI-A-5",
      "make": "Acer Technologies",
      "model": "VG252Q",
      "serial": "TH6EE0078556",
      "enabled": true,
      "acMode": "1920x1080@165",
      "batteryMode": "1920x1080@60",
      "lowBatteryMode": "",
      "acVrr": null,
      "batteryVrr": null,
      "lowBatteryVrr": null,
      "brightnessMemory": false
    }
  ],
  "monitor": "eDP-1",
  "acMode": "2560x1600@165",
  "batteryMode": "2560x1600@60"
}
```

### Monitor Schema

| Property | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `id` | `string` | *(auto-assigned)* | Stable physical display key (`make model serial`, deduped if twins share a weak serial). |
| `name` | `string` | *(auto-detected)* | Last-seen connector identifier (e.g. `eDP-1`, `DP-5`, `HDMI-A-5`). |
| `make` / `model` / `serial` | `string` | *(from EDID)* | Hardware identity fields from `hyprctl monitors -j`. |
| `enabled` | `boolean` | `true` | When `false`, automatic switching is suspended for this monitor. |
| `acMode` | `string` | *(highest Hz)* | Target mode when connected to AC power. |
| `batteryMode` | `string` | *(lowest Hz)* | Target mode when running on battery power. |
| `lowBatteryMode` | `string` | `""` | Optional target mode at or below `lowBatteryThreshold`. Empty falls back to `batteryMode`. |
| `acVrr` / `batteryVrr` / `lowBatteryVrr` | `integer \| null` | `null` | Optional Hyprland VRR (`0` Off, `1` On, `2` Fullscreen, `3` Games, `null` Unchanged). |
| `brightnessMemory` | `boolean` | `false` | Remember and restore display brightness per power source (`~/.local/state/hazem.battery.display/brightness.json`). |
| `lowBatteryBrightnessCap` | `integer` | `0` | Optional Eco Battery cap (`0` = off, `10`–`100`%) applied when entering `lowBattery` and restored on exit. |

### Top-Level Preferences Schema

| Property | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `lowBatteryThreshold` | `integer` | `30` | Battery percentage triggering `lowBattery` tier (with 3% hysteresis). |
| `showHzBadge` | `boolean` | `false` | Show live refresh rate next to the bar icon. |
| `barShortcuts` | `boolean` | `true` | Enable right-click AC/Battery toggle and scroll-wheel Hz stepping on the bar icon. |
| `switchFeedback` | `string` | `"off"` | Automatic power-switch feedback: `"off"`, `"osd"`, or `"notification"`. |
| `fullscreenBoost` | `string` | `"off"` | Event-driven boost mode via Hyprland IPC: `"off"`, `"games"`, or `"all"`. |
| `fullscreenBoostVrr` | `integer \| null` | `3` | VRR mode applied during Fullscreen/Game Boost (`0`–`3` or `null` Unchanged). |
| `fullscreenBoostOnBattery` | `boolean` | `true` | Allow Fullscreen/Game Boost on battery (always paused in `lowBattery`). |
| `cursorEdgeCrossing` | `boolean` | `false` | Let the cursor cross overhanging borders between differently sized monitors (`edges.lua`). |
| `verticalOrientationRules` | `boolean` | `true` | Apply managed vertical workspace split rules and bound tablet/touch transforms. |
| `verticalWallpaper` | `boolean` | `false` | Render portrait wallpapers from `~/.config/omarchy/backgrounds/<theme>/vertical/` on vertical screens. |
| `autoIdentifyOnOpen` | `boolean` | `false` | Briefly flash numbered Identify overlays when opening the panel with 2+ screens. |
| `inactiveDimEnabled` | `boolean` | `false` | Event-driven dimming of unfocused secondary monitors (pauses during fullscreen boost). |
| `inactiveDimMinutes` | `integer` | `10` | Idle minutes before dimming an unfocused monitor (`1`–`240`). |
| `inactiveDimLevel` | `integer` | `25` | Target brightness percent for dimmed monitors (`5`–`90`). |
| `nightlightAuto` | `string` | `"off"` | Auto-enable Omarchy Night Light on tier: `"off"`, `"battery"`, or `"lowBattery"`. |

> [!NOTE]
> `monitor`, `acMode`, and `batteryMode` root properties are automatically mirrored from the primary monitor for backwards compatibility with legacy single-monitor readers.

---

## Bar Widget Guide

Click the display icon in the bar to open the popup surface:

1. **Display Header & Switcher**: Shows the active display's title, resolution, refresh rate, and pixel density (`ppi`). Use the monitor icons on the right to switch between displays.
2. **Text Size & Scale**: Adjust Omarchy's global UI text size (`9px`–`20px`) or pick a per-monitor scale preset (`1x`–`4x`).
3. **Resolution & Refresh Rate**: Switch between common resolutions with quick pills (or click `All »` for every mode with aspect ratios), and click any Hz pill to apply a temporary manual override at the current resolution.
4. **Power Profiles & Brightness Memory**: Toggle automatic switching for the display, edit the `Power`, `Battery`, or `≤30%` low-battery tier (mode, VRR, threshold), remove obsolete entries, or toggle **Remember brightness**.
5. **Interactive Layout Map**: Drag connected displays to rearrange them with edge snapping, toggle **Mirror / Extend**, or right-click a display to rotate it (`0°`, `90°`, `180°`, `270°`).
6. **Presets & Preferences**: Open **Manage** under Presets to preview thumbnails, save/apply/auto-apply, rename, copy, delete, or save **External only** / **Lock Hz & VRR** presets. Open **Preferences** to configure the Hz badge, bar mouse shortcuts, switch feedback style, **Fullscreen & Game Boost**, and **Auto Night Light**.
7. **Keyboard Navigation**: Move through controls with `j`/`k` (or arrows), activate with `Enter`, and return from sub-views with `Esc`. In Presets, use `a` to toggle Auto, `r` to rename, `c` to copy, `d` to delete, and `n` to focus the name input.

---

## Layout Presets

Save named multi-monitor arrangements (`Desk`, `Travel`, `Presentation`) from the **Presets** section in the panel or via IPC.

- **Mini preview thumbnails & management:** Each preset card renders a compact read-only `LayoutMap` preview showing relative positions, portrait/landscape rotation, mirror stacking, and clamshell badge, alongside inline **Rename** (`r`), **Copy** (`c`), and **Delete** (`d`) actions.
- **What presets capture:** Position, scale, rotation (`0°`/`90°`/`180°`/`270°`), output dimensions (for offline thumbnails), and mirror/extend state per exact set of physical monitors (matched by EDID `make`, `model`, `serial` with connector name as tie-breaker).
- **Clamshell ("External only") & Lock Hz / VRR:** Optionally disable the built-in laptop panel via `omarchy-hyprland-monitor-internal` when docked (and automatically re-enable it when switching back to a dual-display preset), or pin each output's current refresh rate and VRR without overwriting your normal AC/Battery defaults.
- **Cooperation with Omarchy:** Presets apply through `omarchy-hyprland-monitor-internal`, `omarchy-hyprland-monitor-internal-mirror`, `omarchy-hyprland-monitor-scaling`, `omarchy-hyprland-monitor-rotate`, and `omarchy-hyprland-monitor-layout`, keeping Omarchy's per-monitor settings (`~/.local/state/omarchy/monitors/settings`) in sync.
- **Auto-apply:** Mark one preset per monitor combination as **Auto**. On hotplug topology changes, the service waits ~1.5 s (one-shot settle timer so docks finish enumerating) and applies the matching preset if the current layout differs.

## Bar Shortcuts, Hz Badge & Feedback

Configure these under **Preferences** in the panel (or via `omarchy bar set`):

- **Show refresh rate badge (`showHzBadge`, default `false`):** Displays the active Hz (e.g. `165`) next to the bar icon on that screen. Updates on power switches, hotplug events, panel opens, and plugin-initiated rate changes (external tool changes appear on the next event).
- **Bar icon status signifiers:** Dims when auto-switch is paused, tints urgent in the `lowBattery` tier, and displays a compact top-right status dot while any manual override, fullscreen boost, or preset lock is active.
- **Bar mouse shortcuts (`barShortcuts`, default `true`):**
  - **Left-click:** open/close panel
  - **Right-click:** toggle AC ↔ Battery refresh rate (creates a temporary override; right-click again to return to Auto)
  - **Scroll wheel:** step to next higher/lower refresh rate at the current resolution
- **Power-switch feedback (`switchFeedback`, default `"off"`):**
  - `"off"`: silent
  - `"osd"`: brief `omarchy-osd` banner (e.g. `165 Hz · AC`)
  - `"notification"`: transient `omarchy-notification-send` on automatic power switches
  - Manual shortcuts and IPC actions show a brief OSD whenever feedback is not `"off"`.
- **Fullscreen & Game Smart Boost (`fullscreenBoost`, default `"off"`):** Event-driven via Hyprland's IPC socket (`Quickshell.Hyprland`, zero polling). Optionally boosts to the highest refresh rate at the current resolution (and configurable VRR mode, default `Games`) for fullscreen apps or games, pausing automatically in `lowBattery`.
- **Timed temporary overrides & one-click promote:** Override banner offers `Until power`, `30m`, `1h`, and `2h` hold durations plus a one-click **Save as default** button to promote a quick tweak into the active power tier profile.
- **Eco Battery brightness cap:** Per-monitor brightness cap (`Off`, `30%`, `40%`, `50%`, `60%`) inside **EditModeView → Low Battery** that gently caps brightness when entering `lowBattery` and restores it on exit via `omarchy-brightness-display`.
- **Night Light hook (`nightlightAuto`, default `"off"`):** Quick Night Light toggle in the main panel (synced with Omarchy's `nightlight` service) plus optional auto-enable on `battery` or `lowBattery`.
- **Enhanced layout presets:** Mini read-only `LayoutMap` preview thumbnails, inline **Rename** (`r`) / **Copy** (`c`), optional **External only** (clamshell) toggle via `omarchy-hyprland-monitor-internal`, and **Lock Hz / VRR** pinning without overwriting AC/Battery defaults.

## IPC & Hyprland Keybindings

The background service (`Service.qml`, `keepLoaded: true`) owns the single `hazem.battery.display` IPC target so all non-UI commands continue working headlessly even if the bar widget is removed:

| Command | Arguments | Description |
| :--- | :--- | :--- |
| `open` / `close` / `toggle` / `show` / `hide` | — | Open, close, or toggle the popup panel (when bar widget is mounted) |
| `state` | — | JSON snapshot of power tier, monitors, Hz, overrides, boost, active preset, and preferences |
| `diagnose` / `doctor` | — | JSON diagnostics (EDID identity quality, weak serial detection, VRR capability, brightness backend & lockout) |
| `exportConfig` | — | Clean JSON export of current plugin configuration |
| `cycleHz` | `<target>` | Cycle to the next refresh rate (wraps around) |
| `stepHz` | `<target> <delta>` | Step refresh rate up/down (clamped, no wrap) |
| `toggleHz` | `<target>` | Toggle AC ↔ Battery rate (or clear override) |
| `resetHz` | `<target>` | Clear manual override and return to Auto |
| `boostHz` | `<target> <minutes>` | Temporarily boost monitor to max Hz for N minutes |
| `applyProfile` | `<ac\|battery\|lowBattery\|auto>` | Override all enabled monitors to a tier, or reset to Auto |
| `toggleMirror` | — | Toggle internal display mirroring |
| `toggleNightlight` | — | Toggle Omarchy Night Light |
| `setNightlightTemp` | `<kelvin>` | Set Night Light color temperature (`2500`–`6000` K) |
| `identify` | — | Flash numbered monitor identification overlays on all screens |
| `project` | — | Open or cycle the frosted `Super+P` projection overlay |
| `projectCommit` | — | Apply the highlighted projection overlay layout |
| `projectMode` | `<mode> <side>` | Apply `extend`/`mirror`/`internal`/`external` (`left`/`right`/`up`/`down`) |
| `rotate` | `<target> <degrees>` | Rotate monitor (`0`, `90`, `180`, `270`) via Omarchy CLI |
| `sendWindow` | `<target>` | Send the active window to `<target>` monitor |
| `sendWorkspace` | `<target>` | Move the current workspace to `<target>` monitor |
| `setBrightness` | `<target> <percent>` | Set monitor brightness (`1`–`100`%) via `omarchy-brightness-display` |
| `setEdgesCrossing` | `<true\|false>` | Enable or disable cursor edge crossing toggle |
| `applyPreset` | `<name>` | Apply a saved layout preset (if connected monitors match) |
| `savePreset` | `<name>` | Save or overwrite a preset from the current layout |
| `renamePreset` | `<oldName> <newName>` | Rename a saved preset |
| `duplicatePreset` | `<name>` | Duplicate a saved preset |
| `deletePreset` | `<name>` | Delete a saved preset |
| `unlockPreset` | — | Clear active preset Hz/VRR lock |
| `listPresets` | — | JSON list of saved presets |

Shell completions are included under [`completions/`](completions/) for both Bash (`omarchy-battery-display.bash`) and Zsh (`_omarchy-battery-display`).

`<target>` accepts `focused`, `all`, a connector name (e.g. `eDP-1`), or a configured entry ID.

Example bindings for `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + R", "Cycle refresh rate", "omarchy-shell hazem.battery.display cycleHz focused")
o.bind("SUPER + ALT + B", "Toggle AC/Battery Hz", "omarchy-shell hazem.battery.display toggleHz focused")
o.bind("SUPER + ALT + M", "Toggle mirror", "omarchy-shell hazem.battery.display toggleMirror")
o.bind("SUPER + ALT + D", "Desk layout", "omarchy-shell hazem.battery.display applyPreset Desk")
hl.unbind("SUPER + P") -- optional: replace Pseudo window with Project overlay
o.bind("SUPER + P", "Project display", "omarchy-shell hazem.battery.display project")
```

## Validation & Tests

Run `bash tests/validate.sh` to verify manifest schema, `omarchy plugin validate`, `qmllint`, and all three Node.js unit test suites:
- `tests/test_mode_logic.js` — display mode, identity, power tier, precedence, fullscreen/game boost, Eco Battery, and diagnostics logic
- `tests/test_preset_model.js` — preset matching, clamshell planning, lockProfile, thumbnails, rename, and duplicate logic
- `tests/test_navigation_model.js` — keyboard cursor ordering, clamping, and directional transitions across all views

---

## Requirements

- **Omarchy 4 (Quattro)**
- **Arch Linux**
- **Hyprland**
- **Quickshell**
- **UPower**

---

## License

[MIT License](LICENSE) © Hazem Ahmed Salem