# Blackjack protocol (v1)

The backend uses NestJS HTTP and Socket.IO on the default namespace and `/socket.io` path. HTTP game routes are below `/api/games`. Human clients send a Firebase ID token as `Authorization: Bearer <id-token>` or Socket.IO `auth: { token }`. The local-only `dev:<player-id>` token is accepted only with `DEV_AUTH_ENABLED=true` and is refused when `NODE_ENV=production`.

All commands are validated on the server. `actionId` is unique per game/player and replaying the same ID with a different payload is rejected. Every command carries `expectedRevision`, but it is only enforced for turn actions (see the lobby games section). A successful transition increments the revision once. Socket snapshots are full, player-specific projections.

**Command envelope (adapter note):** socket commands do not repeat `gameId` and `playerId`, unlike the guide's proposed envelope. The player is the verified token identity, and the game is the one the socket joined with `join-game`; a command before `join-game` is refused with `UNAUTHORIZED`. HTTP commands take the game from the path and the player from the bearer token. The success ack is the guide's `{success:true, actionId, revision}`. A reused `actionId` with the same payload returns the recorded revision.

**Token refresh:** the Flutter client asks the host for a token on every (re)connect. If the handshake is refused as `Unauthorized`, it retries once with `getIdToken(forceRefresh: true)` before showing an error.

Routes marked **Development only** (`/api/dev/...`) refuse every request unless `NODE_ENV` is not `production` and `DEV_AUTH_ENABLED=true`. They exist so the standalone app can be tested with several players. ElBat7a must not call them: the platform owns lobbies and launches games only through `POST /api/games/initialize`.

| Direction | Name/path | Request / response |
|---|---|---|
| Platform → backend | `POST /api/games/initialize` | Internal HMAC. `matchId`, `players[{id,name}]`, optional `allowSpectating:false`, optional `gameConfig: { turnTimeoutSeconds?: integer 10–300 }` (default 30; any other key → 409, an out-of-range value → 400). Returns `{success,data:{gameId,matchId}}`. Duplicate equivalent initialization is idempotent; conflicting roster/config returns 409. Returns 503 while the server is shutting down. |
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
| Client → backend | `POST /api/games/:gameId/bet` | `{type:"bet",amount,actionId,expectedRevision,chips?}`. Bet is even, 10–500 chips, within balance. |
| Client → backend | `POST /api/games/:gameId/action` | `{type:"hit"|"stand"|"double"|"split",actionId,expectedRevision}`. |
| Client → server | `join-game` / `reconnect-game` | `{gameId,playerId}`. UID must equal verified socket identity. Ack contains the current snapshot. |
| Client → server | `place-bet` | `{amount,actionId,expectedRevision,chips?}`. `chips` is the chips put down, as counts by value (500, 100, 25, 5, 1), e.g. `{"25":3,"5":5}`; it must add up to `amount` (otherwise 400). Ack returns `{success,actionId,revision}`. |
| Client → server | `game-action` | `{type,actionId,expectedRevision}`. Ack returns `{success,actionId,revision}`. |
| Client → server | `continue-game` | `{actionId,expectedRevision}`. Practice-only. Solo dev tables: starts a fresh single-deck hand, keeping the chip balance. Lobby games: marks the player ready, and the next hand deals once every active player is ready. |
| Client → server | `restart-game` | `{actionId,expectedRevision}`. Solo dev tables only (`POST /api/dev/games`): available below 10 chips, restores the balance to 1000. Rejected in lobby games. |
| Client → server | `resume-game` | `{actionId,expectedRevision}`. Lobby games: a player suspended for inactivity takes their seat back. Does nothing if they are not suspended. |
| Client → server | `leave-game` | `{gameId}`. Platform matches and solo dev tables: abandons the unfinished deal for everyone. Lobby games: kicks only the leaver (see below). Ack `{success,...}`. Disconnect alone never abandons. |
| Client → server | `rematch` | **Development lobby games only.** `{gameId}` after game over. Owner = Restart, others = Ready. Ack `{success:true,lobby}` or `{success:false,message}`. |
| Server → client | `game-state-sync` | Full snapshot projected for that socket's verified player. |
| Server → client | `game-ended`, `player-exited`, `redirect-to-lobby` | Terminal snapshot and explicit exit/navigation signals. `player-exited` is `{playerId, reason}`, with reason `ABANDON` (left). It goes to the removed player's sockets, which then get no more updates for that game. |
| Server → client | `player-disconnected` / `player-reconnected` | `{playerId}`. Sent to the table when a player's last socket for the game drops, and when they join again. Neither a disconnect nor the AFK timeout removes a player. The `join-game` ack also lists `offlinePlayerIds`. |
| Server → client | `action-accepted` / `move-error` | Acknowledgement or stable rejection with `actionId`. |

### Errors

Every socket request is acknowledged. A rejected one returns `{success:false, code, message, actionId?}`, and game commands also emit the same payload as `move-error`. Codes:

| Code | Meaning |
|---|---|
| `INVALID_REQUEST` | Malformed payload (400) |
| `UNAUTHORIZED` | Not authenticated, identity mismatch, or command before `join-game` (401) |
| `FORBIDDEN` | Not a member of the game, kicked, or not allowed (403) |
| `NOT_FOUND` | Unknown game or lobby, e.g. after a backend restart (404) |
| `STALE_REVISION` | A turn action was sent for an outdated revision; wait for the next snapshot (409) |
| `CONFLICT` | Not allowed in the current state (409) |
| `RATE_LIMITED` | Too many requests (429): more than 10 joins per minute, or 40 commands per 10 s, on one socket |
| `UNAVAILABLE` | Shutting down (503) |
| `INTERNAL` | Unexpected failure. Details are logged, never sent. |

`join-game` returns the snapshot on success, or the failure shape above. Socket payloads are limited to 16 KB. A private dev lobby refuses passcode attempts (HTTP 429) for the rest of the minute after 5 wrong codes.

### Fixtures

`docs/fixtures/` holds real wire JSON generated from game states with a fixed deck and clock: betting, a player's turn, the reconnect ack, a finished platform match, a finished lobby hand, a lobby game over, and an error ack. `test/fixtures.spec.ts` fails if they drift from what the server sends; regenerate them with `UPDATE_FIXTURES=1 npm test`. The Flutter package decodes all of them in its tests. Spectator snapshots have no fixture because spectating is not enabled.

### Inactivity (AFK) timeout

The backend owns the deadline. Snapshots carry `turnDeadlineMs` (absolute server epoch ms) while the table is waiting on someone, and clients show the countdown from `serverTimeMs`.

- **Who is due:**
  - `BETTING`: every active player who hasn't bet.
  - `PLAYING`: the current player.
  - `COMPLETE` (lobby games only): every active player who hasn't pressed Continue.
- **Never due:** a practice table that started with one player (solo against the dealer) has no limit, and its snapshots carry no `turnDeadlineMs`. A table that started with more players keeps the limit even when one is left, and so do one-player platform matches, so an abandoned one still ends and releases its session.
- **Limit:** `turnTimeoutSeconds`, default 30. A new game's first deadline gets 30 s extra so players can load the table.
- **Reset:** the deadline restarts on every move in `PLAYING` and at the start of each betting or ready-up phase. Other players acting does not extend an idle player's deadline.
- **On expiry, lobby (elimination) games:** each idle player is **suspended** (`suspended: true` in their player entry). They keep their seat and chips, their unfinished hands stand and are settled, and from then on they are not dealt in or waited for. They stay connected and can send `resume-game` at any time; between hands that restarts the deadline, so they get the full limit. Until then their bets and `continue-game` are refused (409).
  - Suspended players are still in the game, so it does not end while they have chips.
  - If everyone is suspended the table pauses with no deadline. It is dropped, with its lobby, once it has been paused for an hour and another game is created.
  - If the lobby owner is suspended at game over, ownership passes to the earliest joiner who is present, so someone can restart.
- **On expiry, one-deal matches:** a leave would cancel the match, so the server acts for the idle player instead: the minimum bet of 10, or stand.

Snapshot phases are `BETTING`, `PLAYING`, `DEALER`, and `COMPLETE`. Fields include `protocolVersion`, `gameId`, `matchId`, `practiceMode`, monotonic `revision`, `serverTimeMs`, public player hands and chips, dealer up-card (only during play), `self:{playerId,legalActions}`, `gameOver` and, while someone is due to act, `turnDeadlineMs`. Each player entry has `ready`, `out: "busted"` once busted, `suspended: true` while away, and `betChips` (the `chips` sent with the bet) until the next hand. A double or split adds the same chips again. It is for display only; amounts come from `wager` and `chips`. Players who left are omitted. Lobby games also send `winnerId` (when there is one) and `ownerId`. The 52-card deck is never serialized. Platform matches retain one hand per match.

Internal HMAC headers are `x-internal-timestamp` (Unix milliseconds) and `x-internal-signature` (hex HMAC-SHA256 of `${timestamp}.${JSON.stringify(body)}`). Keep the secret on the trusted server, use TLS in deployment, and sign/send the same JSON object representation.

## Game → platform lifecycle reporting

Only matches created through `POST /api/games/initialize` report. Dev-lobby and solo dev tables never do. The base URL is `PLATFORM_URL_DEV`, or `PLATFORM_URL_PROD` when `CURRENT_ENV=prod`, with no `/api` prefix. Every call is a signed internal POST, using the same HMAC as above, and carries an `x-idempotency-key` header.

| When | Platform route | Body |
|---|---|---|
| Every 30 s (`PLATFORM_HEARTBEAT_MS`) while any match is active | `/game-sessions/game-heartbeat/bulk` | `{gameBackendIds:[...]}` (matches not yet `COMPLETE`) |
| A player leaves through `leave-game` (this cancels the match) | `/game-sessions/player-exit` and `/matches/player-exit` | `{userId, reason:"ABANDON"}` and `{userUid, exitReason:"ABANDON", matchId}` |
| A match finishes by play | `/matches/:matchId/finish` | `{results:[{userUid, result:"win"\|"lose"\|"draw", score, placement}], statsAlreadyProcessed:false}` |
| A match ends (finished or cancelled) | `/game-sessions/end` | `{gameBackendId}` |

- **Exits:** ElBat7a's own `internal-abandon` is not echoed back as a player exit. A cancelled match sends no match finish.
- **Results:**
  - `result` comes from net chips: above 0 is a win, below 0 a loss, exactly 0 a draw.
  - `score` is the net chips.
  - `placement` is 1 plus the number of players with a higher net, so ties share a place.
  - No stats are submitted (practice, no ranking), so `statsAlreadyProcessed` is `false`.
- **Delivery:**
  - The outcome is frozen once per match, and each report is a separate job in an in-memory outbox.
  - Network errors, timeouts (5 s), 5xx, 408 and 429 are retried with exponential backoff and jitter (1 s doubling to 5 min, 10 attempts), resending the identical body. A lost response therefore means the platform receives the same report again and must deduplicate it.
  - Any other 4xx, or a match-finish answer without `match`, stops immediately ("exhausted") and is logged.
  - The heartbeat is not queued: the next beat is the retry.
- **Operator endpoints (internal HMAC, signed `{}`):**
  - `POST /api/games/internal/settlements` lists pending and exhausted reports and the delivered count.
  - `POST /api/games/internal/settlements/retry` requeues exhausted reports.
- **Restarts:** the outbox lives in process memory, so undelivered reports are lost on restart, and a count is logged at shutdown. Reconcile from the platform's side.

## Scope limits

Operations: `GET /health/live` is always 200. `GET /health/ready` returns 503 `{ready:false}` once shutdown begins (SIGTERM/SIGINT run graceful shutdown hooks and stop AFK timers).

The initial store is single-process memory and is lost on restart. Development lobbies are visible only to clients using the same backend process; they are not global matchmaking or production lobby infrastructure. Do not deploy multiple replicas or use ranked play until persistence/recovery (including a durable outbox), stats submission and cancellation reconciliation are implemented and tested. Game type ID, deployment URL, authorized spectator list, and platform economy/results policy require maintainer assignment.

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
