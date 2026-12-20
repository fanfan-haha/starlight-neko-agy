#!/bin/sh
# Control helper: start | stop | status | work | idle | reset
set -eu

PLUGIN_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
RUNTIME_DIR="$PLUGIN_DIR/pet/runtime"
PID_FILE="$RUNTIME_DIR/pet.pid"
STATE_FILE="$RUNTIME_DIR/state.json"
PREFS_FILE="$RUNTIME_DIR/prefs.json"
BIN="$PLUGIN_DIR/pet/GeminiCatgirlPet"

mkdir -p "$RUNTIME_DIR"

is_running() {
  if pgrep -f "$BIN" >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

CMD="${1:-status}"
case "$CMD" in
  start)
    if [ -f "$PREFS_FILE" ]; then
      sed -i '' 's/"pausedByUser"[[:space:]]*:[[:space:]]*true/"pausedByUser":false/g' "$PREFS_FILE" 2>/dev/null || true
    fi
    if is_running; then
      echo "GeminiCatgirlPet already running (PID $(pgrep -f "$BIN" | head -n 1))."
    else
      nohup "$BIN" "$PLUGIN_DIR" </dev/null >/dev/null 2>&1 &
      sleep 0.4
      if is_running; then
        echo "Started GeminiCatgirlPet (PID $(pgrep -f "$BIN" | head -n 1))."
      else
        echo "Failed to start GeminiCatgirlPet." >&2
        exit 1
      fi
    fi
    ;;
  stop)
    if is_running; then
      pkill -f "$BIN" 2>/dev/null || true
      rm -f "$PID_FILE"
      echo "Stopped GeminiCatgirlPet."
    else
      echo "GeminiCatgirlPet is not running."
    fi
    ;;
  restart)
    "$0" stop >/dev/null 2>&1 || true
    sleep 0.2
    "$0" start
    ;;
  work)
    printf '{"state":"working","updatedAt":%s,"activeTool":"demo","conversationId":"manual"}\n' "$(date +%s)" > "$STATE_FILE"
    echo "Switched state to working (hugging laptop)."
    ;;
  idle)
    printf '{"state":"idle","updatedAt":%s,"activeTool":"","conversationId":"manual"}\n' "$(date +%s)" > "$STATE_FILE"
    echo "Switched state to idle (walking & jumping)."
    ;;
  status)
    if is_running; then
      echo "RUNNING (PID $(pgrep -f "$BIN" | head -n 1))"
    else
      echo "STOPPED"
    fi
    [ -f "$STATE_FILE" ] && cat "$STATE_FILE" || true
    ;;
  *)
    echo "Usage: $0 {start|stop|restart|work|idle|status}" >&2
    exit 1
    ;;
esac
