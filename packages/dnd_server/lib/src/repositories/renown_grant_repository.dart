import 'package:postgres/postgres.dart';

/// Un aviso de renombre con una casa que el DM le mandó a un personaje y que su
/// jugador todavía no anotó ni descartó.
///
/// No es un documento de usuario (nadie lo manda tal cual): lo arma el servidor
/// con lo que validó, así que no lleva `schemaVersion`.
class RenownGrant {
  final String id;
  final String characterId;
  final String campaignName;
  final String houseId;
  final String houseName;

  /// Entero distinto de 0 en [-20, 20]: el rango de `adjustRenownEarned`.
  final int amount;
  final String reason;
  final DateTime createdAt;

  const RenownGrant({
    required this.id,
    required this.characterId,
    required this.campaignName,
    required this.houseId,
    required this.houseName,
    required this.amount,
    required this.reason,
    required this.createdAt,
  });

  Map<String, dynamic> toPublicJson() => {
    'id': id,
    'campaignName': campaignName,
    'houseId': houseId,
    'houseName': houseName,
    'amount': amount,
    'reason': reason,
  };
}

/// La bandeja de renombre avisado por un DM.
///
/// **Todo método lleva el dueño en el `WHERE`**: no existe forma de leer ni
/// tocar el aviso de otra cuenta, y lo ajeno responde igual que lo inexistente.
/// La única excepción es [add], que escribe en la cuenta del jugador: el
/// `ownerUserId` que recibe salió de una fila de `campaign_members` que una
/// consulta anterior del DM ya autorizó, nunca del pedido (`modo-dm.md`).
abstract class RenownGrantRepository {
  /// Devuelve el id de la fila nueva, que viaja en el aviso (`grantId`).
  Future<String> add(
    String ownerUserId,
    String characterId,
    String campaignName, {
    required String houseId,
    required String houseName,
    required int amount,
    required String reason,
  });

  Future<List<RenownGrant>> listFor(String ownerUserId, String characterId);

  /// Si borró algo. Un id ajeno devuelve `false`, igual que uno inexistente.
  Future<bool> delete(String ownerUserId, String id);
}

class PostgresRenownGrantRepository implements RenownGrantRepository {
  final Session _session;

  const PostgresRenownGrantRepository(this._session);

  @override
  Future<String> add(
    String ownerUserId,
    String characterId,
    String campaignName, {
    required String houseId,
    required String houseName,
    required int amount,
    required String reason,
  }) async {
    final result = await _session.execute(
      Sql.named('''
        INSERT INTO renown_grants
          (owner_user_id, character_id, campaign_name, house_id, house_name,
           amount, reason)
        VALUES (@owner, @characterId, @campaignName, @houseId, @houseName,
                @amount, @reason)
        RETURNING id
      '''),
      parameters: {
        'owner': TypedValue(Type.uuid, ownerUserId),
        'characterId': TypedValue(Type.text, characterId),
        'campaignName': TypedValue(Type.text, campaignName),
        'houseId': TypedValue(Type.text, houseId),
        'houseName': TypedValue(Type.text, houseName),
        'amount': TypedValue(Type.integer, amount),
        'reason': TypedValue(Type.text, reason),
      },
    );
    return result.first.toColumnMap()['id'] as String;
  }

  @override
  Future<List<RenownGrant>> listFor(
    String ownerUserId,
    String characterId,
  ) async {
    final result = await _session.execute(
      Sql.named('''
        SELECT id, character_id, campaign_name, house_id, house_name, amount,
               reason, created_at
        FROM renown_grants
        WHERE owner_user_id = @owner AND character_id = @characterId
        ORDER BY created_at, id
      '''),
      parameters: {
        'owner': TypedValue(Type.uuid, ownerUserId),
        'characterId': TypedValue(Type.text, characterId),
      },
    );
    return [for (final row in result) _fromRow(row.toColumnMap())];
  }

  @override
  Future<bool> delete(String ownerUserId, String id) async {
    final result = await _session.execute(
      Sql.named('''
        DELETE FROM renown_grants
        WHERE owner_user_id = @owner AND id = @id
        RETURNING id
      '''),
      parameters: {
        'owner': TypedValue(Type.uuid, ownerUserId),
        'id': TypedValue(Type.uuid, id),
      },
    );
    return result.isNotEmpty;
  }

  RenownGrant _fromRow(Map<String, dynamic> c) => RenownGrant(
    id: c['id'] as String,
    characterId: c['character_id'] as String,
    campaignName: c['campaign_name'] as String,
    houseId: c['house_id'] as String,
    houseName: c['house_name'] as String,
    amount: c['amount'] as int,
    reason: c['reason'] as String,
    createdAt: c['created_at'] as DateTime,
  );
}
