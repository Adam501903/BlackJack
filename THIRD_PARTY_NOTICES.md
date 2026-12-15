# Asset and license inventory

The only asset files in this repository are three sound effects (`blackjack-flutter/packages/blackjack_game/assets/blackjack/*.wav`). They are original, synthesized by `tool/generate_sounds.py` in that package without any samples. There is no art, font, or music file. The table, felt, and chips are drawn with Flutter widgets. The rules text in `blackjack-backend/docs/GAME_RULES.md` is original and does not quote a rulebook.

The project's own license has not been chosen yet; agree on it with the ElBat7a maintainer before release.

## Flutter package (`blackjack-flutter/packages/blackjack_game`)

| Dependency | Version | License | What it provides |
|---|---|---|---|
| [`playing_cards`](https://pub.dev/packages/playing_cards) | 0.4.1+11 | Apache-2.0 | Card faces and backs (the package's `assets/card_imagery`) and the card widget |
| [`audioplayers`](https://pub.dev/packages/audioplayers) | 6.8.1 | MIT | Sound playback |
| [`socket_io_client`](https://pub.dev/packages/socket_io_client) | 2.0.3+1 | MIT | Socket.IO transport |
| Flutter SDK, Material icons | per SDK | BSD-3-Clause / Apache-2.0 | Framework and icons |

The card artwork is loaded from the `playing_cards` package, not copied here. That package ships it under its Apache-2.0 license and does not name an upstream source for the images. **Open item:** confirm the artwork's origin with the package author (or swap in art with known provenance) before a commercial release.

## Backend (`blackjack-backend`)

| Dependency | License |
|---|---|
| `@nestjs/*` | MIT |
| `socket.io` | MIT |
| `firebase-admin` | Apache-2.0 |
| `class-validator`, `class-transformer` | MIT |
| `rxjs`, `reflect-metadata` | Apache-2.0 |
| `dotenv` | BSD-2-Clause |

The full list of transitive licenses comes from the lockfiles: `npx license-checker --production` in `blackjack-backend/` and `flutter pub deps` in each Flutter project.
