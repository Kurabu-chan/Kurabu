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

`RUN_ID` is the epoch seconds from `date +%s`. One run, one directory.

Two verification runs cannot share `kurabu31`. If `adb devices` already lists an `emulator-*` serial, stop. Do not boot a second emulator and do not kill the one you did not start.

The installed emulator accepts `-no-window`, `-gpu <mode>`, `-no-audio`, and `-no-boot-anim` (`emulator -help`). `emulator -help-gpu` on this SDK names the software renderer `swiftshader` and does not list `swiftshader_indirect`. Keep `swiftshader_indirect` as the zerotwo default. If the process exits immediately and the log says the GPU mode is unknown, relaunch once with `KURABU_EMULATOR_GPU=swiftshader` and record which value actually booted.

## Toolchain

The repo pins Node 18 (`.nvmrc` and `.node-version` contain `18`; `engines.node` is `>=16.0.0 <19`). Expo 46 does not run on Node 19+. Java 17 must be on `PATH` for `@kurabu/api-sdk`, because `openapitools.json` pins openapi-generator `5.4.0`. Yarn is `3.2.4` (`packageManager`).

This repo has no `mise.toml`. A login shell on zerotwo resolves `node` to Node 22 from `~/.local/bin/node`, and `java` is absent until mise activates it. Run every Node or Java command through mise, without a login shell:

```bash
mise exec node@18 java@17 -- node -v    # v18.x
mise exec node@18 java@17 -- java -version
mise exec node@18 java@17 -- yarn --version   # 3.2.4
```

`mise exec node@18 java@17 -- bash -lc 'node -v'` is wrong: the login shell puts Node 22 back first. `JAVA_HOME` is set by `mise exec java@17` for that command only.

`yarn doctor` (`scripts/doctor.ts`) is not this skill's doctor. It looks for an AVD named `kurabu` (the real name is `kurabu31`), expects Yarn 1.22, and checks a Windows turbo path.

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

Write `$KURABU_VERIFY_RUN_DIR/api.env` (mode `0600`) with:

```bash
CLIENT_ID=<MAL client id, or the literal local-verify-client when not linking MAL>
CLIENT_SECRET=<MAL client secret, or the literal local-verify-secret when not linking MAL>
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

A real MAL link or token refresh needs the operator's MAL `CLIENT_ID` and `CLIENT_SECRET` from their secret store. Those values are not in this repo. If they are unset, boot still works for the login screen, and any MAL link step is an unmet precondition. A dummy `SENDGRID_API_KEY` only satisfies `MailServiceProvider`'s constructor. It does not send mail. See Known limitations.

Generate `JWT_ENCRYPTION` and `PASSWORD_ENCR` into `api.env` only. Never print `api.env`, the MAL client secret, a vault password, or a JWT.

### 4. Install and build

`@kurabu/app` has no `build` script. Root `yarn build` (`turbo run build`) compiles the workspaces that define one: `@kurabu/api`, `@kurabu/api-sdk`, `@kurabu/common`, `@kurabu/theme`, `@kurabu/logging`, `@kurabu/env-schema`. The SDK `prebuild` runs `openapi-generator-cli` and downloads generator `5.4.0` on first use, which needs Java 17 and a network. The phone bundle is Metro, not `yarn build`. PR #191 is the fresh-clone `yarn` / `yarn build` fix (merge `3264342`).

```bash
mise exec node@18 java@17 -- yarn install
mise exec node@18 java@17 -- yarn build
```

Run both from the repo root.

### 5. Start the API

Do not use `yarn dev` in `apps/api`. That script is nodemon with `apps/api/util/nodemon.json`, whose `exec` is `set NODE_ENV=development && ts-node ...` (cmd.exe syntax). Do not use root `yarn dev` either: it also starts `@kurabu/app`'s `dev` script, `expo start --android`, which launches an emulator on its own.

```bash
cd apps/api
set -a
# shellcheck disable=SC1091
. "$KURABU_VERIFY_RUN_DIR/api.env"
set +a
mise exec node@18 java@17 -- yarn build
mise exec node@18 java@17 -- yarn start > "$KURABU_VERIFY_RUN_DIR/api.log" 2>&1 &
echo $! > "$KURABU_VERIFY_RUN_DIR/pids/api"
cd "$REPO_ROOT"
```

`yarn start` is `node` on `build/start.js` with `tsconfig-paths` and `ts-node/register`, with cwd `apps/api`. Ready in the log means all of these lines exist:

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
  "$EMU_BIN" -avd "$KURABU_AVD" -no-window -gpu "$KURABU_EMULATOR_GPU" \
    -no-audio -no-boot-anim -no-snapshot-save \
    > "$KURABU_VERIFY_RUN_DIR/emulator.log" 2>&1 &
  echo $! > "$KURABU_VERIFY_RUN_DIR/pids/emulator"
else
  sg kvm -c "exec $(printf '%q' "$EMU_BIN") -avd $(printf '%q' "$KURABU_AVD") -no-window -gpu $(printf '%q' "$KURABU_EMULATOR_GPU") -no-audio -no-boot-anim -no-snapshot-save" \
    > "$KURABU_VERIFY_RUN_DIR/emulator.log" 2>&1 &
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
mise exec node@18 -- npx expo start > "$KURABU_VERIFY_RUN_DIR/metro.log" 2>&1 &
echo $! > "$KURABU_VERIFY_RUN_DIR/pids/metro"
```

`npx expo start` is the Metro command. The package script `start:dev` is `expo start` and is the same intent. Do not use `yarn dev` or `yarn start` here: `dev` is `expo start --android`, and `start` is `expo start --dev-client`.

This skill was not executed against a live Metro, so do not assume a port. Ready means `metro.log` has printed an `exp://` URL. Reverse that port as well as 8081 (Metro's usual bundler port):

```bash
adb -s "$SERIAL" reverse tcp:8081 tcp:8081
adb -s "$SERIAL" reverse "tcp:${EXPO_PORT}" "tcp:${EXPO_PORT}"
```

Rewrite the printed URL's host to `127.0.0.1` and open it in Expo Go:

```bash
adb -s "$SERIAL" shell am start -a android.intent.action.VIEW -d "$EXP_URL"
```

The app is usable when the UI shows the Login screen (placeholders `Email` and `Password`, buttons `Login` and `Sign up`) or, if a token is already in Expo secure store, the drawer header `Kurabu`. A splash with only the auth background is `PreLogin` (`AuthStack` initial route). It should leave that route by itself. If it is still there after the bundle loads, the run is not ready.

### Seed user

Most checks after login are meant to use a copied seed, not a new account. The tooling does not exist yet. Do not invent a script name and do not treat these placeholders as commands.

Planned flow:

1. Once, a person logs into MyAnimeList with the agents' test account and finishes Kurabu's MAL link. The MAL username is `ZeroTwoRafaeltab`. The password is the vault item `MyAnimeList (Zero Two test account)`. The repo must not contain that password, the account's email address, or any mailbox credential. Fill the MAL page from the vault at runtime.
2. That session's database rows and the Kurabu login credentials are stored as a snapshot outside the repo. Copy the snapshot into each worktree's disposable database. The app login is the Kurabu email and password from that snapshot, typed into the Login screen. It is not the MAL username and not the vault password. The Login help text says not to use MyAnimeList credentials on that form.
3. Later runs restore the snapshot into the disposable Postgres (the `Users` and `Tokens` tables from `00000001-create_user.js`, plus `SequelizeMeta`) and log in with the snapshot's Kurabu email and password. Expo secure store keys are `token` and `registerToken` (`Authentication.ClearStorage`). A fresh emulator does not have them, so logging in through the Login screen is required even when the database was restored.

Placeholders, all unset:

- `KURABU_SEED_SNAPSHOT` — path of the snapshot bundle. Not created.
- `KURABU_SEED_EMAIL` — Kurabu login email from that bundle. Not in the repo.
- `KURABU_SEED_PASSWORD` — Kurabu login password from that bundle. Not the MAL vault item. Not in the repo.

There is no `scripts/seed-user`, no snapshot format, and no vault client in this repo. When a mapped journey needs the seed and a placeholder is empty, stop that journey and write the unmet precondition in the proof. Do not skip ahead to a screen that assumes login, and do not call the journey passed.

Registration is a separate journey. It uses the real MAL sign-up and link flow (email verification, then the MAL OAuth page in the browser). That is where `ZeroTwoRafaeltab` and the vault item are typed. See `features/login.md`.

## Doctor

Run this before driving, and again whenever the app, API, or emulator looks wrong. It only reads. It does not start or kill processes.

```bash
KURABU_VERIFY_RUN_DIR="$KURABU_VERIFY_RUN_DIR" .cursor/skills/verify-kurabu/doctor.sh
```

It exits 0 only when all of the following are true:

- `mise exec node@18` prints `v18.*` and `mise exec java@17` prints version 17
- `yarn --version` is `3.2.4`
- the API pid from this run is alive, `api.log` has the three ready lines, and `curl` of `/kurabu-verify-health` returns `Example server started on port: $KURABU_API_PORT`
- `SequelizeMeta` has the three migration names
- the recorded emulator serial is online, `sys.boot_completed` is `1`, and `pm path host.exp.exponent` succeeds
- the Metro pid is alive and `metro.log` contains an `exp://` URL
- `apps/app/config.json` points at `http://127.0.0.1:$KURABU_API_PORT`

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

Write proof under `$KURABU_VERIFY_RUN_DIR/evidence/`. Cleanup must leave that directory in place.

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
2. Kills the recorded Metro pid and API pid.
3. If `we-started-emulator` is `yes`, runs `adb -s "$SERIAL" emu kill`, then kills the recorded emulator pid if it is still alive.
4. Runs `docker rm -f` on the container name stored in `postgres.container` and nothing else.
5. Copies `config.json.orig` back onto `apps/app/config.json` when the backup exists.
6. Deletes `api.env` and the pid files.
7. Does not delete `$KURABU_VERIFY_RUN_DIR/evidence`.

Run cleanup after a failed launch too, so ports and the AVD are not left busy. Confirm afterward that `evidence/` still exists when a screenshot was captured.

## Helpers

Both scripts are executable and live next to this file. Invoke them with `KURABU_VERIFY_RUN_DIR` set, from the repo root, as shown in Doctor and Cleanup. `doctor.sh` is read-only. `cleanup.sh` tears the run down and keeps `evidence/`.

## Known limitations

Signup cannot finish. `StartUserRegisterCommandHandler` inserts the `Users` row and then sends the verification code through SendGrid (`MailServiceProvider`, `@sendgrid/mail`). The SendGrid account is gone, so `sendHtml` fails. The auth machine returns to `Register page` (`authStateMachine.ts` `Register` `onError`). The passing verify screen is the text `We've sent you an email with a verification code, please enter it below.` That screen is unreachable until mail works. A failed attempt may still leave a `Users` row, because the insert happens before the send. On a disposable database that is harmless; it is not a successful registration. Do not weaken this journey into "the form rendered."

The From address the API builds is `verification@` plus `EMAIL_DOMAIN` (`EmailAdressHelper`). With the local env above, that is `verification@kurabu.moe`. That is the product sender, not the agents' mailbox.

Password rules on the register form, from the help tooltip and `passReg` in the command handler: 8–30 characters, one digit, one lowercase, one uppercase, one non-word character.

## What this checkout proved

Checked against the repo and the zerotwo host while writing the skill. Not a live verification run.

Checked:

- PR #191 is the merge at `3264342` (`[fix] Make a fresh clone install and build`). Root scripts `yarn install` (via `yarn`) and `yarn build` exist. `@kurabu/app` has no `build` script. API `dev` uses the Windows `set` command in `nodemon.json`.
- Login, register, and verify strings match `apps/app/src/routes/AuthScreens/`.
- `apps/app/config.json` and `Config.GetApiRoot()` are the API base URL.
- `emulator -list-avds` includes `kurabu31`. The Expo Go APK at the default path has `versionName` `2.26.3` and package `host.exp.exponent`.
- `mise exec node@18` is Node `v18.20.8` and `mise exec java@17` is Temurin 17. The default shell `node` is 22, and `java` is not on `PATH` until mise.
- `id -nG` in the authoring shell did not include `kvm`, while `/etc/group` lists `rafaeltab` in `kvm`.
- `yarn --version` is `3.2.4`. `mise exec node@18 java@17 -- yarn install` completed (warnings only). That install was for the git hook, not a proof that the app launches.

Not run: `yarn build`, Postgres, the API, the health `curl`, the emulator, Expo Go install, Metro, login, any feature drive, screenshots, `screenrecord`, and `cleanup.sh` against a live run. `bash -n` was run on the two helper scripts only.

## Maintenance

When a screen, route, or login string changes, update the feature file in the same change. `/maintain-verification-skill` is the loop for keeping this map honest. Do not add a cadence unless someone asks.
