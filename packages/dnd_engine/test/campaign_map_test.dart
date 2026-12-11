import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

void main() {
  CampaignMap edit(CampaignMap map, List<Map<String, dynamic>> actions) =>
      actions.fold(map, CampaignMapEdits.apply);

  Map<String, dynamic> add(String id, double x, {bool hidden = false}) => {
        'type': 'placeAdd',
        'id': id,
        'scenarioId': 'e-$id',
        'name': id,
        'x': x,
        'y': .5,
        'hidden': hidden,
        'tableText': 'Huele a humo.',
      };

  const reveal = {
    'type': 'fogPaint',
    'x': .25,
    'y': .5,
    'r': .15,
    'reveal': true,
  };

  /// «a» a la vista, «b» oculto en la zona destapada y «c» bajo la niebla.
  final map = edit(CampaignMap.draft(2), [
    add('a', .25),
    add('b', .3, hidden: true),
    add('c', .8),
    {'type': 'tokenPlace', 'member': 'm', 'x': .2, 'y': .4},
    reveal,
  ]);

  test('una versión futura se rechaza y migrar no muta la entrada', () {
    final source = <String, dynamic>{'aspect': 2};
    CampaignMap.migrateJson(source);
    expect(source, {'aspect': 2});
    expect(
      () => CampaignMap.fromJson({
        ...source,
        'schemaVersion': CampaignMap.currentSchemaVersion + 1,
      }),
      throwsA(isA<UnsupportedDataVersionException>()),
    );
  });

  test('un mapa completo va y vuelve igual por JSON', () {
    expect(CampaignMap.fromJson(map.toJson()).toJson(), map.toJson());
  });

  test('una niebla ilegible tapa todo y un lugar repetido se descarta', () {
    final json = map.toJson();
    final read = CampaignMap.fromJson({
      ...json,
      'fog': {...map.fog.toJson(), 'bits': 'AAAA'},
      'places': [
        ...json['places'] as List,
        {'id': 'a', 'name': 'otro'},
      ],
    });
    expect(read.fog.bits, FogMask.covered(2).bits);
    expect(read.places.map((p) => p.name), ['a', 'b', 'c']);
  });

  test('un mapa nace tapado entero y se puede destapar entero', () {
    final draft = CampaignMap.draft(2);
    expect(draft.fog.bits, everyElement(0xFF));
    final open = edit(draft, [
      {'type': 'fogAll', 'reveal': true},
    ]);
    expect(open.fog.bits, everyElement(0));
  });

  test('destapar pinta un círculo redondo en pantalla', () {
    const r = .1;
    const aspect = 2.0;
    final fog = edit(CampaignMap.draft(aspect), [
      {'type': 'fogPaint', 'x': .5, 'y': .5, 'r': r, 'reveal': true},
    ]).fog;
    expect(fog.isCovered(.5, .5), isFalse);
    expect(fog.isCovered(.5 + 1.2 * r, .5), isTrue);
    expect(fog.isCovered(.5, .5 + 0.8 * r * aspect), isFalse);
    expect(fog.isCovered(.5, .5 + 1.2 * r * aspect), isTrue);
  });

  test('el jugador no recibe lo oculto, lo tapado ni el escenario', () {
    final view = edit(map, [
      {'type': 'tokenPlace', 'member': 'ajeno', 'x': .8, 'y': .4},
      {'type': 'tokenPlace', 'member': 'yo', 'x': .9, 'y': .4},
    ]).playerView(self: 'yo');
    final places = view['places'] as List;
    expect(places.map((p) => (p as Map)['id']), ['a']);
    expect(places.single as Map, isNot(contains('scenarioId')));
    // «m» está destapado; «yo», bajo la niebla pero es quien mira.
    expect((view['tokens'] as Map).keys, ['m', 'yo']);
  });

  test('las ediciones rechazan errores y acotan las coordenadas', () {
    expect(() => edit(map, [add('a', .1)]), throwsFormatException);
    expect(
      () => edit(map, [
        {'type': 'volar'},
      ]),
      throwsFormatException,
    );
    final moved = edit(map, [
      {'type': 'placeMove', 'place': 'a', 'x': -1, 'y': 3},
    ]).places.first;
    expect((moved.x, moved.y), (0, 1));
  });

  test('cambiar la imagen vuelve a tapar y conserva lugares y fichas', () {
    final changed = edit(map, [
      {'type': 'imageChanged', 'aspect': 1},
    ]);
    expect(changed.fog.rows, FogMask.cols);
    expect(changed.fog.bits, FogMask.covered(1).bits);
    expect(changed.toJson()['places'], map.toJson()['places']);
    expect(changed.tokens, map.tokens);
  });
}
