# Blackjack backend

Standalone NestJS + Socket.IO service for a single practice Blackjack deal. The dealer and game state are authoritative on this server.

## Local setup

Requires Node.js 22+ and npm.

```sh
cp .env.example .env
npm ci
npm run start:dev
```

In another terminal, with `.env` loaded by the process (Nest reads `.env` via `dotenv/config`):

```sh
npm run dev:launch -- --players=alice=Alice,bob=Bob
```

The launcher prints the backend game ID. In the standalone Flutter shell, click **Create practice table** to start a one-player hand, or enter a game ID from the trusted launcher to join a shared table. For local-only authentication, `DEV_AUTH_ENABLED=true` accepts `dev:<player-id>`; this mode cannot start in production. To use Firebase locally, set `DEV_AUTH_ENABLED=false`, configure `FIREBASE_PROJECT_ID` and Application Default Credentials, and provide real Firebase ID tokens from the host.

```sh
npm test
npm run build
```

`/health/live` and `/health/ready` are liveness/readiness probes. Initialize with the trusted CLI rather than exposing internal HMAC signing in a client.

## Integration boundary

Request a unique numeric game type ID and deployment URLs from ElBat7a maintainers. Ranked/currency result callbacks, authorized spectator rosters, persistent recovery, and a platform-host integration test are intentionally not enabled. The experience only uses non-transferable table practice chips and does not award real-world money or prizes.
