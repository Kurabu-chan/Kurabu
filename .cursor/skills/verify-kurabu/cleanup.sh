#!/usr/bin/env bash
# Tear down the Kurabu verification run recorded in KURABU_VERIFY_RUN_DIR.
# Kills only recorded PIDs and the recorded Postgres container.
# Leaves evidence/ in place.
set -uo pipefail

RUN_DIR="${KURABU_VERIFY_RUN_DIR:?set KURABU_VERIFY_RUN_DIR}"
if [[ ! -d "$RUN_DIR" ]]; then
  printf 'No run directory at %s\n' "$RUN_DIR" >&2
  exit 1
fi

ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
ADB="${ANDROID_SDK_ROOT}/platform-tools/adb"
EVIDENCE="$RUN_DIR/evidence"
mkdir -p "$EVIDENCE"

kill_tree() {
  local pid="$1"
  local child
  for child in $(ps -o pid= --ppid "$pid" 2>/dev/null); do
    kill_tree "$child"
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
  fi
}

kill_pid_file() {
  local file="$1"
  local pid
  [[ -f "$file" ]] || return 0
  pid="$(cat "$file" 2>/dev/null || true)"
  [[ -n "${pid:-}" ]] || return 0
  # pnpm/npx keep the real server as a child. Killing only the recorded pid
  # leaves Metro or the API bound to its port.
  kill_tree "$pid"
  local _
  for _ in 1 2 3 4 5; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 1
  done
  kill -9 "$pid" 2>/dev/null || true
}

# Stop a recording we started, then keep the file under evidence/.
if [[ -f "$RUN_DIR/pids/screenrecord" ]]; then
  kill_pid_file "$RUN_DIR/pids/screenrecord"
  sleep 1
fi

serial=""
if [[ -f "$RUN_DIR/adb.serial" ]]; then
  serial="$(cat "$RUN_DIR/adb.serial")"
fi
if [[ -n "$serial" && -x "$ADB" ]]; then
  while IFS= read -r device_mp4; do
    device_mp4="${device_mp4//$'\r'/}"
    [[ -z "$device_mp4" ]] && continue
    base="$(basename "$device_mp4")"
    "$ADB" -s "$serial" pull "$device_mp4" "$EVIDENCE/$base" >/dev/null 2>&1 || true
    "$ADB" -s "$serial" shell rm "$device_mp4" >/dev/null 2>&1 || true
  done < <("$ADB" -s "$serial" shell 'ls /sdcard/kurabu-verify-*.mp4 2>/dev/null' || true)
fi

kill_pid_file "$RUN_DIR/pids/metro"
kill_pid_file "$RUN_DIR/pids/api"

started="no"
if [[ -f "$RUN_DIR/we-started-emulator" ]]; then
  started="$(cat "$RUN_DIR/we-started-emulator")"
fi
if [[ "$started" == "yes" && -n "$serial" && -x "$ADB" ]]; then
  "$ADB" -s "$serial" emu kill >/dev/null 2>&1 || true
  sleep 1
fi
kill_pid_file "$RUN_DIR/pids/emulator"

if [[ -f "$RUN_DIR/postgres.container" ]]; then
  pg_name="$(cat "$RUN_DIR/postgres.container")"
  if [[ -n "$pg_name" ]]; then
    docker rm -f "$pg_name" >/dev/null 2>&1 || true
  fi
fi

if [[ -f "$RUN_DIR/repo.path" && -f "$RUN_DIR/config.json.orig" ]]; then
  repo="$(cat "$RUN_DIR/repo.path")"
  if [[ -n "$repo" && -d "$repo/apps/app" ]]; then
    cp "$RUN_DIR/config.json.orig" "$repo/apps/app/config.json"
  fi
fi

rm -f "$RUN_DIR/api.env"
rm -rf "$RUN_DIR/pids"

if [[ -d "$EVIDENCE" ]]; then
  printf 'Cleanup finished. Evidence remains at %s\n' "$EVIDENCE"
else
  printf 'Cleanup finished, but evidence directory is missing at %s\n' "$EVIDENCE" >&2
  exit 1
fi
