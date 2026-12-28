import 'dart:typed_data';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:dnd_server/src/repositories/campaign_map_repository.dart';
import 'package:dnd_server/src/repositories/campaign_repository.dart';

import 'in_memory_campaign_repository.dart';

class InMemoryCampaignMapRepository implements CampaignMapRepository {
  final InMemoryCampaignRepository campaigns;

  /// Por `(dm, campaña, mapa)`; el orden de inserción es el de creación.
  final _entries = <(String, String, String), (StoredCampaignMap, Uint8List)>{};
  var _created = 0;

  InMemoryCampaignMapRepository(this.campaigns) {
    // La clave foránea en cascada contra `campaigns`.
    campaigns.onCampaignDeleted.add(
      (dmUserId, campaignId) => _entries.removeWhere(
        (key, _) => key.$1 == dmUserId && key.$2 == campaignId,
      ),
    );
  }

  List<StoredCampaignMap> _of(String dmUserId, String campaignId) => [
    for (final entry in _entries.entries)
      if (entry.key.$1 == dmUserId && entry.key.$2 == campaignId)
        entry.value.$1,
  ];

  /// Toda escritura pasa por acá, que hace de índice único parcial.
  void _put(
    String dmUserId,
    String campaignId,
    StoredCampaignMap stored,
    Uint8List image,
  ) {
    if (stored.map.shared &&
        _of(
          dmUserId,
          campaignId,
        ).any((other) => other.id != stored.id && other.map.shared)) {
      throw StateError('Dos mapas visibles en la misma campaña.');
    }
    _entries[(dmUserId, campaignId, stored.id)] = (stored, image);
  }

  @override
  Future<List<CampaignMapSummary>> list(
    String dmUserId,
    String campaignId,
  ) async => [
    for (final stored in _of(dmUserId, campaignId))
      (
        id: stored.id,
        name: stored.name,
        shared: stored.map.shared,
        version: stored.version,
        imageVersion: stored.imageVersion,
      ),
  ];

  @override
  Future<StoredCampaignMap?> find(
    String dmUserId,
    String campaignId,
    String mapId,
  ) async => _entries[(dmUserId, campaignId, mapId)]?.$1;

  @override
  Future<StoredCampaignMap?> create(
    String dmUserId,
    String campaignId, {
    required String name,
    required Uint8List image,
    required CampaignMap map,
  }) async {
    if (await campaigns.find(dmUserId, campaignId) == null) return null;
    // Como en la base: un mapa nuevo arranca en la hora.
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final number = (++_created).toString().padLeft(12, '0');
    final stored = StoredCampaignMap(
      id: '00000000-0000-4000-8000-$number',
      name: name,
      map: map,
      version: now,
      imageVersion: now,
    );
    _put(dmUserId, campaignId, stored, image);
    return stored;
  }

  @override
  Future<StoredCampaignMap?> saveImage(
    String dmUserId,
    String campaignId,
    String mapId, {
    required Uint8List image,
    required CampaignMap map,
  }) async {
    final old = _entries[(dmUserId, campaignId, mapId)]?.$1;
    if (old == null) return null;
    final stored = StoredCampaignMap(
      id: mapId,
      name: old.name,
      map: map,
      version: old.version + 1,
      imageVersion: old.imageVersion + 1,
    );
    _put(dmUserId, campaignId, stored, image);
    return stored;
  }

  @override
  Future<int?> save(
    String dmUserId,
    String campaignId,
    String mapId,
    CampaignMap map, {
    required int expectedVersion,
  }) async {
    final entry = _entries[(dmUserId, campaignId, mapId)];
    // Antes de apagar nada: en la base la transacción se deshace entera.
    if (entry == null || entry.$1.version != expectedVersion) return null;
    if (map.shared) {
      for (final other in _of(dmUserId, campaignId)) {
        if (other.id == mapId || !other.map.shared) continue;
        _put(
          dmUserId,
          campaignId,
          StoredCampaignMap(
            id: other.id,
            name: other.name,
            map: other.map.copyWith(shared: false),
            version: other.version + 1,
            imageVersion: other.imageVersion,
          ),
          _entries[(dmUserId, campaignId, other.id)]!.$2,
        );
      }
    }
    final stored = StoredCampaignMap(
      id: mapId,
      name: entry.$1.name,
      map: map,
      version: expectedVersion + 1,
      imageVersion: entry.$1.imageVersion,
    );
    _put(dmUserId, campaignId, stored, entry.$2);
    return stored.version;
  }

  @override
  Future<bool> rename(
    String dmUserId,
    String campaignId,
    String mapId,
    String name,
  ) async {
    final entry = _entries[(dmUserId, campaignId, mapId)];
    if (entry == null) return false;
    _put(
      dmUserId,
      campaignId,
      StoredCampaignMap(
        id: mapId,
        name: name,
        map: entry.$1.map,
        version: entry.$1.version,
        imageVersion: entry.$1.imageVersion,
      ),
      entry.$2,
    );
    return true;
  }

  @override
  Future<Uint8List?> readImage(
    String dmUserId,
    String campaignId,
    String mapId,
  ) async => _entries[(dmUserId, campaignId, mapId)]?.$2;

  @override
  Future<bool> delete(String dmUserId, String campaignId, String mapId) async =>
      _entries.remove((dmUserId, campaignId, mapId)) != null;

  @override
  Future<PlayerCampaignMap?> findForPlayer({
    required String ownerUserId,
    required String characterId,
    required String memberId,
  }) async {
    final found = await _visibleTo(ownerUserId, characterId, memberId);
    if (found == null) return null;
    final (link, (stored, _)) = found;
    return PlayerCampaignMap(
      dmUserId: link.dmUserId,
      campaignId: link.campaignId,
      stored: stored,
      members: [
        for (final member in await campaigns.listMembers(
          link.dmUserId,
          link.campaignId,
        ))
          (
            memberId: member.memberId,
            name: member.character.name,
            classId: member.character.classId,
            ownerUserId: member.ownerUserId,
            characterId: member.character.id,
            portrait: campaignMapPortrait(
              member.character.portraitPaths.firstOrNull,
              member.character.portraitFrames[member
                  .character
                  .portraitPaths
                  .firstOrNull],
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
  }) async => (await _visibleTo(ownerUserId, characterId, memberId))?.$2.$2;

  /// El `WHERE` de las consultas del jugador: vínculo propio y el mapa visible
  /// de esa campaña.
  Future<(CharacterShare, (StoredCampaignMap, Uint8List))?> _visibleTo(
    String ownerUserId,
    String characterId,
    String memberId,
  ) async {
    final shares = await campaigns.listSharesForCharacter(
      ownerUserId: ownerUserId,
      characterId: characterId,
    );
    final link = shares.where((s) => s.memberId == memberId).firstOrNull;
    if (link == null) return null;
    final stored = _of(
      link.dmUserId,
      link.campaignId,
    ).where((s) => s.map.shared).firstOrNull;
    return stored == null
        ? null
        : (link, _entries[(link.dmUserId, link.campaignId, stored.id)]!);
  }
}
