# Blackjack for ElBat7a

This workspace contains two independent projects following [GAME_DEVELOPMENT_GUIDE.md](./GAME_DEVELOPMENT_GUIDE.md):

- [blackjack-backend/](./blackjack-backend/): authoritative NestJS rules service and Socket.IO transport.
- [blackjack-flutter/](./blackjack-flutter/): embeddable Flutter game package, standalone development app, and a minimal second host ([example_host/](./blackjack-flutter/example_host/)) proving the package embeds without the standalone app.

The game is a shared dealer table for 1–5 players. It implements single-deck American Blackjack, hits soft 17, 3:2 natural Blackjack, hit/stand/double/split, and split aces. Platform matches are one deal each and report their lifecycle to ElBat7a. Development-lobby tables are multi-hand elimination games, and idle players are suspended, keeping their seat and chips until they rejoin, after an inactivity timeout (30 s by default, configurable by ElBat7a; none when a player starts alone against the dealer). See `blackjack-backend/docs/GAME_RULES.md`. Practice chips are not platform currency, cash, or prizes.

> **Disclaimer:** ElBat7a does not encourage gambling. Any chips won are for in-game play only and have no real-world monetary value.

## Local run

1. Start the backend from `blackjack-backend/`:

   ```sh
   cp .env.example .env
   npm ci
   npm run start:dev
   ```

2. Run the standalone app from `blackjack-flutter/app/`:

   ```sh
   flutter pub get
   flutter run
   ```

   Enter a custom player ID and name, then create a lobby. Open another app session, use a different ID, and join the lobby from the public lobby list. The lobby creator starts the game whenever they like, alone against the dealer or with up to the lobby size. Lobby discovery is limited to clients connected to the same backend process. The lobby is development-only and disabled in production; ElBat7a uses its own lobbies.

   To initialize a fixed roster directly instead, run this from `blackjack-backend/` and share the printed game ID:

   ```sh
   npm run dev:launch -- --players=alice=Alice,bob=Bob
   ```

   The backend defaults to `http://localhost:3010`. On another device, use the development machine's LAN address for both app and backend URLs, and add the app's origin to `CORS_ORIGIN` in the backend `.env`.

## Verification

CI (`.github/workflows/ci.yml`) runs all of this on every push and pull request. Locally:

```sh
cd blackjack-backend && npm run lint && npm run build && npm test     # rules, service, sockets, two-client e2e, platform reporting, fixtures
cd ../blackjack-flutter/packages/blackjack_game && flutter analyze && flutter test
cd ../../app && flutter analyze && flutter test && flutter build web
cd ../example_host && flutter analyze && flutter test && flutter build web
```

`npm test` compiles into `dist-test/`, so it never disturbs a running `npm run start:dev`, which serves from `dist/`. Protocol fixtures live in `blackjack-backend/docs/fixtures/`. The Flutter package decodes every one; regenerate them with `UPDATE_FIXTURES=1 npm test` after a protocol change.

See each project's README and docs for authentication, protocol, known integration limits, and maintainer-assigned deployment values. Stats/ranked submission, durable recovery, spectator authorization, game type registration, and testing against the real ElBat7a platform remain to be coordinated before production use.
