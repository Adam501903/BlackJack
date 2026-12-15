# Integration handover

The module is independently runnable and its screen can be embedded through the adapter described in [`blackjack-flutter/docs/INTEGRATION.md`](../../blackjack-flutter/docs/INTEGRATION.md). Request a catalog allocation and deployment values from the ElBat7a maintainer; placeholders below are deliberate and are not usable platform IDs.

```yaml
game:
  slug: blackjack
  display_name: Blackjack
  platform_game_type_id: <assigned-by-maintainer>
  rulebook: docs/GAME_RULES.md
  player_counts: [1, 2, 3, 4, 5]
  teams: false
  score_direction: higher
  rounds_per_match: one_deal (platform matches); elimination multi-hand mode exists only in the development lobby
  config_schema: "gameConfig: { turnTimeoutSeconds?: integer 10-300 }; any other key is rejected"
  config_defaults: { turnTimeoutSeconds: 30 }
capabilities:
  spectators: false
  bots: []
  practice: true
  tournaments: false
backend:
  repository: ./blackjack-backend
  revision: local-workspace
  runtime: Node.js >=22 (tested with 26.15.0)
  install_command: npm ci
  start_command: npm run start
  test_command: npm test
  backend_origin_env: GAME_BACKEND_URL_DEV / GAME_BACKEND_URL_PROD
  platform_base_url_env: PLATFORM_URL_DEV / PLATFORM_URL_PROD (chosen by CURRENT_ENV; required in production)
  initialize_path: /api/games/initialize
  health_paths: [/health/live, /health/ready]
  socket_path: /socket.io
  socket_namespace: /
  protocol_version: 1
  protocol_document: docs/PROTOCOL.md
  persistence: process memory
  restart_policy: cancel volatile instances; no ranked settlement
  scaling_model: single process and single replica only
  settlement_reconciliation: "in-memory outbox with retries; POST /api/games/internal/settlements lists pending/exhausted reports, POST /api/games/internal/settlements/retry requeues them; undelivered reports are lost on restart (count logged)" 
flutter:
  repository: ./blackjack-flutter
  revision: local-workspace
  flutter_version: 3.50.3 (tested)
  dart_version: 3.14.3 (tested)
  package_name: blackjack_game
  exported_entrypoint: lib/blackjack_game.dart
  screen_constructor: BlackjackScreen({required launch, required host})
  standalone_command: cd app && flutter run
  test_command: cd app && flutter test
  supported_platforms: [web]
  orientation: responsive portrait and landscape
  locales: [en]
  host_adapter: docs/INTEGRATION.md in blackjack-flutter
  asset_manifest: THIRD_PARTY_NOTICES.md (own synthesized sounds in packages/blackjack_game/assets/blackjack; card faces/backs come from the playing_cards package, Apache-2.0)
  dependency_setup: packages/blackjack_game/pubspec.yaml and app/pubspec.yaml
verification:
  test_report: CI (.github/workflows/ci.yml) runs npm run lint + npm run build + npm test, and flutter analyze/test/build web for the package, app and example_host
  two_client_demo: automated in test/gateway.spec.ts (signed initialize, two socket clients play a full match, one reconnects midgame); manual steps in README.md
  embedded_host_demo: blackjack-flutter/example_host (own theme, navigation and GameHost adapter; flutter test / flutter run)
  known_limitations:
    - game type ID and production URLs await maintainer assignment
    - no database recovery, ranked results, or platform currency
    - spectator roster integration and platform lobby bot support are disabled
    - English only; no Arabic/RTL text
    - AFK policy is per-turn only (no strike counting); a disconnected player keeps their seat until their turn times out
    - lifecycle reports are tested against the local stub only, not the real ElBat7a platform
    - the report outbox is in memory, so undelivered reports are lost on restart
    - no stats submission (practice only)
    - elimination mode, ready-up and rematch exist only in the development lobby
    - web was built and tested; native platform builds need verification
```

## Development lobby (not a platform feature)

The backend includes a small lobby service so the standalone app can be tested with several players. It is **development-only**:

- Its routes are all under `/api/dev/lobbies` and refuse every request unless `NODE_ENV` is not `production` **and** `DEV_AUTH_ENABLED=true`. In a production deployment the lobby does not exist.
- ElBat7a must **not** call these routes or depend on them. ElBat7a owns lobbies, matchmaking, rematches and lobby ownership, and launches games only through the signed `POST /api/games/initialize`. Exposing this lobby to the platform would create the second lobby system the integration guide forbids.
- It is in-memory and visible only to clients of the same backend process.

What it adds, and what that means for integration:

| Feature | Owner | Status for ElBat7a |
|---|---|---|
| Lobby create/join/leave, public/private with 4-digit passcode, ownership passing to the next joiner | Platform | Dev-only stand-in. The platform keeps using its own lobby. |
| Elimination rules: busting out, spectating, winner when one player is left, solo vs dealer, Continue = ready | Game rules | Only for games started from the dev lobby. To offer it on ElBat7a, it would become a `gameConfig` option on `initialize` (e.g. `{ "mode": "elimination" }`). Not implemented: `initialize` rejects any `gameConfig` today. |
| Game-over popup with Restart (owner) / Ready (others) | Platform lobby | Uses the dev lobby through the `rematch` socket event. In an embedded host, snapshots carry no `ownerId`, so the popup shows only **Leave table**. A platform rematch would go through a `GameHost` callback handled by ElBat7a's lobby. Not implemented. |

**Open question for the maintainer:** should elimination mode with multiple hands be a supported `gameConfig` option, or should platform matches stay one hand each? The answer decides whether the last two rows need work.

## Required platform work before release

1. Assign the Blackjack game type ID and register catalog metadata, URL routing, one-to-five seat policy, and practice-only lobby behavior.
2. Ensure lobby configuration disallows simulated player bots and ranked/currency rewards.
3. Configure the production Firebase project, HMAC secret, HTTPS origin, CORS allowlist, and single-replica backend URL.
4. Review the result/cancellation policy and session release behavior with platform maintainers.
5. Confirm the lifecycle contract with the maintainer (see below) and run it against a real platform instance.
6. Add persistence/recovery and a durable outbox before any ranked mode.
7. Validate the package and host adapter in a second ElBat7a host; verify Android/iOS Socket.IO behavior before advertising those platforms.

## Platform reporting: questions for the maintainer

The game reports heartbeat, player exits, match finish and session end as described in `PROTOCOL.md`. These points follow the integration guide where it is explicit, and take the cautious option where it leaves the choice to the maintainer:

1. **Practice results.** No stats are submitted, so match finish sends `statsAlreadyProcessed: false`; the guide allows `true` only after a confirmed stats submission. Does the platform then compute ratings or rewards from `results` itself? If so, practice matches need a flag or a different call.
2. **Cancelled matches.** A player's own leave cancels the match. The game reports both player-exit calls and session end, but no match finish. Is that the cancellation the platform expects?
3. **Deduplication.** Retries resend an identical body with an `x-idempotency-key` header. Does the platform deduplicate match finish and exits by `matchId` and user, or by that header?

