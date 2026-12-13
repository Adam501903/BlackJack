# Blackjack rules

- **Slug / display name:** `blackjack` / Blackjack.
- **Rulebook source and variant:** common American casino Blackjack conventions, documented as a practice game rather than an offer to gamble.
- **Players:** 1–5 human players at one shared table; one server-controlled dealer. No human-vs-human card comparison.
- **Deck:** one standard 52-card deck, shuffled by the backend with cryptographic randomness. No jokers.
- **Setup:** each player starts with 1,000 table-only practice chips. Each chooses an even wager from 10–500. Cards are dealt in seat order, then two to the dealer; only the dealer up-card is visible while player actions are pending.
- **Actions:** hit, stand, double on the initial two cards, and split equal ranks. Splits are limited to four hands. Split aces receive one card each and then stand; aces may not be resplit. A 21 after a split is not a natural Blackjack. No surrender, insurance, side bets, or card counting features are exposed.
- **Dealer:** checks for a natural Blackjack before player decisions. Dealer hits soft 17 and stands on hard 17 or higher.
- **Natural Blackjack:** only an unsplit first two-card 21. Pays 3:2 (bets are even so payout is integral); a natural pushes against dealer natural.
- **Bust and comparisons:** a player bust loses that hand; otherwise compare against the dealer. Dealer bust pays every non-busted hand. Equal totals push.
- **Information:** other players' hands are face-up; the dealer hole card, total, and softness are hidden until all player decisions finish. The full deck and remaining order are never projected.
- **Timing:** no turn timeout is enabled in the first version. Reconnect is snapshot-based while the in-memory instance exists.
- **Match length:** one Blackjack deal is one platform match. There are no persistent balances or multi-round chips.
- **Results:** practice chips only; no ElBat7a rating, currency, reward, or ranked result callback is sent by this prototype. Net points are final chips minus the starting 1,000.
- **Abandonment:** cancels an unfinished hand and returns each currently locked wager; the platform should treat this as an exit/cancel, not a played result.
- **Configuration:** no configurable rule variants are accepted; non-empty `gameConfig` is rejected. Spectator access is disabled until the host supplies an authorized spectator roster.
- **Bots:** the dealer is authoritative server logic. No simulated player seats or privileged player bots are supported.

## Worked sequences

1. **Natural against a non-natural dealer:** the player is dealt A-K, the dealer has 9-7 and draws under soft-17 rules. A 100-chip wager returns 250 total chips to the player's table balance.
2. **Dealer natural:** an unsplit player natural pushes; every other player hand loses. No player action is accepted.
3. **Split and bust:** a player splits 8-8 for two independent 100-chip hands. Each hand is resolved independently; busting one does not end the other.
4. **Double:** after an initial two-card hand, the player adds a matching wager, receives exactly one card, and automatically stands.
5. **Hidden card:** clients receive only the dealer up-card during betting and player turns. The hole card is revealed with the final snapshot.
