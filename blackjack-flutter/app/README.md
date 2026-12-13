# Blackjack standalone shell

This Flutter app is a local development launcher for the embeddable `blackjack_game` package. It does not own Blackjack rules or production authentication.

## Run a local table

Start `blackjack-backend` using its README, then create a match:

```sh
cd ../../blackjack-backend
npm run dev:launch -- --players=alice=Alice,bob=Bob
```

In another terminal:

```sh
cd blackjack-flutter/app
flutter pub get
flutter run
```

Click **Create practice table** for a one-player hand, or enter the printed game ID and a player ID from the roster to join a shared table. Run another client instance for each additional player. For a physical device, use the development machine's LAN address instead of `localhost`.

The app's `StandaloneGameHost` uses local-only `dev:<player-id>` authentication. It is not a production login method; `blackjack-backend` rejects it in production. Table chips are practice-only and cannot be exchanged for cash or prizes.

## Checks

```sh
flutter test
flutter analyze
flutter build web
```
