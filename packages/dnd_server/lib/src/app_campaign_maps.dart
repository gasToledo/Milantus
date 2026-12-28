part of 'app.dart';

/// Los mapas de la campaña: el DM los ve y los escribe enteros; el jugador solo
/// lee el que el DM marcó visible, y podado por `CampaignMap.playerView()`.
void _mountCampaignMapRoutes(
  Router router,
  Handler Function(Handler) authenticated,
  CampaignMapRepository maps,
  CampaignRepository campaigns,
  NpcRepository npcs,
  ScenarioRepository scenarios,
  PortraitBlobStore portraits,
) {
  const dm = '/api/campaigns/<id>/maps';
  const one = '$dm/<mapId>';
  const player = '/api/characters/<id>/campaigns/<memberId>/map';
  final maxImageBytes = portraits.maxBytes;

  // El punto que el DM acaba de señalar, por id de mapa.
  // ponytail: en memoria, se pierde al reiniciar y no se comparte entre
  // réplicas; pasar a una columna de campaign_maps si alguna vez hay más de una
  // instancia.
  final pings = <String, ({double x, double y, int id, DateTime at})>{};
  var lastPing = 0;

  /// La respuesta del DM. Las fichas de quien ya no está en la mesa se sacan al
  /// leer: validarlas al guardar no alcanza, porque se puede ir después.
  Future<Response> dmView(
    String dmUserId,
    String campaignId,
    StoredCampaignMap stored,
  ) async {
    final members = await campaigns.listMembers(dmUserId, campaignId);
    final cast = await npcs.listForCampaign(dmUserId, campaignId);
    return _jsonOk({
      'id': stored.id,
      'name': stored.name,
      'map': _withTokensOf(stored.map, {
        for (final member in members) member.memberId,
        for (final entry in cast) entry.npc.id,
      }).toJson(),
      'version': stored.version,
      'imageVersion': stored.imageVersion,
    });
  }

  /// Las rutas de un mapa. Un id que no es un UUID no puede ser de ninguno.
  Handler forMap(
    Future<Response> Function(Request, String campaignId, String mapId) handle,
  ) => authenticated((request) async {
    final campaignId = _mapCampaignId(request);
    final mapId = request.params['mapId']!;
    return isUuid(mapId)
        ? handle(request, campaignId, mapId)
        : _notFound('map_not_found');
  });

  /// Para las rutas cuyo cuerpo trae la imagen entera.
  Future<Map<String, dynamic>> imageBody(Request request) => _readJsonBody(
    request,
    maxBytes: _base64JsonLimit(maxImageBytes) + _defaultJsonBodyBytes,
  );

  Future<PlayerCampaignMap?> findForPlayer(Request request) async {
    final memberId = _mapMemberId(request);
    return memberId == null
        ? null
        : maps.findForPlayer(
            ownerUserId: request.userId,
            characterId: _mapCharacterId(request),
            memberId: memberId,
          );
  }

  /// El que se señaló hace poco en [mapId]; el vencido se borra al leerlo.
  /// Con la ficha consultando cada 5 s, 8 alcanzan para que toda pestaña
  /// abierta lo vea una vez.
  ({double x, double y, int id, DateTime at})? pingOf(String mapId) {
    final ping = pings[mapId];
    if (ping == null) return null;
    if (DateTime.now().difference(ping.at) < const Duration(seconds: 8)) {
      return ping;
    }
    pings.remove(mapId);
    return null;
  }

  /// Los que pueden tener ficha en el mapa: los personajes y los PNJ de la
  /// campaña.
  ///
  /// El `dmUserId` y la campaña no son de quien pide: salen de la fila que
  /// `findForPlayer` ya autorizó, nunca de la petición. El PNJ va **sin
  /// nombre**: el grupo puede no conocerlo, como en las batallas que ve el
  /// jugador. Vacío y no `null`, por las pestañas abiertas con un cliente
  /// anterior.
  Future<List<CampaignMapMember>> peopleOf(PlayerCampaignMap found) async => [
    ...found.members,
    for (final CampaignNpc(:npc, :sheet) in await npcs.listForCampaign(
      found.dmUserId,
      found.campaignId,
    ))
      _mapNpc(found.dmUserId, npc, sheet),
  ];

  /// Lo que este jugador ve del mapa: fichas de quienes siguen en la mesa y
  /// podado por la niebla. El id de la ruta es el que `findForPlayer` ya
  /// autorizó: es la ficha que quien pide ve aunque esté tapada.
  Map<String, dynamic> playerViewOf(
    Request request,
    PlayerCampaignMap found,
    List<CampaignMapMember> people,
  ) => _withTokensOf(found.stored.map, {
    for (final person in people) person.memberId,
  }).playerView(self: _mapMemberId(request));

  router
    ..get(
      dm,
      authenticated((request) async {
        final campaignId = _mapCampaignId(request);
        // La lista de una campaña ajena saldría vacía; tiene que ser 404, como
        // todo lo demás que no es suyo.
        if (await campaigns.find(request.userId, campaignId) == null) {
          return _notFound('map_not_found');
        }
        return _jsonOk({
          'maps': [
            for (final map in await maps.list(request.userId, campaignId))
              {
                'id': map.id,
                'name': map.name,
                'shared': map.shared,
                'version': map.version,
                'imageVersion': map.imageVersion,
                // Para la pantalla de la mesa, que consulta esta lista.
                if (pingOf(map.id) case final ping?)
                  'ping': {'x': ping.x, 'y': ping.y, 'id': ping.id},
              },
          ],
        });
      }),
    )
    ..post(
      dm,
      authenticated((request) async {
        final campaignId = _mapCampaignId(request);
        final body = await imageBody(request);
        final name = _mapName(body['name']);
        final (:image, :aspect) = _mapUpload(body, maxImageBytes);
        final stored = await maps.create(
          request.userId,
          campaignId,
          name: name,
          image: image,
          map: CampaignMap.draft(aspect),
        );
        return stored == null
            ? _notFound('map_not_found')
            : dmView(request.userId, campaignId, stored);
      }),
    )
    ..get(
      one,
      forMap((request, campaignId, mapId) async {
        final stored = await maps.find(request.userId, campaignId, mapId);
        return stored == null
            ? _notFound('map_not_found')
            : dmView(request.userId, campaignId, stored);
      }),
    )
    ..put(
      '$one/image',
      forMap((request, campaignId, mapId) async {
        final (:image, :aspect) = _mapUpload(
          await imageBody(request),
          maxImageBytes,
        );
        // ponytail: un guardado de otra pestaña entre esta lectura y la
        // escritura se pierde; si molesta, `saveImage` tiene que pedir la
        // versión esperada como `save`.
        final current = await maps.find(request.userId, campaignId, mapId);
        if (current == null) return _notFound('map_not_found');
        final stored = await maps.saveImage(
          request.userId,
          campaignId,
          mapId,
          image: image,
          map: CampaignMapEdits.apply(current.map, {
            'type': 'imageChanged',
            'aspect': aspect,
          }),
        );
        return stored == null
            ? _notFound('map_not_found')
            : dmView(request.userId, campaignId, stored);
      }),
    )
    ..put(
      '$one/name',
      forMap((request, campaignId, mapId) async {
        final name = _mapName((await _readJsonBody(request))['name']);
        final renamed = await maps.rename(
          request.userId,
          campaignId,
          mapId,
          name,
        );
        return renamed ? Response(204) : _notFound('map_not_found');
      }),
    )
    ..put(
      one,
      forMap((request, campaignId, mapId) async {
        final body = await _readJsonBody(request);
        final document = body['map'];
        final version = body['version'];
        if (document is! Map<String, dynamic>) {
          throw const FormatException('Falta "map".');
        }
        if (version is! int) {
          throw const FormatException('Falta "version" (entero).');
        }
        final map = CampaignMap.fromJson(document);
        final current = await maps.find(request.userId, campaignId, mapId);
        if (current == null) return _notFound('map_not_found');
        // El aspecto solo cambia con la imagen: cambiarlo acá deja la niebla
        // con otra grilla.
        if (map.aspect != current.map.aspect) {
          throw const FormatException(
            'La proporción del mapa solo cambia al cambiar la imagen.',
          );
        }
        final saved = await maps.save(
          request.userId,
          campaignId,
          mapId,
          map,
          expectedVersion: version,
        );
        return saved == null
            ? Response(
                409,
                body: _errorBody(
                  'El mapa cambió desde que lo abriste.',
                  'map_stale',
                ),
                headers: {'content-type': 'application/json'},
              )
            : _jsonOk({'version': saved});
      }),
    )
    ..get(
      '$one/image',
      forMap(
        (request, campaignId, mapId) async =>
            _mapImage(await maps.readImage(request.userId, campaignId, mapId)),
      ),
    )
    ..post(
      '$one/ping',
      forMap((request, campaignId, mapId) async {
        final body = await _readJsonBody(request);
        final x = _mapFraction(body['x']);
        final y = _mapFraction(body['y']);
        if (await maps.find(request.userId, campaignId, mapId) == null) {
          return _notFound('map_not_found');
        }
        // No pasa por el documento ni le sube la versión.
        pings[mapId] = (x: x, y: y, id: ++lastPing, at: DateTime.now());
        return Response(204);
      }),
    )
    ..delete(
      one,
      forMap((request, campaignId, mapId) async {
        final deleted = await maps.delete(request.userId, campaignId, mapId);
        return deleted ? Response(204) : _notFound('map_not_found');
      }),
    )
    ..get(
      player,
      authenticated((request) async {
        final found = await findForPlayer(request);
        if (found == null) return _notFound('map_not_found');
        // Con el id: si el DM cambia el mapa de la mesa por otro con el mismo
        // número de versión, un 304 dejaría al jugador viendo el anterior. Y con
        // el nombre, porque renombrar no sube la versión. En Base64: un
        // encabezado no admite acentos.
        final stored = found.stored;
        final name = base64Url.encode(utf8.encode(stored.name));
        // El ping no sube la versión: va al final del `ETag`, o un 304 se lo
        // comería.
        final ping = pingOf(stored.id);
        final suffix = ping == null ? '' : '-p${ping.id}';
        final etag = '"${stored.id}-${stored.version}-$name$suffix"';
        // `no-cache` y no `no-store`: el navegador guarda la respuesta y la
        // revalida, así consultar cada pocos segundos un mapa quieto cuesta un
        // 304 sin cuerpo.
        final headers = {'etag': etag, 'cache-control': 'private, no-cache'};
        if (request.headers['if-none-match'] == etag) {
          return Response.notModified(headers: headers);
        }
        final people = await peopleOf(found);
        final view = playerViewOf(request, found, people);
        final tokens = view['tokens'] as Map;
        return Response.ok(
          jsonEncode({
            'map': view,
            // El id va en la URL de la imagen: `imageVersion` sola puede
            // repetirse entre dos mapas, y la imagen se guarda como `immutable`.
            'mapId': found.stored.id,
            'name': found.stored.name,
            'imageVersion': found.stored.imageVersion,
            // Campo por campo, y solo quienes se ven en el mapa: si no, el
            // nombre del que está tapado viajaría igual.
            'members': [
              for (final member in people)
                if (tokens.containsKey(member.memberId))
                  {
                    'id': member.memberId,
                    'name': member.name,
                    'classId': member.classId,
                    'portrait': member.portrait?.file,
                    'frame': member.portrait?.frame,
                  },
            ],
            if (ping != null) 'ping': {'x': ping.x, 'y': ping.y, 'id': ping.id},
          }),
          headers: {...headers, 'content-type': 'application/json'},
        );
      }),
    )
    ..get(
      '$player/image',
      authenticated((request) async {
        final memberId = _mapMemberId(request);
        return _mapImage(
          memberId == null
              ? null
              : await maps.readImageForPlayer(
                  ownerUserId: request.userId,
                  characterId: _mapCharacterId(request),
                  memberId: memberId,
                ),
        );
      }),
    )
    ..get(
      '$player/portraits/<otherMemberId>/<fileName>',
      authenticated((request) async {
        final found = await findForPlayer(request);
        if (found == null) return _notFound('portrait_not_found');
        // Solo quien tiene ficha en lo que este jugador ve: el retrato de uno
        // tapado por la niebla no sale.
        final otherId = request.params['otherMemberId'];
        final people = await peopleOf(found);
        final tokens = playerViewOf(request, found, people)['tokens'] as Map;
        final other = people
            .where((m) => m.memberId == otherId && tokens.containsKey(otherId))
            .firstOrNull;
        final file = request.params['fileName'];
        if (other == null || other.portrait?.file != file) {
          return _notFound('portrait_not_found');
        }
        final width = int.tryParse(request.url.queryParameters['w'] ?? '');
        // El `ownerUserId` no es de quien pide: sale de una fila que la consulta
        // del jugador ya autorizó, nunca de la petición.
        final blob = await portraits.read(
          userId: other.ownerUserId,
          portraitKey: '${other.characterId}/$file',
          width: width != null && width > 0 ? width : null,
        );
        return blob == null
            ? _notFound('portrait_not_found')
            : Response.ok(
                blob.bytes,
                headers: {
                  'content-type': blob.contentType,
                  'cache-control': 'private, max-age=31536000, immutable',
                },
              );
      }),
    )
    ..get(
      '$player/places/<placeId>/cover',
      authenticated((request) async {
        final found = await findForPlayer(request);
        if (found == null) return _notFound('map_not_found');
        // El mapa entero y no `playerView()`, que saca el `scenarioId`.
        final map = found.stored.map;
        final scenarioId = map.places
            .where(
              (p) =>
                  p.id == request.params['placeId'] &&
                  map.placeState(p) == PlaceState.visible,
            )
            .firstOrNull
            ?.scenarioId;
        if (scenarioId == null || !isUuid(scenarioId)) {
          return _notFound('map_not_found');
        }
        // El `dmUserId` no es de quien pide: sale de la fila que
        // `findForPlayer` ya autorizó, nunca de la petición. Y el escenario se
        // busca entre los de ese DM, así que un lugar no puede apuntar a los de
        // otra cuenta.
        final scenario = await scenarios.find(found.dmUserId, scenarioId);
        if (scenario == null) return _notFound('map_not_found');
        // Sin `immutable`: el jugador no conoce el escenario ni su versión, así
        // que la URL no cambia cuando cambia la portada.
        final etag = '"${scenario.updatedAt.toIso8601String()}"';
        final headers = {'etag': etag, 'cache-control': 'private, no-cache'};
        if (request.headers['if-none-match'] == etag) {
          return Response.notModified(headers: headers);
        }
        final bytes = await scenarios.readImage(found.dmUserId, scenarioId);
        final type = bytes == null ? null : sniffPortraitImageType(bytes);
        return bytes == null || type == null
            ? _notFound('map_not_found')
            : Response.ok(
                bytes,
                headers: {
                  ...headers,
                  'content-type': type.contentType,
                  'x-content-type-options': 'nosniff',
                },
              );
      }),
    );
}

CampaignMapMember _mapNpc(String dmUserId, Npc npc, Character? sheet) {
  // El de su ficha si la tiene, como en el resto del Modo DM.
  final (paths, frames) = npc.sheetKind == NpcSheetKind.character
      ? (sheet?.portraitPaths, sheet?.portraitFrames)
      : (npc.portraitPaths, npc.portraitFrames);
  final key = paths?.firstOrNull;
  return (
    memberId: npc.id,
    name: '',
    classId: '',
    ownerUserId: dmUserId,
    // La carpeta sale de la clave: al crear un PNJ el servidor le cambia el id
    // a su ficha, y el retrato puede haber quedado bajo el anterior.
    characterId: key?.split('/').first ?? npc.id,
    portrait: campaignMapPortrait(key, frames?[key]),
  );
}

String _mapCampaignId(Request request) =>
    requireSafePathSegment(request.params['id']!, label: 'id de campaña');

/// `null` si no es un UUID: la columna lo es, y pedirle otra cosa es un 500.
String? _mapMemberId(Request request) {
  final id = request.params['memberId']!;
  return isUuid(id) ? id : null;
}

String _mapCharacterId(Request request) =>
    requireSafePathSegment(request.params['id']!, label: 'id de personaje');

String _mapName(Object? raw) {
  final name = raw is String ? raw.trim() : '';
  if (name.isEmpty || name.length > 80) {
    throw const FormatException(
      'El nombre del mapa tiene que tener entre 1 y 80 caracteres.',
    );
  }
  return name;
}

/// Un punto del mapa como fracción, igual que los lugares y las fichas.
double _mapFraction(Object? raw) {
  if (raw is! num || !(raw >= 0 && raw <= 1)) {
    throw const FormatException('El punto tiene que estar entre 0 y 1.');
  }
  return raw.toDouble();
}

({Uint8List image, double aspect}) _mapUpload(
  Map<String, dynamic> body,
  int maxImageBytes,
) {
  final rawImage = body['image'];
  final aspect = body['aspect'];
  if (rawImage is! String) {
    throw const FormatException('La imagen tiene que estar en Base64.');
  }
  if (aspect is! num || !aspect.isFinite || aspect < 0.1 || aspect > 10) {
    throw const FormatException('La proporción de la imagen no vale.');
  }
  final image = _decodeBase64(
    rawImage,
    maxBytes: maxImageBytes,
    label: 'La imagen',
  );
  if (sniffPortraitImageType(image) == null) {
    throw const FormatException(
      'La imagen tiene que ser PNG, JPEG, WebP o GIF.',
    );
  }
  return (image: image, aspect: aspect.toDouble());
}

CampaignMap _withTokensOf(CampaignMap map, Set<String> memberIds) =>
    map.copyWith(
      tokens: {
        for (final token in map.tokens.entries)
          if (memberIds.contains(token.key)) token.key: token.value,
      },
    );

Response _mapImage(Uint8List? bytes) {
  final type = bytes == null ? null : sniffPortraitImageType(bytes);
  return bytes == null || type == null
      ? _notFound('map_not_found')
      : Response.ok(
          bytes,
          headers: {
            'content-type': type.contentType,
            // Se pide con `?v=<imageVersion>`: una imagen nueva es otra URL.
            'cache-control': 'private, max-age=31536000, immutable',
            'x-content-type-options': 'nosniff',
          },
        );
}
