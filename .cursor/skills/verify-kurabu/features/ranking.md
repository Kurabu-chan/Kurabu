# Ranking

Ranking shows MyAnimeList's top list for the signed-in user. Both tabs use the heading `Top Overall Rankings`. The screen loads that ranking when it opens.

## Sub-features

- `ranking-anime` shows `Top Overall Rankings` on the Anime tab with at least one row.
- `ranking-manga` shows the same heading on the Manga tab with at least one row.
- `ranking-open-detail` opens the first anime row. The details headline equals that row's title.

## How to get to it (user POV)

- Open the drawer and tap `Ranking`.
- Switch the `Anime` or `Manga` tab. Each tab loads its own ranking.

## Driving it with adb

Preconditions:

- Doctor exits 0.
- `login-seed` has reached `Loggedin`. Ranking calls the API with the user token. If the seed snapshot is unset, stop.

- **Anime ranking.** Open the drawer and tap `Ranking`. The heading is `Top Overall Rankings`, the `Anime` tab is showing, and at least one title row is visible. Screenshot `evidence/ranking-anime.png`.
- **Open the first row.** Tap the first title. The details headline matches the row text you tapped. Metro logs `Showing details for:`. Screenshot `evidence/ranking-detail.png`.
- **Back from detail.** Tap the back button at the top right of the detail page header (left-arrow icon `arrow-alt-circle-left`, placed in `headerRight`). Do not use Android's system BACK key or gesture. The app returns to the previous screen (`Top Overall Rankings`). Confirm that screen is shown in a fresh uiautomator dump. Screenshot `evidence/ranking-detail.png` (if not already taken) and `evidence/ranking-detail-back.png`.
- **Manga ranking.** Tap `Manga`. The heading is still `Top Overall Rankings` and at least one row is visible. Screenshot `evidence/ranking-manga.png`.

## Gotchas

- Home's anime heading is `Currently Airing`, and home's manga heading is `Most popular Manga`. Those are not ranking.
- The ranking picker items (`All`, `Airing`, `Upcoming`, and the rest) are commented out in the screen source. Do not look for that picker. The loaded ranking value in code is `all`, and the visible heading stays `Top Overall Rankings`.
- A heading with an error dialog is a failure.
