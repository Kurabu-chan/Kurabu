#!/usr/bin/env bash
# Load the local Kurabu seed snapshot into DATABASE_URL.
# When the MAL access token is expired, refresh it through the local API
# and write the rotated tokens back into the snapshot.
#
# The snapshot directory is the source of truth. An exclusive flock covers
# the whole load and refresh so two runs cannot rotate one refresh token.
# Prints one status line. Does not print credentials or token values.
set -euo pipefail
set +x

SEED_DIR="${KURABU_SEED_DIR:-$HOME/.config/kurabu/seed}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [[ ! -d "$SEED_DIR" ]]; then
  printf 'seed dir missing: %s\n' "$SEED_DIR" >&2
  printf 'Set KURABU_SEED_DIR, or use verify-kurabu registration and the MAL login.\n' >&2
  exit 1
fi

if [[ ! -f "$SEED_DIR/users-tokens.sql" || ! -f "$SEED_DIR/register-creds" ]]; then
  printf 'seed dir %s is missing users-tokens.sql or register-creds\n' "$SEED_DIR" >&2
  exit 1
fi

if [[ -z "${DATABASE_URL:-}" ]]; then
  printf 'DATABASE_URL is required\n' >&2
  exit 1
fi

chmod 700 "$SEED_DIR"
chmod 600 "$SEED_DIR/users-tokens.sql" "$SEED_DIR/register-creds"
if [[ -f "$SEED_DIR/README.txt" ]]; then
  chmod 600 "$SEED_DIR/README.txt"
fi

mode_of() {
  stat -c '%a' "$1" 2>/dev/null || stat -f '%OLp' "$1"
}

dir_mode="$(mode_of "$SEED_DIR")"
sql_mode="$(mode_of "$SEED_DIR/users-tokens.sql")"
creds_mode="$(mode_of "$SEED_DIR/register-creds")"
if [[ "$dir_mode" != "700" || "$sql_mode" != "600" || "$creds_mode" != "600" ]]; then
  printf 'seed modes are dir=%s sql=%s creds=%s, expected 700/600/600\n' \
    "$dir_mode" "$sql_mode" "$creds_mode" >&2
  exit 1
fi

lock="$SEED_DIR/.seed.lock"
exec 9>"$lock"
chmod 600 "$lock" || true
if ! flock -w 300 9; then
  printf 'seed lock busy: another run holds %s\n' "$lock" >&2
  exit 1
fi

export KURABU_SEED_DIR="$SEED_DIR"
export KURABU_REPO_ROOT="$ROOT"
# Stay alive so flock on fd 9 is held until the loader exits.
# Root yarn install (Node 18) provides ts-node. scripts/node_modules is optional.
ts_node=""
if [[ -x "$ROOT/scripts/node_modules/.bin/ts-node" ]]; then
  ts_node="$ROOT/scripts/node_modules/.bin/ts-node"
elif [[ -x "$ROOT/node_modules/.bin/ts-node" ]]; then
  ts_node="$ROOT/node_modules/.bin/ts-node"
else
  printf 'ts-node is missing. Run yarn install from the repo root with Node 18.\n' >&2
  exit 1
fi
(
  cd "$ROOT/scripts"
  TS_NODE_PROJECT=./tsconfig.json mise exec node@18 -- "$ts_node" ./seed-local-user.ts
)
