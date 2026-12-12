# List

List shows the signed-in user's own anime and manga lists. Anime defaults to status `watching`. The headings are `Your anime list` and `Your manga list`.

## Sub-features

- `list-anime` shows `Your anime list` and the anime title the seed snapshot says is on the watching list.
- `list-manga` shows `Your manga list`.
- `list-open-detail` opens one anime row. The details headline matches the row.

## How to get to it (user POV)

- Open the drawer and tap `List`.
- Switch the `Anime` or `Manga` tab.
- Use the field labeled `Search for an anime title` or `Search for a manga title` to filter. The unfiltered watching list is the proof, not the filter.

## Driving it with adb

Preconditions:

- Doctor exits 0.
- `login-seed` has reached `Loggedin`, and `KURABU_SEED_SNAPSHOT` names one anime title that is on that user's watching list (`KURABU_SEED_WATCHING_TITLE`). The snapshot does not exist yet. If `KURABU_SEED_WATCHING_TITLE` is unset, stop. An empty `Your anime list` heading is not a pass: it cannot be told apart from a broken MAL token.

- **Anime list.** Open the drawer and tap `List`. The heading is `Your anime list` and the dump contains `KURABU_SEED_WATCHING_TITLE`. Screenshot `evidence/list-anime.png`.
- **Open that title.** Tap the node whose text is `KURABU_SEED_WATCHING_TITLE`. The details headline is the same text. Metro logs `Showing details for:`. Screenshot `evidence/list-detail.png`.
- **Back from detail.** Tap the back button at the top right of the detail page header (left-arrow icon `arrow-alt-circle-left`, placed in `headerRight`). Do not use Android's system BACK key or gesture. The app returns to the previous screen (`Your anime list`). Confirm that screen is shown in a fresh uiautomator dump. Screenshot `evidence/list-detail.png` (if not already taken) and `evidence/list-detail-back.png`.
- **Manga list.** Tap `Manga`. The heading is `Your manga list`. Screenshot `evidence/list-manga.png`. A manga title is required only when the snapshot names `KURABU_SEED_MANGA_TITLE`. If that placeholder is unset, record the manga list as not verified rather than passing on the heading alone.

## Gotchas

- `ListScreen` calls `changeActivePage("Ranking")` when it focuses. Ignore that internal name. The drawer item the user tapped is `List`, and the heading is `Your anime list`.
- The list request uses status `watching` and sort `status`. A title that is only on a different MAL status will not show. The snapshot note has to name a watching title.
- Do not create a list entry through an unpublished API call and then call this verified. Add or remove is not this feature.
