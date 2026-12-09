import 'package:dnd_server/src/repositories/renown_grant_repository.dart';

import 'in_memory_character_repository.dart';

/// Doble de [RenownGrantRepository] en memoria para las pruebas HTTP.
///
/// Reimplementa en Dart lo que la base hace sola: el dueño en cada consulta y
/// la clave foránea en cascada contra el personaje. El SQL real no lo ejecuta
/// ninguna prueba.
class InMemoryRenownGrantRepository implements RenownGrantRepository {
  InMemoryRenownGrantRepository(InMemoryCharacterRepository characters) {
    characters.onCharacterDeleted.add((ownerUserId, characterId) {
      _rows.removeWhere(
        (r) =>
            r.ownerUserId == ownerUserId && r.grant.characterId == characterId,
      );
    });
  }

  final List<({String ownerUserId, RenownGrant grant})> _rows = [];
  int _counter = 0;

  Object snapshot() => List.of(_rows);

  void restore(Object raw) => _rows
    ..clear()
    ..addAll(raw as List<({String ownerUserId, RenownGrant grant})>);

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
    final id =
        '00000000-0000-4000-b000-${(_counter++).toString().padLeft(12, '0')}';
    _rows.add((
      ownerUserId: ownerUserId,
      grant: RenownGrant(
        id: id,
        characterId: characterId,
        campaignName: campaignName,
        houseId: houseId,
        houseName: houseName,
        amount: amount,
        reason: reason,
        createdAt: DateTime.fromMillisecondsSinceEpoch(_counter),
      ),
    ));
    return id;
  }

  @override
  Future<List<RenownGrant>> listFor(
    String ownerUserId,
    String characterId,
  ) async => [
    for (final r in _rows)
      if (r.ownerUserId == ownerUserId && r.grant.characterId == characterId)
        r.grant,
  ];

  @override
  Future<bool> delete(String ownerUserId, String id) async {
    final before = _rows.length;
    _rows.removeWhere((r) => r.ownerUserId == ownerUserId && r.grant.id == id);
    return _rows.length < before;
  }
}
