part of 'app.dart';

/// Lo que el MCP necesita además de los repositorios.
class McpDependencies {
  final McpTokenVerifier verifier;

  /// `sub` de Zitadel → cuenta, la misma función del login web.
  final Future<String> Function(String subject) resolveAccount;
  final McpAuditRepository audit;

  /// El catálogo SRD, cargado una vez al arrancar. El homebrew de cada cuenta
  /// se le suma en cada llamada que lo necesita.
  final ContentRepository content;
  final Uri publicBaseUrl;
  final Uri issuer;
  final String projectId;

  /// El client ID fijo de la app del asistente en Zitadel. No es un secreto:
  /// Ajustes lo muestra para que la persona lo pegue al conectar.
  final String clientId;

  const McpDependencies({
    required this.verifier,
    required this.resolveAccount,
    required this.audit,
    required this.content,
    required this.publicBaseUrl,
    required this.issuer,
    required this.projectId,
    required this.clientId,
  });
}

/// Las herramientas del MCP. Llaman a los repositorios con la cuenta del
/// token, así que la autorización es la del `WHERE` de siempre: lo ajeno no
/// aparece, y responde igual que lo que no existe.
///
/// Ninguna calcula una regla: la ficha sale de `CharacterCompiler` y los
/// cambios de combate, de `CombatOps`, igual que en la app.
List<McpTool> _mcpTools({
  required McpDependencies mcp,
  required CharacterRepository characters,
  required CampaignRepository campaigns,
  required ChapterRepository chapters,
  required NoteRepository notes,
  required EncounterRepository encounters,
  required EventRepository events,
  required NpcRepository npcs,
  required RepositoryTransactionRunner transactions,
  required HomebrewRepository homebrew,
  required ScriptRepository scripts,
  required ScenarioRepository scenarios,
}) {
  /// El catálogo de la cuenta: el oficial más su homebrew, que pisa lo
  /// oficial con el mismo id, como en la app.
  Future<ContentRepository> contentFor(String userId) async {
    final own = await homebrew.listForUser(userId);
    List<Map<String, dynamic>> of(String c) => own[c] ?? const [];
    return ContentRepository()
      ..addAll(mcp.content)
      ..addAll(
        ContentRepository.fromJsonPacks(
          weapons: of('weapons'),
          armor: of('armor'),
          items: of('items'),
          feats: of('feats'),
          races: of('races'),
          backgrounds: of('backgrounds'),
          spells: of('spells'),
          creatures: of('creatures'),
        ),
      );
  }

  Future<Character> ownCharacter(String userId, McpArgs args) async {
    final id = requireSafePathSegment(args.str('personajeId'));
    final c = await characters.find(userId, id);
    if (c == null) throw const McpToolError('Personaje no encontrado.');
    return c;
  }

  /// La ficha como la ve la app: compilada, con la Forma Salvaje y el
  /// Cansancio encima, en ese orden (ver `sheet_screen.dart`).
  ComputedSheet sheetOf(Character c, ContentRepository repo) {
    final base = CharacterCompiler(repo).compile(c);
    final beastId = c.combat.wildShapeCreatureId;
    final beast = beastId == null ? null : repo.creature(beastId);
    return applyExhaustion(
      beast == null ? base : applyWildShape(base, beast),
      c.combat.exhaustion,
    );
  }

  Map<String, dynamic> hpOf(Character c, ComputedSheet s) => {
    'pgActuales': c.combat.currentHp,
    'pgMaximos': s.maxHp,
    'pgTemporales': c.combat.tempHp,
    'condiciones': c.combat.conditions.toList(),
    'cansancio': c.combat.exhaustion,
  };

  /// Guarda un cambio de combate de un personaje propio. `upsert` lleva la
  /// cuenta en la clave: no hay forma de escribir la ficha de otra.
  ///
  /// Pisa el documento entero y le cambia la versión: si la ficha está
  /// abierta en el navegador, su próximo guardado llega con la versión vieja,
  /// recibe 409 y la app relee este cambio en vez de pisarlo.
  Future<McpResult> saveCombat(
    String userId,
    Character c,
    ComputedSheet s,
    String summary,
  ) async {
    await characters.upsert(userId, c);
    return McpResult({'personajeId': c.id, ...hpOf(c, s)}, summary);
  }

  Future<Campaign> ownCampaign(String userId, String id) async {
    final campaign = await campaigns.find(userId, requireSafePathSegment(id));
    if (campaign == null) throw const McpToolError('Campaña no encontrada.');
    return campaign;
  }

  Map<String, dynamic> str(String description, [Iterable<String>? values]) => {
    'type': 'string',
    'description': description,
    if (values != null) 'enum': values.toList(),
  };

  final personajeId = str('Id del personaje, de listar_personajes.');
  final campanaId = str('Id de la campaña, de listar_campanas.');
  const npcTexts = {
    'apariencia': 'appearance',
    'formaDeHablar': 'speech',
    'trasfondo': 'background',
  };
  final npcProps = {
    'apariencia': str('Cómo se ve.'),
    'formaDeHablar': str('Cómo habla.'),
    'trasfondo': str('Historia y motivaciones.'),
    'etiquetas': {
      'type': 'array',
      'items': {'type': 'string'},
      'description': 'Etiquetas libres: aliado, tabernero, Neverwinter…',
    },
  };

  final capituloId = str('Id del capítulo, de ver_campana.');
  final guionId = str('Id del guion, de listar_guiones.');

  /// El capítulo de una campaña propia, como `onChapter` en las rutas del
  /// guion: las dos se validan antes de tocar nada.
  Future<(String, String)> ownChapter(String userId, McpArgs args) async {
    final campaign = await ownCampaign(userId, args.str('campanaId'));
    final chapterId = requireSafePathSegment(args.str('capituloId'));
    if (await chapters.find(userId, campaign.id, chapterId) == null) {
      throw const McpToolError('Capítulo no encontrado.');
    }
    return (campaign.id, chapterId);
  }

  Future<Script> ownScript(String userId, String id) async {
    final stored = await scripts.find(userId, requireSafePathSegment(id));
    if (stored == null) throw const McpToolError('Guion no encontrado.');
    return stored.script;
  }

  /// El guion de un capítulo con su progreso y la vista que calcula el motor,
  /// igual que la respuesta de `/api/campaigns/<id>/chapters/<id>/script`.
  /// El creador de personajes del motor con [raw] aplicadas en orden, como
  /// lo hace la app paso a paso. Una acción que el creador no conoce se
  /// rechaza: él la ignoraría en silencio y el asistente creería que valió.
  Future<CreationDraft> creationDraft(String userId, Object? raw) async {
    if (raw is! List) {
      throw const McpToolError('«acciones» tiene que ser una lista.');
    }
    final draft = CreationDraft(await contentFor(userId));
    for (final (i, action) in raw.indexed) {
      if (action is! Map<String, dynamic> ||
          !_creationActions.contains(action['type'])) {
        throw McpToolError(
          'Acción ${i + 1}: «type» tiene que ser uno de: '
          '${_creationActions.join(', ')}.',
        );
      }
      draft.apply(action);
    }
    return draft;
  }

  final fichaAcciones = <String, dynamic>{
    'type': 'array',
    'items': {'type': 'object'},
    'description': _creationActionsHelp,
  };

  Future<McpResult> chapterScriptResult(
    String userId,
    String campaignId,
    String chapterId,
  ) async {
    final current = await scripts.forChapter(userId, campaignId, chapterId);
    if (current == null) {
      return McpResult({'guion': null}, 'El capítulo no tiene guion.');
    }
    final view = ScriptView.of(current.script, current.progress);
    final now = view.currentId == null
        ? null
        : current.script.milestone(view.currentId!);
    return McpResult(
      {
        'guion': current.script.toJson(),
        'progreso': current.progress.toJson(),
        'vista': view.toJson(),
        'campanasQueLoUsan': current.campaigns,
      },
      switch (view) {
        ScriptView(finished: true) => '${current.script.name}: terminado.',
        ScriptView(awaitingFork: final fork?) =>
          '${current.script.name}: toca elegir camino en «$fork».',
        _ when now != null =>
          '${current.script.name}: ahora «${now.title.isEmpty ? now.id : now.title}».',
        _ => '${current.script.name}: sin hitos.',
      },
    );
  }

  /// Aplica las acciones de `ScriptEdits` en orden. Lo que el motor deja
  /// pasar en silencio porque en la app no puede ocurrir (una nota o un
  /// vínculo ilegibles quedan igual) acá es un error: el modelo creería que
  /// lo guardó.
  Script applyEdits(Script script, Object? raw) {
    if (raw is! List || raw.any((a) => a is! Map<String, dynamic>)) {
      throw const McpToolError(
        '«acciones» tiene que ser una lista de objetos.',
      );
    }
    var result = script;
    for (final (i, action) in raw.cast<Map<String, dynamic>>().indexed) {
      final where = 'Acción ${i + 1} (${action['type']})';
      if (action['type'] == 'saveNote') {
        final note = action['note'];
        if (ScriptNote.tryFromJson(note) == null ||
            (note is Map &&
                note['check'] != null &&
                ScriptCheck.tryFromJson(note['check']) == null)) {
          throw McpToolError('$where: la nota no se puede leer.');
        }
      }
      if (action['type'] == 'saveLink' &&
          ScriptLink.tryFromJson(action['link']) == null) {
        throw McpToolError('$where: el vínculo no se puede leer.');
      }
      try {
        result = ScriptEdits.apply(result, action);
      } on FormatException catch (e) {
        throw McpToolError('$where: ${e.message}');
      } on TypeError {
        // El motor confía en los tipos que manda la app; el modelo puede
        // mandar otros. Nada se guardó todavía.
        throw McpToolError('$where: algún campo tiene un tipo equivocado.');
      }
    }
    return result;
  }

  final acciones = <String, dynamic>{
    'type': 'array',
    'items': {'type': 'object'},
    'description': _scriptActionsHelp,
  };

  const catalogKinds = [
    'conjuros',
    'criaturas',
    'objetos_magicos',
    'dotes',
    'clases',
    'especies',
  ];

  return [
    McpTool(
      name: 'listar_personajes',
      title: 'Listar personajes',
      description:
          'Los personajes jugadores de la cuenta (no los PNJ), con nivel y '
          'especie. Es el punto de partida: de acá sale el personajeId que '
          'piden las demás herramientas.',
      properties: {'cursor': mcpCursorProperty},
      scope: McpScope.lectura,
      run: (who, args) async {
        final all = await characters.listForUser(who.userId);
        final page = mcpPage([
          for (final s in all)
            {
              'id': s.character.id,
              'nombre': s.character.name,
              'nivel': s.character.totalLevel,
              'especie': s.character.raceId,
            },
        ], args);
        return McpResult(page, '${all.length} personajes.');
      },
    ),
    McpTool(
      name: 'ver_personaje',
      title: 'Ver ficha',
      description:
          'La ficha calculada de un personaje propio: CA, PG (actuales, '
          'máximos y temporales), condiciones, Cansancio, velocidad, '
          'características con modificador y salvación, habilidades (id en '
          'inglés → modificador, competencia y pericia), rasgos, ataques, '
          'recursos con sus usos gastados, conjuros, monedas e inventario. '
          'Los números ya vienen con todas las reglas aplicadas (Forma '
          'Salvaje y Cansancio incluidos): citálos tal cual, no los '
          'recalcules.',
      properties: {'personajeId': personajeId},
      required: ['personajeId'],
      scope: McpScope.lectura,
      run: (who, args) async {
        final c = await ownCharacter(who.userId, args);
        final repo = await contentFor(who.userId);
        final s = sheetOf(c, repo);
        return McpResult(
          {
            'id': c.id,
            'nombre': c.name,
            'nivel': s.level,
            'clases': s.classLevels,
            'especie': c.raceId,
            'ca': s.armorClass,
            ...hpOf(c, s),
            'velocidad': s.speed,
            'iniciativa': s.initiative,
            'bonoCompetencia': s.proficiencyBonus,
            'caracteristicas': {
              for (final a in Ability.values)
                a.name: {
                  'puntuacion': s.abilityScores[a],
                  'modificador': s.abilityModifiers[a],
                  'salvacion': s.savingThrow(a),
                },
            },
            'percepcionPasiva': s.passivePerception,
            'habilidades': {
              for (final k in Skill.values)
                k.id: {
                  'modificador': s.skillModifier(k.id),
                  'competente': s.skillProficiencies.contains(k.id),
                  'pericia': s.expertiseSkills.contains(k.id),
                },
            },
            'resistencias': s.resistances.toList(),
            'inmunidades': s.immunities.toList(),
            'inmunidadesACondiciones': s.conditionImmunities.toList(),
            'idiomas': s.languages.toList(),
            'rasgos': [for (final p in s.passives) p.toJson()],
            'ataques': [for (final a in s.attacks) a.toJson()],
            'recursos': [
              for (final r in s.resources)
                {...r.toJson(), 'usados': c.combat.resourceUsage[r.key] ?? 0},
            ],
            if (s.spellcasting != null) 'conjuros': s.spellcasting!.toJson(),
            // Lo que lleva no es un resultado de reglas: sale del personaje,
            // con el nombre del catálogo para que se entienda sin buscarlo.
            'monedas': c.coins,
            'inventario': [
              for (final e in c.inventory)
                {
                  'nombre': e.customName.trim().isNotEmpty
                      ? e.customName
                      : repo.weapon(e.itemId)?.name ??
                            repo.armor[e.itemId]?.name ??
                            repo.item(e.itemId)?.name ??
                            e.itemId,
                  ...e.toJson(),
                },
            ],
          },
          '${c.name}, nivel ${s.level}: CA ${s.armorClass}, PG ${c.combat.currentHp}/${s.maxHp}.',
        );
      },
    ),
    McpTool(
      name: 'listar_campanas',
      title: 'Listar campañas',
      description:
          'Las campañas que la cuenta dirige (rol «dm») y aquellas en que '
          'juega con alguno de sus personajes (rol «jugador», con el '
          'personajeId con que juega). Una misma campaña aparece una vez por '
          'cada personaje propio que está en ella.',
      properties: {'cursor': mcpCursorProperty},
      scope: McpScope.lectura,
      run: (who, args) async {
        final items = <Map<String, dynamic>>[
          for (final c in await campaigns.listForDm(who.userId))
            {
              'id': c.id,
              'nombre': c.name,
              'estado': c.state.toJson(),
              'rol': 'dm',
            },
        ];
        for (final s in await characters.listForUser(who.userId)) {
          for (final p in await campaigns.listPlayerCampaignProjection(
            ownerUserId: who.userId,
            characterId: s.character.id,
          )) {
            items.add({
              'id': p.campaign.id,
              'nombre': p.campaign.name,
              'estado': p.campaign.state.toJson(),
              'rol': 'jugador',
              'personajeId': s.character.id,
            });
          }
        }
        return McpResult(mcpPage(items, args), '${items.length} campañas.');
      },
    ),
    McpTool(
      name: 'ver_campana',
      title: 'Ver campaña',
      description:
          'Una campaña. Si la dirige la cuenta, la vista del DM: la campaña, '
          'sus capítulos (id, estado planned/active/completed y objetivo en '
          'summary), los jugadores, todas las notas del Registro y los PNJ. '
          'Si juega en ella, pasá también el personajeId (de '
          'listar_campanas) y devuelve solo lo que ve ese jugador: el '
          'capítulo en curso, los cerrados, las notas que el DM compartió, '
          'el grupo y las batallas. Lo privado del DM no llega nunca.',
      properties: {
        'campanaId': campanaId,
        'personajeId': str('Solo como jugador: el personaje con que juega.'),
      },
      required: ['campanaId'],
      scope: McpScope.lectura,
      run: (who, args) async {
        final id = requireSafePathSegment(args.str('campanaId'));
        final own = await campaigns.find(who.userId, id);
        if (own != null) {
          final members = await campaigns.listMembers(who.userId, id);
          final npcList = await npcs.listForCampaign(who.userId, id);
          return McpResult({
            'rol': 'dm',
            'campana': own.toJson(),
            'capitulos': [
              for (final c in await chapters.listFor(who.userId, id))
                c.toJson(),
            ],
            // Como el handler de miembros: campo por campo, sin la cuenta
            // dueña de cada personaje.
            'jugadores': [
              for (final m in members)
                {
                  'memberId': m.memberId,
                  'nombre': m.character.name,
                  'nivel': m.character.totalLevel,
                },
            ],
            'notas': [
              for (final n in await notes.listFor(who.userId, id)) n.toJson(),
            ],
            'pnj': [
              for (final e in npcList)
                {
                  'id': e.npc.id,
                  'nombre': e.npc.name,
                  'estado': e.status.toJson(),
                },
            ],
          }, '${own.name}: ${members.length} jugadores.');
        }
        final characterId = args.optStr('personajeId');
        if (characterId == null) {
          throw const McpToolError('Campaña no encontrada.');
        }
        final projections = await campaigns.listPlayerCampaignProjection(
          ownerUserId: who.userId,
          characterId: requireSafePathSegment(characterId),
        );
        final p = projections.where((p) => p.campaign.id == id).firstOrNull;
        if (p == null) throw const McpToolError('Campaña no encontrada.');
        // La misma función que la ficha del jugador: antes esto copiaba la
        // poda a mano y se perdía el capítulo en curso y las notas
        // compartidas.
        return McpResult({
          'rol': 'jugador',
          ..._playerCampaignJson(p),
        }, '${p.campaign.name}, como jugador.');
      },
    ),
    McpTool(
      name: 'ver_encuentro',
      title: 'Ver combate',
      description:
          'El combate en curso. Como DM, pasá campanaId y devuelve el '
          'encuentro entero: combatientes, iniciativa, ronda y de quién es '
          'el turno. Como jugador, pasá personajeId y devuelve lo que ese '
          'jugador ve del turno («none» si no hay combate). Para llevarlo, '
          'combate y cerrar_combate.',
      properties: {'campanaId': campanaId, 'personajeId': personajeId},
      scope: McpScope.lectura,
      run: (who, args) async {
        if (args.has('campanaId') == args.has('personajeId')) {
          throw const McpToolError('Pasá campanaId o personajeId, uno solo.');
        }
        if (args.has('campanaId')) {
          final id = requireSafePathSegment(args.str('campanaId'));
          final encounter = await encounters.find(who.userId, id);
          if (encounter == null) {
            throw const McpToolError('No hay ningún combate en curso.');
          }
          return McpResult({
            'encuentro': encounter.toJson(),
          }, 'Combate en curso.');
        }
        final c = await ownCharacter(who.userId, args);
        final turn = await encounters.turnFor(
          userId: who.userId,
          characterId: c.id,
        );
        return McpResult({'turno': turn.toJson()}, 'Turno de ${c.name}.');
      },
    ),
    McpTool(
      name: 'combate',
      title: 'Llevar el combate',
      description:
          'Arma y lleva el combate de una campaña que dirige la cuenta, con '
          'las mismas acciones que la mesa de la app, aplicadas en orden y '
          'guardadas juntas. Si no hay combate, la primera acción lo abre en '
          'preparación: el jugador no ve nada hasta «start». Los PG de los '
          'jugadores no se llevan acá sino en su ficha. Devuelve el '
          'encuentro y qué acciones no cambiaron nada.',
      properties: {
        'campanaId': campanaId,
        'acciones': {
          'type': 'array',
          'items': {'type': 'object'},
          'description': _encounterActionsHelp,
        },
      },
      required: ['campanaId', 'acciones'],
      scope: McpScope.escritura,
      destructive: true,
      idempotent: false,
      run: (who, args) async {
        final campaign = await ownCampaign(who.userId, args.str('campanaId'));
        final raw = args.raw['acciones'];
        if (raw is! List ||
            raw.isEmpty ||
            raw.any((a) => a is! Map<String, dynamic>)) {
          throw const McpToolError(
            '«acciones» tiene que ser una lista de objetos.',
          );
        }
        final repo = await contentFor(who.userId);
        var n = 0;
        String newId(String p) =>
            '$p-${DateTime.now().microsecondsSinceEpoch}-${n++}';
        return transactions.run((r) async {
          var current = await r.encounters.find(
            who.userId,
            campaign.id,
            forUpdate: true,
          );
          final members = await r.campaigns.listMembers(
            who.userId,
            campaign.id,
          );
          final unchanged = <int>[];
          for (final (i, a) in raw.cast<Map<String, dynamic>>().indexed) {
            final where = 'Acción ${i + 1} (${a['type']})';
            // El modelo nombra a la gente por id; el motor espera lo que
            // arma la app. Se completa acá, contra las filas de esta cuenta.
            final action = <String, dynamic>{...a};
            try {
              switch (a['type']) {
                case 'addPlayer':
                  final m = members
                      .where((m) => m.memberId == a['memberId'])
                      .firstOrNull;
                  if (m == null) {
                    throw McpToolError('$where: no es jugador de la campaña.');
                  }
                  action['name'] = m.character.name;
                  action['initiative'] = a['initiative'] ?? 0;
                case 'addNpc':
                  final npcId = requireSafePathSegment('${a['npcId']}');
                  final revive = a['revive'] == true;
                  var entry = (await r.npcs.listForCampaign(
                    who.userId,
                    campaign.id,
                  )).where((e) => e.npc.id == npcId).firstOrNull;
                  // Como la app: vincular antes de sumar, así el combate no
                  // gana un PNJ que la campaña no tiene.
                  if (entry == null || revive) {
                    final linked = await r.npcs.link(
                      who.userId,
                      campaign.id,
                      npcId,
                      status: revive ? NpcStatus.alive : null,
                    );
                    if (linked == null) {
                      throw McpToolError('$where: PNJ no encontrado.');
                    }
                  }
                  final stored = await r.npcs.find(who.userId, npcId);
                  action['entry'] = {
                    'npc': stored!.npc.toJson(),
                    if (stored.sheet != null)
                      'character': stored.sheet!.toJson(),
                    // Sin estado se lee como recién sacado de la biblioteca:
                    // entra con los PG enteros, igual que en la app.
                    if (entry != null) 'status': entry.status.toJson(),
                    if (entry?.currentHp != null) 'currentHp': entry!.currentHp,
                  };
                  action['initiative'] = a['initiative'] ?? 0;
                case 'start':
                  if (current == null) break;
                  final given = (a['initiatives'] as Map? ?? const {})
                      .cast<String, num>();
                  final missing = [
                    for (final c in current.combatants)
                      if (c.kind == CombatantKind.player &&
                          !given.containsKey(c.id))
                        c.name,
                  ];
                  if (missing.isNotEmpty) {
                    throw McpToolError(
                      '$where: falta la iniciativa de ${missing.join(', ')}.',
                    );
                  }
                  // Monstruos y PNJ sin número tiran solos, como la
                  // sugerencia de la app.
                  final entries = {
                    for (final e in await r.npcs.listForCampaign(
                      who.userId,
                      campaign.id,
                    ))
                      e.npc.id: EncounterNpc(
                        npc: e.npc,
                        sheet: e.sheet,
                        status: e.status.toJson(),
                        currentHp: e.currentHp,
                      ),
                  };
                  action['initiatives'] = {
                    ...suggestInitiatives(current, npcs: entries, repo: repo),
                    ...given,
                  };
              }
              final next = EncounterActions.apply(
                current,
                repo,
                action,
                newId: newId,
              );
              if (next == null) {
                unchanged.add(i + 1);
              } else {
                current = next;
              }
            } on McpToolError {
              rethrow;
            } on FormatException catch (e) {
              throw McpToolError('$where: ${e.message}');
            } on TypeError {
              // El motor confía en los tipos que manda la app; nada se
              // guardó todavía.
              throw McpToolError('$where: falta un campo o tiene otro tipo.');
            }
          }
          final e = current;
          if (e == null) {
            throw const McpToolError('No hay ningún combate en curso.');
          }
          await r.encounters.save(who.userId, campaign.id, e);
          final turn = e.current;
          return McpResult(
            {'encuentro': e.toJson(), 'sinCambios': unchanged},
            e.stage == EncounterStage.preparing
                ? 'Preparando: ${e.combatants.length} combatientes.'
                : 'Ronda ${e.round}, turno de ${turn?.name ?? '—'}.',
          );
        });
      },
    ),
    McpTool(
      name: 'cerrar_combate',
      title: 'Cerrar el combate',
      description:
          'Termina el combate de una campaña que dirige la cuenta y lo '
          'archiva en el Registro, en el capítulo en curso; los PNJ quedan '
          'con los PG con que terminaron. Con descartar=true lo borra sin '
          'archivar, para un combate abierto por error.',
      properties: {
        'campanaId': campanaId,
        'pnjMuertos': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'npcId de los PNJ que murieron en este combate.',
        },
        'descartar': {'type': 'boolean'},
      },
      required: ['campanaId'],
      scope: McpScope.escritura,
      destructive: true,
      run: (who, args) async {
        final campaign = await ownCampaign(who.userId, args.str('campanaId'));
        if (await encounters.find(who.userId, campaign.id) == null) {
          throw const McpToolError('No hay ningún combate en curso.');
        }
        if (args.has('descartar') && args.boolean('descartar')) {
          await encounters.discard(who.userId, campaign.id);
          return McpResult({'descartado': true}, 'Combate descartado.');
        }
        await _closeEncounter(
          transactions,
          scenarios,
          scripts,
          who.userId,
          campaign,
          {...?args.optStrList('pnjMuertos')},
        );
        return McpResult({'archivado': true}, 'Combate cerrado y archivado.');
      },
    ),
    McpTool(
      name: 'buscar_catalogo',
      title: 'Buscar en el catálogo',
      description:
          'Busca en el catálogo SRD 2024 más el homebrew de la cuenta. Los '
          'nombres están en español y los ids en inglés o en español sin '
          'tildes. Con texto filtra por parte del nombre (paginado); con id '
          'devuelve la entrada completa (de una clase, solo dado de golpe y '
          'salvaciones). Sirve también para ver el esquema antes de '
          'crear_homebrew y para los creatureId de un combate preparado.',
      properties: {
        'tipo': str('Qué buscar.', catalogKinds),
        'texto': str('Parte del nombre, sin importar mayúsculas.'),
        'id': str('Id exacto, para ver la entrada completa.'),
        'cursor': mcpCursorProperty,
      },
      required: ['tipo'],
      scope: McpScope.lectura,
      run: (who, args) async {
        final kind = args.oneOf('tipo', catalogKinds);
        final repo = await contentFor(who.userId);
        final Map<
          String,
          ({
            String name,
            Map<String, dynamic> Function() full,
            Map<String, dynamic> extra,
          })
        >
        all = switch (kind) {
          'conjuros' => {
            for (final e in repo.spells.values)
              e.id: (
                name: e.name,
                full: e.toJson,
                extra: {'nivel': e.level, 'escuela': e.school},
              ),
          },
          'criaturas' => {
            for (final e in repo.creatures.values)
              e.id: (name: e.name, full: e.toJson, extra: const {}),
          },
          'objetos_magicos' => {
            for (final e in repo.items.values)
              if (e.rarity != null)
                e.id: (
                  name: e.name,
                  full: e.toJson,
                  extra: {'rareza': e.rarity},
                ),
          },
          'dotes' => {
            for (final e in repo.feats.values)
              e.id: (name: e.name, full: e.toJson, extra: const {}),
          },
          'clases' => {
            for (final e in repo.classes.values)
              e.id: (
                name: e.name,
                // La clase no se serializa entera: es lo único del catálogo
                // que no se carga como homebrew.
                full: () => {
                  'id': e.id,
                  'name': e.name,
                  'hitDie': e.hitDie,
                  'savingThrows': [for (final a in e.savingThrows) a.name],
                },
                extra: const {},
              ),
          },
          _ => {
            for (final e in repo.races.values)
              e.id: (name: e.name, full: e.toJson, extra: const {}),
          },
        };
        final id = args.optStr('id');
        if (id != null) {
          final entry = all[id];
          if (entry == null)
            throw const McpToolError('No está en el catálogo.');
          return McpResult({'entrada': entry.full()}, entry.name);
        }
        final text = args.optStr('texto')?.toLowerCase();
        final hits = [
          for (final e in all.entries)
            if (text == null || e.value.name.toLowerCase().contains(text))
              {'id': e.key, 'nombre': e.value.name, ...e.value.extra},
        ]..sort((a, b) => '${a['nombre']}'.compareTo('${b['nombre']}'));
        return McpResult(mcpPage(hits, args), '${hits.length} resultados.');
      },
    ),
    McpTool(
      name: 'listar_homebrew',
      title: 'Listar homebrew',
      description:
          'El contenido homebrew de la cuenta, por categoría. La entrada '
          'completa se lee con buscar_catalogo.',
      properties: {
        'categoria': str('Solo esta categoría.', homebrewCategories),
        'cursor': mcpCursorProperty,
      },
      scope: McpScope.lectura,
      run: (who, args) async {
        final only = args.has('categoria')
            ? args.oneOf('categoria', homebrewCategories)
            : null;
        final own = await homebrew.listForUser(who.userId);
        final items = [
          for (final e in own.entries)
            if (only == null || e.key == only)
              for (final d in e.value)
                {'categoria': e.key, 'id': d['id'], 'nombre': d['name']},
        ];
        return McpResult(mcpPage(items, args), '${items.length} entradas.');
      },
    ),
    McpTool(
      name: 'listar_pnj',
      title: 'Listar PNJ',
      description:
          'Los PNJ de la biblioteca del DM, con las campañas en que están y '
          'su estado en cada una (alive, dead, unknown). El id está en '
          'npc.id.',
      properties: {'cursor': mcpCursorProperty},
      scope: McpScope.lectura,
      run: (who, args) async {
        final all = await npcs.listForDm(who.userId);
        final items = [for (final s in all) _storedNpcJson(s)];
        return McpResult(mcpPage(items, args), '${all.length} PNJ.');
      },
    ),
    McpTool(
      name: 'ver_eventos',
      title: 'Ver avisos',
      description:
          'Los avisos pendientes de la cuenta: subidas de nivel, oro, objetos '
          'o Inspiración que otorgó un DM, y novedades de las campañas. No '
          'los marca como vistos.',
      properties: const {},
      scope: McpScope.lectura,
      run: (who, args) async {
        final pending = await events.listUnseen(who.userId);
        return McpResult({
          'eventos': [for (final e in pending) e.toJson()],
        }, '${pending.length} avisos.');
      },
    ),
    McpTool(
      name: 'aplicar_dano_o_curacion',
      title: 'Daño o curación',
      description:
          'Aplica daño, curación o PG temporales a un personaje propio, con '
          'las mismas reglas de la ficha: los temporales absorben primero y '
          'no se suman a los que ya tiene (queda el mayor), la curación no '
          'pasa del máximo y a 0 PG queda inconsciente. La cantidad ya '
          'tirada; Milantus no tira dados. Devuelve los PG resultantes.',
      properties: {
        'personajeId': personajeId,
        'tipo': str('Qué aplicar.', ['dano', 'curacion', 'pg_temporales']),
        'cantidad': {'type': 'integer', 'minimum': 0},
      },
      required: ['personajeId', 'tipo', 'cantidad'],
      scope: McpScope.escritura,
      destructive: true,
      idempotent: false,
      run: (who, args) async {
        final kind = args.oneOf('tipo', ['dano', 'curacion', 'pg_temporales']);
        final amount = args.integer('cantidad');
        final c = await ownCharacter(who.userId, args);
        final s = sheetOf(c, await contentFor(who.userId));
        switch (kind) {
          case 'dano':
            CombatOps.applyDamage(c.combat, amount, sheet: s);
          case 'curacion':
            CombatOps.applyHealing(c.combat, s.maxHp, amount);
          default:
            CombatOps.setTempHp(c.combat, amount);
        }
        return saveCombat(
          who.userId,
          c,
          s,
          '${c.name}: ${c.combat.currentHp}/${s.maxHp} PG.',
        );
      },
    ),
    McpTool(
      name: 'gestionar_condicion',
      title: 'Condición',
      description:
          'Pone o saca una condición a un personaje propio. Los ids están en '
          'inglés (poisoned = Envenenado, prone = Derribado…). El Cansancio '
          'no es una condición de esta lista: se maneja en la app.',
      properties: {
        'personajeId': personajeId,
        'condicion': str('Id de la condición.', conditionIds),
        'activa': {'type': 'boolean', 'description': 'true la pone.'},
      },
      required: ['personajeId', 'condicion', 'activa'],
      scope: McpScope.escritura,
      run: (who, args) async {
        final id = args.oneOf('condicion', conditionIds);
        final on = args.boolean('activa');
        final c = await ownCharacter(who.userId, args);
        final s = sheetOf(c, await contentFor(who.userId));
        CombatOps.setCondition(c.combat, id, on, sheet: s);
        return saveCombat(
          who.userId,
          c,
          s,
          '${c.name}: $id ${on ? 'sí' : 'no'}.',
        );
      },
    ),
    McpTool(
      name: 'descanso',
      title: 'Descanso',
      description:
          'Un descanso corto o largo de un personaje propio, como el botón de '
          'la ficha: recupera recursos y espacios según la regla; el largo '
          'además devuelve los PG y la mitad de los Dados de Golpe y baja un '
          'nivel de Cansancio. '
          'El corto no gasta Dados de Golpe: eso se hace en la app.',
      properties: {
        'personajeId': personajeId,
        'tipo': str('Qué descanso.', ['corto', 'largo']),
      },
      required: ['personajeId', 'tipo'],
      scope: McpScope.escritura,
      destructive: true,
      idempotent: false,
      run: (who, args) async {
        final kind = args.oneOf('tipo', ['corto', 'largo']);
        final c = await ownCharacter(who.userId, args);
        final s = sheetOf(c, await contentFor(who.userId));
        if (kind == 'corto') {
          CombatOps.shortRest(
            c.combat,
            s.resources,
            spellcasting: s.spellcasting,
          );
        } else {
          CombatOps.longRest(
            c.combat,
            s.maxHp,
            s.resources,
            c.totalLevel,
            // ponytail: los compañeros quedan con los PG que tienen; su
            // máximo lo arma hoy la ficha de la app. Si hace falta, pasar ese
            // cálculo al engine y usarlo acá.
            companionMaxHp: (i) => i.currentHp,
            grantsHeroicInspiration: s.heroicInspirationOnLongRest,
          );
        }
        return saveCombat(
          who.userId,
          c,
          s,
          '${c.name}: descanso $kind, ${c.combat.currentHp}/${s.maxHp} PG.',
        );
      },
    ),
    McpTool(
      name: 'crear_campana',
      title: 'Crear campaña',
      description:
          'Crea una campaña nueva, en curso, que dirige la cuenta. Sale '
          'vacía: los jugadores se suman desde la app, con el código que '
          'emite cada uno desde su ficha. Devuelve el id, que es el que '
          'piden crear_capitulo y crear_escena_musica.',
      properties: {
        'nombre': str('Nombre de la campaña.'),
        'premisa': str('Premisa corta, el pitch de dos líneas.'),
      },
      required: ['nombre'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final name = args.str('nombre').trim();
        if (name.isEmpty) throw const McpToolError('Falta el nombre.');
        // El id legible que arma la app con el nombre (`campaignIdFrom`); el
        // repositorio resuelve una colisión con otro.
        final slug = name
            .toLowerCase()
            .replaceAll(RegExp('[^a-z0-9]+'), '-')
            .replaceAll(RegExp(r'^-+|-+$'), '');
        final id = slug.isEmpty
            ? '${DateTime.now().millisecondsSinceEpoch}'
            : slug
                  .substring(0, slug.length < 40 ? slug.length : 40)
                  .replaceAll(RegExp(r'-+$'), '');
        final stored = await campaigns.create(
          who.userId,
          Campaign(
            id: requireSafePathSegment(id),
            name: name,
            premise: args.optStr('premisa')?.trim() ?? '',
          ),
        );
        return McpResult({'id': stored.id}, 'Campaña «$name» creada.');
      },
    ),
    McpTool(
      name: 'crear_capitulo',
      title: 'Crear capítulo',
      description:
          'Agrega un capítulo a una campaña que dirige la cuenta, al final '
          'de la lista y planificado: se empieza y se cierra desde la app. '
          'El objetivo es privado del DM; ningún jugador lo ve. Devuelve el '
          'id, para crear_nota o asignar_guion.',
      properties: {
        'campanaId': campanaId,
        'nombre': str('Nombre del capítulo.'),
        'objetivo': str('Qué tiene que pasar en este tramo. Privado.'),
      },
      required: ['campanaId', 'nombre'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final campaign = await ownCampaign(who.userId, args.str('campanaId'));
        final name = args.str('nombre').trim();
        if (name.isEmpty) throw const McpToolError('Falta el nombre.');
        final stored = await chapters.create(
          who.userId,
          campaign.id,
          Chapter(
            id: 'chapter-${DateTime.now().millisecondsSinceEpoch}',
            name: name,
            summary: args.optStr('objetivo')?.trim() ?? '',
          ),
        );
        return McpResult({'id': stored.id}, 'Capítulo «$name» creado.');
      },
    ),
    McpTool(
      name: 'crear_escenario',
      title: 'Crear escenario',
      description:
          'Crea un escenario (un lugar: la taberna, la cripta) en la '
          'Biblioteca del DM, con nombre y descripción. La portada y los '
          'personajes vinculados se cargan en la app. Devuelve el id, que '
          'sirve para un vínculo de tipo scenario en editar_guion.',
      properties: {
        'nombre': str('Nombre del lugar.'),
        'descripcion': str('Cómo es, qué hay, qué se siente.'),
      },
      required: ['nombre'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final name = args.str('nombre').trim();
        if (name.isEmpty) throw const McpToolError('Falta el nombre.');
        final stored = await scenarios.create(
          who.userId,
          ScenarioDraft(
            name: name,
            description: args.optStr('descripcion')?.trim() ?? '',
            imageChanged: false,
          ),
        );
        return McpResult({'id': stored.id}, 'Escenario «$name» creado.');
      },
    ),
    McpTool(
      name: 'crear_escena_musica',
      title: 'Crear escena de música',
      description:
          'Suma una escena de música (Taberna, Combate con el dragón) a una '
          'campaña que dirige la cuenta, al final de su lista. Solo enlaces '
          'de YouTube o YouTube Music, de un video o una lista; cualquier '
          'otro se rechaza. Es privada del DM: los jugadores no la ven.',
      properties: {
        'campanaId': campanaId,
        'nombre': str('Nombre de la escena.'),
        'url': str('Enlace de YouTube o YouTube Music.'),
        'alIniciarCombate': {
          'type': 'boolean',
          'description':
              'true la ofrece al empezar un combate. Por defecto, no.',
        },
      },
      required: ['campanaId', 'nombre', 'url'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final campaign = await ownCampaign(who.userId, args.str('campanaId'));
        final name = args.str('nombre').trim();
        final url = args.str('url').trim();
        if (name.isEmpty) throw const McpToolError('Falta el nombre.');
        if (MusicSource.parse(url) == null) {
          throw const McpToolError(
            'El enlace no es de YouTube ni de YouTube Music.',
          );
        }
        final scene = MusicScene(
          id: 'scene-${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          url: url,
          offerOnCombat:
              args.has('alIniciarCombate') && args.boolean('alIniciarCombate'),
        );
        await campaigns.upsert(
          who.userId,
          campaign.copyWith(musicScenes: [...campaign.musicScenes, scene]),
        );
        return McpResult({'id': scene.id}, 'Escena «$name» creada.');
      },
    ),
    McpTool(
      name: 'estado_campana',
      title: 'Cambiar el estado de una campaña',
      description:
          'Pone una campaña que dirige la cuenta en curso, en pausa o '
          'terminada. Se puede volver atrás cambiándolo otra vez.',
      properties: {
        'campanaId': campanaId,
        'estado': str('Estado nuevo.', _campaignStates.keys),
      },
      required: ['campanaId', 'estado'],
      scope: McpScope.escritura,
      run: (who, args) async {
        final campaign = await ownCampaign(who.userId, args.str('campanaId'));
        final state =
            _campaignStates[args.oneOf('estado', _campaignStates.keys)]!;
        await campaigns.upsert(who.userId, campaign.copyWith(state: state));
        return McpResult({
          'estado': args.str('estado'),
        }, '«${campaign.name}»: ${state.label}.');
      },
    ),
    McpTool(
      name: 'estado_capitulo',
      title: 'Cambiar el estado de un capítulo',
      description:
          'Planifica, empieza o cierra un capítulo de una campaña que dirige '
          'la cuenta. Puede haber un solo capítulo en marcha. Cerrarlo '
          '(completado) no se deshace y les manda a los jugadores el aviso '
          'con lo que el capítulo otorga (nivel, oro, objetos, todo como '
          'texto, sin reparto por personaje; el reparto fino se hace '
          'cerrando desde la app). Antes de cerrar, confirmalo con el DM.',
      properties: {
        'campanaId': campanaId,
        'capituloId': capituloId,
        'estado': str('Estado nuevo.', _chapterStates.keys),
      },
      required: ['campanaId', 'capituloId', 'estado'],
      scope: McpScope.escritura,
      destructive: true,
      run: (who, args) async {
        final (campaignId, chapterId) = await ownChapter(who.userId, args);
        final state =
            _chapterStates[args.oneOf('estado', _chapterStates.keys)]!;
        return transactions.run((r) async {
          final campaign = (await r.campaigns.find(who.userId, campaignId))!;
          final chapter = (await r.chapters.find(
            who.userId,
            campaignId,
            chapterId,
          ))!;
          if (chapter.state == ChapterState.completed) {
            throw const McpToolError(
              'El capítulo ya está cerrado; un cierre no se deshace.',
            );
          }
          if (state == ChapterState.completed) {
            await _completeChapter(
              r,
              who.userId,
              campaign,
              chapter,
              await r.campaigns.listMembers(who.userId, campaignId),
              grantsLevel: chapter.grantsLevel,
              grantsGold: chapter.grantsGold,
            );
          } else {
            if (state == ChapterState.active) {
              final running = (await r.chapters.listFor(who.userId, campaignId))
                  .where(
                    (c) => c.state == ChapterState.active && c.id != chapterId,
                  );
              if (running.isNotEmpty) {
                throw McpToolError(
                  'Ya hay un capítulo en marcha: «${running.first.name}». '
                  'Cerralo antes de empezar otro.',
                );
              }
            }
            await r.chapters.upsert(
              who.userId,
              campaignId,
              chapter.copyWith(state: state),
            );
          }
          return McpResult({
            'estado': args.str('estado'),
          }, '«${chapter.name}»: ${state.label}.');
        });
      },
    ),
    McpTool(
      name: 'estado_pnj',
      title: 'Cambiar el estado de un PNJ',
      description:
          'Marca un PNJ de la biblioteca como vivo, muerto o desconocido en '
          'una campaña que dirige la cuenta. El estado es por campaña: el '
          'mismo PNJ puede estar muerto en una y vivo en otra. Si el PNJ no '
          'estaba en esa campaña, queda sumado a ella.',
      properties: {
        'campanaId': campanaId,
        'pnjId': str('Id del PNJ, de listar_pnj (npc.id).'),
        'estado': str('Estado nuevo.', _npcStates.keys),
      },
      required: ['campanaId', 'pnjId', 'estado'],
      scope: McpScope.escritura,
      run: (who, args) async {
        final state = _npcStates[args.oneOf('estado', _npcStates.keys)]!;
        final result = await npcs.link(
          who.userId,
          requireSafePathSegment(args.str('campanaId')),
          requireSafePathSegment(args.str('pnjId')),
          status: state,
        );
        if (result == null) {
          throw const McpToolError('PNJ o campaña no encontrados.');
        }
        return McpResult({'estado': args.str('estado')}, state.label);
      },
    ),
    McpTool(
      name: 'editar_campana',
      title: 'Editar campaña',
      description:
          'Cambia el nombre o la premisa de una campaña que dirige la cuenta. '
          'Solo se tocan los campos que se pasan. El estado va por '
          'estado_campana.',
      properties: {
        'campanaId': campanaId,
        'nombre': str('Nombre nuevo.'),
        'premisa': str('Premisa nueva; vacía la borra.'),
      },
      required: ['campanaId'],
      scope: McpScope.escritura,
      run: (who, args) async {
        final campaign = await ownCampaign(who.userId, args.str('campanaId'));
        final name = args.optStr('nombre')?.trim();
        if (name != null && name.isEmpty) {
          throw const McpToolError('El nombre no puede quedar vacío.');
        }
        final edited = campaign.copyWith(
          name: name,
          premise: args.optStr('premisa')?.trim(),
        );
        await campaigns.upsert(who.userId, edited);
        return McpResult({'id': edited.id}, '«${edited.name}» guardada.');
      },
    ),
    McpTool(
      name: 'editar_capitulo',
      title: 'Editar capítulo',
      description:
          'Cambia un capítulo de una campaña que dirige la cuenta: nombre, '
          'objetivo (privado del DM) y lo que otorga al cerrarse a cada '
          'personaje (subir de nivel, oro ya repartido por personaje, objetos '
          'por nombre libre). Solo se tocan los campos que se pasan. Un '
          'capítulo cerrado no se edita. El estado va por estado_capitulo.',
      properties: {
        'campanaId': campanaId,
        'capituloId': capituloId,
        'nombre': str('Nombre nuevo.'),
        'objetivo': str('Objetivo nuevo; vacío lo borra.'),
        'otorgaNivel': {
          'type': 'boolean',
          'description': 'true: al cerrarlo, los personajes suben de nivel.',
        },
        'oro': {
          'type': 'integer',
          'minimum': 0,
          'description': 'Piezas de oro para cada personaje.',
        },
        'objetos': {
          'type': 'array',
          'items': {'type': 'string'},
          'description':
              'Los objetos que se llevan, por nombre libre. Reemplaza la '
              'lista; los objetos del catálogo se eligen en la app.',
        },
      },
      required: ['campanaId', 'capituloId'],
      scope: McpScope.escritura,
      run: (who, args) async {
        final (campaignId, chapterId) = await ownChapter(who.userId, args);
        final chapter = (await chapters.find(
          who.userId,
          campaignId,
          chapterId,
        ))!;
        if (chapter.state == ChapterState.completed) {
          throw const McpToolError('Un capítulo cerrado no se edita.');
        }
        final name = args.optStr('nombre')?.trim();
        if (name != null && name.isEmpty) {
          throw const McpToolError('El nombre no puede quedar vacío.');
        }
        final edited = chapter.copyWith(
          name: name,
          summary: args.optStr('objetivo')?.trim(),
          grantsLevel: args.has('otorgaNivel')
              ? args.boolean('otorgaNivel')
              : null,
          grantsGold: args.has('oro') ? args.integer('oro') : null,
          grantsItems: args
              .optStrList('objetos')
              ?.map((o) => o.trim())
              .where((o) => o.isNotEmpty)
              .toList(),
        );
        await chapters.upsert(who.userId, campaignId, edited);
        return McpResult({'id': edited.id}, '«${edited.name}» guardado.');
      },
    ),
    McpTool(
      name: 'crear_nota',
      title: 'Crear nota',
      description:
          'Agrega una nota al Registro de una campaña que dirige la cuenta, '
          'dentro de uno de sus capítulos (ver_campana los lista). Privada '
          'por defecto; con compartida=true la ven los jugadores, solo si el '
          'capítulo está en curso o cerrado. Compartí solo si el DM lo '
          'pidió.',
      properties: {
        'campanaId': campanaId,
        'capituloId': str('Id del capítulo.'),
        'titulo': str('Título.'),
        'texto': str('Texto de la nota.'),
        'compartida': {
          'type': 'boolean',
          'description': 'true la muestra a los jugadores. Por defecto, no.',
        },
      },
      required: ['campanaId', 'capituloId', 'titulo'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final campaign = await ownCampaign(who.userId, args.str('campanaId'));
        final note = await _validateNote(
          Note(
            id: 'note-${DateTime.now().microsecondsSinceEpoch}',
            chapterId: args.str('capituloId'),
            title: args.str('titulo'),
            body: args.optStr('texto') ?? '',
            shared: args.has('compartida') && args.boolean('compartida'),
            updatedAt: DateTime.now().toUtc(),
          ),
          chapters,
          who.userId,
          campaign.id,
        );
        final stored = await notes.create(
          who.userId,
          campaign.id,
          await _stampedNote(note, scripts, who.userId, campaign.id),
        );
        return McpResult({'id': stored.id}, 'Nota «${stored.title}» creada.');
      },
    ),
    McpTool(
      name: 'crear_pnj',
      title: 'Crear PNJ',
      description:
          'Crea un PNJ en la biblioteca del DM. tipo «sin» es narrativo, sin '
          'estadísticas. «bloque» lleva un bloque de criatura propio: copia '
          'el de criaturaBase (id de buscar_catalogo, tipo criaturas), o el '
          'bloque entero que se pase en «bloque» (misma forma que una '
          'criatura del catálogo), o uno vacío. «ficha» lleva una ficha de '
          'personaje de nivel 1 armada con el creador de la app: armá las '
          'acciones con opciones_ficha hasta que no quede nada pendiente y '
          'pasalas acá; el nivel se sube después en la app. Con campanaId lo '
          'suma también a esa campaña, vivo. Devuelve el id, que sirve para '
          'vincularlo a un hito del guion.',
      properties: {
        'nombre': str('Nombre.'),
        'tipo': str(
          'Qué estadísticas lleva. Por defecto, sin.',
          _npcKinds.keys,
        ),
        'criaturaBase': str('Con tipo bloque: id de la criatura a copiar.'),
        'bloque': {
          'type': 'object',
          'description':
              'Con tipo bloque: el bloque entero, con la forma de una '
              'criatura del catálogo. Pisa a criaturaBase.',
        },
        'acciones': fichaAcciones,
        ...npcProps,
        'campanaId': campanaId,
      },
      required: ['nombre'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final name = args.str('nombre').trim();
        if (name.isEmpty) throw const McpToolError('Falta el nombre.');
        final kind = args.has('tipo')
            ? _npcKinds[args.oneOf('tipo', _npcKinds.keys)]!
            : NpcSheetKind.none;
        final campaignId = args.optStr('campanaId');
        // Se comprueba antes de crear: un PNJ no tiene que quedar suelto en
        // la biblioteca porque la campaña era ajena.
        if (campaignId != null) await ownCampaign(who.userId, campaignId);

        Creature? base;
        Character? sheet;
        if (kind == NpcSheetKind.block) {
          final baseId = args.optStr('criaturaBase');
          if (baseId != null) {
            base = (await contentFor(who.userId)).creature(baseId);
            if (base == null) {
              throw McpToolError('No existe la criatura «$baseId».');
            }
          }
        }
        if (kind == NpcSheetKind.character) {
          final draft = await creationDraft(who.userId, args.raw['acciones']);
          if (draft.pending.isNotEmpty) {
            throw McpToolError(
              'La ficha no está completa. Falta: '
              '${draft.pending.map((p) => p.kind.name).join(', ')}. '
              'Mirá las opciones con opciones_ficha.',
            );
          }
          sheet = draft.confirm(unnamed: name);
        }
        var npc = Npc.draft(name: name, kind: kind, base: base);
        if (kind == NpcSheetKind.block && args.has('bloque')) {
          final Creature block;
          try {
            block = Creature.fromJson(args.obj('bloque'));
          } catch (e) {
            throw McpToolError('El bloque no se puede leer: $e');
          }
          npc = Npc.fromJson(npc.toJson()..['block'] = block.toJson());
        }
        final json = npc.toJson()
          ..['appearance'] = args.optStr('apariencia') ?? ''
          ..['speech'] = args.optStr('formaDeHablar') ?? ''
          ..['background'] = args.optStr('trasfondo') ?? ''
          ..['tags'] = args.optStrList('etiquetas') ?? const <String>[];
        final stored = await _insertNpc(
          transactions,
          who.userId,
          Npc.fromJson(json),
          sheet,
        );
        if (campaignId != null) {
          await npcs.link(who.userId, campaignId, stored.npc.id);
        }
        return McpResult({'id': stored.npc.id}, '${stored.npc.name} creado.');
      },
    ),
    McpTool(
      name: 'opciones_ficha',
      title: 'Opciones de la ficha',
      description:
          'El creador de personajes de la app, sin guardar nada: aplica las '
          'acciones en orden y devuelve lo que falta (pending) y las opciones '
          'de cada paso (especies, clases, trasfondos, habilidades, conjuros, '
          'equipo), más el borrador. Llamalo de nuevo sumando acciones hasta '
          'que pending esté vacío, y pasá esas mismas acciones a crear_pnj '
          'con tipo ficha. Los ids de especie, clase y trasfondo salen de '
          'buscar_catalogo.',
      properties: {'acciones': fichaAcciones},
      required: ['acciones'],
      scope: McpScope.lectura,
      run: (who, args) async {
        final draft = await creationDraft(who.userId, args.raw['acciones']);
        final view = draft.viewJson()..remove('character');
        final pending = view['pending'] as List;
        return McpResult(
          view,
          pending.isEmpty
              ? 'Ficha completa: lista para crear_pnj.'
              : 'Falta: ${pending.map((p) => p['kind']).join(', ')}.',
        );
      },
    ),
    McpTool(
      name: 'actualizar_pnj',
      title: 'Actualizar PNJ',
      description:
          'Cambia el nombre o los datos narrativos de un PNJ de la '
          'biblioteca. Solo se tocan los campos que se pasan; un texto vacío '
          'lo borra, y etiquetas reemplaza la lista entera. No cambia sus '
          'estadísticas ni su estado en una campaña.',
      properties: {
        'pnjId': str('Id del PNJ, de listar_pnj.'),
        'nombre': str('Nombre.'),
        ...npcProps,
      },
      required: ['pnjId'],
      scope: McpScope.escritura,
      run: (who, args) async {
        final id = requireSafePathSegment(args.str('pnjId'));
        final current = await npcs.find(who.userId, id);
        if (current == null) throw const McpToolError('PNJ no encontrado.');
        final doc = current.npc.toJson();
        if (args.has('nombre')) doc['name'] = args.str('nombre');
        for (final e in npcTexts.entries) {
          if (args.has(e.key)) doc[e.value] = args.optStr(e.key) ?? '';
        }
        if (args.has('etiquetas')) doc['tags'] = args.optStrList('etiquetas');
        final npc = await _updateNpc(npcs, who.userId, Npc.fromJson(doc));
        if (npc == null) throw const McpToolError('PNJ no encontrado.');
        return McpResult({'id': npc.id}, '${npc.name} actualizado.');
      },
    ),
    McpTool(
      name: 'crear_homebrew',
      title: 'Crear homebrew',
      description:
          'Crea una entrada homebrew de la cuenta (arma, armadura, objeto, '
          'dote, especie, trasfondo, conjuro o criatura). El documento sigue '
          'el mismo esquema que el catálogo, con "source": "homebrew" y un id '
          'que no esté en uso; los efectos se validan con el motor antes de '
          'guardar y un error dice qué falta. Antes, mirá una entrada '
          'parecida con buscar_catalogo (con id) y copiá su forma. No pisa '
          'una entrada existente.',
      properties: {
        'categoria': str('Categoría.', homebrewCategories),
        'documento': {
          'type': 'object',
          'description': 'La entrada, con id propio y "source": "homebrew".',
        },
      },
      required: ['categoria', 'documento'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final category = args.oneOf('categoria', homebrewCategories);
        final doc = validateHomebrewDocument(category, args.obj('documento'));
        final id = doc['id'] as String;
        final own = await homebrew.listForUser(who.userId);
        if ((own[category] ?? const []).any((d) => d['id'] == id)) {
          throw McpToolError('Ya hay una entrada «$id» en $category.');
        }
        await homebrew.upsert(who.userId, category, id, doc);
        return McpResult({'id': id}, '${doc['name'] ?? id} creado.');
      },
    ),
    McpTool(
      name: 'listar_guiones',
      title: 'Listar guiones',
      description:
          'La Biblioteca de guiones del DM: cada uno con su cantidad de hitos '
          'y cuántas campañas lo usan. Un guion es privado del DM; ningún '
          'jugador lo ve.',
      properties: {'cursor': mcpCursorProperty},
      scope: McpScope.lectura,
      run: (who, args) async {
        final all = await scripts.listForDm(who.userId);
        final items = [
          for (final s in all)
            {
              'id': s.script.id,
              'nombre': s.script.name,
              'hitos': s.script.milestones.length,
              'campanasQueLoUsan': s.campaigns,
            },
        ];
        return McpResult(mcpPage(items, args), '${all.length} guiones.');
      },
    ),
    McpTool(
      name: 'ver_guion',
      title: 'Ver guion',
      description:
          'Un guion completo. Con guionId, el documento de la Biblioteca. Con '
          'campanaId y capituloId, el guion de ese capítulo con su progreso y '
          'la «vista»: el estado de cada hito (reached, current, pending, '
          'notTaken), el hito actual (currentId), la bifurcación que espera '
          'elección (awaitingFork) y si terminó. Leelo antes de editar o '
          'avanzar: los ids de pasos, hitos y notas salen de acá.',
      properties: {
        'guionId': guionId,
        'campanaId': campanaId,
        'capituloId': capituloId,
      },
      scope: McpScope.lectura,
      run: (who, args) async {
        if (args.has('guionId') == args.has('campanaId')) {
          throw const McpToolError(
            'Pasá guionId, o campanaId con capituloId; no las dos cosas.',
          );
        }
        if (args.has('guionId')) {
          final stored = await scripts.find(
            who.userId,
            requireSafePathSegment(args.str('guionId')),
          );
          if (stored == null) throw const McpToolError('Guion no encontrado.');
          return McpResult({
            'guion': stored.script.toJson(),
            'campanasQueLoUsan': stored.campaigns,
          }, stored.script.name);
        }
        final (campaignId, chapterId) = await ownChapter(who.userId, args);
        return chapterScriptResult(who.userId, campaignId, chapterId);
      },
    ),
    McpTool(
      name: 'crear_guion',
      title: 'Crear guion',
      description:
          'Crea un guion en la Biblioteca del DM, opcionalmente con sus pasos '
          'ya escritos en «acciones» (las mismas de editar_guion). Si alguna '
          'acción falla no se crea nada. Para usarlo en un capítulo, después '
          'asignar_guion.',
      properties: {'nombre': str('Nombre del guion.'), 'acciones': acciones},
      required: ['nombre'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final script = applyEdits(
          Script.draft(
            id: 'guion-${DateTime.now().microsecondsSinceEpoch}',
            name: args.str('nombre'),
          ),
          args.raw['acciones'] ?? const [],
        );
        final stored = await scripts.create(who.userId, script);
        return McpResult(
          {'guion': stored.toJson()},
          'Guion «${stored.name}» creado con ${stored.milestones.length} hitos.',
        );
      },
    ),
    McpTool(
      name: 'editar_guion',
      title: 'Editar guion',
      description:
          'Aplica una lista de acciones a un guion de la Biblioteca, en orden. '
          'Todas o ninguna: si una falla, el guion queda como estaba y el '
          'error dice cuál. El guion se comparte entre las campañas que lo '
          'usan (ver campanasQueLoUsan): editarlo cambia todas. Devuelve el '
          'guion resultante.',
      properties: {'guionId': guionId, 'acciones': acciones},
      required: ['guionId', 'acciones'],
      scope: McpScope.escritura,
      destructive: true,
      run: (who, args) async {
        final current = await ownScript(who.userId, args.str('guionId'));
        final edited = applyEdits(current, args.raw['acciones']);
        if (!await scripts.save(who.userId, edited)) {
          throw const McpToolError('Guion no encontrado.');
        }
        return McpResult({
          'guion': edited.toJson(),
        }, 'Guion «${edited.name}» guardado.');
      },
    ),
    McpTool(
      name: 'asignar_guion',
      title: 'Asignar guion',
      description:
          'Pone un guion de la Biblioteca en un capítulo de una campaña que '
          'dirige la cuenta, o se lo saca si no se pasa guionId. Asignar '
          'siempre empieza el progreso de cero, también con el mismo guion; '
          'sacarlo no borra el guion de la Biblioteca.',
      properties: {
        'campanaId': campanaId,
        'capituloId': capituloId,
        'guionId': str(
          'El guion a poner. Sin él, el capítulo queda sin guion.',
        ),
      },
      required: ['campanaId', 'capituloId'],
      scope: McpScope.escritura,
      destructive: true,
      run: (who, args) async {
        final (campaignId, chapterId) = await ownChapter(who.userId, args);
        if (!args.has('guionId')) {
          await scripts.detach(who.userId, campaignId, chapterId);
          return McpResult({'guion': null}, 'El capítulo quedó sin guion.');
        }
        final script = await ownScript(who.userId, args.str('guionId'));
        await scripts.attach(who.userId, campaignId, chapterId, script.id);
        return chapterScriptResult(who.userId, campaignId, chapterId);
      },
    ),
    McpTool(
      name: 'avanzar_guion',
      title: 'Avanzar guion',
      description:
          'Lo que hace el DM con el guion mientras juega, en un capítulo. '
          '«alcanzar» marca el hito actual (hitoId = vista.currentId) como '
          'alcanzado; si el paso siguiente es una bifurcación, caminoId elige '
          'el camino. Con una bifurcación esperando y sin hito actual, va solo '
          'caminoId. «volver» hace actual un hito ya alcanzado o un camino no '
          'tomado (hitoId). «compartir» publica una nota del guion (notaId) '
          'en el Registro, visible para los jugadores; solo las de tipo '
          'readAloud, lore o secret. Devuelve el guion con la vista nueva.',
      properties: {
        'campanaId': campanaId,
        'capituloId': capituloId,
        'accion': str('Qué hacer.', ['alcanzar', 'volver', 'compartir']),
        'hitoId': str('Para alcanzar y volver.'),
        'caminoId': str('Para alcanzar cuando toca elegir camino.'),
        'notaId': str('Para compartir.'),
      },
      required: ['campanaId', 'capituloId', 'accion'],
      scope: McpScope.escritura,
      idempotent: false,
      run: (who, args) async {
        final action = args.oneOf('accion', [
          'alcanzar',
          'volver',
          'compartir',
        ]);
        final (campaignId, chapterId) = await ownChapter(who.userId, args);
        final current = await scripts.forChapter(
          who.userId,
          campaignId,
          chapterId,
        );
        if (current == null) {
          throw const McpToolError('El capítulo no tiene guion.');
        }
        final script = current.script;
        final progress = ScriptProgressOps.apply(
          script,
          current.progress,
          switch (action) {
            'alcanzar' => {
              'type': 'reach',
              'milestone': args.optStr('hitoId'),
              'path': args.optStr('caminoId'),
            },
            'volver' => {'type': 'goBack', 'milestone': args.str('hitoId')},
            _ => {'type': 'markShared', 'note': args.str('notaId')},
          },
        );
        if (action == 'compartir') {
          // Como `sharedNote` de la web: la nota del Registro toma el título
          // del hito si la del guion no tiene («Leer en voz alta»). Va
          // después de validar que se puede compartir, para no dejar una
          // nota publicada por una acción rechazada.
          final id = args.str('notaId');
          final milestone = script.milestones.firstWhere(
            (m) => m.notes.any((n) => n.id == id),
          );
          final note = milestone.notes.firstWhere((n) => n.id == id);
          await notes.create(
            who.userId,
            campaignId,
            await _stampedNote(
              await _validateNote(
                Note(
                  id: 'note-${DateTime.now().microsecondsSinceEpoch}',
                  chapterId: chapterId,
                  title: note.title.isEmpty ? milestone.title : note.title,
                  body: note.body,
                  shared: true,
                ),
                chapters,
                who.userId,
                campaignId,
              ),
              scripts,
              who.userId,
              campaignId,
            ),
          );
        }
        await scripts.saveProgress(who.userId, campaignId, chapterId, progress);
        return chapterScriptResult(who.userId, campaignId, chapterId);
      },
    ),
  ];
}

/// Cómo se escriben las acciones del combate (`EncounterActions`), con lo
/// que el conector completa por su cuenta.
const _encounterActionsHelp =
    'Acciones, cada una un objeto con "type". combatantId es el "id" de '
    'cada combatiente en el encuentro devuelto. side: ally, enemy o neutral.\n'
    '- {"type":"addPlayer","memberId","initiative"?}: memberId de '
    'ver_campana; una vez por jugador.\n'
    '- {"type":"addMonsters","creatureId","count","rollHp"?,"side"?}: '
    'creatureId de buscar_catalogo (o de un vínculo de combate del guion); '
    'sin side son enemigos.\n'
    '- {"type":"addNpc","npcId","side","initiative"?,"revive"?}: npcId de '
    'listar_pnj; si no estaba en la campaña se suma. side es obligatorio '
    'salvo para un PNJ sin estadísticas. revive=true lo trae vivo y entero.\n'
    '- {"type":"start","initiatives":{combatantId: número}}: tira iniciativa '
    'y arranca la ronda 1. La de cada jugador es obligatoria (la tira él); '
    'monstruos y PNJ sin número tiran solos.\n'
    '- {"type":"next"}: pasa el turno; los caídos se saltean.\n'
    '- {"type":"adjustHp","combatantId","delta"}: negativo es daño (gasta '
    'primero los temporales), positivo cura. Solo monstruos y PNJ.\n'
    '- {"type":"setTempHp","combatantId","value"}  - {"type":"setAcBonus",'
    '"combatantId","value"}\n'
    '- {"type":"setTags","combatantId","tags":[...]}: lista completa de '
    'notas libres (Envenenado, concentrando en Bendición…).\n'
    '- {"type":"setAdvantage","combatantId","advantage"}: advantage, '
    'disadvantage o null.\n'
    '- {"type":"setLegendary","combatantId","actions"?,"resistances"?}: '
    'gastadas.\n'
    '- {"type":"setInitiative","combatantId","initiative"}  - {"type":'
    '"setSide","combatantId","side"}  - {"type":"remove","combatantId"}\n'
    '- {"type":"setScenario","scenarioId"}: escenario de la campaña, o null.';

/// Cómo se escriben las acciones de `ScriptEdits`. Es lo que el modelo lee
/// para armar un guion: tiene que alcanzar sin ver el código.
const _scriptActionsHelp =
    'Acciones de edición, cada una un objeto con "type". Todos los ids los '
    'elegís vos (cortos, sin espacios ni barras) y tienen que ser únicos en '
    'todo el guion: pasos, hitos, notas y vínculos comparten el espacio. '
    'Un guion es una línea de pasos; cada paso es un hito o una bifurcación '
    'de 2 a 4 caminos, y cada camino es un hito.\n'
    '- {"type":"setName","name"}\n'
    '- {"type":"addMilestone","id","title","after"?}: after = id del paso al '
    'que sigue; sin él va al final.\n'
    '- {"type":"addFork","id","paths":[id1,id2],"after"?}: nace con dos '
    'caminos vacíos; completalos con setMilestone.\n'
    '- {"type":"addPath","fork","id"}  - {"type":"removePath","fork","path"}\n'
    '- {"type":"removeStep","step"}  - {"type":"moveStep","step","to"}: to = '
    'índice destino.\n'
    '- {"type":"setMilestone","milestone","title"?,"description"?,'
    '"condition"?,"endsHere"?}: condition («Si aceptan») y endsHere («Termina '
    'acá») son para caminos de una bifurcación.\n'
    '- {"type":"saveNote","milestone","note":{"id","kind","title","body",'
    '"check"?}}: agrega o reemplaza por id. kind: readAloud (texto para leer '
    'en voz alta, sin título), lore, secret, check (tirada), reaction (cómo '
    'reacciona alguien), idea. check = {"ability": STR|DEX|CON|INT|WIS|CHA, '
    '"skill"?: id en inglés (perception, stealth, insight…), "dc": 1-30}.\n'
    '- {"type":"removeNote","milestone","note"}  - {"type":"moveNote",'
    '"milestone","note","to"}\n'
    '- {"type":"saveLink","milestone","link"}: link es uno de '
    '{"type":"npc","id","npcId","name"} (npcId de listar_pnj), '
    '{"type":"encounter","id","name","creatures":[{"creatureId","name",'
    '"count"}]} (creatureId de buscar_catalogo), {"type":"item","id",'
    '"item":{"category": weapons|armor|items,"itemId","name","quantity"}}, '
    '{"type":"scenario","id","scenarioId","name"} o {"type":"music","id",'
    '"sceneId","name"}.\n'
    '- {"type":"removeLink","milestone","link"}';

// Los estados en español para el asistente, y su valor en el modelo.
const _campaignStates = {
  'en_curso': CampaignState.active,
  'en_pausa': CampaignState.paused,
  'terminada': CampaignState.finished,
};
const _chapterStates = {
  'planificado': ChapterState.planned,
  'en_marcha': ChapterState.active,
  'completado': ChapterState.completed,
};
const _npcStates = {
  'vivo': NpcStatus.alive,
  'muerto': NpcStatus.dead,
  'desconocido': NpcStatus.unknown,
};
const _npcKinds = {
  'sin': NpcSheetKind.none,
  'bloque': NpcSheetKind.block,
  'ficha': NpcSheetKind.character,
};

/// Las acciones de `CreationDraft.apply` que el conector deja pasar.
const _creationActions = [
  'selectRace',
  'selectLineage',
  'setSpeciesAbility',
  'setSize',
  'selectClass',
  'selectBackground',
  'setOriginFeatAbility',
  'setSpreadMode',
  'setSpread',
  'applyScoreMethod',
  'applySuggestedScores',
  'assignScore',
  'setManualScore',
  'toggle',
  'toggleRaceFeat',
  'setClassEquipment',
  'setBackgroundEquipment',
  'setEquipmentChoice',
  'setName',
  'setAlignment',
  'setTrait',
];

const _creationActionsHelp = '''
Acciones del creador de personajes, en orden (cada una un objeto con "type"). Las características se nombran strength, dexterity, constitution, intelligence, wisdom, charisma.
- {"type":"selectRace","id"} · {"type":"selectLineage","id"} · {"type":"setSize","id"} · {"type":"setSpeciesAbility","ability"}
- {"type":"selectClass","id"} · {"type":"selectBackground","id"} · {"type":"setOriginFeatAbility","ability"}
- {"type":"setSpreadMode","mode":"twoOne"|"oneOneOne"} · {"type":"setSpread","plusTwo","plusOne"} (aumentos del trasfondo)
- Puntuaciones: {"type":"applyScoreMethod","method":"standardArray"|"pointBuy"|"manual"}, después {"type":"applySuggestedScores"} (el reparto que sugiere la clase) o {"type":"assignScore","ability","value"} con los valores del arreglo; con manual, {"type":"setManualScore","ability","value"}.
- Elecciones con tope: {"type":"toggle","pick","id","group"?} con pick classSkill, speciesSkill, weaponMastery, feature (con group), proficiency, language, featureLanguage, featureSpell, cantrip o spell. {"type":"toggleRaceFeat","id"}.
- Equipo: {"type":"setClassEquipment","id"} · {"type":"setBackgroundEquipment","id"} · {"type":"setEquipmentChoice","key","id"}
- {"type":"setName","name"} · {"type":"setAlignment","alignment"} · {"type":"setTrait","text"}
opciones_ficha devuelve pending (qué falta) y las opciones con sus ids.''';
