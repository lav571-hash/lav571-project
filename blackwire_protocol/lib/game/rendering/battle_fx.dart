import 'dart:math' as math;
import 'dart:ui' hide TextStyle;

import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle;

import '../map/tile.dart';
import '../units/tactical_unit.dart';

/// Walks a sprite along a route of world-space waypoints at a steady pace,
/// so moves read as movement instead of teleports.
class UnitMotion {
  static const double tilesPerSecond = 9;

  Offset position;
  final List<Offset> _waypoints = [];
  Offset _heading = Offset.zero;

  UnitMotion(this.position);

  bool get isMoving => _waypoints.isNotEmpty;

  /// Unit vector of the most recent movement step.
  Offset get heading => _heading;

  void walk(List<Offset> waypoints) {
    _waypoints
      ..clear()
      ..addAll(waypoints);
  }

  void update(double dt, double tileSize) {
    var budget = tilesPerSecond * tileSize * dt;
    while (budget > 0 && _waypoints.isNotEmpty) {
      final delta = _waypoints.first - position;
      final distance = delta.distance;
      if (distance > 0) _heading = delta / distance;
      if (distance <= budget) {
        position = _waypoints.removeAt(0);
        budget -= distance;
      } else {
        position += _heading * budget;
        budget = 0;
      }
    }
  }
}

/// Rotates [current] toward [target] by at most [maxStep] radians along the
/// shorter arc.
double turnToward(double current, double target, double maxStep) {
  var diff = (target - current) % (math.pi * 2);
  if (diff > math.pi) diff -= math.pi * 2;
  if (diff.abs() <= maxStep) return target;
  return current + maxStep * diff.sign;
}

/// The closest of [candidates] to [from], or null when there are none.
GridPos? nearestPosition(GridPos from, Iterable<GridPos> candidates) {
  GridPos? best;
  var bestDistance = double.infinity;
  for (final pos in candidates) {
    final d = from.distanceTo(pos);
    if (d < bestDistance) {
      bestDistance = d;
      best = pos;
    }
  }
  return best;
}

/// One HP change between two observations of the battlefield.
class HpChange {
  final TacticalUnit unit;
  final int delta;
  final bool died;

  const HpChange(this.unit, this.delta, {required this.died});
}

/// Diffs unit HP between frames so the renderer can react to damage, heals
/// and deaths no matter which game rule caused them.
class HpTracker {
  final Map<String, int> _hp = {};

  List<HpChange> observe(Iterable<TacticalUnit> units) {
    final changes = <HpChange>[];
    for (final unit in units) {
      final previous = _hp[unit.id];
      _hp[unit.id] = unit.currentHp;
      if (previous == null || previous == unit.currentHp) continue;
      changes.add(
        HpChange(
          unit,
          unit.currentHp - previous,
          died: previous > 0 && unit.currentHp <= 0,
        ),
      );
    }
    return changes;
  }
}

/// A short-lived visual effect drawn over the battlefield.
abstract class BattleEffect {
  double age = 0;
  double get lifetime;

  bool get isDone => age >= lifetime;
  double get progress => (age / lifetime).clamp(0.0, 1.0);

  void update(double dt) => age += dt;
  void render(Canvas canvas);
}

class TracerEffect extends BattleEffect {
  final Offset from;
  final Offset to;
  final Color color;
  final bool hit;

  TracerEffect({
    required this.from,
    required this.to,
    required this.color,
    required this.hit,
  });

  @override
  double get lifetime => 0.4;

  /// Where the round ends up: on target for a hit, a little past and wide
  /// of it for a miss.
  Offset get impactPoint {
    if (hit) return to;
    final direction = to - from;
    return to + Offset(-direction.dy, direction.dx) * 0.08 + direction * 0.12;
  }

  @override
  void render(Canvas canvas) {
    final fade = 1 - progress;
    final end = impactPoint;
    canvas.drawLine(
      from,
      end,
      Paint()
        ..color = color.withValues(alpha: 0.5 * fade)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawLine(
      from,
      end,
      Paint()
        ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.9 * fade)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
    if (!hit) return;
    final spark = Paint()
      ..color = color.withValues(alpha: fade)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final burst = 6 + 10 * progress;
    for (var i = 0; i < 6; i++) {
      final dir = Offset(
        math.cos(i * math.pi / 3 + 0.4),
        math.sin(i * math.pi / 3 + 0.4),
      );
      canvas.drawLine(to + dir * (burst * 0.4), to + dir * burst, spark);
    }
  }
}

class BlastEffect extends BattleEffect {
  final Offset center;
  final double radius;
  final Rect area;

  BlastEffect({required this.center, required this.radius, required this.area});

  @override
  double get lifetime => 0.8;

  @override
  void render(Canvas canvas) {
    final fade = 1 - progress;
    canvas.drawRect(
      area,
      Paint()..color = const Color(0xFFFF7A29).withValues(alpha: 0.35 * fade),
    );
    canvas.drawCircle(
      center,
      radius * (0.3 + 0.7 * progress),
      Paint()
        ..color = const Color(0xFFFFD400).withValues(alpha: 0.7 * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      center,
      radius * (0.4 + 0.9 * progress),
      Paint()
        ..color = const Color(0xFFFF3B4E).withValues(alpha: fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    final debris = Paint()
      ..color = const Color(0xFFFFE9B0).withValues(alpha: fade)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final d = radius * (0.2 + 1.1 * progress);
    for (var i = 0; i < 10; i++) {
      final dir = Offset(
        math.cos(i * math.pi / 5 + 0.2),
        math.sin(i * math.pi / 5 + 0.2),
      );
      canvas.drawLine(center + dir * d, center + dir * (d + 5), debris);
    }
  }
}

class FloatingTextEffect extends BattleEffect {
  final Offset origin;
  final String text;
  final TextPainter _painter;

  FloatingTextEffect({
    required this.origin,
    required this.text,
    required Color color,
  }) : _painter = TextPainter(
         text: TextSpan(
           text: text,
           style: TextStyle(
             color: color,
             fontSize: 15,
             fontWeight: FontWeight.w800,
             shadows: const [Shadow(color: Color(0xE6000000), blurRadius: 3)],
           ),
         ),
         textDirection: TextDirection.ltr,
       )..layout();

  @override
  double get lifetime => 1.1;

  @override
  void render(Canvas canvas) {
    final rise = 26 * (1 - math.pow(1 - progress, 3).toDouble());
    final alpha = progress < 0.6 ? 1.0 : 1 - (progress - 0.6) / 0.4;
    final topLeft =
        origin - Offset(_painter.width / 2, _painter.height / 2 + rise);
    canvas.saveLayer(
      Rect.fromLTWH(topLeft.dx, topLeft.dy, _painter.width, _painter.height),
      Paint()..color = Color.fromRGBO(0, 0, 0, alpha),
    );
    _painter.paint(canvas, topLeft);
    canvas.restore();
  }
}

class DeathEffect extends BattleEffect {
  final Offset center;
  final Color color;

  DeathEffect({required this.center, required this.color});

  @override
  double get lifetime => 0.7;

  @override
  void render(Canvas canvas) {
    canvas.drawCircle(
      center,
      10 + 24 * progress,
      Paint()
        ..color = color.withValues(alpha: 0.8 * (1 - progress))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }
}
