import 'dart:typed_data';

import 'package:dnd_engine/dnd_engine.dart';
import 'package:dnd_server/src/repositories/campaign_map_repository.dart';
import 'package:dnd_server/src/repositories/campaign_repository.dart';

import 'in_memory_campaign_repository.dart';

class InMemoryCampaignMapRepository implements CampaignMapRepository {
  final InMemoryCampaignRepository campaigns;
  final _entries = <(String, String), (StoredCampaignMap, Uint8List)>{};

  InMemoryCampaignMapRepository(this.campaigns) {
    // La clave foránea en cascada contra `campaigns`.
    campaigns.onCampaignDeleted.add(
      (dmUserId, campaignId) => _entries.remove((dmUserId, campaignId)),
    );
  }

  @override
  Future<StoredCampaignMap?> find(String dmUserId, String campaignId) async =>
      _entries[(dmUserId, campaignId)]?.$1;

  @override
  Future<StoredCampaignMap?> saveImage(
    String dmUserId,
    String campaignId, {
    required Uint8List image,
    required CampaignMap map,
  }) async {
    if (await campaigns.find(dmUserId, campaignId) == null) return null;
    final old = _entries[(dmUserId, campaignId)]?.$1;
    // Como en la base: un mapa nuevo arranca en la hora.
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final stored = StoredCampaignMap(
      map: map,
      version: old == null ? now : old.version + 1,
      imageVersion: old == null ? now : old.imageVersion + 1,
    );
    _entries[(dmUserId, campaignId)] = (stored, image);
    return stored;
  }

  @override
  Future<int?> save(
    String dmUserId,
    String campaignId,
    CampaignMap map, {
    required int expectedVersion,
  }) async {
    final entry = _entries[(dmUserId, campaignId)];
    if (entry == null || entry.$1.version != expectedVersion) return null;
    final stored = StoredCampaignMap(
      map: map,
      version: expectedVersion + 1,
      imageVersion: entry.$1.imageVersion,
    );
    _entries[(dmUserId, campaignId)] = (stored, entry.$2);
    return stored.version;
  }

  @override
  Future<Uint8List?> readImage(String dmUserId, String campaignId) async =>
      _entries[(dmUserId, campaignId)]?.$2;

  @override
  Future<bool> delete(String dmUserId, String campaignId) async =>
      _entries.remove((dmUserId, campaignId)) != null;

  @override
  Future<PlayerCampaignMap?> findForPlayer({
    required String ownerUserId,
    required String characterId,
    required String memberId,
  }) async {
    final link = await _linkFor(ownerUserId, characterId, memberId);
    if (link == null) return null;
    return PlayerCampaignMap(
      dmUserId: link.dmUserId,
      stored: _entries[(link.dmUserId, link.campaignId)]!.$1,
      members: [
        for (final member in await campaigns.listMembers(
          link.dmUserId,
          link.campaignId,
        ))
          (
            memberId: member.memberId,
            name: member.character.name,
            classId: member.character.classId,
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
    final link = await _linkFor(ownerUserId, characterId, memberId);
    return link == null ? null : _entries[(link.dmUserId, link.campaignId)]!.$2;
  }

  /// El `WHERE` de las consultas del jugador: vínculo propio y mapa visible.
  Future<CharacterShare?> _linkFor(
    String ownerUserId,
    String characterId,
    String memberId,
  ) async {
    final shares = await campaigns.listSharesForCharacter(
      ownerUserId: ownerUserId,
      characterId: characterId,
    );
    return shares
        .where(
          (s) =>
              s.memberId == memberId &&
              (_entries[(s.dmUserId, s.campaignId)]?.$1.map.shared ?? false),
        )
        .firstOrNull;
  }
}
