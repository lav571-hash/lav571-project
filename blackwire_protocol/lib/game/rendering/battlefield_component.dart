import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/events.dart';

import '../../core/constants.dart';
import '../battle_controller.dart';
import '../map/tile.dart';
import '../units/tactical_unit.dart';
import 'battle_fx.dart';
import 'highlight_art.dart';
import 'tile_art.dart';
import 'unit_sprites.dart';

typedef TileTapCallback = void Function(GridPos pos);

/// Renders the tactical battlefield: procedural tile art with fog of war,
/// movement/targeting overlays, animated unit sprites and combat effects,
/// and converts taps into grid coordinates.
///
/// Game state lives in [controller]; everything here is presentation and is
/// derived from it each frame.
class BattlefieldComponent extends PositionComponent with TapCallbacks {
  static const double _turnSpeed = 10;
  static const double _deathFadeSeconds = 0.6;

  final BattleController controller;
  final TileTapCallback onTileTap;

  double _time = 0;
  final Map<String, UnitMotion> _motions = {};
  final Map<String, GridPos> _shownGridPos = {};
  final Map<String, double> _facing = {};
  final Map<String, double> _deathAge = {};
  final HpTracker _hpTracker = HpTracker();
  final List<BattleEffect> _effects = [];

  Picture? _tilePicture;
  int? _tileSignature;

  BattlefieldComponent({required this.controller, required this.onTileTap}) {
    size = Vector2(
      controller.map.width * GameConfig.tileSize,
      controller.map.height * GameConfig.tileSize,
    );
    _hpTracker.observe(controller.units);
  }

  static Offset tileCenter(GridPos pos) => Offset(
    (pos.x + 0.5) * GameConfig.tileSize,
    (pos.y + 0.5) * GameConfig.tileSize,
  );

  @override
  void onTapUp(TapUpEvent event) {
    final local = event.localPosition;
    final gx = (local.x / GameConfig.tileSize).floor();
    final gy = (local.y / GameConfig.tileSize).floor();
    onTileTap(GridPos(gx, gy));
  }

  @override
  void onRemove() {
    _tilePicture?.dispose();
    _tilePicture = null;
    super.onRemove();
  }

  // -------------------------------------------------------------------
  // Simulation of the presentation layer
  // -------------------------------------------------------------------

  @override
  void update(double dt) {
    super.update(dt);
    _time += dt;
    _syncMotions(dt);
    _reactToHpChanges();
    _spawnCueEffects();
    for (final effect in _effects) {
      effect.update(dt);
    }
    _effects.removeWhere((e) => e.isDone);
    for (final id in _deathAge.keys.toList()) {
      _deathAge[id] = _deathAge[id]! + dt;
    }
  }

  void _syncMotions(double dt) {
    for (final unit in controller.units) {
      final motion = _motions.putIfAbsent(
        unit.id,
        () => UnitMotion(tileCenter(unit.position)),
      );
      final shown = _shownGridPos[unit.id];
      if (shown != null && shown != unit.position) {
        final path = unit.lastMovePath;
        motion.walk(
          path.isNotEmpty && path.last == unit.position
              ? path.map(tileCenter).toList()
              : [tileCenter(unit.position)],
        );
      }
      _shownGridPos[unit.id] = unit.position;
      motion.update(dt, GameConfig.tileSize);

      final current =
          _facing[unit.id] ?? (unit.team == Team.player ? 0 : math.pi);
      _facing[unit.id] = turnToward(
        current,
        _desiredFacing(unit, motion, current),
        _turnSpeed * dt,
      );
    }
  }

  /// Units face where they are walking; at rest they track the nearest
  /// hostile they could know about.
  double _desiredFacing(TacticalUnit unit, UnitMotion motion, double current) {
    if (motion.isMoving && motion.heading != Offset.zero) {
      return motion.heading.direction;
    }
    final hostiles = controller.units
        .where((u) => u.isAlive && u.team != unit.team)
        .where((u) => unit.team == Team.enemy || controller.isEnemyVisible(u))
        .map((u) => u.position);
    final target = nearestPosition(unit.position, hostiles);
    if (target == null) return current;
    return (tileCenter(target) - tileCenter(unit.position)).direction;
  }

  bool _isShown(TacticalUnit unit) =>
      unit.team == Team.player || controller.isEnemyVisible(unit);

  void _reactToHpChanges() {
    for (final change in _hpTracker.observe(controller.units)) {
      final unit = change.unit;
      if (!_isShown(unit)) continue;
      final at = _motions[unit.id]?.position ?? tileCenter(unit.position);
      final healed = change.delta > 0;
      _effects.add(
        FloatingTextEffect(
          origin: at - const Offset(0, GameConfig.tileSize * 0.35),
          text: healed ? '+${change.delta}' : '${change.delta}',
          color: healed
              ? AppColors.neonGreen
              : (unit.team == Team.player
                    ? AppColors.danger
                    : const Color(0xFFFFE9B0)),
        ),
      );
      if (change.died) {
        _deathAge[unit.id] = 0;
        _effects.add(DeathEffect(center: at, color: accentFor(unit)));
      }
    }
  }

  void _spawnCueEffects() {
    for (final shot in controller.takeShotCues()) {
      _effects.add(
        TracerEffect(
          from: tileCenter(shot.from),
          to: tileCenter(shot.to),
          color: shot.shooterTeam == Team.player
              ? AppColors.neonCyan
              : AppColors.danger,
          hit: shot.hit,
        ),
      );
    }
    const ts = GameConfig.tileSize;
    const blast = GameConfig.grenadeBlastRadius;
    for (final center in controller.takeBlastCues()) {
      _effects.add(
        BlastEffect(
          center: tileCenter(center),
          radius: ts * (blast + 0.5),
          area: Rect.fromLTWH(
            (center.x - blast) * ts,
            (center.y - blast) * ts,
            (blast * 2 + 1) * ts,
            (blast * 2 + 1) * ts,
          ),
        ),
      );
    }
  }

  // -------------------------------------------------------------------
  // Rendering
  // -------------------------------------------------------------------

  @override
  void render(Canvas canvas) {
    _renderTiles(canvas);
    _renderHighlights(canvas);
    _renderUnits(canvas);
    for (final effect in _effects) {
      effect.render(canvas);
    }
  }

  /// The tile layer only changes when vision does, so it is recorded once
  /// into a picture and replayed every frame.
  void _renderTiles(Canvas canvas) {
    final signature = Object.hash(
      controller.exploredTiles.length,
      Object.hashAllUnordered(controller.visibleTiles),
    );
    if (_tilePicture == null || signature != _tileSignature) {
      final recorder = PictureRecorder();
      _paintTileLayer(Canvas(recorder));
      _tilePicture?.dispose();
      _tilePicture = recorder.endRecording();
      _tileSignature = signature;
    }
    canvas.drawPicture(_tilePicture!);
  }

  void _paintTileLayer(Canvas canvas) {
    const ts = GameConfig.tileSize;
    final map = controller.map;
    bool isWall(int x, int y) {
      final pos = GridPos(x, y);
      return map.inBounds(pos) && map.tileAt(pos) == TileType.wall;
    }

    for (final pos in map.allPositions) {
      final rect = Rect.fromLTWH(pos.x * ts, pos.y * ts, ts, ts);
      if (!controller.isTileExplored(pos)) {
        TileArt.paintUnexplored(canvas, rect, pos);
        continue;
      }
      final remembered = !controller.isTileVisible(pos);
      switch (map.tileAt(pos)) {
        case TileType.floor:
          TileArt.paintFloor(canvas, rect, pos, remembered: remembered);
        case TileType.crate:
          TileArt.paintFloor(canvas, rect, pos, remembered: remembered);
          TileArt.paintCrate(canvas, rect, pos, remembered: remembered);
        case TileType.wall:
          TileArt.paintWall(
            canvas,
            rect,
            remembered: remembered,
            wallNorth: isWall(pos.x, pos.y - 1),
            wallSouth: isWall(pos.x, pos.y + 1),
            wallEast: isWall(pos.x + 1, pos.y),
            wallWest: isWall(pos.x - 1, pos.y),
          );
      }
      if (remembered) TileArt.paintMemoryScanlines(canvas, rect);
    }
  }

  void _renderHighlights(Canvas canvas) {
    const ts = GameConfig.tileSize;
    final selected = controller.selectedUnit;
    if (selected == null) return;

    final moves = controller.movementOptionsForSelected().keys.toSet();
    if (moves.isNotEmpty) {
      HighlightArt.paintRegion(
        canvas,
        {...moves, selected.position},
        AppColors.neonCyan,
        ts,
      );
    }

    Rect tileRect(GridPos p) => Rect.fromLTWH(p.x * ts, p.y * ts, ts, ts);
    for (final target in controller.attackableTargetsForSelected()) {
      HighlightArt.paintReticle(
        canvas,
        tileRect(target.position),
        AppColors.danger,
        _time,
      );
    }

    final aimColor = switch (controller.aimMode) {
      TacticalAimMode.hack => AppColors.neonMagenta,
      TacticalAimMode.overrun => AppColors.titanDynamics,
      TacticalAimMode.aimedShot => AppColors.neonCyan,
      TacticalAimMode.suppress => AppColors.neonYellow,
      TacticalAimMode.fieldHeal => AppColors.neonGreen,
      _ => null,
    };
    if (aimColor != null) {
      for (final target in controller.aimTargetsForSelected()) {
        HighlightArt.paintReticle(
          canvas,
          tileRect(target.position),
          aimColor,
          _time,
        );
      }
    }

    if (controller.aimMode == TacticalAimMode.deployTurret) {
      HighlightArt.paintRegion(
        canvas,
        controller.deployTilesForSelected(),
        AppColors.neonYellow,
        ts,
        fillAlpha: 0.22,
      );
    }
    if (controller.aimMode == TacticalAimMode.grenade) {
      HighlightArt.paintRegion(
        canvas,
        controller.grenadeTilesForSelected(),
        AppColors.danger,
        ts,
        fillAlpha: 0.14,
      );
    }
  }

  void _renderUnits(Canvas canvas) {
    const ts = GameConfig.tileSize;
    final drawable = controller.units.where((unit) {
      if (!_isShown(unit)) return false;
      if (unit.isAlive) return true;
      final age = _deathAge[unit.id];
      return age != null && age < _deathFadeSeconds;
    }).toList();
    Offset at(TacticalUnit u) =>
        _motions[u.id]?.position ?? tileCenter(u.position);
    drawable.sort((a, b) => at(a).dy.compareTo(at(b).dy));

    for (final unit in drawable) {
      final center = at(unit);
      if (unit.isAlive && controller.selectedUnitId == unit.id) {
        HighlightArt.paintSelection(canvas, center, ts, _time);
      }
      UnitSprites.paint(
        canvas,
        archetype: archetypeFor(unit),
        center: center,
        tileSize: ts,
        facing: _facing[unit.id] ?? 0,
        accent: accentFor(unit),
        opacity: unit.isAlive
            ? 1
            : 1 - (_deathAge[unit.id]! / _deathFadeSeconds),
        time: _time,
        weaponRange: unit.effectiveWeaponRange,
      );
    }

    for (final unit in drawable.where((u) => u.isAlive)) {
      final center = at(unit);
      UnitOverlays.paintHpBar(canvas, center, ts, unit.hpFraction);
      UnitOverlays.paintStatuses(canvas, center, ts, statusesFor(unit));
    }
  }
}
