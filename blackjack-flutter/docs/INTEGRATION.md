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

Implement `GameHost.getIdToken` with the host's Firebase ID token (`User.getIdToken(forceRefresh)`; it is called on every reconnect and with `forceRefresh: true` after an auth rejection), `buildAvatar` with the platform avatar widget, `onGameFinished` to release/refresh host session state, and leave/return hooks for navigation. Pass the launch URL and values received from the platform; do not hardcode a production URL or numeric game type ID. The backend refuses client-supplied identity that does not match the verified Firebase UID.

The inactivity limit is set by the ElBat7a **backend**, not by the Flutter embed: pass `gameConfig: { "turnTimeoutSeconds": N }` (10–300, default 30) in the signed `initialize` request. The screen shows the countdown from the snapshot's `turnDeadlineMs`. It also shows:

- **OFFLINE** on the seat of a player whose connection dropped.
- **AWAY** on the seat of a player suspended for inactivity, and a Resume playing button when it is this player (development-lobby games only).
- The server's actual error message when a request is refused, e.g. "Player is not part of this match", with Back instead of an endless spinner.

The last one leads back through `GameHost.onReturnToLobby`.

`example_host/` is a minimal second host that does exactly this with its own adapter (`ExampleHost`), theme and navigation, and nothing from the standalone app. Its test opens the screen and checks that Back hands navigation to the host. Use it as the template for ElBat7a's adapter.

`StandaloneGameHost` is deliberately a local development adapter: it returns a `dev:<player-id>` token. The backend accepts that token only when `DEV_AUTH_ENABLED=true` and never in production.

## UI and assets

The table takes visual direction from the dark El-Bat7a loading screen and its red accent, without copying its logo or fonts. Cards are rendered using the [`playing_cards`](https://github.com/bedardjo/playing_cards) Flutter package's default 52-card face and back design, with the backend rank/suit mapped into that package's card model. The dependency and its bundled card artwork are licensed under Apache-2.0; the artwork's upstream source is not stated by the package (see `THIRD_PARTY_NOTICES.md`). Felt and table layout remain native Flutter widgets. The screen is English only and always laid out left to right, whatever the host's locale.

The table animates between snapshots (dealing, the dealer's draws, bets, payouts, gathering and shuffling); the server sends nothing extra for it. Results and buttons wait for the cards. With the system's reduced-motion setting everything appears at once.

Chips are drawn by the package (values 1, 5, 25, 100, 500): each seat shows its balance as chips, and a bet is paid from that pile into the pot in the middle of the table until the hand is settled. The server only tracks amounts; the screen follows each player's chips from one snapshot to the next, so winnings are added to the pile and lost bets leave it. A chip is changed for smaller ones only when the pile cannot pay a bet exactly, and more than ten of one value are changed up. Reopening the table lays out a fresh pile for the current balance. They skip their pop-in animation when the system asks for reduced motion.

Sounds play for bets, the deal and drawn cards. Pass `soundEnabled: false` in `GameLaunchConfig` to follow the host's mute setting; the player can still change it with the speaker button. Browsers block sound until the player has clicked or tapped the page. Licenses: see [`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md).

No card artwork is copied into this repository; Flutter loads the package's declared assets. Platform matches remain one hand per match. Spectating, real-money/platform currency, and rankings are not exposed.

## Development lobby and game modes

The lobby screens (`app/lib/lobby_flow.dart`) belong to the standalone shell only and are not part of the reusable package. They talk to the backend's development-only `/api/dev/lobbies` routes, which do not exist in production. ElBat7a must not use them. It launches the screen with its own lobby's match, as shown above.

Games started from that dev lobby use elimination rules (see `blackjack-backend/docs/GAME_RULES.md`). The screen shows these states:

- **Busted:** "Watch as spectator" or "Leave lobby".
- **Between hands:** Continue marks the player ready, and the next hand waits for every active player.
- **Game over:** a "The winner is …" popup with **Restart** (lobby owner) or **Ready** (others), plus **Leave table**.

Restart/Ready only appear when the snapshot has an `ownerId`, which only dev-lobby games send. In an embedded ElBat7a game, the popup offers just **Leave table**, which calls the host's leave/return hooks. Platform rematches and elimination mode for platform matches are pending a maintainer decision (see `blackjack-backend/docs/INTEGRATION.md`).

Single-player tables from the dev route `POST /api/dev/games` keep the older practice behavior: repeated hands, with a restart to 1,000 chips when fewer than 10 remain.
