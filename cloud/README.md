# Guest photo upload service

Cloudflare Worker that lets a guest send one photo from their phone to the iPad's guestbook.
The iPad creates a 10-minute link and shows it as a QR code; the phone uploads to it; the iPad collects the photo and deletes it here.

- `src/index.ts` — routes, the per-link Durable Object, limits, the `moderate()` hook (not connected yet: every photo passes).
- `src/pages.ts` — the phone upload page and the placeholder privacy notice.
- `test/smoke.mjs` — end-to-end checks against a local server.

## Run and test locally

```sh
npm install
npx wrangler dev                      # http://localhost:8787, key from .dev.vars (DEVICE_KEY=…)
npm test                              # in another terminal
npx wrangler dev --var SESSION_SECONDS:3   # then: node test/smoke.mjs --expiry
```

The app only talks to the deployed service (https); the address and key are built into it.

## Deploy

```sh
npx wrangler login
npx wrangler r2 bucket create guest-photo-upload
npx wrangler r2 bucket lifecycle add guest-photo-upload expire-leftovers --expire-days 1
npx wrangler deploy
../scripts/configure_phone_upload.sh https://<worker address>   # new key: set on the Worker and built into the app
```

Rebuild and reinstall the app after running the script. Running it again replaces the key, so older builds stop working.

Before real guests use it: add operator contact details to the privacy page, connect moderation, and move the account to the owner.
