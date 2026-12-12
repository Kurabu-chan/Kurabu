# Kurabu

## Pull requests

Every Kurabu pull request includes its screenshots and recording so they render on GitHub.

Run verify-kurabu (`.cursor/skills/verify-kurabu`), then write the body with the `pr` skill (`.agents/skills/pr`): Summary, Evidence (Before / After), and Merge Danger. Publish the files with `scripts/publish-pr-evidence.sh <evidence-dir>` and paste the markdown it prints.

The script scans the evidence directory for secrets, writes PNGs at most 720px wide, a GIF at about 10 fps and 480px wide, and a reduced mp4. It commits them on the orphan branch `pr-evidence` (so `main` stays small) under a slug of the current branch name, using a temporary worktree. The current checkout is left alone. The push is fast-forward only and authenticates from the repo root (`GH_TOKEN` or mise), so the temporary worktree does not need its own token. Printed URLs use the new commit SHA:

`https://raw.githubusercontent.com/Kurabu-chan/Kurabu/<sha>/<slug>/<file>`

Leave out UI dumps (`*.xml`), `NOTES.txt`, MAL authorize or consent frames, client credentials, the MAL test password, tokens, env screens, and the agents' Gmail address. A throwaway `@example.com` registration address may stay. The MAL username `ZeroTwoRafaeltab` may stay.

## Local seed

A seeded Kurabu user lives outside the repo at `~/.config/kurabu/seed/` (mode `700`). Override the directory with `KURABU_SEED_DIR`. The files are `users-tokens.sql`, `register-creds` (`email=` and `password=`), and `README.txt`, each mode `600`. Never commit, print, or put them in evidence.

`scripts/seed-local-user.sh` replaces `"Users"` and `"Tokens"` in `DATABASE_URL` after the API has applied migrations, and leaves `"SequelizeMeta"` as the API wrote it. It re-hashes the Kurabu password with that API's `PASSWORD_ENCR` (the snapshot's ciphertext belongs to a previous key) and does not write the new hash back. The access token is a MyAnimeList JWT. While `exp` is still in the future the script does not call MyAnimeList. When it has expired, the script logs in to the local API and calls `/anime/ranking`, which is the API's refresh path (`refreshFetch`, then `RefreshWebRequestHandler`). Rotated tokens are written back with a temp file in that directory, mode `600`, then rename. The script prints one status line.

The snapshot directory is the source of truth. The script holds an exclusive `flock` on `.seed.lock` for the whole load and refresh, so two runs cannot rotate the same refresh token. The run that refreshes writes the new tokens; a run that was waiting then loads those. Verify-kurabu's Postgres is a container that run owns. The default host port is `54329`, so a second run cannot bind it. The databases are separate. What is shared is the snapshot. Another `KURABU_SEED_DIR` is another MAL account, for runs that must refresh at the same time.

If the refresh token is rejected, the script does not rewrite the snapshot. Redo the one-time MAL login with verify-kurabu's registration path. See `.cursor/skills/verify-kurabu/seed.md`.
