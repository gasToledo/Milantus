import '../data/content_repository.dart';
import '../domain/character.dart';
import '../domain/computed_sheet.dart';

/// Id de la regla opcional que enciende el Renombre; vive en
/// `Character.tableConfig.optionalRules`.
const renownRuleId = 'dragonmarked_renown';

/// Dotes que el motor no puede atar a una sola casa (o que sí, pero por otra
/// vía), y la de Siberys.
const _markOfShadow = 'mark-of-shadow';
const _greaterMarkOfShadow = 'greater-mark-of-shadow';
const _boonOfSiberys = 'boon-of-siberys';
const _aberrantMark = 'aberrant-dragonmark';
const _houseAgent = 'house-agent';

/// Las dos casas que comparten la Marca de Sombra: la elección de la fuente
/// `mark-of-shadow` solo puede ser una de ellas.
const shadowHouseIds = {'phiarlan', 'thuranni'};

/// Una fila de «De dónde sale»: de qué trasfondo o dote viene y cuánto suma.
typedef _Source = ({String kind, String id, int amount, int? level});

/// El Renombre de cada casa dragonmarcada que el personaje tiene, o una lista
/// vacía si la regla opcional está apagada.
///
/// Función pura de la ficha y el catálogo: la UI no recalcula nada. Una casa
/// aparece **solo** si el trasfondo o una dote tomada en una Mejora de
/// Característica (después del nivel 1, así que ya cuenta como «por
/// ascenso») la nombra; lo que no se puede atar a una casa sin preguntarle al
/// jugador (Agente de Casa, Marca de Sombra, Don de Siberys) no suma hasta que
/// elige, en `renown.houseChoices`.
List<HouseRenown> computeRenown(Character c, ContentRepository repo) {
  if (!c.tableConfig.optionalRules.contains(renownRuleId) ||
      repo.renownRanks.isEmpty ||
      repo.dragonmarkedHouses.isEmpty) {
    return const [];
  }
  final houses = repo.dragonmarkedHouses;
  final choices = c.renown.houseChoices;
  final sources = <String, List<_Source>>{};
  void add(String? houseId, String kind, String id, int amount, [int? level]) {
    // Una elección guardada de una casa que ya no está en el catálogo no suma.
    if (houseId == null || !houses.containsKey(houseId)) return;
    (sources[houseId] ??= []).add(
      (kind: kind, id: id, amount: amount, level: level),
    );
  }

  final background = c.backgroundId;
  final heir =
      houses.values.where((h) => h.heirBackgroundId == background).firstOrNull;
  if (heir != null) add(heir.id, 'background', background, 5);
  if (background == _houseAgent) {
    add(choices[RenownState.sourceHouseAgent], 'background', background, 3);
  }

  // Una Marca de Sombra tomada en una Mejora: la casa es la del trasfondo si el
  // personaje es heredero de Phiarlan o Thuranni, y si no la que eligió.
  final shadowChoice = choices[RenownState.sourceMarkOfShadow];
  final shadowFromHeir =
      heir != null && shadowHouseIds.contains(heir.id) ? heir.id : null;
  for (final asi in c.asiChoices) {
    final feat = asi.featId;
    if (feat == null) continue;
    final level = asi.level;
    if (feat == _boonOfSiberys) {
      add(choices[RenownState.sourceBoonOfSiberys], 'feat', feat, 3, level);
    } else if (feat == _markOfShadow) {
      add(shadowChoice, 'feat', feat, 1, level);
    } else if (feat == _greaterMarkOfShadow) {
      add(shadowFromHeir ?? shadowChoice, 'feat', feat, 2, level);
    } else {
      for (final h in houses.values) {
        if (h.markFeatId == feat && !shadowHouseIds.contains(h.id)) {
          add(h.id, 'feat', feat, 1, level);
        } else if (h.greaterMarkFeatId == feat &&
            !shadowHouseIds.contains(h.id)) {
          add(h.id, 'feat', feat, 2, level);
        }
      }
    }
  }

  final canBeAberrant = _hasFeat(c, repo, _aberrantMark);
  final ranks = repo.renownRanks.values.toList();
  final result = <HouseRenown>[];
  for (final entry in sources.entries) {
    final house = houses[entry.key]!;
    final base = entry.value.fold<int>(0, (s, e) => s + e.amount);
    final earned = c.renown.earned[house.id] ?? 0;
    final aberrantKnown =
        canBeAberrant && c.renown.aberrantKnownBy.contains(house.id);
    final total = (base + earned - (aberrantKnown ? 2 : 0)).clamp(0, 1 << 30);

    final reached = [
      for (final r in ranks)
        if (total >= r.minScore) r
    ];
    final rank = reached.lastOrNull;
    final next = ranks.where((r) => r.minScore > total).firstOrNull;
    final used = c.renown.favorsUsed[house.id] ?? 0;
    result.add(HouseRenown(
      houseId: house.id,
      name: house.name,
      sources: [
        for (final s in entry.value)
          RenownSource(
            kind: s.kind,
            id: s.id,
            name: s.kind == 'background'
                ? (repo.background(s.id)?.name ?? s.id)
                : (repo.feat(s.id)?.name ?? s.id),
            amount: s.amount,
            level: s.level,
          ),
      ],
      earned: earned,
      canBeAberrant: canBeAberrant,
      aberrantKnown: aberrantKnown,
      total: total,
      rankId: rank?.id,
      rankName: rank?.name,
      nextRankId: next?.id,
      nextRankName: next?.name,
      nextAt: next?.minScore,
      prevAt: rank?.minScore ?? 0,
      favorsUsed: used,
      favorsMax: rank == null ? 0 : total,
      overdrawn: used > total,
      gpPerDay: rank?.gpPerDay,
      lifestyle: rank?.lifestyle,
      benefits: [
        for (final r in reached)
          RenownBenefit(
            rankId: r.id,
            name: r.name,
            minScore: r.minScore,
            general: r.benefits,
            house: house.perks[r.id],
          ),
      ],
    ));
  }
  result.sort((a, b) {
    final byTotal = b.total.compareTo(a.total);
    return byTotal != 0 ? byTotal : a.name.compareTo(b.name);
  });
  return result;
}

/// Si el personaje tiene la dote por cualquier vía: la del trasfondo, las
/// elegidas al crear y las tomadas en una Mejora.
bool _hasFeat(Character c, ContentRepository repo, String featId) =>
    repo.background(c.backgroundId)?.originFeatId == featId ||
    c.featIds.contains(featId) ||
    c.asiChoices.any((a) => a.featId == featId);

/// Si el personaje tiene la Marca Aberrante, de donde sea: es lo que habilita
/// el interruptor «la casa sabe de tu marca».
bool hasAberrantMark(Character c, ContentRepository repo) =>
    _hasFeat(c, repo, _aberrantMark);

/// Las fuentes de `houseChoices` que aplican a este personaje, cada una con las
/// casas que se pueden elegir. Lo usan `choicesView` (para mostrarlas) y
/// `setRenownHouse` (para rechazar lo que no corresponde): una sola definición
/// de qué fuente aplica y a qué casas.
Map<String, List<String>> renownHouseChoiceOptions(
  Character c,
  ContentRepository repo,
) {
  final all = repo.dragonmarkedHouses.keys.toList();
  final asiFeats = {
    for (final a in c.asiChoices)
      if (a.featId != null) a.featId!,
  };
  final heir = repo.dragonmarkedHouses.values
      .where((h) => h.heirBackgroundId == c.backgroundId)
      .firstOrNull;
  // Una Marca Mayor de Sombra se resuelve sola si el trasfondo es de Phiarlan o
  // Thuranni; la menor, nunca.
  final shadowNeedsChoice = asiFeats.contains(_markOfShadow) ||
      (asiFeats.contains(_greaterMarkOfShadow) &&
          !(heir != null && shadowHouseIds.contains(heir.id)));
  return {
    if (c.backgroundId == _houseAgent) RenownState.sourceHouseAgent: all,
    if (shadowNeedsChoice)
      RenownState.sourceMarkOfShadow: [
        for (final id in all)
          if (shadowHouseIds.contains(id)) id,
      ],
    if (asiFeats.contains(_boonOfSiberys)) RenownState.sourceBoonOfSiberys: all,
  };
}

/// Si el Renombre tiene algo que mostrar o elegir en este personaje: trasfondo
/// de casa, Agente de Casa o alguna dote del cálculo tomada en una Mejora. Es
/// lo que decide si Elecciones ofrece el interruptor.
bool renownAvailable(Character c, ContentRepository repo) {
  if (repo.renownRanks.isEmpty || repo.dragonmarkedHouses.isEmpty) return false;
  final houses = repo.dragonmarkedHouses.values;
  if (c.backgroundId == _houseAgent ||
      houses.any((h) => h.heirBackgroundId == c.backgroundId)) {
    return true;
  }
  final named = {
    _markOfShadow,
    _greaterMarkOfShadow,
    _boonOfSiberys,
    for (final h in houses) ...[h.markFeatId, h.greaterMarkFeatId],
  };
  return c.asiChoices.any((a) => named.contains(a.featId));
}
