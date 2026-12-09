import 'dart:convert';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

const _scores = {
  Ability.strength: 15,
  Ability.dexterity: 12,
  Ability.constitution: 14,
  Ability.intelligence: 10,
  Ability.wisdom: 10,
  Ability.charisma: 10,
};

void main() {
  late ContentRepository repo;
  setUpAll(() async {
    repo = await ContentRepository.loadFromDirectory('lib/assets/srd_2024');
  });

  Character pj({
    String background = 'house-cannith-heir',
    List<AsiChoice> asi = const [],
    List<String> feats = const [],
    RenownState renown = const RenownState(),
    bool enabled = true,
  }) =>
      Character(
        id: 'pj',
        name: 'PJ',
        raceId: 'human',
        classId: 'fighter',
        backgroundId: background,
        level: 8,
        assignedScores: _scores,
        hpPerLevel: List.filled(8, 6),
        asiChoices: asi,
        featIds: feats,
        renown: renown,
        tableConfig: TableConfig(
          optionalRules: enabled ? {renownRuleId} : const {},
        ),
      );

  List<HouseRenown> renownOf(Character c) =>
      CharacterCompiler(repo).compile(c).renown;

  Character act(Character c, Map<String, dynamic> action) =>
      SheetActions.apply(c, repo, action).character;

  test('el heredero con Marca Mayor suma 5 + 2 y la dote de origen no suma',
      () {
    final casa = repo.dragonmarkedHouses['cannith']!;
    final c = pj(asi: [AsiChoice(level: 8, featId: casa.greaterMarkFeatId)]);

    final r = renownOf(c).single;

    expect(r.houseId, casa.id);
    expect(r.sources.map((s) => (s.kind, s.amount)), [
      ('background', 5),
      ('feat', 2),
    ]);
    expect(r.total, 7);
    // Con 7 se alcanza el primer rango y el siguiente es el que sigue en el
    // catálogo: ni el umbral ni el estipendio están escritos en el test.
    final ranks = repo.renownRanks.values.toList();
    final alcanzado = ranks.lastWhere((k) => k.minScore <= r.total);
    final siguiente = ranks.firstWhere((k) => k.minScore > r.total);
    expect(r.rankId, alcanzado.id);
    expect(r.nextAt, siguiente.minScore);
    expect(r.prevAt, alcanzado.minScore);
    expect(r.gpPerDay, alcanzado.gpPerDay);
    expect(r.favorsMax, r.total);
  });

  test('el Agente de Casa no suma a ninguna casa hasta que elige', () {
    final sinCasa = pj(background: 'house-agent');
    expect(renownOf(sinCasa), isEmpty);

    final c = act(sinCasa, {
      'type': 'setRenownHouse',
      'source': 'house-agent',
      'houseId': 'sivis',
    });
    final r = renownOf(c).single;
    expect(r.houseId, 'sivis');
    expect(r.total, 3);
  });

  test('la Marca Aberrante conocida resta 2 y el total no baja de 0', () {
    final c = pj(
      background: 'sage',
      feats: ['aberrant-dragonmark'],
      asi: [AsiChoice(level: 4, featId: 'mark-of-making')],
      renown: const RenownState(aberrantKnownBy: {'cannith'}),
    );
    final r = renownOf(c).single;
    expect(r.aberrantKnown, isTrue);
    expect(r.total, 0);
    expect(r.rankId, isNull);
    expect(r.favorsMax, 0);

    // Sin la dote el interruptor no aplica y no resta.
    final sinDote = pj(
      background: 'sage',
      asi: [AsiChoice(level: 4, featId: 'mark-of-making')],
      renown: const RenownState(aberrantKnownBy: {'cannith'}),
    );
    expect(renownOf(sinDote).single.total, 1);
  });

  test('apagada no calcula nada y al encenderla vuelve lo anotado', () {
    var c = pj();
    c = act(
        c, {'type': 'adjustRenownEarned', 'houseId': 'cannith', 'delta': 1});
    final antes = renownOf(c).single.total;

    c = act(c, {'type': 'setRenownEnabled', 'value': false});
    expect(renownOf(c), isEmpty);
    expect(c.renown.earned['cannith'], 1);

    c = act(c, {'type': 'setRenownEnabled', 'value': true});
    expect(renownOf(c).single.total, antes);
  });

  test('lo ganado acepta saltos de hasta 20 y un negativo grande deja 0', () {
    var c = pj();
    Character ajustar(Character c, int delta) => act(c, {
          'type': 'adjustRenownEarned',
          'houseId': 'cannith',
          'delta': delta,
        });
    c = ajustar(c, 5);
    expect(c.renown.earned['cannith'], 5);
    c = ajustar(c, -9);
    expect(c.renown.earned, isEmpty);
    // Fuera de los límites no toca la ficha.
    expect(ajustar(c, 0).renown.earned, isEmpty);
    expect(ajustar(c, 21).renown.earned, isEmpty);
  });

  test('las acciones respetan los topes y rechazan lo que no corresponde', () {
    var c = pj(
      asi: [AsiChoice(level: 4, featId: 'mark-of-shadow')],
    );
    // Lo ganado no baja de 0.
    final igual = act(c, {
      'type': 'adjustRenownEarned',
      'houseId': 'cannith',
      'delta': -1,
    });
    expect(igual.renown.earned, isEmpty);

    // Con 5 de Heredero ya hay rango: los favores suben hasta el puntaje.
    final total = renownOf(c).single.total;
    for (var i = 0; i < total + 2; i++) {
      c = act(
          c, {'type': 'adjustRenownFavors', 'houseId': 'cannith', 'delta': 1});
    }
    expect(renownOf(c).single.favorsUsed, total);

    // La Marca de Sombra solo puede ser de Phiarlan o de Thuranni.
    final rechazada = act(c, {
      'type': 'setRenownHouse',
      'source': 'mark-of-shadow',
      'houseId': 'cannith',
    });
    expect(jsonEncode(rechazada.toJson()), jsonEncode(c.toJson()));
    final valida = act(c, {
      'type': 'setRenownHouse',
      'source': 'mark-of-shadow',
      'houseId': 'phiarlan',
    });
    expect(valida.renown.houseChoices['mark-of-shadow'], 'phiarlan');
  });

  test('RenownState sobrevive al JSON y una ficha sin renown se lee vacía', () {
    const estado = RenownState(
      earned: {'cannith': 3},
      favorsUsed: {'cannith': 1},
      aberrantKnownBy: {'sivis'},
      houseChoices: {'house-agent': 'sivis'},
    );
    final c = pj(renown: estado);
    final releida = Character.fromJson(
      (jsonDecode(jsonEncode(c.toJson())) as Map).cast<String, dynamic>(),
    );
    expect(releida.renown.toJson(), estado.toJson());

    final json = pj().toJson();
    expect(json.containsKey('renown'), isFalse);
    expect(Character.fromJson(json).renown.isEmpty, isTrue);
  });
}
