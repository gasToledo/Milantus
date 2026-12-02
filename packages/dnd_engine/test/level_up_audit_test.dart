import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

void main() {
  late ContentRepository repo;

  setUpAll(() async {
    repo = await ContentRepository.loadFromDirectory('lib/assets/srd_2024');
  });

  Character clerigo(
    int level, {
    List<String> spells = const ['sanctuary'],
    List<AsiChoice> asi = const [],
    List<String> featIds = const [],
    Map<String, List<String>> spellChoices = const {},
  }) =>
      Character(
        id: 'renee',
        name: 'Renée',
        raceId: 'human',
        classId: 'cleric',
        subclassId: level >= 3 ? 'life-domain' : null,
        backgroundId: 'acolyte',
        level: level,
        assignedScores: {for (final a in Ability.values) a: 15},
        hpPerLevel: [8, for (var i = 1; i < level; i++) 6],
        cantripIds: const ['guidance'],
        spellIds: spells,
        spellChoices: spellChoices,
        asiChoices: asi,
        featIds: featIds,
        diary: const [DiaryEntry(entryId: 'd', title: 'Secreto', body: 'x')],
        background: 'Trasfondo',
        coins: const {'gp': 10},
      );

  Map<String, dynamic>? fila(Map<String, dynamic> audit, String key) =>
      (audit['chosen'] as List)
          .cast<Map<String, dynamic>>()
          .where((r) => r['key'] == key)
          .firstOrNull;

  List<Object?> textos(Map<String, dynamic>? row, String kind) => [
        for (final l in (row?['lines'] as List? ?? const []).cast<Map>())
          if (l['kind'] == kind) l['text'],
      ];

  Map<String, dynamic>? numero(Map<String, dynamic> audit, String key) =>
      (audit['numbers'] as List)
          .cast<Map<String, dynamic>>()
          .where((n) => n['key'] == key)
          .firstOrNull;

  test('la dote lleva adentro lo que concede y lo que se eligió en ella', () {
    final dote = repo.feat('fey-touched-wisdom')!;
    final fijo = dote.effects.whereType<GrantSpellEffect>().single.spellId;
    final grupo = dote.effects.whereType<SpellChoiceEffect>().single.groupId;
    final audit = levelUpAudit(
      clerigo(3),
      clerigo(
        4,
        // Como la deja el asistente: en la mejora y en la lista suelta.
        asi: [AsiChoice(level: 4, featId: dote.id)],
        featIds: [dote.id],
        spellChoices: {
          grupo: const ['command'],
        },
      ),
      repo,
    );

    final lineas = fila(audit, 'feat');
    expect(
      textos(lineas, 'add'),
      unorderedEquals([repo.spell(fijo)!.name, repo.spell('command')!.name]),
    );
    expect(textos(lineas, 'increase'), [Ability.wisdom.label]);
    // No se repite como un cupo aparte.
    expect(
      (audit['chosen'] as List).where((r) => (r as Map)['key'] == 'choice'),
      isEmpty,
    );
    expect(fila(audit, 'hp')!['lines'], [
      {'kind': 'roll', 'roll': 6, 'die': 8, 'average': 5},
    ]);
  });

  test('los conjuros preparados dicen qué entró y qué salió', () {
    final audit = levelUpAudit(
      clerigo(3),
      clerigo(4, spells: const ['hold-person']),
      repo,
    );
    final preparados = fila(audit, 'prepared');
    expect(textos(preparados, 'add'), [repo.spell('hold-person')!.name]);
    expect(textos(preparados, 'remove'), [repo.spell('sanctuary')!.name]);
    expect(fila(audit, 'cantrips'), isNull);
  });

  test('la subclase elegida trae sus rasgos y los números que se movieron', () {
    final audit = levelUpAudit(clerigo(2), clerigo(3), repo);
    final dominio = repo.subclass('life-domain')!;
    expect(textos(fila(audit, 'subclass'), 'value'), [dominio.name]);
    expect(
      audit['features'],
      containsAll(dominio.featuresAt(3).map((f) => f.name)),
    );
    final compiler = CharacterCompiler(repo);
    expect(numero(audit, 'maxHp'), {
      'key': 'maxHp',
      'from': '${compiler.compile(clerigo(2)).maxHp}',
      'to': '${compiler.compile(clerigo(3)).maxHp}',
    });
    // El bonificador por competencia no cambia al 3: no se nombra.
    expect(numero(audit, 'proficiency'), isNull);
  });

  test('una multiclase cuenta el dado y los rasgos de la clase que ganó', () {
    final antes = clerigo(3);
    final despues = antes.copyWith(
      level: 4,
      classHistory: [...antes.classHistory, 'fighter'],
      hpPerLevel: [...antes.hpPerLevel, 6],
    );
    final audit = levelUpAudit(antes, despues, repo);
    final guerrero = repo.characterClass('fighter')!;
    expect(
      ((fila(audit, 'hp')!['lines'] as List).single as Map)['die'],
      guerrero.hitDie,
    );
    expect(
      audit['features'],
      guerrero.featuresAt(1).map((f) => f.name).toList(),
    );
  });

  test('la foto no lleva lo privado y se lee como la misma ficha', () {
    final c = clerigo(4);
    final foto = levelUpSnapshot(c);
    for (final clave in const ['diary', 'background', 'coins', 'combat']) {
      expect(foto.containsKey(clave), isFalse, reason: clave);
    }
    final igual = levelUpAudit(c, Character.fromJson(foto), repo);
    expect(igual['chosen'], isEmpty);
    expect(igual['numbers'], isEmpty);
  });
}
