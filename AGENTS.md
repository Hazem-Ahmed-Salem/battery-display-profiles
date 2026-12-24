# Battery Display Profiles — Agent Guidelines

## 1. Zero-Polling Requirement
- Do not implement polling loops, `while true` sleep commands, or periodic `Timer` elements for power-state, battery percentage, or display detection.
- Rely solely on event-driven signals from `Quickshell.Services.UPower` (`UPower.onBattery`, `UPower.displayDevice.percentage`).
- **Exceptions (one-shot, non-repeating timers):**
  - `Service.qml` uses `settleTimer` (1500 ms, `repeat: false`) restarted only when a monitor topology signature change arrives from `discoveryCompleted`, so docks finish enumerating before auto-applying a saved layout preset.
  - `Service.qml` uses `configReloadDebounce` (120 ms, `repeat: false`) restarted only on `shell.json` `FileView.onFileChanged` events (or after `cliPersistProcess` exits with a deferred reload) to coalesce trailing inotify bursts into a single reload.
  - Neither timer may ever repeat or check power state.

## 2. Hyprland Mode Switching & Safety
- Never execute `hyprctl keyword monitor ...` for dynamic mode switches, as this clobbers user transforms, scales, and positions.
- Always use the Hyprland Lua runtime mechanism:
  ```bash
  hyprctl eval 'hl.monitor({ output = "<name>", mode = "<res@hz>" })'
  ```
- Only include `vrr` in `hl.monitor(...)` when explicitly configured for that tier (`0..3`); leave VRR untouched when unset (`null`).
- Compare refresh rates using numeric tolerance (~0.1 Hz) to accommodate fractional values (e.g. `165.002Hz`).
- Verify successful switches with `hyprctl monitors -j` before updating internal caches.
- Layout presets must only mutate monitor layout, scale, rotation, and mirroring through Omarchy's monitor CLIs (`omarchy-hyprland-monitor-layout`, `-scaling`, `-rotate`, `-internal-mirror`), keeping Omarchy's per-monitor settings file in sync.

## 3. Monitor Identity & Brightness
- Match configured displays by physical identity (`make`, `model`, `serial`) with a weak-serial heuristic and connector `name` only as fallback/tie-breaker. Never let a newly plugged monitor hijack a different display's profile by connector name.
- Delegate all brightness reads and writes to `omarchy-brightness-display --no-osd --monitor <connector>`; do not invoke `brightnessctl` or `ddcutil` directly from QML.

## 4. Configuration & State Reactivity
- Persist settings via `omarchy bar set hazem.battery.display <key> <val>`. Do not rewrite `shell.json` directly from QML.
- `Service.qml` is the single writer for `presets`, `showHzBadge`, `barShortcuts`, and `switchFeedback` via `persistKey()`. `BarWidget.persistSettings()` must preserve those keys from the latest `settings` rather than overwriting them with local copies.
- Store runtime brightness memory in `~/.local/state/hazem.battery.display/brightness.json`, never in `shell.json`.
- Invalidate profile caches across `(powerTier, appliedMode, vrr)` so that profile modifications on the current tier trigger immediate application.

## 5. Live Verification Standard
- After making any change to the repo, run and confirm zero errors from:
  ```bash
  omarchy plugin validate "$PLUGIN_DIR"
  qmllint -I "$OMARCHY_PATH/shell" "$PLUGIN_DIR"/*.qml
  omarchy-shell shell rescanPlugins && omarchy plugin list --json
  ```
- Verify runtime behavior on the live system before marking tasks complete.
