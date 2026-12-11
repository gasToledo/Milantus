part of 'app.dart';

/// El mapa de la campaña: el DM lo ve y lo escribe entero; el jugador solo lo
/// lee, si el DM lo marcó visible, y podado por `CampaignMap.playerView()`.
void _mountCampaignMapRoutes(
  Router router,
  Handler Function(Handler) authenticated,
  CampaignMapRepository maps,
  CampaignRepository campaigns,
  ScenarioRepository scenarios,
  int maxImageBytes,
) {
  const dm = '/api/campaigns/<id>/map';
  const player = '/api/characters/<id>/campaigns/<memberId>/map';

  /// La respuesta del DM. Las fichas de quien ya no está en la mesa se sacan al
  /// leer: validarlas al guardar no alcanza, porque se puede ir después.
  Future<Response> dmView(
    String dmUserId,
    String campaignId,
    StoredCampaignMap stored,
  ) async {
    final members = await campaigns.listMembers(dmUserId, campaignId);
    return _jsonOk({
      'map': _withTokensOf(stored.map, {
        for (final member in members) member.memberId,
      }).toJson(),
      'version': stored.version,
      'imageVersion': stored.imageVersion,
    });
  }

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

  router
    ..get(
      dm,
      authenticated((request) async {
        final campaignId = _mapCampaignId(request);
        final stored = await maps.find(request.userId, campaignId);
        return stored == null
            ? _notFound('map_not_found')
            : dmView(request.userId, campaignId, stored);
      }),
    )
    ..put(
      '$dm/image',
      authenticated((request) async {
        final campaignId = _mapCampaignId(request);
        final body = await _readJsonBody(
          request,
          maxBytes: _base64JsonLimit(maxImageBytes) + _defaultJsonBodyBytes,
        );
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
        // ponytail: un guardado de otra pestaña entre esta lectura y la
        // escritura se pierde; si molesta, `saveImage` tiene que pedir la
        // versión esperada como `save`.
        final current = await maps.find(request.userId, campaignId);
        final stored = await maps.saveImage(
          request.userId,
          campaignId,
          image: image,
          map: current == null
              ? CampaignMap.draft(aspect.toDouble())
              : CampaignMapEdits.apply(current.map, {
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
      dm,
      authenticated((request) async {
        final campaignId = _mapCampaignId(request);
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
        final current = await maps.find(request.userId, campaignId);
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
      '$dm/image',
      authenticated((request) async {
        return _mapImage(
          await maps.readImage(request.userId, _mapCampaignId(request)),
        );
      }),
    )
    ..delete(
      dm,
      authenticated((request) async {
        final deleted = await maps.delete(
          request.userId,
          _mapCampaignId(request),
        );
        return deleted ? Response(204) : _notFound('map_not_found');
      }),
    )
    ..get(
      player,
      authenticated((request) async {
        final found = await findForPlayer(request);
        if (found == null) return _notFound('map_not_found');
        final etag = '"${found.stored.version}"';
        // `no-cache` y no `no-store`: el navegador guarda la respuesta y la
        // revalida, así consultar cada pocos segundos un mapa quieto cuesta un
        // 304 sin cuerpo.
        final headers = {'etag': etag, 'cache-control': 'private, no-cache'};
        if (request.headers['if-none-match'] == etag) {
          return Response.notModified(headers: headers);
        }
        // El id de la ruta es el que `findForPlayer` ya autorizó: es la ficha
        // que quien pide ve aunque esté bajo la niebla.
        final view = _withTokensOf(found.stored.map, {
          for (final member in found.members) member.memberId,
        }).playerView(self: _mapMemberId(request));
        final tokens = view['tokens'] as Map;
        return Response.ok(
          jsonEncode({
            'map': view,
            'imageVersion': found.stored.imageVersion,
            // Campo por campo, y solo quienes se ven en el mapa: si no, el
            // nombre del que está tapado viajaría igual.
            'members': [
              for (final member in found.members)
                if (tokens.containsKey(member.memberId))
                  {
                    'id': member.memberId,
                    'name': member.name,
                    'classId': member.classId,
                  },
            ],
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

String _mapCampaignId(Request request) =>
    requireSafePathSegment(request.params['id']!, label: 'id de campaña');

/// `null` si no es un UUID: la columna lo es, y pedirle otra cosa es un 500.
String? _mapMemberId(Request request) {
  final id = request.params['memberId']!;
  return isUuid(id) ? id : null;
}

String _mapCharacterId(Request request) =>
    requireSafePathSegment(request.params['id']!, label: 'id de personaje');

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
