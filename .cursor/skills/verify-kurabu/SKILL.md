---
name: verify-kurabu
description: "Drive Kurabu end to end on a local Android emulator: Expo Go against the local API, then login, home, search, list, and ranking. Use after a Kurabu change, when the app or API looks wrong, or when a dev server is up and you need proof of the real user path."
---

# Verify Kurabu

Kurabu is a React Native / Expo app (`apps/app`, package `@kurabu/app`) in front of an Express API (`apps/api`, package `@kurabu/api`). The user-facing surface is the Android app in Expo Go. The API is the local dependency that surface calls. There is no Playwright, Detox, or Maestro suite. Drive the UI with `adb` against one emulator, and check the API with `curl` plus the Postgres tables the API migrates on boot.

This repo has no other agent-skill directory. This skill is the verification source.

Read [features/README.md](features/README.md) before driving a feature. A run that only opens one screen is not proof of the other mapped features.

## Machine parameters

These defaults are the zerotwo checkout (user `rafaeltab`, SDK under that home directory, AVD `kurabu31`). Override them when the machine differs. Do not hard-code zerotwo paths in a feature recipe; read the variables.

| Variable | Zerotwo default | Role |
| --- | --- | --- |
| `ANDROID_SDK_ROOT` | `$HOME/Android/Sdk` | Userspace Android SDK. `emulator` and `adb` live in `emulator/` and `platform-tools/`. |
| `KURABU_AVD` | `kurabu31` | The only AVD this skill boots. |
| `EXPO_GO_APK` | `$HOME/Android/expo-go-2.26.3.apk` | Expo Go 2.26.3. Manifest package `host.exp.exponent`, `versionName` `2.26.3`. The APK also contains `abi46_0_0` classes, which matches Expo SDK 46 (`apps/app` depends on `expo` `^46.0.10`). |
| `KURABU_EMULATOR_GPU` | `swiftshader_indirect` | Headless GPU mode. See Launch for the help-text mismatch. |
| `KURABU_API_PORT` | `15000` | API listen port. `apps/api/src/start.ts` defaults to 15000. |
| `KURABU_PG_PORT` | `54329` | Host port for this run's disposable Postgres. Do not use 5432; it may belong to another database. |
| `KURABU_VERIFY_RUN_DIR` | `/tmp/kurabu-verify-$RUN_ID` | PID files, logs, secrets, and evidence. Never inside the repo. |
| `KURABU_MAL_CLIENT_ENV` | `$HOME/.config/kurabu/mal-client.env` | Zerotwo only. Mode `600`. Two lines, `CLIENT_ID` and `CLIENT_SECRET`. These are the production MAL app credentials. Source this file only into the local API process. Never copy it into `api.env`, evidence, logs, commits, or chat, and never print it. Do not change the MAL app's settings or redirect URIs. |
| `KURABU_MAL_PASSWORD_FILE` | `$HOME/.config/kurabu/mal-test-password` | Zerotwo only. Mode `600`, no trailing newline. The MyAnimeList password for username `ZeroTwoRafaeltab`. Read it into `adb shell input text` on the real MAL sign-in page. Never print, log, or commit it. Do not type it into Chrome's HTTP authentication dialog. |
| `KURABU_SEED_SNAPSHOT` | `$HOME/.config/kurabu/seed/users-tokens.sql` | Data-only `pg_dump` of `"Users"`, `"Tokens"`, and `"SequelizeMeta"`. Directory mode `700`, file mode `600`. Kurabu login for that row is `$HOME/.config/kurabu/seed/register-creds` (`email=` and `password=` lines). |
| `KURABU_SEED_DIR` | `$HOME/.config/kurabu/seed` | Directory `scripts/seed-local-user.sh` reads. Another directory is another MAL account. |

`RUN_ID` is the epoch seconds from `date +%s`. One run, one directory.

Two verification runs cannot share `kurabu31`. If `adb devices` already lists an `emulator-*` serial, stop. Do not boot a second emulator and do not kill the one you did not start.

The installed emulator accepts `-no-window`, `-gpu <mode>`, `-no-audio`, and `-no-boot-anim` (`emulator -help`). `emulator -help-gpu` names the software renderer `swiftshader` and does not list `swiftshader_indirect`. A live boot with `-gpu swiftshader_indirect` still started and logged `gles_mode_selected:swiftshader`. Keep `swiftshader_indirect` as the zerotwo default. If the process exits immediately and the log says the GPU mode is unknown, relaunch once with `KURABU_EMULATOR_GPU=swiftshader`.

Start the emulator, the API, and Metro with `setsid` and stdin from `/dev/null`. A bare `&` dies with SIGHUP when the launching shell exits. That killed both the API and the emulator on the first attempt of the live run. Record the pid of the `setsid` process. The API's listening pid is a child of `pnpm`; `kill` on the recorded pnpm pid is enough if it is still the parent.

## Toolchain

The repo pins Node 18 (`.nvmrc` and `.node-version` contain `18`; `engines.node` is `>=16.0.0 <19`). Expo 46 does not run on Node 19+. Java 17 must be on `PATH` for `@kurabu/api-sdk`, because `openapitools.json` pins openapi-generator `5.4.0`. pnpm is `8.15.9` (`packageManager`). Corepack selects it. `.npmrc` sets `node-linker=hoisted`.

This repo has no `mise.toml`. A login shell on zerotwo resolves `node` to Node 22 from `~/.local/bin/node`, and `java` is absent until mise activates it. Run every Node or Java command through mise, without a login shell:

```bash
mise exec node@18 java@17 -- node -v    # v18.x
mise exec node@18 java@17 -- java -version
mise exec node@18 java@17 -- corepack pnpm --version   # 8.15.9
```

`mise exec node@18 java@17 -- bash -lc 'node -v'` is wrong: the login shell puts Node 22 back first. `JAVA_HOME` is set by `mise exec java@17` for that command only.

`pnpm run doctor` (`scripts/doctor.ts`) is not this skill's doctor. It looks for an AVD named `kurabu` (the real name is `kurabu31`) and checks that pnpm 8 and turbo are on the path.

## Launch

Launch from the repo root. Reach a usable app, not merely a process that binds a port. The API logs `Example server started on port:` before migrations finish (`Database.ts` calls `umzug.up()` without awaiting it, and `start.ts` listens after constructing `Database`). Wait for the doctor, not for the first listen line.

### 1. Run directory

```bash
export RUN_ID="$(date +%s)"
export KURABU_VERIFY_RUN_DIR="/tmp/kurabu-verify-$RUN_ID"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
export KURABU_AVD="${KURABU_AVD:-kurabu31}"
export EXPO_GO_APK="${EXPO_GO_APK:-$HOME/Android/expo-go-2.26.3.apk}"
export KURABU_EMULATOR_GPU="${KURABU_EMULATOR_GPU:-swiftshader_indirect}"
export KURABU_API_PORT="${KURABU_API_PORT:-15000}"
export KURABU_PG_PORT="${KURABU_PG_PORT:-54329}"
export PATH="$ANDROID_SDK_ROOT/emulator:$ANDROID_SDK_ROOT/platform-tools:$PATH"
mkdir -p "$KURABU_VERIFY_RUN_DIR/pids" "$KURABU_VERIFY_RUN_DIR/evidence"
pwd > "$KURABU_VERIFY_RUN_DIR/repo.path"
```

Refuse to continue if any of these is missing: `$ANDROID_SDK_ROOT/emulator/emulator`, `$ANDROID_SDK_ROOT/platform-tools/adb`, `$EXPO_GO_APK`, or `$KURABU_AVD` in `"$ANDROID_SDK_ROOT/emulator/emulator" -list-avds`.

Refuse to continue if `adb devices` already shows an `emulator-*` entry.

### 2. Disposable Postgres

The repo has no compose file for a local database. The API chart uses `postgres:14.2-alpine`. Start a container this run owns:

```bash
docker run -d --name "kurabu-verify-pg-$RUN_ID" \
  -e POSTGRES_USER=kurabu \
  -e POSTGRES_PASSWORD=kurabu \
  -e POSTGRES_DB=kurabu \
  -p "127.0.0.1:${KURABU_PG_PORT}:5432" \
  postgres:14.2-alpine
printf '%s\n' "kurabu-verify-pg-$RUN_ID" > "$KURABU_VERIFY_RUN_DIR/postgres.container"
```

Ready when `docker exec "kurabu-verify-pg-$RUN_ID" pg_isready -U kurabu` exits 0.

### 3. API environment

`apps/api/src/env.ts` requires `CLIENT_ID`, `CLIENT_SECRET`, `DATABASE_URL`, `EMAIL_DOMAIN`, `JWT_ENCRYPTION`, `MIGRATION_LOCATION`, `PASSWORD_ENCR`, and `SENDGRID_API_KEY`. `PORT`, `LOCALMODE`, and `SQL_SSL` are optional. `dotenv` loads `apps/api/.env` and does not override variables already in the environment. Do not write `apps/api/.env`. Do not commit the run file.

`MIGRATION_LOCATION` and `PASSWORD_ENCR` are checked at startup and are not read anywhere else. `SQL_SSL` must be `false` for this local Postgres; the default turns SSL on and the connection fails. `LOCALMODE=1` makes the MAL redirect URI `http://localhost:15000/authed` (`ReAuthUserCommandHandler`).

Write `$KURABU_VERIFY_RUN_DIR/api.env` (mode `0600`) with everything except the MAL client. Do not put `CLIENT_ID` or `CLIENT_SECRET` in that file:

```bash
DATABASE_URL=postgres://kurabu:kurabu@127.0.0.1:${KURABU_PG_PORT}/kurabu
EMAIL_DOMAIN=kurabu.moe
JWT_ENCRYPTION=<openssl rand -hex 32>
LOCALMODE=1
MIGRATION_LOCATION=src/database/migrations
PASSWORD_ENCR=<openssl rand -hex 32>
PORT=${KURABU_API_PORT}
SENDGRID_API_KEY=local-verify-not-a-real-sendgrid-key
SQL_SSL=false
```

Load the production MAL credentials only in the API process, and do not use `set -x`:

```bash
set -a
. "$KURABU_VERIFY_RUN_DIR/api.env"
. "$KURABU_MAL_CLIENT_ENV"
set +a
```

If `$KURABU_MAL_CLIENT_ENV` is missing, the login screen can still boot, and any MAL link step is an unmet precondition. A dummy `SENDGRID_API_KEY` only satisfies `MailServiceProvider`'s constructor. See Known limitations.

Generate `JWT_ENCRYPTION` and `PASSWORD_ENCR` into `api.env` only. Never print `api.env`, `$KURABU_MAL_CLIENT_ENV`, the MAL password, or a JWT. The MAL authorize URL contains the client id. Do not screenshot, screen-record, or save a UI dump while Chrome is showing that page. Do not print the authorize URL. If a dump is required to find a tap target, write it under `/tmp`, keep only the bounds, and delete the file. Scrub API and Metro logs before they are copied anywhere.

### 4. Install and build

`@kurabu/app` has no `build` script. Root `pnpm build` (`turbo run build`) compiles the workspaces that define one: `@kurabu/api`, `@kurabu/api-sdk`, `@kurabu/common`, `@kurabu/theme`, `@kurabu/logging`, `@kurabu/env-schema`. The SDK `prebuild` runs `openapi-generator-cli` and downloads generator `5.4.0` on first use, which needs Java 17 and a network. The phone bundle is Metro, not `pnpm build`. PR #191 is the fresh-clone install / build fix (merge `3264342`).

```bash
mise exec node@18 java@17 -- pnpm install --frozen-lockfile
mise exec node@18 java@17 -- pnpm build
```

Run both from the repo root.

### 5. Start the API

Do not use `pnpm dev` in `apps/api`. That script is nodemon with `apps/api/util/nodemon.json`, whose `exec` is `set NODE_ENV=development && ts-node ...` (cmd.exe syntax). Do not use root `pnpm dev` either: it also starts `@kurabu/app`'s `dev` script, `expo start --android`, which launches an emulator on its own.

```bash
cd apps/api
set -a
# shellcheck disable=SC1091
. "$KURABU_VERIFY_RUN_DIR/api.env"
set +a
mise exec node@18 java@17 -- pnpm build
setsid nohup mise exec node@18 java@17 -- pnpm start >> "$KURABU_VERIFY_RUN_DIR/api.log" 2>&1 < /dev/null &
echo $! > "$KURABU_VERIFY_RUN_DIR/pids/api"
cd "$REPO_ROOT"
```

`pnpm start` is `node` on `build/start.js` with `tsconfig-paths` and `ts-node/register`, with cwd `apps/api`. Ready in the log means all of these lines exist:

- `Environment variables are valid`
- `Databases initialized with db version`
- `Example server started on port: ` followed by `$KURABU_API_PORT`

And `SequelizeMeta` contains exactly these names, which are the files in `apps/api/src/database/migrations/`:

- `00000001-create_user.js`
- `00000002-rename_verif_attempt_count.js`
- `00000003-rename_ids.js`

Poll that query. The listen line and `Checking migrations` can appear first.

Liveness, which does not prove the database:

```bash
curl -fsS "http://127.0.0.1:${KURABU_API_PORT}/kurabu-verify-health"
```

The catch-all in `ExampleServer.start` returns `Example server started on port: <port>` for an unknown GET path. `/documentation/` is the docs page. `/api-docs/swagger` is Swagger UI. Neither is the readiness check.

### 6. Point the app at the API

`apps/app/src/config/Config.ts` reads `apps/app/config.json` and builds the base URL as `scheme://domain` plus `root`. The committed file is:

```json
{
    "api": {
        "domain": "prod.kurabu.moe",
        "scheme": "https",
        "root": ""
    }
}
```

That is `https://prod.kurabu.moe`. Production is a shared server. Do not drive a verification run against it.

Copy the committed file to `$KURABU_VERIFY_RUN_DIR/config.json.orig` before editing. Point this run at the local API:

```json
{
    "api": {
        "domain": "127.0.0.1:15000",
        "scheme": "http",
        "root": ""
    }
}
```

Use the actual `$KURABU_API_PORT` in `domain`. Metro bundles this JSON from source. Edit it before starting Metro. Restore the original in cleanup even when the run fails. Do not commit the edit.

`127.0.0.1` on the emulator is the emulator itself. After the emulator is up, `adb reverse` makes the emulator's `127.0.0.1` the host:

```bash
adb -s "$SERIAL" reverse "tcp:${KURABU_API_PORT}" "tcp:${KURABU_API_PORT}"
```

`postVerify.ts` already treats an Expo URL starting with `exp://1` as the emulator localhost case. Without `adb reverse`, the other host address from the emulator is `10.0.2.2`. Prefer reverse so `config.json` stays on `127.0.0.1`.

### 7. Emulator and Expo Go

`rafaeltab` is a member of group `kvm` in `/etc/group`. A shell started before that membership does not list `kvm` in `id -nG`. If `id -nG` does not contain `kvm`, start the emulator through `sg kvm -c`.

```bash
EMU_BIN="$ANDROID_SDK_ROOT/emulator/emulator"
if id -nG | tr ' ' '\n' | grep -qx kvm; then
  setsid "$EMU_BIN" -avd "$KURABU_AVD" -no-window -gpu "$KURABU_EMULATOR_GPU" \
    -no-audio -no-boot-anim -no-snapshot-save \
    > "$KURABU_VERIFY_RUN_DIR/emulator.log" 2>&1 < /dev/null &
  echo $! > "$KURABU_VERIFY_RUN_DIR/pids/emulator"
else
  setsid sg kvm -c "exec $(printf '%q' "$EMU_BIN") -avd $(printf '%q' "$KURABU_AVD") -no-window -gpu $(printf '%q' "$KURABU_EMULATOR_GPU") -no-audio -no-boot-anim -no-snapshot-save" \
    > "$KURABU_VERIFY_RUN_DIR/emulator.log" 2>&1 < /dev/null &
  echo $! > "$KURABU_VERIFY_RUN_DIR/pids/emulator"
fi
printf '%s\n' yes > "$KURABU_VERIFY_RUN_DIR/we-started-emulator"
```

Wait until a new `emulator-*` serial exists. Write it to `$KURABU_VERIFY_RUN_DIR/adb.serial`. Then:

```bash
SERIAL="$(cat "$KURABU_VERIFY_RUN_DIR/adb.serial")"
adb -s "$SERIAL" wait-for-device
adb -s "$SERIAL" shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done'
adb -s "$SERIAL" install -r "$EXPO_GO_APK"
adb -s "$SERIAL" shell pm path host.exp.exponent
adb -s "$SERIAL" reverse "tcp:${KURABU_API_PORT}" "tcp:${KURABU_API_PORT}"
```

`pm path host.exp.exponent` must print a path. That application id is the one in the APK manifest.

### 8. Metro

From `apps/app`, with Node 18:

```bash
cd apps/app
setsid nohup mise exec node@18 -- npx expo start > "$KURABU_VERIFY_RUN_DIR/metro.log" 2>&1 < /dev/null &
echo $! > "$KURABU_VERIFY_RUN_DIR/pids/metro"
```

`npx expo start` is the Metro command. The package script `start:dev` is `expo start` and is the same intent. Do not use `pnpm dev` or `pnpm start` here: `dev` is `expo start --android`, and `start` is `expo start --dev-client`.

On Expo SDK 46 the ready line is `Waiting on http://localhost:19000`. It does not print an `exp://` URL. Reverse `19000` and `8081`, then open `exp://127.0.0.1:19000`:

```bash
adb -s "$SERIAL" reverse tcp:8081 tcp:8081
adb -s "$SERIAL" reverse tcp:19000 tcp:19000
adb -s "$SERIAL" shell am start -a android.intent.action.VIEW -d "exp://127.0.0.1:19000"
```

A live open of that URL reached the Login screen (`Email`, `Password`, `Login`, `Sign up`). Expo also prints that some packages are a patch version off (`expo-linking`, `expo-updates`, `react-native`, `react-native-reanimated`). The bundle still completed. Do not upgrade those packages as part of verification.

The app is usable when the UI shows the Login screen (placeholders `Email` and `Password`, buttons `Login` and `Sign up`) or, if a token is already in Expo secure store, the drawer header `Kurabu`. A splash with only the auth background is `PreLogin` (`AuthStack` initial route). It should leave that route by itself. If it is still there after the bundle loads, the run is not ready.

### Seed user

`scripts/seed-local-user.sh` loads that snapshot. The command, the seeded fast path, and the lock are in [seed.md](seed.md).

`KURABU_SEED_SNAPSHOT` defaults to `$HOME/.config/kurabu/seed/users-tokens.sql` (mode `600`, directory mode `700`). It is `pg_dump --data-only` of `"Users"`, `"Tokens"`, and `"SequelizeMeta"`. The Kurabu email and password for that row are in `$HOME/.config/kurabu/seed/register-creds`, not in the repo and not in the MAL password file. The Login screen wants those Kurabu credentials. The Login help text says not to use MyAnimeList credentials there.

The MyAnimeList username is `ZeroTwoRafaeltab`. On zerotwo the password file is `$KURABU_MAL_PASSWORD_FILE` (`$HOME/.config/kurabu/mal-test-password`). Type the username, not the account email (MAL fails silently on the email). Type the password with `adb -s "$SERIAL" shell input text "$(cat "$KURABU_MAL_PASSWORD_FILE")"` only on the real MAL sign-in form. If the file contains characters `adb shell input text` mangles (`space`, `&`, quotes, `%`, `<`, `>`, `|`, `;`, `(`, `)`, `$`, backslash), escape them in a pipeline and judge success by the page changing. Never `set -x` around that command, and never write the password into the repo, the evidence notes, or Metro/API logs.

A linked run sources `$KURABU_MAL_CLIENT_ENV` into the API only. `LOCALMODE=1` sends redirect URI `http://localhost:15000/authed`. `adb reverse tcp:15000 tcp:15000` makes that URI on the emulator reach this API. Do not change the MAL application's redirect settings. If MAL rejects that redirect, stop, quote MAL's message and this redirect URI, and leave the stack running. Do not capture the authorize page: no screenshot, no screen recording, and no saved hierarchy while Chrome is in front, because the address bar contains the client id.

After consent, `"Tokens".token` and `"Tokens".refreshtoken` are non-null, and `"Tokens".verifier` and `"Tokens".redirect` are cleared. Confirm that with `IS NOT NULL` only. The app then reaches `Loggedin` and the drawer. Home shows `Currently Airing`. Search for `Cowboy Bebop` shows `Search results for: Cowboy Bebop`. Ranking shows `Top Overall Rankings`. The list screen shows `+status: watching` and then the user's rows. Chrome's accessibility tree often hides the MAL form; the password is still entered with `adb shell input text "$(cat "$KURABU_MAL_PASSWORD_FILE")"` after the password field has focus. Do not press BACK on that page; it leaves Chrome.

One seeded MAL account cannot safely back two refreshes at once. MAL rotates the refresh token. `scripts/seed-local-user.sh` holds an exclusive `flock` on `$KURABU_SEED_DIR/.seed.lock` for the whole load and refresh, and the run that refreshes writes the new tokens back into that snapshot. A second account is another `KURABU_SEED_DIR`. See [seed.md](seed.md).

When the script reports the user and tokens present, skip registration and the MAL connect and log in through the Login screen with `register-creds`. The registration path below stays for a rejected refresh token. Expo secure store keys are `token` and `registerToken` (`Authentication.ClearStorage`). A fresh emulator does not have them.

Registration details are in `features/login.md`. The code screen is reachable on this API when `LOCALMODE` is set and `SENDGRID_API_KEY` does not start with `SG.`: `MailServiceProvider` skips the send and leaves `Users.verifCode` populated. Read that code from the local database and type it with `adb shell input text`. Do not use raw digit keyevents; on the numeric pad they submitted a different code. The cells are `TextView`s around y=1339 on a 1080x2340 emulator. Tapping the leftmost cell and then `input text` of the six digits submitted and moved the auth machine to `open URL`.

## Doctor

Run this before driving, and again whenever the app, API, or emulator looks wrong. It only reads. It does not start or kill processes.

```bash
KURABU_VERIFY_RUN_DIR="$KURABU_VERIFY_RUN_DIR" .cursor/skills/verify-kurabu/doctor.sh
```

It exits 0 only when all of the following are true:

- `mise exec node@18` prints `v18.*` and `mise exec java@17` prints version 17
- `pnpm --version` is `8.x` (`8.15.9` from `packageManager`)
- the API pid from this run is alive, `api.log` has the three ready lines, and `curl` of `/kurabu-verify-health` returns `Example server started on port: $KURABU_API_PORT`
- `SequelizeMeta` has the three migration names
- the recorded emulator serial is online, `sys.boot_completed` is `1`, and `pm path host.exp.exponent` succeeds
- the Metro pid is alive and `metro.log` contains an `exp://` URL
- `apps/app/config.json` points at `http://127.0.0.1:$KURABU_API_PORT`
- the seed snapshot is either absent (registration path) or present with directory mode `700` and file mode `600`

Anything else means the instance is not worth driving. Fix launch, or run cleanup and start a new `RUN_ID`. Do not drive an emulator, API, or database this run did not start.

## Drive

Harness is `adb -s "$SERIAL"`. Prefer the accessibility dump over coordinates baked into this skill.

```bash
adb -s "$SERIAL" shell uiautomator dump /sdcard/kurabu-verify-uidump.xml
adb -s "$SERIAL" exec-out cat /sdcard/kurabu-verify-uidump.xml
```

Tap the center of the `bounds` on the node whose `text` matches the label in the feature file. Those bounds exist only for the current dump. Type with `adb -s "$SERIAL" shell input text`. Spaces are `%s`. Do not enable `set -x` while typing credentials. Never write a password, the MAL email address, or `api.env` into the repo, the evidence directory, or the proof notes.

`@` in an email: type the local part, then `adb -s "$SERIAL" shell input keyevent 77` (`KEYCODE_AT`), then the domain. If a password character cannot be sent that way, the journey's precondition is unmet. Do not put the password in a file in the repo to work around it.

Drawer labels are the screen names in `apps/app/src/routes/MainDrawer.tsx`: `Main`, `Search`, `Suggestions`, `Ranking`, `Seasonal`, `List`, plus `Discord` and `Logout`. The header title is `Kurabu`. Open the drawer from the dump (the header button beside that title; React Navigation's label in the dump may be `Show navigation menu` or `Open drawer`). Then tap the item text.

Auth stack (`apps/app/src/routes/AuthStack.tsx`): `PreLogin`, `Login`, `Register`, `Verify`. Headers are hidden. Login placeholders are `Email` and `Password`. Buttons are `Login` and `Sign up`. Register placeholders are `Email`, `Password`, and `Retype password`. The register screen's prompt above the Login button is the literal text `No Account?`. Verify shows `We've sent you an email with a verification code, please enter it below.` and a `Cancel` control. The code field is 6 digits.

Metro logs `[Auth] State changed to: ` plus the xstate state (`Authentication.ts`). `Loggedin` is the state that swaps in the drawer (`AuthenticationSwitch`).

Feature recipes: [features/README.md](features/README.md).

## Evidence

Write proof under `$KURABU_VERIFY_RUN_DIR/evidence/`. Cleanup must leave that directory in place. Keep evidence in the local run evidence directory; do not commit it to the PR branch. Publish it for the pull request so it renders on GitHub, pinned to a commit on the pr-evidence branch when that publisher is available. Every journey that opens an anime also screenshots the detail page and the screen after returning with the in-app header back button at the top right (see [features/README.md](features/README.md)); do not use the system BACK key for that return.

For each driven feature, capture the action and the resulting state:

- UI: `adb -s "$SERIAL" exec-out screencap -p > "$KURABU_VERIFY_RUN_DIR/evidence/<feature>-<step>.png"` after the action, and a second screenshot of the resulting screen. A single final frame is not enough.
- Hierarchy: the uiautomator XML for the resulting screen, beside the screenshot.
- API or DB side effect, when the feature changes state: the `curl` body or the SQL row, in a text file next to the screenshots. Do not put passwords, JWTs, or MAL tokens in that file. Redact them.
- Optional recording of one journey:

```bash
adb -s "$SERIAL" shell screenrecord --time-limit 180 /sdcard/kurabu-verify-$RUN_ID.mp4
```

Record the host pid of that `adb shell screenrecord` process in `$KURABU_VERIFY_RUN_DIR/pids/screenrecord`. Stop it by killing that pid, then:

```bash
adb -s "$SERIAL" pull "/sdcard/kurabu-verify-$RUN_ID.mp4" "$KURABU_VERIFY_RUN_DIR/evidence/journey.mp4"
adb -s "$SERIAL" shell rm "/sdcard/kurabu-verify-$RUN_ID.mp4"
```

`screenrecord` caps at 180 seconds. Name the feature id and the entry point in `evidence/NOTES.txt`. A skipped entry point is not verified by a different one.

Mocks: do not stub the API or MAL from inside the app. The disposable Postgres and the dummy SendGrid key are local stand-ins for infrastructure, and the dummy key does not make email verification pass. There is no dry-run mode in the app.

## Cleanup

Kill only the processes this run recorded. Do not `pkill` `node`, `qemu`, `emulator`, `expo`, or `java`.

```bash
KURABU_VERIFY_RUN_DIR="$KURABU_VERIFY_RUN_DIR" .cursor/skills/verify-kurabu/cleanup.sh
```

The script:

1. Kills the recorded `screenrecord` host pid, if any, and pulls a finished mp4 into `evidence/` when the device file is still there.
2. Kills the recorded Metro pid and API pid, including their child processes. `pnpm` and `npx` are not the process bound to the port; killing only the parent leaves Metro on 19000.
3. If `we-started-emulator` is `yes`, runs `adb -s "$SERIAL" emu kill`, then kills the recorded emulator pid if it is still alive.
4. Runs `docker rm -f` on the container name stored in `postgres.container` and nothing else.
5. Copies `config.json.orig` back onto `apps/app/config.json` when the backup exists.
6. Deletes `api.env` and the pid files.
7. Does not delete `$KURABU_VERIFY_RUN_DIR/evidence`.

Run cleanup after a failed launch too, so ports and the AVD are not left busy. Confirm afterward that `evidence/` still exists when a screenshot was captured.

## Helpers

Both scripts are executable and live next to this file. Invoke them with `KURABU_VERIFY_RUN_DIR` set, from the repo root, as shown in Doctor and Cleanup. `doctor.sh` is read-only. `cleanup.sh` tears the run down and keeps `evidence/`.

## Known limitations

SendGrid cannot deliver mail. The account is gone. `MailServiceProvider` still requires `SENDGRID_API_KEY` so the process can start. A dummy key logs `API key does not start with "SG."` and, when `LOCALMODE` is set, `sendHtml` returns without calling SendGrid. The register request can then return the JWT, and the app shows `We've sent you an email with a verification code, please enter it below.` The code is `Users.verifCode`. Without `LOCALMODE`, a failed send throws after the insert, the app stays on `Register page`, and the row is not a completed registration.

The From address the API builds is `verification@` plus `EMAIL_DOMAIN` (`EmailAdressHelper`). With the local env above, that is `verification@kurabu.moe`. That is the product sender, not the agents' mailbox.

Password rules on the register form, from the help tooltip and `passReg` in the command handler: 8–30 characters, one digit, one lowercase, one uppercase, one non-word character.

`requestLogger` prints `req.originalUrl`, and login/register put `email` and `pass` in the query string. `logArg` prints the verify `code`. Redact `api.log` before copying it anywhere. `postRegister` used to `console.info` the whole form event into Metro; that call was removed because it wrote the Kurabu password into `metro.log`.

Dev Metro opens a LogBox when `ErrorManager` calls `console.warn`. That overlay covers the form. Its `Dismiss` node can report bounds `[0,0][0,0]`. Dismiss it, or `am force-stop host.exp.exponent` and open the `exp://` URL again, before the next tap. Type one field, press BACK (`keyevent 4`) so the keyboard is not covering the next field, and check the uiautomator text before tapping the button. An immediate Login tap submits empty fields and raises `MissingFormParameterError`.

MAL linking uses `$KURABU_MAL_CLIENT_ENV` and does not finish if that file is absent. Do not change the MAL app. The authorize page must not be captured. See the seed section.

## What the live run proved

Ran on zerotwo against this worktree. Evidence is in `$HOME/kurabu-evidence/2026-12-12/` (also linked from the run directory's `evidence/`).

Passed:

- Root install and build with Node 18 and Java 17, including the OpenAPI generator.
- Disposable Postgres 14.2, API on port 15000, health body `Example server started on port: 15000`, and the three `SequelizeMeta` names.
- Headless `kurabu31` via `sg kvm` and `-gpu swiftshader_indirect`. Expo Go `host.exp.exponent` installed from the 2.26.3 APK.
- Metro `Waiting on http://localhost:19000`, `adb reverse` of 15000, 8081, and 19000, and `exp://127.0.0.1:19000` opening the Login screen.
- Register form, local mail skip, verify screen, and the six-digit code from `Users.verifCode` moving auth to `open URL`.
- A short `screenrecord` of the earlier login attempt, plus screenshots of login, register, verify, and the Chrome page.

Failed or not reached:

- `login-seed`, home, search, list, and ranking. No MAL access token.
- A later run with `$KURABU_MAL_CLIENT_ENV` loaded only into the API process completed MAL consent. `"Tokens".token` and `"Tokens".refreshtoken` were non-null. Home, search, list, and ranking rendered. The authorize page was not captured.

`start.ts` logs `env port is 15000` whenever the parsed port is 15000, including when `PORT` is set to that value. That warning is not a failed boot.

## Maintenance

When a screen, route, or login string changes, update the feature file in the same change. `/maintain-verification-skill` is the loop for keeping this map honest. Do not add a cadence unless someone asks.

## Pull request evidence

Run this skill, then write the PR body with the `pr` skill and embed the screenshots and recording. `scripts/publish-pr-evidence.sh` publishes them. See [AGENTS.md](../../../AGENTS.md).
