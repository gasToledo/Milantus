part of 'app.dart';

const _imageTargets = ['escenario', 'pnj', 'personaje'];

/// Cuánto vale un enlace de subida. Alcanza para que el asistente pida
/// permiso para correr el comando, y no mucho más.
const _imageUploadTtl = Duration(minutes: 10);

/// Lo que un enlace de subida autoriza: una imagen, de una cuenta, para un
/// destino.
typedef _ImageUpload = ({String userId, String target, String id});

/// Pone una imagen que trajo el asistente en un escenario, un PNJ o un
/// personaje propio. La comparten las dos entradas del MCP, la dirección
/// pública y el enlace de subida, para que no haya dos versiones de adónde va
/// cada imagen.
class _ImageLinker {
  final ScenarioRepository scenarios;
  final NpcRepository npcs;
  final CharacterRepository characters;
  final RepositoryTransactionRunner transactions;
  final PortraitBlobStore portraits;
  final ContentRepository content;

  const _ImageLinker({
    required this.scenarios,
    required this.npcs,
    required this.characters,
    required this.transactions,
    required this.portraits,
    required this.content,
  });

  static McpToolError _missing(String target) => McpToolError(switch (target) {
    'escenario' => 'Escenario no encontrado.',
    'pnj' => 'PNJ no encontrado.',
    _ => 'Personaje no encontrado.',
  });

  /// Comprueba que el destino sea de la cuenta. Devuelve la ficha donde va el
  /// retrato, o `null` si va en el escenario o en el documento del PNJ: el de
  /// un PNJ con ficha es el de su ficha, como en la app.
  Future<String?> check(String userId, String target, String id) async {
    switch (target) {
      case 'escenario':
        if (isUuid(id) && await scenarios.find(userId, id) != null) return null;
      case 'pnj':
        final npc = (await npcs.find(userId, id))?.npc;
        if (npc != null && npc.sheetKind != NpcSheetKind.character) return null;
        if (npc?.characterId case final sheetId?) return sheetId;
      default:
        if (await characters.find(userId, id) != null) return id;
    }
    throw _missing(target);
  }

  /// Guarda [image] en el destino y devuelve su nombre. Vuelve a comprobarlo:
  /// entre el pedido y la llegada de la imagen pudo borrarse.
  Future<String> link(
    String userId,
    String target,
    String id,
    Uint8List image,
  ) async {
    final sheetId = await check(userId, target, id);
    if (target == 'escenario') {
      final current = await scenarios.find(userId, id);
      if (current == null) throw _missing(target);
      final saved = await scenarios.save(
        userId,
        id,
        ScenarioDraft(
          name: current.name,
          description: current.description,
          imageChanged: true,
          image: image,
        ),
      );
      if (saved == null) throw _missing(target);
      return saved.name;
    }

    final key = await portraits.save(
      userId: userId,
      characterId: sheetId ?? id,
      bytes: image,
    );
    String? name;
    try {
      name = await transactions.run((repositories) async {
        final action = {'type': 'addPortrait', 'key': key};
        if (sheetId == null) {
          final stored = await repositories.npcs.find(userId, id);
          if (stored == null) return null;
          final npc = NpcEdits.apply(stored.npc, action);
          return await repositories.npcs.update(userId, npc) ? npc.name : null;
        }
        final sheet = target == 'pnj'
            ? await repositories.characters.findNpcSheet(userId, sheetId)
            : await repositories.characters.find(userId, sheetId);
        if (sheet == null) return null;
        final updated = SheetActions.apply(sheet, content, action).character;
        await repositories.characters.upsert(userId, updated);
        return updated.name;
      });
    } finally {
      // Sin documento que la nombre, la imagen quedaría huérfana.
      if (name == null) {
        await portraits.delete(userId: userId, portraitKey: key);
      }
    }
    if (name == null) throw _missing(target);
    return name;
  }
}

/// Recibe el archivo de un enlace de `pedir_subida_imagen`: los bytes tal
/// cual en el cuerpo. No lleva cookie ni Bearer porque lo llama `curl` desde
/// la máquina de la persona; la autorización es el token de la ruta, que salió
/// de una llamada autenticada y vale para una sola imagen y un solo destino.
Future<Response> _imageUploadHandler(
  Request request,
  PendingLogins<_ImageUpload> uploads,
  _ImageLinker images,
  Future<bool> Function(String userId) canWrite,
) async {
  // Se gasta antes de leer el cuerpo: dos subidas a la vez no entran las dos,
  // y sin un enlace válido no se lee ni un byte.
  final upload = uploads.remove(request.params['token']!);
  if (upload == null) return _notFound('image_upload_not_found');
  // Apagar el interruptor también corta los enlaces ya entregados.
  if (!await canWrite(upload.userId)) {
    return Response.forbidden(
      _errorBody(
        'La escritura del asistente está apagada en esta cuenta.',
        'assistant_write_disabled',
      ),
      headers: {'content-type': 'application/json'},
    );
  }
  final image = Uint8List.fromList(
    await _readBody(request, images.portraits.maxBytes),
  );
  if (sniffPortraitImageType(image) == null) {
    throw const FormatException(
      'El archivo no es una imagen PNG, JPEG, WebP o GIF. Pedí otro enlace '
      'para volver a intentar.',
    );
  }
  try {
    final name = await images.link(
      upload.userId,
      upload.target,
      upload.id,
      image,
    );
    return _jsonOk({'status': 'ok', 'id': upload.id, 'nombre': name});
  } on McpToolError {
    return _notFound('image_upload_not_found');
  }
}
