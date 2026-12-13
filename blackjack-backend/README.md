# Blackjack backend

Standalone NestJS + Socket.IO service for a single practice Blackjack deal. The dealer and game state are authoritative on this server.

## Local setup

Requires Node.js 22+ and npm.

```sh
cp .env.example .env
npm ci
npm run start:dev
```

Open the standalone app at `blackjack-flutter/app/` in a browser. Enter a player ID and name, create a public lobby, then use a second browser session to refresh the lobby list and join with a different player ID. The lobby creator can start alone against the dealer or with up to the lobby size.

Lobbies are visible only to clients connected to this backend process. They are held in memory and disappear when the backend restarts. They are intended for local development only and are disabled in production.

To create a fixed-roster game from the command line instead, run in another terminal:

```sh
npm run dev:launch -- --players=alice=Alice,bob=Bob
```

The launcher prints a backend game ID for the direct-join development flow. For local-only authentication, `DEV_AUTH_ENABLED=true` accepts `dev:<player-id>`; this mode cannot start in production. To use Firebase locally, set `DEV_AUTH_ENABLED=false`, configure `FIREBASE_PROJECT_ID` and Application Default Credentials, and provide real Firebase ID tokens from the host.

```sh
npm test
npm run build
```

`/health/live` and `/health/ready` are liveness/readiness probes. Initialize with the trusted CLI rather than exposing internal HMAC signing in a client.

## Integration boundary

Request a unique numeric game type ID and deployment URLs from ElBat7a maintainers. Ranked/currency result callbacks, authorized spectator rosters, persistent recovery, and a platform-host integration test are intentionally not enabled. The experience only uses non-transferable table practice chips and does not award real-world money or prizes.
