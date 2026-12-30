# Sign in with Google

Built on 2026-12-29 (`Bacon8.Accounts.Google`), and off until its two keys are set: no button shows, and `/auth/google` leads back to the sign-in page. Tried with made-up answers from Google (`test/bacon8_web/google_sign_in_test.exs`), **never
yet with Google itself**.

## What the owner has to do

1. In Google's cloud console, in a project for the site: the consent screen ("Google Auth Platform"), for external users, with the site's name, a support address, and links to the home page, the privacy policy and the terms. **Those two pages have to be
   published first** (`docs/trust-and-safety.md`). Ask for `openid`, `email` and `profile` only.
2. Make a client of the type "Web application". Its authorised redirect address, letter for letter: `https://<the site>/auth/google/callback` (for the development PC, `http://localhost:4000/auth/google/callback`).
3. Put the client's id and secret in `k3s/overlays/prod/secrets.yaml` as `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` (never in git), apply it as for any other secret (`docs/secrets-rotation.md`), restart the site. The migration comes with the release.
4. Try it with your own account first, then publish the consent screen: until then only the test users listed there get through.
5. Google has rules for how the button looks, and gives the picture. Ours is a plain white one that says "Sign in with Google": replace it with Google's before publishing (`auth_live.ex`, `google-sign-in`).

## Whose account it is

The owner's wish: "If an account already is associated with a user's google email, it should be overwritten with the google sign in (I'll take suggestions here if you know better how this should work)." What was built instead of overwriting is **linking**:

| Who comes back from Google | What happens |
|---|---|
| Somebody who came this way before | Signed in. Known by Google's own id (`users.google_sub`), which never changes; an address can |
| The address of an account that confirmed it | Linked and signed in. Characters, coins, purchases, role and password stay; both ways of signing in work |
| The address of an account that never confirmed it | Taken over, for anybody may have typed that address: the password and every sign-in go, and the person chooses the name anew |
| An address nobody has here | A new account: they choose a name and tick "I am 18 or older". Nothing to confirm by mail |
| An account with two-factor on | Its code is asked for, each time, and nothing is linked before it is right |
| A banned or disabled account | Stays out |
| The address of an account, but not surely the same person | "Sign in with its password, then link Google on your profile, under Security" |

The last line covers two cases:

- **The address on the profile was never confirmed.** Until 2026-12-30 the profile page let a person type another address without confirming it, so an account from before may have one. Without this rule somebody could have typed your address there and waited for you to sign in with Google, into an account
  whose password they know. Since then a new address counts only once the code mailed to it was typed in (`Bacon8.Accounts.EmailChange`), and is confirmed with that. `users.confirmed_email` keeps the address that was last confirmed by mail; the migration fills it with the present address of every confirmed account.
- **Google doesn't host the address.** A Google account can be made on any address and outlive it. Google says it vouches for the owner only at `@gmail.com` and for a company's Workspace (`hd` in its answer).

On the profile, under Security, a Google account can be linked and unlinked. Both ask for the password.

## The launchers and the games

They sign in with a password (`/api/auth/login`), as before. An account made with Google has none, but gets one with "Forgot your password?", and then both work. Still to build: a "Sign in with Google" in the launchers, which opens the browser and waits for
its answer.

## How it is kept safe

- The code flow with PKCE, a `state` and a `nonce`, kept in the browser's own session and used once.
- The answer is fetched by the server straight from Google, so its signature isn't checked (OpenID Connect allows that); issuer, audience, time, nonce and "address confirmed" are.
- The last page (`GoogleLive`) knows who it is from a sealed value in the session, good for 15 minutes, never from the form.
- Nothing of Google's is kept but the id: no tokens, no picture, no contacts.
