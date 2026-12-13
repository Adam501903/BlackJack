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

Set a unique player ID and display name, then create a public lobby or join one from the lobby list. Use another browser tab or device with a different player ID to join the same lobby. The lobby creator can start alone against the dealer or with up to the lobby size. The lobby is development-only (disabled in production); ElBat7a uses its own lobbies. For a physical device or another computer on your network, use the development machine's LAN address for both the app and backend URLs instead of `localhost`.

Lobby discovery is scoped to the selected backend and its in-memory development service; it is not a global matchmaking service and lobbies disappear when the backend restarts. To allow other devices on your LAN, use the machine's LAN address for the app and backend, and add the app origin (for example `http://192.168.1.20:5000`) to the backend's `CORS_ORIGIN`. The app's `StandaloneGameHost` uses local-only `dev:<player-id>` authentication. It is not a production login method; `blackjack-backend` rejects it in production. Table chips are practice-only and cannot be exchanged for cash or prizes.

## Checks

```sh
flutter test
flutter analyze
flutter build web
```
