import 'dart:convert';
import 'dart:io';

import 'package:blackjack_game/src/models/game_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

/// The backend writes these from real game states (blackjack-backend/test/fixtures.spec.ts). Decoding every one
/// here keeps the client model in step with what the server actually sends.
final _dir = Directory('../../../blackjack-backend/docs/fixtures');

Map<String, Object?> _load(String name) =>
    jsonDecode(File('${_dir.path}/$name.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  test('every snapshot fixture decodes', () {
    final names = _dir
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last.replaceAll('.json', ''))
        .where((name) => _load(name).containsKey('protocolVersion'))
        .toList();
    expect(names.length, greaterThanOrEqualTo(6));
    for (final name in names) {
      expect(() => GameSnapshot.fromJson(_load(name)), returnsNormally,
          reason: name);
    }
  });

  test('fixtures carry the fields the screen relies on', () {
    final turn = GameSnapshot.fromJson(_load('02-player-turn'));
    expect(turn.phase, 'PLAYING');
    expect(turn.currentPlayerId, 'firebase-uid-alice');
    expect(turn.legalActions, contains('stand'));
    expect(turn.turnDeadlineMs, isNotNull);
    expect(turn.dealer.holeCardHidden, isTrue);
    expect(turn.self?.roundNet, -100);

    final reconnect = GameSnapshot.fromJson(_load('03-reconnect-ack'));
    expect(reconnect.offlinePlayerIds, ['firebase-uid-alice']);

    final over = GameSnapshot.fromJson(_load('06-lobby-game-over'));
    expect(over.gameOver, isTrue);
    expect(over.winnerId, 'firebase-uid-bob');
    expect(over.ownerId, 'firebase-uid-alice');
    expect(over.self?.out, 'busted');

    final error = _load('07-error-ack');
    expect(error['success'], isFalse);
    expect(error['code'], 'STALE_REVISION');
  });
}
