import 'dart:typed_data';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:postgres/postgres.dart';

class StoredCampaignMap {
  final CampaignMap map;

  /// Sube con cada guardado: es lo que detecta que otra pestaña ya escribió.
  final int version;

  /// Sube solo cuando cambia la imagen: es la que va en `?v=`.
  final int imageVersion;

  const StoredCampaignMap({
    required this.map,
    required this.version,
    required this.imageVersion,
  });
}

typedef CampaignMapMember = ({String memberId, String name, String classId});

/// Lo que ve un jugador: el mapa (todavía entero: la poda la hace el handler
/// con `playerView()`), de quién es y los personajes de la campaña.
class PlayerCampaignMap {
  final String dmUserId;
  final StoredCampaignMap stored;
  final List<CampaignMapMember> members;

  const PlayerCampaignMap({
    required this.dmUserId,
    required this.stored,
    required this.members,
  });
}

/// El mapa de cada campaña. Todo lo del DM filtra por `dm_user_id = quien pide`
/// **dentro del `WHERE`**: lo ajeno y lo inexistente devuelven lo mismo. Lo del
/// jugador parte de su propia fila de `campaign_members` y exige además que el
/// DM haya marcado el mapa como visible, en la misma consulta.
abstract class CampaignMapRepository {
  Future<StoredCampaignMap?> find(String dmUserId, String campaignId);

  /// Crea el mapa si no existe o le cambia la imagen. `null` si la campaña no
  /// es de [dmUserId]. Sube `version` e `image_version`, que en un mapa nuevo
  /// arrancan en la hora.
  Future<StoredCampaignMap?> saveImage(
    String dmUserId,
    String campaignId, {
    required Uint8List image,
    required CampaignMap map,
  });

  /// Reemplaza el documento si la versión guardada es [expectedVersion], y
  /// devuelve la nueva. `null` si cambió o si no existe.
  Future<int?> save(
    String dmUserId,
    String campaignId,
    CampaignMap map, {
    required int expectedVersion,
  });

  Future<Uint8List?> readImage(String dmUserId, String campaignId);

  Future<bool> delete(String dmUserId, String campaignId);

  /// `null` si está oculto, es ajeno o no existe.
  Future<PlayerCampaignMap?> findForPlayer({
    required String ownerUserId,
    required String characterId,
    required String memberId,
  });

  /// Misma autorización que [findForPlayer], incluido `shared`.
  Future<Uint8List?> readImageForPlayer({
    required String ownerUserId,
    required String characterId,
    required String memberId,
  });
}

class PostgresCampaignMapRepository implements CampaignMapRepository {
  final Session _session;

  const PostgresCampaignMapRepository(this._session);

  /// La autorización del jugador, una sola vez para el mapa y para la imagen:
  /// así no pueden terminar pidiendo cosas distintas.
  ///
  /// Se entra por el id del vínculo, que es lo que el jugador conoce: el de la
  /// campaña no le llega (`Campaign.playerView()`).
  static const _forPlayer = '''
    FROM campaign_members m
    JOIN campaign_maps cm
      ON cm.dm_user_id = m.dm_user_id AND cm.campaign_id = m.campaign_id
    WHERE m.id = @memberId
      AND m.owner_user_id = @ownerUserId
      AND m.character_id = @characterId
      AND (cm.document ->> 'shared')::boolean
  ''';

  @override
  Future<StoredCampaignMap?> find(String dmUserId, String campaignId) async {
    final rows = await _session.execute(
      Sql.named('''
        SELECT document, version, image_version FROM campaign_maps
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
      '''),
      parameters: _owner(dmUserId, campaignId),
    );
    return rows.isEmpty ? null : _stored(rows.single.toColumnMap());
  }

  @override
  Future<StoredCampaignMap?> saveImage(
    String dmUserId,
    String campaignId, {
    required Uint8List image,
    required CampaignMap map,
  }) async {
    // `SELECT … FROM campaigns` y no `VALUES`: sin una campaña propia no hay
    // fila que insertar, así que no se le puede crear un mapa a una ajena (ni
    // pisar el que tenga).
    //
    // Las versiones de un mapa nuevo arrancan en la hora y no en 1: borrar y
    // volver a subir no puede repetir una que un navegador ya tiene en caché
    // (la imagen es `immutable` por `?v=`, y el mapa se revalida por `ETag`).
    final rows = await _session.execute(
      Sql.named('''
        INSERT INTO campaign_maps
          (dm_user_id, campaign_id, document, image, version, image_version)
        SELECT dm_user_id, id, @document, @image,
               extract(epoch FROM now())::int, extract(epoch FROM now())::int
        FROM campaigns
        WHERE dm_user_id = @dmUserId AND id = @campaignId
        ON CONFLICT (dm_user_id, campaign_id) DO UPDATE
        SET document = excluded.document,
            image = excluded.image,
            version = campaign_maps.version + 1,
            image_version = campaign_maps.image_version + 1,
            updated_at = now()
        RETURNING document, version, image_version
      '''),
      parameters: {
        ..._owner(dmUserId, campaignId),
        'document': TypedValue(Type.jsonb, map.toJson()),
        'image': TypedValue(Type.byteArray, image),
      },
    );
    return rows.isEmpty ? null : _stored(rows.single.toColumnMap());
  }

  @override
  Future<int?> save(
    String dmUserId,
    String campaignId,
    CampaignMap map, {
    required int expectedVersion,
  }) async {
    final rows = await _session.execute(
      Sql.named('''
        UPDATE campaign_maps
        SET document = @document, version = version + 1, updated_at = now()
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
          AND version = @expectedVersion
        RETURNING version
      '''),
      parameters: {
        ..._owner(dmUserId, campaignId),
        'document': TypedValue(Type.jsonb, map.toJson()),
        // `bigInteger`: el número viene del cliente, y uno que no entra en 32
        // bits tiene que ser una versión vieja y no un 500.
        'expectedVersion': TypedValue(Type.bigInteger, expectedVersion),
      },
    );
    return rows.isEmpty ? null : rows.single.single as int;
  }

  @override
  Future<Uint8List?> readImage(String dmUserId, String campaignId) async {
    final rows = await _session.execute(
      Sql.named('''
        SELECT image FROM campaign_maps
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
      '''),
      parameters: _owner(dmUserId, campaignId),
    );
    return rows.isEmpty ? null : _bytes(rows.single.single);
  }

  @override
  Future<bool> delete(String dmUserId, String campaignId) async {
    final rows = await _session.execute(
      Sql.named('''
        DELETE FROM campaign_maps
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
      '''),
      parameters: _owner(dmUserId, campaignId),
    );
    return rows.affectedRows > 0;
  }

  @override
  Future<PlayerCampaignMap?> findForPlayer({
    required String ownerUserId,
    required String characterId,
    required String memberId,
  }) async {
    final rows = await _session.execute(
      Sql.named('''
        SELECT cm.dm_user_id, cm.document, cm.version, cm.image_version,
               (
                 SELECT jsonb_agg(
                          jsonb_build_object(
                            'id', other.id,
                            'name', ch.document ->> 'name',
                            'classId', COALESCE(
                              ch.document ->> 'classId',
                              ch.document -> 'classHistory' ->> 0
                            )
                          )
                          ORDER BY ch.name
                        )
                 FROM campaign_members other
                 JOIN characters ch
                   ON ch.user_id = other.owner_user_id
                  AND ch.id = other.character_id
                 WHERE other.dm_user_id = cm.dm_user_id
                   AND other.campaign_id = cm.campaign_id
               ) AS members
        $_forPlayer
      '''),
      parameters: _player(ownerUserId, characterId, memberId),
    );
    if (rows.isEmpty) return null;
    final row = rows.single.toColumnMap();
    return PlayerCampaignMap(
      dmUserId: row['dm_user_id'] as String,
      stored: _stored(row),
      members: [
        for (final member in (row['members'] as List).cast<Map>())
          (
            memberId: member['id'] as String,
            name: member['name'] as String,
            classId: member['classId'] as String,
          ),
      ],
    );
  }

  @override
  Future<Uint8List?> readImageForPlayer({
    required String ownerUserId,
    required String characterId,
    required String memberId,
  }) async {
    final rows = await _session.execute(
      Sql.named('SELECT cm.image $_forPlayer'),
      parameters: _player(ownerUserId, characterId, memberId),
    );
    return rows.isEmpty ? null : _bytes(rows.single.single);
  }

  StoredCampaignMap _stored(Map<String, dynamic> row) => StoredCampaignMap(
    map: CampaignMap.fromJson((row['document'] as Map).cast<String, dynamic>()),
    version: row['version'] as int,
    imageVersion: row['image_version'] as int,
  );

  Uint8List _bytes(Object? column) => Uint8List.fromList(column as List<int>);

  Map<String, TypedValue> _owner(String dmUserId, String campaignId) => {
    'dmUserId': TypedValue(Type.uuid, dmUserId),
    'campaignId': TypedValue(Type.text, campaignId),
  };

  Map<String, TypedValue> _player(
    String ownerUserId,
    String characterId,
    String memberId,
  ) => {
    'ownerUserId': TypedValue(Type.uuid, ownerUserId),
    'characterId': TypedValue(Type.text, characterId),
    'memberId': TypedValue(Type.uuid, memberId),
  };
}
