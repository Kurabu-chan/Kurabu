# Kurabu verification map

This directory is the maintained source for verifying Kurabu's user-facing behavior. Read this index, then use the matching feature file. The parent [SKILL.md](../SKILL.md) is how the stack is launched, checked, and torn down.

## Baseline preconditions

- One verification run, one `KURABU_VERIFY_RUN_DIR`, one disposable Postgres container, one API on `KURABU_API_PORT`, one Metro, one emulator for AVD `KURABU_AVD` (default `kurabu31`).
- `apps/app/config.json` points at `http://127.0.0.1:$KURABU_API_PORT` for this run only, and `adb reverse` is in place for that port. Restore the committed production URL in cleanup.
- `.cursor/skills/verify-kurabu/doctor.sh` exits 0 before any recipe below.
- Never drive an emulator, API, or database this run did not start. If an `emulator-*` device is already online, do not boot `kurabu31`.
- Login, list, and any MAL-backed list need the seed snapshot. Load it with `scripts/seed-local-user.sh` ([seed.md](../seed.md)). A missing seed directory is an unmet precondition for that fast path, not a skip that still counts as verified. Registration plus the MAL login remains the path when the directory is missing.

## Driving conventions

- Start every recipe from the doctor-clean baseline unless its preconditions say otherwise.
- Drive the device with `adb -s "$SERIAL"`. Find controls in a fresh `uiautomator dump`. Tap bounds from that dump.
- Drawer labels are `Main`, `Search`, `Suggestions`, `Ranking`, `Seasonal`, `List`, `Discord`, and `Logout`. The header title is `Kurabu`.
- Every journey that opens an anime opens its detail page and returns with the header back button at the top right, with screenshots of the detail page and of the screen after going back, and the return must show the previous screen. Do not use Android's system BACK key or gesture for that return.
- Home, search, ranking, and list each have `Anime` and `Manga` tabs.
- Do not open `Discord`. It leaves the app for `https://discord.gg/dSvnuSE7Jg`.
- Do not press `Logout` unless the recipe says so. Logout clears Expo secure store (`token`, `registerToken`) and reloads.
- Treat commands in a feature file as literal. Keep quoted labels unchanged.
- Do not delete `$KURABU_VERIFY_RUN_DIR/evidence` during cleanup.

## Proof and skip reporting

- Capture the user action and the resulting state, not only the final screen.
- UI proof is a screenshot plus the uiautomator XML of the resulting screen, with the header or the screen's own title visible.
- Login proof includes the Metro line `[Auth] State changed to: Loggedin` and the drawer, not only a screenshot of the form.
- A database change needs a second read of the row with secrets redacted. A `Users` row left behind by a failed signup is not proof that signup worked.
- Record the feature id and the entry point in `evidence/NOTES.txt`.
- Report an unreachable path with the command you ran and the unmet precondition. Do not report a skipped entry point as verified through a different path.

## Feature entry contract

Each feature file starts with an H1 and one paragraph, then exactly four H2 sections: `Sub-features`, `How to get to it (user POV)`, `Driving it with adb`, and `Gotchas`.

## Features

- [Log in](./login.md) covers the Kurabu login form, the seed-user session, and the MAL registration link that email verification currently blocks.
- [Home](./home.md) covers the drawer `Main` screen: airing anime and popular manga.
- [Search](./search.md) covers anime and manga search and opening a result.
- [List](./list.md) covers the signed-in anime and manga lists.
- [Ranking](./ranking.md) covers the top rankings for anime and manga.

Drawer entries without a feature file yet: `Suggestions` (heading `Suggestions for you`) and `Seasonal` (season labels `Winter`, `Spring`, `Summer`, `Fall`). They are not verified by home or ranking. Details opened from a result is covered inside search, home, and list, not as its own file.
