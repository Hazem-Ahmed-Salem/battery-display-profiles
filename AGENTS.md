# Battery Display Profiles — Agent Guidelines

## 1. Zero-Polling Requirement
- Do not implement polling loops, `while true` sleep commands, or periodic `Timer` elements for power-state, battery percentage, or display detection.
- Rely solely on event-driven signals from `Quickshell.Services.UPower` (`UPower.onBattery`, `UPower.displayDevice.percentage`).
- **Exceptions (one-shot, non-repeating timers):**
  - `Service.qml` uses `settleTimer` (1500 ms, `repeat: false`) restarted only when a monitor topology signature change arrives from `discoveryCompleted`, so docks finish enumerating before auto-applying a saved layout preset.
  - `Service.qml` uses `configReloadDebounce` (120 ms, `repeat: false`) restarted only on `shell.json` `FileView.onFileChanged` events (or after `cliPersistProcess` exits with a deferred reload) to coalesce trailing inotify bursts into a single reload.
  - `BrightnessController.qml` uses `retryTimer` (500 ms, `repeat: false`) triggered at most once per failed brightness command so transient DDC/CI errors right after wake, hotplug, or a mode switch can recover before locking out the monitor until reconnect or toggle.
  - `Service.qml` uses `fullscreenDebounce` (150 ms, `repeat: false`) and `fullscreenSettle` (150 ms, `repeat: false`) restarted only on `Quickshell.Hyprland` `Hyprland.onRawEvent` fullscreen/window/workspace socket events to debounce bursts before checking `Hyprland.toplevels`.
  - `Service.qml` uses `overrideExpiryTimer` (dynamic interval, `repeat: false`) armed only while a timed manual override is active so it clears on expiry without polling.
  - `Service.qml` uses `dimEventDebounce` (200 ms, `repeat: false`) and `inactiveDimTimer` (dynamic remaining-idle interval, `repeat: false`) armed only while `inactiveDimEnabled` is true to dim unfocused secondary monitors strictly from Hyprland focus events.
  - `BarWidget.qml` uses `brightnessDragDebounce` (120 ms, `repeat: false`) and `nightlightTempDebounce` (120 ms, `repeat: false`) to coalesce slider drag events.
  - `IdentifyOverlay.qml` uses `hideTimer` (2600 ms, `repeat: false`), `ProjectOverlay.qml` uses `idleTimer` (10000 ms, `repeat: false`) and a 700 ms fallback scrim timer, and `VerticalWallpaper.qml` uses `settleTimer` (300 ms, `repeat: false`) coalescing `inotifywait` / `FileView` theme/background bursts.
  - Optional opt-in `edges.lua` runs inside Hyprland's embedded Lua runtime via `hl.timer` only when `cursorEdgeCrossing` is explicitly enabled (never touches power/battery/profiles).
  - None of these QML timers may ever repeat or check power state.

## 2. Hyprland Mode Switching & Safety
- Never execute `hyprctl keyword monitor ...` for dynamic mode switches, as this clobbers user transforms, scales, and positions.
- Always use the Hyprland Lua runtime mechanism:
  ```bash
  hyprctl eval 'hl.monitor({ output = "<name>", mode = "<res@hz>" })'
  ```
- Only include `vrr` in `hl.monitor(...)` when explicitly configured for that tier (`0..3`); leave VRR untouched when unset (`null`).
- Compare refresh rates using numeric tolerance (~0.1 Hz) to accommodate fractional values (e.g. `165.002Hz`).
- Verify successful switches with `hyprctl monitors -j` before updating internal caches.
- Layout presets and orientation controls must mutate monitor layout, scale, rotation, mirroring, and internal panel clamshell state through Omarchy's monitor CLIs (`omarchy-hyprland-monitor-layout`, `-scaling`, `-rotate`, `-internal-mirror`, `-internal`), keeping Omarchy's per-monitor settings file in sync.
- Optional managed Hyprland Lua hooks (`hazem-battery-display-edges.lua`, `hazem-battery-display-orientation.lua`) are written atomically into `~/.local/state/omarchy/toggles/hypr/`, never mutating `~/.config/hypr/monitors.lua`.

## 3. Monitor Identity & Brightness
- Match configured displays by physical identity (`make`, `model`, `serial`) with a weak-serial heuristic and connector `name` only as fallback/tie-breaker. Never let a newly plugged monitor hijack a different display's profile by connector name.
- Delegate all brightness reads and writes to `omarchy-brightness-display --no-osd --monitor <connector>`; do not invoke `brightnessctl` or `ddcutil` directly from QML.

## 4. Configuration & State Reactivity
- Persist settings via `omarchy bar set hazem.battery.display <key> <val>`. Do not rewrite `shell.json` directly from QML.
- `Service.qml` is the single writer for all persisted settings (`monitors`, `lowBatteryThreshold`, `presets`, `showHzBadge`, `barShortcuts`, `switchFeedback`, `fullscreenBoost*`, `nightlightAuto`, `cursorEdgeCrossing`, `verticalOrientationRules`, `verticalWallpaper`, `autoIdentifyOnOpen`, and `inactiveDim*`) via `saveMonitorConfig()` / `persistSettingsCli()` and `persistKey()`. `BarWidget.persistSettings()` delegates to `Service.qml` when available and only falls back to `updateEntryInline` (preserving non-monitor keys) in standalone preview mode.
- `Service.qml` (`keepLoaded: true`) owns the single `Commons.ShellIpc { target: "hazem.battery.display" }` handler so headless commands keep working even if `BarWidget.qml` is removed from the bar; UI commands (`open`/`close`/`toggle`) forward via `panelRequested(action)`.
- Store runtime brightness memory in `~/.local/state/hazem.battery.display/brightness.json` and inactive-dim restore levels in `~/.local/state/hazem.battery.display/dimmed.json`, never in `shell.json`.
- Invalidate profile caches across `(powerTier, appliedMode, vrr)` so that profile modifications on the current tier trigger immediate application.

## 5. Live Verification Standard
- After making any change to the repo, run and confirm zero errors from:
  ```bash
  omarchy plugin validate "$PLUGIN_DIR"
  qmllint -I "$OMARCHY_PATH/shell" "$PLUGIN_DIR"/*.qml
  omarchy-shell shell rescanPlugins && omarchy plugin list --json
  ```
- Verify runtime behavior on the live system before marking tasks complete.
