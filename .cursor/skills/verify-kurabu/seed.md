# Seeded local user

`scripts/seed-local-user.sh` loads a Kurabu user and MyAnimeList tokens into the database this run owns. The shell holds the lock and runs `scripts/seed-local-user.ts` with ts-node from the repo's Node 18 install. The snapshot is not in the repo.

## Path

`KURABU_SEED_DIR` defaults to `~/.config/kurabu/seed` (mode `700`). Files, each mode `600`:

- `users-tokens.sql` — data-only `pg_dump` of `"Users"`, `"Tokens"`, and `"SequelizeMeta"`
- `register-creds` — `email=` and `password=` for the Kurabu Login screen
- `README.txt`

Never commit, print, or put these in evidence. Another directory in `KURABU_SEED_DIR` is another MAL account.

## Command

After this run's Postgres is up and the API has applied migrations:

```bash
set -a
. "$KURABU_VERIFY_RUN_DIR/api.env"
set +a
scripts/seed-local-user.sh
```

Do not print `api.env`. `DATABASE_URL` selects this run's database. `PASSWORD_ENCR` must be the same value the API process is using: the snapshot's password was encrypted with a previous run's key, so each load re-hashes `register-creds` with this key and does not write that hash back to the snapshot. The API listens on `KURABU_API_PORT` (default `15000`). Load the MAL client env only into that API process. The script prints one line and no credentials, for example `seed loaded: user present, tokens present, access token valid until 2027-01-12, refreshed=no`.

## Refresh

The access token is a MyAnimeList JWT. The script reads `exp` and does not call MyAnimeList while that time is still in the future. When it has expired, the script logs in with `POST /authed/jwt/login` (JSON body, so the request log does not carry the password) and calls `GET /anime/ranking`. That is the API's normal refresh path: `refreshFetch` retries on `invalid_token`, and `RefreshWebRequestHandler` rotates the tokens. The script then writes `users-tokens.sql` via a temp file in the same directory, mode `600`, and rename.

If MyAnimeList rejects the refresh token, the script leaves the snapshot unchanged. Redo the one-time MAL login in this skill: registration, then MyAnimeList as `ZeroTwoRafaeltab`.

## Fast path

When the status line says the user and tokens are present, skip registration and the MAL connect. On the Login screen, use `register-creds`. A fresh emulator has an empty Expo secure store, so the form is still required. Home, search, list, and ranking then run as that user. The registration path in [SKILL.md](SKILL.md) stays available.

## Concurrency

MyAnimeList rotates the refresh token, so two refreshes of the same token invalidate each other. The snapshot directory is the source of truth. The script takes an exclusive `flock` on `.seed.lock` in that directory for the whole load and refresh. The run that refreshes writes the new tokens into the snapshot before it releases the lock. A run that was waiting loads those tokens and, while the new access token is still valid, does not refresh again.

Verify-kurabu's Postgres is a container this run owns. The default host port is `KURABU_PG_PORT` (`54329`). That port is one listener, so a second run cannot bind it. The databases are not shared. The shared thing is the snapshot. Two runs that must refresh at the same time need a second `KURABU_SEED_DIR` and another `KURABU_PG_PORT`.
