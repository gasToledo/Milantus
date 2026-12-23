import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dnd_engine/backup_export.dart' as backup;
import 'package:dnd_engine/dnd_engine.dart';
import 'package:dnd_server/src/ai/portrait_generation_service.dart';
import 'package:dnd_server/src/app.dart';
import 'package:dnd_server/src/import/import_service.dart';
import 'package:dnd_server/src/import/npc_bundle.dart';
import 'package:image/image.dart' as img;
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
import 'fakes/in_memory_renown_grant_repository.dart';
import 'fakes/in_memory_level_up_repository.dart';
import 'fakes/in_memory_note_repository.dart';
import 'fakes/in_memory_npc_repository.dart';
import 'fakes/in_memory_portrait_blob_store.dart';
import 'fakes/in_memory_repository_transaction_runner.dart';
import 'fakes/in_memory_scenario_repository.dart';
import 'fakes/in_memory_script_repository.dart';
import 'fakes/in_memory_settings_repository.dart';

/// Rutas de PNJ del Modo DM y las fronteras que las rodean: que la ficha de un
/// PNJ nunca se comporte como la de un jugador y que ningún jugador vea un
/// dato de un PNJ.
void main() {
  late FakeAuthDependencies fakeAuth;
  late InMemoryPortraitBlobStore portraits;
  late InMemoryCharacterRepository characters;
  late InMemoryCampaignRepository campaigns;
  late _EncounterRepositoryWithFailingSave encounters;
  late InMemoryNpcRepository npcs;
  late InMemoryHomebrewRepository homebrew;
  late Handler handler;

  setUp(() {
    fakeAuth = FakeAuthDependencies();
    portraits = InMemoryPortraitBlobStore();
    characters = InMemoryCharacterRepository();
    campaigns = InMemoryCampaignRepository(characters);
    final chapters = InMemoryChapterRepository(campaigns);
    final notes = InMemoryNoteRepository(campaigns, chapters);
    encounters = _EncounterRepositoryWithFailingSave(campaigns);
    campaigns
      ..playerChaptersFor = chapters.listFor
      ..playerNotesFor = notes.listFor
      ..playerBattlesFor = encounters.logsFor;
    final events = InMemoryEventRepository();
    npcs = InMemoryNpcRepository(campaigns, characters);
    homebrew = InMemoryHomebrewRepository();
    final levelUps = InMemoryLevelUpRepository(campaigns);
    final itemGrants = InMemoryItemGrantRepository(characters);
    final renownGrants = InMemoryRenownGrantRepository(characters);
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
      campaignMaps: InMemoryCampaignMapRepository(campaigns),
      scripts: InMemoryScriptRepository(),
    );
  });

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

  String userIdOf(String subject) => fakeAuth.accountsBySubject[subject]!;

  Future<({int status, String body})> send(
    String method,
    String path, {
    required String token,
    Object? body,
  }) async {
    final response = await handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: {'cookie': 'dnd_session=$token'},
        body: body == null ? null : jsonEncode(body),
      ),
    );
    // Tolerante porque algunas respuestas son imágenes, no texto.
    final bytes = await response.read().expand((chunk) => chunk).toList();
    return (
      status: response.statusCode,
      body: utf8.decode(bytes, allowMalformed: true),
    );
  }

  Map<String, dynamic> decode(String body) =>
      (jsonDecode(body) as Map).cast<String, dynamic>();

  Map<String, dynamic> characterJson(String id, {String name = 'Sagan'}) => {
    'id': id,
    'name': name,
    'raceId': 'human',
    'classId': 'fighter',
    'backgroundId': 'soldier',
    'assignedScores': <String, dynamic>{},
  };

  const bandit = Creature(
    id: 'bandit',
    name: 'Bandido',
    source: ContentSource.srd2024,
    kind: 'Humanoide Mediano o Pequeño, neutral',
    ac: '12',
    hp: '11',
  );

  Map<String, dynamic> npcJson(
    String name, {
    NpcSheetKind kind = NpcSheetKind.none,
    Creature? block,
    String id = 'lo-que-mande-el-cliente',
  }) => Npc(
    id: id,
    name: name,
    sheetKind: kind,
    block: block,
    baseCreatureId: block?.id,
    baseCreatureName: block?.name,
    background: 'TRASFONDO-SECRETO',
    notes: const [
      DiaryEntry(entryId: 'nota', title: 'NOTA-SECRETA', body: 'texto'),
    ],
  ).toJson();

  Future<Map<String, dynamic>> createNpc(
    String token,
    String name, {
    NpcSheetKind kind = NpcSheetKind.none,
    Creature? block,
  }) async {
    final response = await send(
      'POST',
      '/api/npcs',
      token: token,
      body: {
        'npc': npcJson(name, kind: kind, block: block),
        if (kind == NpcSheetKind.character)
          'character': characterJson('villano', name: name),
      },
    );
    expect(response.status, 200, reason: response.body);
    return decode(response.body);
  }

  Future<void> createCampaign(String token, String id) async {
    final response = await send(
      'POST',
      '/api/campaigns',
      token: token,
      body: {
        'campaign': {'id': id, 'name': 'Campaña $id'},
      },
    );
    expect(response.status, 200, reason: response.body);
  }

  Uint8List png() =>
      Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));

  group('la ficha de un PNJ no es un personaje', () {
    test('no aparece en el listado de personajes', () async {
      final token = await login('dm');
      await send(
        'POST',
        '/api/characters',
        token: token,
        body: {'character': characterJson('sagan')},
      );
      await createNpc(token, 'Maerith', kind: NpcSheetKind.character);

      final listed = decode(
        (await send('GET', '/api/characters', token: token)).body,
      );
      expect(
        [for (final c in listed['characters']) c['character']['name']],
        ['Sagan'],
      );
    });

    // La ficha se guarda por `PUT /api/characters/:id`, que exige la versión:
    // si `/api/npcs/:id` no la trajera, el DM no podría guardarla.
    test('se guarda con la versión que trae el PNJ', () async {
      final token = await login('dm');
      final created = await createNpc(
        token,
        'Maerith',
        kind: NpcSheetKind.character,
      );
      final npcId = created['npc']['id'] as String;
      final sheetId = created['npc']['characterId'] as String;
      Future<Map<String, dynamic>> read() async =>
          decode((await send('GET', '/api/npcs/$npcId', token: token)).body);

      final before = await read();
      final saved = await send(
        'PUT',
        '/api/characters/$sheetId',
        token: token,
        body: {
          'character': {...before['character'], 'name': 'Maerith la Gris'},
          'expectedVersion': before['version'],
        },
      );
      expect(saved.status, 200, reason: saved.body);

      final after = await read();
      expect(after['character']['name'], 'Maerith la Gris');
      expect(after['version'], isNot(before['version']));
    });

    test('borrarla por la ruta de personajes no la toca', () async {
      final token = await login('dm');
      final created = await createNpc(
        token,
        'Maerith',
        kind: NpcSheetKind.character,
      );
      final sheetId = created['npc']['characterId'] as String;
      final key = await portraits.save(
        userId: userIdOf('dm'),
        characterId: sheetId,
        bytes: png(),
      );

      final deleted = await send(
        'DELETE',
        '/api/characters/$sheetId',
        token: token,
      );

      expect(deleted.status, 200);
      expect(await characters.findNpcSheet(userIdOf('dm'), sheetId), isNotNull);
      expect(
        await portraits.read(userId: userIdOf('dm'), portraitKey: key),
        isNotNull,
      );
    });

    test('no se le puede pedir un código para compartir', () async {
      final token = await login('dm');
      final created = await createNpc(
        token,
        'Maerith',
        kind: NpcSheetKind.character,
      );
      final sheetId = created['npc']['characterId'] as String;

      final shared = await send(
        'POST',
        '/api/characters/$sheetId/share',
        token: token,
      );

      expect(shared.status, 404);
    });

    test(
      'un código que apunta a una ficha de PNJ no la sienta a la mesa',
      () async {
        final token = await login('dm');
        await createCampaign(token, 'mesa');
        final created = await createNpc(
          token,
          'Maerith',
          kind: NpcSheetKind.character,
        );
        final code = campaigns.plantShareCode(
          ownerUserId: userIdOf('dm'),
          characterId: created['npc']['characterId'] as String,
        );

        final redeemed = await send(
          'POST',
          '/api/campaigns/mesa/members',
          token: token,
          body: {'code': code},
        );

        expect(redeemed.status, 404);
        final members = decode(
          (await send('GET', '/api/campaigns/mesa/members', token: token)).body,
        );
        expect(members['members'], isEmpty);
      },
    );
  });

  group('/api/npcs', () {
    test('crea los tres tipos con id del servidor', () async {
      final token = await login('dm');
      final none = await createNpc(token, 'Toblen');
      final block = await createNpc(
        token,
        'Garrick',
        kind: NpcSheetKind.block,
        block: bandit,
      );
      final sheet = await createNpc(
        token,
        'Maerith',
        kind: NpcSheetKind.character,
      );

      expect(none['npc']['id'], startsWith('npc-'));
      expect(none['npc'], isNot(contains('block')));
      expect(block['npc']['block']['hp'], '11');
      expect(block['npc']['baseCreatureName'], 'Bandido');
      expect(sheet['character']['name'], 'Maerith');
      expect(sheet['npc']['characterId'], sheet['character']['id']);

      final listed = decode(
        (await send('GET', '/api/npcs', token: token)).body,
      );
      expect([
        for (final n in listed['npcs']) n['npc']['name'],
      ], containsAll(['Toblen', 'Garrick', 'Maerith']));
    });

    test('sin nombre no se crea', () async {
      final token = await login('dm');
      final response = await send(
        'POST',
        '/api/npcs',
        token: token,
        body: {'npc': npcJson('  ')},
      );
      expect(response.status, 400);
    });

    test('un PNJ ajeno responde igual que uno inexistente', () async {
      final tokenA = await login('dm-a');
      final created = await createNpc(tokenA, 'Toblen');
      final id = created['npc']['id'] as String;
      final tokenB = await login('dm-b');

      final ajeno = await send('GET', '/api/npcs/$id', token: tokenB);
      final inexistente = await send(
        'GET',
        '/api/npcs/npc-no-existe',
        token: tokenB,
      );
      expect(ajeno.status, 404);
      expect(ajeno.body, inexistente.body);

      final edited = await send(
        'PUT',
        '/api/npcs/$id',
        token: tokenB,
        body: {'npc': npcJson('Robado', id: id)},
      );
      expect(edited.status, 404);

      await send('DELETE', '/api/npcs/$id', token: tokenB);
      expect(await npcs.find(userIdOf('dm-a'), id), isNotNull);
      expect((await npcs.find(userIdOf('dm-a'), id))!.npc.name, 'Toblen');
    });

    test('el tipo no se puede cambiar', () async {
      final token = await login('dm');
      final created = await createNpc(token, 'Toblen');
      final id = created['npc']['id'] as String;

      final response = await send(
        'PUT',
        '/api/npcs/$id',
        token: token,
        body: {
          'npc': npcJson(
            'Toblen',
            id: id,
            kind: NpcSheetKind.block,
            block: bandit,
          ),
        },
      );

      expect(response.status, 400);
      expect(
        (await npcs.find(userIdOf('dm'), id))!.npc.sheetKind,
        NpcSheetKind.none,
      );
    });

    test('borrar se lleva ficha, vínculos y retratos', () async {
      final token = await login('dm');
      await createCampaign(token, 'mesa');
      final created = await createNpc(
        token,
        'Maerith',
        kind: NpcSheetKind.character,
      );
      final id = created['npc']['id'] as String;
      final sheetId = created['npc']['characterId'] as String;
      await send('PUT', '/api/campaigns/mesa/npcs/$id', token: token);
      final key = await portraits.save(
        userId: userIdOf('dm'),
        characterId: sheetId,
        bytes: png(),
      );

      final deleted = await send('DELETE', '/api/npcs/$id', token: token);

      expect(deleted.status, 200);
      expect(await npcs.find(userIdOf('dm'), id), isNull);
      expect(await characters.findNpcSheet(userIdOf('dm'), sheetId), isNull);
      expect(npcs.statusOf(userIdOf('dm'), 'mesa', id), isNull);
      final read = await send('GET', '/api/portraits/$key', token: token);
      expect(read.status, 404);
    });
  });

  group('/api/campaigns/<id>/npcs', () {
    test('vincular nace vivo y repetir no cambia el estado', () async {
      final token = await login('dm');
      await createCampaign(token, 'mesa');
      final id = (await createNpc(token, 'Toblen'))['npc']['id'] as String;

      final first = await send(
        'PUT',
        '/api/campaigns/mesa/npcs/$id',
        token: token,
      );
      expect(decode(first.body)['status'], 'alive');

      await send(
        'PUT',
        '/api/campaigns/mesa/npcs/$id',
        token: token,
        body: {'status': 'unknown'},
      );
      final again = await send(
        'PUT',
        '/api/campaigns/mesa/npcs/$id',
        token: token,
      );
      expect(decode(again.body)['status'], 'unknown');

      final listed = decode(
        (await send('GET', '/api/campaigns/mesa/npcs', token: token)).body,
      );
      expect(listed['npcs'], hasLength(1));
      expect(listed['npcs'][0]['status'], 'unknown');
    });

    test('el estado es de cada campaña', () async {
      final token = await login('dm');
      await createCampaign(token, 'a');
      await createCampaign(token, 'b');
      final id = (await createNpc(token, 'Ilse'))['npc']['id'] as String;
      await send('PUT', '/api/campaigns/a/npcs/$id', token: token);
      await send('PUT', '/api/campaigns/b/npcs/$id', token: token);

      await send(
        'PUT',
        '/api/campaigns/a/npcs/$id',
        token: token,
        body: {'status': 'dead'},
      );

      expect(npcs.statusOf(userIdOf('dm'), 'a', id), NpcStatus.dead);
      expect(npcs.statusOf(userIdOf('dm'), 'b', id), NpcStatus.alive);
    });

    test('no se puede vincular a una campaña ajena', () async {
      final tokenA = await login('dm-a');
      await createCampaign(tokenA, 'ajena');
      final tokenB = await login('dm-b');
      final id = (await createNpc(tokenB, 'Toblen'))['npc']['id'] as String;

      final response = await send(
        'PUT',
        '/api/campaigns/ajena/npcs/$id',
        token: tokenB,
      );

      expect(response.status, 404);
      expect(npcs.statusOf(userIdOf('dm-a'), 'ajena', id), isNull);
      expect(npcs.statusOf(userIdOf('dm-b'), 'ajena', id), isNull);
    });

    test('quitar de la campaña o borrarla conserva el PNJ', () async {
      final token = await login('dm');
      await createCampaign(token, 'a');
      await createCampaign(token, 'b');
      final id = (await createNpc(token, 'Toblen'))['npc']['id'] as String;
      await send('PUT', '/api/campaigns/a/npcs/$id', token: token);
      await send('PUT', '/api/campaigns/b/npcs/$id', token: token);

      await send('DELETE', '/api/campaigns/a/npcs/$id', token: token);
      await send('DELETE', '/api/campaigns/b', token: token);

      final listed = decode(
        (await send('GET', '/api/npcs', token: token)).body,
      );
      expect(listed['npcs'], hasLength(1));
      expect(listed['npcs'][0]['campaigns'], isEmpty);
    });
  });

  group('retratos de PNJ', () {
    test('se guardan con el PNJ y otra cuenta no los lee', () async {
      final token = await login('dm');
      final id = (await createNpc(token, 'Toblen'))['npc']['id'] as String;

      final saved = await send(
        'POST',
        '/api/npcs/$id/portraits',
        token: token,
        body: {'bytes': base64Encode(png())},
      );
      expect(saved.status, 200);
      final key = decode(saved.body)['key'] as String;
      expect(key, startsWith('$id/'));

      expect(
        (await send('GET', '/api/portraits/$key', token: token)).status,
        200,
      );
      final otherToken = await login('otro');
      expect(
        (await send('GET', '/api/portraits/$key', token: otherToken)).status,
        404,
      );
    });

    // Las notas del PNJ son tarjetas del Diario: sus imágenes se guardan por
    // esta misma ruta pero **no** están en `portraitPaths`. Lo que las protege
    // es lo mismo que protege a un retrato —el almacén partido por cuenta— y
    // el borrado del PNJ, que no mira el documento sino la carpeta.
    test('la imagen de una nota se lee, se borra y se va con el PNJ', () async {
      final token = await login('dm');
      final id = (await createNpc(token, 'Toblen'))['npc']['id'] as String;
      final key =
          decode(
                (await send(
                  'POST',
                  '/api/npcs/$id/portraits',
                  token: token,
                  body: {'bytes': base64Encode(png())},
                )).body,
              )['key']
              as String;
      final stored = (await npcs.find(userIdOf('dm'), id))!.npc;
      final saved = await send(
        'PUT',
        '/api/npcs/$id',
        token: token,
        body: {
          'npc': stored
              .copyWith(
                notes: [
                  DiaryEntry(entryId: 'n1', title: 'Mapa', imageKey: key),
                ],
              )
              .toJson(),
        },
      );
      expect(saved.status, 200, reason: saved.body);
      expect((await npcs.find(userIdOf('dm'), id))!.npc.portraitPaths, isEmpty);

      // Las rutas genéricas de imagen sirven la clave tal cual.
      expect(
        (await send('GET', '/api/portraits/$key', token: token)).status,
        200,
      );

      // Otra cuenta no la lee ni la borra, y el 404 es el mismo que el de una
      // clave que no existe.
      final otro = await login('otro');
      expect(
        (await send('DELETE', '/api/portraits/$key', token: otro)).status,
        404,
      );
      expect(
        (await send('GET', '/api/portraits/$key', token: token)).status,
        200,
      );

      // Borrar el PNJ se lleva el blob aunque ningún `portraitPaths` lo nombre.
      await send('DELETE', '/api/npcs/$id', token: token);
      expect(
        (await send('GET', '/api/portraits/$key', token: token)).status,
        404,
      );
    });

    test('borrar la imagen de una nota con la ruta genérica la saca', () async {
      final token = await login('dm');
      final id = (await createNpc(token, 'Toblen'))['npc']['id'] as String;
      final key =
          decode(
                (await send(
                  'POST',
                  '/api/npcs/$id/portraits',
                  token: token,
                  body: {'bytes': base64Encode(png())},
                )).body,
              )['key']
              as String;

      final deleted = await send('DELETE', '/api/portraits/$key', token: token);

      expect(deleted.status, 200);
      expect(
        (await send('GET', '/api/portraits/$key', token: token)).status,
        404,
      );
    });

    test('un PNJ con ficha los guarda por la ruta de su ficha', () async {
      final token = await login('dm');
      final id =
          (await createNpc(
                token,
                'Maerith',
                kind: NpcSheetKind.character,
              ))['npc']['id']
              as String;

      final response = await send(
        'POST',
        '/api/npcs/$id/portraits',
        token: token,
        body: {'bytes': base64Encode(png())},
      );

      expect(response.status, 404);
    });
  });

  group('combate con PNJ', () {
    test(
      'convertir conserva la fila, revierte fallos y no duplica el PNJ',
      () async {
        final dm = await login('dm');
        final other = await login('otro');
        await createCampaign(dm, 'mesa');
        const monster = Combatant(
          id: 'm',
          kind: CombatantKind.monster,
          name: 'Bandido 1',
          initiative: 13,
          creatureId: 'bandit',
          currentHp: 4,
          maxHp: 11,
          tempHp: 3,
          acBonus: 2,
          advantage: CombatantAdvantage.advantage,
          legendaryActionsSpent: 1,
          legendaryResistancesSpent: 2,
          side: CombatantSide.ally,
          tags: ['Marcado'],
        );
        final encounter = Encounter(
          id: 'e',
          stage: EncounterStage.running,
          round: 3,
          turnIndex: 1,
          combatants: [
            const Combatant(
              id: 'otro',
              kind: CombatantKind.monster,
              name: 'Otro',
              initiative: 17,
            ),
            monster,
          ],
        );
        final owner = userIdOf('dm');
        await encounters.save(owner, 'mesa', encounter);
        const path = '/api/campaigns/mesa/encounter/e/combatants/m/npc';
        final body = {
          'npc': Npc.draft(
            name: 'Bandido 1',
            kind: NpcSheetKind.block,
            base: bandit,
          ).toJson(),
        };
        Future<({int status, String body})> convert(String token) =>
            send('PUT', path, token: token, body: body);

        final foreign = await convert(other);
        final absent = await send(
          'PUT',
          path.replaceFirst('/mesa/', '/ausente/'),
          token: other,
          body: body,
        );
        expect(foreign.status, 404);
        expect(foreign.body, absent.body);

        encounters.failNextSave = true;
        expect((await convert(dm)).status, 500);
        expect(await npcs.listForDm(owner), isEmpty);
        expect(await npcs.listForCampaign(owner, 'mesa'), isEmpty);
        expect(
          (await encounters.find(owner, 'mesa'))?.toJson(),
          encounter.toJson(),
        );

        final converted = await convert(dm);
        expect(converted.status, 200, reason: converted.body);
        final response = decode(converted.body);
        final npcId = response['npcId'] as String;
        final updated = Encounter.fromJson(
          response['encounter'] as Map<String, dynamic>,
        );
        expect(updated.round, encounter.round);
        expect(updated.turnIndex, encounter.turnIndex);
        expect(
          updated.combatants.first.toJson(),
          encounter.combatants.first.toJson(),
        );
        expect(updated.combatants.last.toJson(), {
          ...monster.toJson(),
          'kind': 'npc',
          'npcId': npcId,
          'originalMonsterName': monster.name,
        });
        final stored = (await npcs.listForDm(owner)).single;
        expect(stored.npc.block?.toJson(), bandit.toJson());
        expect(
          (await npcs.listForCampaign(owner, 'mesa')).single.npc.id,
          npcId,
        );
        expect((await convert(dm)).body, converted.body);
        expect(await npcs.listForDm(owner), hasLength(1));

        // Una fila de una conversión vieja conserva el perfil de origen,
        // aunque todavía no guardaba el nombre original de la fila.
        await createCampaign(dm, 'otra');
        final legacy = Encounter(
          id: 'viejo',
          combatants: [
            monster.copyWith(
              kind: CombatantKind.npc,
              name: 'Sable',
              npcId: npcId,
            ),
          ],
        );
        await encounters.save(owner, 'otra', legacy);
        final deleted = await send('DELETE', '/api/npcs/$npcId', token: dm);
        expect(deleted.status, 200);
        expect(
          (await encounters.find(owner, 'mesa'))?.toJson(),
          encounter.toJson(),
        );
        expect(
          (await encounters.find(owner, 'otra'))?.combatants.single.toJson(),
          {...monster.toJson(), 'name': bandit.name},
        );
        expect(await npcs.listForDm(owner), isEmpty);

        // La lectura repara lo que quedó colgado antes del arreglo y un
        // guardado viejo no puede volver a dejar la fila como PNJ.
        const activePath = '/api/campaigns/mesa/encounter';
        await encounters.save(owner, 'mesa', updated);
        final read = await send('GET', activePath, token: dm);
        expect(decode(read.body)['encounter'], encounter.toJson());
        await send(
          'PUT',
          activePath,
          token: dm,
          body: {'encounter': updated.toJson()},
        );
        expect(
          (await encounters.find(owner, 'mesa'))?.toJson(),
          encounter.toJson(),
        );

        await encounters.discard(owner, 'mesa');
        await encounters.save(
          owner,
          'mesa',
          Encounter(id: 'nuevo', combatants: [monster]),
        );
        expect((await convert(dm)).status, 404);
        expect(
          (await encounters.find(owner, 'mesa'))?.combatants.single.kind,
          CombatantKind.monster,
        );
        expect(await npcs.listForDm(owner), isEmpty);
      },
    );

    /// Una mesa con un jugador vinculado y un combate en curso contra Garrick
    /// (PNJ con bloque de Bandido) y un goblin, con Ilse aliada y Toblen
    /// neutral. Garrick y el goblin quedaron a 0 PG.
    Future<({String dm, String player, Map<String, String> ids})> mesa() async {
      final player = await login('jugador');
      await send(
        'POST',
        '/api/characters',
        token: player,
        body: {'character': characterJson('mirna', name: 'Mirna')},
      );
      final code = decode(
        (await send('POST', '/api/characters/mirna/share', token: player)).body,
      )['code'];

      final dm = await login('dm');
      await createCampaign(dm, 'mesa');
      final memberId =
          decode(
                (await send(
                  'POST',
                  '/api/campaigns/mesa/members',
                  token: dm,
                  body: {'code': code},
                )).body,
              )['member']['memberId']
              as String;

      final garrick =
          (await createNpc(
                dm,
                'Garrick el Tuerto',
                kind: NpcSheetKind.block,
                block: bandit,
              ))['npc']['id']
              as String;
      final ilse =
          (await createNpc(
                dm,
                'Capitana Ilse Varn',
                kind: NpcSheetKind.block,
                block: bandit,
              ))['npc']['id']
              as String;
      final toblen = (await createNpc(dm, 'Toblen'))['npc']['id'] as String;
      for (final id in [garrick, ilse, toblen]) {
        await send('PUT', '/api/campaigns/mesa/npcs/$id', token: dm);
      }

      final encounter = Encounter(
        id: 'e',
        stage: EncounterStage.running,
        round: 3,
        combatants: [
          Combatant(
            id: 'p',
            kind: CombatantKind.player,
            name: 'Mirna',
            initiative: 20,
            memberId: memberId,
          ),
          Combatant(
            id: 'g',
            kind: CombatantKind.npc,
            name: 'Garrick el Tuerto',
            initiative: 15,
            npcId: garrick,
            maxHp: 11,
          ),
          Combatant(
            id: 'i',
            kind: CombatantKind.npc,
            name: 'Capitana Ilse Varn',
            initiative: 12,
            npcId: ilse,
            currentHp: 11,
            maxHp: 11,
            side: CombatantSide.ally,
          ),
          Combatant(
            id: 't',
            kind: CombatantKind.npc,
            name: 'Toblen',
            initiative: 10,
            npcId: toblen,
          ),
          const Combatant(
            id: 'm',
            kind: CombatantKind.monster,
            name: 'Guerrero goblin 1',
            initiative: 8,
            creatureId: 'goblin-warrior',
            maxHp: 10,
          ),
        ],
      );
      final saved = await send(
        'PUT',
        '/api/campaigns/mesa/encounter',
        token: dm,
        body: {'encounter': encounter.toJson()},
      );
      expect(saved.status, 200, reason: saved.body);
      return (
        dm: dm,
        player: player,
        ids: {'garrick': garrick, 'ilse': ilse, 'toblen': toblen},
      );
    }

    test(
      'terminar marca muertos solo a los pedidos que pelearon ahí',
      () async {
        final m = await mesa();
        final token = await login('dm');
        final ajeno = (await createNpc(token, 'Otro'))['npc']['id'] as String;
        await send('PUT', '/api/campaigns/mesa/npcs/$ajeno', token: token);

        final closed = await send(
          'DELETE',
          '/api/campaigns/mesa/encounter',
          token: m.dm,
          body: {
            'deadNpcIds': [m.ids['garrick'], ajeno],
          },
        );

        expect(closed.status, 200);
        final dm = userIdOf('dm');
        expect(npcs.statusOf(dm, 'mesa', m.ids['garrick']!), NpcStatus.dead);
        expect(npcs.statusOf(dm, 'mesa', m.ids['ilse']!), NpcStatus.alive);
        expect(npcs.statusOf(dm, 'mesa', ajeno), NpcStatus.alive);
      },
    );

    test('terminar guarda los PG de cada PNJ en la campaña', () async {
      final m = await mesa();
      final current = Encounter.fromJson(
        decode(
              (await send(
                'GET',
                '/api/campaigns/mesa/encounter',
                token: m.dm,
              )).body,
            )['encounter']
            as Map<String, dynamic>,
      );
      final herida = current.withReplaced(
        current.combatants
            .firstWhere((c) => c.id == 'i')
            .copyWith(currentHp: 4),
      );
      await send(
        'PUT',
        '/api/campaigns/mesa/encounter',
        token: m.dm,
        body: {'encounter': herida.toJson()},
      );

      await send('DELETE', '/api/campaigns/mesa/encounter', token: m.dm);

      final dm = userIdOf('dm');
      expect(npcs.hpOf(dm, 'mesa', m.ids['ilse']!), 4);
      // Caído sin marcarlo muerto: queda inconsciente, no entero.
      expect(npcs.hpOf(dm, 'mesa', m.ids['garrick']!), 0);
      expect(npcs.hpOf(dm, 'mesa', m.ids['toblen']!), isNull);
      final listed =
          decode(
                (await send(
                  'GET',
                  '/api/campaigns/mesa/npcs',
                  token: m.dm,
                )).body,
              )['npcs']
              as List;
      final ilse = listed.firstWhere((e) => e['npc']['id'] == m.ids['ilse']);
      expect(ilse['currentHp'], 4);
    });

    test('morir y volver deja al PNJ entero', () async {
      final m = await mesa();
      await send(
        'DELETE',
        '/api/campaigns/mesa/encounter',
        token: m.dm,
        body: {
          'deadNpcIds': [m.ids['garrick']],
        },
      );
      final dm = userIdOf('dm');
      expect(npcs.hpOf(dm, 'mesa', m.ids['garrick']!), isNull);

      await npcs.saveHp(dm, 'mesa', {m.ids['garrick']!: 3});
      await send(
        'PUT',
        '/api/campaigns/mesa/npcs/${m.ids['garrick']}',
        token: m.dm,
        body: {'status': 'alive'},
      );

      expect(npcs.hpOf(dm, 'mesa', m.ids['garrick']!), isNull);
    });

    test('descartar no cambia ningún estado', () async {
      final m = await mesa();

      await send(
        'DELETE',
        '/api/campaigns/mesa/encounter?discard=true',
        token: m.dm,
        body: {
          'deadNpcIds': [m.ids['garrick']],
        },
      );

      expect(
        npcs.statusOf(userIdOf('dm'), 'mesa', m.ids['garrick']!),
        NpcStatus.alive,
      );
      expect(encounters.logs, isEmpty);
    });

    test('el registro guarda bandos y el nombre público de cada PNJ', () async {
      final m = await mesa();
      await send('DELETE', '/api/campaigns/mesa/encounter', token: m.dm);

      final log = EncounterLog.fromJson(encounters.logs.single.document);
      final garrick = log.enemies.firstWhere((e) => e.npc);
      expect(garrick.name, 'Garrick el Tuerto');
      expect(garrick.publicName, 'Bandido');
      // Con el id, cada pantalla nombra la criatura en su idioma.
      expect(garrick.creatureId, bandit.id);
      expect(
        log.enemies.firstWhere((e) => !e.npc).creatureId,
        'goblin-warrior',
      );
      expect(garrick.defeated, 1);
      expect(log.allies.single.name, 'Capitana Ilse Varn');
      expect(log.neutrals.single.name, 'Toblen');
      expect(log.totalMonsters, 2);
      expect(log.totalDefeated, 2);
    });

    test('la campaña vista por el jugador no nombra a ningún PNJ', () async {
      final m = await mesa();
      await send('DELETE', '/api/campaigns/mesa/encounter', token: m.dm);

      final response = await send(
        'GET',
        '/api/characters/mirna/campaigns',
        token: m.player,
      );

      expect(response.status, 200);
      for (final secreto in [
        'Garrick',
        'Ilse',
        'Toblen',
        'TRASFONDO-SECRETO',
        'NOTA-SECRETA',
      ]) {
        expect(response.body, isNot(contains(secreto)), reason: secreto);
      }
      final battle = decode(response.body)['campaigns'][0]['battles'][0];
      expect([
        for (final m in battle['monsters']) m['name'],
      ], containsAll(['Bandido', 'Guerrero goblin']));
    });
  });

  group('/api/npcs/import', () {
    Map<String, dynamic> spell(String id, String name) => {
      'id': id,
      'name': name,
      'source': 'homebrew',
      'level': 1,
      'school': 'Evocación',
      'castingTime': '1 acción',
      'range': '60 pies',
      'components': 'V, S',
      'duration': 'Instantánea',
      'description': 'Hace algo.',
    };

    String bundle({
      Map<String, dynamic>? homebrew,
      int formatVersion = 1,
      bool withPortrait = false,
    }) {
      final npc = Npc(
        id: 'npc-origen',
        name: 'Garrick el Tuerto',
        sheetKind: NpcSheetKind.block,
        block: bandit,
        baseCreatureId: 'bandit',
        baseCreatureName: 'Bandido',
        portraitPaths: withPortrait ? const ['npc-origen/0.png'] : const [],
        portraitPrompts: withPortrait
            ? const {'npc-origen/0.png': 'un bandido'}
            : const {},
        portraitFrames: withPortrait
            ? const {
                'npc-origen/0.png': [0.4, 0.3, 0.5],
              }
            : const {},
      );
      final manifest = {
        'type': NpcBundleCodec.type,
        'formatVersion': formatVersion,
        'npc': npc.toJson(),
        'homebrew': ?homebrew,
        'portraits': [
          if (withPortrait)
            {
              'file': 'portraits/0.png',
              'owner': 'npc',
              'key': 'npc-origen/0.png',
            },
        ],
      };
      final archive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            NpcBundleCodec.manifestName,
            utf8.encode(jsonEncode(manifest)),
          ),
        );
      if (withPortrait) {
        archive.addFile(ArchiveFile.bytes('portraits/0.png', png()));
      }
      return base64Encode(ZipEncoder().encode(archive));
    }

    test('crea una copia nueva cada vez, con retrato y campaña', () async {
      final token = await login('dm');
      await createCampaign(token, 'mesa');

      final first = await send(
        'POST',
        '/api/npcs/import',
        token: token,
        body: {'bytes': bundle(withPortrait: true), 'campaignId': 'mesa'},
      );
      final second = await send(
        'POST',
        '/api/npcs/import',
        token: token,
        body: {'bytes': bundle()},
      );

      expect(first.status, 200, reason: first.body);
      expect(second.status, 200, reason: second.body);
      final a = decode(first.body);
      final b = decode(second.body);
      expect(a['npc']['id'], isNot(b['npc']['id']));
      expect(a['npc']['id'], isNot('npc-origen'));
      expect(a['campaigns'][0]['campaignId'], 'mesa');
      final key = (a['npc']['portraitPaths'] as List).single as String;
      expect(key, startsWith('${a['npc']['id']}/'));
      expect(a['npc']['portraitPrompts'][key], 'un bandido');
      expect(a['npc']['portraitFrames'], {
        key: [0.4, 0.3, 0.5],
      });
      expect(
        decode((await send('GET', '/api/npcs', token: token)).body)['npcs'],
        hasLength(2),
      );
    });

    // Las imágenes de las notas viajan como los retratos y se reubican con
    // claves nuevas. Una clave de nota que el archivo no trajo —o una inventada
    // apuntando a otra carpeta de la cuenta— queda sin imagen: nunca se cuela.
    test(
      'las imágenes de las notas se reubican y las ajenas se sueltan',
      () async {
        final npc = Npc(
          id: 'npc-origen',
          name: 'Garrick el Tuerto',
          sheetKind: NpcSheetKind.none,
          notes: const [
            DiaryEntry(
              entryId: 'a',
              title: 'Viajó',
              imageKey: 'npc-origen/1.png',
            ),
            DiaryEntry(
              entryId: 'b',
              title: 'No viajó',
              imageKey: 'otra-carpeta/9.png',
            ),
            DiaryEntry(entryId: 'c', title: 'Texto', body: 'Cuerpo'),
          ],
        );
        final archive = Archive()
          ..addFile(
            ArchiveFile.bytes(
              NpcBundleCodec.manifestName,
              utf8.encode(
                jsonEncode({
                  'type': NpcBundleCodec.type,
                  'formatVersion': 1,
                  'npc': npc.toJson(),
                  'portraits': [
                    {
                      'file': 'portraits/0.png',
                      'owner': 'npc',
                      'key': 'npc-origen/1.png',
                    },
                  ],
                }),
              ),
            ),
          )
          ..addFile(ArchiveFile.bytes('portraits/0.png', png()));
        final token = await login('dm');

        final response = await send(
          'POST',
          '/api/npcs/import',
          token: token,
          body: {'bytes': base64Encode(ZipEncoder().encode(archive))},
        );

        expect(response.status, 200, reason: response.body);
        final imported = Npc.fromJson(decode(response.body)['npc']);
        expect(imported.notes.map((n) => n.entryId), ['a', 'b', 'c']);
        final viajo = imported.notes[0].imageKey!;
        expect(viajo, startsWith('${imported.id}/'));
        expect(viajo, isNot('npc-origen/1.png'));
        expect(
          (await send('GET', '/api/portraits/$viajo', token: token)).status,
          200,
        );
        expect(imported.notes[1].imageKey, isNull);
        expect(imported.notes[2].body, 'Cuerpo');
        expect(imported.portraitPaths, isEmpty);
      },
    );

    test('homebrew nuevo se crea e idéntico se reusa', () async {
      final token = await login('dm');
      await homebrew.upsert(
        userIdOf('dm'),
        'spells',
        'rayo-casero',
        spell('rayo-casero', 'Rayo casero'),
      );

      final response = await send(
        'POST',
        '/api/npcs/import',
        token: token,
        body: {
          'bytes': bundle(
            homebrew: {
              'spells': [
                spell('rayo-casero', 'Rayo casero'),
                spell('niebla-casera', 'Niebla casera'),
              ],
            },
          ),
        },
      );

      expect(response.status, 200, reason: response.body);
      final spells = (await homebrew.listForUser(userIdOf('dm')))['spells']!;
      expect(
        spells.map((s) => s['id']),
        containsAll(['rayo-casero', 'niebla-casera']),
      );
      expect(spells, hasLength(2));
    });

    test('un homebrew distinto con el mismo id rechaza todo', () async {
      final token = await login('dm');
      await homebrew.upsert(
        userIdOf('dm'),
        'spells',
        'rayo-casero',
        spell('rayo-casero', 'Rayo casero'),
      );

      final response = await send(
        'POST',
        '/api/npcs/import',
        token: token,
        body: {
          'bytes': bundle(
            homebrew: {
              'spells': [spell('rayo-casero', 'Otro rayo')],
            },
            withPortrait: true,
          ),
        },
      );

      // 409 y no 400: el archivo está bien, lo que choca es lo que ya tiene la
      // cuenta. El código es el que el cliente traduce al inglés.
      expect(response.status, 409);
      expect(response.body, contains('homebrew_conflict'));
      expect(response.body, contains('Otro rayo'));
      expect(
        decode((await send('GET', '/api/npcs', token: token)).body)['npcs'],
        isEmpty,
      );
      final spells = (await homebrew.listForUser(userIdOf('dm')))['spells']!;
      expect(spells.single['name'], 'Rayo casero');
    });

    test('una versión futura se rechaza sin escribir nada', () async {
      final token = await login('dm');
      final response = await send(
        'POST',
        '/api/npcs/import',
        token: token,
        body: {'bytes': bundle(formatVersion: 99)},
      );
      expect(response.status, 400);
      expect(
        decode((await send('GET', '/api/npcs', token: token)).body)['npcs'],
        isEmpty,
      );
    });

    test('importar un respaldo no crea PNJ', () async {
      final token = await login('dm');
      await send(
        'POST',
        '/api/import',
        token: token,
        body: {'bytes': base64Encode(ZipEncoder().encode(Archive()))},
      );
      expect(
        decode((await send('GET', '/api/npcs', token: token)).body)['npcs'],
        isEmpty,
      );
    });
  });

  group('exportar y vista previa de PNJ', () {
    Future<({int status, Uint8List bytes})> getZip(
      String token,
      String path,
    ) async {
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost$path'),
          headers: {'cookie': 'dnd_session=$token'},
        ),
      );
      final bytes = Uint8List.fromList(
        await response.read().expand((chunk) => chunk).toList(),
      );
      return (status: response.statusCode, bytes: bytes);
    }

    Map<String, dynamic> manifestOf(Uint8List zip) {
      final file = ZipDecoder()
          .decodeBytes(zip)
          .findFile(NpcBundleCodec.manifestName)!;
      return (jsonDecode(utf8.decode(file.readBytes()!)) as Map)
          .cast<String, dynamic>();
    }

    // Un PNJ sin ficha con retrato, una nota de imagen, tags y una campaña.
    Future<String> seedNpc(String token) async {
      final created = await send(
        'POST',
        '/api/npcs',
        token: token,
        body: {
          'npc': {
            ...npcJson('Toblen'),
            'tags': ['mercenario'],
          },
        },
      );
      final id = decode(created.body)['npc']['id'] as String;
      Future<String> uploadImage() async => decode(
        (await send(
          'POST',
          '/api/npcs/$id/portraits',
          token: token,
          body: {'bytes': base64Encode(png())},
        )).body,
      )['key'];
      final portrait = await uploadImage();
      final noteImage = await uploadImage();
      final stored = (await npcs.find(userIdOf('dm'), id))!.npc;
      await send(
        'PUT',
        '/api/npcs/$id',
        token: token,
        body: {
          'npc': stored
              .copyWith(
                portraitPaths: [portrait],
                notes: [
                  ...stored.notes,
                  DiaryEntry(
                    entryId: 'img',
                    title: 'Mapa',
                    imageKey: noteImage,
                  ),
                ],
              )
              .toJson(),
        },
      );
      await createCampaign(token, 'mesa');
      await send('PUT', '/api/campaigns/mesa/npcs/$id', token: token);
      return id;
    }

    test('un PNJ ajeno responde igual que uno inexistente', () async {
      final token = await login('dm');
      final id = await seedNpc(token);
      final otro = await login('otro');

      final ajeno = await getZip(otro, '/api/npcs/$id/export?notes=1');
      final falso = await getZip(otro, '/api/npcs/no-existe/export?notes=1');

      expect(ajeno.status, 404);
      expect(ajeno.status, falso.status);
      expect(utf8.decode(ajeno.bytes), utf8.decode(falso.bytes));
    });

    test('lo que no se marca no viaja, y nunca viajan las campañas', () async {
      final token = await login('dm');
      final id = await seedNpc(token);

      final sin = await getZip(token, '/api/npcs/$id/export');
      expect(sin.status, 200);
      final bare = manifestOf(sin.bytes);
      final npc = Npc.fromJson(bare['npc']);
      expect(npc.notes, isEmpty);
      expect(npc.background, isEmpty);
      expect(npc.tags, isEmpty);
      // Solo el retrato: la imagen de la nota se queda afuera con la nota.
      expect(bare['portraits'], hasLength(1));
      expect(bare.keys, isNot(contains('campaigns')));
      expect(
        ZipDecoder().decodeBytes(sin.bytes).files.map((f) => f.name),
        unorderedEquals([NpcBundleCodec.manifestName, 'portraits/0.png']),
      );

      final con = await getZip(
        token,
        '/api/npcs/$id/export?background=1&tags=1&notes=1',
      );
      final full = manifestOf(con.bytes);
      final complete = Npc.fromJson(full['npc']);
      expect(complete.notes, hasLength(2));
      expect(complete.background, 'TRASFONDO-SECRETO');
      expect(complete.tags, ['mercenario']);
      expect(full['portraits'], hasLength(2));
    });

    test('ida y vuelta: otra cuenta recibe el mismo PNJ y su ficha', () async {
      final token = await login('dm');
      final block = await createNpc(
        token,
        'Garrick',
        kind: NpcSheetKind.block,
        block: bandit,
      );
      final withSheet = await createNpc(
        token,
        'Maerith',
        kind: NpcSheetKind.character,
      );
      final otro = await login('otro');

      for (final original in [block, withSheet]) {
        final id = original['npc']['id'] as String;
        final zip = await getZip(
          token,
          '/api/npcs/$id/export?background=1&tags=1&notes=1',
        );
        final response = await send(
          'POST',
          '/api/npcs/import',
          token: otro,
          body: {'bytes': base64Encode(zip.bytes)},
        );
        expect(response.status, 200, reason: response.body);
        final copy = decode(response.body);
        expect(copy['npc']['id'], isNot(id));
        expect(copy['npc']['name'], original['npc']['name']);
        expect(copy['npc']['block'], original['npc']['block']);
        expect(copy['npc']['background'], original['npc']['background']);
        expect(
          ((copy['npc']['notes'] as List?) ?? []).length,
          ((original['npc']['notes'] as List?) ?? []).length,
        );
        expect(
          ((copy['npc']['portraitPaths'] as List?) ?? []).length,
          ((original['npc']['portraitPaths'] as List?) ?? []).length,
        );
        if (original['character'] != null) {
          final a = Map.of(original['character'] as Map<String, dynamic>);
          final b = Map.of(copy['character'] as Map<String, dynamic>);
          expect(b['id'], isNot(a['id']));
          a.remove('id');
          b.remove('id');
          expect(b, a);
        }
      }
    });

    test('la vista previa muestra el PNJ y no escribe nada', () async {
      final token = await login('dm');
      final id = await seedNpc(token);
      final zip = await getZip(token, '/api/npcs/$id/export?notes=1');
      final otro = await login('otro');
      // La sonda cuenta cuántas veces se escribió en el almacén: el doble
      // numera cada retrato guardado.
      Future<int> probe() async {
        final key = await portraits.save(
          userId: userIdOf('otro'),
          characterId: 'sonda',
          bytes: png(),
        );
        return int.parse(RegExp(r'/(\d+)\.').firstMatch(key)!.group(1)!);
      }

      final before = await probe();
      final preview = await send(
        'POST',
        '/api/npcs/import/preview',
        token: otro,
        body: {'bytes': base64Encode(zip.bytes)},
      );
      expect(preview.status, 200, reason: preview.body);
      final body = decode(preview.body);
      expect(body['npc']['name'], 'Toblen');
      expect(body['portraitCount'], 2);
      expect(await probe(), before + 1);
      expect(
        decode((await send('GET', '/api/npcs', token: otro)).body)['npcs'],
        isEmpty,
      );

      final roto = await send(
        'POST',
        '/api/npcs/import/preview',
        token: otro,
        body: {'bytes': base64Encode(utf8.encode('no soy un zip'))},
      );
      expect(roto.status, 400);
      expect(decode(roto.body)['code'], 'invalid_data');
    });

    test('un personaje exportado entra como PNJ con ficha', () async {
      Future<String> backupOf(List<Character> characters) async {
        final bytes = await backup.BackupBundleCodec.encode(
          scope: backup.BackupScope.character,
          characters: characters,
          readPortrait: (_) async => png(),
        );
        return base64Encode(bytes);
      }

      Character hero(String id, {bool withExtras = false}) => Character(
        id: id,
        name: 'Ilse Varga',
        raceId: 'human',
        classId: 'fighter',
        backgroundId: 'soldier',
        assignedScores: const {},
        portraitPaths: withExtras ? ['$id/0.png'] : const [],
        portraitPrompts: withExtras ? {'$id/0.png': 'una guerrera'} : const {},
        background: withExtras ? 'Exiliada del norte.' : '',
        diary: withExtras
            ? [
                DiaryEntry(entryId: 'a', title: 'Cuenta', body: 'Debo oro'),
                DiaryEntry(
                  entryId: 'b',
                  title: 'Imagen',
                  imageKey: '$id/1.png',
                ),
              ]
            : const [],
      );

      final token = await login('dm');
      final response = await send(
        'POST',
        '/api/npcs/import',
        token: token,
        body: {
          'bytes': await backupOf([hero('ilse', withExtras: true)]),
        },
      );

      expect(response.status, 200, reason: response.body);
      final imported = decode(response.body);
      final npc = Npc.fromJson(imported['npc']);
      expect(npc.sheetKind, NpcSheetKind.character);
      expect(npc.background, 'Exiliada del norte.');
      // El Diario pasa al PNJ, sin las entradas de imagen.
      expect(npc.notes.map((n) => n.title), ['Cuenta']);
      final sheet = Character.fromJson(imported['character']);
      expect(sheet.background, isEmpty);
      expect(sheet.diary, isEmpty);
      final key = sheet.portraitPaths.single;
      expect(sheet.portraitPrompts[key], 'una guerrera');
      expect(
        (await send('GET', '/api/portraits/$key', token: token)).status,
        200,
      );

      // Con dos personajes no se importa ninguno.
      final dos = await send(
        'POST',
        '/api/npcs/import',
        token: token,
        body: {
          'bytes': await backupOf([hero('a'), hero('b')]),
        },
      );
      expect(dos.status, 400);
      expect(
        decode((await send('GET', '/api/npcs', token: token)).body)['npcs'],
        hasLength(1),
      );
    });
  });
}

class _EncounterRepositoryWithFailingSave extends InMemoryEncounterRepository {
  _EncounterRepositoryWithFailingSave(super.campaigns);

  bool failNextSave = false;

  @override
  Future<void> save(
    String dmUserId,
    String campaignId,
    Encounter encounter,
  ) async {
    if (failNextSave) {
      failNextSave = false;
      throw StateError('No se pudo guardar el combate.');
    }
    await super.save(dmUserId, campaignId, encounter);
  }
}
