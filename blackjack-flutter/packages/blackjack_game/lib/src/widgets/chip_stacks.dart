import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/player_chips.dart';

const _chipColors = <int, Color>{
  500: Color(0xFF6D3FA0),
  100: Color(0xFF3B4550),
  25: Color(0xFF1F8A4C),
  5: Color(0xFFC62A3A),
  1: Color(0xFFE9E4D8),
};

/// Piles of chips, one per value. Chips pop in when they are added and go when they are taken.
class ChipStacks extends StatelessWidget {
  const ChipStacks({
    super.key,
    required this.chips,
    this.chipSize = 22,
    this.sideways = false,
  });

  final Chips chips;
  final double chipSize;

  /// Fan each pile out to the right instead of stacking it upwards, for low spaces.
  final bool sideways;

  /// Only the 500s can pile up without limit; the written amount next to the chips stays exact.
  static const _maxPerPile = 14;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${worth(chips)} chips',
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final value in chipValues)
                if (chips[value] case final count? when count > 0)
                  Padding(
                    key: ValueKey(value),
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: _pile(context, value, math.min(count, _maxPerPile)),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pile(BuildContext context, int value, int count) {
    final step = chipSize * (sideways ? 0.4 : 0.2);
    final spread = step * (count - 1);
    return SizedBox(
      width: chipSize + (sideways ? spread : 0),
      height: chipSize + (sideways ? 0 : spread),
      child: Stack(
        children: [
          for (var index = 0; index < count; index++)
            Positioned(
              key: ValueKey(index),
              left: sideways ? index * step : 0,
              bottom: sideways ? 0 : index * step,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : Duration(milliseconds: 220 + 50 * index),
                curve: Curves.easeOutBack,
                builder: (_, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: PokerChip(value: value, size: chipSize),
              ),
            ),
        ],
      ),
    );
  }
}

class PokerChip extends StatelessWidget {
  const PokerChip({super.key, required this.value, required this.size});

  final int value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = _chipColors[value]!;
    final light = color.computeLuminance() > 0.5;
    return CustomPaint(
      painter:
          _ChipPainter(color, light ? const Color(0xFF3C5A8A) : Colors.white),
      child: SizedBox.square(
        dimension: size,
        child: Padding(
          padding: EdgeInsets.all(size * 0.24),
          child: FittedBox(
            child: Text('$value',
                style: TextStyle(
                    color: light ? Colors.black87 : Colors.white,
                    fontWeight: FontWeight.w900)),
          ),
        ),
      ),
    );
  }
}

class _ChipPainter extends CustomPainter {
  const _ChipPainter(this.color, this.edge);

  final Color color;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final stroke = Paint()..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, Paint()..color = color);
    // Six edge marks, like a clay chip.
    final marks = Rect.fromCircle(center: center, radius: radius * 0.86);
    for (var mark = 0; mark < 6; mark++) {
      canvas.drawArc(
          marks,
          mark * math.pi / 3,
          math.pi / 9,
          false,
          stroke
            ..color = edge
            ..strokeWidth = radius * 0.24);
    }
    canvas.drawCircle(
        center,
        radius * 0.66,
        stroke
          ..color = edge.withValues(alpha: 0.55)
          ..strokeWidth = radius * 0.06);
    // Dark rim, so stacked chips of one color stay distinct.
    canvas.drawCircle(
        center,
        radius - 0.4,
        stroke
          ..color = Colors.black.withValues(alpha: 0.6)
          ..strokeWidth = 0.8);
  }

  @override
  bool shouldRepaint(_ChipPainter old) =>
      old.color != color || old.edge != edge;
}
