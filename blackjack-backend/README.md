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

### Platform reporting and the local platform stub

Matches created through `initialize` (as ElBat7a, or `npm run dev:launch`, does) report their lifecycle to the platform: a heartbeat, player exits, match finish and session end. Dev-lobby and solo dev tables never report. To watch the reports locally, run the stub in another terminal. It listens on port 3000, matching `PLATFORM_URL_DEV` in `.env.example`:

```sh
npm run platform:stub
curl localhost:3000/_stub/calls                                       # what the backend sent, with signature checks
curl -X POST localhost:3000/_stub/mode -d '{"mode":"fail","failFirst":3}'  # fail the next 3 calls
```

Stub modes:

- `ok`: answer normally.
- `fail`: HTTP 500.
- `reject`: HTTP 400.
- `timeout`: answer after 30 s.
- `lose-response`: accept the call, then drop the connection.

`/_stub/*` routes exist only in the stub. Leave `PLATFORM_URL_DEV` empty to turn reporting off.

```sh
npm test
npm run build
```

`/health/live` and `/health/ready` are liveness/readiness probes. Initialize with the trusted CLI rather than exposing internal HMAC signing in a client.

## Integration boundary

Request a unique numeric game type ID and deployment URLs from ElBat7a maintainers. Lifecycle reporting (heartbeat, player exit, match finish, session end) is implemented against the integration guide's contract and tested against the local stub. Ranked/currency stats submission, authorized spectator rosters, persistent recovery, and a test against the real ElBat7a platform are not. The experience only uses non-transferable table practice chips and does not award real-world money or prizes.
