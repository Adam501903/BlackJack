# Blackjack rules

- **Slug / display name:** `blackjack` / Blackjack.
- **Rulebook source and variant:** common American casino Blackjack conventions, documented as a practice game rather than an offer to gamble.
- **Players:** 1–5 human players at one shared table; one server-controlled dealer. No human-vs-human card comparison.
- **Deck:** each hand starts from one standard 52-card deck, shuffled by the backend with cryptographic randomness, so no card repeats. No jokers. If a long hand (up to 5 players, splits and many hits) uses all 52 cards, a second freshly shuffled deck is opened for the rest of that hand; only then can a card appear twice. The next hand starts again from a single new deck.
- **Setup:** each player starts with 1,000 table-only practice chips. Each chooses an even wager from 10–500. Cards are dealt in seat order, then two to the dealer; only the dealer up-card is visible while player actions are pending.
- **Actions:** hit, stand, double on the initial two cards, and split equal ranks. Splits are limited to four hands. Split aces receive one card each and then stand; aces may not be resplit. A 21 after a split is not a natural Blackjack. No surrender, insurance, side bets, or card counting features are exposed.
- **Dealer:** checks for a natural Blackjack before player decisions. Dealer hits soft 17 and stands on hard 17 or higher.
- **Natural Blackjack:** only an unsplit first two-card 21. Pays 3:2 (bets are even so payout is integral); a natural pushes against dealer natural.
- **Bust and comparisons:** a player bust loses that hand; otherwise compare against the dealer. Dealer bust pays every non-busted hand. Equal totals push.
- **Information:** other players' hands are face-up; the dealer hole card, total, and softness are hidden until all player decisions finish. The full deck and remaining order are never projected.
- **Timing:** a player who is due to act (bet, play their hand, or press Continue between hands in a lobby game) has `turnTimeoutSeconds` to do it, default 30. ElBat7a can set 10–300 per match in `initialize`. A new game's first deadline gets 30 s extra so players can load the table. A practice table that started with one player against the dealer has no time limit; one-player platform matches keep it, so an abandoned match still ends. On timeout, a lobby (elimination) game suspends the idle player: their hands stand, they keep their seat and chips, and the table plays on without them until they rejoin. A one-deal match instead places the minimum bet or stands for them, because a leave there cancels the match for everyone. A dropped connection alone changes nothing: the player keeps their seat and can reconnect, and the timeout applies to them as to anyone else. Reconnect is snapshot-based while the in-memory instance exists.
- **Match length:** depends on the game mode (see below). A platform match is one deal. A development-lobby table is a multi-hand elimination game.
- **Results:** practice chips only; no ElBat7a rating, currency or reward. Net points are final chips minus the starting 1,000. A platform match reports its finish to ElBat7a as win (net above 0), lose (below 0) or draw (0), with the net as score and placement by net, so equal nets share a place. No stats are submitted.
- **Abandonment:** in a platform match, cancels the unfinished hand and returns each locked wager; the platform should treat this as an exit/cancel, not a played result. In an elimination table, the leaver is kicked and the rest keep playing (see below).
- **Configuration:** the only accepted `gameConfig` key is `turnTimeoutSeconds` (integer, 10–300, default 30). Any other key is rejected; there are no rule variants. Spectator access is disabled until the host supplies an authorized spectator roster.
- **Bots:** the dealer is authoritative server logic. No simulated player seats or privileged player bots are supported.

## Game modes

| | Platform match | Development-lobby table (elimination) |
|---|---|---|
| Created by | ElBat7a via signed `POST /api/games/initialize` | The standalone shell's development lobby only (`/api/dev/lobbies`, disabled in production) |
| Players | 1–5 | 1 to the lobby size (2–5 seats) |
| Length | One deal | Hands repeat until the game ends |
| Out of chips | n/a (one deal) | Below the 10-chip minimum bet after a hand, the player is **busted**: they can't bet again and can watch as a spectator or leave |
| Next hand | n/a | Each active player presses Continue (= ready). The next hand deals once every active player is ready |
| Leaving | Cancels the deal for everyone | The leaver is **kicked**: removed from the table and refused if they try to rejoin. An unplayed bet is refunded, unfinished hands stand, the others keep playing |
| Game over | After the deal | Multiplayer: when at most one player is left; that player wins. Solo: when the player busts or leaves; the dealer wins. If everyone busts in the same hand, the dealer wins |
| Rematch | Owned by ElBat7a's lobby | Owner presses Restart (reopens the dev lobby); others press Ready (rejoin it). The owner starts it again |

Elimination is currently **not** available to platform matches: `initialize` rejects any `gameConfig`. Whether it should become a platform option is an open question for the ElBat7a maintainer (see `INTEGRATION.md`).

## Worked sequences

1. **Natural against a non-natural dealer:** the player is dealt A-K, the dealer has 9-7 and draws under soft-17 rules. A 100-chip wager returns 250 total chips to the player's table balance.
2. **Dealer natural:** an unsplit player natural pushes; every other player hand loses. No player action is accepted.
3. **Split and bust:** a player splits 8-8 for two independent 100-chip hands. Each hand is resolved independently; busting one does not end the other.
4. **Double:** after an initial two-card hand, the player adds a matching wager, receives exactly one card, and automatically stands.
5. **Hidden card:** clients receive only the dealer up-card during betting and player turns. The hole card is revealed with the final snapshot.
6. **Elimination, multiplayer:** three players start with 1,000 chips. After a hand, two have fewer than 10 chips and are busted. One player is left, so the game ends and that player is the winner.
7. **Elimination, leaving mid-turn:** it is A's turn when A leaves. A's hand stands, play moves to B, and A disappears from everyone's table. If only B is then left between hands, B wins.
8. **Elimination, solo:** one player plays the dealer. When their chips drop below 10 after a hand, the game ends and the dealer wins. Chips are never refilled in elimination tables.
