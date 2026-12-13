# Blackjack protocol (v1)

The backend uses NestJS HTTP and Socket.IO on the default namespace and `/socket.io` path. HTTP game routes are below `/api/games`. Human clients send a Firebase ID token as `Authorization: Bearer <id-token>` or Socket.IO `auth: { token }`. The local-only `dev:<player-id>` token is accepted only with `DEV_AUTH_ENABLED=true` and is refused when `NODE_ENV=production`.

All commands are validated on the server. `actionId` is unique per game/player and replaying the same ID with a different payload is rejected. Every command carries `expectedRevision`, but it is only enforced for turn actions (see the lobby games section). A successful transition increments the revision once. Socket snapshots are full, player-specific projections.

Routes marked **Development only** (`/api/dev/...`) refuse every request unless `NODE_ENV` is not `production` and `DEV_AUTH_ENABLED=true`. They exist so the standalone app can be tested with several players. ElBat7a must not call them: the platform owns lobbies and launches games only through `POST /api/games/initialize`.

| Direction | Name/path | Request / response |
|---|---|---|
| Platform → backend | `POST /api/games/initialize` | Internal HMAC. `matchId`, `players[{id,name}]`, optional `allowSpectating:false`, optional empty `gameConfig`. Returns `{success,data:{gameId,matchId}}`. Duplicate equivalent initialization is idempotent; conflicting roster/config returns 409. |
| Standalone shell → backend | `POST /api/dev/games` | **Development only** (`NODE_ENV !== production` and `DEV_AUTH_ENABLED=true`): `{playerId,name}` creates a one-player practice table. Refused when development auth is disabled or in production. Never use as a platform launch route. |
| Standalone shell → backend | `GET /api/dev/lobbies` | **Development only**: returns public waiting lobbies for this backend process. |
| Standalone shell → backend | `POST /api/dev/lobbies` | **Development only**: `{playerId,name,maxPlayers,isPrivate?}` creates a visible lobby with 2–5 seats. When `isPrivate` is true, only this response includes a random 4-digit `passcode`. Lobby views include `isPrivate`. |
| Standalone shell → backend | `GET /api/dev/lobbies/:lobbyId` | **Development only**: returns lobby roster and status for lobby polling. |
| Standalone shell → backend | `POST /api/dev/lobbies/:lobbyId/join` | **Development only**: `{playerId,name,passcode?}` joins an open lobby if a seat is available. Private lobbies require the matching `passcode` (otherwise 403). |
| Standalone shell → backend | `POST /api/dev/lobbies/:lobbyId/start` | **Development only**: `{playerId}`; creator starts with 1 to `maxPlayers` players and receives an elimination practice game (solo = player vs dealer). |
| Standalone shell → backend | `POST /api/dev/lobbies/:lobbyId/leave` | **Development only**: `{playerId}` leaves the lobby. If the owner leaves, ownership passes to the earliest-joined remaining player; an empty lobby is deleted. |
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
| Client → server | `continue-game` | `{actionId,expectedRevision}`. Practice-only. Solo dev tables: starts a fresh single-deck hand, keeping the chip balance. Lobby games: marks the player ready, and the next hand deals once every active player is ready. |
| Client → server | `restart-game` | `{actionId,expectedRevision}`. Solo dev tables only (`POST /api/dev/games`): available below 10 chips, restores the balance to 1000. Rejected in lobby games. |
| Client → server | `leave-game` | `{gameId}`. Platform matches and solo dev tables: abandons the unfinished deal for everyone. Lobby games: kicks only the leaver (see below). Ack `{success,...}`. Disconnect alone never abandons. |
| Client → server | `rematch` | **Development lobby games only.** `{gameId}` after game over. Owner = Restart, others = Ready. Ack `{success:true,lobby}` or `{success:false,message}`. |
| Server → client | `game-state-sync` | Full snapshot projected for that socket's verified player. |
| Server → client | `game-ended`, `player-exited`, `redirect-to-lobby` | Terminal snapshot and explicit exit/navigation signals. |
| Server → client | `action-accepted` / `move-error` | Acknowledgement or stable rejection with `actionId`. |

Snapshot phases are `BETTING`, `PLAYING`, `DEALER`, and `COMPLETE`. Fields include `protocolVersion`, `gameId`, `matchId`, `practiceMode`, monotonic `revision`, `serverTimeMs`, public player hands and chips, dealer up-card (only during play), `self:{playerId,legalActions}` and `gameOver`. Each player entry has `ready`, and `out: "busted"` once busted. Kicked players are omitted. Lobby games also send `winnerId` (when there is one) and `ownerId`. The 52-card deck is never serialized. Platform matches retain one hand per match.

Internal HMAC headers are `x-internal-timestamp` (Unix milliseconds) and `x-internal-signature` (hex HMAC-SHA256 of `${timestamp}.${JSON.stringify(body)}`). Keep the secret on the trusted server, use TLS in deployment, and sign/send the same JSON object representation.

## Scope limits

The initial store is single-process memory and is lost on restart. Development lobbies are visible only to clients using the same backend process; they are not global matchmaking or production lobby infrastructure. Do not deploy multiple replicas or use ranked play until persistence/recovery, platform result settlement/outbox retries, and cancellation reconciliation are implemented and tested. Game type ID, deployment URL, authorized spectator list, and platform economy/results policy require maintainer assignment.

### Lobby games (elimination practice tables; development lobby only)

- Games started from a lobby use elimination rules for any player count (1–5). After each round, a player with fewer than 10 chips is **busted** (`out: "busted"`). They can't restart, are skipped for betting and dealing, and can keep spectating or leave.
- `leave-game` **kicks** the player: they disappear from everyone's `players` list, their socket stops getting updates, and `GET state` / `join-game` return 403. An unplayed bet is refunded, any unfinished hands stand, and the others keep playing. The leaver is also removed from the lobby, and ownership passes to the earliest remaining joiner.
- `continue-game` marks `ready: true`. The next hand deals once every active player is ready.
- `expectedRevision` is only enforced for turn actions (`game-action`). Bets, `continue-game` and `restart-game` are per-player commands, so players sending them at the same time don't reject each other.
- **Game over** (`gameOver: true`, `outcome: "Game over"`): in multiplayer, when at most one player is left; in solo, when the player is out. `winnerId` is missing when the dealer wins. Player snapshots of lobby games carry `ownerId`.
- At game over the lobby becomes `ENDED` (not listed, not joinable). Socket `rematch` `{gameId}` acks `{success, lobby}` or `{success:false, message}`:
  - **Owner (Restart):** the lobby goes back to `WAITING`, with the owner plus everyone who already readied. It's listed and joinable again, and only the owner's `start` begins the rematch.
  - **Others (Ready):** queued while `ENDED`, joined directly once `WAITING`, and rejected once the rematch has started.
  - If ownership passes to a player who already readied, the lobby restarts automatically.
- Single-player dev games (`POST /api/dev/games`) and platform matches keep the old behavior: broke solo players can restart, and `leave-game` cancels a platform match.
