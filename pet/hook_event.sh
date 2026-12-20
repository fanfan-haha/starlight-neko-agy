#!/bin/sh
# Ultra-fast (~3ms) lifecycle hook handler for Starlight Neko Desktop Pet.
# Cross-platform safe: on non-macOS systems, emits valid hook JSON immediately so themes work everywhere.

EVENT="${1:-stop}"
PLUGIN_DIR="${PLUGIN_ROOT:-$(pwd)}"
RUNTIME_DIR="$PLUGIN_DIR/pet/runtime"
mkdir -p "$RUNTIME_DIR" 2>/dev/null || true

PAYLOAD="$(cat 2>/dev/null || true)"
NOW="$(date +%s 2>/dev/null || echo 0)"

CONV_ID="$(printf '%s' "$PAYLOAD" | sed -n 's/.*"conversationId"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
TOOL_NAME=""
if [ "$EVENT" = "pre_tool" ]; then
  TOOL_NAME="$(printf '%s' "$PAYLOAD" | sed -n 's/.*"toolCall"[[:space:]]*:[[:space:]]*{[^}]*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
fi

write_state() {
  ST="$1"
  TL="$2"
  TMP_FILE="$RUNTIME_DIR/state.json.$$"
  printf '{"state":"%s","updatedAt":%s,"activeTool":"%s","conversationId":"%s"}\n' \
    "$ST" "$NOW" "$TL" "$CONV_ID" > "$TMP_FILE" 2>/dev/null && mv -f "$TMP_FILE" "$RUNTIME_DIR/state.json" 2>/dev/null || true
}

ensure_pet_running() {
  # Native floating pet requires macOS AppKit
  [ "$(uname -s 2>/dev/null)" = "Darwin" ] || return 0

  PREFS_FILE="$RUNTIME_DIR/prefs.json"
  if [ -f "$PREFS_FILE" ] && grep -q '"pausedByUser"[[:space:]]*:[[:space:]]*true' "$PREFS_FILE" 2>/dev/null; then
    return 0
  fi

  BIN="$PLUGIN_DIR/pet/GeminiCatgirlPet"
  SRC="$PLUGIN_DIR/pet/GeminiCatgirlPet.swift"
  PID_FILE="$RUNTIME_DIR/pet.pid"

  if pgrep -f "$BIN" >/dev/null 2>&1; then
    return 0
  fi

  if [ -x "$BIN" ]; then
    nohup "$BIN" "$PLUGIN_DIR" </dev/null >/dev/null 2>&1 &
    printf '%s\n' "$!" > "$PID_FILE" 2>/dev/null || true
  elif [ -f "$SRC" ] && command -v swiftc >/dev/null 2>&1; then
    # Auto-compile locally on first run after `agy plugin install` (avoids macOS Gatekeeper quarantine!)
    BUILD_LOCK="$RUNTIME_DIR/build.lock"
    if [ ! -f "$BUILD_LOCK" ]; then
      nohup sh -c '
        touch "$1/pet/runtime/build.lock"
        if swiftc -O -parse-as-library "$1/pet/GeminiCatgirlPet.swift" -o "$1/pet/GeminiCatgirlPet" 2>/dev/null; then
          rm -f "$1/pet/runtime/build.lock"
          exec "$1/pet/GeminiCatgirlPet" "$1"
        fi
        rm -f "$1/pet/runtime/build.lock"
      ' _ "$PLUGIN_DIR" </dev/null >/dev/null 2>&1 &
    fi
  fi
}

case "$EVENT" in
  session_start)
    ensure_pet_running
    printf '{}\n'
    ;;
  pre_invocation)
    write_state "working" ""
    ensure_pet_running
    printf '{"injectSteps":[],"terminationBehavior":""}\n'
    ;;
  pre_tool)
    write_state "working" "$TOOL_NAME"
    printf '{"decision":"allow"}\n'
    ;;
  post_tool)
    write_state "working" ""
    printf '{}\n'
    ;;
  stop|*)
    write_state "idle" ""
    printf '{"decision":"stop"}\n'
    ;;
esac
exit 0
