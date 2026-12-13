# Flutter integration

The reusable package is `packages/blackjack_game`; the independent developer shell is `app/`. The package does not initialize Firebase, create a `MaterialApp`, own platform navigation, or import ElBat7a services.

## Host setup

Add a path dependency on `blackjack_game`; Flutter resolves the card package's declared assets through pub. Do not copy its artwork into the host project. Open `BlackjackScreen` with a `GameLaunchConfig` and a host implementation:

```dart
BlackjackScreen(
  launch: GameLaunchConfig(
    gameTypeId: assignedGameTypeId,
    matchId: platformMatchId,
    gameId: backendGameId,
    backendOrigin: Uri.parse(gameBackendOrigin),
    viewerId: firebaseUid,
    viewerName: displayName,
    role: GameViewerRole.player,
  ),
  host: ElBat7aBlackjackHost(...),
)
```

Implement `GameHost.getIdToken` with the host's Firebase ID token, `buildAvatar` with the platform avatar widget, `onGameFinished` to release/refresh host session state, and leave/return hooks for navigation. Pass the launch URL and values received from the platform; do not hardcode a production URL or numeric game type ID. The backend refuses client-supplied identity that does not match the verified Firebase UID.

`StandaloneGameHost` is deliberately a local development adapter: it returns a `dev:<player-id>` token. The backend accepts that token only when `DEV_AUTH_ENABLED=true` and never in production.

## UI and assets

The table takes visual direction from the dark El-Bat7a loading screen and its red accent, without copying its logo or fonts. Cards are rendered using the [`playing_cards`](https://github.com/bedardjo/playing_cards) Flutter package's default 52-card face and back design, with the backend rank/suit mapped into that package's card model. The dependency is licensed under Apache-2.0; its default card artwork is bundled by the package and attributed upstream to Wikimedia Commons. Felt and table layout remain native Flutter widgets. The game supports English and Arabic text direction within the screen, and keeps the practice-chip disclaimer visible in both locales.

No card artwork is copied into this repository; Flutter loads the package's declared assets. Practice tables support repeated hands and reset to 1000 practice chips when fewer than 10 remain. Platform matches remain one hand per match. Spectating, real-money/platform currency, and rankings are not exposed.
