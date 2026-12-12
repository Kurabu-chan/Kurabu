# Search

Search lets a signed-in user look up an anime or manga title and open one result. Submitting the field runs the search. An empty field does nothing.

## Sub-features

- `search-anime` searches `Cowboy Bebop` and shows `Search results for: Cowboy Bebop`.
- `search-manga` searches from the Manga tab. The heading is `Manga search results for: ` plus the query. The field placeholder is the literal `Search for an manga title`.
- `search-empty-submit` leaves the results list absent when the field is empty.
- `search-open-result` opens a result whose details headline matches the tapped title.

## How to get to it (user POV)

- Open the drawer and tap `Search`.
- Stay on `Search` and switch the `Anime` or `Manga` tab.
- Type a title and leave the field so the search runs (`onEndEditing` on the search bar). There is no separate Search button.

## Driving it with adb

Preconditions:

- Doctor exits 0.
- `login-seed` has reached `Loggedin`. Search requests carry the user token. If `KURABU_SEED_SNAPSHOT` is unset, stop and report that precondition.

- **Open search.** Open the drawer, tap `Search`. The Anime tab's field placeholder is `Search for an anime title`. Screenshot `evidence/search-open.png`.
- **Empty submit.** Focus the field, do not type, and send `KEYCODE_ENTER` (`input keyevent 66`). No heading `Search results for:` appears. Screenshot `evidence/search-empty.png`.
- **Anime match.** Tap the field, type `Cowboy Bebop` (`%s` for the space), send `KEYCODE_ENTER`. The heading is `Search results for: Cowboy Bebop` and a row contains `Cowboy Bebop`. Screenshot `evidence/search-anime.png`.
- **Open the result.** Tap the `Cowboy Bebop` row. The details headline is `Cowboy Bebop`. Metro logs `Showing details for:`. Screenshot `evidence/search-detail.png`.
- **Back from detail.** Tap the back button at the top right of the detail page header (left-arrow icon `arrow-alt-circle-left`, placed in `headerRight`). Do not use Android's system BACK key or gesture. The app returns to the previous screen (`Search results for: Cowboy Bebop`). Confirm that screen is shown in a fresh uiautomator dump. Screenshot `evidence/search-detail.png` (if not already taken) and `evidence/search-detail-back.png`.
- **Manga field.** Open the drawer, tap `Search`, tap `Manga`. The placeholder is `Search for an manga title`. Type a manga title the same way. The heading starts with `Manga search results for: `. Screenshot `evidence/search-manga.png`.

## Gotchas

- The manga placeholder is missing the word "a" in the source (`Search for an manga title`). Assert that string, not a corrected one.
- Clearing the field is the close icon on the search bar (`name: "close"`). After a successful search, clearing does not by itself remove the old heading until a new search runs; judge the heading text against the query you submitted.
- Do not assert ranking or home data as search proof.
