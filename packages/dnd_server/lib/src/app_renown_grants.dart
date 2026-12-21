part of 'app.dart';

// --- Aviso de renombre desde la Mesa, y la bandeja del jugador ---
//
// El DM le avisa a un personaje de su mesa que ganó (o perdió) renombre con una
// casa dragonmarcada, pero **no escribe la ficha**: deja una fila en la bandeja
// del jugador (`renown_grants`) y un aviso `renown_granted`. El número lo suma
// el jugador, con su sesión, con la acción `adjustRenownEarned` del motor. Es el
// molde de «Dar objeto» (`app_item_grants.dart`) y de la Inspiración Heroica.

/// El tope de un aviso: el mismo que acepta `adjustRenownEarned`.
const _maxRenownAmount = 20;

/// El DM avisa renombre a un personaje de la mesa. La autorización es la de
/// Inspiración Heroica: `campaigns.find` y `findMember` con la cuenta de quien
/// pide, y lo ajeno responde como lo inexistente. **No lee ni escribe el
/// documento del personaje**: la casa y el número viajan en el pedido y el
/// jugador los vuelve a validar contra su ficha al anotarlos.
Future<Response> _grantRenownHandler(
  Request request,
  RepositoryTransactionRunner transactions,
) async {
  final campaignId = requireSafePathSegment(
    request.params['id']!,
    label: 'id de campaña',
  );
  final memberId = requireSafePathSegment(
    request.params['memberId']!,
    label: 'id de vínculo',
  );
  final body = await _readOptionalJsonBody(request);
  final missing = await _grantRenown(
    transactions,
    request.userId,
    campaignId,
    memberId,
    body,
  );
  return missing == null ? _jsonOk({'status': 'ok'}) : _notFound(missing);
}

/// Dar o quitar renombre con una casa, venga de la app o del MCP. Devuelve el
/// código del 404 si la campaña o el vínculo no son de [dmUserId], o `null`.
Future<String?> _grantRenown(
  RepositoryTransactionRunner transactions,
  String dmUserId,
  String campaignId,
  String memberId,
  Map<String, dynamic> body,
) async {
  final houseId = body['houseId'];
  if (houseId is! String) {
    throw const FormatException('"houseId" debe ser texto.');
  }
  requireSafePathSegment(houseId, label: 'id de casa');
  final houseName = body['houseName'];
  if (houseName is! String ||
      houseName.trim().isEmpty ||
      houseName.trim().length > 80) {
    throw const FormatException(
      '"houseName" debe ser un texto de 1 a 80 caracteres.',
    );
  }
  final amount = body['amount'];
  if (amount is! int || amount == 0 || amount.abs() > _maxRenownAmount) {
    throw const FormatException(
      '"amount" debe ser un entero distinto de 0 entre -20 y 20.',
    );
  }
  final rawReason = body['reason'];
  if (rawReason != null && rawReason is! String) {
    throw const FormatException('"reason" debe ser texto.');
  }
  final reason = (rawReason as String? ?? '').trim();
  if (reason.length > 200) {
    throw const FormatException('"reason" admite hasta 200 caracteres.');
  }

  return transactions.run((repositories) async {
    final campaign = await repositories.campaigns.find(dmUserId, campaignId);
    if (campaign == null) return 'campaign_not_found';
    // La autorización va en la consulta: `findMember` solo resuelve el vínculo
    // si la campaña es de quien pide.
    final member = await repositories.campaigns.findMember(
      dmUserId: dmUserId,
      campaignId: campaignId,
      memberId: memberId,
    );
    if (member == null) return 'character_not_found';

    final grantId = await repositories.renownGrants.add(
      member.ownerUserId,
      member.character.id,
      campaign.name,
      houseId: houseId,
      houseName: houseName.trim(),
      amount: amount,
      reason: reason,
    );
    await repositories.events.append(member.ownerUserId, 'renown_granted', {
      'characterName': member.character.name,
      'campaignName': campaign.name,
      // Los ids salieron de un vínculo que `findMember` ya autorizó (ver
      // Inspiración Heroica): son de la ficha y la bandeja del dueño del aviso.
      'characterId': member.character.id,
      'grantId': grantId,
      'houseId': houseId,
      'houseName': houseName.trim(),
      'amount': amount,
      'reason': reason,
    });
    return null;
  });
}

Future<Response> _listRenownGrantsHandler(
  Request request,
  CharacterRepository characters,
  RenownGrantRepository renownGrants,
) async {
  final id = requireSafePathSegment(
    request.params['id']!,
    label: 'id de personaje',
  );
  if (!await characters.exists(request.userId, id)) {
    return _notFound('character_not_found');
  }
  final grants = await renownGrants.listFor(request.userId, id);
  return _jsonOk({
    'grants': [for (final g in grants) g.toPublicJson()],
  });
}

Future<Response> _resolveRenownGrantHandler(
  Request request,
  RenownGrantRepository renownGrants,
) async {
  final id = request.params['id']!;
  if (!isUuid(id) || !await renownGrants.delete(request.userId, id)) {
    return _notFound('renown_grant_not_found');
  }
  return _jsonOk({'status': 'ok'});
}
