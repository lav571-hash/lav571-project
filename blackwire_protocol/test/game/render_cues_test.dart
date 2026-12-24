import 'dart:math';

import 'package:blackwire_protocol/core/constants.dart';
import 'package:blackwire_protocol/data/content/equipment_catalog.dart';
import 'package:blackwire_protocol/data/models/faction.dart';
import 'package:blackwire_protocol/game/ai/simple_ai.dart';
import 'package:blackwire_protocol/game/battle_controller.dart';
import 'package:blackwire_protocol/game/combat/combat_resolver.dart';
import 'package:blackwire_protocol/game/map/tactical_map.dart';
import 'package:blackwire_protocol/game/map/tile.dart';
import 'package:blackwire_protocol/game/units/tactical_unit.dart';
import 'package:flutter_test/flutter_test.dart';

/// Always rolls 0: every attack hits and the AI skips its random branches.
class _ZeroRandom implements Random {
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
  @override
  int nextInt(int max) => 0;
}

TacticalUnit _player({
  String id = 'p1',
  GridPos position = const GridPos(2, 3),
  List<String> consumables = const [],
}) => TacticalUnit(
  id: id,
  team: Team.player,
  displayName: id,
  maxHp: 100,
  position: position,
  movementRange: 5,
  baseAccuracy: 65,
  weapon: kWeaponCatalog['rifle_mk1']!,
  consumableIds: consumables,
);

TacticalUnit _enemy({
  String id = 'e1',
  GridPos position = const GridPos(6, 3),
  int hp = 200,
  int movement = 4,
  String weaponId = 'pistol_mk1',
}) => TacticalUnit(
  id: id,
  team: Team.enemy,
  displayName: id,
  maxHp: hp,
  position: position,
  movementRange: movement,
  baseAccuracy: 60,
  weapon: kWeaponCatalog[weaponId]!,
  enemyFactionId: EnemyFactionId.titanDynamics,
);

void main() {
  test('player attacks queue a shot cue that is drained once', () {
    final rng = _ZeroRandom();
    final player = _player();
    final enemy = _enemy();
    final controller = BattleController(
      map: TacticalMap(width: 10, height: 7),
      units: [player, enemy],
      combatResolver: CombatResolver(random: rng),
      random: rng,
    );
    controller.selectUnit(player.id);

    controller.attackTarget(enemy.id);

    final cues = controller.takeShotCues();
    expect(cues, hasLength(1));
    expect(cues.single.from, player.position);
    expect(cues.single.to, enemy.position);
    expect(cues.single.shooterTeam, Team.player);
    expect(cues.single.hit, isTrue);
    expect(controller.takeShotCues(), isEmpty);
  });

  test('enemy shots are cued even when the AI has its own resolver', () {
    final rng = _ZeroRandom();
    final player = _player();
    final enemy = _enemy(movement: 0);
    final controller = BattleController(
      map: TacticalMap(width: 10, height: 7),
      units: [player, enemy],
      combatResolver: CombatResolver(random: rng),
      ai: SimpleAi(
        random: rng,
        combatResolver: CombatResolver(random: rng),
      ),
      random: rng,
    );

    controller.endPlayerTurn();

    final cue = controller.takeShotCues().single;
    expect(cue.shooterTeam, Team.enemy);
    expect(cue.from, enemy.position);
    expect(cue.to, player.position);
  });

  test('moves record the route the renderer should walk', () {
    final rng = _ZeroRandom();
    final map = TacticalMap(width: 12, height: 7);
    map.setTile(const GridPos(3, 3), TileType.wall);
    final player = _player(position: const GridPos(2, 3));
    // Short-ranged and out of reach, so the AI has to advance.
    final enemy = _enemy(position: const GridPos(10, 3), weaponId: 'smg_arc');
    final controller = BattleController(
      map: map,
      units: [player, enemy],
      combatResolver: CombatResolver(random: rng),
      ai: SimpleAi(
        random: rng,
        combatResolver: CombatResolver(random: rng),
      ),
      random: rng,
    );
    controller.selectUnit(player.id);

    // The wall at (3,3) blocks the straight line east.
    expect(controller.moveSelectedTo(const GridPos(4, 3)), isTrue);
    expect(player.lastMovePath.last, const GridPos(4, 3));
    expect(player.lastMovePath, isNot(contains(const GridPos(3, 3))));
    expect(player.lastMovePath.length, greaterThan(2));

    final enemyStart = enemy.position;
    controller.endPlayerTurn();
    expect(enemy.position, isNot(enemyStart));
    expect(enemy.lastMovePath.last, enemy.position);
  });

  test('a grenade throw queues a blast cue at the target tile', () {
    final rng = _ZeroRandom();
    final thrower = _player(consumables: const [GameConfig.fragGrenadeId]);
    final controller = BattleController(
      map: TacticalMap(width: 10, height: 7),
      units: [
        thrower,
        _enemy(position: const GridPos(5, 3)),
      ],
      combatResolver: CombatResolver(random: rng),
      random: rng,
    );
    controller.selectUnit(thrower.id);

    expect(controller.throwGrenadeAt(const GridPos(5, 3)), isTrue);

    expect(controller.takeBlastCues(), [const GridPos(5, 3)]);
    expect(controller.takeBlastCues(), isEmpty);
  });

  test('cue queues stay bounded when nothing renders them', () {
    final rng = _ZeroRandom();
    final player = _player();
    final enemy = _enemy(hp: 100000);
    final controller = BattleController(
      map: TacticalMap(width: 10, height: 7),
      units: [player, enemy],
      combatResolver: CombatResolver(random: rng),
      random: rng,
    );

    for (var i = 0; i < 100; i++) {
      controller.combatResolver.resolveAttack(controller.map, player, enemy);
    }

    expect(controller.takeShotCues().length, lessThanOrEqualTo(32));
  });
}
