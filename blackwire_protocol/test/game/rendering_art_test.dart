import 'dart:math' as math;

import 'package:blackwire_protocol/core/constants.dart';
import 'package:blackwire_protocol/data/content/equipment_catalog.dart';
import 'package:blackwire_protocol/data/models/faction.dart';
import 'package:blackwire_protocol/game/map/tile.dart';
import 'package:blackwire_protocol/game/rendering/battle_fx.dart';
import 'package:blackwire_protocol/game/rendering/highlight_art.dart';
import 'package:blackwire_protocol/game/rendering/tile_art.dart';
import 'package:blackwire_protocol/game/rendering/unit_sprites.dart';
import 'package:blackwire_protocol/game/units/tactical_unit.dart';
import 'package:flutter_test/flutter_test.dart';

TacticalUnit _unit({
  String id = 'u',
  Team team = Team.player,
  EnemyFactionId? faction,
  bool turret = false,
  int hp = 100,
}) => TacticalUnit(
  id: id,
  team: team,
  displayName: id,
  maxHp: 100,
  currentHp: hp,
  position: const GridPos(0, 0),
  movementRange: 5,
  baseAccuracy: 65,
  weapon: kWeaponCatalog['pistol_mk1']!,
  enemyFactionId: faction,
  isTurret: turret,
);

void main() {
  group('TileArt.variantFor', () {
    test('is deterministic, in range and varied across the map', () {
      final seen = <int>{};
      for (var x = 0; x < 16; x++) {
        for (var y = 0; y < 12; y++) {
          final v = TileArt.variantFor(GridPos(x, y), TileArt.floorVariants);
          expect(v, inInclusiveRange(0, TileArt.floorVariants - 1));
          expect(TileArt.variantFor(GridPos(x, y), TileArt.floorVariants), v);
          seen.add(v);
        }
      }
      // A 16x12 map should use nearly every floor style, not one repeated.
      expect(seen.length, greaterThanOrEqualTo(TileArt.floorVariants - 1));
    });
  });

  group('Unit look', () {
    test('archetype follows faction, team and turret status', () {
      expect(archetypeFor(_unit()), UnitArchetype.operative);
      expect(archetypeFor(_unit(turret: true)), UnitArchetype.turret);
      expect(
        archetypeFor(
          _unit(team: Team.enemy, faction: EnemyFactionId.titanDynamics),
        ),
        UnitArchetype.pmc,
      );
      expect(
        archetypeFor(
          _unit(team: Team.enemy, faction: EnemyFactionId.nexusRobotics),
        ),
        UnitArchetype.droid,
      );
      expect(
        archetypeFor(
          _unit(team: Team.enemy, faction: EnemyFactionId.chimeraLabs),
        ),
        UnitArchetype.mutant,
      );
      expect(archetypeFor(_unit(team: Team.enemy)), UnitArchetype.pmc);
    });

    test('a hacked droid keeps its droid body and faction color', () {
      final droid =
          _unit(team: Team.enemy, faction: EnemyFactionId.nexusRobotics)
            ..team = Team.player
            ..isHacked = true;

      expect(archetypeFor(droid), UnitArchetype.droid);
      expect(accentFor(droid), AppColors.nexusRobotics);
      expect(statusesFor(droid), [UnitStatus.hacked]);
    });

    test('accent colors separate the squad from each faction', () {
      expect(accentFor(_unit()), AppColors.neonCyan);
      expect(accentFor(_unit(turret: true)), AppColors.neonYellow);
      expect(
        accentFor(_unit(team: Team.enemy, faction: EnemyFactionId.chimeraLabs)),
        AppColors.chimeraLabs,
      );
    });

    test('status badges reflect stim, suppression and panic', () {
      final unit = _unit()
        ..stimTurnsLeft = 1
        ..suppressedTurns = 1
        ..isPanicked = true;
      expect(statusesFor(unit), [
        UnitStatus.stimmed,
        UnitStatus.suppressed,
        UnitStatus.panicked,
      ]);
      expect(statusesFor(_unit()), isEmpty);
    });

    test('longer-ranged weapons get longer barrels', () {
      const r = 17.0;
      final pistol = UnitSprites.weaponLength(r, 6);
      final smg = UnitSprites.weaponLength(r, 5);
      final rifle = UnitSprites.weaponLength(r, 8);
      expect(smg, lessThan(pistol));
      expect(pistol, lessThan(rifle));
    });

    test('HP bar color shifts from green to yellow to red', () {
      expect(UnitOverlays.hpColor(0.9), AppColors.neonGreen);
      expect(UnitOverlays.hpColor(0.4), AppColors.neonYellow);
      expect(UnitOverlays.hpColor(0.1), AppColors.danger);
    });
  });

  group('perimeterEdges', () {
    test('outlines a region instead of every tile', () {
      expect(perimeterEdges({const GridPos(2, 2)}), hasLength(4));
      // Two side-by-side tiles share one edge, which is not part of the
      // outline: 8 tile edges minus the 2 shared halves.
      expect(
        perimeterEdges({const GridPos(2, 2), const GridPos(3, 2)}),
        hasLength(6),
      );
      expect(perimeterEdges({}), isEmpty);
    });
  });

  group('UnitMotion', () {
    const ts = 48.0;

    test('walks the path corner by corner instead of cutting across', () {
      final motion = UnitMotion(Offset.zero);
      // An L-shaped route: east one tile, then south one tile.
      motion.walk([const Offset(ts, 0), const Offset(ts, ts)]);

      // Halfway through the first leg the sprite is still on the x axis.
      motion.update(0.5 / UnitMotion.tilesPerSecond, ts);
      expect(motion.position.dy, closeTo(0, 1e-9));
      expect(motion.position.dx, closeTo(ts / 2, 1e-9));
      expect(motion.heading, const Offset(1, 0));
      expect(motion.isMoving, isTrue);

      motion.update(1 / UnitMotion.tilesPerSecond, ts);
      expect(motion.position.dx, closeTo(ts, 1e-9));
      expect(motion.position.dy, closeTo(ts / 2, 1e-9));
      expect(motion.heading, const Offset(0, 1));

      motion.update(10, ts);
      expect(motion.position, const Offset(ts, ts));
      expect(motion.isMoving, isFalse);
    });
  });

  group('Facing helpers', () {
    test('turnToward takes the short way around and stops on target', () {
      final nearlyFull = math.pi * 2 - 0.1;
      // From just below 2π, turning to 0.1 rad goes up through 2π.
      expect(
        turnToward(nearlyFull, 0.1, 0.05),
        closeTo(nearlyFull + 0.05, 1e-9),
      );
      expect(turnToward(0, 0.2, 1), 0.2);
      expect(turnToward(0, -0.5, 0.1), closeTo(-0.1, 1e-9));
    });

    test('nearestPosition picks the closest candidate', () {
      expect(nearestPosition(const GridPos(0, 0), const []), isNull);
      expect(
        nearestPosition(const GridPos(0, 0), const [
          GridPos(5, 5),
          GridPos(1, 2),
          GridPos(3, 0),
        ]),
        const GridPos(1, 2),
      );
    });
  });

  group('HpTracker', () {
    test('reports damage, heals and deaths after the first observation', () {
      final tracker = HpTracker();
      final unit = _unit(hp: 50);
      expect(tracker.observe([unit]), isEmpty);
      expect(tracker.observe([unit]), isEmpty);

      unit.currentHp = 30;
      final hit = tracker.observe([unit]).single;
      expect(hit.delta, -20);
      expect(hit.died, isFalse);

      unit.currentHp = 45;
      expect(tracker.observe([unit]).single.delta, 15);

      unit.currentHp = 0;
      final death = tracker.observe([unit]).single;
      expect(death.delta, -45);
      expect(death.died, isTrue);
    });
  });

  group('Effects', () {
    test('expire after their lifetime', () {
      final tracer = TracerEffect(
        from: Offset.zero,
        to: const Offset(100, 0),
        color: AppColors.neonCyan,
        hit: true,
      );
      expect(tracer.isDone, isFalse);
      tracer.update(tracer.lifetime / 2);
      expect(tracer.progress, closeTo(0.5, 1e-9));
      tracer.update(tracer.lifetime);
      expect(tracer.isDone, isTrue);
    });

    test('a missed shot lands off target, a hit lands on it', () {
      const target = Offset(100, 0);
      final hit = TracerEffect(
        from: Offset.zero,
        to: target,
        color: AppColors.neonCyan,
        hit: true,
      );
      final miss = TracerEffect(
        from: Offset.zero,
        to: target,
        color: AppColors.neonCyan,
        hit: false,
      );
      expect(hit.impactPoint, target);
      expect((miss.impactPoint - target).distance, greaterThan(5));
    });
  });
}
