#!/usr/bin/env bash
# Read-only check: is the Kurabu verification instance started by this run worth driving?
set -uo pipefail

fail=0
ok() { printf 'PASS %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }

if ver="$(mise exec node@18 -- node -v 2>/dev/null)" && [[ "$ver" == v18.* ]]; then
  ok "node $ver via mise exec node@18"
else
  bad "mise exec node@18 did not report Node 18 (got ${ver:-nothing})"
fi

java_line="$(mise exec java@17 -- java -version 2>&1 | head -n 1 || true)"
if [[ "$java_line" == *'version "17'* ]]; then
  ok "java $java_line"
else
  bad "mise exec java@17 did not report Java 17 (got ${java_line:-nothing})"
fi

pnpm_ver="$(mise exec node@18 -- corepack pnpm --version 2>/dev/null || true)"
if [[ "$pnpm_ver" == 8.* ]]; then
  ok "pnpm $pnpm_ver"
else
  bad "pnpm is ${pnpm_ver:-missing}, expected 8.x"
fi

CLIENT_ENV="${KURABU_MAL_CLIENT_ENV:-$HOME/.config/kurabu/mal-client.env}"
if [[ -f "$CLIENT_ENV" ]]; then
  mode="$(stat -c '%a' "$CLIENT_ENV" 2>/dev/null || stat -f '%OLp' "$CLIENT_ENV")"
  if [[ "$mode" == "600" ]]; then
    ok "MAL client env file exists and is mode 600"
  else
    bad "MAL client env file mode is $mode, expected 600"
  fi
else
  bad "MAL client env file is missing ($CLIENT_ENV)"
fi

RUN_DIR="${KURABU_VERIFY_RUN_DIR:-}"
if [[ -z "$RUN_DIR" || ! -d "$RUN_DIR" ]]; then
  bad "KURABU_VERIFY_RUN_DIR is unset or not a directory"
  exit 1
fi

REPO="$(cat "$RUN_DIR/repo.path" 2>/dev/null || true)"
API_PORT="${KURABU_API_PORT:-15000}"
ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
ADB="${ANDROID_SDK_ROOT}/platform-tools/adb"

pid_alive() {
  local file="$1"
  local pid
  [[ -f "$file" ]] || return 1
  pid="$(cat "$file")"
  [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null
}

if pid_alive "$RUN_DIR/pids/api"; then
  ok "api pid $(cat "$RUN_DIR/pids/api") is alive"
else
  bad "api pid is not alive"
fi

log="$RUN_DIR/api.log"
if [[ -f "$log" ]] \
  && grep -q "Environment variables are valid" "$log" \
  && grep -q "Databases initialized with db version" "$log" \
  && grep -q "Example server started on port: ${API_PORT}" "$log"; then
  ok "api.log has env, database, and listen lines"
else
  bad "api.log is missing a ready line"
fi

health="$(curl -fsS "http://127.0.0.1:${API_PORT}/kurabu-verify-health" 2>/dev/null || true)"
if [[ "$health" == "Example server started on port: ${API_PORT}" ]]; then
  ok "liveness body matches port ${API_PORT}"
else
  bad "liveness curl returned: ${health:-nothing}"
fi

pg_name=""
if [[ -f "$RUN_DIR/postgres.container" ]]; then
  pg_name="$(cat "$RUN_DIR/postgres.container")"
fi
meta=""
if [[ -n "$pg_name" ]]; then
  meta="$(docker exec "$pg_name" psql -U kurabu -d kurabu -tA -c 'SELECT name FROM "SequelizeMeta" ORDER BY 1' 2>/dev/null || true)"
fi
expected=$'00000001-create_user.js\n00000002-rename_verif_attempt_count.js\n00000003-rename_ids.js'
if [[ "$meta" == "$expected" ]]; then
  ok "SequelizeMeta has the three migrations"
else
  bad "SequelizeMeta is '${meta:-missing}'"
fi

serial=""
if [[ -f "$RUN_DIR/adb.serial" ]]; then
  serial="$(cat "$RUN_DIR/adb.serial")"
fi
if [[ -n "$serial" && -x "$ADB" ]] && "$ADB" -s "$serial" get-state 2>/dev/null | grep -qx device; then
  boot="$("$ADB" -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
  if [[ "$boot" == "1" ]]; then
    ok "emulator $serial boot_completed"
  else
    bad "emulator $serial boot_completed=${boot:-empty}"
  fi
  if "$ADB" -s "$serial" shell pm path host.exp.exponent >/dev/null 2>&1; then
    ok "Expo Go package host.exp.exponent is installed"
  else
    bad "Expo Go package host.exp.exponent is not installed"
  fi
else
  bad "recorded emulator serial is not online"
fi

if pid_alive "$RUN_DIR/pids/metro"; then
  ok "metro pid $(cat "$RUN_DIR/pids/metro") is alive"
else
  bad "metro pid is not alive"
fi
if [[ -f "$RUN_DIR/metro.log" ]] && grep -q -E 'Waiting on http://localhost:|exp://' "$RUN_DIR/metro.log"; then
  ok "metro.log shows the dev server is waiting"
else
  bad "metro.log has no Waiting on http://localhost or exp:// URL"
fi

config_path=""
if [[ -n "$REPO" ]]; then
  config_path="$REPO/apps/app/config.json"
fi
if [[ -f "$config_path" ]] \
  && grep -q '"scheme": "http"' "$config_path" \
  && grep -q "\"domain\": \"127.0.0.1:${API_PORT}\"" "$config_path"; then
  ok "config.json points at http://127.0.0.1:${API_PORT}"
else
  bad "config.json is not pointed at the local API"
fi

SEED_DIR="${KURABU_SEED_DIR:-$HOME/.config/kurabu/seed}"
if [[ -f "$SEED_DIR/users-tokens.sql" && -f "$SEED_DIR/register-creds" ]]; then
  seed_mode() { stat -c '%a' "$1" 2>/dev/null || stat -f '%OLp' "$1"; }
  dmode="$(seed_mode "$SEED_DIR")"
  smode="$(seed_mode "$SEED_DIR/users-tokens.sql")"
  cmode="$(seed_mode "$SEED_DIR/register-creds")"
  if [[ "$dmode" == "700" && "$smode" == "600" && "$cmode" == "600" ]]; then
    ok "seed snapshot present"
  else
    bad "seed snapshot modes are dir=$dmode sql=$smode creds=$cmode, expected 700/600/600"
  fi
else
  printf 'NOTE seed snapshot not found; registration and MAL login remain the path\n'
fi

if [[ "$fail" -ne 0 ]]; then
  printf 'Doctor: this instance is not worth driving.\n'
  exit 1
fi
printf 'Doctor: instance is worth driving.\n'
exit 0
