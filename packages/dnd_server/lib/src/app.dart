import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dnd_engine/backup_export.dart' as exporter;
import 'package:dnd_engine/dnd_engine.dart';
import 'package:dnd_engine/homebrew_references.dart';
import 'package:dnd_engine/npc_bundle_export.dart' as npc_export;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'ai/portrait_generation_service.dart';
import 'auth/auth_middleware.dart';
import 'auth/mcp_token.dart';
import 'auth/oidc_service.dart';
import 'auth/pending_logins.dart';
import 'auth/session_cookie.dart';
import 'auth/session_store.dart';
import 'auth/session_token.dart';
import 'client_errors.dart';
import 'feedback/feedback_mail.dart';
import 'import/backup_bundle.dart';
import 'import/homebrew_content.dart';
import 'import/import_service.dart';
import 'import/npc_bundle.dart';
import 'mcp/mcp_handler.dart';
import 'mcp/remote_image.dart';
import 'portraits/portrait_blob_store.dart';
import 'portraits/portrait_image_type.dart';
import 'repositories/campaign_map_repository.dart';
import 'repositories/campaign_repository.dart';
import 'repositories/chapter_repository.dart';
import 'repositories/character_repository.dart';
import 'repositories/encounter_repository.dart';
import 'repositories/event_repository.dart';
import 'repositories/homebrew_repository.dart';
import 'repositories/id_allocation.dart';
import 'repositories/item_grant_repository.dart';
import 'repositories/level_up_repository.dart';
import 'repositories/mcp_audit_repository.dart';
import 'repositories/note_repository.dart';
import 'repositories/npc_repository.dart';
import 'repositories/renown_grant_repository.dart';
import 'repositories/repository_transaction_runner.dart';
import 'repositories/scenario_repository.dart';
import 'repositories/script_repository.dart';
import 'repositories/settings_repository.dart';
import 'util/safe_path.dart';

part 'app_campaign_maps.dart';
part 'app_images.dart';
part 'app_item_grants.dart';
part 'app_mcp.dart';
part 'app_npcs.dart';
part 'app_renown_grants.dart';
part 'app_scenarios.dart';
part 'app_scripts.dart';
part 'app_transfer.dart';

/// Ejecuta la importación ya decodificada para [userId]. Se recibe como
/// función (no como `Pool` concreto) por la misma razón que [AuthDependencies]:
/// el enrutado se prueba con un doble, sin una base de datos real.
typedef ImportBackupFn =
    Future<ImportResult> Function({
      required String userId,
      required BackupBundle bundle,
    });

typedef ImportHomebrewFn =
    Future<int> Function({
      required String userId,
      required Map<String, List<Map<String, dynamic>>> content,
    });

/// Dependencias de autenticación que el router necesita, ya resueltas contra
/// OIDC y la base de datos. Se reciben como funciones (no como `Pool` u
/// `OidcService` concretos) para que el enrutado se pueda probar con dobles,
/// sin una base de datos ni un proveedor OIDC reales.
class AuthDependencies {
  /// Token de la cookie → id de cuenta dueña de la sesión, o `null` si no
  /// existe o expiró.
  final Future<String?> Function(String token) resolveUserId;

  /// Arranca un login nuevo y devuelve a dónde redirigir al navegador.
  final Uri Function() beginLogin;

  /// Completa el login: intercambia el código, verifica la aserción y
  /// devuelve la identidad OIDC verificada. Lanza si la aserción no es válida
  /// o el `state` no se reconoce.
  final Future<OidcIdentity> Function(Map<String, String> callbackParams)
  completeLogin;

  /// Mapea la identidad OIDC verificada a una cuenta (creándola si hace falta)
  /// y abre una sesión de servidor. Devuelve el token de la cookie.
  final Future<String> Function(OidcIdentity identity) createSessionForIdentity;

  /// Perfil cacheado de la sesión, o `null` si el token no vale. Es lo que
  /// `/api/me` muestra como "la cuenta con la que entraste".
  final Future<SessionProfile?> Function(String token) sessionProfile;

  final Future<void> Function(String token) invalidateSession;

  const AuthDependencies({
    required this.resolveUserId,
    required this.beginLogin,
    required this.completeLogin,
    required this.createSessionForIdentity,
    required this.sessionProfile,
    required this.invalidateSession,
  });
}

/// Arma el handler raíz de la API: enrutado más los middleware de logging y
/// de captura de errores no manejados. Separado de `bin/server.dart` para que
/// las pruebas puedan invocar el handler directamente, sin levantar un socket.
Handler buildHandler({
  required AuthDependencies auth,
  required PortraitBlobStore portraits,
  required PortraitGenerationService generation,
  required ImportBackupFn importBackup,
  required ImportHomebrewFn importHomebrew,
  required CharacterRepository characters,
  required CampaignRepository campaigns,
  required CampaignMapRepository campaignMaps,
  required ChapterRepository chapters,
  required NoteRepository notes,
  required EncounterRepository encounters,
  required EventRepository events,
  required NpcRepository npcs,
  required RepositoryTransactionRunner transactions,
  required HomebrewRepository homebrew,
  required LevelUpRepository levelUps,
  required ItemGrantRepository itemGrants,
  required RenownGrantRepository renownGrants,
  required SettingsRepository settings,
  required ScenarioRepository scenarios,
  required ScriptRepository scripts,

  /// Sirve el cliente web (`buildWebHandler`) para todo lo que el enrutado de
  /// arriba no reconozca. `null` lo deshabilita (pruebas, o correr la API
  /// suelta): las rutas de arriba siguen funcionando igual, simplemente no
  /// hay nada detrás para el resto de las peticiones.
  Handler? webHandler,

  /// Manda las sugerencias y reportes de error. `null` cuando el servidor no
  /// tiene proveedor de correo configurado: `/api/me` lo avisa y la app
  /// esconde el botón.
  SendFeedbackFn? sendFeedback,

  /// El conector MCP para Claude. `null` deja afuera `/mcp` y su metadata:
  /// las pruebas que no lo miran no tienen que armarlo, y un despliegue sin
  /// proyecto en Zitadel arranca igual.
  McpDependencies? mcp,

  /// Destino de las líneas de `POST /api/client-errors`. `null`: `print`, que
  /// es el log del contenedor.
  void Function(String line)? clientErrorLog,
}) {
  final authenticated = requireSession(auth.resolveUserId);
  final feedbackLimiter = FeedbackRateLimiter();
  final clientErrors = ClientErrorSink(log: clientErrorLog ?? print);
  final router = Router()
    ..get('/health', _healthHandler)
    ..get('/auth/login', (request) => _loginHandler(request, auth))
    ..get('/auth/callback', (request) => _callbackHandler(request, auth))
    ..post('/auth/logout', (request) => _logoutHandler(request, auth))
    ..get(
      '/api/me',
      authenticated(
        (request) => _meHandler(request, auth, sendFeedback != null),
      ),
    )
    ..get(
      '/api/characters',
      authenticated((request) => _listCharactersHandler(request, characters)),
    )
    ..post(
      '/api/characters',
      authenticated((request) => _createCharacterHandler(request, characters)),
    )
    ..put(
      '/api/characters/<id>',
      authenticated(
        (request) => _upsertCharacterHandler(request, transactions, scripts),
      ),
    )
    ..delete(
      '/api/characters/<id>',
      authenticated(
        (request) => _deleteCharacterHandler(request, transactions, portraits),
      ),
    )
    ..post(
      '/api/characters/<id>/share',
      authenticated(
        (request) => _shareCharacterHandler(request, characters, campaigns),
      ),
    )
    ..get(
      '/api/characters/<id>/shares',
      authenticated(
        (request) =>
            _listCharacterSharesHandler(request, characters, campaigns),
      ),
    )
    ..get(
      '/api/characters/<id>/campaigns',
      authenticated(
        (request) =>
            _listPlayerCampaignsHandler(request, characters, campaigns),
      ),
    )
    ..get(
      '/api/campaigns',
      authenticated((request) => _listCampaignsHandler(request, campaigns)),
    )
    ..post(
      '/api/campaigns',
      authenticated((request) => _createCampaignHandler(request, campaigns)),
    )
    ..put(
      '/api/campaigns/<id>',
      authenticated((request) => _upsertCampaignHandler(request, campaigns)),
    )
    ..delete(
      '/api/campaigns/<id>',
      authenticated((request) => _deleteCampaignHandler(request, campaigns)),
    )
    ..get(
      '/api/campaigns/<id>/members',
      authenticated(
        (request) => _listCampaignMembersHandler(request, campaigns, homebrew),
      ),
    )
    ..post(
      '/api/campaigns/<id>/members',
      authenticated(
        (request) => _redeemShareCodeHandler(request, transactions),
      ),
    )
    ..get(
      '/api/campaigns/<campaignId>/members/<memberId>/portrait/<fileName>',
      authenticated(
        (request) => _memberPortraitHandler(request, campaigns, portraits),
      ),
    )
    ..delete(
      '/api/campaign-links/<memberId>',
      authenticated(
        (request) => _deleteCampaignLinkHandler(request, transactions),
      ),
    )
    ..get(
      '/api/campaigns/<id>/chapters',
      authenticated(
        (request) => _listChaptersHandler(request, campaigns, chapters),
      ),
    )
    ..post(
      '/api/campaigns/<id>/chapters',
      authenticated(
        (request) => _createChapterHandler(request, campaigns, chapters),
      ),
    )
    ..put(
      '/api/campaigns/<id>/chapters/<chapterId>',
      authenticated(
        (request) => _upsertChapterHandler(request, campaigns, chapters),
      ),
    )
    ..delete(
      '/api/campaigns/<id>/chapters/<chapterId>',
      authenticated(
        (request) => _deleteChapterHandler(request, campaigns, chapters),
      ),
    )
    ..post(
      '/api/campaigns/<id>/chapters/<chapterId>/close',
      authenticated((request) => _closeChapterHandler(request, transactions)),
    )
    ..put(
      '/api/campaigns/<id>/chapters/<chapterId>/entry-order',
      authenticated(
        (request) => _saveEntryOrderHandler(request, campaigns, chapters),
      ),
    )
    ..post(
      '/api/campaigns/<id>/members/<memberId>/heroic-inspiration',
      authenticated(
        (request) => _grantHeroicInspirationHandler(request, campaigns, events),
      ),
    )
    ..post(
      '/api/campaigns/<id>/members/<memberId>/renown',
      authenticated((request) => _grantRenownHandler(request, transactions)),
    )
    ..post(
      '/api/campaigns/<id>/members/<memberId>/item-grants',
      authenticated((request) => _giveItemsHandler(request, transactions)),
    )
    ..post(
      '/api/campaigns/<id>/gold-grants',
      authenticated((request) => _giveGoldHandler(request, transactions)),
    )
    ..get(
      '/api/campaigns/<id>/notebook',
      authenticated(
        (request) => _listNotebookHandler(
          request,
          campaigns,
          notes,
          encounters,
          levelUps,
        ),
      ),
    )
    ..post(
      '/api/campaigns/<id>/notes',
      authenticated(
        (request) =>
            _createNoteHandler(request, campaigns, chapters, notes, scripts),
      ),
    )
    ..put(
      '/api/campaigns/<id>/notes/<noteId>',
      authenticated(
        (request) => _upsertNoteHandler(request, campaigns, chapters, notes),
      ),
    )
    ..delete(
      '/api/campaigns/<id>/notes/<noteId>',
      authenticated((request) => _deleteNoteHandler(request, campaigns, notes)),
    )
    ..put(
      '/api/campaigns/<id>/encounter-logs/<entryId>/chapter',
      authenticated(
        (request) => _assignChapterHandler(
          request,
          campaigns,
          chapters,
          encounters.assignChapter,
        ),
      ),
    )
    ..get(
      '/api/campaigns/<id>/level-ups/<entryId>',
      authenticated(
        (request) => _getLevelUpHandler(request, levelUps, campaigns, homebrew),
      ),
    )
    ..put(
      '/api/campaigns/<id>/level-ups/<entryId>/chapter',
      authenticated(
        (request) => _assignChapterHandler(
          request,
          campaigns,
          chapters,
          levelUps.assignChapter,
        ),
      ),
    )
    ..get(
      '/api/campaigns/<id>/encounter',
      authenticated(
        (request) => _getEncounterHandler(request, campaigns, encounters, npcs),
      ),
    )
    ..put(
      '/api/campaigns/<id>/encounter',
      authenticated(
        (request) =>
            _saveEncounterHandler(request, campaigns, encounters, npcs),
      ),
    )
    ..delete(
      '/api/campaigns/<id>/encounter',
      authenticated(
        (request) => _endEncounterHandler(
          request,
          campaigns,
          encounters,
          transactions,
          scenarios,
          scripts,
        ),
      ),
    )
    ..put(
      '/api/campaigns/<id>/encounter/<encounterId>/combatants/<combatantId>/npc',
      authenticated(
        (request) => _convertCombatantHandler(request, transactions),
      ),
    )
    ..get(
      '/api/campaigns/<id>/npcs',
      authenticated(
        (request) => _listCampaignNpcsHandler(request, campaigns, npcs),
      ),
    )
    ..put(
      '/api/campaigns/<id>/npcs/<npcId>',
      authenticated((request) => _linkCampaignNpcHandler(request, npcs)),
    )
    ..delete(
      '/api/campaigns/<id>/npcs/<npcId>',
      authenticated((request) => _unlinkCampaignNpcHandler(request, npcs)),
    )
    ..get(
      '/api/npcs',
      authenticated((request) => _listNpcsHandler(request, npcs)),
    )
    ..post(
      '/api/npcs',
      authenticated((request) => _createNpcHandler(request, transactions)),
    )
    ..post(
      '/api/npcs/import/preview',
      authenticated((request) => _previewNpcImportHandler(request)),
    )
    ..post(
      '/api/npcs/import',
      authenticated(
        (request) => _importNpcHandler(request, transactions, portraits),
      ),
    )
    ..get(
      '/api/npcs/<id>/export',
      authenticated(
        (request) => _exportNpcHandler(request, npcs, homebrew, portraits),
      ),
    )
    ..get(
      '/api/npcs/<id>',
      authenticated((request) => _getNpcHandler(request, npcs)),
    )
    ..put(
      '/api/npcs/<id>',
      authenticated((request) => _updateNpcHandler(request, npcs)),
    )
    ..delete(
      '/api/npcs/<id>',
      authenticated(
        (request) => _deleteNpcHandler(request, transactions, portraits),
      ),
    )
    ..post(
      '/api/npcs/<id>/portraits',
      authenticated(
        (request) => _createNpcPortraitHandler(request, npcs, portraits),
      ),
    )
    ..get(
      '/api/characters/<id>/turn',
      authenticated((request) => _turnHandler(request, characters, encounters)),
    )
    ..get(
      '/api/characters/<id>/item-grants',
      authenticated(
        (request) => _listItemGrantsHandler(request, characters, itemGrants),
      ),
    )
    ..post(
      '/api/item-grants/<id>/claim',
      authenticated(
        (request) => _claimItemGrantHandler(request, itemGrants, homebrew),
      ),
    )
    ..delete(
      '/api/item-grants/<id>',
      authenticated((request) => _resolveItemGrantHandler(request, itemGrants)),
    )
    ..get(
      '/api/characters/<id>/renown-grants',
      authenticated(
        (request) =>
            _listRenownGrantsHandler(request, characters, renownGrants),
      ),
    )
    ..delete(
      '/api/renown-grants/<id>',
      authenticated(
        (request) => _resolveRenownGrantHandler(request, renownGrants),
      ),
    )
    ..get(
      '/api/events',
      authenticated((request) => _listEventsHandler(request, events)),
    )
    ..post(
      '/api/events/seen',
      authenticated((request) => _markEventsSeenHandler(request, events)),
    )
    ..get(
      '/api/homebrew',
      authenticated((request) => _listHomebrewHandler(request, homebrew)),
    )
    ..post(
      '/api/homebrew/import',
      authenticated(
        (request) => _importHomebrewHandler(request, importHomebrew),
      ),
    )
    ..put(
      '/api/homebrew/<category>/<id>',
      authenticated((request) => _upsertHomebrewHandler(request, homebrew)),
    )
    ..delete(
      '/api/homebrew/<category>/<id>',
      authenticated((request) => _deleteHomebrewHandler(request, homebrew)),
    )
    ..get(
      '/api/settings',
      authenticated((request) => _getSettingsHandler(request, settings)),
    )
    ..put(
      '/api/settings',
      authenticated((request) => _saveSettingsHandler(request, settings)),
    )
    ..get(
      '/api/portraits/<characterId>/<fileName>',
      authenticated((request) => _portraitHandler(request, portraits)),
    )
    ..delete(
      '/api/portraits/<characterId>/<fileName>',
      authenticated((request) => _deletePortraitHandler(request, portraits)),
    )
    ..get(
      '/api/portraits/providers',
      authenticated((request) => _portraitProvidersHandler(generation)),
    )
    ..post(
      '/api/portraits/generate',
      authenticated(
        (request) => _generatePortraitHandler(request, generation, portraits),
      ),
    )
    ..post(
      '/api/characters/<characterId>/portraits',
      authenticated((request) => _createPortraitHandler(request, portraits)),
    )
    ..get(
      '/api/export',
      authenticated(
        (request) =>
            _exportHandler(request, characters, homebrew, settings, portraits),
      ),
    )
    ..post(
      '/api/import',
      authenticated((request) => _importHandler(request, importBackup)),
    )
    ..post(
      '/api/client-errors',
      authenticated((request) async {
        clientErrors.accept(request.userId, await _readJsonBody(request));
        return Response(204);
      }),
    )
    ..post(
      '/api/feedback',
      authenticated(
        (request) =>
            _feedbackHandler(request, auth, sendFeedback, feedbackLimiter),
      ),
    );
  if (mcp != null) {
    final metadataUrl = mcpResourceMetadataUrl(mcp.publicBaseUrl);
    final resource = mcpResourceMetadata(
      publicBaseUrl: mcp.publicBaseUrl,
      issuer: mcp.issuer,
      projectId: mcp.projectId,
    );
    Response metadata(Request _) => _jsonOk(resource);
    // El interruptor de Ajustes. Ninguna herramienta del MCP recibe el
    // repositorio de ajustes: el asistente no puede prenderlo.
    Future<bool> canWrite(String userId) async =>
        (await settings.find(userId))?['mcpWrite'] == true;
    final images = _ImageLinker(
      scenarios: scenarios,
      npcs: npcs,
      characters: characters,
      transactions: transactions,
      portraits: portraits,
      content: mcp.content,
    );
    // El mismo mapa con vencimiento y tope de los logins en curso: se pierde
    // al reiniciar, y entonces el asistente pide otro enlace.
    final imageUploads = PendingLogins<_ImageUpload>(ttl: _imageUploadTtl);
    final mcpPipeline = const Pipeline()
        .addMiddleware(
          requireMcpToken(
            verifier: mcp.verifier,
            resolveAccount: mcp.resolveAccount,
            canWrite: canWrite,
            resourceMetadataUrl: metadataUrl,
          ),
        )
        .addHandler(
          mcpHandler(
            tools: _mcpTools(
              mcp: mcp,
              characters: characters,
              campaigns: campaigns,
              chapters: chapters,
              notes: notes,
              encounters: encounters,
              events: events,
              npcs: npcs,
              transactions: transactions,
              homebrew: homebrew,
              scripts: scripts,
              scenarios: scenarios,
              maps: campaignMaps,
              images: images,
              imageUploads: imageUploads,
            ),
            allowedOrigin: mcp.publicBaseUrl.origin,
            audit: mcp.audit,
          ),
        );
    // RFC 9728 pide la metadata en la ruta del recurso; la raíz queda como
    // respaldo para clientes que solo prueban esa.
    router
      // Lo que Ajustes muestra para conectar un asistente. Sin MCP la ruta
      // no existe, responde 404 y la sección no aparece.
      ..get(
        '/api/mcp',
        authenticated(
          (_) async =>
              _jsonOk({'url': resource['resource'], 'clientId': mcp.clientId}),
        ),
      )
      ..put(
        '/api/mcp/imagenes/<token>',
        (Request request) =>
            _imageUploadHandler(request, imageUploads, images, canWrite),
      )
      ..get('/.well-known/oauth-protected-resource/mcp', metadata)
      ..get('/.well-known/oauth-protected-resource', metadata)
      // El Bearer se acepta solo acá: `/api` sigue siendo de la cookie.
      ..all('/mcp', mcpPipeline);
  }

  _mountScenarioRoutes(router, authenticated, scenarios, portraits.maxBytes);
  _mountScriptRoutes(router, authenticated, scripts, campaigns, chapters);
  _mountCampaignMapRoutes(
    router,
    authenticated,
    campaignMaps,
    campaigns,
    npcs,
    scenarios,
    portraits,
  );

  // El router va primero y solo cae al build web estático ante un 404. Pero
  // `/api/*` y `/auth/*` no pasan nunca por la cascada: la Cascade no
  // distingue una ruta desconocida de un 404 a propósito («Código inválido o
  // vencido.»), y el build web lo reemplazaba por un «Not Found» en texto
  // plano que el cliente no puede mostrar.
  final withStatic = webHandler == null
      ? null
      : Cascade().add(router.call).add(webHandler).handler;
  final Handler rootHandler = (request) async {
    final path = request.url.path;
    // El cliente React vivió bajo `/v2` mientras convivió con Flutter: los
    // marcadores y enlaces de esa época llevan a la misma pantalla sin el
    // prefijo. Permanente, para que el navegador no vuelva a preguntar.
    if (path == 'v2' || path.startsWith('v2/')) {
      final rest = path == 'v2' ? '' : path.substring(3);
      final query = request.url.hasQuery ? '?${request.url.query}' : '';
      return Response.movedPermanently('/$rest$query');
    }
    final isApi =
        path.startsWith('api/') ||
        path.startsWith('auth/') ||
        path.startsWith('.well-known/oauth-protected-resource') ||
        path == 'mcp';
    return isApi || withStatic == null
        ? router.call(request)
        : withStatic(request);
  };

  return const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(errorHandlingMiddleware)
      .addHandler(rootHandler);
}

Response _healthHandler(Request request) => Response.ok(
  jsonEncode({'status': 'ok'}),
  headers: {'content-type': 'application/json'},
);

/// Redirige al proveedor OIDC para iniciar sesión. Nunca muestra ninguna
/// ficha: solo arranca el intercambio.
Response _loginHandler(Request request, AuthDependencies auth) =>
    Response.found(auth.beginLogin());

/// Recibe la vuelta del proveedor OIDC, intercambia el código, verifica la
/// aserción y abre una sesión de servidor. Una aserción inválida (emisor,
/// firma, nonce) o un `state` no reconocido MUST NOT abrir sesión: se
/// responde 401 y la petición se trata como no autenticada, nunca se asume
/// identidad sin verificarla.
Future<Response> _callbackHandler(
  Request request,
  AuthDependencies auth,
) async {
  final OidcIdentity identity;
  try {
    identity = await auth.completeLogin(request.requestedUri.queryParameters);
  } catch (error) {
    return Response(
      401,
      body: _errorBody('No se pudo iniciar sesión.', 'login_failed'),
      headers: {'content-type': 'application/json'},
    );
  }

  final token = await auth.createSessionForIdentity(identity);
  return Response.found(
    '/',
    headers: {
      'set-cookie': buildSessionCookieHeader(
        token,
        maxAge: const Duration(hours: 12),
      ),
    },
  );
}

/// Invalida la sesión de servidor y borra la cookie. Una sesión ya cerrada
/// (o inexistente) responde igual: cerrar sesión dos veces no es un error.
///
/// Devuelve además `logoutUrl`: cerrar solo la sesión local no alcanza, porque
/// la cookie de SSO del proveedor sigue viva y el próximo `/auth/login`
/// volvería a entrar sin pedir credenciales. El cliente navega a esa URL para
/// terminar también la sesión del proveedor. Es `null` si no se pudo calcular
/// (sesión sin perfil, o proveedor sin `end_session_endpoint`): entonces la
/// sesión local igual quedó cerrada.
///
/// Sigue siendo POST: cerrar la sesión de alguien no puede ser el efecto de
/// hacerle abrir un enlace.
Future<Response> _logoutHandler(Request request, AuthDependencies auth) async {
  final token = readSessionToken(request.headers['cookie']);
  String? logoutUrl;
  if (token != null) {
    // El perfil se lee antes de invalidar: después la fila ya no está.
    logoutUrl = (await auth.sessionProfile(token))?.logoutUrl;
    await auth.invalidateSession(token);
  }
  return Response.ok(
    jsonEncode({'status': 'ok', 'logoutUrl': logoutUrl}),
    headers: {
      'content-type': 'application/json',
      'set-cookie': buildExpiredSessionCookieHeader(),
    },
  );
}

/// La cuenta de la sesión en curso. El `userId` es el id interno; el resto es
/// lo que el proveedor OIDC afirmó al abrir la sesión, y puede venir en `null`
/// (ver [SessionProfile]).
Future<Response> _meHandler(
  Request request,
  AuthDependencies auth,
  bool feedbackEnabled,
) async {
  final token = readSessionToken(request.headers['cookie']);
  final profile = token == null ? null : await auth.sessionProfile(token);
  return Response.ok(
    jsonEncode({
      'userId': request.userId,
      'name': profile?.name,
      'email': profile?.email,
      'pictureUrl': profile?.pictureUrl,
      'feedbackEnabled': feedbackEnabled,
    }),
    headers: {'content-type': 'application/json'},
  );
}

const _feedbackMessageMaxChars = 5000;
const _feedbackContextMaxChars = 4000;

/// Manda una sugerencia o un reporte de error a la casilla del proyecto.
///
/// Quién escribe sale de la sesión, nunca del cuerpo: si el correo viniera de
/// la petición, cualquiera podría mandar mensajes en nombre de otro y el
/// «Responder» le llegaría a esa otra persona.
Future<Response> _feedbackHandler(
  Request request,
  AuthDependencies auth,
  SendFeedbackFn? sendFeedback,
  FeedbackRateLimiter limiter,
) async {
  if (sendFeedback == null) {
    return Response(
      503,
      body: _errorBody(
        'Este servidor no tiene configurado el envío de sugerencias.',
        'feedback_not_configured',
      ),
      headers: {'content-type': 'application/json'},
    );
  }
  final body = await _readJsonBody(request);
  final kind = FeedbackKind.values.asNameMap()[body['kind']];
  if (kind == null) {
    throw const FormatException('"kind" debe ser "idea" o "bug".');
  }
  final message = body['message'];
  if (message is! String || message.trim().isEmpty) {
    throw const FormatException('Falta "message".');
  }
  if (message.length > _feedbackMessageMaxChars) {
    throw const PayloadTooLargeException('El mensaje es demasiado largo.');
  }
  final rawContext = body['context'];
  // El contexto es una ayuda, no un requisito: un valor que no es texto se
  // descarta y uno larguísimo (un detalle de error con stack) se recorta, en
  // vez de rechazar el mensaje entero por un dato accesorio.
  final context = <String, String>{
    if (rawContext is Map)
      for (final key in feedbackContextLabels.keys)
        if (rawContext[key] case final String value)
          key: value.length > _feedbackContextMaxChars
              ? '${value.substring(0, _feedbackContextMaxChars)}…'
              : value,
  };

  final userId = request.userId;
  if (!limiter.allows(userId)) {
    return Response(
      429,
      body: _errorBody(
        'Mandaste muchos mensajes seguidos. Probá de nuevo en un rato.',
        'too_many_messages',
      ),
      headers: {'content-type': 'application/json'},
    );
  }

  final token = readSessionToken(request.headers['cookie']);
  final profile = token == null ? null : await auth.sessionProfile(token);
  final email = composeFeedbackEmail(
    kind: kind,
    message: message.trim(),
    context: context,
    receivedAt: DateTime.now(),
    name: profile?.name,
    email: profile?.email,
    userAgent: request.headers['user-agent'],
  );
  try {
    await sendFeedback(email);
  } catch (error) {
    print('No se pudo enviar el feedback: $error');
    return Response(
      502,
      body: _errorBody('No se pudo enviar el mensaje.', 'feedback_send_failed'),
      headers: {'content-type': 'application/json'},
    );
  }
  limiter.record(userId);
  return _jsonOk({'status': 'ok'});
}

Response _jsonOk(Map<String, dynamic> body) => Response.ok(
  jsonEncode(body),
  headers: {'content-type': 'application/json'},
);

/// Convierte el JSON recibido de un cliente en un [Character]. Cualquier
/// fallo de forma (campos faltantes, tipos incorrectos) se homologa a
/// [FormatException] para que el cliente reciba 400 en vez de un 500
/// genérico; [UnsupportedDataVersionException] se deja pasar tal cual, para
/// que [errorHandlingMiddleware] la traduzca a su propio 400 sin perder el
/// mensaje sobre la versión.
Character _characterFromRequestJson(Map<String, dynamic> json) {
  try {
    return Character.fromJson(json);
  } on UnsupportedDataVersionException {
    rethrow;
  } catch (error) {
    throw FormatException('Personaje inválido: $error');
  }
}

const _defaultJsonBodyBytes = 1024 * 1024;
const _homebrewJsonBodyBytes = 32 * 1024 * 1024;

class PayloadTooLargeException implements Exception {
  final String message;
  const PayloadTooLargeException(this.message);
}

int _base64JsonLimit(int decodedBytes) => ((decodedBytes + 2) ~/ 3) * 4 + 1024;

Future<List<int>> _readBody(Request request, int maxBytes) async {
  final declared = int.tryParse(request.headers['content-length'] ?? '');
  if (declared != null && declared > maxBytes) {
    throw const PayloadTooLargeException(
      'El cuerpo de la petición es demasiado grande.',
    );
  }
  final bytes = BytesBuilder(copy: false);
  var length = 0;
  await for (final chunk in request.read()) {
    length += chunk.length;
    if (length > maxBytes) {
      throw const PayloadTooLargeException(
        'El cuerpo de la petición es demasiado grande.',
      );
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

Future<Map<String, dynamic>> _readJsonBody(
  Request request, {
  int maxBytes = _defaultJsonBodyBytes,
}) async {
  final decoded = jsonDecode(utf8.decode(await _readBody(request, maxBytes)));
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Se esperaba un objeto JSON.');
  }
  return decoded;
}

Uint8List _decodeBase64(
  String value, {
  required int maxBytes,
  required String label,
}) {
  if (value.length > _base64JsonLimit(maxBytes)) {
    throw PayloadTooLargeException('$label supera el tamaño máximo admitido.');
  }
  final bytes = base64Decode(value);
  if (bytes.length > maxBytes) {
    throw PayloadTooLargeException('$label supera el tamaño máximo admitido.');
  }
  return bytes;
}

Future<Response> _listCharactersHandler(
  Request request,
  CharacterRepository characters,
) async {
  final all = await characters.listForUser(request.userId);
  return _jsonOk({
    'characters': [
      for (final stored in all)
        {
          'character': stored.character.toJson(),
          'createdAt': stored.createdAt.toUtc().toIso8601String(),
          // Entero y no ISO: se compara exacto (ver `_upsertCharacterHandler`).
          'version': stored.updatedAt.microsecondsSinceEpoch,
        },
    ],
  });
}

/// Crea un personaje nuevo. Si el id ya existe en la cuenta, se guarda con
/// uno libre en su lugar (ver capacidad `character-api`): el personaje
/// devuelto es el que efectivamente quedó guardado, no necesariamente el que
/// mandó el cliente.
Future<Response> _createCharacterHandler(
  Request request,
  CharacterRepository characters,
) async {
  final body = await _readJsonBody(request);
  final requested = body['character'];
  if (requested is! Map<String, dynamic>) {
    throw const FormatException('Falta "character".');
  }
  final character = _characterFromRequestJson(requested);
  requireSafePathSegment(character.id, label: 'id de personaje');
  final stored = await characters.create(request.userId, character);
  return _jsonOk({'character': stored.toJson()});
}

/// Actualiza un personaje cuyo id ya se considera asignado a la cuenta: a
/// diferencia de la creación, no reasigna id ante colisión porque acá la
/// colisión es justamente "es el mismo documento" (ver
/// `CharacterRepository.upsert`).
///
/// Es también donde el Cuaderno de campaña se entera de que un personaje
/// subió de nivel: acá y no al cerrar un capítulo que lo otorga, porque
/// otorgar es un aviso y lo que cuenta es cuándo el jugador lo anotó.
Future<Response> _upsertCharacterHandler(
  Request request,
  RepositoryTransactionRunner transactions,
  ScriptRepository scripts,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de personaje',
  );
  final body = await _readJsonBody(request);
  final requested = body['character'];
  if (requested is! Map<String, dynamic>) {
    throw const FormatException('Falta "character".');
  }
  final character = _characterFromRequestJson(requested);
  if (character.id != id) {
    throw const FormatException('El id del personaje no coincide con la ruta.');
  }
  // La versión es `updated_at` en microsegundos, y es obligatoria: sin ella
  // una pestaña vieja pisaría en silencio lo que guardó otra. El cliente la
  // conoce siempre, porque solo guarda fichas que leyó (las altas van por
  // `POST`).
  final expectedVersion = body['expectedVersion'];
  if (expectedVersion is! int) {
    throw const FormatException('Falta "expectedVersion" (entero).');
  }
  final version = await transactions.run<int?>((repositories) async {
    // `find` solo ve fichas de jugador: la de un PNJ también se guarda por
    // esta ruta, pero llega acá como `null` y no registra nada — igual que
    // el primer guardado de un personaje, que no subió desde ningún lado.
    final previous = await repositories.characters.find(request.userId, id);
    final saved = await repositories.characters.upsert(
      request.userId,
      character,
      expectedUpdatedAt: DateTime.fromMicrosecondsSinceEpoch(
        expectedVersion,
        isUtc: true,
      ),
    );
    // Rechazada por copia vieja: nada de lo que sigue (avisos de subida de
    // nivel o de rehecho) debe pasar.
    if (saved == null) return null;
    if (previous != null) {
      await _afterOwnCharacterSaved(
        repositories,
        scripts,
        request.userId,
        previous,
        character,
        rebuilt: body['rebuilt'] == true,
      );
    }
    return saved.microsecondsSinceEpoch;
  });
  if (version == null) {
    return Response(
      409,
      body: _errorBody(
        'La ficha cambió desde que la abriste.',
        'character_stale',
      ),
      headers: {'content-type': 'application/json'},
    );
  }
  return _jsonOk({'status': 'ok', 'version': version});
}

/// Lo que sigue a guardar una ficha de jugador que ya existía, venga de la app
/// o del MCP: el aviso de rehecho a sus DM y el registro de cada nivel nuevo
/// en el Cuaderno. Corre en la misma transacción que el guardado.
Future<void> _afterOwnCharacterSaved(
  TransactionRepositories repositories,
  ScriptRepository scripts,
  String userId,
  Character previous,
  Character character, {
  required bool rebuilt,
}) async {
  final id = character.id;
  // Rehacerlo desde nivel 1 lo marca el cliente y no se deduce: bajar de
  // nivel no lo distingue (un nivel 1 rehecho sigue en 1) y cambiar de
  // clase tampoco (también se hace subiendo). Que el dueño lo marque de
  // más solo le manda un aviso de su propio personaje a sus propios DM.
  if (rebuilt) {
    final shares = await repositories.campaigns.listSharesForCharacter(
      ownerUserId: userId,
      characterId: id,
    );
    for (final share in shares) {
      // Mismo origen del `dmUserId` que abajo: una fila de
      // `campaign_members` ya filtrada por el dueño del personaje.
      await repositories.events.append(share.dmUserId, 'character_rebuilt', {
        'characterName': character.name,
        'campaignName': share.campaignName,
      });
    }
    return;
  }
  if (character.totalLevel <= previous.totalLevel) return;

  // ponytail: dos guardados simultáneos de la misma subida la registrarían
  // dos veces (`find` no bloquea la fila). Hace falta el mismo jugador
  // guardando a la vez desde dos pestañas; si pasa, `SELECT … FOR UPDATE`.
  final shares = await repositories.campaigns.listSharesForCharacter(
    ownerUserId: userId,
    characterId: id,
  );
  // La foto va en la misma transacción que la ficha: después ya no hay de
  // dónde sacar la de antes.
  final sheets = (
    before: levelUpSnapshot(previous),
    after: levelUpSnapshot(character),
  );
  for (final share in shares) {
    // El `dmUserId` no es de quien pide: sale de una fila de
    // `campaign_members` que la consulta de arriba ya filtró por el dueño
    // del personaje. Nunca de la petición.
    final active = (await repositories.chapters.listFor(
      share.dmUserId,
      share.campaignId,
    )).where((c) => c.state == ChapterState.active).firstOrNull;
    final milestoneId = await _activeMilestone(
      scripts,
      share.dmUserId,
      share.campaignId,
      active?.id,
    );
    for (
      var level = previous.totalLevel + 1;
      level <= character.totalLevel;
      level++
    ) {
      final gained = character.classHistory.take(level);
      await repositories.levelUps.append(
        share.dmUserId,
        share.campaignId,
        chapterId: active?.id,
        milestoneId: milestoneId,
        characterName: character.name,
        level: level,
        classId: gained.last,
        classLevel: gained.where((c) => c == gained.last).length,
        sheets: sheets,
      );
    }
  }
}

/// Borra un personaje de la cuenta y avisa a los DM que lo tenían en su mesa.
///
/// El aviso se arma **antes** de borrar: la clave foránea se lleva los vínculos
/// en cascada, así que después ya no hay forma de saber a quién avisarle. Sin
/// esto, el personaje desaparecería del panel del DM sin ninguna explicación.
Future<Response> _deleteCharacterHandler(
  Request request,
  RepositoryTransactionRunner transactions,
  PortraitBlobStore portraits,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de personaje',
  );
  final deleted = await transactions.run<bool>((repositories) async {
    final character = await repositories.characters.find(request.userId, id);
    final shares = character == null
        ? const <CharacterShare>[]
        : await repositories.campaigns.listSharesForCharacter(
            ownerUserId: request.userId,
            characterId: id,
          );

    final deleted = await repositories.characters.delete(request.userId, id);

    for (final share in shares) {
      await repositories.events.append(
        share.dmUserId,
        'character_deleted_by_owner',
        {'characterName': character!.name, 'campaignName': share.campaignName},
      );
    }
    return deleted;
  });

  // Sin ficha borrada no se toca ningún retrato. No es solo prolijidad: el id
  // podría ser el de la ficha de un PNJ, que esta ruta no alcanza, y sus
  // retratos viven con esa misma clave.
  if (!deleted) return _jsonOk({'status': 'ok'});

  // Los retratos viven en disco y no entran en la transacción, así que se
  // borran con la ficha ya borrada: si esto falla quedan archivos huérfanos,
  // como pasaba siempre, pero nunca un personaje vivo sin sus retratos.
  try {
    await portraits.deleteAllFor(userId: request.userId, characterId: id);
  } catch (error, stackTrace) {
    // ignore: avoid_print
    print('No se pudieron borrar los retratos de "$id": $error\n$stackTrace');
  }
  return _jsonOk({'status': 'ok'});
}

// --- Campañas y vínculo con personajes ajenos ---
//
// Es la única parte del servidor donde una cuenta alcanza datos de otra. Dos
// reglas gobiernan todo lo que sigue:
//
// 1. El acceso nace siempre de una acción del dueño del personaje: sin un
//    vínculo creado a partir de un código que él generó, no hay nada que ver.
// 2. Lo ajeno y lo inexistente responden igual (404, mensajes inespecíficos).
//    Distinguirlos convertiría estas rutas en una forma de averiguar qué
//    personajes existen en otras cuentas.

/// El mensaje de cada «no encontrado», por su código. El cliente traduce el
/// código; el mensaje queda para quien lea la respuesta a mano.
const _notFoundMessages = {
  'campaign_not_found': 'Campaña no encontrada.',
  'chapter_not_found': 'Capítulo no encontrado.',
  'invalid_code': 'Código inválido o vencido.',
  'no_active_combat': 'No hay ningún combate en curso.',
  'note_not_found': 'Nota no encontrada.',
  'npc_not_found': 'PNJ no encontrado.',
  'scenario_not_found': 'Escenario no encontrado.',
  'scenario_image_not_found': 'Imagen del escenario no encontrada.',
  'script_not_found': 'Guion no encontrado.',
  'npc_or_campaign_not_found': 'PNJ o campaña no encontrados.',
  'character_not_found': 'Personaje no encontrado.',
  'portrait_not_found': 'Retrato no encontrado.',
  'link_not_found': 'Vínculo no encontrado.',
  'map_not_found': 'Mapa no encontrado.',
  'image_upload_not_found':
      'El enlace de subida no existe, ya se usó o venció.',
  'item_grant_not_found': 'Objeto no encontrado.',
  'renown_grant_not_found': 'Aviso de renombre no encontrado.',
  'entry_not_found': 'Entrada del cuaderno no encontrada.',
};

Response _notFound(String code) => Response.notFound(
  _errorBody(_notFoundMessages[code]!, code),
  headers: {'content-type': 'application/json'},
);

/// Cuerpo de error: el mensaje en castellano, para quien lea la respuesta,
/// y un `code` estable que el cliente traduce al idioma de la interfaz. Un
/// cliente viejo ignora `code` y sigue mostrando el mensaje.
String _errorBody(String message, String code) =>
    jsonEncode({'error': message, 'code': code});

Campaign _campaignFromRequestJson(Map<String, dynamic> json) {
  try {
    return Campaign.fromJson(json);
  } on UnsupportedDataVersionException {
    rethrow;
  } catch (error) {
    throw FormatException('Campaña inválida: $error');
  }
}

Future<Response> _listCampaignsHandler(
  Request request,
  CampaignRepository campaigns,
) async {
  final all = await campaigns.listForDm(request.userId);
  return _jsonOk({
    'campaigns': [for (final campaign in all) campaign.toJson()],
  });
}

Future<Response> _createCampaignHandler(
  Request request,
  CampaignRepository campaigns,
) async {
  final body = await _readJsonBody(request);
  final requested = body['campaign'];
  if (requested is! Map<String, dynamic>) {
    throw const FormatException('Falta "campaign".');
  }
  final campaign = _campaignFromRequestJson(requested);
  requireSafePathSegment(campaign.id, label: 'id de campaña');
  final stored = await campaigns.create(request.userId, campaign);
  return _jsonOk({'campaign': stored.toJson()});
}

Future<Response> _upsertCampaignHandler(
  Request request,
  CampaignRepository campaigns,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final body = await _readJsonBody(request);
  final requested = body['campaign'];
  if (requested is! Map<String, dynamic>) {
    throw const FormatException('Falta "campaign".');
  }
  final campaign = _campaignFromRequestJson(requested);
  if (campaign.id != id) {
    throw const FormatException('El id de la campaña no coincide con la ruta.');
  }
  // Editar solo lo propio: sin esta comprobación, el `upsert` crearía la
  // campaña ajena dentro de la cuenta que la pidió.
  if (await campaigns.find(request.userId, id) == null) {
    return _notFound('campaign_not_found');
  }
  await campaigns.upsert(request.userId, campaign);
  return _jsonOk({'status': 'ok'});
}

Future<Response> _deleteCampaignHandler(
  Request request,
  CampaignRepository campaigns,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  await campaigns.delete(request.userId, id);
  return _jsonOk({'status': 'ok'});
}

/// Las fichas que los jugadores compartieron con esta campaña.
///
/// Se leen de la fila real del personaje en cada llamada: el vínculo es una
/// referencia, no una copia, así que el DM siempre ve el estado actual.
Future<Response> _listCampaignMembersHandler(
  Request request,
  CampaignRepository campaigns,
  HomebrewRepository homebrew,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final members = await campaigns.listMembers(request.userId, campaignId);
  // Se lee la cuenta del jugador y no la de quien pide: es correcto solo porque
  // `ownerUserId` salió de las filas de `campaign_members` que autorizó
  // `listMembers`, nunca de la petición. Del homebrew de esa cuenta viaja solo
  // el que la ficha usa: sin él, el DM la calcula mal (la copia de un regalo
  // suyo tiene un id que su catálogo no conoce).
  final byOwner = {
    for (final owner in {for (final m in members) m.ownerUserId})
      owner: await homebrew.listForUser(owner),
  };
  return _jsonOk({
    'members': [
      for (final member in members)
        {
          'memberId': member.memberId,
          'character': member.character.toJson(),
          'homebrew': homebrewUsedBy(
            member.character,
            byOwner[member.ownerUserId]!,
          ),
        },
    ],
  });
}

/// Canjea el código que el jugador le pasó al DM.
///
/// Un código que no sirve responde siempre lo mismo, sin decir si no existió,
/// si venció o si ya se usó: los tres casos son "ese código no vale" y
/// distinguirlos solo ayudaría a quien esté probando códigos.
Future<Response> _redeemShareCodeHandler(
  Request request,
  RepositoryTransactionRunner transactions,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final body = await _readJsonBody(request);
  final code = body['code'];
  if (code is! String || code.isEmpty) {
    throw const FormatException('Falta "code".');
  }

  return transactions.run((repositories) async {
    final campaign = await repositories.campaigns.find(
      request.userId,
      campaignId,
    );
    if (campaign == null) return _notFound('campaign_not_found');

    final link = await repositories.campaigns.redeemShareCode(
      dmUserId: request.userId,
      campaignId: campaignId,
      code: code,
    );
    if (link == null) return _notFound('invalid_code');

    final character = await repositories.characters.find(
      link.ownerUserId,
      link.characterId,
    );
    await repositories.events.append(link.ownerUserId, 'character_linked', {
      'characterName': character?.name ?? '',
      'campaignName': campaign.name,
    });

    return _jsonOk({
      'member': {
        'memberId': link.memberId,
        if (character != null) 'character': character.toJson(),
      },
    });
  });
}

/// Sirve el retrato de un personaje vinculado.
///
/// El retrato se lee del almacenamiento de su **dueño**, no del que mira, y
/// solo después de comprobar que el vínculo existe y es de esta campaña. La
/// ruta propia (`_portraitHandler`) queda intacta: deriva la propiedad de la
/// sesión y no tiene por qué aprender sobre campañas.
Future<Response> _memberPortraitHandler(
  Request request,
  CampaignRepository campaigns,
  PortraitBlobStore portraits,
) async {
  final campaignId = requireSafePathSegment(
    request.params['campaignId']!,
    label: 'id de campaña',
  );
  final memberId = request.params['memberId']!;
  if (!isUuid(memberId)) return _notFound('portrait_not_found');

  final link = await campaigns.findMemberLink(
    dmUserId: request.userId,
    campaignId: campaignId,
    memberId: memberId,
  );
  if (link == null) return _notFound('portrait_not_found');

  final width = int.tryParse(request.url.queryParameters['w'] ?? '');
  final blob = await portraits.read(
    userId: link.ownerUserId,
    portraitKey: '${link.characterId}/${request.params['fileName']}',
    width: width != null && width > 0 ? width : null,
  );
  if (blob == null) return _notFound('portrait_not_found');

  return Response.ok(
    blob.bytes,
    headers: {
      'content-type': blob.contentType,
      'cache-control': 'private, max-age=31536000, immutable',
    },
  );
}

/// Emite un código para compartir un personaje propio.
Future<Response> _shareCharacterHandler(
  Request request,
  CharacterRepository characters,
  CampaignRepository campaigns,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de personaje',
  );
  if (!await characters.exists(request.userId, id)) {
    return _notFound('character_not_found');
  }
  final code = await campaigns.createShareCode(
    ownerUserId: request.userId,
    characterId: id,
  );
  if (code == null) return _notFound('character_not_found');
  return _jsonOk({
    'code': code,
    'expiresAt': DateTime.now()
        .toUtc()
        .add(PostgresCampaignRepository.defaultShareTtl)
        .toIso8601String(),
  });
}

/// En qué campañas está metido un personaje propio.
///
/// Se devuelve solo el nombre de la campaña: es lo que el jugador necesita para
/// saber con quién la compartió y decidir si sigue haciéndolo.
Future<Response> _listCharacterSharesHandler(
  Request request,
  CharacterRepository characters,
  CampaignRepository campaigns,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de personaje',
  );
  if (!await characters.exists(request.userId, id)) {
    return _notFound('character_not_found');
  }
  final shares = await campaigns.listSharesForCharacter(
    ownerUserId: request.userId,
    characterId: id,
  );
  return _jsonOk({
    'shares': [
      for (final share in shares)
        {'memberId': share.memberId, 'campaignName': share.campaignName},
    ],
  });
}

/// Un capítulo tal como puede verlo el jugador: **sin el objetivo**.
///
/// No es una omisión defensiva de más. `Chapter.summary` es el objetivo que el
/// DM escribe adentro del capítulo, y su propia documentación dice que no lo ve
/// ningún jugador ni siquiera con el capítulo ya cerrado. Mandarlo acá sería
/// publicar las notas del DM en la ficha de cada jugador de la mesa.
///
/// `Chapter.fromJson` la default-ea a vacío, así que del otro lado el campo
/// llega en blanco sin que nadie tenga que acordarse de limpiarlo.
///
/// Tampoco viaja `entryOrder`: es cómo el DM acomodó su Cuaderno, y nombra
/// por id notas privadas y combates que el jugador no ve.
Map<String, dynamic> _playerChapterJson(Chapter chapter) => chapter.toJson()
  ..remove('summary')
  ..remove('entryOrder');

/// Si un capítulo es de los que un jugador puede leer notas: el que está en
/// curso o uno cerrado. Se decide con los capítulos de la propia proyección,
/// así una nota de un capítulo pendiente no sale aunque la consulta cambie.
bool _isVisibleChapter(PlayerCampaignProjection projection, String chapterId) =>
    projection.currentChapter?.id == chapterId ||
    projection.chapters.any(
      (c) => c.id == chapterId && c.state == ChapterState.completed,
    );

/// Lo que un jugador ve de una campaña. Lo comparten la ruta y el MCP para
/// que la poda viva en un solo lugar.
Map<String, dynamic> _playerCampaignJson(
  PlayerCampaignProjection projection,
) => {
  'memberId': projection.memberId,
  // Con su objetivo: es el único capítulo cuyo `summary` llega a un
  // jugador. Se repite el estado por si la consulta cambia. El orden
  // del Cuaderno no viaja, igual que en `_playerChapterJson`.
  'currentChapter': switch (projection.currentChapter) {
    final chapter? when chapter.state == ChapterState.active =>
      chapter.toJson()..remove('entryOrder'),
    _ => null,
  },
  'sharedNotes': [
    for (final note in projection.sharedNotes)
      if (note.shared && _isVisibleChapter(projection, note.chapterId))
        {
          'id': note.id,
          'chapterId': note.chapterId,
          'title': note.title,
          'body': note.body,
          if (note.updatedAt != null)
            'updatedAt': note.updatedAt!.toIso8601String(),
        },
  ],
  // `playerView` y no `toJson`: las escenas de música son del DM. La
  // consulta ya las poda; esto cubre un cambio futuro en ella.
  'campaign': projection.campaign.playerView(),
  'party': projection.party,
  'chapters': [
    for (final chapter in projection.chapters)
      if (chapter.state == ChapterState.completed) _playerChapterJson(chapter),
  ],
  // `playerView` y no `toJson`: el registro del DM nombra a sus PNJ y
  // marca aliados y neutrales, y nada de eso puede llegar a la ficha
  // de un jugador. La misma función poda en el doble de pruebas.
  'battles': [for (final log in projection.battles) log.playerView().toJson()],
};

/// La campaña vista desde la ficha del jugador: en qué mesa está su personaje,
/// qué capítulos se cerraron y qué batallas se pelearon.
///
/// **Es la única ruta del proyecto por la que un jugador lee una campaña.**
/// Sigue el molde de las otras dos que nacen de su lado (`/shares` y `/turn`):
/// cuelga de `/api/characters/<id>/…` y no de `/api/campaigns/<id>/…`, porque
/// un jugador no tiene por qué nombrar un id de campaña — una ruta que se lo
/// aceptara sería una forma de tantear cuáles existen.
///
/// **De dónde sale la autorización.** El repositorio recibe
/// `owner_user_id = quien pide` junto con el personaje y aplica ambos filtros
/// dentro de la lectura agrupada. Cada fila que devuelve ya es la prueba de
/// que ese jugador está vinculado a esa campaña; el handler no necesita
/// resolver ids ajenos ni repartir la autorización entre otros repositorios.
///
/// Lo que viaja del texto del DM, y es **a propósito**: del capítulo en curso,
/// su nombre y su objetivo (`currentChapter`); y las notas que el DM marcó
/// para la mesa (`sharedNotes`), de capítulos en curso o cerrados. El filtro
/// está en el `WHERE` de la consulta y se repite acá contra los capítulos que
/// la propia proyección trae.
///
/// Lo que **no** viaja, y no por olvido: el objetivo de los capítulos cerrados
/// (ver [_playerChapterJson]), los capítulos pendientes y sus notas, las notas
/// privadas, el id de la campaña y el del DM. La clave de cada bloque es el
/// `memberId`, que ya es el asa que el jugador tiene sobre el vínculo.
Future<Response> _listPlayerCampaignsHandler(
  Request request,
  CharacterRepository characters,
  CampaignRepository campaigns,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de personaje',
  );
  final character = await characters.find(request.userId, id);
  if (character == null) return _notFound('character_not_found');

  final projections = await campaigns.listPlayerCampaignProjection(
    ownerUserId: request.userId,
    characterId: id,
  );

  final payload = [
    for (final projection in projections) _playerCampaignJson(projection),
  ];
  return _jsonOk({'campaigns': payload});
}

/// Corta un vínculo desde cualquiera de las dos puntas.
///
/// El aviso va siempre a la otra parte: quien ejecuta la acción ya sabe lo que
/// hizo y recibe la respuesta en el momento.
Future<Response> _deleteCampaignLinkHandler(
  Request request,
  RepositoryTransactionRunner transactions,
) async {
  final memberId = request.params['memberId']!;
  if (!isUuid(memberId)) return _notFound('link_not_found');
  return transactions.run((repositories) async {
    final link = await repositories.campaigns.deleteMember(
      request.userId,
      memberId,
    );
    if (link == null) return _notFound('link_not_found');

    final character = await repositories.characters.find(
      link.ownerUserId,
      link.characterId,
    );
    final campaign = await repositories.campaigns.find(
      link.dmUserId,
      link.campaignId,
    );
    final payload = {
      'characterName': character?.name ?? '',
      'campaignName': campaign?.name ?? '',
    };

    final dmActed = request.userId == link.dmUserId;
    await repositories.events.append(
      dmActed ? link.ownerUserId : link.dmUserId,
      dmActed ? 'character_unlinked_by_dm' : 'character_unlinked_by_owner',
      payload,
    );
    return _jsonOk({'status': 'ok'});
  });
}

// --- Capítulos ---
//
// Los tramos en que el DM divide una campaña. No los lee ningún jugador: de un
// capítulo solo se enteran cuando se cierra, y por un aviso, nunca leyendo el
// documento.

Chapter _chapterFromRequestJson(Map<String, dynamic> json) {
  try {
    return Chapter.fromJson(json);
  } on UnsupportedDataVersionException {
    rethrow;
  } catch (error) {
    throw FormatException('Capítulo inválido: $error');
  }
}

/// Lee `chapter` del cuerpo y comprueba las dos reglas que no puede garantizar
/// el documento por sí solo.
///
/// La primera: **no se cierra un capítulo con un `PUT`**. Cerrar le manda
/// avisos a otras cuentas, y por esta ruta un reguardado idempotente los
/// volvería a disparar. La segunda: **un solo capítulo en marcha por campaña**,
/// comprobado contra los que ya están guardados.
/// Las notas del Cuaderno, los combates ya cerrados y las subidas de nivel de
/// una campaña.
///
/// Van juntos en una respuesta y no en dos rutas porque el Cuaderno los
/// intercala: pedirlos por separado obligaría a la pantalla a esperar dos
/// viajes para poder pintar un solo capítulo.
Future<Response> _listNotebookHandler(
  Request request,
  CampaignRepository campaigns,
  NoteRepository notes,
  EncounterRepository encounters,
  LevelUpRepository levelUps,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final all = await notes.listFor(request.userId, campaignId);
  final logs = await encounters.logsFor(request.userId, campaignId);
  final ups = await levelUps.listFor(request.userId, campaignId);
  return _jsonOk({
    'notes': [for (final n in all) n.toJson()],
    'encounterLogs': [for (final l in logs) l.toJson()],
    'levelUps': [for (final u in ups) u.toJson()],
  });
}

/// La ficha antes y después de una subida del Registro. Va aparte del Cuaderno
/// porque pesa dos fichas y se mira de a una.
Future<Response> _getLevelUpHandler(
  Request request,
  LevelUpRepository levelUps,
  CampaignRepository campaigns,
  HomebrewRepository homebrew,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final sheets = await levelUps.sheetsFor(
    request.userId,
    campaignId,
    requireSafePathSegment(
      request.params['entryId']!,
      label: 'id de la entrada',
    ),
  );
  if (sheets == null) return _notFound('entry_not_found');
  // Como en los miembros, la cuenta del jugador sale de una fila que autorizó
  // `listMembers`, nunca de la petición. La fila de la subida no guarda de quién
  // es, así que se lo busca por el id del personaje, que es único solo dentro
  // de una cuenta: con dos candidatos no se adivina y no viaja nada. Tampoco si
  // el vínculo ya se cortó.
  final owners = [
    for (final m in await campaigns.listMembers(request.userId, campaignId))
      if (m.character.id == sheets.after['id']) m.ownerUserId,
  ];
  final all = owners.length == 1
      ? await homebrew.listForUser(owners.single)
      : const <String, List<Map<String, dynamic>>>{};
  return _jsonOk({
    'before': sheets.before,
    'after': sheets.after,
    // Uno por foto: lo que la subida dejó de usar está solo en la de antes.
    'homebrew': [
      for (final sheet in [sheets.before, sheets.after])
        homebrewUsedBy(Character.fromJson(sheet), all),
    ],
  });
}

/// Una nota tiene que colgar de un capítulo **de esta campaña**. La clave
/// foránea ya lo garantiza, pero se comprueba acá para responder un 400 que se
/// entienda en vez de dejar que estalle una violación de integridad.
Future<Note> _validNoteFromBody(
  Request request,
  ChapterRepository chapters,
  String userId,
  String campaignId,
) async {
  final body = await _readJsonBody(request);
  final requested = body['note'];
  if (requested is! Map<String, dynamic>) {
    throw const FormatException('Falta "note".');
  }
  return _validateNote(Note.fromJson(requested), chapters, userId, campaignId);
}

/// Lo que se exige de una nota venga de la app o del MCP.
Future<Note> _validateNote(
  Note note,
  ChapterRepository chapters,
  String userId,
  String campaignId,
) async {
  if (note.title.trim().isEmpty) {
    throw const FormatException('La nota necesita un título.');
  }
  if (await chapters.find(userId, campaignId, note.chapterId) == null) {
    throw const FormatException('El capítulo de la nota no existe.');
  }
  return note;
}

/// El hito en marcha del capítulo [chapterId], para estampar una entrada del
/// Registro. `null` sin capítulo, sin guion o con el guion sin pasos.
Future<String?> _activeMilestone(
  ScriptRepository scripts,
  String dmUserId,
  String campaignId,
  String? chapterId,
) async {
  if (chapterId == null) return null;
  final current = await scripts.forChapter(dmUserId, campaignId, chapterId);
  if (current == null) return null;
  return ScriptView.of(current.script, current.progress).activeId;
}

/// La nota con el hito que le corresponde al nacer. Pisa lo que traiga, también
/// con `null`: por eso pasa por el JSON y no por `copyWith`.
Future<Note> _stampedNote(
  Note note,
  ScriptRepository scripts,
  String dmUserId,
  String campaignId,
) async => Note.fromJson(
  note.toJson()
    ..['milestoneId'] = await _activeMilestone(
      scripts,
      dmUserId,
      campaignId,
      note.chapterId,
    ),
);

Future<Response> _createNoteHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
  NoteRepository notes,
  ScriptRepository scripts,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final note = await _validNoteFromBody(
    request,
    chapters,
    request.userId,
    campaignId,
  );
  requireSafePathSegment(note.id, label: 'id de nota');
  final stored = await notes.create(
    request.userId,
    campaignId,
    await _stampedNote(note, scripts, request.userId, campaignId),
  );
  return _jsonOk({'note': stored.toJson()});
}

Future<Response> _upsertNoteHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
  NoteRepository notes,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final noteId = requireSafePathSegment(
    request.params['noteId']!,
    label: 'id de nota',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  // Editar solo lo propio: sin esto el `upsert` crearía la nota ajena dentro
  // de esta cuenta, igual que ya cuida `_upsertChapterHandler`.
  if (await notes.find(request.userId, campaignId, noteId) == null) {
    return _notFound('note_not_found');
  }
  final note = await _validNoteFromBody(
    request,
    chapters,
    request.userId,
    campaignId,
  );
  if (note.id != noteId) {
    throw const FormatException('El id de la nota no coincide con la ruta.');
  }
  await notes.upsert(request.userId, campaignId, note);
  return _jsonOk({'status': 'ok'});
}

Future<Response> _deleteNoteHandler(
  Request request,
  CampaignRepository campaigns,
  NoteRepository notes,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final noteId = requireSafePathSegment(
    request.params['noteId']!,
    label: 'id de nota',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  await notes.delete(request.userId, campaignId, noteId);
  return _jsonOk({'status': 'ok'});
}

/// Cuelga de un capítulo un combate o una subida de nivel que quedó suelta
/// en el Cuaderno. Los dos son registros que escribe la app y no se editan:
/// esto cambia solo de qué capítulo cuelgan, y solo si hoy no cuelgan de
/// ninguno vivo. Lo que ya tiene capítulo no se mueve (`assign` no toca la
/// fila), así que mover algo mal archivado no es posible por acá.
///
/// El destino se busca entre los capítulos del propio DM antes de escribir:
/// colgar el registro de un id inventado lo dejaría en un capítulo que no se
/// ve, que es justo lo que esta ruta viene a arreglar.
Future<Response> _assignChapterHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
  Future<bool> Function(
    String dmUserId,
    String campaignId,
    String entryId,
    String chapterId, {
    required List<String> liveChapterIds,
  })
  assign,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final entryId = requireSafePathSegment(
    request.params['entryId']!,
    label: 'id de la entrada',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final body = await _readJsonBody(request);
  final chapterId = body['chapterId'];
  if (chapterId is! String || chapterId.isEmpty) {
    throw const FormatException('Falta "chapterId".');
  }
  final live = [
    for (final c in await chapters.listFor(request.userId, campaignId)) c.id,
  ];
  if (!live.contains(chapterId)) return _notFound('chapter_not_found');
  final moved = await assign(
    request.userId,
    campaignId,
    entryId,
    chapterId,
    liveChapterIds: live,
  );
  if (!moved) return _notFound('entry_not_found');
  return _jsonOk({'status': 'ok'});
}

Future<Chapter> _validChapterFromBody(
  Request request,
  ChapterRepository chapters,
  String campaignId, {
  required String? replacingId,
}) async {
  final body = await _readJsonBody(request);
  final requested = body['chapter'];
  if (requested is! Map<String, dynamic>) {
    throw const FormatException('Falta "chapter".');
  }
  final chapter = _chapterFromRequestJson(requested);

  if (chapter.state == ChapterState.completed) {
    throw const FormatException(
      'Un capítulo se cierra desde su propia acción, no editándolo.',
    );
  }
  if (chapter.state == ChapterState.active) {
    final running = (await chapters.listFor(request.userId, campaignId))
        .where((c) => c.state == ChapterState.active && c.id != replacingId)
        .firstOrNull;
    if (running != null) {
      throw FormatException(
        'Ya hay un capítulo en marcha: «${running.name}». Cerralo antes de '
        'empezar otro.',
      );
    }
  }
  return chapter;
}

Future<Response> _listChaptersHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final all = await chapters.listFor(request.userId, campaignId);
  return _jsonOk({
    'chapters': [for (final c in all) c.toJson()],
  });
}

Future<Response> _createChapterHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final chapter = await _validChapterFromBody(
    request,
    chapters,
    campaignId,
    replacingId: null,
  );
  requireSafePathSegment(chapter.id, label: 'id de capítulo');
  final stored = await chapters.create(request.userId, campaignId, chapter);
  return _jsonOk({'chapter': stored.toJson()});
}

Future<Response> _upsertChapterHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final chapterId = requireSafePathSegment(
    request.params['chapterId']!,
    label: 'id de capítulo',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  // Editar solo lo propio: sin esto el `upsert` crearía el capítulo ajeno
  // dentro de esta cuenta, igual que ya cuida `_upsertCampaignHandler`.
  final existing = await chapters.find(request.userId, campaignId, chapterId);
  if (existing == null) return _notFound('chapter_not_found');

  final chapter = await _validChapterFromBody(
    request,
    chapters,
    campaignId,
    replacingId: chapterId,
  );
  if (chapter.id != chapterId) {
    throw const FormatException('El id del capítulo no coincide con la ruta.');
  }
  await chapters.upsert(request.userId, campaignId, chapter);
  return _jsonOk({'status': 'ok'});
}

/// Guarda solo el orden del Cuaderno de un capítulo (`Chapter.entryOrder`).
///
/// Ruta propia y no el `PUT` del capítulo por dos motivos: ese rechaza un
/// capítulo cerrado (cerrar tiene su acción, que avisa a la mesa), y ordenar
/// el Cuaderno de uno cerrado es lo más normal; y así un arrastre no reenvía
/// el capítulo entero, pisando lo que se haya editado en otra pestaña.
Future<Response> _saveEntryOrderHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final chapterId = requireSafePathSegment(
    request.params['chapterId']!,
    label: 'id de capítulo',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final existing = await chapters.find(request.userId, campaignId, chapterId);
  if (existing == null) return _notFound('chapter_not_found');
  final body = await _readJsonBody(request);
  final order = body['entryOrder'];
  if (order is! List || order.any((key) => key is! String)) {
    throw const FormatException(
      '"entryOrder" tiene que ser una lista de texto.',
    );
  }
  // Pasa por `fromJson` para limpiar igual que cualquier otro capítulo
  // (claves vacías o repetidas fuera).
  final cleaned = Chapter.fromJson({
    ...existing.toJson(),
    'entryOrder': order,
  }).entryOrder;
  await chapters.upsert(
    request.userId,
    campaignId,
    existing.copyWith(entryOrder: cleaned),
  );
  return _jsonOk({'status': 'ok'});
}

Future<Response> _deleteChapterHandler(
  Request request,
  CampaignRepository campaigns,
  ChapterRepository chapters,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final chapterId = requireSafePathSegment(
    request.params['chapterId']!,
    label: 'id de capítulo',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  await chapters.delete(request.userId, campaignId, chapterId);
  return _jsonOk({'status': 'ok'});
}

/// Le avisa al dueño de un personaje que el DM le concedió Inspiración
/// Heroica.
///
/// **No le marca nada en la ficha, y eso es el punto.** Igual que cerrar un
/// capítulo con recompensa, esto es un aviso: la Inspiración la marca el
/// jugador en su propia ficha, con el mismo botón que usa cuando se la gana
/// por un rasgo. Este handler no lee ni escribe el documento del personaje, y
/// hay una prueba que lo compara antes y después para que siga siendo así.
///
/// Es `POST` a una ruta de acción y no un `PUT` de documento por el mismo
/// motivo que `/close`: un `PUT` de edición repetiría el aviso en cada
/// guardado, y un aviso repetido es ruido en la bandeja de otra persona.
Future<Response> _grantHeroicInspirationHandler(
  Request request,
  CampaignRepository campaigns,
  EventRepository events,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final memberId = requireSafePathSegment(
    request.params['memberId']!,
    label: 'id de vínculo',
  );
  final missing = await _grantHeroicInspiration(
    campaigns,
    events,
    request.userId,
    campaignId,
    memberId,
  );
  return missing == null ? _jsonOk({'status': 'ok'}) : _notFound(missing);
}

/// Conceder Inspiración Heroica, venga de la app o del MCP: un aviso, nunca
/// una escritura en la ficha. Devuelve el código del 404 o `null`.
Future<String?> _grantHeroicInspiration(
  CampaignRepository campaigns,
  EventRepository events,
  String dmUserId,
  String campaignId,
  String memberId,
) async {
  final campaign = await campaigns.find(dmUserId, campaignId);
  if (campaign == null) return 'campaign_not_found';

  // La autorización va en la consulta: `findMember` solo resuelve el vínculo
  // si la campaña es de quien pide. Lo ajeno y lo inexistente responden igual.
  final member = await campaigns.findMember(
    dmUserId: dmUserId,
    campaignId: campaignId,
    memberId: memberId,
  );
  if (member == null) return 'character_not_found';

  await events.append(member.ownerUserId, 'heroic_inspiration_granted', {
    'characterName': member.character.name,
    'campaignName': campaign.name,
    // La ficha del dueño del aviso, para que el cliente ofrezca «Ir a la ficha»:
    // salió de un vínculo que `findMember` ya autorizó.
    'characterId': member.character.id,
  });
  return null;
}

/// Cierra un capítulo y le avisa a cada jugador de la mesa.
///
/// Tiene ruta propia y no es un `PUT` con `state: completed` justamente por
/// esto: es una acción con efecto sobre otras cuentas, y una ruta de edición
/// repetiría los avisos en cada guardado.
///
/// El aviso va al **dueño** de cada personaje vinculado y nunca al DM, que ya
/// ve la respuesta en el momento — la misma regla de todos los avisos del
/// proyecto. Lleva `grantsLevel`, `grantsGold` y `grantsItems` para que el
/// cliente redacte la línea de la recompensa; las tres son **solo texto**. Acá
/// no se sube a nadie de nivel ni se le mete una moneda en la bolsa: el nivel
/// lo toca el asistente de subida del jugador y el inventario lo escribe él.
/// Este handler es el único punto del servidor que le escribe algo a otra
/// cuenta, y lo que le escribe es un aviso en su bandeja, nunca su ficha.
///
/// El cuerpo es opcional. Sin él (el conector MCP) todos reciben los
/// mismos nombres y ningún regalo. Con `allocations` el DM reparte objetos a
/// personajes concretos: cada uno recibe solo lo suyo en la bandeja de regalos
/// (`item_grants`) y en su aviso, y **la ficha sigue sin tocarse**: el objeto
/// lo agrega el jugador cuando acepta. Todo se valida antes de escribir nada.
///
/// `grantsLevel` (bool) y `grantsGold` (int >= 0) son opcionales y, si llegan,
/// reemplazan a los del capítulo en el aviso y en el capítulo completado.
Map<String, dynamic> _chapterGrantsOf(
  CampaignMember member,
  Campaign campaign,
  Chapter chapter, {
  required bool grantsLevel,
  required int grantsGold,
}) => {
  'characterName': member.character.name,
  'campaignName': campaign.name,
  'chapterName': chapter.name,
  'grantsLevel': grantsLevel,
  'grantsGold': grantsGold,
  // Aditivo: un aviso viejo sin el campo solo no ofrece «Ir a Inventario».
  // Va al dueño de ese personaje (`member.ownerUserId`), no es un dato ajeno.
  'characterId': member.character.id,
};

/// Cierra el capítulo sin reparto por personaje: el botín de texto llega
/// igual a todos. Lo usan el cierre de la app sin reparto y el del MCP.
Future<void> _completeChapter(
  TransactionRepositories repositories,
  String dmUserId,
  Campaign campaign,
  Chapter chapter,
  List<CampaignMember> members, {
  required bool grantsLevel,
  required int grantsGold,
}) async {
  await repositories.chapters.upsert(
    dmUserId,
    campaign.id,
    // Se guarda lo que de verdad se dio, para que el Cuaderno lo muestre.
    chapter.copyWith(
      state: ChapterState.completed,
      grantsLevel: grantsLevel,
      grantsGold: grantsGold,
    ),
  );
  for (final member in members) {
    await repositories.events.append(member.ownerUserId, 'chapter_completed', {
      ..._chapterGrantsOf(
        member,
        campaign,
        chapter,
        grantsLevel: grantsLevel,
        grantsGold: grantsGold,
      ),
      'grantsItems': chapter.itemLabels,
    });
  }
}

Future<Response> _closeChapterHandler(
  Request request,
  RepositoryTransactionRunner transactions,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final chapterId = requireSafePathSegment(
    request.params['chapterId']!,
    label: 'id de capítulo',
  );
  final body = await _readOptionalJsonBody(request);
  return transactions.run((repositories) async {
    final campaign = await repositories.campaigns.find(
      request.userId,
      campaignId,
    );
    if (campaign == null) return _notFound('campaign_not_found');

    final chapter = await repositories.chapters.find(
      request.userId,
      campaignId,
      chapterId,
    );
    if (chapter == null) return _notFound('chapter_not_found');
    if (chapter.state == ChapterState.completed) {
      return _jsonOk({'status': 'ok'});
    }

    final members = await repositories.campaigns.listMembers(
      request.userId,
      campaignId,
    );
    // Se lee y se valida todo antes de la primera escritura: un 400 acá deja
    // el capítulo abierto y sin regalos (además de que la transacción vuelve
    // atrás).
    final allocations = body['allocations'] == null
        ? null
        : await _parseAllocations(
            body['allocations'],
            members: members,
            homebrew: repositories.homebrew,
            dmUserId: request.userId,
          );

    // El nivel y el oro se deciden al cerrar (cliente React) y, si llegan,
    // reemplazan a los del capítulo; sin ellos (MCP) rigen los de
    // siempre. Se validan acá, antes de la primera escritura.
    final rawLevel = body['grantsLevel'];
    final rawGold = body['grantsGold'];
    if (rawLevel != null && rawLevel is! bool) {
      throw const FormatException('"grantsLevel" debe ser un booleano.');
    }
    if (rawGold != null && (rawGold is! int || rawGold < 0)) {
      throw const FormatException(
        '"grantsGold" debe ser un entero mayor o igual a 0.',
      );
    }
    final grantsLevel = (rawLevel as bool?) ?? chapter.grantsLevel;
    final grantsGold = (rawGold as int?) ?? chapter.grantsGold;

    Map<String, dynamic> grantsOf(CampaignMember member) => _chapterGrantsOf(
      member,
      campaign,
      chapter,
      grantsLevel: grantsLevel,
      grantsGold: grantsGold,
    );

    if (allocations == null) {
      await _completeChapter(
        repositories,
        request.userId,
        campaign,
        chapter,
        members,
        grantsLevel: grantsLevel,
        grantsGold: grantsGold,
      );
      return _jsonOk({'status': 'ok'});
    }

    // El capítulo guarda la unión de lo repartido y no a quién le tocó cada
    // cosa: eso vive solo en la bandeja y en el aviso de cada jugador.
    await repositories.chapters.upsert(
      request.userId,
      campaignId,
      chapter.copyWith(
        state: ChapterState.completed,
        grantsLevel: grantsLevel,
        grantsGold: grantsGold,
        grantsItems: allocations.unionFree,
        grantsCatalog: allocations.unionCatalog,
      ),
    );
    for (final member in members) {
      final mine = allocations.byMember[member.memberId];
      final items = mine?.items ?? const <_AllocatedItem>[];
      final free = mine?.free ?? const <String>[];
      if (items.isNotEmpty) {
        await repositories.itemGrants.addAll(
          member.ownerUserId,
          member.character.id,
          campaign.name,
          chapter.name,
          [for (final item in items) item.toStoredJson()],
        );
      }
      // Un miembro sin objetos recibe el aviso igual, con su oro y su nivel.
      await repositories.events.append(
        member.ownerUserId,
        'chapter_completed',
        {
          ...grantsOf(member),
          'grantsItems': [...free, for (final item in items) item.item.label],
          if (items.isNotEmpty) 'hasGrants': true,
        },
      );
    }
    return _jsonOk({'status': 'ok'});
  });
}

// --- Combate ---
//
// El combate vive en el servidor mientras está abierto: el puntero de turno
// es lo único que la cuenta del DM y la del jugador comparten, y sin esto el
// aviso de "seguís vos" no tendría de dónde salir. Igual que una ficha, se
// guarda como documento entero (`PUT`) — no hay rutas finas de "avanzar
// turno" o "dañar monstruo" que puedan desincronizarse entre sí.

/// El combate abierto de una campaña, si lo hay.
Future<Response> _getEncounterHandler(
  Request request,
  CampaignRepository campaigns,
  EncounterRepository encounters,
  NpcRepository npcs,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final encounter = await encounters.find(request.userId, campaignId);
  if (encounter == null) return _notFound('no_active_combat');
  final current = await _restoreDeletedMonsters(
    encounter,
    npcs,
    request.userId,
  );
  return _jsonOk({'encounter': current.toJson()});
}

/// Las conversiones viejas y las pestañas desfasadas pueden seguir llevando
/// la referencia a un PNJ que ya se borró.
Future<Encounter> _restoreDeletedMonsters(
  Encounter encounter,
  NpcRepository npcs,
  String dmUserId,
) async {
  final converted = {
    for (final c in encounter.combatants)
      if (c.isConvertedMonster) c.npcId!,
  };
  if (converted.isEmpty) return encounter;
  final missing = converted.difference(await npcs.existingIds(dmUserId));
  return encounter.restoreMonsters({for (final id in missing) id: null});
}

/// Guarda el combate entero. El cliente del DM es dueño del estado; acá solo
/// se verifica que la campaña sea suya antes de guardarlo.
Future<Response> _saveEncounterHandler(
  Request request,
  CampaignRepository campaigns,
  EncounterRepository encounters,
  NpcRepository npcs,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  if (await campaigns.find(request.userId, campaignId) == null) {
    return _notFound('campaign_not_found');
  }
  final body = await _readJsonBody(request);
  final requested = body['encounter'];
  if (requested is! Map<String, dynamic>) {
    throw const FormatException('Falta "encounter".');
  }
  final Encounter encounter;
  try {
    encounter = Encounter.fromJson(requested);
  } on UnsupportedDataVersionException {
    rethrow;
  } catch (error) {
    throw FormatException('Encuentro inválido: $error');
  }
  final current = await _restoreDeletedMonsters(
    encounter,
    npcs,
    request.userId,
  );
  await encounters.save(request.userId, campaignId, current);
  return _jsonOk({'status': 'ok'});
}

/// Cierra el combate y archiva su log. Sin combate abierto no hace nada —
/// cerrar dos veces no es un error, mismo criterio que cerrar sesión.
///
/// Con `?discard=true` lo descarta **sin archivarlo**: el combate que se abrió
/// por error o se armó mal no tiene por qué figurar en el registro de la
/// campaña como si se hubiera jugado. Cualquier otro valor (o ninguno) archiva,
/// que es lo que corresponde por defecto: perder lo jugado tiene que ser una
/// decisión explícita, nunca lo que pasa si el parámetro viene mal escrito.
///
/// Al archivar, el cuerpo puede traer `deadNpcIds`: los PNJ que el DM marcó
/// como muertos. Se aplican **en la misma transacción** que el cierre, y solo
/// a los que estaban en este combate y en esta campaña — un id de otro lado se
/// ignora. Descartar no aplica nada: si el combate no se jugó, nadie murió.
Future<Response> _endEncounterHandler(
  Request request,
  CampaignRepository campaigns,
  EncounterRepository encounters,
  RepositoryTransactionRunner transactions,
  ScenarioRepository scenarios,
  ScriptRepository scripts,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final campaign = await campaigns.find(request.userId, campaignId);
  if (campaign == null) return _notFound('campaign_not_found');

  if (request.url.queryParameters['discard'] == 'true') {
    await encounters.discard(request.userId, campaignId);
    return _jsonOk({'status': 'ok'});
  }

  final body = await _readOptionalJsonBody(request);
  final requestedDead = {
    for (final id in (body['deadNpcIds'] as List? ?? const []))
      if (id is String) id,
  };
  await _closeEncounter(
    transactions,
    scenarios,
    scripts,
    request.userId,
    campaign,
    requestedDead,
  );
  return _jsonOk({'status': 'ok'});
}

/// El cierre archivado de [_endEncounterHandler], que también usa el MCP.
/// Devuelve `false` si no había combate abierto.
Future<bool> _closeEncounter(
  RepositoryTransactionRunner transactions,
  ScenarioRepository scenarios,
  ScriptRepository scripts,
  String dmUserId,
  Campaign campaign,
  Set<String> requestedDead,
) {
  final campaignId = campaign.id;
  return transactions.run<bool>((repositories) async {
    final stored = await repositories.encounters.find(
      dmUserId,
      campaignId,
      forUpdate: true,
    );
    if (stored == null) return false;
    final encounter = await _restoreDeletedMonsters(
      stored,
      repositories.npcs,
      dmUserId,
    );
    // El capítulo lo resuelve el servidor y no lo manda el cliente: el DM
    // cierra un combate, no elige dónde archivarlo.
    final active = (await repositories.chapters.listFor(
      dmUserId,
      campaignId,
    )).where((c) => c.state == ChapterState.active).firstOrNull;

    final npcIds = {
      for (final c in encounter.combatants)
        if (c.kind == CombatantKind.npc && c.npcId != null) c.npcId!,
    };
    final npcs = <String, Npc?>{
      for (final id in npcIds)
        id: (await repositories.npcs.find(dmUserId, id))?.npc,
    };
    final dead = requestedDead.intersection(npcIds);
    await repositories.npcs.markDead(dmUserId, campaignId, dead);
    // Los PG con que terminó cada PNJ que puede perderlos: el compañero
    // herido sigue herido en el próximo combate de la campaña. Entero se
    // guarda como `null` para que una subida de PG máximos no lo deje corto.
    await repositories.npcs.saveHp(dmUserId, campaignId, {
      for (final c in encounter.combatants)
        if (c.kind == CombatantKind.npc &&
            c.npcId != null &&
            c.maxHp > 0 &&
            !dead.contains(c.npcId))
          c.npcId!: c.currentHp >= c.maxHp ? null : max(0, c.currentHp),
    });
    // El lugar se busca entre los escenarios de **este** DM (el `WHERE` del
    // repositorio): un id ajeno, borrado o mal formado queda como «sin lugar»
    // y no traba el cierre. Es una lectura, fuera de la transacción.
    final scenarioId = encounter.scenarioId;
    final place = scenarioId != null && isUuid(scenarioId)
        ? await scenarios.find(dmUserId, scenarioId)
        : null;
    await repositories.encounters.close(
      dmUserId,
      campaignId,
      _buildEncounterLog(encounter, npcs, place),
      chapterId: active?.id,
      milestoneId: await _activeMilestone(
        scripts,
        dmUserId,
        campaignId,
        active?.id,
      ),
    );
    // Les avisa a quienes pelearon, para que la ficha abierta en la mesa se
    // entere de que terminó. El payload es solo quién y dónde: ni monstruos,
    // ni rondas, ni resultado, que son del Cuaderno del DM.
    final fought = {
      for (final c in encounter.combatants)
        if (c.kind == CombatantKind.player && c.memberId != null) c.memberId!,
    };
    for (final member in await repositories.campaigns.listMembers(
      dmUserId,
      campaignId,
    )) {
      if (!fought.contains(member.memberId)) continue;
      await repositories.events.append(
        member.ownerUserId,
        'encounter_finished',
        {'characterName': member.character.name, 'campaignName': campaign.name},
      );
    }
    return true;
  });
}

/// El log de un combate cerrado: solo lo que pasó del lado del DM (quiénes
/// pelearon, contra qué, de qué lado, cuántas rondas, quiénes cayeron). No
/// puede registrar quién hizo qué daño porque el servidor nunca se entera de
/// eso — cada jugador anota sus propios PG en su ficha, no el DM en el tracker.
///
/// Cada PNJ va aparte y con su `publicName` resuelto **ahora**, leyendo su
/// documento: la criatura de la que partió su bloque, que es lo único que el
/// jugador llega a ver en su lugar. Resolverlo al cerrar hace que borrar el PNJ
/// después no cambie lo que dice un combate que ya se jugó.
Map<String, dynamic> _buildEncounterLog(
  Encounter encounter,
  Map<String, Npc?> npcs,
  StoredScenario? place,
) {
  final players = [
    for (final c in encounter.combatants)
      if (c.kind == CombatantKind.player) c.name,
  ];
  final monsterGroups = <String, List<Combatant>>{};
  for (final c in encounter.combatants) {
    if (c.kind != CombatantKind.monster) continue;
    monsterGroups
        .putIfAbsent('${c.creatureId ?? c.name}|${c.side.name}', () => [])
        .add(c);
  }
  String? publicNameOf(Combatant c) {
    final npc = npcs[c.npcId];
    return npc?.sheetKind == NpcSheetKind.block ? npc!.baseCreatureName : null;
  }

  String? publicCreatureIdOf(Combatant c) {
    final npc = npcs[c.npcId];
    return npc?.sheetKind == NpcSheetKind.block ? npc!.baseCreatureId : null;
  }

  return EncounterLog(
    rounds: encounter.round,
    players: players,
    scenarioId: place?.id,
    scenarioName: place?.name,
    monsters: [
      for (final group in monsterGroups.values)
        EncounterLogMonsters(
          // «Guerrero goblin 3» vuelve a ser «Guerrero goblin»: el número lo
          // puso el tracker para distinguir copias en la mesa.
          name: group.first.name.replaceFirst(RegExp(r'\s+\d+$'), ''),
          count: group.length,
          defeated: group.where((c) => c.currentHp <= 0).length,
          side: group.first.side,
          creatureId: group.first.creatureId,
        ),
      for (final c in encounter.combatants)
        if (c.kind == CombatantKind.npc)
          EncounterLogMonsters(
            name: c.name,
            defeated: c.isDown ? 1 : 0,
            side: c.side,
            npc: true,
            publicName: publicNameOf(c),
            creatureId: publicCreatureIdOf(c),
          ),
    ],
  ).toJson();
}

/// El turno de un personaje propio, para que su ficha muestre el aviso.
///
/// Nunca revela el orden completo ni a los monstruos: [TurnStatus] es
/// deliberadamente los cuatro únicos valores que un jugador puede ver.
Future<Response> _turnHandler(
  Request request,
  CharacterRepository characters,
  EncounterRepository encounters,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de personaje',
  );
  if (!await characters.exists(request.userId, id)) {
    return _notFound('character_not_found');
  }
  final status = await encounters.turnFor(
    userId: request.userId,
    characterId: id,
  );
  return _jsonOk({'turn': status.toJson()});
}

// --- Avisos ---

Future<Response> _listEventsHandler(
  Request request,
  EventRepository events,
) async {
  final pending = await events.listUnseen(request.userId);
  return _jsonOk({
    'events': [for (final event in pending) event.toJson()],
  });
}

Future<Response> _markEventsSeenHandler(
  Request request,
  EventRepository events,
) async {
  final body = await _readJsonBody(request);
  final ids = body['ids'];
  if (ids is! List) throw const FormatException('Falta "ids".');
  // Un id mal formado no puede llegar a la consulta: Postgres lo rechazaría
  // por tipo. Se descarta acá, que además es lo que corresponde — marcar como
  // visto algo que no existe no es un error.
  final valid = [
    for (final id in ids.whereType<String>())
      if (isUuid(id)) id,
  ];
  await events.markSeen(request.userId, valid);
  return _jsonOk({'status': 'ok'});
}

Future<Response> _listHomebrewHandler(
  Request request,
  HomebrewRepository homebrew,
) async {
  final content = await homebrew.listForUser(request.userId);
  return _jsonOk({'content': content});
}

Future<Response> _importHomebrewHandler(
  Request request,
  ImportHomebrewFn importHomebrew,
) async {
  final body = await _readJsonBody(request, maxBytes: _homebrewJsonBodyBytes);
  final rawContent = body['content'];
  if (rawContent is! Map) {
    throw const FormatException('Falta "content".');
  }
  final content = parseHomebrewContent(rawContent.cast<String, dynamic>());
  final importedCount = await importHomebrew(
    userId: request.userId,
    content: content,
  );
  return _jsonOk({'importedCount': importedCount});
}

/// Guarda una entidad homebrew de [category]. El documento entero (con su
/// propio `id`) viaja en el cuerpo, igual que produce `Weapon.toJson()` y
/// afines: a este endpoint no le importa su forma interna, solo que el `id`
/// del cuerpo coincida con el de la ruta (misma garantía que
/// `_upsertCharacterHandler`).
Future<Response> _upsertHomebrewHandler(
  Request request,
  HomebrewRepository homebrew,
) async {
  final category = request.params['category']!;
  if (!homebrewCategories.contains(category)) {
    throw const FormatException('Categoría de homebrew no reconocida.');
  }
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de homebrew',
  );
  final document = await _readJsonBody(request);
  if (document['id'] != id) {
    throw const FormatException('El id del documento no coincide con la ruta.');
  }
  final validated = validateHomebrewDocument(category, document);
  await homebrew.upsert(request.userId, category, id, validated);
  return _jsonOk({'status': 'ok'});
}

Future<Response> _deleteHomebrewHandler(
  Request request,
  HomebrewRepository homebrew,
) async {
  final category = request.params['category']!;
  if (!homebrewCategories.contains(category)) {
    throw const FormatException('Categoría de homebrew no reconocida.');
  }
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de homebrew',
  );
  await homebrew.delete(request.userId, category, id);
  return _jsonOk({'status': 'ok'});
}

Future<Response> _getSettingsHandler(
  Request request,
  SettingsRepository settings,
) async {
  final document = await settings.find(request.userId);
  return _jsonOk({'settings': document});
}

Future<Response> _saveSettingsHandler(
  Request request,
  SettingsRepository settings,
) async {
  final document = await _readJsonBody(request);
  await settings.save(request.userId, document);
  return _jsonOk({'status': 'ok'});
}

/// Sirve el retrato dueño de la sesión actual. Una clave sintácticamente
/// inválida (`..`, segmentos extra) deja que el [FormatException] suba y se
/// convierta en 400 vía [errorHandlingMiddleware]; una clave válida que no
/// resuelve a un archivo propio (ajena o inexistente) responde 404, sin
/// distinguir un caso del otro.
Future<Response> _portraitHandler(
  Request request,
  PortraitBlobStore portraits,
) async {
  final key = '${request.params['characterId']}/${request.params['fileName']}';
  // `w` es el ancho en píxeles físicos en que el cliente va a dibujar el
  // retrato. Un valor que no sea un entero positivo se ignora y se sirve el
  // original, igual que uno fuera de la escalera de anchos: el medallón tiene
  // que aparecer aunque el parámetro venga mal.
  final width = int.tryParse(request.url.queryParameters['w'] ?? '');
  final blob = await portraits.read(
    userId: request.userId,
    portraitKey: key,
    width: width != null && width > 0 ? width : null,
  );
  if (blob == null) {
    return _notFound('portrait_not_found');
  }
  return Response.ok(
    blob.bytes,
    headers: {
      'content-type': blob.contentType,
      // Un retrato es inmutable: se guarda con un nombre nuevo cada vez y
      // nunca se reescribe (ver `DiskPortraitBlobStore.save`), así que la
      // clave identifica el contenido y puede cachearse sin límite. `private`
      // porque la respuesta depende de la sesión: la única caché compartida en
      // el camino es Cloudflare y un retrato no es suyo para repartir (ver
      // `webCacheControl`).
      'cache-control': 'private, max-age=31536000, immutable',
    },
  );
}

/// Borra un retrato propio. Deriva la propiedad igual que [_portraitHandler]:
/// la cuenta sale de la sesión y el almacén está partido por cuenta, así que
/// un retrato ajeno responde como inexistente (404) sin distinguir un caso del
/// otro. Una clave mal formada sube como [FormatException] y termina en 400.
///
/// No toca la ficha: soltar la clave de `portraitPaths` lo hace el cliente con
/// un guardado del documento, igual que al agregarla. Si ese guardado no llega,
/// queda una clave que no resuelve, y eso ya se tolera en todos lados (ver
/// `PortraitImage` en el cliente).
Future<Response> _deletePortraitHandler(
  Request request,
  PortraitBlobStore portraits,
) async {
  final key = '${request.params['characterId']}/${request.params['fileName']}';
  final deleted = await portraits.delete(
    userId: request.userId,
    portraitKey: key,
  );
  if (!deleted) {
    return _notFound('portrait_not_found');
  }
  return _jsonOk({'status': 'ok'});
}

/// Lista los proveedores de generación que este servidor puede ofrecer: uno
/// sin credenciales configuradas MUST NOT aparecer acá.
Response _portraitProvidersHandler(PortraitGenerationService generation) =>
    Response.ok(
      jsonEncode({
        'providers': [
          for (final provider in generation.available)
            {
              'id': provider.id,
              'name': provider.name,
              'supportsReference': provider.supportsReference,
            },
        ],
      }),
      headers: {'content-type': 'application/json'},
    );

/// Genera candidatos de retrato con el proveedor pedido. No persiste nada:
/// devuelve los bytes para que la cuenta elija uno y lo mande a
/// `POST /api/characters/<id>/portraits`. Un proveedor desconocido, sin
/// credenciales o que no admite referencia es un pedido mal formado (400,
/// vía [FormatException]); un proveedor que falla al generar es un fallo
/// propio (502) con un mensaje comprensible, no un 500 genérico.
Future<Response> _generatePortraitHandler(
  Request request,
  PortraitGenerationService generation,
  PortraitBlobStore portraits,
) async {
  final body = await _readJsonBody(
    request,
    maxBytes: _base64JsonLimit(portraits.maxBytes),
  );
  final providerId = body['providerId'];
  final prompt = body['prompt'];
  if (providerId is! String || providerId.isEmpty) {
    throw const FormatException('Falta "providerId".');
  }
  if (prompt is! String || prompt.isEmpty) {
    throw const FormatException('Falta "prompt".');
  }
  final referenceBase64 = body['referenceBase64'];
  final reference = referenceBase64 is String && referenceBase64.isNotEmpty
      ? _decodeBase64(
          referenceBase64,
          maxBytes: portraits.maxBytes,
          label: 'La imagen de referencia',
        )
      : null;
  final count = body['count'];

  try {
    final images = await generation.generate(
      providerId: providerId,
      prompt: prompt,
      reference: reference,
      count: count is int ? count : null,
    );
    return Response.ok(
      jsonEncode({
        'images': [for (final image in images) base64Encode(image)],
      }),
      headers: {'content-type': 'application/json'},
    );
  } on PortraitGenerationFailure catch (e) {
    return Response(
      502,
      body: _errorBody(e.message, e.code),
      headers: {'content-type': 'application/json'},
    );
  }
}

/// Persiste como retrato de [characterId] los bytes que la cuenta eligió: un
/// candidato generado por IA, o un archivo propio subido directamente. Es el
/// mismo camino para los dos casos, y el único que efectivamente escribe en
/// `PortraitBlobStore` (que valida tipo y tamaño, ver capacidad
/// `portrait-storage`).
Future<Response> _createPortraitHandler(
  Request request,
  PortraitBlobStore portraits,
) async {
  final characterId = request.params['characterId']!;
  final body = await _readJsonBody(
    request,
    maxBytes: _base64JsonLimit(portraits.maxBytes),
  );
  final bytesBase64 = body['bytes'];
  if (bytesBase64 is! String || bytesBase64.isEmpty) {
    throw const FormatException('Falta "bytes".');
  }
  final bytes = _decodeBase64(
    bytesBase64,
    maxBytes: portraits.maxBytes,
    label: 'La imagen',
  );
  final key = await portraits.save(
    userId: request.userId,
    characterId: characterId,
    bytes: bytes,
  );
  return Response.ok(
    jsonEncode({'key': key}),
    headers: {'content-type': 'application/json'},
  );
}

/// Importa un respaldo ZIP para la cuenta autenticada. Decodificar y validar
/// el ZIP (versión de formato, rutas internas, tamaños) ocurre antes de tocar
/// la cuenta: un respaldo inválido o de una versión futura se rechaza con 400
/// vía [FormatException] sin haber escrito nada.
Future<Response> _importHandler(
  Request request,
  ImportBackupFn importBackup,
) async {
  final body = await _readJsonBody(
    request,
    maxBytes: _base64JsonLimit(BackupBundleCodec.maxArchiveBytes),
  );
  final zipBase64 = body['bytes'];
  if (zipBase64 is! String || zipBase64.isEmpty) {
    throw const FormatException('Falta "bytes".');
  }
  final bundle = BackupBundleCodec.decode(
    _decodeBase64(
      zipBase64,
      maxBytes: BackupBundleCodec.maxArchiveBytes,
      label: 'El respaldo',
    ),
  );
  final result = await importBackup(userId: request.userId, bundle: bundle);
  return Response.ok(
    jsonEncode({
      'charactersImported': result.charactersImported,
      'portraitsImported': result.portraitsImported,
    }),
    headers: {'content-type': 'application/json'},
  );
}

/// Convierte cualquier excepción no capturada en un 500 con un cuerpo
/// genérico. El detalle real queda en el log del servidor: una API publicada
/// en internet no debe devolver trazas ni mensajes internos al cliente.
Middleware get errorHandlingMiddleware => (Handler innerHandler) {
  return (Request request) async {
    try {
      return await innerHandler(request);
    } on FormatException catch (e) {
      // Un solo código para los datos inválidos: el detalle en castellano
      // dice qué falló, y lo que el cliente traduce es «no son válidos».
      return Response(
        400,
        body: _errorBody(e.message, 'invalid_data'),
        headers: {'content-type': 'application/json'},
      );
    } on UnsupportedDataVersionException catch (e) {
      return Response(
        400,
        body: _errorBody(e.toString(), 'unsupported_version'),
        headers: {'content-type': 'application/json'},
      );
    } on HomebrewConflictException catch (e) {
      // 409: el archivo está bien; choca con lo que ya tiene la cuenta.
      return Response(
        409,
        body: _errorBody(e.message, 'homebrew_conflict'),
        headers: {'content-type': 'application/json'},
      );
    } on PayloadTooLargeException catch (e) {
      return Response(
        413,
        body: _errorBody(e.message, 'payload_too_large'),
        headers: {'content-type': 'application/json'},
      );
    } catch (e, stackTrace) {
      // ignore: avoid_print
      print(
        'Error no manejado en ${request.method} ${request.url}: '
        '$e\n$stackTrace',
      );
      return Response.internalServerError(
        body: _errorBody('Error interno del servidor.', 'internal_error'),
        headers: {'content-type': 'application/json'},
      );
    }
  };
};
