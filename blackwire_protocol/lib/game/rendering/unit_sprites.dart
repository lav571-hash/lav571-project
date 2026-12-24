import 'dart:math' as math;
import 'dart:ui';

import '../../core/constants.dart';
import '../../data/models/faction.dart';
import '../units/tactical_unit.dart';

/// Visual archetype of a unit on the battlefield.
enum UnitArchetype { operative, pmc, droid, mutant, turret }

UnitArchetype archetypeFor(TacticalUnit unit) {
  if (unit.isTurret) return UnitArchetype.turret;
  return switch (unit.enemyFactionId) {
    EnemyFactionId.titanDynamics => UnitArchetype.pmc,
    EnemyFactionId.nexusRobotics => UnitArchetype.droid,
    EnemyFactionId.chimeraLabs => UnitArchetype.mutant,
    null =>
      unit.team == Team.player ? UnitArchetype.operative : UnitArchetype.pmc,
  };
}

/// Accent color identifying who a unit fights for: Reclaim operatives in
/// cyan, turrets in yellow, everyone else in their faction color. A hacked
/// droid keeps its faction body and is marked friendly by its status badge.
Color accentFor(TacticalUnit unit) {
  if (unit.isTurret) return AppColors.neonYellow;
  if (unit.team == Team.player && unit.enemyFactionId == null) {
    return AppColors.neonCyan;
  }
  return kFactionDefs[unit.enemyFactionId]?.color ?? AppColors.danger;
}

/// Status markers shown above a unit.
enum UnitStatus { stimmed, suppressed, panicked, hacked }

List<UnitStatus> statusesFor(TacticalUnit unit) => [
  if (unit.isStimmed) UnitStatus.stimmed,
  if (unit.isSuppressed) UnitStatus.suppressed,
  if (unit.isPanicked) UnitStatus.panicked,
  if (unit.isHacked) UnitStatus.hacked,
];

/// HP bar and status badges drawn above units.
class UnitOverlays {
  UnitOverlays._();

  static Color hpColor(double fraction) => fraction > 0.5
      ? AppColors.neonGreen
      : (fraction > 0.25 ? AppColors.neonYellow : AppColors.danger);

  static void paintHpBar(
    Canvas canvas,
    Offset center,
    double tileSize,
    double fraction,
  ) {
    final width = tileSize * 0.74;
    final bar = Rect.fromLTWH(
      center.dx - width / 2,
      center.dy - tileSize * 0.52,
      width,
      5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bar.inflate(1), const Radius.circular(2)),
      Paint()..color = const Color(0xCC05070C),
    );
    final f = fraction.clamp(0.0, 1.0);
    if (f > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(bar.left, bar.top, bar.width * f, bar.height),
          const Radius.circular(1.5),
        ),
        Paint()..color = hpColor(f),
      );
    }
    final notch = Paint()
      ..color = const Color(0xCC05070C)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final x = bar.left + bar.width * i / 4;
      canvas.drawLine(Offset(x, bar.top), Offset(x, bar.bottom), notch);
    }
  }

  static void paintStatuses(
    Canvas canvas,
    Offset center,
    double tileSize,
    List<UnitStatus> statuses,
  ) {
    if (statuses.isEmpty) return;
    const size = 11.0;
    const gap = 3.0;
    final total = statuses.length * size + (statuses.length - 1) * gap;
    var x = center.dx - total / 2 + size / 2;
    final y = center.dy - tileSize * 0.52 - 9;
    for (final status in statuses) {
      _paintBadge(canvas, Offset(x, y), size, status);
      x += size + gap;
    }
  }

  static void _paintBadge(
    Canvas canvas,
    Offset c,
    double size,
    UnitStatus status,
  ) {
    final color = switch (status) {
      UnitStatus.stimmed => AppColors.neonGreen,
      UnitStatus.suppressed => AppColors.neonYellow,
      UnitStatus.panicked => AppColors.danger,
      UnitStatus.hacked => AppColors.neonCyan,
    };
    canvas.drawCircle(c, size / 2, Paint()..color = const Color(0xE605070C));
    canvas.drawCircle(
      c,
      size / 2,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final glyph = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final h = size * 0.24;
    switch (status) {
      case UnitStatus.stimmed:
        canvas.drawLine(c - Offset(h, 0), c + Offset(h, 0), glyph);
        canvas.drawLine(c - Offset(0, h), c + Offset(0, h), glyph);
      case UnitStatus.suppressed:
        for (final dy in [-h * 0.6, h * 0.6]) {
          canvas.drawPath(
            Path()
              ..moveTo(c.dx - h, c.dy + dy - h * 0.5)
              ..lineTo(c.dx, c.dy + dy + h * 0.5)
              ..lineTo(c.dx + h, c.dy + dy - h * 0.5),
            glyph,
          );
        }
      case UnitStatus.panicked:
        canvas.drawLine(c - Offset(0, h * 1.2), c + Offset(0, h * 0.3), glyph);
        canvas.drawCircle(c + Offset(0, h * 1.05), 0.9, Paint()..color = color);
      case UnitStatus.hacked:
        canvas.drawCircle(c - Offset(h * 0.5, 0), h * 0.7, glyph);
        canvas.drawCircle(c + Offset(h * 0.5, 0), h * 0.7, glyph);
    }
  }
}

/// Draws top-down unit sprites from vector primitives. Sprites are drawn in a
/// local frame where +x points the way the unit faces.
class UnitSprites {
  UnitSprites._();

  static void paint(
    Canvas canvas, {
    required UnitArchetype archetype,
    required Offset center,
    required double tileSize,
    required double facing,
    required Color accent,
    double opacity = 1,
    double time = 0,
    int weaponRange = 6,
  }) {
    final r = tileSize * 0.36;
    if (opacity < 1) {
      canvas.saveLayer(
        Rect.fromCircle(center: center, radius: tileSize),
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)),
      );
    } else {
      canvas.save();
    }

    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(r * 0.12, r * 0.28),
        width: r * 2.1,
        height: r * 1.5,
      ),
      Paint()
        ..color = const Color(0x8C000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    canvas.translate(center.dx, center.dy);
    if (archetype == UnitArchetype.turret) _paintTurretBase(canvas, r);
    canvas.rotate(facing);
    switch (archetype) {
      case UnitArchetype.operative:
        _paintOperative(canvas, r, accent, weaponRange);
      case UnitArchetype.pmc:
        _paintPmc(canvas, r, accent, weaponRange);
      case UnitArchetype.droid:
        _paintDroid(canvas, r, accent);
      case UnitArchetype.mutant:
        _paintMutant(canvas, r, accent, time);
      case UnitArchetype.turret:
        _paintTurretHead(canvas, r, accent);
    }
    canvas.restore();
  }

  static Paint _glow(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);

  /// Barrel length grows with weapon range, so pistols, SMGs and rifles read
  /// differently at a glance.
  static double weaponLength(double r, int range) =>
      r * (0.45 + 0.11 * range.clamp(4, 10));

  static void _paintWeapon(Canvas canvas, double r, int range, Color accent) {
    final barrel = Rect.fromLTWH(
      r * 0.1,
      r * 0.18,
      weaponLength(r, range),
      r * 0.2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(barrel, Radius.circular(r * 0.06)),
      Paint()..color = const Color(0xFF0B0E14),
    );
    canvas.drawLine(
      Offset(barrel.right - r * 0.12, barrel.center.dy),
      Offset(barrel.right, barrel.center.dy),
      Paint()
        ..color = accent
        ..strokeWidth = r * 0.12,
    );
  }

  static void _paintOperative(
    Canvas canvas,
    double r,
    Color accent,
    int range,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(-r * 0.72, -r * 0.42, -r * 0.2, r * 0.42),
        Radius.circular(r * 0.14),
      ),
      Paint()..color = const Color(0xFF1A212E),
    );
    _paintWeapon(canvas, r, range, accent);
    final torso = Rect.fromCenter(
      center: Offset.zero,
      width: r * 0.82,
      height: r * 1.6,
    );
    canvas.drawOval(torso, Paint()..color = const Color(0xFF283347));
    canvas.drawOval(
      torso,
      Paint()
        ..color = accent.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(
      Offset(r * 0.06, 0),
      r * 0.42,
      Paint()..color = const Color(0xFF1C2431),
    );
    final visor = Rect.fromCircle(
      center: Offset(r * 0.06, 0),
      radius: r * 0.32,
    );
    canvas.drawArc(visor, -0.9, 1.8, false, _glow(accent, r * 0.18));
    canvas.drawArc(
      visor,
      -0.9,
      1.8,
      false,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.1,
    );
  }

  static void _paintPmc(Canvas canvas, double r, Color accent, int range) {
    _paintWeapon(canvas, r, range, accent);
    final torso = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: r * 0.95, height: r * 1.7),
      Radius.circular(r * 0.3),
    );
    canvas.drawRRect(torso, Paint()..color = const Color(0xFF3A2A1E));
    final pad = Paint()
      ..color = Color.lerp(accent, const Color(0xFF000000), 0.35)!;
    canvas.drawCircle(Offset(-r * 0.05, -r * 0.68), r * 0.3, pad);
    canvas.drawCircle(Offset(-r * 0.05, r * 0.68), r * 0.3, pad);
    canvas.drawRRect(
      torso,
      Paint()
        ..color = accent.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
    canvas.drawCircle(
      Offset(r * 0.08, 0),
      r * 0.4,
      Paint()..color = const Color(0xFF2A2018),
    );
    final top = Offset(r * 0.32, -r * 0.2);
    final bottom = Offset(r * 0.32, r * 0.2);
    canvas.drawLine(top, bottom, _glow(accent, r * 0.16));
    canvas.drawLine(
      top,
      bottom,
      Paint()
        ..color = accent
        ..strokeWidth = r * 0.09
        ..strokeCap = StrokeCap.round,
    );
  }

  static Path _hexagon(double radius) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = math.pi / 3 * i;
      final p = Offset(math.cos(a), math.sin(a)) * radius;
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  static void _paintDroid(Canvas canvas, double r, Color accent) {
    final tread = Paint()..color = const Color(0xFF0D1118);
    final treadLine = Paint()
      ..color = const Color(0xFF232B38)
      ..strokeWidth = 1;
    for (final side in [-1, 1]) {
      final rect = Rect.fromLTRB(
        -r * 0.65,
        side * r * 0.72 - r * 0.17,
        r * 0.65,
        side * r * 0.72 + r * 0.17,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(r * 0.08)),
        tread,
      );
      for (var i = -2; i <= 2; i++) {
        canvas.drawLine(
          Offset(i * r * 0.25, rect.top + 1),
          Offset(i * r * 0.25, rect.bottom - 1),
          treadLine,
        );
      }
    }
    final barrel = Paint()..color = const Color(0xFF0B0E14);
    for (final side in [-1, 1]) {
      canvas.drawRect(
        Rect.fromLTWH(r * 0.3, side * r * 0.32 - r * 0.07, r * 0.85, r * 0.14),
        barrel,
      );
    }
    final hull = _hexagon(r * 0.82);
    canvas.drawPath(hull, Paint()..color = const Color(0xFF1A2A3D));
    canvas.drawPath(
      hull,
      Paint()
        ..color = accent.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.drawPath(
      _hexagon(r * 0.48),
      Paint()..color = const Color(0xFF223650),
    );
    final eye = Offset(r * 0.42, 0);
    canvas.drawCircle(
      eye,
      r * 0.22,
      Paint()
        ..color = accent
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(eye, r * 0.14, Paint()..color = const Color(0xFFE6F8FF));
  }

  static void _paintMutant(Canvas canvas, double r, Color accent, double time) {
    final pulse = 1 + math.sin(time * 3) * 0.03;
    final claw = Paint()
      ..color = Color.lerp(accent, const Color(0xFFFFFFFF), 0.2)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.14
      ..strokeCap = StrokeCap.round;
    for (final side in [-1.0, 0.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(r * 0.55, side * r * 0.45)
          ..quadraticBezierTo(
            r * 1.05,
            side * r * 0.6,
            r * 1.15,
            side * r * 0.25,
          ),
        claw,
      );
    }
    final body = Path();
    const lobes = 7;
    for (var i = 0; i <= 48; i++) {
      final a = math.pi * 2 * i / 48;
      final radius = r * 0.78 * pulse * (1 + 0.12 * math.sin(a * lobes));
      final p = Offset(math.cos(a), math.sin(a)) * radius;
      if (i == 0) {
        body.moveTo(p.dx, p.dy);
      } else {
        body.lineTo(p.dx, p.dy);
      }
    }
    body.close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = Gradient.radial(Offset(r * 0.1, 0), r, [
          const Color(0xFF5B2F82),
          const Color(0xFF2A1640),
        ]),
    );
    canvas.drawPath(
      body,
      Paint()
        ..color = accent.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    for (final side in [-1, 1]) {
      final eye = Offset(r * 0.42, side * r * 0.2);
      canvas.drawCircle(
        eye,
        r * 0.13,
        Paint()
          ..color = const Color(0xFF8DFF6A)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
      canvas.drawCircle(
        eye,
        r * 0.07,
        Paint()..color = const Color(0xFFE9FFD9),
      );
    }
  }

  static void _paintTurretBase(Canvas canvas, double r) {
    final leg = Paint()
      ..color = const Color(0xFF2A2F3A)
      ..strokeWidth = r * 0.16
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final a = math.pi / 2 + i * math.pi * 2 / 3;
      canvas.drawLine(
        Offset.zero,
        Offset(math.cos(a), math.sin(a)) * (r * 0.95),
        leg,
      );
    }
    canvas.drawCircle(
      Offset.zero,
      r * 0.5,
      Paint()..color = const Color(0xFF1E232D),
    );
  }

  static void _paintTurretHead(Canvas canvas, double r, Color accent) {
    canvas.drawRect(
      Rect.fromLTWH(r * 0.1, -r * 0.1, r * 1.0, r * 0.2),
      Paint()..color = const Color(0xFF0B0E14),
    );
    final head = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: r * 0.9, height: r * 0.75),
      Radius.circular(r * 0.15),
    );
    canvas.drawRRect(head, Paint()..color = const Color(0xFF3A3420));
    canvas.drawRRect(
      head,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.drawCircle(
      Offset(r * 0.22, 0),
      r * 0.12,
      Paint()
        ..color = accent
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
  }
}
