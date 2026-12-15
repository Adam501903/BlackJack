import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../models/game_snapshot.dart';

enum SoundCue { chips, deal, draw }

/// What changed on the table between two snapshots, as sounds. A first snapshot (joining) is silent.
Set<SoundCue> soundCues(GameSnapshot? before, GameSnapshot after) {
  if (before == null) return const {};
  int wagers(GameSnapshot table) => table.players
      .expand((player) => player.hands)
      .fold(0, (sum, hand) => sum + hand.wager);
  int cards(GameSnapshot table) => table.players
      .expand((player) => player.hands)
      .fold(table.dealer.cards.length, (sum, hand) => sum + hand.cards.length);
  return {
    if (wagers(after) > wagers(before)) SoundCue.chips,
    if (cards(after) > cards(before))
      cards(before) == 0 ? SoundCue.deal : SoundCue.draw,
  };
}

/// Plays the table's sounds. Audio is decoration: a blocked or missing player never affects the game.
class TableSounds {
  final Map<SoundCue, AudioPlayer> _players = {};

  void play(Set<SoundCue> cues) {
    for (final cue in cues) {
      unawaited(_play(cue));
    }
  }

  Future<void> _play(SoundCue cue) async {
    try {
      final player = _players[cue] ??= AudioPlayer()
        ..audioCache =
            AudioCache(prefix: 'packages/blackjack_game/assets/blackjack/');
      await player.stop();
      await player.play(AssetSource('${cue.name}.wav'));
    } catch (error) {
      debugPrint('Blackjack sound ${cue.name} failed: $error');
    }
  }

  void dispose() {
    for (final player in _players.values) {
      unawaited(player.dispose());
    }
    _players.clear();
  }
}
