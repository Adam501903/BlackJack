import 'package:blackjack_game/blackjack_game.dart';
import 'package:blackjack_game/src/models/game_snapshot.dart';
import 'package:blackjack_game/src/state/game_controller.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _hand(List<(String, String)> cards, int total,
        {String? result}) =>
    {
      'cards': [
        for (final (rank, suit) in cards) {'rank': rank, 'suit': suit}
      ],
      'total': total,
      'soft': false,
      'wager': 100,
      'stood': result != null,
      'doubled': false,
      'split': false,
      if (result != null) 'result': result,
    };

GameSnapshot _fivePlayerSnapshot() => GameSnapshot.fromJson({
      'protocolVersion': 1,
      'gameId': 'g',
      'matchId': 1,
      'practiceMode': true,
      'revision': 7,
      'phase': 'PLAYING',
      'serverTimeMs': 0,
      'turnDeadlineMs': 21000,
      'gameOver': false,
      'players': [
        for (final (index, id) in ['p1', 'p2', 'p3', 'p4', 'p5'].indexed)
          {
            'id': id,
            'name': 'Player ${index + 1}',
            'hands': [
              switch (id) {
                'p4' => _hand(
                    [('10', 'hearts'), ('6', 'clubs'), ('9', 'spades')], 25),
                'p5' => {
                    ..._hand([('A', 'hearts'), ('6', 'clubs')], 17),
                    'soft': true
                  },
                'p2' => _hand([('A', 'spades'), ('K', 'clubs')], 21),
                _ => _hand([('10', 'hearts'), ('7', 'clubs')], 17),
              },
              // Player 3 has split, to check two hands fit in a seat.
              if (id == 'p3') _hand([('8', 'spades'), ('3', 'diamonds')], 11),
            ],
            'chips': 900,
            'betPlaced': true,
            'netPoints': -100,
            'roundNet': -100,
            'ready': false,
          },
      ],
      'dealer': {
        'cards': [
          {'rank': 'K', 'suit': 'spades'}
        ],
        'holeCardHidden': true,
      },
      'currentPlayerId': 'p2',
      'currentHandIndex': 0,
      'self': {'playerId': 'p1', 'legalActions': <String>[]},
    });

void main() {
  for (final size in const [Size(1280, 900), Size(390, 844)]) {
    testWidgets(
        'the table seats five players anticlockwise without overflow at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final launch = GameLaunchConfig(
        gameId: 'g',
        backendOrigin: Uri.parse("http://localhost"),
        viewerId: 'p1',
        viewerName: 'Player 1',
        role: GameViewerRole.player,
      );
      const host = StandaloneGameHost(playerId: 'p1');
      final controller = GameController(launch: launch, host: host)
        ..snapshot = _fivePlayerSnapshot()
        ..connectionPhase = ConnectionPhase.connected;
      addTearDown(controller.dispose);

      await tester.pumpWidget(MaterialApp(
        home:
            BlackjackScreen(launch: launch, host: host, controller: controller),
      ));

      expect(tester.takeException(), isNull);
      expect(find.text('DEALER'), findsOneWidget);
      // Every score is on the table: the dealer's visible card, plain, soft, 21 and bust hands.
      expect(find.text('10 + ?'), findsOneWidget);
      expect(find.text('17'), findsNWidgets(2));
      expect(find.text('11'), findsOneWidget);
      expect(find.text('7/17'), findsOneWidget);
      expect(find.text('21'), findsOneWidget);
      expect(find.text('25 BUST'), findsOneWidget);
      // Player 3 split: both hands are fully inside the seat.
      final seat = tester.getRect(find.byKey(const ValueKey('seat-p3')));
      for (final score in ['17', '11']) {
        final badge = find.descendant(
            of: find.byKey(const ValueKey('seat-p3')),
            matching: find.text(score));
        expect(tester.getRect(badge).right, lessThan(seat.right));
      }
      // Everyone's bet is on the felt, clear of every other bet and of your seat.
      final bets = [
        for (var seat = 1; seat <= 5; seat++)
          tester.getRect(find.byKey(ValueKey('wager-p$seat')))
      ];
      final yourName = tester.getRect(find.text('Player 1 · YOU'));
      for (final (index, bet) in bets.indexed) {
        expect(bet.bottom, lessThan(yourName.top));
        for (final other in bets.skip(index + 1)) {
          expect(bet.overlaps(other), isFalse);
        }
      }
      // You (Player 1) sit at the bottom. Play goes anticlockwise: Player 2 and 3 act after you and sit up the
      // right side; Player 5 and 4 act before you and sit on the left.
      // The timer above the table also shows whose turn it is.
      Offset at(String name) => tester.getCenter(find.text(name).last);
      final tableCenter = tester.getCenter(find.byType(BlackjackScreen));
      final you = at('Player 1 · YOU');
      // Your pile is right beside you, and the timer is centered above the table.
      final pile = tester.getRect(find.byKey(const ValueKey('your-chips')));
      expect(
          pile.left,
          greaterThan(
              tester.getRect(find.byKey(const ValueKey('seat-p1'))).right));
      expect(pile.right, lessThan(size.width));
      final timer = tester.getRect(find.byKey(const ValueKey('timer')));
      expect((timer.center.dx - tableCenter.dx).abs(), lessThan(2));
      expect(timer.bottom, lessThan(tester.getRect(find.text('DEALER')).top));
      expect((you.dx - tableCenter.dx).abs(), lessThan(20),
          reason: 'you sit at the bottom centre');
      for (final name in ['Player 2', 'Player 3', 'Player 4', 'Player 5']) {
        expect(at(name).dy, lessThan(you.dy), reason: '$name is above you');
      }
      expect(at('Player 2').dx, greaterThan(you.dx));
      expect(at('Player 3').dx, greaterThan(you.dx));
      expect(at('Player 3').dy, lessThan(at('Player 2').dy));
      expect(at('Player 5').dx, lessThan(you.dx));
      expect(at('Player 4').dx, lessThan(you.dx));
      expect(at('Player 4').dy, lessThan(at('Player 5').dy));
    });
  }
}
