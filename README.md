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

2. In another backend terminal, initialize a local match with one to five players:

   ```sh
   npm run dev:launch -- --players=alice=Alice,bob=Bob
   ```

   Copy the printed `Game ID` if you want to join a shared table. Otherwise, use the standalone app's **Create practice table** button to play repeated one-player hands.

3. Run the standalone Flutter shell from `blackjack-flutter/app/`:

   ```sh
   flutter pub get
   flutter run
   ```

   Use `http://localhost:3010`. To join a shared table, enter its printed game ID and a matching player ID (`alice` or `bob`); open a separate app instance for each player. On a physical phone, replace `localhost` with the development machine's reachable LAN address.

## Verification

```sh
cd blackjack-backend && npm test && npm run build
cd ../blackjack-flutter/packages/blackjack_game && flutter test && flutter analyze
cd ../../app && flutter test && flutter analyze && flutter build web
```

See each project's README and docs for authentication, protocol, known integration limits, and maintainer-assigned deployment values. Ranked result settlement, durable recovery, spectator authorization, game type registration, and platform release integration remain to be coordinated before production use.
