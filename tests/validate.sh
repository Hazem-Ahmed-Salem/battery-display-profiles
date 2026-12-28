#!/usr/bin/env bash
set -euo pipefail

PLUGIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> Validating Omarchy plugin structure at $PLUGIN_DIR"

# 1. Check required files
echo "Checking essential files..."
for file in manifest.json README.md LICENSE edges.lua BarWidget.qml Service.qml DisplayController.qml BrightnessController.qml PresetController.qml LayoutActionController.qml LayoutMap.qml LayoutIcon.qml LayoutCards.qml IdentifyOverlay.qml ProjectOverlay.qml VerticalWallpaper.qml OrientationSection.qml RotateMenu.qml EditModeView.qml ResolutionView.qml AddMonitorView.qml PresetsView.qml PreferencesView.qml DisplayModel.js ProfileModel.js PresetModel.js NavigationModel.js DimModel.js; do
  if [[ ! -f "$PLUGIN_DIR/$file" ]]; then
    echo "ERROR: Missing required file '$file'" >&2
    exit 1
  fi
  echo "  ✓ $file found"
done

# 2. Check JSON validity
echo "Checking JSON formatting..."
if command -v jq >/dev/null 2>&1; then
  jq empty "$PLUGIN_DIR/manifest.json"
  echo "  ✓ manifest.json is valid JSON"
fi

# 3. Omarchy plugin CLI validation
echo "Running omarchy plugin validate..."
if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin validate "$PLUGIN_DIR"
  echo "  ✓ omarchy plugin validate passed"
else
  echo "  ⚠ omarchy CLI not in PATH, skipping omarchy plugin validate"
fi

# 4. QML syntax linting
echo "Running qmllint on QML components..."
QMLLINT_BIN=""
if [[ -x /usr/lib/qt6/bin/qmllint ]]; then
  QMLLINT_BIN="/usr/lib/qt6/bin/qmllint"
elif command -v qmllint6 >/dev/null 2>&1; then
  QMLLINT_BIN="$(command -v qmllint6)"
elif command -v qmllint >/dev/null 2>&1; then
  QMLLINT_BIN="$(command -v qmllint)"
fi

if [[ -n "$QMLLINT_BIN" ]]; then
  QS_IMPORT_ROOT="$(mktemp -d)"
  trap 'rm -rf "$QS_IMPORT_ROOT"' EXIT
  OMARCHY_SHELL_DIR="${OMARCHY_PATH:-/usr/share/omarchy}/shell"
  if [[ -d "$OMARCHY_SHELL_DIR" ]]; then
    ln -s "$OMARCHY_SHELL_DIR" "$QS_IMPORT_ROOT/qs"
    "$QMLLINT_BIN" -I "$QS_IMPORT_ROOT" "$PLUGIN_DIR"/*.qml
  else
    "$QMLLINT_BIN" --bare "$PLUGIN_DIR"/*.qml 2>/dev/null || "$QMLLINT_BIN" "$PLUGIN_DIR"/*.qml
  fi
  echo "  ✓ qmllint passed"
else
  echo "  ⚠ qmllint not installed, skipping QML linting"
fi

# 5. Logic unit tests
if command -v node >/dev/null 2>&1; then
  node "$PLUGIN_DIR/tests/test_mode_logic.js"
  node "$PLUGIN_DIR/tests/test_preset_model.js"
  node "$PLUGIN_DIR/tests/test_navigation_model.js"
  node "$PLUGIN_DIR/tests/test_dim_and_layout.js"
fi

echo "==> All plugin validation checks passed successfully!"
