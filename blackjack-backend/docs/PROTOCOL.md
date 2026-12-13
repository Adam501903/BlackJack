# Blackjack protocol (v1)

The backend uses NestJS HTTP and Socket.IO on the default namespace and `/socket.io` path. HTTP game routes are below `/api/games`. Human clients send a Firebase ID token as `Authorization: Bearer <id-token>` or Socket.IO `auth: { token }`. The local-only `dev:<player-id>` token is accepted only with `DEV_AUTH_ENABLED=true` and is refused when `NODE_ENV=production`.

All commands are validated on the server. `actionId` is unique per game/player and replaying the same ID with a different payload is rejected. Commands require the current `expectedRevision`; a successful transition increments the revision once. Socket snapshots are full, player-specific projections.

| Direction | Name/path | Request / response |
|---|---|---|
| Platform → backend | `POST /api/games/initialize` | Internal HMAC. `matchId`, `players[{id,name}]`, optional `allowSpectating:false`, optional empty `gameConfig`. Returns `{success,data:{gameId,matchId}}`. Duplicate equivalent initialization is idempotent; conflicting roster/config returns 409. |
| Standalone shell → backend | `POST /api/dev/games` | **Development only** (`NODE_ENV !== production` and `DEV_AUTH_ENABLED=true`): `{playerId,name}` creates a one-player practice table. Refused when development auth is disabled or in production. Never use as a platform launch route. |
| Platform → backend | `POST /api/games/:gameId/internal-status` | Signed `{}`. Returns `{success,rejoinable,gameEnded}`. |
| Platform → backend | `POST /api/games/:gameId/internal-abandon` | Signed `{playerId,reason}`. Cancels the unfinished deal, refunds locked wagers, and asks the host to redirect. |
| Platform → backend | `DELETE /api/games/:gameId` | Signed `{}`; idempotent rollback. |
| Client → backend | `GET /api/games/:gameId/state` | Authenticated player snapshot, membership checked. |
| Client → backend | `GET /api/games/:gameId/spectator-state` | Authenticated; denied because spectator rosters are not yet integrated. |
| Client → backend | `POST /api/games/:gameId/bet` | `{type:"bet",amount,actionId,expectedRevision}`. Bet is even, 10–500 chips, within balance. |
| Client → backend | `POST /api/games/:gameId/action` | `{type:"hit"|"stand"|"double"|"split",actionId,expectedRevision}`. |
| Client → server | `join-game` / `reconnect-game` | `{gameId,playerId}`. UID must equal verified socket identity. Ack contains the current snapshot. |
| Client → server | `place-bet` | `{amount,actionId,expectedRevision}`. Ack returns `{success,actionId,revision}`. |
| Client → server | `game-action` | `{type,actionId,expectedRevision}`. Ack returns `{success,actionId,revision}`. |
| Client → server | `continue-game` | `{actionId,expectedRevision}`. Practice-only; starts a fresh single-deck hand while retaining the chip balance. |
| Client → server | `restart-game` | `{actionId,expectedRevision}`. Practice-only; available when the player has fewer than 10 chips and restores their balance to 1000. |
| Client → server | `leave-game` | `{gameId}`; verified player deliberately abandons the unfinished practice deal and gets an exit acknowledgement. Disconnect alone never abandons. |
| Server → client | `game-state-sync` | Full snapshot projected for that socket's verified player. |
| Server → client | `game-ended`, `player-exited`, `redirect-to-lobby` | Terminal snapshot and explicit exit/navigation signals. |
| Server → client | `action-accepted` / `move-error` | Acknowledgement or stable rejection with `actionId`. |

Snapshot phases are `BETTING`, `PLAYING`, `DEALER`, and `COMPLETE`. Fields include `protocolVersion`, `gameId`, `matchId`, `practiceMode`, monotonic `revision`, `serverTimeMs`, public player hands and chips, dealer up-card (only during play), and `self:{playerId,legalActions}`. The 52-card deck is never serialized. Practice mode can continue after a completed hand while the player can still bet; it restarts the practice balance once fewer than 10 chips remain. Platform matches retain one hand per match.

Internal HMAC headers are `x-internal-timestamp` (Unix milliseconds) and `x-internal-signature` (hex HMAC-SHA256 of `${timestamp}.${JSON.stringify(body)}`). Keep the secret on the trusted server, use TLS in deployment, and sign/send the same JSON object representation.

## Scope limits

The initial store is single-process memory and is lost on restart. Do not deploy multiple replicas or use ranked play until persistence/recovery, platform result settlement/outbox retries, and cancellation reconciliation are implemented and tested. Game type ID, deployment URL, authorized spectator list, and platform economy/results policy require maintainer assignment.
