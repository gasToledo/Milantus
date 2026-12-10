import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

void main() {
  late ContentRepository repo;
  late CharacterCompiler compiler;

  setUpAll(() async {
    repo = await ContentRepository.loadFromDirectory('lib/assets/srd_2024');
    compiler = CharacterCompiler(repo);
  });

  Character personaje(
    String classId,
    int level, {
    String? subclassId,
    List<String> skills = const [],
    List<String> classHistory = const [],
    Map<String, List<String>> featureChoices = const {},
  }) =>
      Character(
        id: 'p',
        name: 'Prueba',
        raceId: 'human',
        classId: classId,
        subclassId: subclassId,
        backgroundId: 'sage',
        level: level,
        classHistory: classHistory,
        assignedScores: {for (final a in Ability.values) a: 14},
        hpPerLevel: List.filled(level, 6),
        chosenSkills: skills,
        featureChoices: featureChoices,
      );

  test('Talento Fiable: con competencia el total no baja de 10 + el bono', () {
    final s = compiler.compile(personaje('rogue', 7, skills: ['stealth']));
    expect(s.skillFloor('stealth'), 10 + s.skillModifier('stealth'));
    expect(s.skillProficiencies, isNot(contains('athletics')));
    expect(s.skillFloor('athletics'), isNull);
    expect(
        compiler.compile(personaje('rogue', 6)).skillFloor('stealth'), isNull);
  });

  test('Poderío Indómito: pruebas y salvaciones de Fuerza no bajan de ella',
      () {
    final s = compiler.compile(personaje('barbarian', 18));
    final fuerza = s.abilityScores[Ability.strength];
    expect(s.abilityCheckFloor(Ability.strength), fuerza);
    expect(s.savingThrowFloor(Ability.strength), fuerza);
    expect(s.skillFloor('athletics'), fuerza);
    expect(s.abilityCheckFloor(Ability.dexterity), isNull);
  });

  test('Lanzamiento Potente suma Sabiduría solo a los trucos que dañan', () {
    final s = compiler.compile(personaje('cleric', 7, featureChoices: const {
      'blessed-strikes': ['blessed-strikes-potent-spellcasting'],
    }));
    final bonos = s.spellDamageBonuses;
    expect(bonos['sacred-flame']!.single.bonus,
        s.abilityModifiers[Ability.wisdom]);
    for (final id in bonos.keys) {
      expect(repo.spell(id)!.isCantrip, isTrue, reason: id);
      expect(repo.spell(id)!.classes, contains('cleric'), reason: id);
    }
    // Sus dados se suman a una tirada: no son daño.
    expect(bonos.keys, isNot(contains('guidance')));
    expect(bonos.keys, isNot(contains('resistance')));
  });

  test('Secretos Mágicos suma las otras listas solo a la del Bardo', () {
    final s = compiler.compile(personaje('bard', 11,
        classHistory: [...List.filled(10, 'bard'), 'ranger']));
    final suma = s.spellListAdditionsFor('bard');
    expect(suma, containsAll(['fireball', 'spirit-guardians']));
    expect(suma.where((id) => repo.spell(id)!.isCantrip), isEmpty);
    expect(s.spellListAdditionsFor('ranger'), isEmpty);
  });

  test('Hablante de la Naturaleza concede el ritual sin usos que gastar', () {
    final s =
        compiler.compile(personaje('barbarian', 10, subclassId: 'wild-heart'));
    final ritual =
        s.innateSpells.singleWhere((x) => x.spellId == 'commune-with-nature');
    expect(ritual.use, InnateSpellUse.ritualOnly);
    expect(ritual.freeUses, 0);
    expect(s.resources.map((r) => r.id),
        isNot(contains(innateSpellResourceId('commune-with-nature'))));
  });
}
