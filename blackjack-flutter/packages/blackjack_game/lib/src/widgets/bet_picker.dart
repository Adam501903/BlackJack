import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/player_chips.dart';
import 'chip_stacks.dart';

const _red = Color(0xFFD52B3E);
const _gold = Color(0xFFE5BD76);

/// The table's limits: an even bet from 10 to 500, within the player's balance.
int maxBet(int balance) => math.min(500, balance) ~/ 2 * 2;

bool isValidBet(int amount, int balance) =>
    amount >= 10 && amount.isEven && amount <= maxBet(balance);

/// Choose a bet by rolling a wheel of amounts, or by picking chips out of the player's own pile.
class BetPicker extends StatelessWidget {
  const BetPicker({
    super.key,
    required this.chips,
    required this.balance,
    required this.amount,
    required this.preview,
    required this.byChips,
    required this.onMode,
    required this.onRoll,
    required this.onChipsMoved,
    required this.onPlace,
  });

  final PlayerChips chips;
  final int balance;
  final int amount;

  /// The chips that make up [amount].
  final Chips preview;
  final bool byChips;
  final ValueChanged<bool> onMode;
  final ValueChanged<int> onRoll;

  /// [chips] was changed: a chip picked, put back or colored down.
  final VoidCallback onChipsMoved;
  final VoidCallback onPlace;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _bet(),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _modeTab('WHEEL', Icons.casino_outlined, false),
              const SizedBox(width: 8),
              _modeTab('CHIPS', Icons.toll_rounded, true),
            ],
          ),
          const SizedBox(height: 6),
          byChips
              ? _chipTray()
              : BetWheel(
                  // A new balance changes the pockets, so the wheel starts again.
                  key: ValueKey(maxBet(balance)),
                  max: maxBet(balance),
                  value: amount,
                  onChanged: onRoll,
                ),
          const SizedBox(height: 8),
          SizedBox(
            width: 240,
            child: FilledButton(
              onPressed: isValidBet(amount, balance) ? onPlace : null,
              style: FilledButton.styleFrom(
                backgroundColor: _red,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.black45,
                disabledForegroundColor: Colors.white60,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              child: Text(
                isValidBet(amount, balance)
                    ? 'PLACE BET · $amount'
                    : amount == 0
                        ? 'TAP CHIPS TO BET'
                        : '$amount · EVEN BETS, 10 TO ${maxBet(balance)}',
                maxLines: 1,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The chips of this bet. Ones picked by hand go back to the pile with a tap.
  Widget _bet() {
    return Column(
      children: [
        SizedBox(
          height: 58,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 6,
            children: [
              for (final value in chipValues)
                if (preview[value] case final count?)
                  byChips
                      ? Semantics(
                          button: true,
                          label: 'Take back a $value chip, $count in the bet',
                          excludeSemantics: true,
                          child: InkWell(
                            key: ValueKey('unpick-$value'),
                            borderRadius: BorderRadius.circular(24),
                            onTap: () {
                              chips.unpick(value);
                              onChipsMoved();
                            },
                            child:
                                ChipStacks(chips: {value: count}, chipSize: 44),
                          ),
                        )
                      : ChipStacks(chips: {value: count}, chipSize: 44),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Text(
            byChips && preview.isNotEmpty
                ? 'YOUR BET · TAP A CHIP TO TAKE IT BACK'
                : 'YOUR BET',
            style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8)),
      ],
    );
  }

  Widget _modeTab(String label, IconData icon, bool chipsMode) {
    final selected = byChips == chipsMode;
    return Semantics(
      selected: selected,
      child: TextButton.icon(
        onPressed: () => onMode(chipsMode),
        icon: Icon(icon, size: 16),
        label: Text(label,
            style: const TextStyle(
                fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
        style: TextButton.styleFrom(
          foregroundColor: selected ? Colors.black : Colors.white70,
          backgroundColor: selected ? _gold : Colors.black26,
          iconColor: selected ? Colors.black : Colors.white70,
          minimumSize: const Size(104, 32),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
    );
  }

  Widget _chipTray() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final value in chipValues) _traySlot(value),
          ],
        ),
        const SizedBox(height: 8),
        const Text('EXCHANGE A BIG CHIP FOR SMALLER ONES',
            style: TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8)),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            for (final (index, value) in chipValues.indexed)
              if (index + 1 < chipValues.length)
                _exchange(value, chipValues[index + 1]),
          ],
        ),
      ],
    );
  }

  /// Colors down: the chip you give, an arrow, and the chips you get.
  Widget _exchange(int value, int smaller) {
    final count = value ~/ smaller;
    final enabled = (chips.seat[value] ?? 0) > 0;
    return Tooltip(
      message: 'Exchange one $value chip for $count chips of $smaller',
      child: Semantics(
        button: true,
        enabled: enabled,
        label: 'Exchange one $value chip for $count chips of $smaller',
        excludeSemantics: true,
        child: Opacity(
          opacity: enabled ? 1 : 0.35,
          child: Material(
            color: Colors.black38,
            shape: const StadiumBorder(side: BorderSide(color: _gold)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('color-down-$value'),
              onTap: enabled
                  ? () {
                      chips.colorDown(value);
                      onChipsMoved();
                    }
                  : null,
              child: SizedBox(
                width: 84,
                height: 32,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 2,
                      children: [
                        PokerChip(value: value, size: 24),
                        const Icon(Icons.arrow_forward_rounded,
                            color: _gold, size: 13),
                        Text('$count×',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800)),
                        PokerChip(value: smaller, size: 19),
                      ],
                    )),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _traySlot(int value) {
    final count = chips.seat[value] ?? 0;
    final canPick = count > 0 && amount + value <= maxBet(balance);
    return SizedBox(
      width: 64,
      child: Column(
        children: [
          Semantics(
            button: true,
            enabled: canPick,
            label: 'Bet a $value chip, $count left',
            excludeSemantics: true,
            child: InkResponse(
              key: ValueKey('pick-$value'),
              onTap: canPick
                  ? () {
                      chips.pick(value);
                      onChipsMoved();
                    }
                  : null,
              radius: 28,
              child: Opacity(
                opacity: canPick ? 1 : 0.35,
                child: PokerChip(value: value, size: 44),
              ),
            ),
          ),
          Text('×$count',
              style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// A strip of red and black pockets that rolls under a gold pointer, like the rim of a roulette wheel.
class BetWheel extends StatefulWidget {
  const BetWheel(
      {super.key,
      required this.max,
      required this.value,
      required this.onChanged});

  final int max;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<BetWheel> createState() => _BetWheelState();
}

class _BetWheelState extends State<BetWheel> {
  /// Tens up to the limit, plus the limit itself so an all-in bet is always there.
  late final _amounts = [
    for (var amount = 10; amount <= widget.max; amount += 10) amount,
    if (widget.max % 10 != 0) widget.max,
  ];
  late final _controller =
      FixedExtentScrollController(initialItem: _indexOf(widget.value));

  int _indexOf(int amount) =>
      math.max(0, _amounts.lastIndexWhere((other) => other <= amount));

  /// The amount [by] pockets away from the chosen one.
  int _near(int by) => _amounts[
      (_indexOf(widget.value) + by).clamp(0, _amounts.length - 1).toInt()];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _step(int by, {int milliseconds = 180}) {
    final next =
        (_indexOf(widget.value) + by).clamp(0, _amounts.length - 1).toInt();
    MediaQuery.disableAnimationsOf(context)
        ? _controller.jumpToItem(next)
        : _controller.animateToItem(next,
            duration: Duration(milliseconds: milliseconds),
            curve: Curves.linear);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _HoldButton(
          tooltip: 'Bet less',
          icon: Icons.chevron_left_rounded,
          onStep: (pockets) =>
              _step(-pockets, milliseconds: pockets == 1 ? 180 : 70),
        ),
        Expanded(
          child: Semantics(
            label: 'Bet amount',
            value: '${widget.value}',
            increasedValue: '${_near(1)}',
            decreasedValue: '${_near(-1)}',
            onIncrease: () => _step(1),
            onDecrease: () => _step(-1),
            excludeSemantics: true,
            child: SizedBox(
              height: 72,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // ListWheelScrollView only rolls vertically, so the strip is turned on its side.
                  RotatedBox(
                    quarterTurns: 3,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                          scrollbars: false,
                          dragDevices: PointerDeviceKind.values.toSet()),
                      child: ListWheelScrollView(
                        controller: _controller,
                        physics: const FixedExtentScrollPhysics(),
                        itemExtent: 58,
                        diameterRatio: 1.7,
                        onSelectedItemChanged: (index) =>
                            widget.onChanged(_amounts[index]),
                        children: [
                          for (final (index, amount) in _amounts.indexed)
                            RotatedBox(
                                quarterTurns: 1, child: _pocket(index, amount)),
                        ],
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: Container(
                      width: 62,
                      decoration: BoxDecoration(
                        border: Border.all(color: _gold, width: 3),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const Positioned(
                    top: -9,
                    child: IgnorePointer(
                      child: Icon(Icons.arrow_drop_down_rounded,
                          color: _gold, size: 30),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _HoldButton(
          tooltip: 'Bet more',
          icon: Icons.chevron_right_rounded,
          onStep: (pockets) =>
              _step(pockets, milliseconds: pockets == 1 ? 180 : 70),
        ),
      ],
    );
  }

  Widget _pocket(int index, int amount) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color:
              index.isEven ? const Color(0xFFB3202F) : const Color(0xFF14171A),
          border: const Border.symmetric(
              vertical: BorderSide(color: _gold, width: 0.8)),
        ),
        child: Text('$amount',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w900)),
      );
}

/// One step per tap; held down it keeps stepping, and speeds up.
class _HoldButton extends StatefulWidget {
  const _HoldButton(
      {required this.tooltip, required this.icon, required this.onStep});

  final String tooltip;
  final IconData icon;
  final ValueChanged<int> onStep;

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  Timer? _timer;
  int _repeats = 0;

  void _start() {
    _stop();
    _repeats = 0;
    _timer = Timer(const Duration(milliseconds: 350), () {
      _timer = Timer.periodic(const Duration(milliseconds: 90), (_) {
        _repeats++;
        widget.onStep(_repeats > 10 ? 3 : 1);
      });
    });
  }

  void _stop() => _timer?.cancel();

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _start(),
      onPointerUp: (_) => _stop(),
      onPointerCancel: (_) => _stop(),
      child: IconButton(
        tooltip: widget.tooltip,
        // Letting go after holding is not another tap.
        onPressed: () {
          if (_repeats == 0) widget.onStep(1);
          _repeats = 0;
        },
        icon: Icon(widget.icon, color: _gold, size: 32),
      ),
    );
  }
}
