# Blackjack for ElBat7a

This workspace contains two independent projects following [GAME_DEVELOPMENT_GUIDE.md](./GAME_DEVELOPMENT_GUIDE.md):

- [blackjack-backend/](./blackjack-backend/): authoritative NestJS rules service and Socket.IO transport.
- [blackjack-flutter/](./blackjack-flutter/): embeddable Flutter game package plus standalone development app.

The game is a shared dealer table for 1–5 players. It implements single-deck American Blackjack, hits soft 17, 3:2 natural Blackjack, hit/stand/double/split, and split aces. Standalone practice tables can continue hands with the current balance, then restart at 1000 practice chips when fewer than 10 remain; platform matches stay one deal per match. Practice chips are not platform currency, cash, or prizes.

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

```sh
cd blackjack-backend && npm test && npm run build
cd ../blackjack-flutter/packages/blackjack_game && flutter test && flutter analyze
cd ../../app && flutter test && flutter analyze && flutter build web
```

See each project's README and docs for authentication, protocol, known integration limits, and maintainer-assigned deployment values. Ranked result settlement, durable recovery, spectator authorization, game type registration, and platform release integration remain to be coordinated before production use.
