# Battery Display Profiles

<p align="center">
  <img src="preview.png" alt="Battery Display Profiles Hero" width="460" />
</p>

<p align="center">
  <a href="https://github.com/Hazem-Ahmed-Salem/battery-display-profiles/releases"><img src="https://img.shields.io/badge/version-0.7.0-blue.svg?style=flat-square" alt="Version 0.7.0" /></a>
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

| Internal Laptop Display (`eDP-1`) | External High-Refresh Monitor (`HDMI-A-5`) |
| :---: | :---: |
| <img src="Preview/panel-primary-display.png" width="360" alt="Primary Laptop Display (eDP-1)" /> | <img src="Preview/panel-multimonitor-display.png" width="360" alt="External Monitor (HDMI-A-5)" /> |
| *Built-in display (`2560×1600 · 165 Hz · 192 ppi`) with Text Size, Scale, Refresh Rate, 3-tier Power Profiles, Remember brightness, interactive Layout map, Presets, and Preferences.* | *External monitor (`1920×1080 · 165 Hz · 91 ppi`) with quick Resolution pills (`1080p` / `4K` + `All »`), full unrounded Hz spectrum, and independent power profiles.* |

</div>

<p align="center">
  <img src="Preview/bar-icon.png" width="56" height="30" alt="Bar Widget Glyph with Hz Badge" valign="middle" />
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

- **Zero-Touch Display Auto-Detection**: Automatically discovers any connected monitor (internal laptop eDP, HDMI, DisplayPort, USB-C) at startup and during hotplug events. Default AC and Battery modes are configured out of the box with zero manual setup.
- **Safe Resolution Switching & Aspect Ratio Detection**: Change display resolutions on the fly directly from the status bar popup. All available hardware resolutions are grouped, tagged with aspect ratios (`16:9`, `16:10`, `4:3`, `21:9`), and sorted cleanly.
- **15-Second Safety Revert Timer**: When applying a new resolution, an automated 15-second countdown timer protects against black screens, cable signal drops, or unsupported timings, safely restoring the previous working mode unless explicitly confirmed ("Keep Changes").
- **Resolution-Synchronized Power Profiles**: Changing a display's resolution automatically adapts both AC (highest available Hz) and Battery (smooth power-saving Hz $\ge 59\,\text{Hz}$) profiles to that resolution.
- **Rotated & Portrait Display Support**: Seamlessly accommodates transformed displays (90° / 270°) by evaluating physical dimensions against transformed viewports.
- **Smart Refresh Rate Selection**:
  - **AC Default**: Highest available refresh rate for the active resolution.
  - **Battery Default**: Lowest smooth refresh rate ($\ge 59\,\text{Hz}$), intelligently avoiding unusable 24/30 Hz cinema/TV modes on external displays.
- **User Preference Retention**: Custom refresh rate selections configured via the Bar Widget are persisted to disk and preserved across reboots and shell restarts.
- **Multi-Layered Self-Healing**:
  - Validates modes against hardware capabilities before executing any compositor call.
  - If a saved profile is invalid, missing, or references an outdated resolution, it safely falls back to a verified auto-detected default without crashing or blanking the screen.
- **Monitor Identity Matching (Serial / EDID)**: Matches displays by physical `make`, `model`, and `serial` so profiles follow your external monitor across USB-C docks and hub ports (`DP-3` ➔ `DP-5`). Placeholder/weak EDID serials fall back safely to unique `make` + `model` matching, with connector `name` reserved purely as a tie-breaker for identical twin panels.
- **Per-Tier VRR (Adaptive Sync)**: Optionally configure Hyprland VRR (`0` Off, `1` On, `2` Fullscreen, `3` Games) independently for Power, Battery, and Low Battery tiers, or leave it `Unchanged` so your compositor defaults stay intact.
- **Low-Battery Tier**: Event-driven tracking via `UPower.displayDevice.percentage` (with 3% hysteresis to prevent threshold flapping) optionally steps down to a lower refresh rate or VRR setting below a configurable threshold (default `30%`).
- **Optional Brightness Memory**: Per-monitor toggle that remembers and restores the last display brightness across AC ↔ Battery transitions using `omarchy-brightness-display` (`brightnessctl` for built-in panels, `ddcutil` for external DDC/CI monitors — note that external DDC control requires `i2c` permissions). Stored in `~/.local/state/hazem.battery.display/brightness.json`.
- **Temporary Manual Override**: Clicking a quick refresh rate pill while auto-switch is active sets a runtime-only manual override ("hold until next power change") with an inline reset button, so hotplug events or unrelated config reloads won't snap your display back.
- **Strict Multi-Monitor Isolation**: Uses Hyprland's Lua runtime evaluation (`hyprctl eval 'hl.monitor({ output = "...", mode = "..." })'`) targeting only `output`, `mode`, and (when configured) `vrr`. Never resets window layout, scaling, positions, transforms, or workspace bindings.
- **Zero-Polling & Fully Event-Driven**:
  - Power state and battery level are tracked via instantaneous signals from `Quickshell.Services.UPower` (`onBattery` and `displayDevice.percentage`).
  - Monitor hotplugging is tracked via reactive `Quickshell.screens` signals.
  - Zero timer loops, zero `while true` sleep scripts, and zero daemon overhead.
- **Immediate Reaction**: Watches `~/.config/omarchy/shell.json` via live file watchers. Modifying a profile in the UI immediately applies to the active power state.
- **Native Quattro Bar Widget & Display Controls**:
  - **Display Header & Switcher**: Shows display title, active resolution, refresh rate, and calculated pixel density (`ppi`), with icon buttons to switch between connected/configured displays.
  - **Text Size & Scaling**: Global Omarchy text size slider (`9px`–`20px`) and per-monitor scale presets (`1x`–`4x`, snapped to clean Hyprland fractional values via `omarchy-hyprland-monitor-scaling`).
  - **Interactive Resolution & Refresh Rate Pills**: Quick resolution pills (e.g. `1080p`, `4K`) plus `All »` for the full resolution list with aspect ratios, and exact unrounded Hz pills for instantaneous manual overrides.
  - **3-Tier Power Profiles & Brightness Memory**: Compact `Power`, `Battery`, and `≤30%` low-battery profile pills with per-tier VRR, inline summary, enable/disable toggle, and a dedicated **Remember brightness** toggle.
  - **Interactive Layout Map & Rotation**: Visual drag-to-arrange monitor map with edge snapping, **Mirror / Extend** toggle, and right-click rotation menu (`0°`/`90°`/`180°`/`270°`) powered by Omarchy's monitor CLIs.
  - **Unified Keyboard Navigation**: Shared keyboard and mouse cursor focus across the main panel and every sub-view (`j`/`k` move, `Enter` apply, `Esc` back).
  - **Disconnected Monitor Safety**: Disconnected displays are preserved in settings and skipped cleanly.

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
| **`Service.qml`** | Background headless service. Manages power tiers, identity matching, manual overrides, brightness memory orchestration, per-monitor queue execution, and safe CLI persistence. |
| **`DisplayController.qml`** | Hyprland interface. Queries monitors, normalizes refresh rates with floating-point tolerance, filters modes strictly matching active resolution, validates modes, applies mode + VRR via Lua, and verifies mode switches. |
| **`BrightnessController.qml`** | Sequential brightness queue wrapping `omarchy-brightness-display` for built-in backlight and external DDC/CI monitors. |
| **`PresetController.qml`** | Sequential runner for multi-monitor layout presets using Omarchy's monitor CLIs with discovery barriers and verification. |
| **`DisplayModel.js`** | Pure display metadata, clean fractional scaling, resolution pill grouping, pixel density (`ppi`), mode formatting, and layout geometry helpers shared with unit tests. |
| **`ProfileModel.js`** | Pure identity matching, power tier hysteresis, target/override resolution, rate stepping/cycling, feedback formatting, and Lua builder logic shared with unit tests. |
| **`PresetModel.js`** | Pure kanshi-style preset sanitization, exact-set identity matching, apply planning, and auto-apply conflict resolution shared with unit tests. |
| **`BarWidget.qml`** | Interactive Omarchy Quattro panel widget. Hz badge, mouse shortcuts, `ShellIpc` target (`hazem.battery.display`), display header/specs, text size slider, scale selector, quick overrides, 3-tier profile pills, and unified keyboard navigation. |
| **`LayoutMap.qml`** / **`RotateMenu.qml`** | Interactive multi-monitor arrangement map with drag-to-snap positioning, click selection, and right-click rotation context menu (`0°`/`90°`/`180°`/`270°`). |
| **`ResolutionView.qml`** | Dedicated sub-view listing all available resolutions grouped with aspect ratios and supported refresh rates. |
| **`EditModeView.qml`** | Sub-view for editing a tier's target mode, optional VRR setting (`0`–`3` or Unchanged), and low-battery threshold presets. |
| **`AddMonitorView.qml`** | Sub-view listing unconfigured discovered displays so they can be added to profiles. |
| **`PresetsView.qml`** | Sub-view for saving, applying, auto-apply toggling, and deleting multi-monitor layout presets. |
| **`PreferencesView.qml`** | Sub-view for toggling the bar Hz badge, mouse shortcuts, and power-switch feedback style (`Off` / `OSD` / `Notification`). |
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
      "brightnessMemory": true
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
6. **Presets & Preferences**: Open **Manage** under Presets to save, apply, or auto-apply named layouts, and open **Preferences** to configure the Hz badge, bar mouse shortcuts, and switch feedback style.
7. **Keyboard Navigation**: Move through controls with `j`/`k` (or arrows), activate with `Enter`, and return from sub-views with `Esc`. In Presets, use `a` to toggle Auto, `d` to delete, and `n` to focus the name input.

---

## Layout Presets

Save named multi-monitor arrangements (`Desk`, `Travel`, `Presentation`) from the **Presets** section in the panel or via IPC.

- **What presets capture:** position, scale, rotation (`0°`/`90°`/`180°`/`270°`), and mirror/extend state per exact set of physical monitors (matched by EDID `make`, `model`, `serial` with connector name as tie-breaker). Refresh rate and resolution remain owned by AC/Battery power profiles.
- **Cooperation with Omarchy:** Presets apply through `omarchy-hyprland-monitor-internal-mirror`, `omarchy-hyprland-monitor-scaling`, `omarchy-hyprland-monitor-rotate`, and `omarchy-hyprland-monitor-layout`, so Omarchy's per-monitor memory (`~/.local/state/omarchy/monitors/settings`) stays in sync automatically.
- **Auto-apply:** Mark one preset per monitor combination as **Auto**. On hotplug topology changes, the service waits ~1.5 s (one-shot settle timer so docks finish enumerating) and applies the matching preset if the current layout differs.

## Bar Shortcuts, Hz Badge & Feedback

Configure these under **Preferences** in the panel (or via `omarchy bar set`):

- **Show refresh rate badge (`showHzBadge`, default `false`):** Displays the active Hz (e.g. `165`) next to the bar icon on that screen. Updates on power switches, hotplug events, panel opens, and plugin-initiated rate changes (external tool changes appear on the next event).
- **Bar mouse shortcuts (`barShortcuts`, default `true`):**
  - **Left-click:** open/close panel
  - **Right-click:** toggle AC ↔ Battery refresh rate (creates a temporary override; right-click again to return to Auto)
  - **Scroll wheel:** step to next higher/lower refresh rate at the current resolution
- **Power-switch feedback (`switchFeedback`, default `"off"`):**
  - `"off"`: silent
  - `"osd"`: brief `omarchy-osd` banner (e.g. `eDP-1 · 60 Hz (Battery)`)
  - `"notification"`: transient `omarchy-notification-send` on automatic power switches
  - Manual shortcuts and IPC actions show a brief OSD whenever feedback is not `"off"`.

## IPC & Hyprland Keybindings

The bar widget owns the `hazem.battery.display` IPC target (available while the widget is on the bar):

| Command | Arguments | Description |
| :--- | :--- | :--- |
| `open` / `close` / `toggle` / `show` / `hide` | — | Open, close, or toggle the popup panel |
| `state` | — | JSON snapshot of power tier, monitors, Hz, overrides, active preset, and preferences |
| `cycleHz` | `<target>` | Cycle to the next refresh rate (wraps around) |
| `stepHz` | `<target> <delta>` | Step refresh rate up/down (clamped, no wrap) |
| `toggleHz` | `<target>` | Toggle AC ↔ Battery rate (or clear override) |
| `resetHz` | `<target>` | Clear manual override and return to Auto |
| `applyProfile` | `<ac\|battery\|lowBattery\|auto>` | Override all enabled monitors to a tier, or reset to Auto |
| `toggleMirror` | — | Toggle internal display mirroring |
| `applyPreset` | `<name>` | Apply a saved layout preset (if connected monitors match) |
| `savePreset` | `<name>` | Save or overwrite a preset from the current layout |
| `listPresets` | — | JSON list of saved presets |

`<target>` accepts `focused`, `all`, a connector name (e.g. `eDP-1`), or a configured entry ID.

Example bindings for `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + R", "Cycle refresh rate", "omarchy-shell hazem.battery.display cycleHz focused")
o.bind("SUPER + ALT + B", "Toggle AC/Battery Hz", "omarchy-shell hazem.battery.display toggleHz focused")
o.bind("SUPER + ALT + M", "Toggle mirror", "omarchy-shell hazem.battery.display toggleMirror")
o.bind("SUPER + ALT + D", "Desk layout", "omarchy-shell hazem.battery.display applyPreset Desk")
```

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