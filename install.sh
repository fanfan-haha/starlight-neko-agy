#!/bin/sh
# One-command installer / syncer for Starlight Neko (Theme + Native macOS Composer Pet)
set -eu

PROJECT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
TARGET_PLUGIN="$HOME/.gemini/config/plugins/starlight-neko-agy"
LEGACY_PLUGIN="$HOME/.gemini/config/plugins/winter-catgirl-theme"

echo "==> [1/3] Installing Starlight Neko plugin to $TARGET_PLUGIN ..."
mkdir -p \
  "$TARGET_PLUGIN/assets" \
  "$TARGET_PLUGIN/themes" \
  "$TARGET_PLUGIN/pet/sprites" \
  "$TARGET_PLUGIN/pet/runtime"

# Migrate saved window position from legacy winter-catgirl-theme if present
if [ -d "$LEGACY_PLUGIN" ]; then
  pkill -f "$LEGACY_PLUGIN/pet/GeminiCatgirlPet" 2>/dev/null || true
  if [ -f "$LEGACY_PLUGIN/pet/runtime/prefs.json" ] && [ ! -f "$TARGET_PLUGIN/pet/runtime/prefs.json" ]; then
    cp -f "$LEGACY_PLUGIN/pet/runtime/prefs.json" "$TARGET_PLUGIN/pet/runtime/prefs.json"
  fi
  rm -rf "$LEGACY_PLUGIN"
fi

cp -f "$PROJECT_DIR/plugin.json" "$TARGET_PLUGIN/plugin.json"
cp -f "$PROJECT_DIR/hooks.json" "$TARGET_PLUGIN/hooks.json"
cp -f "$PROJECT_DIR/assets/"* "$TARGET_PLUGIN/assets/"
cp -f "$PROJECT_DIR/themes/"*.json "$TARGET_PLUGIN/themes/"
cp -f "$PROJECT_DIR/pet/GeminiCatgirlPet.swift" "$TARGET_PLUGIN/pet/GeminiCatgirlPet.swift"
cp -f "$PROJECT_DIR/pet/hook_event.sh" "$TARGET_PLUGIN/pet/hook_event.sh"
cp -f "$PROJECT_DIR/pet/petctl.sh" "$TARGET_PLUGIN/pet/petctl.sh"
cp -f "$PROJECT_DIR/pet/sprites/"* "$TARGET_PLUGIN/pet/sprites/"
chmod +x "$TARGET_PLUGIN/pet/hook_event.sh" "$TARGET_PLUGIN/pet/petctl.sh"

if [ "$(uname -s 2>/dev/null)" = "Darwin" ]; then
  if command -v swiftc >/dev/null 2>&1; then
    echo "==> [2/3] Compiling 60fps native macOS floating pet (Swift) ..."
    swiftc -O -parse-as-library \
      "$TARGET_PLUGIN/pet/GeminiCatgirlPet.swift" \
      -o "$TARGET_PLUGIN/pet/GeminiCatgirlPet"

    echo "==> [3/3] Starting live Starlight Neko pet ..."
    "$TARGET_PLUGIN/pet/petctl.sh" restart
  else
    echo "==> [2/3] Xcode Command Line Tools (swiftc) not found; themes installed without floating pet."
    echo "          Run 'xcode-select --install' on macOS to enable the floating pet."
  fi
else
  echo "==> [2/3] Non-macOS platform detected: Dark & Light animated themes installed (floating pet is macOS-only)."
fi

echo "✨ Starlight Neko is ready! Open Antigravity -> Settings -> Appearance -> Preset -> 'Starlight Neko'."
