import 'dart:convert';
import 'dart:io';

import 'package:blackjack_game/blackjack_game.dart';
import 'package:blackjack_game/src/models/game_snapshot.dart';
import 'package:blackjack_game/src/models/player_chips.dart';
import 'package:blackjack_game/src/state/game_controller.dart';
import 'package:blackjack_game/src/widgets/bet_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _alice = 'firebase-uid-alice';
final _launch = GameLaunchConfig(
  gameId: 'opaque-backend-instance-id',
  backendOrigin: Uri.parse('http://localhost'),
  viewerId: _alice,
  viewerName: 'Alice',
  role: GameViewerRole.player,
);

class _Recorder extends GameController {
  _Recorder()
      : super(
            launch: _launch, host: const StandaloneGameHost(playerId: _alice));

  final calls = <Object>[];

  @override
  void placeBet(int amount, Map<int, int> chips) {
    expect(worth(chips), amount);
    calls.add(amount);
  }

  @override
  void resume() => calls.add('resume');
}

Future<_Recorder> _pumpBetting(WidgetTester tester, Size size,
    {Map<String, Object?> self = const {}}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final json = jsonDecode(
      File('../../../blackjack-backend/docs/fixtures/01-betting.json')
          .readAsStringSync()) as Map<String, Object?>;
  ((json['players']! as List).first as Map).addAll(self);
  final controller = _Recorder()
    ..snapshot = GameSnapshot.fromJson(json)
    ..connectionPhase = ConnectionPhase.connected;
  addTearDown(controller.dispose);
  await tester.pumpWidget(MaterialApp(
      home: BlackjackScreen(
          launch: _launch, host: controller.host, controller: controller)));
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  for (final size in const [Size(1280, 900), Size(390, 844), Size(844, 390)]) {
    testWidgets('bets by rolling the wheel or picking chips at $size',
        (tester) async {
      final controller = await _pumpBetting(tester, size);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('PLACE BET · 100'));
      await tap(find.byTooltip('Bet more'));
      await tap(find.text('PLACE BET · 110'));
      await tester.drag(find.byType(BetWheel), const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(find.text('PLACE BET · 110'), findsNothing);

      await tap(find.text('CHIPS'));
      expect(find.text('TAP CHIPS TO BET'), findsOneWidget);
      await tap(find.byKey(const ValueKey('pick-25')));
      expect(find.textContaining('EVEN BETS'), findsOneWidget);
      await tap(find.byKey(const ValueKey('pick-25')));
      await tap(find.byKey(const ValueKey('color-down-100')));
      // 1,000 starts with three 25s: two are bet, and a 100 was changed for four.
      expect(find.text('×5'), findsNWidgets(2));
      await tap(find.text('PLACE BET · 50'));
      await tap(find.byKey(const ValueKey('unpick-25')));
      expect(find.textContaining('25 · EVEN BETS'), findsOneWidget);
      await tap(find.byKey(const ValueKey('unpick-25')));
      expect(find.text('TAP CHIPS TO BET'), findsOneWidget);

      expect(controller.calls, [100, 110, 50]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the wheel never offers more than the player has',
      (tester) async {
    final controller =
        await _pumpBetting(tester, const Size(1280, 900), self: {'chips': 75});
    await tester.tap(find.text('PLACE BET · 74'));
    expect(controller.calls, [74]);
  });

  testWidgets('holding the arrow rolls on to the limit and stops on release',
      (tester) async {
    final controller = await _pumpBetting(tester, const Size(1280, 900));
    final more = tester.getCenter(find.byTooltip('Bet more'));
    Future<void> hold(Duration time) async {
      final press = await tester.startGesture(more);
      for (var ms = 0; ms < time.inMilliseconds; ms += 10) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await press.up();
      await tester.pumpAndSettle();
    }

    await hold(const Duration(milliseconds: 900));
    await tester.tap(find.textContaining('PLACE BET'));
    final partWay = controller.calls.single as int;
    expect(partWay, inExclusiveRange(120, 300));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('PLACE BET · $partWay'), findsOneWidget);

    await hold(const Duration(seconds: 4));
    expect(find.text('PLACE BET · 500'), findsOneWidget);
  });

  testWidgets('a suspended player can rejoin', (tester) async {
    final controller = await _pumpBetting(tester, const Size(390, 844),
        self: {'suspended': true});
    expect(find.byType(BetPicker), findsNothing);
    await tester.tap(find.text('RESUME PLAYING'));
    expect(controller.calls, ['resume']);
  });
}
