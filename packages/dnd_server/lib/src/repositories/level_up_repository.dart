import 'package:postgres/postgres.dart';

/// Una subida de nivel registrada en el Cuaderno de campaña.
///
/// No es un documento de usuario sino una fila de columnas sueltas: no lleva
/// `schemaVersion` ni `fromJson`, porque nadie la manda — la escribe el
/// servidor cuando el jugador guarda su ficha, y el cliente solo la lee.
class LevelUpLog {
  final String id;
  final String? chapterId;

  /// El hito del guion en marcha cuando se anotó. Es del DM.
  final String? milestoneId;
  final String characterName;

  /// El nivel total alcanzado con esta subida.
  final int level;

  /// La clase que ganó este nivel, y en qué nivel de esa clase quedó.
  final String classId;
  final int classLevel;
  final DateTime at;

  /// Si se guardó la ficha de antes y después: los avisos anteriores a esa
  /// foto no la tienen.
  final bool hasDetail;

  const LevelUpLog({
    required this.id,
    required this.chapterId,
    this.milestoneId,
    required this.characterName,
    required this.level,
    required this.classId,
    required this.classLevel,
    required this.at,
    this.hasDetail = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    if (chapterId != null) 'chapterId': chapterId,
    if (milestoneId != null) 'milestoneId': milestoneId,
    'characterName': characterName,
    'level': level,
    'classId': classId,
    'classLevel': classLevel,
    'at': at.toUtc().toIso8601String(),
    if (hasDetail) 'hasDetail': true,
  };
}

/// La ficha antes y después de una subida (`levelUpSnapshot` del motor).
typedef LevelUpSheets = ({
  Map<String, dynamic> before,
  Map<String, dynamic> after,
});

/// Las subidas de nivel de los personajes vinculados a una campaña, vistas
/// por su DM.
///
/// Se escribe desde el guardado de la ficha **del jugador**, o sea en la
/// campaña de otra cuenta: quien llama a [append] pasa un `dmUserId` que no es
/// el suyo, y es correcto solo porque salió de una fila de `campaign_members`
/// que ya autorizó una consulta anterior. Leer, en cambio, filtra por el DM
/// dentro del `WHERE`, como cualquier tabla de un solo dueño.
abstract class LevelUpRepository {
  Future<void> append(
    String dmUserId,
    String campaignId, {
    required String? chapterId,
    required String characterName,
    required int level,
    required String classId,
    required int classLevel,
    String? milestoneId,
    LevelUpSheets? sheets,
  });

  /// Las fichas de la subida [id], o `null` si no es de esta campaña de
  /// [dmUserId], no existe o no las guardó: los tres casos responden igual.
  Future<LevelUpSheets?> sheetsFor(
    String dmUserId,
    String campaignId,
    String id,
  );

  /// De la más nueva a la más vieja. Vacío si la campaña no es de [dmUserId],
  /// sin distinguirlo de una campaña donde nadie subió de nivel.
  Future<List<LevelUpLog>> listFor(String dmUserId, String campaignId);

  /// Mismo contrato que `EncounterRepository.assignChapter`: cuelga la subida
  /// [id] de [chapterId] solo si hoy está suelta, y `false` si no movió nada.
  Future<bool> assignChapter(
    String dmUserId,
    String campaignId,
    String id,
    String chapterId, {
    required List<String> liveChapterIds,
  });
}

class PostgresLevelUpRepository implements LevelUpRepository {
  final Session _session;

  const PostgresLevelUpRepository(this._session);

  @override
  Future<void> append(
    String dmUserId,
    String campaignId, {
    required String? chapterId,
    required String characterName,
    required int level,
    required String classId,
    required int classLevel,
    String? milestoneId,
    LevelUpSheets? sheets,
  }) async {
    await _session.execute(
      Sql.named('''
        INSERT INTO level_up_logs (dm_user_id, campaign_id, chapter_id,
                                   character_name, level, class_id,
                                   class_level, milestone_id, sheet_before,
                                   sheet_after)
        VALUES (@dmUserId, @campaignId, @chapterId, @characterName, @level,
                @classId, @classLevel, @milestoneId, @sheetBefore,
                @sheetAfter)
      '''),
      parameters: {
        'dmUserId': TypedValue(Type.uuid, dmUserId),
        'campaignId': TypedValue(Type.text, campaignId),
        'chapterId': TypedValue(Type.text, chapterId),
        'characterName': TypedValue(Type.text, characterName),
        'level': TypedValue(Type.integer, level),
        'classId': TypedValue(Type.text, classId),
        'classLevel': TypedValue(Type.integer, classLevel),
        'milestoneId': TypedValue(Type.text, milestoneId),
        'sheetBefore': TypedValue(Type.jsonb, sheets?.before),
        'sheetAfter': TypedValue(Type.jsonb, sheets?.after),
      },
    );
  }

  @override
  Future<LevelUpSheets?> sheetsFor(
    String dmUserId,
    String campaignId,
    String id,
  ) async {
    // El id es BIGINT: uno que no es número no existe, y no llega a la base.
    final number = int.tryParse(id);
    if (number == null) return null;
    final result = await _session.execute(
      Sql.named('''
        SELECT sheet_before, sheet_after
        FROM level_up_logs
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
          AND id = @id AND sheet_before IS NOT NULL
      '''),
      parameters: {
        'dmUserId': TypedValue(Type.uuid, dmUserId),
        'campaignId': TypedValue(Type.text, campaignId),
        'id': TypedValue(Type.bigInteger, number),
      },
    );
    if (result.isEmpty) return null;
    final columns = result.first.toColumnMap();
    return (
      before: (columns['sheet_before'] as Map).cast<String, dynamic>(),
      after: (columns['sheet_after'] as Map).cast<String, dynamic>(),
    );
  }

  @override
  Future<bool> assignChapter(
    String dmUserId,
    String campaignId,
    String id,
    String chapterId, {
    required List<String> liveChapterIds,
  }) async {
    // El id es BIGINT: uno que no es número no existe, y no llega a la base.
    final number = int.tryParse(id);
    if (number == null) return false;
    final result = await _session.execute(
      Sql.named('''
        UPDATE level_up_logs
        SET chapter_id = @chapterId, milestone_id = NULL
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
          AND id = @id
          AND (chapter_id IS NULL OR NOT (chapter_id = ANY(@live)))
      '''),
      parameters: {
        'dmUserId': TypedValue(Type.uuid, dmUserId),
        'campaignId': TypedValue(Type.text, campaignId),
        'id': TypedValue(Type.bigInteger, number),
        'chapterId': TypedValue(Type.text, chapterId),
        'live': TypedValue(Type.textArray, liveChapterIds),
      },
    );
    return result.affectedRows > 0;
  }

  /// El desempate por `id` no es decorativo: subir dos niveles en un mismo
  /// guardado inserta dos filas en la misma transacción, y `now()` les da la
  /// misma hora a las dos.
  @override
  Future<List<LevelUpLog>> listFor(String dmUserId, String campaignId) async {
    final result = await _session.execute(
      Sql.named('''
        SELECT id, chapter_id, milestone_id, character_name, level, class_id,
               class_level, created_at,
               sheet_before IS NOT NULL AS has_detail
        FROM level_up_logs
        WHERE dm_user_id = @dmUserId AND campaign_id = @campaignId
        ORDER BY created_at DESC, id DESC
      '''),
      parameters: {
        'dmUserId': TypedValue(Type.uuid, dmUserId),
        'campaignId': TypedValue(Type.text, campaignId),
      },
    );
    return [
      for (final columns in result.map((row) => row.toColumnMap()))
        LevelUpLog(
          id: '${columns['id']}',
          chapterId: columns['chapter_id'] as String?,
          milestoneId: columns['milestone_id'] as String?,
          characterName: columns['character_name'] as String,
          level: columns['level'] as int,
          classId: columns['class_id'] as String,
          classLevel: columns['class_level'] as int,
          at: columns['created_at'] as DateTime,
          hasDetail: columns['has_detail'] == true,
        ),
    ];
  }
}
