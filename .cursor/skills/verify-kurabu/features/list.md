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
- `login-seed` has reached `Loggedin`. The watching list is whatever that user's MyAnimeList returns for status `watching`. An empty watching list is not a pass.

- **Anime list.** Open the drawer and tap `List`. Before saving a screenshot, take a fresh uiautomator dump and confirm this is the List page. List is identifiable by its own content: the heading `Your anime list`, or the filter chips `+status: watching` and `+sort: status`, or the search field `Search for an anime title`. `Top Overall Rankings` means the screen is still Ranking. Do not save that dump as list evidence. `ListScreen` calls `changeActivePage("Ranking")` internally; the visible dump is what counts, not that internal name.
  - When the dump shows `Your anime list` and a title row, screenshot `evidence/list-anime.png` only after that check. The row text is the watching title.
  - When the watching list is empty, the List page keeps a loading spinner: the filter chips stay visible, there is no `Your anime list` heading, and there are no rows. That is GitHub issue #194. Screenshot that spinner as `evidence/list-anime.png` after the dump check. In `evidence/NOTES.txt` write `List page stuck on spinner with empty watching list (issue #194)`. Report list as blocked by #194. Do not add list entries to work around it.
- **Open that title.** Only when the dump has an anime row. Tap that row. The details headline is the same text. Metro logs `Showing details for:`. Screenshot `evidence/list-detail.png`. If there are no anime rows, this step cannot run from the list. Say so in `evidence/NOTES.txt` and report it. Do not open a detail from another journey and save it as list evidence.
- **Back from detail.** Only after the list itself opened the detail. Tap the back button at the top right of the detail page header (left-arrow icon `arrow-alt-circle-left`, placed in `headerRight`). Do not use Android's system BACK key or gesture. The app returns to the previous screen (`Your anime list`). Confirm that screen is shown in a fresh uiautomator dump. Screenshot `evidence/list-detail.png` (if not already taken) and `evidence/list-detail-back.png`. If the list step is blocked by #194, this step does not run. Say so in `evidence/NOTES.txt`.
- **Manga list.** Tap `Manga`. The heading is `Your manga list`. Screenshot `evidence/list-manga.png`. A manga title is required only when the snapshot names `KURABU_SEED_MANGA_TITLE`. If that placeholder is unset, record the manga list as not verified rather than passing on the heading alone.

## Gotchas

- `ListScreen` calls `changeActivePage("Ranking")` when it focuses. Ignore that internal name. The visible screen content is what counts. List shows `Your anime list`, or the chips `+status: watching` and `+sort: status`, or the field `Search for an anime title`. `Top Overall Rankings` is Ranking.
- Check the screenshot against that fresh dump before naming it `list-*.png`. A Ranking screen must never be saved as list evidence. PR #192 run-2 saved `09-list.png` of `Top Overall Rankings` under a list name.
- The list request uses status `watching` and sort `status`. A title that is only on a different MAL status will not show. The snapshot note has to name a watching title.
- Do not create a list entry through an unpublished API call and then call this verified. Add or remove is not this feature.
