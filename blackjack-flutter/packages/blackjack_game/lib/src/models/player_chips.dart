import 'dart:math' as math;

/// Chip values, highest first. Each divides the one before it.
const chipValues = [500, 100, 25, 5, 1];

/// A pile of chips, as {value: count}.
typedef Chips = Map<int, int>;

int worth(Chips chips) =>
    chips.entries.fold(0, (sum, pile) => sum + pile.key * pile.value);

/// The fewest chips that add up to [amount], or with [mixed] the last large chip changed for smaller ones, so a round
/// starting balance holds several values to bet with.
Chips chipsFor(int amount, {bool mixed = false}) {
  final chips = <int, int>{};
  var rest = amount;
  for (final value in chipValues) {
    var count = rest ~/ value;
    if (mixed && value > 5 && count > 0 && rest % value == 0) count--;
    if (count > 0) chips[value] = count;
    rest -= count * value;
  }
  return chips;
}

/// Takes [amount] out of [pile]. A chip is only changed for smaller ones when the pile cannot pay exactly.
({Chips taken, Chips left}) takeChips(Chips pile, int amount) {
  final taken = <int, int>{};
  final left = {...pile};
  var rest = amount;
  while (rest > 0) {
    for (final value in chipValues) {
      final count = math.min(rest ~/ value, left[value] ?? 0);
      if (count == 0) continue;
      _add(taken, {value: count});
      _add(left, {value: -count});
      rest -= count * value;
    }
    if (rest == 0) break;
    // Every chip left is worth more than what is still owed: change the smallest one.
    final smallest = chipValues.lastWhere(left.containsKey,
        orElse: () => throw ArgumentError('The pile cannot pay $amount'));
    final smaller = chipValues[chipValues.indexOf(smallest) + 1];
    _add(left, {smallest: -1, smaller: smallest ~/ smaller});
  }
  return (taken: taken, left: left);
}

/// The chips of [pile] that are not in [other].
Chips minusChips(Chips pile, Chips other) => {
      for (final MapEntry(:key, :value) in pile.entries)
        if (value > (other[key] ?? 0)) key: value - (other[key] ?? 0)
    };

Chips plusChips(Chips pile, Chips other) {
  final sum = {...pile};
  _add(sum, other);
  return sum;
}

void _add(Chips pile, Chips chips) {
  chips.forEach((value, count) {
    final total = (pile[value] ?? 0) + count;
    total == 0 ? pile.remove(value) : pile[value] = total;
  });
}

/// One player's chips, followed from snapshot to snapshot. The server only knows amounts, so this works out which
/// chips moved: bets come out of the player's pile, a lost bet goes, and winnings are added to what they hold.
class PlayerChips {
  PlayerChips(int balance, int wagered, {Chips? bet}) {
    _start(balance + wagered);
    update(balance, wagered, bet: bet);
  }

  /// More than this of one value is untidy: the dealer changes just enough of them for the next value up.
  static const _maxPerValue = 10;

  late Chips _seat;
  Chips _felt = {};
  Chips _picked = {};

  /// Chips set aside by hand for the next bet, no longer part of [seat].
  Chips get picked => _picked;

  void pick(int value) {
    _add(_seat, {value: -1});
    _add(_picked, {value: 1});
  }

  void unpick(int value) {
    _add(_picked, {value: -1});
    _add(_seat, {value: 1});
  }

  void clearPicked() {
    _add(_seat, _picked);
    _picked = {};
  }

  /// Colors down: changes one chip of [value] for the same amount in the next value down.
  void colorDown(int value) {
    final smaller = chipValues[chipValues.indexOf(value) + 1];
    _add(_seat, {value: -1});
    _add(_seat, {smaller: value ~/ smaller});
  }

  /// Chips still at the player's seat.
  Chips get seat => _seat;

  /// Chips bet on the hand in play.
  Chips get felt => _felt;

  void _start(int total) {
    _seat = chipsFor(total, mixed: true);
    _felt = {};
  }

  /// [wagered] is what is in play now: 0 once the hand is settled. [bet] is the chips it was made with, if known.
  void update(int balance, int wagered, {Chips? bet}) {
    final total = balance + wagered;
    // Someone else's move: keep the chips this player is picking.
    if (wagered == worth(_felt) && balance == worth(_seat) + worth(_picked)) {
      return;
    }
    clearPicked();
    // Too little to bet before: a refill, which needs a fresh mix of chips.
    if (worth(_seat) + worth(_felt) < 10) _start(total);

    final settled = wagered < worth(_felt);
    if (settled) {
      final returned = (total - worth(_seat)).clamp(0, worth(_felt));
      _add(_seat, takeChips(_felt, returned).taken);
      _felt = {};
    }
    final change = total - worth(_seat) - worth(_felt);
    if (change > 0) _add(_seat, chipsFor(change));
    if (change < 0) _seat = takeChips(_seat, -change).left;
    if (settled || change != 0) _tidy();

    final owed = wagered - worth(_felt);
    if (owed == 0) return;
    if (bet != null && worth(bet) == wagered) {
      final added = minusChips(bet, _felt);
      final holds = worth(added) == owed &&
          added.entries.every((pile) => (_seat[pile.key] ?? 0) >= pile.value);
      // Another player may have changed chips without us seeing it; then only their pile is approximate.
      holds
          ? added.forEach((value, count) => _add(_seat, {value: -count}))
          : _seat = takeChips(_seat, owed).left;
      _felt = {...bet};
      return;
    }
    final usual = takeChips(_seat, owed);
    _seat = usual.left;
    _add(_felt, usual.taken);
  }

  void _tidy() {
    for (var index = chipValues.length - 1; index > 0; index--) {
      final value = chipValues[index];
      final larger = chipValues[index - 1];
      while ((_seat[value] ?? 0) > _maxPerValue) {
        _add(_seat, {value: -(larger ~/ value), larger: 1});
      }
    }
  }
}
