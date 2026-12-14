import 'package:flutter_test/flutter_test.dart';
import 'package:blackjack_game/src/models/card_view.dart';
import 'package:blackjack_game/src/models/game_snapshot.dart';

void main() {
  test('decodes an authoritative player snapshot', () {
    final snapshot = GameSnapshot.fromJson({
      'protocolVersion': 1,
      'gameId': 'g-1',
      'matchId': 12,
      'practiceMode': true,
      'revision': 4,
      'phase': 'PLAYING',
      'serverTimeMs': 1000,
      'players': [
        {
          'id': 'alice',
          'name': 'Alice',
          'hands': [
            {
              'cards': [
                {'rank': 'A', 'suit': 'hearts'},
                {'rank': '7', 'suit': 'clubs'},
              ],
              'total': 18,
              'soft': true,
              'wager': 100,
              'stood': false,
              'doubled': false,
              'split': false,
            },
          ],
          'chips': 900,
          'betPlaced': true,
          'netPoints': -100,
        },
      ],
      'dealer': {
        'cards': [
          {'rank': 'K', 'suit': 'spades'},
        ],
        'holeCardHidden': true,
      },
      'currentPlayerId': 'alice',
      'currentHandIndex': 0,
      'self': {
        'playerId': 'alice',
        'legalActions': ['hit', 'stand', 'double']
      },
    });

    expect(snapshot.self?.hands.single.total, 18);
    expect(snapshot.practiceMode, isTrue);
    expect(snapshot.legalActions, ['hit', 'stand', 'double']);
    expect(snapshot.dealer.holeCardHidden, isTrue);
    expect(snapshot.players.single.hands.single.cards.first.isRed, isTrue);
    final playingCard =
        snapshot.players.single.hands.single.cards.first.toPlayingCard();
    expect(playingCard.suit.name, 'hearts');
    expect(playingCard.value.name, 'ace');
  });

  test('rejects incompatible protocol versions and malformed cards', () {
    expect(
      () => GameSnapshot.fromJson({'protocolVersion': 2}),
      throwsFormatException,
    );
    expect(
      () => CardView.fromJson({'rank': 'A', 'suit': 'stars'}).symbol,
      throwsFormatException,
    );
  });

  test('decodes busted players and the game winner', () {
    final snapshot = GameSnapshot.fromJson({
      'protocolVersion': 1,
      'gameId': 'g-2',
      'matchId': 13,
      'practiceMode': true,
      'revision': 9,
      'phase': 'COMPLETE',
      'serverTimeMs': 1000,
      'players': [
        for (final (id, out) in [('alice', 'busted'), ('bob', null)])
          {
            'id': id,
            'name': id,
            'hands': <Object>[],
            'chips': out == null ? 1500 : 0,
            'betPlaced': false,
            'netPoints': 0,
            if (out != null) 'out': out,
            'ready': out == null,
          },
      ],
      'dealer': {'cards': <Object>[], 'holeCardHidden': false},
      'self': {'playerId': 'alice', 'legalActions': <String>[]},
      'gameOver': true,
      'winnerId': 'bob',
      'turnDeadlineMs': 31000,
      'offlinePlayerIds': ['bob'],
    });

    expect(snapshot.self?.out, 'busted');
    expect(snapshot.players.last.out, isNull);
    expect(snapshot.players.last.ready, isTrue);
    expect(snapshot.self?.ready, isFalse);
    expect(snapshot.gameOver, isTrue);
    expect(snapshot.winnerId, 'bob');
    expect(snapshot.turnDeadlineMs, 31000);
    expect(snapshot.offlinePlayerIds, ['bob']);
  });
}
