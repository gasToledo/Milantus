import 'dart:convert';
import 'dart:typed_data';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:dnd_server/src/ai/portrait_generation_service.dart';
import 'package:dnd_server/src/app.dart';
import 'package:dnd_server/src/import/import_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'fakes/fake_auth_dependencies.dart';
import 'fakes/fake_portrait_provider.dart';
import 'fakes/in_memory_campaign_map_repository.dart';
import 'fakes/in_memory_campaign_repository.dart';
import 'fakes/in_memory_chapter_repository.dart';
import 'fakes/in_memory_character_repository.dart';
import 'fakes/in_memory_encounter_repository.dart';
import 'fakes/in_memory_event_repository.dart';
import 'fakes/in_memory_homebrew_repository.dart';
import 'fakes/in_memory_item_grant_repository.dart';
import 'fakes/in_memory_level_up_repository.dart';
import 'fakes/in_memory_note_repository.dart';
import 'fakes/in_memory_npc_repository.dart';
import 'fakes/in_memory_portrait_blob_store.dart';
import 'fakes/in_memory_renown_grant_repository.dart';
import 'fakes/in_memory_repository_transaction_runner.dart';
import 'fakes/in_memory_scenario_repository.dart';
import 'fakes/in_memory_script_repository.dart';
import 'fakes/in_memory_settings_repository.dart';

/// El mapa de la campaña: el DM lo escribe, y al jugador le llega solo si está
/// visible y sin lo que no tiene que ver.
void main() {
  late FakeAuthDependencies fakeAuth;
  late InMemoryPortraitBlobStore portraits;
  late Handler handler;

  setUp(() {
    fakeAuth = FakeAuthDependencies();
    final characters = InMemoryCharacterRepository();
    final campaigns = InMemoryCampaignRepository(characters);
    final chapters = InMemoryChapterRepository(campaigns);
    final notes = InMemoryNoteRepository(campaigns, chapters);
    final encounters = InMemoryEncounterRepository(campaigns);
    final events = InMemoryEventRepository();
    final npcs = InMemoryNpcRepository(campaigns, characters);
    final homebrew = InMemoryHomebrewRepository();
    final levelUps = InMemoryLevelUpRepository(campaigns);
    final itemGrants = InMemoryItemGrantRepository(characters);
    final renownGrants = InMemoryRenownGrantRepository(characters);
    portraits = InMemoryPortraitBlobStore();
    handler = buildHandler(
      auth: fakeAuth.dependencies,
      portraits: portraits,
      generation: PortraitGenerationService([
        FakePortraitProvider(id: 'pollinations', name: 'Pollinations'),
      ]),
      importBackup: ({required userId, required bundle}) async =>
          const ImportResult(charactersImported: 0, portraitsImported: 0),
      importHomebrew: ({required userId, required content}) async => 0,
      characters: characters,
      campaigns: campaigns,
      campaignMaps: InMemoryCampaignMapRepository(campaigns),
      chapters: chapters,
      notes: notes,
      encounters: encounters,
      events: events,
      npcs: npcs,
      transactions: InMemoryRepositoryTransactionRunner(
        characters: characters,
        campaigns: campaigns,
        chapters: chapters,
        events: events,
        npcs: npcs,
        encounters: encounters,
        homebrew: homebrew,
        levelUps: levelUps,
        itemGrants: itemGrants,
        renownGrants: renownGrants,
      ),
      homebrew: homebrew,
      levelUps: levelUps,
      itemGrants: itemGrants,
      renownGrants: renownGrants,
      settings: InMemorySettingsRepository(),
      scenarios: InMemoryScenarioRepository(campaigns, npcs),
      scripts: InMemoryScriptRepository(),
    );
  });

  const pngBytes = [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    1, 2, 3, 4,
  ];
  final image = base64Encode(pngBytes);

  const dmMaps = '/api/campaigns/mesa/maps';

  /// La ruta del mapa que sube [dmWithMap].
  late String dmMap;
  String playerMapOf(String memberId) =>
      '/api/characters/sagan/campaigns/$memberId/map';

  Future<String> login(String subject) async {
    fakeAuth.nextVerifiedSubject = subject;
    final callback = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/auth/callback?code=c&state=x'),
      ),
    );
    return RegExp(
      r'dnd_session=([^;]+)',
    ).firstMatch(callback.headers['set-cookie']!)!.group(1)!;
  }

  Future<Response> send(
    String method,
    String path, {
    required String token,
    Object? body,
    Map<String, String> headers = const {},
  }) async => handler(
    Request(
      method,
      Uri.parse('http://localhost$path'),
      headers: {'cookie': 'dnd_session=$token', ...headers},
      body: body == null ? null : jsonEncode(body),
    ),
  );

  /// La petición que tiene que salir bien: devuelve el cuerpo.
  Future<Map<String, dynamic>> ok(
    String method,
    String path, {
    required String token,
    Object? body,
  }) async {
    final response = await send(method, path, token: token, body: body);
    final text = await response.readAsString();
    expect(response.statusCode, 200, reason: '$method $path: $text');
    return (jsonDecode(text) as Map).cast<String, dynamic>();
  }

  Future<int> status(
    String method,
    String path, {
    required String token,
    Object? body,
  }) async => (await send(method, path, token: token, body: body)).statusCode;

  /// Sube un mapa a la mesa y devuelve su ruta.
  Future<String> newMap(String dm, String name) async {
    final created = await ok(
      'POST',
      dmMaps,
      token: dm,
      body: {'name': name, 'image': image, 'aspect': 1.5},
    );
    return '$dmMaps/${created['id']}';
  }

  /// Un DM con la campaña «mesa» y su mapa recién subido.
  Future<String> dmWithMap() async {
    final dm = await login('dm');
    await ok(
      'POST',
      '/api/campaigns',
      token: dm,
      body: {
        'campaign': {'id': 'mesa', 'name': 'La mesa'},
      },
    );
    dmMap = await newMap(dm, 'La ciudad');
    return dm;
  }

  Map<String, dynamic> sheetOf(String character) => {
    'id': character,
    'name': character,
    'raceId': 'human',
    'classId': 'fighter',
    'backgroundId': 'soldier',
    'assignedScores': <String, dynamic>{},
  };

  /// Un jugador con su personaje vinculado a la mesa.
  Future<({String token, String memberId})> joinTable(
    String dm, {
    String subject = 'jugador',
    String character = 'sagan',
  }) async {
    final player = await login(subject);
    await ok(
      'POST',
      '/api/characters',
      token: player,
      body: {'character': sheetOf(character)},
    );
    final shared = await ok(
      'POST',
      '/api/characters/$character/share',
      token: player,
    );
    await ok(
      'POST',
      '/api/campaigns/mesa/members',
      token: dm,
      body: {'code': shared['code']},
    );
    final members = await ok('GET', '/api/campaigns/mesa/members', token: dm);
    return (
      token: player,
      memberId:
          (members['members'] as List).firstWhere(
                (m) => m['character']['id'] == character,
              )['memberId']
              as String,
    );
  }

  /// Aplica las acciones del motor sobre lo guardado, como hace el cliente.
  Future<void> edit(
    String dm,
    List<Map<String, dynamic>> actions, {
    String? path,
  }) async {
    final current = await ok('GET', path ?? dmMap, token: dm);
    var map = CampaignMap.fromJson(current['map'] as Map<String, dynamic>);
    for (final action in actions) {
      map = CampaignMapEdits.apply(map, action);
    }
    await ok(
      'PUT',
      path ?? dmMap,
      token: dm,
      body: {'map': map.toJson(), 'version': current['version']},
    );
  }

  const share = {'type': 'share', 'shared': true};

  /// Tres lugares sobre un escenario con portada: uno a la vista, uno oculto en
  /// la misma zona destapada y uno bajo la niebla.
  Future<void> addPlaces(String dm) async {
    final scenario = await ok(
      'POST',
      '/api/scenarios',
      token: dm,
      body: {'name': 'La cripta', 'image': image},
    );
    Map<String, dynamic> place(String id, double at, {bool hidden = false}) => {
      'type': 'placeAdd',
      'id': id,
      'name': id,
      'x': at,
      'y': at,
      'hidden': hidden,
      'scenarioId': scenario['id'],
    };
    await edit(dm, [
      share,
      {'type': 'fogPaint', 'x': .2, 'y': .2, 'r': .1, 'reveal': true},
      place('visible', .2),
      place('oculto', .21, hidden: true),
      place('niebla', .8),
    ]);
  }

  test('el DM sube el mapa, lo guarda y una versión vieja no pisa', () async {
    final dm = await dmWithMap();
    final read = await ok('GET', dmMap, token: dm);
    final body = {'map': read['map'], 'version': read['version']};

    final saved = await ok('PUT', dmMap, token: dm, body: body);
    expect(saved['version'], greaterThan(read['version'] as int));
    expect(await status('PUT', dmMap, token: dm, body: body), 409);
  });

  test('la proporción solo cambia con la imagen', () async {
    final dm = await dmWithMap();
    final read = await ok('GET', dmMap, token: dm);

    expect(
      await status(
        'PUT',
        dmMap,
        token: dm,
        body: {
          'map': CampaignMap.draft(2).toJson(),
          'version': read['version'],
        },
      ),
      400,
    );
  });

  test('otra cuenta no lee ni toca el mapa de una campaña ajena', () async {
    final dm = await dmWithMap();
    final other = await login('otro');
    final before = await ok('GET', dmMap, token: dm);

    for (final (method, path, body) in <(String, String, Object?)>[
      ('GET', dmMap, null),
      ('PUT', dmMap, {'map': before['map'], 'version': before['version']}),
      ('PUT', '$dmMap/image', {'image': image, 'aspect': 1.5}),
      ('GET', '$dmMap/image', null),
      ('GET', dmMaps, null),
      ('POST', dmMaps, {'name': 'Intruso', 'image': image, 'aspect': 1.5}),
      ('PUT', '$dmMap/name', {'name': 'Intruso'}),
      ('DELETE', dmMap, null),
    ]) {
      expect(
        await status(method, path, token: other, body: body),
        404,
        reason: '$method $path',
      );
    }
    expect(await ok('GET', dmMap, token: dm), before);
  });

  test('prender un mapa apaga el que estaba en la mesa', () async {
    final dm = await dmWithMap();
    final (token: player, :memberId) = await joinTable(dm);
    final second = await newMap(dm, 'La cripta');
    await edit(dm, [share]);
    final first = await send('GET', playerMapOf(memberId), token: player);
    await edit(dm, [
      share,
      {'type': 'fogPaint', 'x': .5, 'y': .5, 'r': .1, 'reveal': true},
    ], path: second);

    final list = (await ok('GET', dmMaps, token: dm))['maps'] as List;
    expect([for (final map in list) map['shared']], [false, true]);
    // Con el `ETag` del anterior no hay 304: es otro mapa.
    final now = await send(
      'GET',
      playerMapOf(memberId),
      token: player,
      headers: {'if-none-match': first.headers['etag']!},
    );
    expect(now.statusCode, 200);
    final seen = jsonDecode(await now.readAsString()) as Map;
    final shown = await ok('GET', second, token: dm);
    expect(seen['map']['fog'], shown['map']['fog']);
  });

  test('un guardado viejo no apaga el mapa de la mesa', () async {
    final dm = await dmWithMap();
    final second = await newMap(dm, 'La cripta');
    await edit(dm, [share]);
    final read = await ok('GET', second, token: dm);
    final map = CampaignMapEdits.apply(
      CampaignMap.fromJson(read['map'] as Map<String, dynamic>),
      share,
    );

    expect(
      await status(
        'PUT',
        second,
        token: dm,
        body: {'map': map.toJson(), 'version': (read['version'] as int) - 1},
      ),
      409,
    );
    expect((await ok('GET', dmMap, token: dm))['map']['shared'], isTrue);
  });

  test(
    'renombrar cambia la lista, y el nombre no puede quedar vacío',
    () async {
      final dm = await dmWithMap();
      Future<int> rename(String name) =>
          status('PUT', '$dmMap/name', token: dm, body: {'name': name});

      expect(await rename('  El puerto  '), 204);
      expect(await rename('   '), 400);
      final list = (await ok('GET', dmMaps, token: dm))['maps'] as List;
      expect(list.single['name'], 'El puerto');
    },
  );

  test('borrar el mapa de la mesa deja al jugador sin mapa', () async {
    final dm = await dmWithMap();
    final (token: player, :memberId) = await joinTable(dm);
    await newMap(dm, 'La cripta');
    await edit(dm, [share]);

    expect(await status('DELETE', dmMap, token: dm), 204);
    expect(await status('GET', playerMapOf(memberId), token: player), 404);
  });

  test('el jugador lo recibe solo cuando está visible', () async {
    final dm = await dmWithMap();
    final (token: player, :memberId) = await joinTable(dm);
    final playerMap = playerMapOf(memberId);

    for (final path in [playerMap, '$playerMap/image']) {
      expect(await status('GET', path, token: player), 404, reason: path);
    }
    await edit(dm, [share]);
    for (final path in [playerMap, '$playerMap/image']) {
      expect(await status('GET', path, token: player), 200, reason: path);
    }
  });

  test('al jugador no le llega lo oculto ni lo que tapa la niebla', () async {
    final dm = await dmWithMap();
    final (token: player, :memberId) = await joinTable(dm);
    final playerMap = playerMapOf(memberId);
    await addPlaces(dm);

    final places =
        (await ok('GET', playerMap, token: player))['map']['places'] as List;
    expect(places.single['id'], 'visible');
    expect(places.single, isNot(contains('scenarioId')));
  });

  test('la portada llega solo de un lugar a la vista', () async {
    final dm = await dmWithMap();
    final (token: player, :memberId) = await joinTable(dm);
    final playerMap = playerMapOf(memberId);
    await addPlaces(dm);

    Future<int> cover(String place) =>
        status('GET', '$playerMap/places/$place/cover', token: player);

    expect(await cover('visible'), 200);
    expect(await cover('oculto'), 404);
    expect(await cover('niebla'), 404);
  });

  test('un mapa sin cambios responde 304, y uno renombrado no', () async {
    final dm = await dmWithMap();
    final (token: player, :memberId) = await joinTable(dm);
    final playerMap = playerMapOf(memberId);
    await edit(dm, [share]);
    final first = await send('GET', playerMap, token: player);
    Future<Response> again() => send(
      'GET',
      playerMap,
      token: player,
      headers: {'if-none-match': first.headers['etag']!},
    );

    expect((await again()).statusCode, 304);
    // Renombrar no sube la versión: el nombre nuevo igual tiene que llegar.
    expect(
      await status(
        'PUT',
        '$dmMap/name',
        token: dm,
        body: {'name': 'El puerto'},
      ),
      204,
    );
    final renamed = await again();
    expect(renamed.statusCode, 200);
    expect(jsonDecode(await renamed.readAsString())['name'], 'El puerto');
  });

  test(
    'el jugador lee el retrato de un compañero a la vista, y no el de uno bajo '
    'la niebla',
    () async {
      final dm = await dmWithMap();
      final player = await joinTable(dm);

      /// Un compañero con retrato guardado en su cuenta.
      Future<({String memberId, String file})> mate(String name) async {
        final joined = await joinTable(dm, subject: name, character: name);
        final me = await ok('GET', '/api/me', token: joined.token);
        final key = await portraits.save(
          userId: me['userId'] as String,
          characterId: name,
          bytes: Uint8List.fromList(pngBytes),
        );
        final list = await ok('GET', '/api/characters', token: joined.token);
        // La misma ficha que creó `joinTable`, ahora con su retrato.
        await ok(
          'PUT',
          '/api/characters/$name',
          token: joined.token,
          body: {
            'expectedVersion': (list['characters'] as List).single['version'],
            'character': {
              ...sheetOf(name),
              'portraitPaths': [key],
            },
          },
        );
        return (memberId: joined.memberId, file: key.split('/').last);
      }

      final seen = await mate('bruna');
      final fogged = await mate('carla');
      await edit(dm, [
        share,
        {'type': 'fogPaint', 'x': .2, 'y': .2, 'r': .1, 'reveal': true},
        {'type': 'tokenPlace', 'member': seen.memberId, 'x': .2, 'y': .2},
        {'type': 'tokenPlace', 'member': fogged.memberId, 'x': .8, 'y': .8},
      ]);
      Future<int> portrait(String memberId, String file) => status(
        'GET',
        '${playerMapOf(player.memberId)}/portraits/$memberId/$file',
        token: player.token,
      );

      expect(await portrait(seen.memberId, seen.file), 200);
      expect(await portrait(fogged.memberId, fogged.file), 404);
      expect(await portrait(seen.memberId, fogged.file), 404);
    },
  );

  test(
    'el ping del DM le llega al jugador, y otro DM no puede señalar',
    () async {
      final dm = await dmWithMap();
      final (token: player, :memberId) = await joinTable(dm);
      await edit(dm, [share]);
      Future<Response> read() =>
          send('GET', playerMapOf(memberId), token: player);
      final before = await read();
      const point = {'x': .25, 'y': .75};

      expect(await status('POST', '$dmMap/ping', token: dm, body: point), 204);
      final after = await read();
      final ping = jsonDecode(await after.readAsString())['ping'] as Map;
      expect({'x': ping['x'], 'y': ping['y']}, point);
      // Y a la pantalla de la mesa, que consulta la lista del DM.
      final list = (await ok('GET', dmMaps, token: dm))['maps'] as List;
      expect(list.single['ping'], ping);
      expect(after.headers['etag'], isNot(before.headers['etag']));

      final other = await login('otro');
      expect(
        await status('POST', '$dmMap/ping', token: other, body: point),
        404,
      );
    },
  );

  test(
    'un PNJ a la vista le llega al jugador sin nombre, y uno bajo la niebla o '
    'quitado de la campaña no',
    () async {
      final dm = await dmWithMap();
      final player = await joinTable(dm);
      final dmId = (await ok('GET', '/api/me', token: dm))['userId'] as String;

      /// Un PNJ de la campaña con retrato.
      Future<({String id, String file})> npc(String name) async {
        final created = await ok(
          'POST',
          '/api/npcs',
          token: dm,
          body: {
            'npc': {'id': 'x', 'name': name, 'sheetKind': 'none'},
          },
        );
        final document = created['npc'] as Map<String, dynamic>;
        final id = document['id'] as String;
        final key = await portraits.save(
          userId: dmId,
          characterId: id,
          bytes: Uint8List.fromList(pngBytes),
        );
        await ok(
          'PUT',
          '/api/npcs/$id',
          token: dm,
          body: {
            'npc': {
              ...document,
              'portraitPaths': [key],
            },
          },
        );
        await ok('PUT', '/api/campaigns/mesa/npcs/$id', token: dm, body: {});
        return (id: id, file: key.split('/').last);
      }

      final seen = await npc('Toblen');
      final fogged = await npc('Garrick');
      await edit(dm, [
        share,
        {'type': 'fogPaint', 'x': .2, 'y': .2, 'r': .1, 'reveal': true},
        {'type': 'tokenPlace', 'member': seen.id, 'x': .2, 'y': .2},
        {'type': 'tokenPlace', 'member': fogged.id, 'x': .8, 'y': .8},
      ]);
      final path = playerMapOf(player.memberId);
      Future<int> portrait(({String id, String file}) npc) => status(
        'GET',
        '$path/portraits/${npc.id}/${npc.file}',
        token: player.token,
      );

      final view = await ok('GET', path, token: player.token);
      expect((view['map']['tokens'] as Map).keys, [seen.id]);
      expect(view['members'].single['id'], seen.id);
      expect(jsonEncode(view), isNot(contains('Toblen')));
      expect(await portrait(seen), 200);
      expect(await portrait(fogged), 404);

      await send('DELETE', '/api/campaigns/mesa/npcs/${seen.id}', token: dm);
      final after = await ok('GET', path, token: player.token);
      expect(after['map']['tokens'], isEmpty);
      expect(await portrait(seen), 404);
    },
  );

  test('la ficha de quien ya no está en la mesa no viaja', () async {
    final dm = await dmWithMap();
    final member = await joinTable(dm);
    final other = await joinTable(dm, subject: 'otra', character: 'bruna');
    await edit(dm, [
      share,
      for (final id in [member.memberId, other.memberId])
        {'type': 'tokenPlace', 'member': id, 'x': .5, 'y': .5},
    ]);
    Future<Object?> tokens() async =>
        (await ok('GET', dmMap, token: dm))['map']['tokens'];
    expect(await tokens(), contains(member.memberId));

    // Las dos están bajo la niebla: cada jugador recibe solo la suya.
    final seen = await ok(
      'GET',
      playerMapOf(member.memberId),
      token: member.token,
    );
    expect(seen['map']['tokens'].keys, [member.memberId]);
    expect(seen['members'].single['id'], member.memberId);

    final left = await send(
      'DELETE',
      '/api/campaign-links/${member.memberId}',
      token: member.token,
    );
    expect(left.statusCode, lessThan(300));
    expect((await tokens() as Map).keys, [other.memberId]);
  });
}
