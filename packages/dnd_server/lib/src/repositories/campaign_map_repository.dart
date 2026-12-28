import 'dart:typed_data';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:postgres/postgres.dart';

class StoredCampaignMap {
  /// El id y el nombre son de la fila, no del documento.
  final String id;
  final String name;
  final CampaignMap map;

  /// Sube con cada guardado: es lo que detecta que otra pestaña ya escribió.
  final int version;

  /// Sube solo cuando cambia la imagen: es la que va en `?v=`.
  final int imageVersion;

  const StoredCampaignMap({
    required this.id,
    required this.name,
    required this.map,
    required this.version,
    required this.imageVersion,
  });
}

/// Un renglón de la lista del DM: sin el documento ni la imagen.
typedef CampaignMapSummary = ({
  String id,
  String name,
  bool shared,
  int version,
  int imageVersion,
});

/// El primer retrato de un compañero: el nombre del archivo y su encuadre.
typedef CampaignMapPortrait = ({String file, List<double>? frame});

/// [ownerUserId] y [characterId] no viajan nunca al cliente: son para leer el
/// archivo del retrato desde el almacenamiento de su dueño.
typedef CampaignMapMember = ({
  String memberId,
  String name,
  String classId,
  String ownerUserId,
  String characterId,
  CampaignMapPortrait? portrait,
});

/// De lo que guarda el documento a lo que se muestra. Un encuadre torcido
/// queda en `null` y el cliente centra.
CampaignMapPortrait? campaignMapPortrait(String? key, Object? frame) =>
    key == null
    ? null
    : (file: key.split('/').last, frame: Character.normalizeFrame(frame));

/// Lo que ve un jugador: el mapa (todavía entero: la poda la hace el handler
/// con `playerView()`), de quién es y los personajes de la campaña.
class PlayerCampaignMap {
  final String dmUserId;
  final String campaignId;
  final StoredCampaignMap stored;
  final List<CampaignMapMember> members;

  const PlayerCampaignMap({
    required this.dmUserId,
    required this.campaignId,
    required this.stored,
    required this.members,
  });
}

/// Los mapas de cada campaña, de los que uno como mucho está visible. Todo lo
/// del DM filtra por `dm_user_id = quien pide` **dentro del `WHERE`**: lo ajeno
/// y lo inexistente devuelven lo mismo. Lo del jugador parte de su propia fila
/// de `campaign_members` y exige además que el DM haya marcado el mapa como
/// visible, en la misma consulta.
abstract class CampaignMapRepository {
  /// La lista de la campaña, en orden de creación.
  Future<List<CampaignMapSummary>> list(String dmUserId, String campaignId);

  Future<StoredCampaignMap?> find(
    String dmUserId,
    String campaignId,
    String mapId,
  );

  /// `null` si la campaña no es de [dmUserId]. Las versiones de un mapa nuevo
  /// arrancan en la hora.
  Future<StoredCampaignMap?> create(
    String dmUserId,
    String campaignId, {
    required String name,
    required Uint8List image,
    required CampaignMap map,
  });

  /// Cambia la imagen de uno que existe y sube `version` e `image_version`.
  /// `null` si no existe.
  Future<StoredCampaignMap?> saveImage(
    String dmUserId,
    String campaignId,
    String mapId, {
    required Uint8List image,
    required CampaignMap map,
  });

  /// Reemplaza el documento si la versión guardada es [expectedVersion], y
  /// devuelve la nueva. `null` si cambió o si no existe. Si [map] viene
  /// visible, apaga el que lo estaba en la campaña; con `null` no apaga nada.
  Future<int?> save(
    String dmUserId,
    String campaignId,
    String mapId,
    CampaignMap map, {
    required int expectedVersion,
  });

  Future<bool> rename(
    String dmUserId,
    String campaignId,
    String mapId,
    String name,
  );

  Future<Uint8List?> readImage(
    String dmUserId,
    String campaignId,
    String mapId,
  );

  Future<bool> delete(String dmUserId, String campaignId, String mapId);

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
  /// Un [Pool] y no una `Session` suelta: [save] abre su propia transacción.
  final Pool _pool;

  const PostgresCampaignMapRepository(this._pool);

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

  static const _columns = 'id, name, document, version, image_version';

  static const _oneOfMine = '''
    WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId AND id = @mapId
  ''';

  @override
  Future<List<CampaignMapSummary>> list(
    String dmUserId,
    String campaignId,
  ) async {
    final rows = await _pool.execute(
      Sql.named('''
        SELECT id, name, (document ->> 'shared')::boolean AS shared,
               version, image_version
        FROM campaign_maps
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
        ORDER BY created_at, id
      '''),
      parameters: _owner(dmUserId, campaignId),
    );
    return [
      for (final row in rows.map((r) => r.toColumnMap()))
        (
          id: row['id'] as String,
          name: row['name'] as String,
          shared: row['shared'] as bool,
          version: row['version'] as int,
          imageVersion: row['image_version'] as int,
        ),
    ];
  }

  @override
  Future<StoredCampaignMap?> find(
    String dmUserId,
    String campaignId,
    String mapId,
  ) async {
    final rows = await _pool.execute(
      Sql.named('SELECT $_columns FROM campaign_maps $_oneOfMine'),
      parameters: _one(dmUserId, campaignId, mapId),
    );
    return rows.isEmpty ? null : _stored(rows.single.toColumnMap());
  }

  @override
  Future<StoredCampaignMap?> create(
    String dmUserId,
    String campaignId, {
    required String name,
    required Uint8List image,
    required CampaignMap map,
  }) async {
    // `SELECT … FROM campaigns` y no `VALUES`: sin una campaña propia no hay
    // fila que insertar, así que no se le puede crear un mapa a una ajena.
    //
    // Las versiones de un mapa nuevo arrancan en la hora y no en 1: así no
    // repiten una que un navegador ya tiene en caché (la imagen es `immutable`
    // por `?v=`, y el mapa se revalida por `ETag`).
    final rows = await _pool.execute(
      Sql.named('''
        INSERT INTO campaign_maps
          (dm_user_id, campaign_id, id, name, document, image,
           version, image_version)
        SELECT dm_user_id, id, gen_random_uuid()::text, @name, @document, @image,
               extract(epoch FROM now())::int, extract(epoch FROM now())::int
        FROM campaigns
        WHERE dm_user_id = @dmUserId AND id = @campaignId
        RETURNING $_columns
      '''),
      parameters: {
        ..._owner(dmUserId, campaignId),
        'name': TypedValue(Type.text, name),
        'document': TypedValue(Type.jsonb, map.toJson()),
        'image': TypedValue(Type.byteArray, image),
      },
    );
    return rows.isEmpty ? null : _stored(rows.single.toColumnMap());
  }

  @override
  Future<StoredCampaignMap?> saveImage(
    String dmUserId,
    String campaignId,
    String mapId, {
    required Uint8List image,
    required CampaignMap map,
  }) async {
    final rows = await _pool.execute(
      Sql.named('''
        UPDATE campaign_maps
        SET document = @document, image = @image, version = version + 1,
            image_version = image_version + 1, updated_at = now()
        $_oneOfMine
        RETURNING $_columns
      '''),
      parameters: {
        ..._one(dmUserId, campaignId, mapId),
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
    String mapId,
    CampaignMap map, {
    required int expectedVersion,
  }) async {
    try {
      return await _saveTx(dmUserId, campaignId, mapId, map, expectedVersion);
    } on UniqueViolationException {
      // Dos pestañas prendieron dos mapas a la vez: ninguna vio el de la otra
      // al apagar, y el índice frenó a la segunda. Para ella es un guardado
      // viejo (409): relee y ve el de la mesa.
      return null;
    }
  }

  Future<int?> _saveTx(
    String dmUserId,
    String campaignId,
    String mapId,
    CampaignMap map,
    int expectedVersion,
  ) => _pool.runTx((tx) async {
    // Prender uno apaga el otro, en dos sentencias y en este orden. No en una
    // sola con CTE: Postgres revisa el índice único fila por fila y no
    // garantiza en qué orden corren las dos actualizaciones de un CTE.
    //
    // Al apagado le sube la versión: así su pestaña abierta recibe un 409 en
    // vez de volver a prenderlo.
    if (map.shared) {
      await tx.execute(
        Sql.named('''
          UPDATE campaign_maps
          SET document = jsonb_set(document, '{shared}', 'false'),
              version = version + 1, updated_at = now()
          WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
            AND id <> @mapId AND (document ->> 'shared')::boolean
        '''),
        parameters: _one(dmUserId, campaignId, mapId),
      );
    }
    final rows = await tx.execute(
      Sql.named('''
        UPDATE campaign_maps
        SET document = @document, version = version + 1, updated_at = now()
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
          AND id = @mapId AND version = @expectedVersion
        RETURNING version
      '''),
      parameters: {
        ..._one(dmUserId, campaignId, mapId),
        'document': TypedValue(Type.jsonb, map.toJson()),
        // `bigInteger`: el número viene del cliente, y uno que no entra en 32
        // bits tiene que ser una versión vieja y no un 500.
        'expectedVersion': TypedValue(Type.bigInteger, expectedVersion),
      },
    );
    if (rows.isEmpty) {
      // Un guardado que no entra no puede haber apagado al otro.
      await tx.rollback();
      return null;
    }
    return rows.single.single as int;
  });

  @override
  Future<bool> rename(
    String dmUserId,
    String campaignId,
    String mapId,
    String name,
  ) async {
    // Sin subir `version`: el nombre no está en el documento, así que no hay
    // nada que una pestaña abierta pueda pisar.
    final rows = await _pool.execute(
      Sql.named('''
        UPDATE campaign_maps SET name = @name, updated_at = now()
        $_oneOfMine
      '''),
      parameters: {
        ..._one(dmUserId, campaignId, mapId),
        'name': TypedValue(Type.text, name),
      },
    );
    return rows.affectedRows > 0;
  }

  @override
  Future<Uint8List?> readImage(
    String dmUserId,
    String campaignId,
    String mapId,
  ) async {
    final rows = await _pool.execute(
      Sql.named('SELECT image FROM campaign_maps $_oneOfMine'),
      parameters: _one(dmUserId, campaignId, mapId),
    );
    return rows.isEmpty ? null : _bytes(rows.single.single);
  }

  @override
  Future<bool> delete(String dmUserId, String campaignId, String mapId) async {
    final rows = await _pool.execute(
      Sql.named('DELETE FROM campaign_maps $_oneOfMine'),
      parameters: _one(dmUserId, campaignId, mapId),
    );
    return rows.affectedRows > 0;
  }

  @override
  Future<PlayerCampaignMap?> findForPlayer({
    required String ownerUserId,
    required String characterId,
    required String memberId,
  }) async {
    final rows = await _pool.execute(
      Sql.named('''
        SELECT cm.dm_user_id, cm.campaign_id, cm.id, cm.name,
               cm.document, cm.version, cm.image_version,
               (
                 SELECT jsonb_agg(
                          jsonb_build_object(
                            'id', other.id,
                            'name', ch.document ->> 'name',
                            'classId', COALESCE(
                              ch.document ->> 'classId',
                              ch.document -> 'classHistory' ->> 0
                            ),
                            'ownerUserId', other.owner_user_id,
                            'characterId', other.character_id,
                            'portrait', ch.document -> 'portraitPaths' ->> 0,
                            'frame', ch.document -> 'portraitFrames'
                              -> (ch.document -> 'portraitPaths' ->> 0)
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
      campaignId: row['campaign_id'] as String,
      stored: _stored(row),
      members: [
        for (final member in (row['members'] as List).cast<Map>())
          (
            memberId: member['id'] as String,
            name: member['name'] as String,
            classId: member['classId'] as String,
            ownerUserId: member['ownerUserId'] as String,
            characterId: member['characterId'] as String,
            portrait: campaignMapPortrait(
              member['portrait'] as String?,
              member['frame'],
            ),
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
    final rows = await _pool.execute(
      Sql.named('SELECT cm.image $_forPlayer'),
      parameters: _player(ownerUserId, characterId, memberId),
    );
    return rows.isEmpty ? null : _bytes(rows.single.single);
  }

  StoredCampaignMap _stored(Map<String, dynamic> row) => StoredCampaignMap(
    id: row['id'] as String,
    name: row['name'] as String,
    map: CampaignMap.fromJson((row['document'] as Map).cast<String, dynamic>()),
    version: row['version'] as int,
    imageVersion: row['image_version'] as int,
  );

  Uint8List _bytes(Object? column) => Uint8List.fromList(column as List<int>);

  Map<String, TypedValue> _owner(String dmUserId, String campaignId) => {
    'dmUserId': TypedValue(Type.uuid, dmUserId),
    'campaignId': TypedValue(Type.text, campaignId),
  };

  Map<String, TypedValue> _one(
    String dmUserId,
    String campaignId,
    String mapId,
  ) => {..._owner(dmUserId, campaignId), 'mapId': TypedValue(Type.text, mapId)};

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
