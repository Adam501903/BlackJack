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

void _add(Chips pile, Chips chips) {
  chips.forEach((value, count) {
    final total = (pile[value] ?? 0) + count;
    total == 0 ? pile.remove(value) : pile[value] = total;
  });
}

/// One player's chips, followed from snapshot to snapshot. The server only knows amounts, so this works out which
/// chips moved: bets come out of the player's pile, a lost bet goes, and winnings are added to what they hold.
class PlayerChips {
  PlayerChips(int balance, int wagered) {
    _start(balance + wagered);
    update(balance, wagered);
  }

  /// More than this of one value is untidy: the dealer changes just enough of them for the next value up.
  static const _maxPerValue = 10;

  late Chips _seat;
  Chips _felt = {};

  /// Chips still at the player's seat.
  Chips get seat => _seat;

  /// Chips bet on the hand in play.
  Chips get felt => _felt;

  void _start(int total) {
    _seat = chipsFor(total, mixed: true);
    _felt = {};
  }

  /// [wagered] is what is in play now: 0 once the hand is settled.
  void update(int balance, int wagered) {
    final total = balance + wagered;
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

    final bet = takeChips(_seat, wagered - worth(_felt));
    _seat = bet.left;
    _add(_felt, bet.taken);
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
