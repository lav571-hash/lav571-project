import 'dart:math' as math;
import 'dart:ui';

import '../map/tile.dart';

enum EdgeSide { north, south, east, west }

class RegionEdge {
  final GridPos pos;
  final EdgeSide side;

  const RegionEdge(this.pos, this.side);
}

/// Edges of [tiles] that border a tile outside the set, i.e. the outline of
/// the region.
List<RegionEdge> perimeterEdges(Set<GridPos> tiles) {
  final edges = <RegionEdge>[];
  for (final pos in tiles) {
    if (!tiles.contains(GridPos(pos.x, pos.y - 1))) {
      edges.add(RegionEdge(pos, EdgeSide.north));
    }
    if (!tiles.contains(GridPos(pos.x, pos.y + 1))) {
      edges.add(RegionEdge(pos, EdgeSide.south));
    }
    if (!tiles.contains(GridPos(pos.x + 1, pos.y))) {
      edges.add(RegionEdge(pos, EdgeSide.east));
    }
    if (!tiles.contains(GridPos(pos.x - 1, pos.y))) {
      edges.add(RegionEdge(pos, EdgeSide.west));
    }
  }
  return edges;
}

/// Selection, range and targeting overlays.
class HighlightArt {
  HighlightArt._();

  /// Fills [tiles] faintly and draws a glowing outline around the region as
  /// a whole, instead of boxing every tile.
  static void paintRegion(
    Canvas canvas,
    Set<GridPos> tiles,
    Color color,
    double tileSize, {
    double fillAlpha = 0.12,
  }) {
    if (tiles.isEmpty) return;
    final fill = Paint()..color = color.withValues(alpha: fillAlpha);
    for (final pos in tiles) {
      canvas.drawRect(
        Rect.fromLTWH(pos.x * tileSize, pos.y * tileSize, tileSize, tileSize),
        fill,
      );
    }
    final outline = Path();
    for (final edge in perimeterEdges(tiles)) {
      final left = edge.pos.x * tileSize;
      final top = edge.pos.y * tileSize;
      final right = left + tileSize;
      final bottom = top + tileSize;
      switch (edge.side) {
        case EdgeSide.north:
          outline
            ..moveTo(left, top)
            ..lineTo(right, top);
        case EdgeSide.south:
          outline
            ..moveTo(left, bottom)
            ..lineTo(right, bottom);
        case EdgeSide.east:
          outline
            ..moveTo(right, top)
            ..lineTo(right, bottom);
        case EdgeSide.west:
          outline
            ..moveTo(left, top)
            ..lineTo(left, bottom);
      }
    }
    canvas.drawPath(
      outline,
      Paint()
        ..color = color.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      outline,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  /// Pulsing corner brackets marking a unit that can be targeted.
  static void paintReticle(Canvas canvas, Rect tile, Color color, double time) {
    final r = tile.deflate(2 + math.sin(time * 6) * 1.5);
    final arm = tile.width * 0.24;
    final corners = Path()
      ..moveTo(r.left, r.top + arm)
      ..lineTo(r.left, r.top)
      ..lineTo(r.left + arm, r.top)
      ..moveTo(r.right - arm, r.top)
      ..lineTo(r.right, r.top)
      ..lineTo(r.right, r.top + arm)
      ..moveTo(r.right, r.bottom - arm)
      ..lineTo(r.right, r.bottom)
      ..lineTo(r.right - arm, r.bottom)
      ..moveTo(r.left + arm, r.bottom)
      ..lineTo(r.left, r.bottom)
      ..lineTo(r.left, r.bottom - arm);
    canvas.drawPath(
      corners,
      Paint()
        ..color = color.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      corners,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  /// Rotating dashed ring under the selected unit.
  static void paintSelection(
    Canvas canvas,
    Offset center,
    double tileSize,
    double time,
  ) {
    final ring = Rect.fromCircle(center: center, radius: tileSize * 0.47);
    final paint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const segments = 8;
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(
        ring,
        time * 1.2 + i * math.pi * 2 / segments,
        math.pi / segments,
        false,
        paint,
      );
    }
  }
}
