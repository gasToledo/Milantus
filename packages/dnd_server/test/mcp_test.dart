import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:dnd_server/src/ai/portrait_generation_service.dart';
import 'package:dnd_server/src/app.dart';
import 'package:dnd_server/src/auth/mcp_token.dart';
import 'package:dnd_server/src/import/import_service.dart';
import 'package:dnd_server/src/mcp/remote_image.dart';
import 'package:dnd_server/src/repositories/mcp_audit_repository.dart';
import 'package:jose/jose.dart';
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

class _Audit implements McpAuditRepository {
  final rows = <(String, String, String)>[];
  @override
  Future<void> record(String userId, String tool, String outcome) async =>
      rows.add((userId, tool, outcome));
}

/// El MCP con OAuth: que solo entre un access token de Zitadel válido para
/// Milantus, que el scope de lectura no escriba, y que por el MCP lo ajeno
/// siga sin existir.
void main() {
  final issuer = Uri.parse('https://auth.example');
  final base = Uri.parse('https://app.example');
  const projectId = 'proyecto-milantus';
  final key = JsonWebKey.generate('RS256');
  late ContentRepository content;

  late InMemoryCharacterRepository characters;
  late InMemoryCampaignRepository campaigns;
  late InMemoryChapterRepository chapters;
  late InMemorySettingsRepository settings;
  late InMemoryEncounterRepository encounters;
  late InMemoryNpcRepository npcs;
  late InMemoryScenarioRepository scenarios;
  late InMemoryLevelUpRepository levelUps;
  late InMemoryNoteRepository notes;
  late InMemoryItemGrantRepository itemGrants;
  late _Audit audit;
  late InMemoryPortraitBlobStore portraits;
  late List<Uri> fetched;
  final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
  late Handler handler;

  setUpAll(() async {
    content = await ContentRepository.loadFromDirectory(
      '../dnd_engine/lib/assets/srd_2024',
    );
  });

  setUp(() {
    characters = InMemoryCharacterRepository();
    campaigns = InMemoryCampaignRepository(characters);
    chapters = InMemoryChapterRepository(campaigns);
    notes = InMemoryNoteRepository(campaigns, chapters);
    encounters = InMemoryEncounterRepository(campaigns);
    campaigns
      ..playerChaptersFor = chapters.listFor
      ..playerNotesFor = notes.listFor
      ..playerBattlesFor = encounters.logsFor;
    final events = InMemoryEventRepository();
    npcs = InMemoryNpcRepository(campaigns, characters);
    scenarios = InMemoryScenarioRepository(campaigns, npcs);
    final homebrew = InMemoryHomebrewRepository();
    levelUps = InMemoryLevelUpRepository(campaigns);
    itemGrants = InMemoryItemGrantRepository(characters);
    final renownGrants = InMemoryRenownGrantRepository(characters);
    audit = _Audit();
    portraits = InMemoryPortraitBlobStore();
    fetched = [];
    // Las cuentas de las pruebas dejan escribir al asistente; la que no, es
    // la prueba del interruptor.
    settings = InMemorySettingsRepository()
      ..save('ana', {'mcpWrite': true})
      ..save('beto', {'mcpWrite': true});
    handler = buildHandler(
      auth: FakeAuthDependencies().dependencies,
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
      settings: settings,
      scenarios: scenarios,
      campaignMaps: InMemoryCampaignMapRepository(campaigns),
      scripts: InMemoryScriptRepository(),
      mcp: McpDependencies(
        verifier: McpTokenVerifier(
          issuer: issuer,
          audience: projectId,
          loadKeys: () async => JsonWebKeySet.fromKeys([key]),
        ),
        // El `sub` es la cuenta, para que las pruebas las nombren directo.
        resolveAccount: (subject) async => subject,
        audit: audit,
        content: content,
        publicBaseUrl: base,
        issuer: issuer,
        projectId: projectId,
        clientId: 'client-claude',
        fetchImage: (url, maxBytes) async {
          fetched.add(url);
          return png;
        },
      ),
    );
  });

  /// Un access token como los que emite Zitadel, firmado con la clave de la
  /// prueba. No lleva permisos: salen de la cuenta.
  String token(
    String subject, {
    String audience = projectId,
    Duration ttl = const Duration(minutes: 5),
  }) {
    final now = DateTime.now();
    return (JsonWebSignatureBuilder()
          ..jsonContent = {
            'iss': '$issuer',
            'sub': subject,
            'aud': [audience, 'client-claude'],
            'iat': now.millisecondsSinceEpoch ~/ 1000,
            'exp': now.add(ttl).millisecondsSinceEpoch ~/ 1000,
          }
          ..addRecipient(key, algorithm: 'RS256'))
        .build()
        .toCompactSerialization();
  }

  var rpcId = 0;
  Future<Response> post(
    Object? body, {
    String? bearer,
    Map<String, String> headers = const {},
  }) async => handler(
    Request(
      'POST',
      base.resolve('/mcp'),
      headers: {
        if (bearer != null) 'authorization': 'Bearer $bearer',
        ...headers,
      },
      body: jsonEncode(body),
    ),
  );

  Map<String, dynamic> call(String name, [Map<String, dynamic>? args]) => {
    'jsonrpc': '2.0',
    'id': rpcId++,
    'method': 'tools/call',
    'params': {'name': name, 'arguments': args ?? <String, dynamic>{}},
  };

  /// El resultado de una herramienta: su dato estructurado o su error.
  Future<({Map<String, dynamic>? data, String? error})> tool(
    String bearer,
    String name, [
    Map<String, dynamic>? args,
  ]) async {
    final response = await post(call(name, args), bearer: bearer);
    expect(response.statusCode, 200, reason: name);
    final result =
        jsonDecode(await response.readAsString())['result']
            as Map<String, dynamic>;
    return result['isError'] == true
        ? (data: null, error: result['content'][0]['text'] as String)
        : (
            data: result['structuredContent'] as Map<String, dynamic>,
            error: null,
          );
  }

  Future<Character> addCharacter(String account, String id) =>
      characters.create(
        account,
        Character.fromJson({
          'id': id,
          'name': 'Sagan',
          'raceId': 'human',
          'classId': 'fighter',
          'backgroundId': 'soldier',
          'assignedScores': <String, dynamic>{},
        }),
      );

  group('autorización', () {
    test('sin token, vencido o con otra audiencia responde 401 con la '
        'metadata', () async {
      for (final bearer in [
        null,
        'no-es-un-jwt',
        token('ana', ttl: const Duration(minutes: -1)),
        token('ana', audience: 'otro-proyecto'),
      ]) {
        final response = await post(call('listar_personajes'), bearer: bearer);
        expect(response.statusCode, 401);
        expect(
          response.headers['www-authenticate'],
          contains(
            'resource_metadata="$base/.well-known/oauth-protected-resource/mcp"',
          ),
        );
      }
    });

    test(
      'la metadata apunta a Zitadel y pide la audiencia del proyecto',
      () async {
        final response = await handler(
          Request(
            'GET',
            base.resolve('/.well-known/oauth-protected-resource/mcp'),
          ),
        );
        final metadata = jsonDecode(await response.readAsString());
        expect(metadata['resource'], '$base/mcp');
        expect(metadata['authorization_servers'], ['$issuer']);
        expect(
          metadata['scopes_supported'],
          contains('urn:zitadel:iam:org:project:id:$projectId:aud'),
        );
      },
    );

    test('escribir pide el interruptor de la cuenta', () async {
      await addCharacter('carla', 'bruma');
      final before = (await characters.find('carla', 'bruma'))!.toJson();
      final carla = token('carla');

      expect((await tool(carla, 'listar_personajes')).error, isNull);
      final apagada = await tool(carla, 'descanso', {
        'personajeId': 'bruma',
        'tipo': 'largo',
      });
      expect(apagada.error, contains('Ajustes'));
      expect(audit.rows.last, ('carla', 'descanso', 'sin_permiso'));
      expect((await characters.find('carla', 'bruma'))!.toJson(), before);

      // Lo prende la persona desde Ajustes, y vale en la llamada siguiente.
      await settings.save('carla', {'mcpWrite': true});
      final prendida = await tool(carla, 'descanso', {
        'personajeId': 'bruma',
        'tipo': 'largo',
      });
      expect(prendida.error, isNull);
    });

    test('un Origin ajeno responde 403', () async {
      final response = await post(
        call('listar_personajes'),
        bearer: token('ana'),
        headers: {'origin': 'https://otro.example'},
      );
      expect(response.statusCode, 403);
    });

    test('la cookie no abre /mcp ni el token abre /api', () async {
      final api = await handler(
        Request(
          'GET',
          base.resolve('/api/characters'),
          headers: {'authorization': 'Bearer ${token('ana')}'},
        ),
      );
      expect(api.statusCode, 401);
    });
  });

  group('lo ajeno no existe', () {
    test(
      'ni la ficha ni la campaña de otra cuenta se ven ni se tocan',
      () async {
        await addCharacter('ana', 'sagan');
        await campaigns.create(
          'ana',
          const Campaign(id: 'costa', name: 'Costa'),
        );
        await chapters.create(
          'ana',
          'costa',
          const Chapter(id: 'uno', name: 'Uno'),
        );
        final guion = await tool(token('ana'), 'crear_guion', {
          'nombre': 'Secreto',
          'acciones': [
            {'type': 'addMilestone', 'id': 'h1', 'title': 'Llegada'},
          ],
        });
        final scriptId = guion.data!['guion']['id'];
        final escenario = await tool(token('ana'), 'crear_escenario', {
          'nombre': 'Faro',
        });
        final scenarioId = escenario.data!['id'] as String;
        final pnj = await tool(token('ana'), 'crear_pnj', {
          'nombre': 'Farero',
          'tipo': 'sin',
        });
        final pnjId = pnj.data!['id'] as String;
        await tool(token('ana'), 'asignar_guion', {
          'campanaId': 'costa',
          'capituloId': 'uno',
          'guionId': scriptId,
        });
        final scriptBefore = await tool(token('ana'), 'ver_guion', {
          'campanaId': 'costa',
          'capituloId': 'uno',
        });
        final before = (await characters.find('ana', 'sagan'))!.toJson();
        final campaignBefore = (await campaigns.find('ana', 'costa'))!.toJson();
        final intruso = token('beto');

        for (final (name, args) in [
          ('ver_personaje', {'personajeId': 'sagan'}),
          (
            'aplicar_dano_o_curacion',
            {'personajeId': 'sagan', 'tipo': 'dano', 'cantidad': 5},
          ),
          ('descanso', {'personajeId': 'sagan', 'tipo': 'corto'}),
          ('ver_campana', {'campanaId': 'costa'}),
          (
            'crear_nota',
            {'campanaId': 'costa', 'capituloId': 'uno', 'titulo': 'Robada'},
          ),
          ('crear_capitulo', {'campanaId': 'costa', 'nombre': 'Robado'}),
          (
            'editar_ficha',
            {
              'personajeId': 'sagan',
              'acciones': [
                {'type': 'rename', 'name': 'Robado'},
              ],
            },
          ),
          (
            'opciones_nivel',
            {
              'personajeId': 'sagan',
              'borrador': {'classId': 'fighter'},
            },
          ),
          ('borrar_nota', {'campanaId': 'costa', 'notaId': 'x'}),
          ('dar_inspiracion', {'campanaId': 'costa', 'memberId': 'x'}),
          ('ver_mapa', {'campanaId': 'costa'}),
          (
            'combate',
            {
              'campanaId': 'costa',
              'acciones': [
                {'type': 'open'},
              ],
            },
          ),
          ('cerrar_combate', {'campanaId': 'costa'}),
          ('estado_campana', {'campanaId': 'costa', 'estado': 'terminada'}),
          ('editar_campana', {'campanaId': 'costa', 'nombre': 'Robada'}),
          (
            'editar_capitulo',
            {'campanaId': 'costa', 'capituloId': 'uno', 'nombre': 'Robado'},
          ),
          (
            'estado_capitulo',
            {'campanaId': 'costa', 'capituloId': 'uno', 'estado': 'completado'},
          ),
          (
            'estado_pnj',
            {'campanaId': 'costa', 'pnjId': 'cualquiera', 'estado': 'muerto'},
          ),
          (
            'crear_escena_musica',
            {
              'campanaId': 'costa',
              'nombre': 'Robada',
              'url': 'https://youtu.be/dQw4w9WgXcQ',
            },
          ),
          (
            'editar_escena_musica',
            {'campanaId': 'costa', 'escenaId': 'x', 'nombre': 'Robada'},
          ),
          ('editar_escenario', {'escenarioId': scenarioId, 'nombre': 'Robado'}),
          for (final (destino, id) in [
            ('escenario', scenarioId),
            ('personaje', 'sagan'),
            ('pnj', pnjId),
          ])
            (
              'vincular_imagen',
              {'destino': destino, 'id': id, 'url': 'https://img.example/a'},
            ),
          for (final (destino, id) in [
            ('escenario', scenarioId),
            ('personaje', 'sagan'),
            ('pnj', pnjId),
          ])
            ('pedir_subida_imagen', {'destino': destino, 'id': id}),
          ('ver_personaje', {'pnjId': pnjId}),
          ('ver_guion', {'guionId': scriptId}),
          ('ver_guion', {'campanaId': 'costa', 'capituloId': 'uno'}),
          (
            'editar_guion',
            {
              'guionId': scriptId,
              'acciones': [
                {'type': 'setName', 'name': 'Robado'},
              ],
            },
          ),
          (
            'asignar_guion',
            {'campanaId': 'costa', 'capituloId': 'uno', 'guionId': scriptId},
          ),
          (
            'avanzar_guion',
            {
              'campanaId': 'costa',
              'capituloId': 'uno',
              'accion': 'alcanzar',
              'hitoId': 'h1',
            },
          ),
        ]) {
          final out = await tool(intruso, name, args);
          expect(out.error, contains('no encontrad'), reason: name);
        }
        expect((await characters.find('ana', 'sagan'))!.toJson(), before);
        expect(
          (await campaigns.find('ana', 'costa'))!.toJson(),
          campaignBefore,
        );
        expect(await chapters.listFor('ana', 'costa'), hasLength(1));
        expect((await scenarios.find('ana', scenarioId))!.name, 'Faro');
        expect(fetched, isEmpty);
        expect(
          (await chapters.find('ana', 'costa', 'uno'))!.state,
          ChapterState.planned,
        );
        expect(
          (await tool(token('ana'), 'ver_guion', {
            'campanaId': 'costa',
            'capituloId': 'uno',
          })).data,
          scriptBefore.data,
        );
      },
    );
  });

  group('herramientas', () {
    test('el daño sale de CombatOps y se guarda en la ficha propia', () async {
      final sagan = await addCharacter('ana', 'sagan');
      final sheet = CharacterCompiler(content).compile(sagan);
      final ana = token('ana');

      final ficha = await tool(ana, 'ver_personaje', {'personajeId': 'sagan'});
      expect(ficha.data!['ca'], sheet.armorClass);
      expect(ficha.data!['pgMaximos'], sheet.maxHp);

      final golpe = await tool(ana, 'aplicar_dano_o_curacion', {
        'personajeId': 'sagan',
        'tipo': 'dano',
        'cantidad': 3,
      });
      final expected = Character.fromJson(sagan.toJson());
      CombatOps.applyDamage(expected.combat, 3, sheet: sheet);
      expect(golpe.data!['pgActuales'], expected.combat.currentHp);
      expect(
        (await characters.find('ana', 'sagan'))!.combat.currentHp,
        expected.combat.currentHp,
      );
    });

    test('el guion se edita todo o nada, avanza con el motor y compartir '
        'publica la nota', () async {
      await campaigns.create('ana', const Campaign(id: 'costa', name: 'Costa'));
      await chapters.create(
        'ana',
        'costa',
        const Chapter(id: 'uno', name: 'Uno'),
      );
      final ana = token('ana');
      final creado = await tool(ana, 'crear_guion', {
        'nombre': 'El faro',
        'acciones': [
          {'type': 'addMilestone', 'id': 'llegada', 'title': 'Llegada'},
          {
            'type': 'saveNote',
            'milestone': 'llegada',
            'note': {'id': 'n1', 'kind': 'readAloud', 'body': 'El viento…'},
          },
          {
            'type': 'addFork',
            'id': 'f',
            'paths': ['subir', 'huir'],
          },
        ],
      });
      final scriptId = creado.data!['guion']['id'] as String;

      // Una acción que falla no deja guardadas las anteriores.
      final fallida = await tool(ana, 'editar_guion', {
        'guionId': scriptId,
        'acciones': [
          {'type': 'setName', 'name': 'Otro'},
          {'type': 'addMilestone', 'id': 'llegada', 'title': 'Repetido'},
        ],
      });
      expect(fallida.error, contains('Acción 2'));
      expect(
        (await tool(ana, 'ver_guion', {'guionId': scriptId})).data!['guion'],
        creado.data!['guion'],
      );

      final chapter = {'campanaId': 'costa', 'capituloId': 'uno'};
      await tool(ana, 'asignar_guion', {...chapter, 'guionId': scriptId});
      final avance = await tool(ana, 'avanzar_guion', {
        ...chapter,
        'accion': 'alcanzar',
        'hitoId': 'llegada',
        'caminoId': 'huir',
      });
      final script = Script.fromJson(creado.data!['guion']);
      final expected = ScriptProgressOps.apply(script, const ScriptProgress(), {
        'type': 'reach',
        'milestone': 'llegada',
        'path': 'huir',
      });
      expect(avance.data!['vista'], ScriptView.of(script, expected).toJson());

      await tool(ana, 'avanzar_guion', {
        ...chapter,
        'accion': 'compartir',
        'notaId': 'n1',
      });
      final campana = await tool(ana, 'ver_campana', {'campanaId': 'costa'});
      final shared = (campana.data!['notas'] as List).single;
      expect(shared['shared'], isTrue);
      expect(shared['title'], 'Llegada');

      final noteId = shared['id'] as String;
      await tool(ana, 'editar_nota', {
        'campanaId': 'costa',
        'notaId': noteId,
        'titulo': 'Partida',
        'compartida': false,
      });
      final editada = (await notes.find('ana', 'costa', noteId))!;
      expect(editada.title, 'Partida');
      expect(editada.shared, isFalse);
      expect(editada.body, shared['body']);
      await tool(ana, 'borrar_nota', {'campanaId': 'costa', 'notaId': noteId});
      expect(await notes.find('ana', 'costa', noteId), isNull);
    });

    test('crea campaña, capítulo y escenas de la cuenta, y la música '
        'solo de YouTube', () async {
      final ana = token('ana');
      final campana = await tool(ana, 'crear_campana', {
        'nombre': 'La Costa',
        'premisa': 'Contrabando y niebla.',
      });
      final campaignId = campana.data!['id'] as String;
      final capitulo = await tool(ana, 'crear_capitulo', {
        'campanaId': campaignId,
        'nombre': 'El faro',
        'objetivo': 'Encontrar al farero.',
      });
      final chapter = (await chapters.find(
        'ana',
        campaignId,
        capitulo.data!['id'] as String,
      ))!;
      expect(chapter.state, ChapterState.planned);
      expect(chapter.summary, 'Encontrar al farero.');

      final escenario = await tool(ana, 'crear_escenario', {
        'nombre': 'El faro',
        'descripcion': 'Piedra húmeda.',
      });
      expect(escenario.error, isNull);

      final rechazada = await tool(ana, 'crear_escena_musica', {
        'campanaId': campaignId,
        'nombre': 'Taberna',
        'url': 'https://open.spotify.com/track/abc',
      });
      expect(rechazada.error, contains('YouTube'));
      await tool(ana, 'crear_escena_musica', {
        'campanaId': campaignId,
        'nombre': 'Taberna',
        'url': 'https://youtu.be/dQw4w9WgXcQ',
      });
      final escenaId = (await campaigns.find(
        'ana',
        campaignId,
      ))!.musicScenes.single.id;
      expect(
        (await tool(ana, 'editar_escena_musica', {
          'campanaId': campaignId,
          'escenaId': escenaId,
          'url': 'https://open.spotify.com/track/abc',
        })).error,
        contains('YouTube'),
      );
      await tool(ana, 'editar_escena_musica', {
        'campanaId': campaignId,
        'escenaId': escenaId,
        'nombre': 'Taberna del puerto',
      });
      final campaign = (await campaigns.find('ana', campaignId))!;
      expect(campaign.premise, 'Contrabando y niebla.');
      expect(campaign.musicScenes.single.name, 'Taberna del puerto');
      expect(campaign.musicScenes.single.url, 'https://youtu.be/dQw4w9WgXcQ');

      final scenarioId = escenario.data!['id'] as String;
      await tool(ana, 'editar_escenario', {
        'escenarioId': scenarioId,
        'descripcion': 'Piedra húmeda y sal.',
      });
      final scenario = (await scenarios.find('ana', scenarioId))!;
      expect(scenario.name, 'El faro');
      expect(scenario.description, 'Piedra húmeda y sal.');
    });

    test('los estados siguen las reglas de la app: un capítulo en marcha '
        'y el cierre no se deshace', () async {
      final ana = token('ana');
      await campaigns.create('ana', const Campaign(id: 'costa', name: 'Costa'));
      for (final id in ['uno', 'dos']) {
        await chapters.create('ana', 'costa', Chapter(id: id, name: id));
      }
      Future<String?> estado(String capitulo, String estado) async =>
          (await tool(ana, 'estado_capitulo', {
            'campanaId': 'costa',
            'capituloId': capitulo,
            'estado': estado,
          })).error;

      expect(await estado('uno', 'en_marcha'), isNull);
      expect(await estado('dos', 'en_marcha'), contains('Ya hay un capítulo'));
      expect(await estado('uno', 'completado'), isNull);
      expect(
        (await chapters.find('ana', 'costa', 'uno'))!.state,
        ChapterState.completed,
      );
      expect(await estado('uno', 'planificado'), contains('no se deshace'));
      expect(await estado('dos', 'en_marcha'), isNull);

      await tool(ana, 'estado_campana', {
        'campanaId': 'costa',
        'estado': 'en_pausa',
      });
      expect(
        (await campaigns.find('ana', 'costa'))!.state,
        CampaignState.paused,
      );

      final pnj = await tool(ana, 'crear_pnj', {'nombre': 'Farero'});
      final npcId = pnj.data!['id'] as String;
      await tool(ana, 'estado_pnj', {
        'campanaId': 'costa',
        'pnjId': npcId,
        'estado': 'muerto',
      });
      final listed = await tool(ana, 'listar_pnj');
      expect(listed.data!['items'][0]['campaigns'][0]['status'], 'dead');
    });

    test(
      'edita campaña y capítulo, y un capítulo cerrado no se edita',
      () async {
        final ana = token('ana');
        await campaigns.create(
          'ana',
          const Campaign(id: 'costa', name: 'Costa'),
        );
        await chapters.create(
          'ana',
          'costa',
          const Chapter(id: 'uno', name: 'Uno'),
        );
        await tool(ana, 'editar_campana', {
          'campanaId': 'costa',
          'premisa': 'Niebla.',
        });
        final campaign = (await campaigns.find('ana', 'costa'))!;
        expect((campaign.name, campaign.premise), ('Costa', 'Niebla.'));

        await tool(ana, 'editar_capitulo', {
          'campanaId': 'costa',
          'capituloId': 'uno',
          'oro': 50,
          'objetos': ['Mapa del contrabandista'],
        });
        final chapter = (await chapters.find('ana', 'costa', 'uno'))!;
        expect(chapter.grantsGold, 50);
        expect(chapter.grantsItems, ['Mapa del contrabandista']);

        await tool(ana, 'estado_capitulo', {
          'campanaId': 'costa',
          'capituloId': 'uno',
          'estado': 'completado',
        });
        final cerrado = await tool(ana, 'editar_capitulo', {
          'campanaId': 'costa',
          'capituloId': 'uno',
          'nombre': 'Otro',
        });
        expect(cerrado.error, contains('cerrado'));
      },
    );

    test('un PNJ con bloque copia la criatura y uno con ficha sale del '
        'creador, que no guarda una ficha a medias', () async {
      final ana = token('ana');
      final base = content.creaturesSorted.first;
      final conBloque = await tool(ana, 'crear_pnj', {
        'nombre': 'Guardián',
        'tipo': 'bloque',
        'criaturaBase': base.id,
      });
      final listed = await tool(ana, 'listar_pnj');
      final npc = (listed.data!['items'] as List).single['npc'];
      expect(npc['id'], conBloque.data!['id']);
      expect(npc['baseCreatureId'], base.id);

      // El bloque se reemplaza entero; el resto del PNJ queda como estaba.
      final otra = content.creaturesSorted.last;
      await tool(ana, 'actualizar_pnj', {
        'pnjId': npc['id'],
        'bloque': otra.toJson(),
      });
      final editado = ((await tool(ana, 'listar_pnj')).data!['items'] as List)
          .single['npc'];
      expect(editado['block']['id'], otra.id);
      expect(editado['name'], 'Guardián');
      final sin = await tool(ana, 'crear_pnj', {'nombre': 'Farero'});
      expect(
        (await tool(ana, 'actualizar_pnj', {
          'pnjId': sin.data!['id'],
          'bloque': otra.toJson(),
        })).error,
        contains('tipo bloque'),
      );

      final inicio = [
        {'type': 'selectRace', 'id': 'dwarf'},
        {'type': 'selectClass', 'id': 'barbarian'},
        {'type': 'selectBackground', 'id': 'soldier'},
        {'type': 'setSpread', 'plusTwo': 'strength', 'plusOne': 'constitution'},
        {'type': 'applySuggestedScores'},
        {'type': 'setClassEquipment', 'id': 'B'},
        {'type': 'setBackgroundEquipment', 'id': 'B'},
      ];
      final aMedias = await tool(ana, 'crear_pnj', {
        'nombre': 'Brunhild',
        'tipo': 'ficha',
        'acciones': inicio,
      });
      expect(aMedias.error, contains('no está completa'));
      final opciones = await tool(ana, 'opciones_ficha', {'acciones': inicio});
      expect(opciones.data!['pending'], isNotEmpty);

      // Las elecciones que faltan, tomadas del mismo creador y del catálogo.
      final d = CreationDraft(content);
      for (final a in inicio) {
        d.apply(a);
      }
      final completas = [
        ...inicio,
        for (final id in d.classSkillChoices.take(d.klass!.skillChoiceCount))
          {'type': 'toggle', 'pick': 'classSkill', 'id': id},
        for (final w in d.proficientWeapons.take(d.weaponMasterySlots))
          {'type': 'toggle', 'pick': 'weaponMastery', 'id': w.id},
        for (final slot in d.allProficiencyChoiceSlots)
          for (final id in slot.options.take(slot.count))
            {
              'type': 'toggle',
              'pick': 'proficiency',
              'id': id,
              'group': slot.groupId,
            },
        for (final id in ['elvish', 'orc'])
          {'type': 'toggle', 'pick': 'language', 'id': id},
      ];
      final conFicha = await tool(ana, 'crear_pnj', {
        'nombre': 'Brunhild',
        'tipo': 'ficha',
        'acciones': completas,
      });
      expect(conFicha.error, isNull);
      final all = (await tool(ana, 'listar_pnj')).data!['items'] as List;
      expect(all, hasLength(3));
      final conHoja = all.firstWhere(
        (n) => n['npc']['id'] == conFicha.data!['id'],
      );
      expect(conHoja['character']['classId'], 'barbarian');
    });

    test('el combate se arma con el motor, el jugador lo ve recién al '
        'empezar y al cerrarlo se archiva con los PG del PNJ', () async {
      final ana = token('ana');
      await campaigns.create('ana', const Campaign(id: 'costa', name: 'Costa'));
      await addCharacter('beto', 'elsbeth');
      final code = await campaigns.createShareCode(
        ownerUserId: 'beto',
        characterId: 'elsbeth',
      );
      await campaigns.redeemShareCode(
        dmUserId: 'ana',
        campaignId: 'costa',
        code: code!,
      );
      final vista = await tool(ana, 'ver_campana', {'campanaId': 'costa'});
      final memberId = vista.data!['jugadores'][0]['memberId'];
      final base = content.creaturesSorted.first;
      final pnj = await tool(ana, 'crear_pnj', {
        'nombre': 'Guardián',
        'tipo': 'bloque',
        'criaturaBase': base.id,
      });
      final npcId = pnj.data!['id'];
      Future<String> turnoDeBeto() async =>
          (await tool(token('beto'), 'ver_encuentro', {
                'personajeId': 'elsbeth',
              })).data!['turno']
              as String;

      final armado = await tool(ana, 'combate', {
        'campanaId': 'costa',
        'acciones': [
          {'type': 'addPlayer', 'memberId': memberId},
          {'type': 'addMonsters', 'creatureId': base.id, 'count': 2},
          {'type': 'addNpc', 'npcId': npcId, 'side': 'ally'},
          {'type': 'addPlayer', 'memberId': memberId},
        ],
      });
      expect(armado.data!['sinCambios'], [4]);
      final mesa = armado.data!['encuentro']['combatants'] as List;
      expect(mesa, hasLength(4));
      expect(await turnoDeBeto(), 'none');
      // Sumarlo al combate lo vinculó a la campaña, como en la app.
      final listed = await tool(ana, 'listar_pnj');
      expect(listed.data!['items'][0]['campaigns'][0]['status'], 'alive');

      final jugador = mesa.firstWhere((c) => c['kind'] == 'player')['id'];
      final sinIniciativa = await tool(ana, 'combate', {
        'campanaId': 'costa',
        'acciones': [
          {'type': 'start'},
        ],
      });
      expect(sinIniciativa.error, contains('Sagan'));

      final guardian = mesa.firstWhere((c) => c['kind'] == 'npc');
      await tool(ana, 'combate', {
        'campanaId': 'costa',
        'acciones': [
          {
            'type': 'start',
            'initiatives': {jugador: 99},
          },
          {'type': 'adjustHp', 'combatantId': guardian['id'], 'delta': -1},
        ],
      });
      expect(await turnoDeBeto(), 'active');

      await tool(ana, 'cerrar_combate', {'campanaId': 'costa'});
      expect(await encounters.find('ana', 'costa'), isNull);
      expect(await encounters.logsFor('ana', 'costa'), hasLength(1));
      final enCampana = await npcs.listForCampaign('ana', 'costa');
      expect(enCampana.single.currentHp, guardian['maxHp'] - 1);
    });

    test('la ficha propia cambia con el motor, todo o nada, y la subida '
        'llega al Cuaderno; los avisos del DM no tocan la ficha', () async {
      final ana = token('ana');
      final beto = token('beto');
      await campaigns.create('ana', const Campaign(id: 'costa', name: 'Costa'));
      await addCharacter('beto', 'elsbeth');
      final code = await campaigns.createShareCode(
        ownerUserId: 'beto',
        characterId: 'elsbeth',
      );
      await campaigns.redeemShareCode(
        dmUserId: 'ana',
        campaignId: 'costa',
        code: code!,
      );

      // Lo que falta, elegido con las opciones de la misma vista.
      Future<Map<String, dynamic>> vistaNivel(Map<String, dynamic> d) async =>
          (await tool(beto, 'opciones_nivel', {
            'personajeId': 'elsbeth',
            'borrador': d,
          })).data!;
      final inicial = await vistaNivel({'classId': 'fighter'});
      final draft = {
        'classId': 'fighter',
        'featurePicks': {
          for (final f in inicial['featureSlots'] as List)
            f['groupId']: [
              for (final o in (f['options'] as List).take(f['count'] as int))
                o['id'],
            ],
        },
      };
      final opciones = await vistaNivel(draft);
      expect(opciones['complete'], isTrue, reason: '${opciones['open']}');
      final subida = await tool(beto, 'editar_ficha', {
        'personajeId': 'elsbeth',
        'acciones': [
          {'type': 'levelUp', 'draft': draft},
          {
            'type': 'setCoins',
            'coins': {'gp': 10},
          },
        ],
      });
      expect(subida.data!['nivel'], 2);
      expect(await levelUps.listFor('ana', 'costa'), hasLength(1));

      final antes = (await characters.find('beto', 'elsbeth'))!.toJson();
      final fallida = await tool(beto, 'editar_ficha', {
        'personajeId': 'elsbeth',
        'acciones': [
          {
            'type': 'setCoins',
            'coins': {'gp': 99},
          },
          {'type': 'addItem', 'item': 'no-existe'},
        ],
      });
      expect(fallida.error, contains('no-existe'));
      expect((await characters.find('beto', 'elsbeth'))!.toJson(), antes);

      final vista = await tool(ana, 'ver_campana', {'campanaId': 'costa'});
      final memberId = vista.data!['jugadores'][0]['memberId'];
      // El DM lee la ficha del jugador; el jugador, aunque sea el dueño, no
      // la alcanza por la mesa de otro.
      final jugador = await tool(ana, 'ver_jugador', {
        'campanaId': 'costa',
        'memberId': memberId,
      });
      expect(jugador.data!['id'], 'elsbeth');
      expect(jugador.data!['nivel'], 2);
      expect(jugador.data!['trasfondo']['id'], 'soldier');
      // El Diario es privado: ni el DM lo ve en la app.
      expect(jugador.data!.containsKey('diario'), isFalse);
      final origen = content.background('soldier')!.originFeatId!;
      expect(jugador.data!['dotes'], contains(content.feat(origen)!.name));
      expect(
        (await tool(beto, 'ver_jugador', {
          'campanaId': 'costa',
          'memberId': memberId,
        })).error,
        contains('no encontrado'),
      );
      final item = content.items.values.first;
      final inventado = await tool(ana, 'dar_objetos', {
        'campanaId': 'costa',
        'memberId': memberId,
        'objetos': [
          {'categoria': 'items', 'id': 'no-existe'},
        ],
      });
      expect(inventado.error, contains('no-existe'));
      await tool(ana, 'dar_objetos', {
        'campanaId': 'costa',
        'memberId': memberId,
        'objetos': [
          {'categoria': 'items', 'id': item.id},
        ],
      });
      await tool(ana, 'dar_inspiracion', {
        'campanaId': 'costa',
        'memberId': memberId,
      });
      expect(await itemGrants.listFor('beto', 'elsbeth'), hasLength(1));
      expect((await characters.find('beto', 'elsbeth'))!.toJson(), antes);
    });

    test('un homebrew que nombra un conjuro por su nombre y no por su id se '
        'rechaza', () async {
      final ana = token('ana');
      // Una especie del catálogo con conjuros, copiada como homebrew.
      final base = content.race('tiefling')!.toJson();
      final spellId = RegExp(
        r'"spellId":"([^"]+)"',
      ).firstMatch(jsonEncode(base))!.group(1)!;
      Map<String, dynamic> doc(String ref) =>
          jsonDecode(
                  jsonEncode(
                    base,
                  ).replaceAll('"spellId":"$spellId"', '"spellId":"$ref"'),
                )
                as Map<String, dynamic>
            ..['id'] = 'tiefling-propio'
            ..['source'] = 'homebrew';

      final conNombre = await tool(ana, 'crear_homebrew', {
        'categoria': 'races',
        'documento': doc(content.spell(spellId)!.name),
      });
      expect(conNombre.error, contains('no existen'));
      final conId = await tool(ana, 'crear_homebrew', {
        'categoria': 'races',
        'documento': doc(spellId),
      });
      expect(conId.error, isNull);
    });

    test('vincular_imagen pone la portada del escenario y el retrato '
        'principal del PNJ y del personaje', () async {
      final ana = token('ana');
      await addCharacter('ana', 'sagan');
      final escenario =
          (await tool(ana, 'crear_escenario', {
                'nombre': 'Faro',
                'descripcion': 'Torcido',
              })).data!['id']
              as String;
      final pnj =
          (await tool(ana, 'crear_pnj', {
                'nombre': 'Farero',
                'tipo': 'sin',
              })).data!['id']
              as String;
      // Un PNJ con ficha: el retrato va a la ficha y no a su documento.
      await characters.createNpcSheet(
        'ana',
        Character.fromJson({
          ...(await characters.find('ana', 'sagan'))!.toJson(),
          'id': 'ficha-pnj',
        }),
      );
      await npcs.insert(
        'ana',
        Npc(
          id: 'capitana',
          name: 'Capitana',
          sheetKind: NpcSheetKind.character,
          characterId: 'ficha-pnj',
        ),
      );

      for (final (destino, id) in [
        ('escenario', escenario),
        ('pnj', pnj),
        ('pnj', 'capitana'),
        ('personaje', 'sagan'),
        ('personaje', 'sagan'),
      ]) {
        final out = await tool(ana, 'vincular_imagen', {
          'destino': destino,
          'id': id,
          'url': 'https://img.example/a.png',
        });
        expect(out.error, isNull, reason: '$destino $id');
      }

      expect(await scenarios.readImage('ana', escenario), png);
      expect((await scenarios.find('ana', escenario))!.description, 'Torcido');
      final sagan = (await characters.find('ana', 'sagan'))!;
      // El segundo no pisa al primero: queda delante.
      expect(sagan.portraitPaths, hasLength(2));
      for (final key in [
        ...sagan.portraitPaths,
        (await npcs.find('ana', pnj))!.npc.portraitPaths.single,
        (await characters.findNpcSheet(
          'ana',
          'ficha-pnj',
        ))!.portraitPaths.single,
      ]) {
        final blob = await portraits.read(userId: 'ana', portraitKey: key);
        expect(blob!.bytes, png);
      }
      expect((await npcs.find('ana', 'capitana'))!.npc.portraitPaths, isEmpty);
    });

    test('la ficha de un PNJ propio se edita como una propia, y la de otra '
        'cuenta no', () async {
      final ana = token('ana');
      await addCharacter('ana', 'sagan');
      await characters.createNpcSheet(
        'ana',
        Character.fromJson({
          ...(await characters.find('ana', 'sagan'))!.toJson(),
          'id': 'ficha-pnj',
        }),
      );
      await npcs.insert(
        'ana',
        Npc(
          id: 'capitana',
          name: 'Capitana',
          sheetKind: NpcSheetKind.character,
          characterId: 'ficha-pnj',
        ),
      );
      final propia = {
        ...content.weapons.values.first.toJson(),
        'id': 'hacha-propia',
        'source': 'homebrew',
      };
      final creada = await tool(ana, 'crear_homebrew', {
        'categoria': 'weapons',
        'documento': propia,
      });
      expect(creada.error, isNull);
      Future<({Map<String, dynamic>? data, String? error})> editar(
        String bearer,
        Map<String, dynamic> accion,
      ) => tool(bearer, 'editar_ficha', {
        'pnjId': 'capitana',
        'acciones': [accion],
      });

      final dar = {'type': 'addItem', 'item': 'hacha-propia'};
      expect((await editar(token('beto'), dar)).error, contains('encontrad'));
      expect((await editar(ana, dar)).error, isNull);
      final ficha = await tool(ana, 'ver_personaje', {'pnjId': 'capitana'});
      expect(
        (ficha.data!['inventario'] as List).map((e) => e['itemId']),
        contains('hacha-propia'),
      );
      // El nombre de un PNJ vive en su documento y no en la ficha.
      expect(
        (await editar(ana, {'type': 'rename', 'name': 'Otra'})).error,
        contains('actualizar_pnj'),
      );
      // La ficha de un PNJ no se alcanza como si fuera un personaje.
      expect(
        (await tool(ana, 'ver_personaje', {'personajeId': 'ficha-pnj'})).error,
        contains('no encontrad'),
      );
    });

    test('un enlace de subida vincula una sola imagen, y no sirve con la '
        'escritura apagada', () async {
      final ana = token('ana');
      await addCharacter('ana', 'sagan');
      Future<Uri> enlace() async => Uri.parse(
        (await tool(ana, 'pedir_subida_imagen', {
              'destino': 'personaje',
              'id': 'sagan',
            })).data!['url']
            as String,
      );
      Future<int> subir(Uri url, List<int> bytes) async =>
          (await handler(Request('PUT', url, body: bytes))).statusCode;
      Future<List<String>> retratos() async =>
          (await characters.find('ana', 'sagan'))!.portraitPaths;

      final url = await enlace();
      expect(await subir(url, png), 200);
      expect(await subir(url, png), 404);
      final key = (await retratos()).single;
      final blob = await portraits.read(userId: 'ana', portraitKey: key);
      expect(blob!.bytes, png);

      expect(await subir(await enlace(), utf8.encode('<html>')), 400);
      final entregado = await enlace();
      await settings.save('ana', {'mcpWrite': false});
      expect(await subir(entregado, png), 403);
      expect(await retratos(), [key]);
    });

    test('la imagen no se baja de la red interna ni sin https', () async {
      for (final ip in [
        '127.0.0.1',
        '10.1.2.3',
        '172.17.0.1',
        '192.168.1.1',
        '169.254.169.254',
        '100.64.0.1',
        '0.0.0.0',
        '::1',
        '::ffff:10.0.0.1',
        'fd00::1',
        'fe80::1',
        '2002:a00:1::',
      ]) {
        expect(isPublicAddress(InternetAddress(ip)), isFalse, reason: ip);
      }
      expect(isPublicAddress(InternetAddress('1.1.1.1')), isTrue);
      expect(isPublicAddress(InternetAddress('2606:4700::1111')), isTrue);
      for (final url in ['https://127.0.0.1/a.png', 'http://1.1.1.1/a.png']) {
        await expectLater(
          fetchRemoteImage(Uri.parse(url), 1024),
          throwsA(isA<Exception>()),
        );
      }
    });

    test('un argumento que el esquema no declara es un error', () async {
      final out = await tool(token('ana'), 'listar_personajes', {'otro': 1});
      expect(out.error, contains('otro'));
    });
  });
}
