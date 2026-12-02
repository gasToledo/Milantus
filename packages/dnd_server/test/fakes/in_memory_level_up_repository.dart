import 'package:dnd_server/src/repositories/level_up_repository.dart';

import 'in_memory_campaign_repository.dart';

/// Doble de [LevelUpRepository] en memoria para las pruebas HTTP.
class InMemoryLevelUpRepository implements LevelUpRepository {
  InMemoryLevelUpRepository(InMemoryCampaignRepository campaigns) {
    // Reproduce la clave foránea en cascada de la campaña. Borrar un capítulo
    // no toca nada, igual que en la base: no hay foránea hacia `chapters`.
    campaigns.onCampaignDeleted.add((dmUserId, campaignId) {
      _rows.removeWhere(
        (r) => r.dmUserId == dmUserId && r.campaignId == campaignId,
      );
    });
  }

  final List<({String dmUserId, String campaignId, LevelUpLog log})> _rows = [];

  /// Las fichas por id de fila: en la base son columnas de la misma fila, y acá
  /// van aparte para que mover una entrada de capítulo no tenga que copiarlas.
  final Map<String, LevelUpSheets> _sheets = {};

  /// Como la secuencia real: un rollback no devuelve los ids que gastó.
  int _nextId = 0;

  Object snapshot() => List.of(_rows);

  void restore(Object raw) => _rows
    ..clear()
    ..addAll(
      raw as List<({String dmUserId, String campaignId, LevelUpLog log})>,
    );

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
    final id = '${++_nextId}';
    if (sheets != null) _sheets[id] = sheets;
    _rows.add((
      dmUserId: dmUserId,
      campaignId: campaignId,
      log: LevelUpLog(
        id: id,
        chapterId: chapterId,
        milestoneId: milestoneId,
        characterName: characterName,
        level: level,
        classId: classId,
        classLevel: classLevel,
        at: DateTime.now().toUtc(),
        hasDetail: sheets != null,
      ),
    ));
  }

  /// Reproduce el `WHERE` real: el dueño, la campaña y que hoy esté suelta.
  @override
  Future<bool> assignChapter(
    String dmUserId,
    String campaignId,
    String id,
    String chapterId, {
    required List<String> liveChapterIds,
  }) async {
    final index = _rows.indexWhere(
      (r) =>
          r.dmUserId == dmUserId &&
          r.campaignId == campaignId &&
          r.log.id == id &&
          (r.log.chapterId == null ||
              !liveChapterIds.contains(r.log.chapterId)),
    );
    if (index < 0) return false;
    final r = _rows[index];
    _rows[index] = (
      dmUserId: r.dmUserId,
      campaignId: r.campaignId,
      log: LevelUpLog(
        id: r.log.id,
        chapterId: chapterId,
        characterName: r.log.characterName,
        level: r.log.level,
        classId: r.log.classId,
        classLevel: r.log.classLevel,
        at: r.log.at,
        hasDetail: r.log.hasDetail,
      ),
    );
    return true;
  }

  /// Reproduce el `WHERE` real: el dueño, la campaña y que tenga la foto.
  @override
  Future<LevelUpSheets?> sheetsFor(
    String dmUserId,
    String campaignId,
    String id,
  ) async =>
      _rows.any(
        (r) =>
            r.dmUserId == dmUserId &&
            r.campaignId == campaignId &&
            r.log.id == id,
      )
      ? _sheets[id]
      : null;

  /// Del más nuevo al más viejo: el orden de alta invertido reproduce el
  /// `ORDER BY created_at DESC, id DESC` real sin depender del reloj.
  @override
  Future<List<LevelUpLog>> listFor(String dmUserId, String campaignId) async =>
      [
        for (final r in _rows.reversed)
          if (r.dmUserId == dmUserId && r.campaignId == campaignId) r.log,
      ];
}
