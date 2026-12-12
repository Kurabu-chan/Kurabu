# Home

Home is the `Main` drawer screen. The Anime tab lists currently airing anime under the heading `Currently Airing`. The Manga tab lists popular manga under the heading `Most popular Manga`.

## Sub-features

- `home-anime` shows `Currently Airing` and at least one title.
- `home-manga` shows `Most popular Manga` and at least one title.
- `home-open-detail` opens a title from the airing list. The details headline is that title's name.

## How to get to it (user POV)

- After login, the drawer opens on `Main`.
- From any other drawer screen, open the drawer and tap `Main`.
- On `Main`, tap the `Anime` or `Manga` tab.

## Driving it with adb

Preconditions:

- Doctor exits 0.
- `login-seed` has reached `Loggedin` in this same run. Home calls the API with the user's token, and the API calls MyAnimeList. Without the seed snapshot this precondition is unmet. Do not pass home because the Login screen rendered.

- **Anime tab.** Confirm the header is `Kurabu` and the visible heading is `Currently Airing`. The `Anime` tab is selected. At least one title row is on screen, and no error dialog is up. Screenshot `evidence/home-anime.png` together with the uiautomator dump.
- **Manga tab.** Tap `Manga`. The heading is `Most popular Manga` and at least one title row is visible. Screenshot `evidence/home-manga.png`.
- **Open a title.** Tap the first title row on `Currently Airing` (return to `Anime` first if needed). The details headline equals that row's title text. Metro logs `Showing details for:` followed by the media type and id. Screenshot `evidence/home-detail.png`.
- **Back from detail.** Tap the back button at the top right of the detail page header (left-arrow icon `arrow-alt-circle-left`, placed in `headerRight`). Do not use Android's system BACK key or gesture. The app returns to the previous screen (`Currently Airing`). Confirm that screen is shown in a fresh uiautomator dump. Screenshot `evidence/home-detail.png` (if not already taken) and `evidence/home-detail-back.png`.

## Gotchas

- `Currently Airing` changes with the season. Assert the heading and that a row exists, not a specific series name, unless the screenshot is the detail proof for the row you tapped.
- An error alert with the heading still visible is a failure. The heading is rendered from local state before the request returns.
- `Suggestions` (`Suggestions for you`) is a different drawer item. Do not count it as home.
