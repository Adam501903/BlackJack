# Blackjack example host

A minimal second Flutter host that embeds `blackjack_game` with its own theme, navigation and `GameHost` adapter, and nothing from the standalone app. It proves the package integrates the way ElBat7a would embed it (integration guide §10 and §12).

```sh
flutter test
flutter run -d web-server --web-port 8080 \
  --dart-define=BACKEND=http://localhost:3010 --dart-define=GAME_ID=<backend game id> --dart-define=PLAYER_ID=alice
```

Create a game for `GAME_ID` with `npm run dev:launch -- --players=alice=Alice` in `blackjack-backend`. `ExampleHost` uses development `dev:<player-id>` tokens; ElBat7a's adapter returns real Firebase ID tokens instead.
