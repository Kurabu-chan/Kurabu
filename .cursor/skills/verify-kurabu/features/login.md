# Log in

Log in lets a returning Kurabu user open the drawer with the email and password they registered, and lets a new user start registration. Registration is supposed to email a 6-digit code and then open MyAnimeList so the user can link an account. The email step does not work today.

## Sub-features

- `login-form` shows the Email and Password fields and the Login and Sign up buttons.
- `login-seed` signs in with the seeded Kurabu user and lands on the drawer.
- `login-rejected` stays on the login screen when the password is wrong.
- `register-open` opens the registration form from Login.
- `register-mal-link` submits a new account, enters the emailed code, and signs in to MyAnimeList as `ZeroTwoRafaeltab`. The email never arrives.

## How to get to it (user POV)

- Cold start of the app in Expo Go. `PreLogin` is only a background; the auth machine moves to Login when no token is stored.
- On the register screen, tap `Login`. The line above that button reads `No Account?`.
- After `Logout` in the drawer, the app reloads into the auth flow.

## Driving it with adb

Preconditions:

- Doctor exits 0 and the Login screen is visible (`Email`, `Password`, `Login`, `Sign up`).
- `login-seed` needs `scripts/seed-local-user.sh` to have loaded `KURABU_SEED_DIR` into this run's database. Kurabu email and password are `register-creds` in that directory, not in the repo. If the directory is missing, stop `login-seed` and use `register-mal-link`. Do not print the email or password. See [../seed.md](../seed.md).
- The MAL vault item `MyAnimeList (Zero Two test account)` is only for the MyAnimeList page in `register-mal-link`. The username on that page is `ZeroTwoRafaeltab`. Do not type that username into the Kurabu `Email` field. The Login help text says to use the Kurabu registration credentials, not MyAnimeList credentials.
- Do not print the vault password, the seed password, or the seed email in evidence, logs, or the repo.

- **Show the form.** Dump the hierarchy. The nodes include `Email`, `Password`, `Login`, and `Sign up`. Screenshot `evidence/login-form.png`.
- **Reject a bad password.** Tap `Email`, type `not-a-real-user@example.com` (local part, keyevent `77`, then `example.com`), tap `Password`, type `wrong-password`, tap `Login`. The Metro log gains `[Auth] State changed to: Login page` after the attempt, and the drawer title `Kurabu` is absent. Screenshot `evidence/login-rejected.png`. `IncorrectLoginError` is one of the errors the login `ErrorBox` can show.
- **Seed login.** Run `scripts/seed-local-user.sh` first (see [../seed.md](../seed.md)). Tap `Email` and `Password`, enter the `register-creds` values, tap `Login`. Metro logs `[Auth] State changed to: Loggedin`. The header reads `Kurabu`. Open the drawer and confirm the labels `Main` and `Logout`. Screenshot `evidence/login-seed-drawer.png` with the drawer open.
- **Open registration.** From Login, tap `Sign up`. The screen shows `Email`, `Password`, `Retype password`, and a `Sign up` button. Screenshot `evidence/register-form.png`.
- **MAL link.** This journey's passing end state is the verify sentence `We've sent you an email with a verification code, please enter it below.`, then the MyAnimeList authorize page, then the drawer. Submit a new email and a password that meets the on-screen rules (8 or more characters, upper, lower, digit, special). The API inserts a `Users` row and then calls SendGrid. The SendGrid account is gone, so the send fails and the machine returns to `Register page`. Stop and report that failure. Do not mark `register-mal-link` passed because the form was visible or because a `Users` row exists. If a code ever arrives, type the 6 digits, and on the MyAnimeList page fill username `ZeroTwoRafaeltab` and the vault item `MyAnimeList (Zero Two test account)`. The redirect back into the app is a `kurabu://` or `exp://` URL whose path contains `auth/`.

## Gotchas

- `KURABU_SEED_EMAIL` and `KURABU_SEED_PASSWORD` are the Kurabu account. The vault item is the MyAnimeList account. Mixing them fails login and does not prove the seed.
- A fresh emulator has an empty Expo secure store, even after the database snapshot is loaded. The Login form is still required.
- Signup writes the user before it sends mail. A failed send can leave a row. That row is not a completed registration.
- The verify screen is unreachable while SendGrid cannot send. Do not change the recipe so that staying on Register counts as success.
- `adb shell input text` mishandles some password characters. If the seed password cannot be entered, report the precondition instead of storing the password in the repo.
- Dismiss the dev LogBox before the next tap. Press BACK between fields so the keyboard does not eat the next tap. Confirm the email text in a dump before submitting.
- The verify cells do not submit the database code if you send digit keyevents. Use `adb shell input text` with the six digits from `Users.verifCode`.
- After a successful code, Chrome may show `https://myanimelist.net requires a username and password`. That is HTTP basic auth from a rejected client id, not the MAL form. Do not type `ZeroTwoRafaeltab` or the MAL password file into it.
- Help on Login is the `help` icon, title `Login help`. Help on Register is the same icon, title `Register help`.
