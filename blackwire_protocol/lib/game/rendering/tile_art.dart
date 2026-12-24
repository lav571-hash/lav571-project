import 'dart:math' as math;
import 'dart:ui';

import '../map/tile.dart';

/// Procedural, deterministic tile art for the tactical map. Everything is
/// drawn from vector primitives so the map stays crisp at any zoom and needs
/// no texture assets.
class TileArt {
  TileArt._();

  static const int floorVariants = 10;
  static const int crateVariants = 3;

  /// Stable pseudo-random variant for [pos], so a tile always looks the same
  /// across frames and redraws.
  static int variantFor(GridPos pos, int count) {
    var h = (pos.x * 73856093) ^ (pos.y * 19349663);
    h = (h ^ (h >> 13)) * 1274126177;
    h ^= h >> 16;
    return h.abs() % count;
  }

  static Color _dim(Color c, bool remembered) =>
      remembered ? Color.lerp(c, const Color(0xFF000000), 0.62)! : c;

  static void paintFloor(
    Canvas canvas,
    Rect rect,
    GridPos pos, {
    required bool remembered,
  }) {
    final v = variantFor(pos, floorVariants);
    final base = Color.lerp(
      const Color(0xFF141B28),
      const Color(0xFF1C2536),
      (v % 3) * 0.2,
    )!;
    canvas.drawRect(rect, Paint()..color = _dim(base, remembered));

    final inner = rect.deflate(1.5);
    final light = Paint()
      ..color = _dim(const Color(0xFF2A3550), remembered)
      ..strokeWidth = 1;
    final dark = Paint()
      ..color = _dim(const Color(0xFF0A0E16), remembered)
      ..strokeWidth = 1;
    canvas.drawLine(inner.topLeft, inner.topRight, light);
    canvas.drawLine(inner.topLeft, inner.bottomLeft, light);
    canvas.drawLine(inner.bottomLeft, inner.bottomRight, dark);
    canvas.drawLine(inner.topRight, inner.bottomRight, dark);

    final detail = Paint()..color = _dim(const Color(0xFF232D42), remembered);
    final shadow = _dim(const Color(0xFF0A0E16), remembered);
    final s = rect.width;
    switch (v) {
      case 4:
      case 5:
        for (var i = 0; i < 4; i++) {
          final y = rect.top + s * (0.3 + i * 0.13);
          canvas.drawRRect(
            RRect.fromLTRBR(
              rect.left + s * 0.22,
              y,
              rect.right - s * 0.22,
              y + s * 0.06,
              const Radius.circular(1.5),
            ),
            Paint()..color = _dim(const Color(0xFF080B12), remembered),
          );
        }
      case 6:
        _paintHazardStrip(canvas, rect, remembered);
      case 7:
        final trace = Paint()
          ..color = _dim(const Color(0x6600E5FF), remembered)
          ..strokeWidth = 1.4
          ..style = PaintingStyle.stroke;
        canvas.drawPath(
          Path()
            ..moveTo(rect.left + s * 0.15, rect.top + s * 0.7)
            ..lineTo(rect.left + s * 0.5, rect.top + s * 0.7)
            ..lineTo(rect.left + s * 0.62, rect.top + s * 0.4)
            ..lineTo(rect.right - s * 0.12, rect.top + s * 0.4),
          trace,
        );
        canvas.drawCircle(
          Offset(rect.right - s * 0.12, rect.top + s * 0.4),
          2.2,
          Paint()..color = _dim(const Color(0xAA00E5FF), remembered),
        );
      case 8:
        canvas.drawPath(
          Path()
            ..moveTo(rect.left + s * 0.2, rect.top + s * 0.25)
            ..lineTo(rect.left + s * 0.42, rect.top + s * 0.48)
            ..lineTo(rect.left + s * 0.38, rect.top + s * 0.66)
            ..moveTo(rect.left + s * 0.42, rect.top + s * 0.48)
            ..lineTo(rect.left + s * 0.7, rect.top + s * 0.55),
          Paint()
            ..color = shadow
            ..strokeWidth = 1.2
            ..style = PaintingStyle.stroke,
        );
      case 9:
        final c = rect.center;
        canvas.drawCircle(c, s * 0.16, detail);
        canvas.drawCircle(
          c,
          s * 0.16,
          Paint()
            ..color = shadow
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
        for (var i = -1; i <= 1; i++) {
          canvas.drawLine(
            c + Offset(-s * 0.1, i * s * 0.05),
            c + Offset(s * 0.1, i * s * 0.05),
            Paint()
              ..color = shadow
              ..strokeWidth = 1,
          );
        }
      default:
        for (final corner in [
          rect.topLeft + Offset(s * 0.14, s * 0.14),
          rect.topRight + Offset(-s * 0.14, s * 0.14),
          rect.bottomLeft + Offset(s * 0.14, -s * 0.14),
          rect.bottomRight + Offset(-s * 0.14, -s * 0.14),
        ]) {
          canvas.drawCircle(corner, 1.6, detail);
        }
    }
  }

  static void _paintHazardStrip(Canvas canvas, Rect rect, bool remembered) {
    final strip = Rect.fromLTWH(
      rect.left + 2,
      rect.bottom - rect.height * 0.2,
      rect.width - 4,
      rect.height * 0.12,
    );
    canvas.save();
    canvas.clipRect(strip);
    canvas.drawRect(
      strip,
      Paint()..color = _dim(const Color(0x40000000), remembered),
    );
    final stripe = Paint()
      ..color = _dim(const Color(0x59FFD400), remembered)
      ..strokeWidth = 3;
    for (var x = strip.left - strip.height; x < strip.right; x += 8) {
      canvas.drawLine(
        Offset(x, strip.bottom),
        Offset(x + strip.height, strip.top),
        stripe,
      );
    }
    canvas.restore();
  }

  /// A raised wall block seen from above. The wall flags say which sides
  /// connect to another wall, so a cluster reads as one structure: trim and
  /// the visible front face are only drawn on exposed sides.
  static void paintWall(
    Canvas canvas,
    Rect rect, {
    required bool remembered,
    required bool wallNorth,
    required bool wallSouth,
    required bool wallEast,
    required bool wallWest,
  }) {
    final s = rect.width;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = Gradient.linear(rect.topLeft, rect.bottomRight, [
          _dim(const Color(0xFF343C52), remembered),
          _dim(const Color(0xFF232A3B), remembered),
        ]),
    );

    final faceTop = wallSouth ? rect.bottom : rect.bottom - s * 0.22;
    if (!wallSouth) {
      final face = Rect.fromLTRB(rect.left, faceTop, rect.right, rect.bottom);
      canvas.drawRect(
        face,
        Paint()..color = _dim(const Color(0xFF12161F), remembered),
      );
      for (var i = 1; i < 4; i++) {
        final x = face.left + face.width * i / 4;
        canvas.drawLine(
          Offset(x, face.top + 2),
          Offset(x, face.bottom - 2),
          Paint()
            ..color = _dim(const Color(0xFF1C2230), remembered)
            ..strokeWidth = 1,
        );
      }
    }

    canvas.drawRect(
      Rect.fromLTRB(
        rect.left + s * 0.18,
        rect.top + s * 0.18,
        rect.right - s * 0.18,
        rect.bottom - s * (wallSouth ? 0.18 : 0.34),
      ),
      Paint()
        ..color = _dim(const Color(0xFF1D2433), remembered)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    final trim = Paint()
      ..color = remembered ? const Color(0x33FF2079) : const Color(0xB3FF2079)
      ..strokeWidth = 1.6;
    if (!wallNorth) canvas.drawLine(rect.topLeft, rect.topRight, trim);
    if (!wallWest) {
      canvas.drawLine(rect.topLeft, Offset(rect.left, faceTop), trim);
    }
    if (!wallEast) {
      canvas.drawLine(rect.topRight, Offset(rect.right, faceTop), trim);
    }
    if (!wallSouth) {
      canvas.drawLine(
        Offset(rect.left, faceTop),
        Offset(rect.right, faceTop),
        trim,
      );
    }
  }

  /// A cargo container providing half cover.
  static void paintCrate(
    Canvas canvas,
    Rect rect,
    GridPos pos, {
    required bool remembered,
  }) {
    final v = variantFor(pos, crateVariants);
    const bodies = [Color(0xFFB8862B), Color(0xFF9C5A1E), Color(0xFFC9772B)];
    final body = _dim(bodies[v], remembered);
    final s = rect.width;
    final box = rect.deflate(s * 0.14);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        box.shift(Offset(s * 0.05, s * 0.07)),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0x80000000),
    );
    final rrect = RRect.fromRectAndRadius(box, const Radius.circular(3));
    canvas.drawRRect(rrect, Paint()..color = body);

    final rib = Paint()
      ..color = Color.lerp(body, const Color(0xFF000000), 0.35)!
      ..strokeWidth = 1.2;
    const ribs = 5;
    for (var i = 1; i < ribs; i++) {
      if (v != 1) {
        final x = box.left + box.width * i / ribs;
        canvas.drawLine(Offset(x, box.top + 3), Offset(x, box.bottom - 3), rib);
      } else {
        final y = box.top + box.height * i / ribs;
        canvas.drawLine(Offset(box.left + 3, y), Offset(box.right - 3, y), rib);
      }
    }

    canvas.drawLine(
      box.topLeft + const Offset(2, 1.5),
      box.topRight + const Offset(-2, 1.5),
      Paint()
        ..color = Color.lerp(body, const Color(0xFFFFFFFF), 0.35)!
        ..strokeWidth = 1.5,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = Color.lerp(body, const Color(0xFF000000), 0.55)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    final stencil = Rect.fromLTWH(
      box.left + box.width * 0.18,
      box.top + box.height * 0.36,
      box.width * 0.22,
      box.height * 0.22,
    );
    canvas.drawRect(
      stencil,
      Paint()..color = _dim(const Color(0xCCE6F1FF), remembered),
    );
    canvas.drawLine(
      stencil.topLeft,
      stencil.bottomRight,
      Paint()
        ..color = body
        ..strokeWidth = 1.5,
    );
  }

  /// Faint horizontal scanlines over tiles the squad remembers but cannot
  /// currently see, so stale intel reads differently from live vision.
  static void paintMemoryScanlines(Canvas canvas, Rect rect) {
    final p = Paint()
      ..color = const Color(0x1400E5FF)
      ..strokeWidth = 1;
    for (var y = rect.top + 2; y < rect.bottom; y += 4) {
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), p);
    }
  }

  /// Unexplored territory: near-black with a sparse static texture.
  static void paintUnexplored(Canvas canvas, Rect rect, GridPos pos) {
    canvas.drawRect(rect, Paint()..color = const Color(0xFF040509));
    final v = variantFor(pos, 7);
    final speck = Paint()..color = const Color(0x0FFFFFFF);
    for (var i = 0; i < 3; i++) {
      final a = (v * 1.7 + i * 2.3) % (math.pi * 2);
      canvas.drawCircle(
        rect.center + Offset(math.cos(a), math.sin(a)) * (rect.width * 0.3),
        0.8,
        speck,
      );
    }
  }
}
