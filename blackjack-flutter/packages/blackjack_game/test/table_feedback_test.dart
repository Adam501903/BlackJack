import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:blackjack_game/src/audio/table_sounds.dart';
import 'package:blackjack_game/src/models/game_snapshot.dart';
import 'package:blackjack_game/src/models/player_chips.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _hand(int wager, int cards) => {
      'cards': List.filled(cards, {'rank': '5', 'suit': 'clubs'}),
      'total': 5 * cards,
      'soft': false,
      'wager': wager,
      'stood': false,
      'doubled': false,
      'split': false,
    };

/// The betting fixture with the first player's hand and the dealer's cards replaced.
GameSnapshot _table({Map<String, Object?>? hand, int dealerCards = 0}) {
  final json = jsonDecode(
      File('../../../blackjack-backend/docs/fixtures/01-betting.json')
          .readAsStringSync()) as Map<String, Object?>;
  ((json['players']! as List).first as Map)['hands'] = [if (hand != null) hand];
  (json['dealer']! as Map)['cards'] =
      List.filled(dealerCards, {'rank': '9', 'suit': 'hearts'});
  return GameSnapshot.fromJson(json);
}

void main() {
  test('a bet is paid with the chips the player has', () {
    final all = takeChips({100: 1, 25: 4}, 200);
    expect(all.taken, {100: 1, 25: 4});
    expect(all.left, isEmpty);

    // Only a pile that cannot pay exactly is changed.
    final changed = takeChips({100: 1}, 30);
    expect(changed.taken, {25: 1, 5: 1});
    expect(changed.left, {25: 2, 5: 4});
  });

  test('a win adds chips and leaves the ones already held alone', () {
    final chips = PlayerChips(500, 0);
    expect(chips.seat, {100: 4, 25: 3, 5: 5});
    chips.update(490, 10);
    expect(chips.felt, {5: 2});
    chips.update(510, 0);
    expect(chips.seat, {100: 4, 25: 3, 5: 7}, reason: 'not one 500 and two 5s');
    expect(chips.felt, isEmpty);
  });

  test('a lost bet takes the chips that were on the felt, doubled or not', () {
    final chips = PlayerChips(1000, 0)..update(750, 250);
    expect(chips.felt, {100: 2, 25: 2});
    chips.update(500, 500);
    expect(chips.felt, {100: 4, 25: 3, 5: 5}, reason: 'the first bet stays');
    chips.update(500, 0);
    expect(chips.seat, {500: 1});
  });

  test('picked chips are the ones that are bet, and survive other moves', () {
    final chips = PlayerChips(1000, 0);
    expect(chips.seat, {500: 1, 100: 4, 25: 3, 5: 5});
    chips
      ..colorDown(100)
      ..pick(25)
      ..pick(25)
      ..update(1000, 0);
    expect(chips.picked, {25: 2}, reason: 'another player moved');
    expect(chips.seat, {500: 1, 100: 3, 25: 5, 5: 5});
    chips.update(950, 50, bet: {25: 2});
    expect(chips.felt, {25: 2});
    expect(chips.picked, isEmpty);
    expect(worth(chips.seat), 950);

    chips
      ..update(950, 0)
      ..pick(100)
      ..clearPicked();
    expect(worth(chips.seat), 950);
    // Picking one amount and betting another falls back to the usual chips.
    chips
      ..pick(100)
      ..update(930, 20);
    expect(worth(chips.felt), 20);
    expect(worth(chips.seat), 930);
  });

  test("another player's bet shows the chips they used, even after changes",
      () {
    final seen = PlayerChips(1000, 0)..update(900, 100, bet: {25: 3, 5: 5});
    expect(seen.felt, {25: 3, 5: 5}, reason: 'not one 100');
    expect(worth(seen.seat), 900);
    // Doubled: the same chips again, though this pile no longer holds them.
    seen.update(800, 200, bet: {25: 6, 5: 10});
    expect(seen.felt, {25: 6, 5: 10});
    expect(worth(seen.seat), 800);
    seen.update(1200, 0);
    expect(worth(seen.seat), 1200);
  });

  test('chips always match the balance through long random play', () {
    final random = Random(7);
    for (var game = 0; game < 200; game++) {
      var balance = 1000;
      final chips = PlayerChips(balance, 0);
      void check(int wagered) {
        chips.update(balance, wagered);
        expect(worth(chips.seat), balance);
        expect(worth(chips.felt), wagered);
        expect([...chips.seat.values, ...chips.felt.values],
            everyElement(greaterThan(0)));
        for (final value in chipValues.skip(1)) {
          expect(chips.seat[value] ?? 0, lessThanOrEqualTo(14));
        }
      }

      for (var hand = 0; hand < 60; hand++) {
        if (balance < 10) balance = 1000; // Restart.
        check(0);
        final bet = 10 + 2 * random.nextInt((min(balance, 500) - 10) ~/ 2 + 1);
        balance -= bet;
        check(bet);
        var wagered = bet;
        if (balance >= bet && random.nextBool()) {
          balance -= bet;
          wagered += bet;
          // Doubling often settles in the same snapshot.
          if (random.nextBool()) check(wagered);
        }
        // Lose, push, win or natural; a split can also lose one hand and push the other.
        balance += [
          0,
          0,
          bet,
          wagered,
          2 * wagered,
          wagered + bet * 3 ~/ 2
        ][random.nextInt(6)];
        check(0);
      }
    }
  });

  test('bets, the deal and drawn cards each have their sound', () {
    final empty = _table();
    final bet = _table(hand: _hand(100, 0));
    final dealt = _table(hand: _hand(100, 2), dealerCards: 1);
    final hit = _table(hand: _hand(100, 3), dealerCards: 1);
    final doubled = _table(hand: _hand(200, 3), dealerCards: 1);

    expect(soundCues(null, dealt), isEmpty, reason: 'joining is silent');
    expect(soundCues(empty, bet), {SoundCue.chips});
    expect(soundCues(bet, dealt), {SoundCue.deal});
    expect(soundCues(empty, dealt), {SoundCue.chips, SoundCue.deal},
        reason: 'the last bet deals at once');
    expect(soundCues(dealt, hit), {SoundCue.draw});
    expect(soundCues(dealt, doubled), {SoundCue.chips, SoundCue.draw});
    expect(soundCues(hit, hit), isEmpty);
    expect(soundCues(hit, empty), isEmpty, reason: 'a new hand is cleared');
  });
}
