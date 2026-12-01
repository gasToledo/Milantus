import 'dart:math';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

void main() {
  test('el estado de combate agrupa dados y separa Pacto', () {
    final original = CombatState(
      hitDiceUsed: const {8: 1, 10: 2},
      resourceUsage: const {
        'cleric:channel_divinity': 1,
        'paladin:channel_divinity': 1,
      },
      spellSlotsUsed: const {1: 2},
      pactSlotsUsed: const {1: 1},
    );
    final restored = CombatState.fromJson(original.toJson());

    expect(restored.hitDiceUsed, {8: 1, 10: 2});
    expect(
        restored.resourceUsage.keys,
        containsAll([
          'cleric:channel_divinity',
          'paladin:channel_divinity',
        ]));
    expect(restored.spellSlotsUsed, {1: 2});
    expect(restored.pactSlotsUsed, {1: 1});
    expect(
      const CharacterResource(
        classId: 'cleric',
        id: 'channel_divinity',
        name: 'Canalizar Divinidad',
        max: 1,
        recharge: RechargeOn.shortRest,
      ).key,
      'cleric:channel_divinity',
    );
  });

  test('el estado de combate descarta contadores inválidos al leer', () {
    final state = CombatState.fromJson({
      'hitDiceUsed': {'8': -1, '10': 2, 'bad': 1},
      'resourceUsage': {'negative': -1, 'valid': 2},
      'spellSlotsUsed': {'bad': 1, '1': -2, '2': 4},
      'pactSlotsUsed': {'1': 3},
    });

    expect(state.hitDiceUsed, {10: 2});
    expect(state.resourceUsage, {'valid': 2});
    expect(state.spellSlotsUsed, {1: 0, 2: 4});
    expect(state.pactSlotsUsed, {1: 3});
  });

  test('los espacios de Pacto se gastan y recuperan aparte', () {
    const pact = Spellcasting(
      ability: Ability.charisma,
      progression: CasterProgression.pact,
      preparation: SpellPreparation.known,
      spellList: 'warlock',
      saveDc: 13,
      attackBonus: 5,
      cantripsKnown: 2,
      preparedCount: 0,
      slotsByLevel: {2: 2},
    );
    final c = CombatState(spellSlotsUsed: const {2: 1});

    expect(CombatOps.spendSpellSlot(c, pact, 2), isTrue);
    expect(c.pactSlotsUsed, {2: 1});
    expect(c.spellSlotsUsed, {2: 1});
    CombatOps.shortRest(c, const [], spellcasting: pact);
    expect(c.pactSlotsUsed, isEmpty);
    expect(c.spellSlotsUsed, {2: 1});
  });

  test('cada estado está en un solo nivel de gravedad y «out» es Incapacitado',
      () {
    final tiers = CombatOps.conditionTiers.values.expand((l) => l).toList();
    expect(tiers, unorderedEquals(conditionIds));
    expect(CombatOps.conditionTiers['out']!.toSet(),
        CombatOps.incapacitatingConditions);
  });

  group('Daño y curación', () {
    test('el daño consume primero PG temporales', () {
      final c = CombatState(currentHp: 12, tempHp: 5);
      CombatOps.applyDamage(c, 8);
      expect(c.tempHp, 0);
      expect(c.currentHp, 9); // 12 - (8 - 5)
    });

    test('el daño no baja de 0', () {
      final c = CombatState(currentHp: 4);
      CombatOps.applyDamage(c, 10);
      expect(c.currentHp, 0);
    });

    test('curar desde 0 limpia las salvaciones de muerte', () {
      final c = CombatState(currentHp: 0, deathFailures: 2, deathSuccesses: 1);
      CombatOps.applyHealing(c, 12, 5);
      expect(c.currentHp, 5);
      expect(c.deathFailures, 0);
      expect(c.deathSuccesses, 0);
    });

    test('la curación no supera el máximo', () {
      final c = CombatState(currentHp: 10);
      CombatOps.applyHealing(c, 12, 999);
      expect(c.currentHp, 12);
    });
  });

  group('Salvaciones de muerte', () {
    test('3 éxitos estabiliza y resetea', () {
      final c = CombatState(currentHp: 0);
      expect(CombatOps.recordDeathSave(c, success: true), isNull);
      expect(CombatOps.recordDeathSave(c, success: true), isNull);
      expect(CombatOps.recordDeathSave(c, success: true), 'stable');
      expect(c.deathSuccesses, 0);
      expect(c.stable, isTrue);
    });

    test('curarse deja de estar estable', () {
      final c = CombatState(currentHp: 0, stable: true);
      CombatOps.applyHealing(c, 12, 3);
      expect(c.stable, isFalse);
    });

    test('recibir daño en 0 PG deja de estar estable', () {
      final c = CombatState(currentHp: 0, stable: true);
      CombatOps.applyDamage(c, 2);
      expect(c.stable, isFalse);
    });

    test('estable se guarda y un documento sin el campo lee false', () {
      final json = CombatState(currentHp: 0, stable: true).toJson();
      expect(CombatState.fromJson(json).stable, isTrue);
      expect(CombatState.fromJson(json..remove('stable')).stable, isFalse);
    });

    test('3 fallos es muerte', () {
      final c = CombatState(currentHp: 0);
      CombatOps.recordDeathSave(c, success: false);
      CombatOps.recordDeathSave(c, success: false);
      expect(CombatOps.recordDeathSave(c, success: false), 'dead');
    });

    test('el 20 natural deja 1 PG, los contadores en cero y lo despierta', () {
      final c = CombatState(currentHp: 0)
        ..deathSuccesses = 1
        ..deathFailures = 2
        ..conditions.add('unconscious');
      expect(
        CombatOps.recordDeathSave(c, success: true, natural: true),
        'revived',
      );
      expect(c.currentHp, 1);
      expect(c.deathSuccesses, 0);
      expect(c.deathFailures, 0);
      expect(c.conditions, isNot(contains('unconscious')));
    });

    test('el 1 natural suma dos fallos', () {
      final c = CombatState(currentHp: 0);
      expect(
        CombatOps.recordDeathSave(c, success: false, natural: true),
        isNull,
      );
      expect(c.deathFailures, 2);
    });

    test('el 1 natural con un fallo previo mata', () {
      final c = CombatState(currentHp: 0)..deathFailures = 1;
      expect(
        CombatOps.recordDeathSave(c, success: false, natural: true),
        'dead',
      );
      expect(c.deathFailures, 3);
    });
  });

  group('Salvación de concentración', () {
    CombatState concentrado() =>
        CombatState(currentHp: 30, concentratingOn: 'Bendición');

    test('la CD es 10 o la mitad del daño, la mayor, hasta 30', () {
      final c = concentrado()..currentHp = 200;
      CombatOps.applyDamage(c, 7);
      CombatOps.applyDamage(c, 26);
      CombatOps.applyDamage(c, 90);
      expect(c.concentrationSaves, [10, 13, 30]);
    });

    test('el daño que absorben los PG temporales también pide tirada', () {
      final c = concentrado()..tempHp = 10;
      CombatOps.applyDamage(c, 4);
      expect(c.concentrationSaves, [10]);
    });

    test('a 0 PG no hay tirada: la concentración ya terminó', () {
      final c = concentrado();
      CombatOps.applyDamage(c, 40);
      expect(c.concentratingOn, isNull);
      expect(c.concentrationSaves, isEmpty);
    });

    test('sin concentración el daño no pide tirada', () {
      final c = CombatState(currentHp: 30);
      CombatOps.applyDamage(c, 8);
      expect(c.concentrationSaves, isEmpty);
    });

    test('superarla pasa a la siguiente, en orden', () {
      final c = concentrado()..concentrationSaves.addAll([12, 10]);
      expect(CombatOps.resolveConcentrationSave(c, success: true), isTrue);
      expect(c.concentrationSaves, [10]);
      expect(c.concentratingOn, 'Bendición');
    });

    test('fallarla termina la concentración y vacía la cola', () {
      final c = concentrado()..concentrationSaves.addAll([12, 10]);
      CombatOps.resolveConcentrationSave(c, success: false);
      expect(c.concentratingOn, isNull);
      expect(c.concentrationSaves, isEmpty);
    });

    test('terminar o cambiar la concentración vacía la cola', () {
      final c = concentrado()..concentrationSaves.add(12);
      CombatOps.startConcentration(c, 'Volar');
      expect(c.concentrationSaves, isEmpty);
      c.concentrationSaves.add(12);
      CombatOps.endConcentration(c);
      expect(c.concentrationSaves, isEmpty);
    });

    test('sin pendientes no hace nada', () {
      final c = concentrado();
      expect(CombatOps.resolveConcentrationSave(c, success: false), isFalse);
      expect(c.concentratingOn, 'Bendición');
    });

    test('se guarda y un documento sin el campo no debe tiradas', () {
      final json = (concentrado()..concentrationSaves.add(15)).toJson();
      expect(CombatState.fromJson(json).concentrationSaves, [15]);
      json.remove('concentrationSaves');
      expect(CombatState.fromJson(json).concentrationSaves, isEmpty);
    });
  });

  group('Inspiración Bárdica', () {
    test('se anota un dado y se gasta', () {
      final c = CombatState();
      expect(CombatOps.setBardicInspiration(c, 8), isTrue);
      expect(c.bardicInspirationDie, 8);
      expect(CombatOps.setBardicInspiration(c, null), isTrue);
      expect(c.bardicInspirationDie, isNull);
    });

    test('un dado que no es de la tabla no cambia nada', () {
      final c = CombatState(bardicInspirationDie: 6);
      expect(CombatOps.setBardicInspiration(c, 7), isFalse);
      expect(c.bardicInspirationDie, 6);
    });

    test('los dos descansos lo borran', () {
      final corto = CombatState(bardicInspirationDie: 10);
      CombatOps.shortRest(corto, const []);
      expect(corto.bardicInspirationDie, isNull);
      final largo = CombatState(bardicInspirationDie: 10);
      CombatOps.longRest(largo, 10, const [], 1);
      expect(largo.bardicInspirationDie, isNull);
    });

    test('se guarda y un documento sin el campo lee null', () {
      final json = CombatState(bardicInspirationDie: 12).toJson();
      expect(CombatState.fromJson(json).bardicInspirationDie, 12);
      json.remove('bardicInspirationDie');
      expect(CombatState.fromJson(json).bardicInspirationDie, isNull);
    });
  });

  group('Descansos', () {
    final resources = [
      const CharacterResource(
          id: 'second_wind',
          name: 'Tomar Aliento',
          max: 2,
          recharge: RechargeOn.longRest,
          shortRestRecovery: 1),
      const CharacterResource(
          id: 'action_surge',
          name: 'Oleada de Acción',
          max: 1,
          recharge: RechargeOn.shortRest),
    ];

    test('descanso corto aplica recuperación completa o parcial', () {
      final c = CombatState()
        ..resourceUsage['second_wind'] = 2
        ..resourceUsage['action_surge'] = 1;
      CombatOps.shortRest(c, resources);
      expect(c.resourceUsage['second_wind'], 1);
      expect(c.resourceUsage['action_surge'], 0);

      CombatOps.shortRest(c, resources);
      expect(c.resourceUsage['second_wind'], 0);
    });

    test('descanso largo restaura PG, agotamiento y dados de golpe', () {
      final c =
          CombatState(currentHp: 3, tempHp: 4, exhaustion: 2, hitDiceUsed: 4);
      CombatOps.longRest(c, 20, resources, 4);
      expect(c.currentHp, 20);
      expect(c.tempHp, 0);
      expect(c.exhaustion, 1);
      expect(c.hitDiceUsed.values.fold(0, (sum, used) => sum + used),
          2); // recupera la mitad de 4
    });

    test('el descanso largo concede Inspiración Heroica si un rasgo la da', () {
      final c = CombatState(currentHp: 3);
      CombatOps.longRest(c, 20, resources, 4, grantsHeroicInspiration: true);
      expect(c.heroicInspiration, isTrue);
    });

    test('sin el rasgo, el descanso largo no la regala', () {
      final c = CombatState(currentHp: 3);
      CombatOps.longRest(c, 20, resources, 4);
      expect(c.heroicInspiration, isFalse);
    });

    test('tenerla ya y volver a ganarla no acumula nada', () {
      // Nunca hay más de una: quien la tenía la desperdicia, no junta dos.
      final c = CombatState(currentHp: 3, heroicInspiration: true);
      CombatOps.longRest(c, 20, resources, 4, grantsHeroicInspiration: true);
      expect(c.heroicInspiration, isTrue);
    });

    test('el descanso largo no le saca la Inspiración a quien la tenía', () {
      final c = CombatState(currentHp: 3, heroicInspiration: true);
      CombatOps.longRest(c, 20, resources, 4);
      expect(c.heroicInspiration, isTrue);
    });
  });

  test('gastar dado de golpe cura (tirada + mod CON) de forma determinista',
      () {
    // Sheet mínima con CON +2 y dado de golpe d10.
    final sheet = ComputedSheet(
      level: 1,
      proficiencyBonus: 2,
      abilityScores: {for (final a in Ability.values) a: 10}
        ..[Ability.constitution] = 14,
      abilityModifiers: {for (final a in Ability.values) a: 0}
        ..[Ability.constitution] = 2,
      savingThrowProficiencies: {},
      skillProficiencies: {},
      armorProficiencies: {},
      weaponProficiencies: {},
      toolProficiencies: {},
      maxHp: 20,
      hitDie: 10,
      armorClass: 10,
      speed: 30,
      initiative: 0,
      darkvision: null,
      resistances: {},
      immunities: {},
      weaponMasterySlots: 0,
      attacksPerAction: 1,
      attacks: const [],
      passives: const [],
      resources: const [],
    );
    final c = CombatState(currentHp: 5);
    final healed = CombatOps.spendHitDie(c, sheet, 1, dice: Dice(Random(1)));
    expect(healed, greaterThanOrEqualTo(3)); // mínimo 1 (tirada) + 2 (CON)
    expect(c.hitDiceUsed, {10: 1});
    expect(c.currentHp, 5 + healed);
  });
}
