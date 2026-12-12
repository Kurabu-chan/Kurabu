# Kurabu

## Pull requests

Every Kurabu pull request includes its screenshots and recording so they render on GitHub.

Run verify-kurabu (`.cursor/skills/verify-kurabu`), then write the body with the `pr` skill (`.agents/skills/pr`): Summary, Evidence (Before / After), and Merge Danger. Publish the files with `scripts/publish-pr-evidence.sh <evidence-dir>` and paste the markdown it prints.

The script scans the evidence directory for secrets, writes PNGs at most 720px wide, a GIF at about 10 fps and 480px wide, and a reduced mp4. It commits them on the orphan branch `pr-evidence` (so `main` stays small) under a slug of the current branch name, using a temporary worktree. The current checkout is left alone. The push is fast-forward only and authenticates from the repo root (`GH_TOKEN` or mise), so the temporary worktree does not need its own token. Printed URLs use the new commit SHA:

`https://raw.githubusercontent.com/Kurabu-chan/Kurabu/<sha>/<slug>/<file>`

Leave out UI dumps (`*.xml`), `NOTES.txt`, MAL authorize or consent frames, client credentials, the MAL test password, tokens, env screens, and the agents' Gmail address. A throwaway `@example.com` registration address may stay. The MAL username `ZeroTwoRafaeltab` may stay.
