import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

/// El desglose de un ataque es lo que la ficha usa para explicar cada número:
/// si no suma lo mismo que el total, la explicación miente.
void main() {
  late ContentRepository repo;

  setUpAll(() async {
    repo = await ContentRepository.loadFromDirectory('lib/assets/srd_2024');
  });

  Character ficha(
    String classId, {
    required List<InventoryEntry> inventory,
    int level = 4,
  }) =>
      Character(
        id: 'probe',
        name: 'Prueba',
        raceId: 'human',
        classId: classId,
        backgroundId: 'sage',
        level: level,
        assignedScores: const {
          Ability.strength: 10,
          Ability.dexterity: 16,
          Ability.constitution: 14,
          Ability.intelligence: 10,
          Ability.wisdom: 16,
          Ability.charisma: 8,
        },
        hpPerLevel: List.filled(level, 5),
        inventory: inventory,
      );

  InventoryEntry arma(String itemId, {String? base}) => InventoryEntry(
      entryId: 'arma', itemId: itemId, baseItemId: base, equipped: true);

  ComputedSheet compilar(Character c) => CharacterCompiler(repo).compile(c);

  test('las partes suman el bono de ataque y el modificador del daño', () {
    final furia = ficha('barbarian', inventory: [arma('greataxe')]);
    furia.combat.activeModes['rage'] = null;
    final druida = compilar(ficha('druid', inventory: const [], level: 4)
        .copyWith(wildShapeForms: ['wolf']));

    final fichas = {
      'arma mágica': compilar(ficha('fighter', inventory: [
        arma('repeating-shot', base: 'light-crossbow'),
      ])),
      'Sutil': compilar(ficha('rogue', inventory: [arma('dagger')])),
      'a distancia': compilar(ficha('fighter', inventory: [arma('longbow')])),
      'Furia': compilar(furia),
      'Cansancio': applyExhaustion(
          compilar(ficha('fighter', inventory: [arma('longsword')])), 2),
      'Forma Salvaje': applyWildShape(druida, druida.wildShape!.chosen.single),
    };

    for (final MapEntry(key: caso, value: sheet) in fichas.entries) {
      expect(sheet.attacks, isNotEmpty, reason: caso);
      for (final a in sheet.attacks) {
        expect(
          a.attackParts.fold(0, (sum, p) => sum + p.amount),
          a.attackBonus,
          reason: '$caso: ataque de ${a.name}',
        );
        // La bestia trae el daño cerrado: sin partes no hay nada que sumar.
        if (a.damageParts.isEmpty) continue;
        final mod = RegExp(r' ([+-]) (\d+)$').firstMatch(a.damage);
        expect(
          a.damageParts.fold(0, (sum, p) => sum + p.amount),
          mod == null ? 0 : int.parse('${mod[1]}${mod[2]}'),
          reason: '$caso: daño de ${a.name}',
        );
      }
    }
  });

  test('la daga dice que es Sutil y qué característica usa', () {
    final daga =
        compilar(ficha('rogue', inventory: [arma('dagger')])).attacks.single;
    final parte = daga.attackParts.singleWhere((p) => p.kind == 'ability');
    expect(parte.reason, 'finesse');
    expect(parte.source, 'dexterity');
  });

  test('el crítico tira los dados dos veces y no duplica lo que se suma', () {
    // Ballesta ligera (1d8), DES +3 y el +1 del objeto: 1d8 + 4.
    final ballesta = compilar(ficha('fighter', inventory: [
      arma('repeating-shot', base: 'light-crossbow'),
    ])).attacks.single;
    expect(ballesta.damage, '1d8 + 4');
    expect(ballesta.critDamageText, '2d8 + 4');
  });
}
