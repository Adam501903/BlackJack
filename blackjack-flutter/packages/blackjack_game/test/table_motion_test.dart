import 'dart:convert';
import 'dart:io';

import 'package:blackjack_game/blackjack_game.dart';
import 'package:blackjack_game/src/models/game_snapshot.dart';
import 'package:blackjack_game/src/state/game_controller.dart';
import 'package:blackjack_game/src/widgets/chip_stacks.dart';
import 'package:blackjack_game/src/widgets/table_motion.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _alice = 'firebase-uid-alice';
const _bob = 'firebase-uid-bob';
final _launch = GameLaunchConfig(
  gameId: 'opaque-backend-instance-id',
  backendOrigin: Uri.parse('http://localhost'),
  viewerId: _alice,
  viewerName: 'Alice',
  role: GameViewerRole.player,
  soundEnabled: false,
);

class _Table extends GameController {
  _Table()
      : super(
            launch: _launch, host: const StandaloneGameHost(playerId: _alice)) {
    connectionPhase = ConnectionPhase.connected;
    snapshot = _load('01-betting');
  }

  void show(GameSnapshot next) {
    snapshot = next;
    notifyListeners();
  }
}

/// A fixture as a lobby table, without the countdown.
GameSnapshot _load(String name, [void Function(Map<String, Object?>)? change]) {
  final json = jsonDecode(
      File('../../../blackjack-backend/docs/fixtures/$name.json')
          .readAsStringSync()) as Map<String, Object?>;
  json
    ..['practiceMode'] = true
    ..remove('turnDeadlineMs');
  change?.call(json);
  return GameSnapshot.fromJson(json);
}

/// Alice and Bob have both bet 100 and play 16 and 19 against a K.
GameSnapshot _playing() => _load('02-player-turn', (json) {
      for (final player in (json['players']! as List).cast<Map>()) {
        player['chips'] = 900;
        player['roundNet'] = -100;
        ((player['hands'] as List).single as Map)['wager'] = 100;
      }
    });

Future<_Table> _pump(WidgetTester tester, {bool still = false}) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final table = _Table();
  addTearDown(table.dispose);
  await tester.pumpWidget(MaterialApp(
      home: BlackjackScreen(
          launch: _launch, host: table.host, controller: table)));
  await tester.pumpAndSettle();
  return table;
}

Finder _bet(String player, String amount) => find.descendant(
    of: find.byKey(ValueKey('wager-$player')),
    matching: find.text('BET $amount'));

Finder _pot(String amount) => find.descendant(
    of: find.byKey(const ValueKey('pot')), matching: find.text(amount));

void main() {
  testWidgets('a hand is dealt, revealed, paid out and shuffled back',
      (tester) async {
    final table = await _pump(tester);
    table.show(_playing());
    await tester.pump();
    expect(find.text('HIT'), findsNothing, reason: 'cards come first');
    expect(find.byType(DealtCard), findsNWidgets(6));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('HIT'), findsOneWidget);
    expect(_bet(_alice, '100'), findsOneWidget);
    expect(_pot('200'), findsOneWidget, reason: 'both bets are in the middle');

    table.show(_load('05-lobby-hand-complete'));
    await tester.pump();
    expect(find.text('10 + ?'), findsOneWidget,
        reason: "the dealer's total is not given away");
    expect(find.text('Win'), findsNothing);
    expect(find.text('CONTINUE'), findsNothing);
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect(find.text('18'), findsOneWidget);
    expect(find.text('Win'), findsOneWidget);
    expect(find.text('CONTINUE'), findsOneWidget);
    expect(find.text('1100'), findsNothing, reason: 'Bob is not paid yet');
    expect(_pot('200'), findsNothing);
    expect(find.byType(FlightView), findsNWidgets(2),
        reason: 'one trip each: to Bob, and to the dealer');
    // Someone pressing Continue changes nothing about the payout.
    table.show(_load('05-lobby-hand-complete'));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('1100'), findsOneWidget);
    expect(find.text('900'), findsOneWidget);

    GameSnapshot next({bool bobBet = false}) => _load('01-betting', (json) {
          final [alice, bob] = (json['players']! as List).cast<Map>();
          alice['chips'] = 900;
          bob['chips'] = bobBet ? 1000 : 1100;
          if (bobBet) {
            bob['betPlaced'] = true;
            bob['hands'] = [
              {
                'cards': <Object>[],
                'total': 0,
                'soft': false,
                'wager': 100,
                'stood': false,
                'doubled': false,
                'split': false,
              }
            ];
          }
        });
    table.show(next());
    await tester.pump();
    expect(find.byType(DealtCard), findsNothing);
    expect(find.byType(FlightView), findsNWidgets(6),
        reason: 'all six cards go back');
    table.show(next(bobBet: true));
    await tester.pump();
    expect(find.byType(FlightView), findsNWidgets(7),
        reason: 'a quick bet does not interrupt them');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(tester.widget<CardDeck>(find.byType(CardDeck)).shuffles, 1);
    await tester.pumpAndSettle();
    expect(find.byType(FlightView), findsNothing);
    expect(_bet(_bob, '100'), findsOneWidget);
    expect(_pot('100'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the pot holds the chips another player really bet",
      (tester) async {
    final table = await _pump(tester);
    table.show(_load('01-betting', (json) {
      final bob = (json['players']! as List).last as Map;
      bob['chips'] = 900;
      bob['betPlaced'] = true;
      bob['betChips'] = {'25': 3, '5': 5};
      bob['hands'] = [
        {
          'cards': <Object>[],
          'total': 0,
          'soft': false,
          'wager': 100,
          'stood': false,
          'doubled': false,
          'split': false,
        }
      ];
    }));
    await tester.pumpAndSettle();
    final pot = tester.widget<ChipStacks>(find.descendant(
        of: find.byKey(const ValueKey('pot')),
        matching: find.byType(ChipStacks)));
    expect(pot.chips, {25: 3, 5: 5});
  });

  testWidgets('moving on in the middle of a payout still pays everyone',
      (tester) async {
    final table = await _pump(tester);
    table.show(_playing());
    await tester.pump(const Duration(milliseconds: 200));
    table.show(_load('05-lobby-hand-complete'));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 100));
    table.show(_load('01-betting', (json) {
      final [alice, bob] = (json['players']! as List).cast<Map>();
      alice['chips'] = 900;
      bob['chips'] = 1100;
    }));
    await tester.pumpAndSettle();
    expect(find.text('1100'), findsOneWidget);
    expect(find.text('PLACE BET · 100'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion everything is simply there', (tester) async {
    final table = await _pump(tester, still: true);
    table.show(_playing());
    await tester.pump();
    expect(find.text('HIT'), findsOneWidget);
    table.show(_load('05-lobby-hand-complete'));
    await tester.pump();
    expect(find.text('Win'), findsOneWidget);
    expect(find.text('1100'), findsOneWidget);
    expect(find.byType(FlightView), findsNothing);
  });
}
