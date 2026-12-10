import 'dart:math';
import '../domain/content_language.dart';

import '../data/content_repository.dart';
import '../domain/ability.dart';
import '../domain/character.dart';
import '../domain/computed_sheet.dart';
import '../domain/content.dart';
import '../domain/content_source.dart';
import '../domain/creature.dart';
import '../domain/effects.dart';
import '../domain/language.dart';
import '../domain/name_sort.dart';
import '../domain/proficiency_labels.dart';
import '../domain/skill.dart';
import '../domain/spell_slots.dart';
import 'combat_ops.dart';
import 'inventory_ops.dart';
import 'renown.dart';
import 'sheet_builder.dart';

/// Toma un [Character] con elecciones resueltas + el [ContentRepository] y
/// produce la ficha derivada. Es el corazón del motor dirigido por datos: toda
/// la lógica de cálculo vive aquí; el contenido solo aporta datos y efectos.
class CharacterCompiler {
  final ContentRepository repo;
  const CharacterCompiler(this.repo);

  ItemChoiceSlot _itemChoiceSlot(
    ItemChoiceEffect effect,
    Character character,
    int sourceLevel,
  ) {
    final eligible = <String>{
      for (final option in effect.options)
        if (option.minLevel <= sourceLevel && repo.item(option.itemId) != null)
          option.itemId,
    };

    // EFA permite además planes abiertos por categoría. Se resuelven contra el
    // catálogo real para que agregar contenido no obligue a duplicar cientos de
    // IDs dentro de la clase. Los bloques de rareza variable no califican como
    // una rareza concreta, aunque su registro de catálogo conserve una rareza
    // de presentación.
    if (effect.groupId == 'artificer-magic-item-plans') {
      // Se filtra primero y se ordena lo que queda: ordenar el catálogo entero
      // de objetos en cada compilación para quedarse con un recorte era trabajo
      // tirado, y la ficha se compila muchas veces por pantalla.
      final plans = sortedByName(
        repo.items.values.where((item) {
          // Datos del catálogo y no la descripción, que se traduce: ver
          // `Item.magicTraitsFrom`.
          final potionOrScroll =
              item.magicItemType == 'potion' || item.magicItemType == 'scroll';
          final wondrous = item.magicItemType == 'wondrous';
          return !item.cursed &&
              !item.variableRarity &&
              (sourceLevel >= 2 && item.rarity == 'common' && !potionOrScroll ||
                  sourceLevel >= 10 && item.rarity == 'uncommon' && wondrous ||
                  sourceLevel >= 14 && item.rarity == 'rare' && wondrous);
        }),
        (item) => item.name,
      );
      eligible.addAll([for (final item in plans) item.id]);
    }

    return ItemChoiceSlot(
      groupId: effect.groupId,
      name: effect.name,
      count: effect.countAt(sourceLevel),
      maxActive: artificerReplicasAtLevel(sourceLevel),
      replaceable: effect.replaceable,
      optionItemIds: eligible.toList(),
      chosenItemIds: character.magicItemChoices
          .where(eligible.contains)
          .take(effect.countAt(sourceLevel))
          .toList(),
    );
  }

  ComputedSheet compile(Character c) {
    final race = repo.race(c.raceId);
    final classLevels = <String, int>{};
    for (final classId in c.classHistory) {
      classLevels[classId] = (classLevels[classId] ?? 0) + 1;
    }
    if (classLevels.isEmpty) classLevels[c.classId] = c.level;
    final initialClassId = c.classHistory.firstOrNull ?? c.classId;
    final initialClass = repo.characterClass(initialClassId);
    final multipleClasses = classLevels.length > 1;
    final totalLevel = c.totalLevel;
    final hitDiceBySize = <int, int>{};
    for (final entry in classLevels.entries) {
      final hitDie = repo.characterClass(entry.key)?.hitDie;
      if (hitDie != null) {
        hitDiceBySize[hitDie] = (hitDiceBySize[hitDie] ?? 0) + entry.value;
      }
    }
    final background = repo.background(c.backgroundId);

    final builder = SheetBuilder(
      baseScores: {
        for (final a in Ability.values) a: c.assignedScores[a] ?? 10,
      },
      level: totalLevel,
    );
    final proficiencySources =
        <({String id, String name, List<Effect> effects})>[];

    // Desenvuelve los [LeveledEffect] que no llegan al nivel del personaje y
    // deja el resto plano. Se hace **antes** de repartir, no dentro del
    // builder: `proficiencySources` alimenta las pasadas de competencias,
    // Pericia y elección de conjuros, que hacen `whereType<...>()`. Con el
    // envoltorio puesto, una de esas elecciones escalonada por nivel sería
    // invisible para ellas y el defecto entraría en verde.
    // Con armadura puesta (el escudo no cuenta): lo que la Armadura Arcana da
    // solo mientras se la lleva se desenvuelve acá, con los escalonados.
    final wearingArmor = c.inventory.any((e) =>
        InventoryOps.isEquipped(c, e, repo) &&
        switch (InventoryOps.resolve(e, repo).armor) {
          final a? => a.category != 'shield',
          null => false,
        });
    List<Effect> flatten(List<Effect> effects, int sourceLevel) => [
          for (final e in effects)
            if (e is LeveledEffect)
              ...(sourceLevel >= e.minLevel
                  ? flatten(e.effects, sourceLevel)
                  : const <Effect>[])
            else if (e is WhileArmoredEffect)
              ...(wearingArmor
                  ? flatten(e.effects, sourceLevel)
                  : const <Effect>[])
            else
              e,
        ];

    void applySource(
      String id,
      String name,
      List<Effect> effects, {
      Ability? spellAbilityOverride,
      String? sourceClassId,
      int? sourceLevel,
    }) {
      final flat = flatten(effects, sourceLevel ?? totalLevel);
      builder.applyAll(
        flat,
        spellAbilityOverride: spellAbilityOverride,
        sourceName: name,
        sourceClassId: sourceClassId,
        sourceLevel: sourceLevel,
      );
      proficiencySources.add((id: id, name: name, effects: flat));
    }

    if (race != null) builder.speed = race.speed;

    // Bonos de característica explícitos (trasfondo 2024 + ASI). No vienen de
    // un efecto, así que el nombre de la fuente se arma acá: es el único lugar
    // que sabe de qué trasfondo o de qué nivel salieron.
    final backgroundWord = localized('Trasfondo', 'Background');
    final backgroundLabel = background == null
        ? backgroundWord
        : '$backgroundWord: ${background.name}';
    c.backgroundAbilityBonuses.forEach(
      (a, amount) =>
          builder.addAbilityBonus(a, amount, source: backgroundLabel),
    );
    for (final asi in c.asiChoices) {
      final asiClassId = asi.classId ?? initialClassId;
      final asiClass = repo.characterClass(asiClassId);
      if (asiClass == null || !asiClass.asiLevels.contains(asi.level)) {
        continue;
      }
      asi.abilityIncreases.forEach(
        (a, amount) => builder.addAbilityBonus(a, amount,
            source: localized(
              'Mejora de nivel ${asi.level}',
              'Level ${asi.level} improvement',
            )),
      );
    }

    // Efectos de raza, clase (por nivel), trasfondo y dotes.
    if (race != null) {
      applySource(
        'race:' + race.id,
        race.name,
        race.effects,
        spellAbilityOverride: c.speciesSpellcastingAbility,
      );
    }

    // Rasgos del linaje de especie (si se eligió y pertenece a esta especie),
    // por nivel: igual que las subclases, pueden crecer con el personaje.
    final lineage = c.lineageId == null ? null : repo.lineage(c.lineageId!);
    if (lineage != null && lineage.raceId == c.raceId) {
      for (final f in lineage.featuresUpTo(totalLevel)) {
        applySource(
          'lineage:' +
              lineage.id +
              ':' +
              lineage.features.indexOf(f).toString(),
          f.name,
          f.effects,
          spellAbilityOverride: c.speciesSpellcastingAbility,
        );
      }
    }

    for (final entry in classLevels.entries) {
      final classId = entry.key;
      final classLevel = entry.value;
      final classDefinition = repo.characterClass(classId);
      if (classDefinition == null) continue;
      final sourceClassId = multipleClasses ? classId : null;
      for (final f in classDefinition.featuresUpTo(classLevel)) {
        applySource(
          'class:' +
              classId +
              ':' +
              classDefinition.features.indexOf(f).toString(),
          f.name,
          f.effects,
          sourceClassId: sourceClassId,
          sourceLevel: classLevel,
        );
      }

      final subclassId = c.subclassForClass(classId) ??
          (classId == c.classId ? c.subclassId : null);
      final subclass = subclassId == null ? null : repo.subclass(subclassId);
      if (subclass != null && subclass.classId == classId) {
        for (final f in subclass.featuresUpTo(classLevel)) {
          applySource(
            'subclass:' +
                subclass.id +
                ':' +
                subclass.features.indexOf(f).toString(),
            f.name,
            f.effects,
            sourceClassId: sourceClassId,
            sourceLevel: classLevel,
          );
        }
      }

      // Las salvaciones y competencias completas solo pertenecen a la clase
      // inicial. Las clases posteriores usan el bloque parcial de multiclase.
      if (classId == initialClassId) {
        builder.saveProficiencies.addAll(classDefinition.savingThrows);
        builder.armorProficiencies.addAll(classDefinition.armorProficiencies);
        builder.weaponProficiencies.addAll(classDefinition.weaponProficiencies);
      } else if (classDefinition.multiclass case final rules?) {
        builder.armorProficiencies.addAll(rules.armorProficiencies);
        builder.weaponProficiencies.addAll(rules.weaponProficiencies);
        builder.toolProficiencies.addAll(rules.toolProficiencies);
        if (rules.skillChoiceCount > 0 ||
            rules.instrumentProficiencies.isNotEmpty) {
          if (rules.skillChoiceCount > 0) {
            proficiencySources.add((
              id: 'multiclass:$classId:skills',
              name: localized(
                '${classDefinition.name} (multiclase)',
                '${classDefinition.name} (multiclass)',
              ),
              effects: <Effect>[
                ProficiencyChoiceEffect(
                  groupId: 'class:$classId:multiclass-skills',
                  name: localized(
                    'Habilidad de ${classDefinition.name}',
                    '${classDefinition.name} skill',
                  ),
                  count: rules.skillChoiceCount,
                  skills: rules.skillChoiceFrom,
                ),
              ],
            ));
          }
          if (rules.instrumentProficiencies.isNotEmpty) {
            proficiencySources.add((
              id: 'multiclass:$classId:instruments',
              name: localized(
                '${classDefinition.name} (multiclase)',
                '${classDefinition.name} (multiclass)',
              ),
              effects: <Effect>[
                ProficiencyChoiceEffect(
                  groupId: 'class:$classId:multiclass-instruments',
                  name: localized(
                    'Instrumento de ${classDefinition.name}',
                    '${classDefinition.name} instrument',
                  ),
                  count: rules.instrumentProficiencies.length,
                  includeSkills: false,
                  tools: rules.instrumentProficiencies,
                ),
              ],
            ));
          }
        }
      }
    }
    if (background != null) {
      applySource(
          'background:' + background.id, background.name, background.effects);
      builder.skillProficiencies.addAll(background.skillProficiencies);
      for (final tool in background.toolProficiencies) {
        if (const {
          'artisans-tools',
          'gaming-set',
          'musical-instrument',
        }.contains(tool)) {
          proficiencySources.add((
            id: 'background:' + background.id + ':' + tool,
            name: background.name,
            effects: <Effect>[
              ProficiencyChoiceEffect(
                count: 1,
                includeSkills: false,
                tools: [tool],
              ),
            ],
          ));
        } else {
          builder.toolProficiencies.add(tool);
        }
      }
    }

    // Dotes: la de origen del trasfondo + las elegidas + estilo de combate.
    //
    // Una dote se toma una sola vez salvo que sea repetible (PHB, cap. 5). Un
    // personaje puede tenerla por dos vías sin que nadie lo haya buscado —el
    // trasfondo concede una dote de origen y el Humano otra—, así que la
    // repetición se descarta en vez de aplicar los efectos dos veces. La
    // validación sigue avisando aparte con `feat_duplicate`.
    final featIds = <String?>[
      background?.originFeatId,
      ...c.featIds,
      // Las elecciones abiertas (Estilo de Combate, Invocaciones) son dotes:
      // sus efectos se aplican por el mismo camino que el resto.
      ...c.chosenFeatureOptionIds,
    ];
    final appliedOnce = <String>{};
    final featSourceCounts = <String, int>{};
    String? featSourceClassId(String id) {
      if (!multipleClasses) return null;
      return c.classFeatureChoices.entries
          .where(
            (entry) =>
                entry.value.values.any((choices) => choices.contains(id)),
          )
          .map((entry) => entry.key)
          .firstOrNull;
    }

    for (final id in featIds) {
      if (id == null) continue;
      final feat = repo.feat(id);
      if (feat == null) continue;
      if (!feat.repeatable && !appliedOnce.add(id)) continue;
      final occurrence = featSourceCounts.update(
        feat.id,
        (count) => count + 1,
        ifAbsent: () => 0,
      );
      applySource(
        'feat:' +
            feat.id +
            (feat.repeatable ? ':' + occurrence.toString() : ''),
        feat.name,
        [
          // El +1 fijo de una dote es «hasta un máximo de 20» (PHB 2024,
          // cap. 5): lo que pasaría de 20 se pierde. Sin esto, tomar Actor con
          // CAR 20 dejaba 21. Solo se miran los efectos de primer nivel: es
          // donde el catálogo declara ese +1, y un don épico (techo 30) no va
          // por acá sino por `AbilityScoreChoiceEffect`.
          for (final e in feat.effects)
            if (e case AbilityScoreBonusEffect(:final ability, :final amount)
                when amount > 0) ...[
              if (cappedFeatIncrease(amount, builder.naturalScore(ability))
                  case final capped when capped > 0)
                AbilityScoreBonusEffect(ability: ability, amount: capped),
            ] else
              e,
          // «Rasgos y dotes» lista los pasivos. Las dotes del catálogo traen
          // el suyo, pero una homebrew armada en el formulario tiene solo
          // efectos mecánicos: se aplicaba y no aparecía en ninguna parte
          // de la ficha. Sin pasivo propio, la dote se presenta con su nombre
          // y su descripción.
          if (!feat.effects.any((e) => e is PassiveTraitEffect))
            PassiveTraitEffect(name: feat.name, description: feat.description),
        ],
        // Iniciado en la Magia deja elegir INT, SAB o CAR al tomar la dote.
        // Sin elección, manda la que declare el contenido.
        spellAbilityOverride: c.featSpellcastingAbilities[feat.id],
        sourceClassId: featSourceClassId(feat.id),
      );
    }

    // Bonos a la característica que el personaje eligió para una dote (Marca
    // Dracónica Potente sube la de su marca). Va acá, después del loop de
    // dotes y antes de calcular las puntuaciones finales.
    for (final (:effect, :source) in builder.abilityBonusesFromFeatChoice) {
      final elegida = featIds
          .whereType<String>()
          .where((id) => repo.feat(id)?.category == effect.featCategory)
          .map((id) => c.featSpellcastingAbilities[id])
          .whereType<Ability>()
          .firstOrNull;
      if (elegida != null) {
        builder.addAbilityBonus(elegida, effect.amount, source: source);
      }
    }

    // Objetos como fuente de efectos: la capa de protección, el anillo de
    // resistencia. Va acá, después de las dotes y antes de que se cierren las
    // puntuaciones y se calcule la CA.
    //
    // Un objeto solo aporta si lo llevás puesto y, cuando lo exige, si está
    // sintonizado. Pasar del límite de tres no recorta nada: el patrón del
    // motor es avisar sin bloquear, y la validación emite
    // `attunement_over_limit`.
    for (final entry in c.inventory) {
      final item = repo.item(entry.itemId);
      if (item == null || item.effects.isEmpty) continue;
      if (!InventoryOps.isEquipped(c, entry, repo)) continue;
      if (item.requiresAttunement && !entry.attuned) continue;
      applySource('item:${item.id}', item.name, item.effects);
    }

    // Elecciones en línea (Orden Divina, Don de la Resistencia a Energías).
    // Van después de las dotes y los objetos: una dote puede declarar el cupo,
    // y antes de aplicarla el slot todavía no existe. No son dotes del
    // catálogo, así que `chosenFeatureOptionIds` no las alcanza —ese camino
    // busca un `Feat` y estas opciones no lo son.
    List<String> chosenFeatureChoices(String groupId) {
      if (multipleClasses) {
        final separator = groupId.indexOf(':');
        if (separator > 0) {
          final classId = groupId.substring(0, separator);
          final rawGroup = groupId.substring(separator + 1);
          return c.classFeatureChoices[classId]?[rawGroup] ??
              c.classFeatureChoices[classId]?[groupId] ??
              c.featureChoices[groupId] ??
              const <String>[];
        }
      }
      return c.featureChoices[groupId] ?? const <String>[];
    }

    // Copia: aplicar una opción puede registrar otro cupo y el mapa no se
    // puede recorrer mientras cambia.
    for (final slot in [...builder.featureChoiceSlots.values]) {
      if (slot.options.isEmpty) continue;
      final chosen = chosenFeatureChoices(slot.groupId);
      final sourceClassId = multipleClasses
          ? _classIdFromScopedGroupId(slot.groupId, classLevels)
          : null;
      for (final option in slot.options
          .where((o) => chosen.contains(o.id))
          .take(slot.count)) {
        applySource(
          'featureOption:' + slot.groupId + ':' + option.id,
          // "Orden Divina: Taumaturgo": sola, la opción no dice de qué elección
          // salió, y así es como se lee en el desglose de la ficha.
          slot.name + ': ' + option.name,
          option.effects,
          sourceClassId: sourceClassId,
        );
      }
    }

    // Estados activables (Furia). Van después de todas las fuentes porque
    // recién ahí se sabe cuáles declaró el personaje, y antes de cerrar
    // puntuaciones, CA y ataques porque sus efectos los cambian. El estado
    // de combate dice cuáles están prendidos; uno que el contenido ya no
    // declara simplemente no está en el mapa y se ignora.
    final wornArmor = [
      for (final e in c.inventory)
        if (InventoryOps.isEquipped(c, e, repo))
          if (InventoryOps.resolve(e, repo).armor case final a?
              when a.category != 'shield')
            a,
    ];
    final wearingHeavyArmor = wornArmor.any((a) => a.category == 'heavy');
    // Qué aportó cada estado activo, para que la ficha lo pueda decir
    // («FURIA +2», «Contundente · Furia») sin deducirlo: se anota qué reglas
    // de arma, resistencias y ventajas entraron al aplicarlo.
    final ruleModes = <int, ActiveModeEffect>{};
    final modeData = <({
      ActiveModeEffect mode,
      String? classId,
      ActiveModeBlock? blockedBy,
      bool on,
      String? variant,
      List<ActiveModeVariant> variants,
      int tempHp,
      List<String> endsConditions,
      List<String> resistances,
      List<String> conditionImmunities,
      List<Advantage> advantages,
    })>[];
    for (final (effect: mode, :level, :classId)
        in builder.activeModes.values.toList()) {
      // La armadura pesada no impide tener el rasgo: impide estar en Furia.
      // Con ella puesta el estado figura apagado aunque se haya guardado
      // prendido, que es lo que dice la regla («termina si te ponés una
      // armadura pesada»).
      final incapacitated = CombatOps.isIncapacitated(c.combat);
      final needs = mode.requiresMode;
      final blockedBy = mode.endsInHeavyArmor && wearingHeavyArmor
          ? ActiveModeBlock.heavyArmor
          : needs != null && !c.combat.activeModes.containsKey(needs)
              ? ActiveModeBlock.needsMode
              : incapacitated
                  ? ActiveModeBlock.incapacitated
                  : null;
      // Incapacitado nadie prende nada, pero la Forma Grande que ya estaba
      // sigue: solo se cae lo que la regla dice que termina.
      final on = c.combat.activeModes.containsKey(mode.id) &&
          blockedBy != ActiveModeBlock.heavyArmor &&
          blockedBy != ActiveModeBlock.needsMode &&
          !(incapacitated && mode.endsWhenIncapacitated);
      // Lo que le agregan otras fuentes (la subclase): sus variantes se suman
      // a las del estado, y cada una se aplica con el nivel de quien la trae.
      final extensions = builder.modeExtensions[mode.id] ?? const [];
      final variants = [
        for (final v in mode.variants) (variant: v, level: level),
        for (final x in extensions)
          for (final v in x.effect.variants) (variant: v, level: x.level),
      ];
      final variantId = on ? c.combat.activeModes[mode.id] : null;
      final chosenIds = variantId?.split(',') ?? const <String>[];
      final chosenAll = [
        for (final v in variants)
          if (chosenIds.contains(v.variant.id)) v,
      ];
      final chosen = chosenAll.firstOrNull;
      final rulesBefore = builder.weaponRules.length;
      final resistancesBefore = {...builder.resistances};
      final conditionsBefore = {...builder.conditionImmunities};
      final advantagesBefore = builder.advantages.length;
      if (on) {
        applySource(
          'mode:${mode.id}',
          chosen == null ? mode.name : '${mode.name}: ${chosen.variant.name}',
          mode.effects,
          sourceClassId: classId,
          sourceLevel: level,
        );
        for (final x in extensions) {
          applySource('mode:${mode.id}:${x.name}', mode.name, x.effect.effects,
              sourceClassId: x.classId, sourceLevel: x.level);
        }
        for (final v in chosenAll) {
          // El Halcón sigue elegido con armadura, pero no vuela.
          if (v.variant.requiresNoArmor && wornArmor.isNotEmpty) continue;
          applySource(
            'mode:${mode.id}:${v.variant.id}',
            '${mode.name}: ${v.variant.name}',
            v.variant.effects,
            sourceClassId: classId,
            sourceLevel: v.level,
          );
        }
      }
      for (var i = rulesBefore; i < builder.weaponRules.length; i++) {
        ruleModes[i] = mode;
      }
      modeData.add((
        mode: mode,
        classId: classId,
        blockedBy: blockedBy,
        on: on,
        variant: chosenAll.isEmpty
            ? null
            : chosenAll.map((v) => v.variant.id).join(','),
        variants: [for (final v in variants) v.variant],
        tempHp:
            mode.tempHpPerProficiency * proficiencyBonusForLevel(c.totalLevel) +
                extensions.fold(
                    0, (sum, x) => sum + x.effect.tempHpPerLevel * x.level),
        endsConditions: [
          for (final x in extensions) ...x.effect.endsConditions,
        ],
        resistances: [
          for (final r in builder.resistances)
            if (!resistancesBefore.contains(r)) r,
        ],
        conditionImmunities: [
          for (final c in builder.conditionImmunities)
            if (!conditionsBefore.contains(c)) c,
        ],
        advantages: builder.advantages.sublist(advantagesBefore),
      ));
    }

    // Habilidades elegidas en el wizard (raza/clase/trasfondo).
    builder.skillProficiencies.addAll(c.chosenSkills);

    // Cupos de competencia que declaran las dotes (Habilidoso, Mente Aguda),
    // con la dote de la que sale cada uno. Se recorre `featIds` de nuevo en vez
    // de leerlo del builder porque ahí la procedencia ya se perdió, y Habilidoso
    // es repetible: dos copias son dos cupos distintos.
    final proficiencySlots = <ProficiencyChoiceSlot>[];
    final slotNames = <String, String>{};
    final slotCounts = <String, int>{};
    final slotSkills = <String, List<String>>{};
    final slotTools = <String, List<String>>{};
    final slotReplaceable = <String, bool>{};
    final slotFallback = <String, String?>{};
    final slotUpgradesToExpertise = <String, bool>{};

    for (final source in proficiencySources) {
      // La Pericia pura se resuelve en una segunda pasada, más abajo: sus
      // opciones son las competencias que quedan cuando este loop terminó.
      //
      // La variante "competencia, o Pericia si ya eras competente" (Mente
      // Aguda) se queda acá a propósito: sus opciones son una lista fija, no
      // dependen de lo que ya tengas, así que sigue siendo una elección de
      // competencia. Sacarla de esta pasada le haría perder la migración del
      // campo viejo `chosenProficiencies`, y con ella la elección guardada de
      // cualquier personaje que venga de antes.
      for (final effect in source.effects
          .whereType<ProficiencyChoiceEffect>()
          .where((e) => !e.expertise || e.allowNewProficiency)) {
        final groupId = effect.groupId ?? source.id + ':proficiency';
        slotNames[groupId] = effect.name ?? source.name;
        slotUpgradesToExpertise[groupId] =
            (slotUpgradesToExpertise[groupId] ?? false) || effect.expertise;
        slotCounts[groupId] = (slotCounts[groupId] ?? 0) + effect.count;
        slotReplaceable[groupId] =
            (slotReplaceable[groupId] ?? false) || effect.replaceable;
        slotFallback[groupId] ??= effect.fallbackFor;

        final skills = slotSkills.putIfAbsent(groupId, () => <String>[]);
        if (effect.includeSkills) {
          final options = effect.skills.isEmpty ? Skill.allIds : effect.skills;
          for (final id in options) {
            if (!skills.contains(id)) skills.add(id);
          }
        }

        final tools = slotTools.putIfAbsent(groupId, () => <String>[]);
        final options = effect.includeTools
            ? toolProficiencyIds
            : expandToolProficiencyChoices(effect.tools);
        for (final id in options) {
          if (!tools.contains(id)) tools.add(id);
        }
      }
    }

    // Lo elegido se aplica donde corresponda: Habilidoso mezcla habilidades y
    // herramientas en una sola lista, así que se separan por el catálogo.
    final legacy = List<String>.of(c.chosenProficiencies);
    for (final groupId in slotCounts.keys) {
      var tools = slotTools[groupId] ?? const <String>[];
      final fallbackFor = slotFallback[groupId];
      if (fallbackFor != null) {
        final chosenElsewhere = c.proficiencyChoices.entries
            .where((entry) => entry.key != groupId)
            .expand((entry) => entry.value);
        final alreadyHadIt = builder.toolProficiencies.contains(fallbackFor) ||
            chosenElsewhere.contains(fallbackFor) ||
            legacy.contains(fallbackFor);
        if (!alreadyHadIt) {
          builder.toolProficiencies.add(fallbackFor);
          continue;
        }
        tools = tools.where((id) => id != fallbackFor).toList();
      }

      final options = <String>[
        ...slotSkills[groupId] ?? const <String>[],
        ...tools,
      ];
      final stored = c.proficiencyChoices[groupId];
      final chosen = stored == null ? <String>[] : List<String>.of(stored);
      if (stored == null) {
        for (final id in List<String>.of(legacy)) {
          if (chosen.length >= slotCounts[groupId]!) break;
          if (!options.contains(id)) continue;
          chosen.add(id);
          legacy.remove(id);
        }
        if (slotCounts.length == 1) {
          while (chosen.length < slotCounts[groupId]! && legacy.isNotEmpty) {
            chosen.add(legacy.removeAt(0));
          }
        }
      }

      proficiencySlots.add(
        ProficiencyChoiceSlot(
          groupId: groupId,
          name: slotNames[groupId] ?? groupId,
          count: slotCounts[groupId]!,
          skills: slotSkills[groupId] ?? const [],
          tools: tools,
          chosen: chosen,
          replaceable: slotReplaceable[groupId] ?? false,
        ),
      );

      for (final id in chosen.where(options.contains)) {
        if (Skill.allIds.contains(id)) {
          // Mente Aguda: si ya eras competente en la habilidad elegida, lo que
          // concede es Pericia en vez de una competencia que ya tenías.
          if ((slotUpgradesToExpertise[groupId] ?? false) &&
              builder.skillProficiencies.contains(id)) {
            builder.expertiseSkills.add(id);
          } else {
            builder.skillProficiencies.add(id);
          }
        } else {
          builder.toolProficiencies.add(id);
        }
      }
    }

    // --- Pericia ---
    // Segunda pasada, después de las competencias: las opciones son "las
    // habilidades en las que ya sos competente", y eso incluye lo que acaba de
    // conceder el loop de arriba (Habilidoso, la elección de trasfondo).
    final expertiseSlots = <ProficiencyChoiceSlot>[];
    final expertiseTaken = <String>{};

    for (final source in proficiencySources) {
      for (final effect in source.effects
          .whereType<ProficiencyChoiceEffect>()
          .where((e) => e.expertise && !e.allowNewProficiency)) {
        final groupId = effect.groupId ?? source.id + ':expertise';
        final pool = effect.skills.isEmpty ? Skill.allIds : effect.skills;
        // Se revalida contra el estado actual y nunca se confía en lo guardado:
        // si el personaje perdió la competencia (cambió de trasfondo), su
        // Pericia deja de ser elegible y el cupo vuelve a quedar pendiente.
        final options = [
          for (final id in pool)
            if (builder.skillProficiencies.contains(id))
              if (!expertiseTaken.contains(id)) id,
        ];

        final chosen = <String>[];
        for (final id in c.proficiencyChoices[groupId] ?? const <String>[]) {
          if (chosen.length >= effect.count) break;
          if (options.contains(id) && !chosen.contains(id)) chosen.add(id);
        }
        // Sacarlas de las opciones de los cupos siguientes es lo que impide que
        // el Pícaro repita a nivel 6 lo que eligió a nivel 1.
        expertiseTaken.addAll(chosen);

        expertiseSlots.add(
          ProficiencyChoiceSlot(
            groupId: groupId,
            name: effect.name ?? source.name,
            count: effect.count,
            skills: options,
            tools: const [],
            chosen: chosen,
            replaceable: effect.replaceable,
            expertise: true,
          ),
        );

        // Las opciones ya se filtraron a competencias que tiene, así que acá
        // no hay rama: todo lo elegido es Pericia.
        builder.expertiseSkills.addAll(chosen);
      }
    }

    // --- Finalización a valores derivados ---
    final scores = {for (final a in Ability.values) a: builder.finalScore(a)};
    final mods = {
      for (final a in Ability.values) a: abilityModifier(scores[a]!)
    };
    final profBonus = proficiencyBonusForLevel(totalLevel);
    final conMod = mods[Ability.constitution]!;
    final dexMod = mods[Ability.dexterity]!;
    final initiativeBonuses = builder.resolveInitiativeBonuses(mods, profBonus);

    // PHB 2024: cada nivel suma el resultado del dado (o el valor fijo) más
    // el modificador de Constitución, con un mínimo de 1. Se recalcula con
    // el CON actual, así que un cambio se aplica a los niveles ya ganados,
    // pero un 1 con CON negativo no puede restar. Duro y los rasgos de PG
    // por nivel van después y no entran en ese piso.
    var fromLevels = 0;
    for (final roll in c.hpPerLevel) {
      fromLevels += max(1, roll + conMod);
    }
    final maxHp = fromLevels +
        builder.bonusMaxHpFlat +
        builder.bonusMaxHpPerLevel * totalLevel;

    final ac = _armorClass(c, builder, mods);
    final speed = _speed(c, builder);
    final size = _size(c, race);

    final attacksPerAction = 1 + builder.maxExtraAttack;
    final targetChoices = _resolveTargetChoices(c, builder);

    // Una fila por arma en la mano y no por unidad: ocho jabalinas eran ocho
    // filas idénticas. Dos dagas siguen dando dos, una por mano. Cuántas son
    // es también el «ninguna otra arma» de Duelo: contando por unidad, un
    // montón de jabalinas solo ya eran «otras armas» para la que se lanza.
    final wielded = InventoryOps.wielded(c, repo);
    final armored = c.inventory
        .where((e) => e.equipped)
        .any((e) => InventoryOps.resolve(e, repo).armor != null);
    // Las condiciones que dependen de lo que lleva puesto el personaje y no del
    // arma que ataca: valen igual para la fila de cada arma y la del puño.
    bool conditionsMet(WeaponRuleEffect r) {
      if (r.requiresNoArmor && armored) return false;
      if (r.onlyWielding.isEmpty) return true;
      return wielded.every((h) => r.onlyWielding.any((f) => _weaponMatches(
          f, h.weapon,
          isMagic:
              h.resolved.item?.isMagic == true || h.weapon.magicBonus != 0)));
    }

    final attacks = <Attack>[
      for (final (:resolved, weapon: w, :offHand) in wielded)
        _attack(
          c,
          w,
          mods,
          profBonus,
          builder,
          magicBonus: resolved.magicBonus,
          magicSource: resolved.item?.name,
          weaponId: resolved.item == null ? w.id : resolved.entry.entryId,
          sourceEntryId: resolved.entry.entryId,
          name: resolved.name,
          catalogName:
              resolved.entry.customName.isEmpty ? null : resolved.catalogName,
          isMagic: resolved.item?.isMagic == true || w.magicBonus != 0,
          wieldedAlone: wielded.length == 1,
          offHand: offHand,
          conditionsMet: conditionsMet,
          ruleModes: ruleModes,
          activeTargetGroups: {
            for (final target in targetChoices.entryIdsByGroup.entries)
              if (target.value.contains(resolved.entry.entryId)) target.key,
          },
        ),
      // Cualquiera puede dar un golpe sin armas aunque tenga una espada en la
      // mano, pero mostrarlo siempre es ruido: el «1 + FUE» al lado del arma
      // nadie lo elige. Se muestra con las manos vacías, que es lo único que
      // queda, o cuando un rasgo lo mejora (Monje, Matón de Taberna, Golpes
      // Radiantes), que es cuando pasa a ser una opción real.
      // Un retoque fijo no alcanza: el «1 + FUE» del Campeón sigue siendo la
      // fila que nadie elige aunque critique con 19, y el de la Furia aunque
      // sume 2. Lo que sí la vuelve una opción es cambiarle el dado, la
      // característica o sumarle dados propios (Golpes Radiantes).
      if (wielded.isEmpty ||
          builder.weaponRules.any((r) =>
              r.filter.unarmed && conditionsMet(r) && !_onlyFlatTweaks(r)))
        _attack(c, unarmedStrike, mods, profBonus, builder,
            conditionsMet: conditionsMet, ruleModes: ruleModes),
      if (builder.weaponRules.any(
          (r) => r.bonusActionAttack && r.filter.unarmed && conditionsMet(r)))
        _attack(c, unarmedStrike, mods, profBonus, builder,
            conditionsMet: conditionsMet,
            asBonusAction: true,
            ruleModes: ruleModes),
      // Las armas que dan los rasgos (el arma del modelo de Armadura Arcana)
      // van siempre: no ocupan las manos.
      for (final g in builder.grantedWeapons.values)
        _grantedAttack(
            g,
            _attack(
              c,
              Weapon(
                id: g.id,
                name: g.name,
                source: ContentSource.foa2025,
                category: 'simple',
                damageDice: g.damageDice,
                damageType: g.damageType,
                properties: g.properties,
                rangeNormal: g.rangeNormal,
                rangeLong: g.rangeLong,
              ),
              mods,
              profBonus,
              builder,
              magicBonus: g.bonus,
              magicSource: g.name,
              extraAbilities: g.abilityOptions,
              asBonusAction: g.bonusAction,
              conditionsMet: conditionsMet,
              ruleModes: ruleModes,
            )),
    ];

    final spellcastingBlocks = _spellcastingBlocks(
      builder,
      classLevels,
      mods,
      profBonus,
    );
    final spellcasting = _combinedSpellcasting(
      builder,
      spellcastingBlocks,
      totalLevel,
      mods,
      profBonus,
    );

    // Elección de conjuros. Va acá y no antes ni después por dos razones que
    // apuntan en direcciones opuestas: necesita `spellcasting` para el techo de
    // `maxLevelFromSlots`, y tiene que correr **antes** de `_resolveInnate`
    // porque el lanzamiento gratis se resuelve empujando un GrantSpellEffect al
    // builder y dejando que aquél acuñe el recurso.
    final spellChoiceSlots = _resolveSpellChoices(
      c,
      builder,
      proficiencySources,
      spellcasting,
      spellcastingBlocks,
      multipleClasses,
    );

    // Va después de las elecciones de conjuros porque su pozo las lee: un
    // truco del Libro de las Sombras también es un truco conocido al que se le
    // puede apuntar Descarga Agónica.
    final damageBonuses = _resolveSpellDamageBonuses(
      c,
      builder,
      proficiencySources,
      classLevels.keys,
      mods,
    );
    spellChoiceSlots.addAll(damageBonuses.slots);

    final innate = _resolveInnate(c, builder, mods, profBonus);

    // Idiomas. Común lo sabe todo personaje y no gasta una de las dos
    // elecciones del origen; lo elegido y lo que conceden los rasgos se unen
    // sin repetir. Se recorta a `originChoiceCount` para que una ficha con más
    // de la cuenta no las aplique todas; la validación además avisa.
    final knownLanguages = <String>{
      Language.universal.id,
      ...c.languages.take(Language.originChoiceCount),
      ...builder.languages,
    };
    // Las elecciones que declara un rasgo se resuelven después, para que su
    // pozo pueda excluir todo lo anterior.
    final languageChoiceSlots =
        _resolveLanguageChoices(c, proficiencySources, knownLanguages);

    // Un id que el catálogo no conoce se descarta acá, igual que en los
    // innatos: contenido incompleto no debe romper la ficha.
    // Marca Dracónica Potente deja siempre preparada la lista que sumó la
    // marca base. Se hace acá y no en el builder porque el orden importa: la
    // marca puede aplicarse después que la dote que promete prepararla.
    if (builder.prepareSpellListAdditions) {
      builder.alwaysPreparedSpellIds.addAll(builder.spellListAdditionIds);
    }

    final alwaysPrepared = {
      for (final id in builder.alwaysPreparedSpellIds)
        if (repo.spell(id) != null) id,
    };
    final Map<String, Set<String>> alwaysPreparedByClass = Map.unmodifiable({
      for (final entry in builder.alwaysPreparedSpellIdsByClass.entries)
        entry.key: Set.unmodifiable({
          for (final id in entry.value)
            if (repo.spell(id) != null) id,
        }),
    });
    final knownClassSpells = <String>{
      ...c.cantripIds,
      ...c.spellIds,
      for (final ids in c.classCantripIds.values) ...ids,
      for (final ids in c.classSpellIds.values) ...ids,
    };
    final unarmoredDefenseOptions = [
      for (final option in builder.unarmoredDefenseOptions)
        ArmorClassFormula(
          classId: option.classId,
          ability: option.ability,
          allowShield: option.allowShield,
        ),
    ];
    final selectedUnarmoredDefenseClassId = unarmoredDefenseOptions
            .where((option) => option.classId == c.unarmoredDefenseClassId)
            .map((option) => option.classId)
            .firstOrNull ??
        unarmoredDefenseOptions.firstOrNull?.classId;

    return ComputedSheet(
      level: totalLevel,
      proficiencyBonus: profBonus,
      classLevels: Map.unmodifiable(classLevels),
      hitDiceBySize: Map.unmodifiable(hitDiceBySize),
      abilityScores: scores,
      abilityModifiers: mods,
      abilityBonuses: List.unmodifiable(builder.abilityBonusSources),
      savingThrowProficiencies: builder.saveProficiencies,
      savingThrowBonus: builder.resolveSavingThrowBonus(mods),
      heroicInspirationOnLongRest: builder.heroicInspirationOnLongRest,
      ignoresArmorStrength: builder.ignoresArmorStrength,
      halfProficiencyUnskilled: builder.halfProficiencyUnskilled,
      skillProficiencies: builder.skillProficiencies,
      expertiseSkills: builder.expertiseSkills,
      skillBonuses: builder.resolveSkillBonuses(mods),
      abilityCheckBonuses: builder.resolveAbilityCheckBonuses(mods),
      armorProficiencies: builder.armorProficiencies,
      weaponProficiencies: builder.weaponProficiencies,
      toolProficiencies: builder.toolProficiencies,
      maxHp: maxHp,
      hitDie: initialClass?.hitDie ?? 8,
      armorClass: ac,
      unarmoredDefenseOptions: unarmoredDefenseOptions,
      selectedUnarmoredDefenseClassId: selectedUnarmoredDefenseClassId,
      carriedWeight: InventoryOps.carriedWeight(c, repo),
      size: size,
      speed: speed,
      initiative:
          dexMod + initiativeBonuses.fold<int>(0, (s, b) => s + b.amount),
      initiativeBonuses: List.unmodifiable(initiativeBonuses),
      advantages: List.unmodifiable(builder.advantages),
      scalingDice: List.unmodifiable(builder.scalingDice),
      darkvision: builder.resolveDarkvision(),
      speeds: Map.unmodifiable(_movementSpeeds(builder, speed)),
      senses: Map.unmodifiable(builder.senses),
      resistances: builder.resistances,
      immunities: builder.immunities,
      conditionImmunities: builder.conditionImmunities,
      weaponMasterySlots: builder.weaponMasterySlots,
      attunementSlots: builder.attunementSlotCount,
      activeModes: List.unmodifiable([
        for (final d in modeData)
          _activeModeView(d.mode, d.classId,
              blockedBy: d.blockedBy,
              on: d.on,
              variant: d.variant,
              variants: d.variants,
              tempHp: d.tempHp,
              endsConditions: d.endsConditions,
              resistances: d.resistances,
              conditionImmunities: d.conditionImmunities,
              advantages: d.advantages,
              attacks: attacks),
      ]),
      attacksPerAction: attacksPerAction,
      attacks: attacks,
      passives: builder.passives,
      resources: [
        ...builder.resolveResources(mods, totalLevel),
        ...innate.resources
      ],
      companions: _resolveCompanions(c, builder, proficiencySources, {
        ...knownClassSpells,
        ...alwaysPrepared,
        // Un conjuro concedido por un rasgo también se sabe. Sin esto, el
        // Pacto de la Cadena —que regala Encontrar Familiar en vez de ponerlo
        // en la lista— dejaría al brujo sin el familiar que el pacto le da.
        ...innate.spells.map((s) => s.spellId),
      }),
      innateSpells: innate.spells,
      alwaysPreparedSpellIds: alwaysPrepared,
      alwaysPreparedSpellIdsByClass: alwaysPreparedByClass,
      spellListAdditionIds: {
        for (final id in builder.spellListAdditionIds)
          if (repo.spell(id) != null) id,
        ..._spellsOfLists(builder.spellListAdditionClasses[null]),
      },
      spellListAdditionIdsByClass: {
        for (final e in builder.spellListAdditionClasses.entries)
          if (e.key case final classId?) classId: _spellsOfLists(e.value),
      },
      checkFloorD20: builder.checkFloorD20,
      checkFloorScores: builder.checkFloorScores,
      featureChoiceSlots: [
        for (final entry in builder.featureChoiceSlots.entries)
          FeatureChoiceSlot(
            groupId: entry.key,
            name: entry.value.name,
            featCategory: entry.value.featCategory,
            count: entry.value.count,
            replaceable: entry.value.replaceable,
            options: entry.value.options,
          ),
      ],
      itemChoiceSlots: [
        for (final e in builder.itemChoiceSlots.values)
          _itemChoiceSlot(e.effect, c, e.level),
      ],
      targetChoiceSlots: targetChoices.slots,
      proficiencyChoiceSlots: proficiencySlots,
      expertiseChoiceSlots: expertiseSlots,
      spellChoiceSlots: spellChoiceSlots,
      spellDamageBonuses: damageBonuses.bonuses,
      wildShape: _resolveWildShape(c, builder, mods),
      renown: computeRenown(c, repo),
      languages: knownLanguages,
      languageChoiceSlots: languageChoiceSlots,
      spellcasting: spellcasting,
      spellcastingBlocks: spellcastingBlocks,
      // Un brujo puro no tiene espacios normales: su tabla es la del pacto y
      // contarla dos veces le mostraba celdas de más, con lo gastado en la
      // normal cayendo en `spellSlotsUsed`, que el descanso corto no devuelve.
      normalSpellSlotsByLevel:
          spellcasting?.progression == CasterProgression.pact
              ? const {}
              : spellcasting?.slotsByLevel ?? const {},
      pactSlotsByLevel: _pactSlots(spellcastingBlocks),
    );
  }

  /// Cruza los compañeros declarados por los rasgos con el catálogo de
  /// criaturas.
  ///
  /// Los que dependen de un conjuro (Encontrar Familiar, Hallar Corcel) se
  /// descartan si el personaje no lo tiene: el rasgo del Mago concede el
  /// familiar, pero un mago que nunca aprendió el conjuro no tiene ninguno.
  /// Se mira lo aprendido **y** lo siempre preparado, porque el Corcel Fiel del
  /// Paladín llega por la segunda vía.
  List<CompanionOption> _resolveCompanions(
    Character c,
    SheetBuilder builder,
    List<({String id, String name, List<Effect> effects})> sources,
    Set<String> knownSpells,
  ) {
    if (builder.companions.isEmpty) return const [];

    // De qué rasgo salió cada compañero. El builder no lo sabe (guarda el
    // efecto suelto), pero las fuentes ya vienen con su nombre legible.
    final sourceNames = <String, String>{};
    for (final s in sources) {
      for (final e in s.effects.whereType<CompanionEffect>()) {
        sourceNames.putIfAbsent(e.id, () => s.name);
      }
    }

    final options = <CompanionOption>[];
    for (final e in builder.companions.values) {
      if (e.requiresSpell != null && !knownSpells.contains(e.requiresSpell)) {
        continue;
      }
      final forms = [
        for (final id in e.creatureIds)
          if (repo.creature(id) case final Creature form) form,
      ];
      // Sin ninguna forma en el catálogo no hay nada que invocar. Se descarta
      // en silencio por la misma razón que los conjuros innatos: contenido
      // incompleto no debe romper la ficha.
      if (forms.isEmpty) continue;
      options.add(
        CompanionOption(
          id: e.id,
          name: e.name,
          source: sourceNames[e.id] ?? '',
          forms: forms,
          maxActive: e.maxActive,
          spellId: e.requiresSpell,
          // El piso sale del conjuro, no del contenido de la criatura: es el
          // mismo dato y tenerlo dos veces es tenerlo mal una vez. Un rasgo que
          // cobra sin conjuro propio acepta cualquier espacio.
          minSpellLevel: e.requiresSpell != null
              ? repo.spell(e.requiresSpell!)?.level ?? 0
              : e.payWith != null
                  ? 1
                  : 0,
          payWith: e.payWith,
          untilLongRest: e.untilLongRest,
        ),
      );
    }
    return options;
  }

  /// Arma el cupo de formas de Forma Salvaje: filtra el pozo de bestias por el
  /// valor de desafío y el vuelo que permite el nivel, y revalida lo anotado.
  ///
  /// El pozo se rearma en cada compilación y nunca se confía en lo guardado,
  /// igual que en [_resolveSpellChoices]: un druida que baja de nivel pierde el
  /// oso de VD 1 de la lista sin que haya que tocar la ficha guardada, y lo
  /// recupera si vuelve a subir.
  WildShapeSlot? _resolveWildShape(
      Character c, SheetBuilder builder, Map<Ability, int> mods) {
    final e = builder.wildShapeForms;
    if (e == null) return null;
    // Formas de Círculo: el VD sale del nivel si le gana a la tabla.
    final maxCr = max(e.maxCr, builder.wildShapeMaxCr ?? 0);
    final ac = builder.wildShapeArmorClass;

    // Una bestia sin valor de desafío declarado no entra: los espíritus
    // invocables también son de tipo Bestia, y el libro les pone «Desafío:
    // ninguno», con lo que no pueden cumplir un máximo.
    final options = [
      for (final beast in repo.creatures.values)
        if (beast.availableToCharacters &&
            beast.isBeast &&
            beast.cr != null &&
            beast.cr! <= maxCr &&
            (e.allowFly || !beast.canFly))
          beast,
    ]..sort((a, b) => a.name.compareTo(b.name));

    final eligible = {for (final o in options) o.id: o};
    final chosen = <Creature>[];
    for (final id in c.wildShapeForms) {
      if (chosen.length >= e.count) break;
      final beast = eligible[id];
      if (beast != null && !chosen.contains(beast)) chosen.add(beast);
    }

    return WildShapeSlot(
      count: e.count,
      options: options,
      chosen: chosen,
      canCast: builder.castWhileWildShaped,
      tempHpOnEnter: builder.wildShapeTempHp,
      armorClassFloor: ac == null ? null : ac.base + mods[ac.ability]!,
      damageTypeOptions: List.unmodifiable(builder.wildShapeDamageTypes),
      savingThrowBonuses: {
        for (final e in builder.wildShapeSaveBonuses.entries)
          e.key: mods[e.value]!,
      },
    );
  }

  /// Resuelve los conjuros concedidos por rasgos contra el repositorio y, para
  /// los de uso gratuito, crea el recurso que registra ese uso por descanso
  /// largo (así la ficha lo muestra y lo gasta como cualquier otro).
  /// Truco que realmente se lanza: el reemplazo elegido si el rasgo lo permite
  /// y la elección sigue siendo válida, y si no el que declara el contenido.
  ///
  /// Se revalida en cada compilación, igual que el tamaño: el reemplazo tiene
  /// que existir, tener el mismo nivel que el original —un truco se cambia por
  /// otro truco— y pertenecer a la lista declarada. Una elección que dejó de
  /// cumplir eso se ignora en silencio en vez de conceder algo que la regla no
  /// respalda.
  Spell _replacementFor(Character c, GrantSpellEffect g, Spell granted) {
    if (g.replaceableFrom.isEmpty) return granted;
    final chosenId = c.innateCantripChoices[g.spellId];
    if (chosenId == null || chosenId == granted.id) return granted;
    final chosen = repo.spell(chosenId);
    if (chosen == null) return granted;
    if (chosen.level != granted.level) return granted;
    if (!g.replaceableFrom.any(chosen.classes.contains)) return granted;
    return chosen;
  }

  /// Resuelve los cupos de elección de idiomas y **suma lo elegido a
  /// [known]**, que por eso se recibe mutable: un idioma tomado en un cupo no
  /// se vuelve a ofrecer en el siguiente ni cuenta dos veces en la ficha.
  List<LanguageChoiceSlot> _resolveLanguageChoices(
    Character c,
    List<({String id, String name, List<Effect> effects})> sources,
    Set<String> known,
  ) {
    final slots = <LanguageChoiceSlot>[];

    for (final source in sources) {
      for (final effect in source.effects.whereType<LanguageChoiceEffect>()) {
        // El pozo se rearma en cada compilación: lo guardado que el personaje
        // ya sabe por otra vía se descarta en silencio y devuelve el cupo.
        final options = [
          for (final l in Language.values)
            if (!known.contains(l.id))
              if (!effect.standardOnly || l.standard) l.id,
        ];

        final chosen = <String>[];
        for (final id
            in c.languageChoices[effect.groupId] ?? const <String>[]) {
          if (chosen.length >= effect.count) break;
          if (options.contains(id) && !chosen.contains(id)) chosen.add(id);
        }

        slots.add(LanguageChoiceSlot(
          groupId: effect.groupId,
          name: effect.name.isEmpty ? source.name : effect.name,
          count: effect.count,
          options: options,
          chosen: chosen,
        ));

        known.addAll(chosen);
      }
    }
    return slots;
  }

  /// Resuelve los cupos de elección de conjuros: filtra el pozo, revalida lo
  /// guardado y vuelca lo elegido en `alwaysPreparedSpellIds`.
  ///
  /// Ese volcado es el punto entero del mecanismo. A partir de ahí el editor de
  /// conjuros, la vista previa de creación y la validación tratan lo elegido
  /// igual que lo que concede un `AlwaysPreparedSpellEffect`: no gasta cupo de
  /// preparados, no se puede desmarcar y no se ofrece dos veces.
  List<SpellChoiceSlot> _resolveSpellChoices(
    Character c,
    SheetBuilder builder,
    List<({String id, String name, List<Effect> effects})> sources,
    Spellcasting? spellcasting,
    List<SpellcastingBlock> spellcastingBlocks,
    bool multipleClasses,
  ) {
    final slots = <SpellChoiceSlot>[];

    for (final source in sources) {
      final sourceClassId =
          multipleClasses ? _classIdFromSourceId(source.id) : null;
      final sourceCasting = sourceClassId == null
          ? null
          : spellcastingBlocks
              .where((b) => b.classId == sourceClassId)
              .firstOrNull;
      final maxSlotLevel = sourceCasting?.spellcasting.slotsByLevel.keys
              .fold<int>(0, (m, l) => l > m ? l : m) ??
          spellcasting?.slotsByLevel.keys
              .fold<int>(0, (m, l) => l > m ? l : m) ??
          0;
      for (final effect in source.effects.whereType<SpellChoiceEffect>()) {
        final ceiling = effect.maxLevelFromSlots
            ? min(effect.maxLevel ?? maxSlotLevel, maxSlotLevel)
            : effect.maxLevel;

        // El pozo se rearma en cada compilación y nunca se confía en lo
        // guardado, igual que la pasada de Pericia y `_replacementFor`. Se
        // filtra antes de ordenar: ordenar el catálogo entero para quedarse con
        // un puñado era trabajo tirado, y la ficha se compila muy seguido.
        final pool = [
          for (final s in repo.spells.values)
            if (s.level >= effect.minLevel &&
                (ceiling == null || s.level <= ceiling) &&
                (effect.fromClasses.isEmpty ||
                    effect.fromClasses.any(s.classes.contains)) &&
                (effect.schools.isEmpty || effect.schools.contains(s.school)) &&
                (effect.castingTimes.isEmpty ||
                    effect.castingTimes.contains(s.castingTime)) &&
                (!effect.ritualOnly || s.ritual) &&
                // Lo que otro rasgo ya concede no se puede volver a elegir.
                // Como lo elegido se vuelca abajo, esto cubre también los cupos
                // anteriores de este mismo recorrido.
                !builder.alwaysPreparedSpellIds.contains(s.id))
              s,
        ]..sort(ContentRepository.compareSpells);
        final options = [for (final s in pool) s.id];

        // Lanzador Ritual crece con el bonificador por competencia en vez de
        // declarar un grupo por tramo.
        final cupo = effect.countFromProficiency
            ? proficiencyBonusForLevel(c.totalLevel)
            : effect.count;

        final chosen = <String>[];
        final storedChoices = sourceClassId == null
            ? c.spellChoices[effect.groupId]
            : c.classSpellChoices[sourceClassId]?[effect.groupId] ??
                c.spellChoices[effect.groupId];
        for (final id in storedChoices ?? const <String>[]) {
          if (chosen.length >= cupo) break;
          if (options.contains(id) && !chosen.contains(id)) chosen.add(id);
        }

        slots.add(SpellChoiceSlot(
          groupId: sourceClassId == null
              ? effect.groupId
              : '$sourceClassId:${effect.groupId}',
          name: effect.name.isEmpty ? source.name : effect.name,
          count: cupo,
          options: options,
          chosen: chosen,
          replaceable: effect.replaceable,
        ));

        for (final id in chosen) {
          builder.addAlwaysPreparedSpell(id, sourceClassId: sourceClassId);
        }

        // El lanzamiento gratis se declara como conjuro innato: así
        // `_resolveInnate` acuña el recurso que lleva la cuenta de los usos sin
        // que este mecanismo sepa nada de recursos ni de descansos.
        if (effect.freeCast != null) {
          // Una dote puede traer su propia característica elegida (Iniciado en
          // la Magia). El id de la fuente es "feat:<id>[:copia]".
          final featId =
              source.id.startsWith('feat:') ? source.id.split(':')[1] : null;
          for (final id in chosen) {
            builder.grantedSpells.add(GrantSpellEffect(
              spellId: id,
              ability: effect.ability ??
                  (featId == null
                      ? null
                      : c.featSpellcastingAbilities[featId]) ??
                  sourceCasting?.spellcasting.ability ??
                  builder.spellcasting?.ability ??
                  Ability.intelligence,
              use: effect.freeCast!,
            ));
          }
        }
      }
    }
    return slots;
  }

  /// Los conjuros (sin trucos) de las listas de [classIds].
  Set<String> _spellsOfLists(Set<String>? classIds) => {
        if (classIds != null)
          for (final s in repo.spells.values)
            if (!s.isCantrip && s.classes.any(classIds.contains)) s.id,
      };

  /// Resuelve los bonos de daño sobre un truco elegido (Descarga Agónica).
  ///
  /// El cupo se arma por [SpellDamageBonusEffect.groupId] sumando una por cada
  /// fuente que lo declara: la invocación es repetible y cada copia llega como
  /// una fuente aparte (`feat:agonizing-blast:0`, `:1`). Lo elegido se guarda
  /// en `Character.spellChoices`, pero **no** se vuelca en los siempre
  /// preparados: el truco ya se conocía y lo único que se agrega es el número.
  ({List<SpellChoiceSlot> slots, Map<String, List<SpellDamageBonus>> bonuses})
      _resolveSpellDamageBonuses(
    Character c,
    SheetBuilder builder,
    List<({String id, String name, List<Effect> effects})> sources,
    Iterable<String> classIds,
    Map<Ability, int> mods,
  ) {
    // `name` rotula el cupo ("Descarga Agónica: truco"); `source` nombra el
    // rasgo junto al bono en la ficha, donde el rótulo del cupo sobra.
    final byGroup = <String,
        ({
      SpellDamageBonusEffect effect,
      String name,
      String source,
      int count,
    })>{};
    for (final source in sources) {
      for (final effect in source.effects.whereType<SpellDamageBonusEffect>()) {
        final prev = byGroup[effect.groupId];
        byGroup[effect.groupId] = (
          effect: effect,
          name: effect.name.isEmpty ? source.name : effect.name,
          source: source.name,
          count: (prev?.count ?? 0) + 1,
        );
      }
    }
    final bonuses = <String, List<SpellDamageBonus>>{};

    // Los de escuela no tienen cupo: van a todo conjuro de la escuela.
    //
    // ponytail: los conjuros no tienen el daño estructurado, así que «causa
    // daño» se lee de la prosa: que traiga una tirada de dados. Luz o Enviar
    // quedan afuera; un conjuro de evocación con dados que no sean de daño se
    // llevaría el bono de más. Se cambia cuando `Spell` tenga daño propio.
    // Los dados que se suman a una tirada (Guía, Resistencia) no son daño.
    final dice = RegExp(r'(?<!suma |adds )\b\d+d\d+');
    for (final source in sources) {
      for (final effect
          in source.effects.whereType<SchoolSpellDamageBonusEffect>()) {
        final bonus = mods[effect.ability] ?? 0;
        for (final s in repo.spells.values) {
          if ((effect.school != null && s.school != effect.school) ||
              (effect.cantripsOnly && !s.isCantrip) ||
              !dice.hasMatch(s.description)) {
            continue;
          }
          if (effect.fromClasses.isNotEmpty &&
              !effect.fromClasses.any(s.classes.contains)) {
            continue;
          }
          bonuses
              .putIfAbsent(s.id, () => [])
              .add(SpellDamageBonus(bonus: bonus, source: source.name));
        }
      }
    }
    if (byGroup.isEmpty) return (slots: const [], bonuses: bonuses);

    // Trucos conocidos por cualquier vía: de clase, elegidos por un rasgo
    // (quedan en los siempre preparados) o concedidos a voluntad.
    final known = <String>{
      for (final classId in classIds) ...c.cantripIdsFor(classId),
      ...builder.alwaysPreparedSpellIds,
      for (final g in builder.grantedSpells) g.spellId,
    };

    final slots = <SpellChoiceSlot>[];
    for (final MapEntry(key: groupId, value: group) in byGroup.entries) {
      final effect = group.effect;
      final pool = [
        for (final id in known)
          if (repo.spell(id) case final s?
              when s.isCantrip &&
                  (effect.fromClasses.isEmpty ||
                      effect.fromClasses.any(s.classes.contains)))
            s,
      ]..sort(ContentRepository.compareSpells);
      final options = [for (final s in pool) s.id];

      final chosen = <String>[];
      for (final id in c.spellChoices[groupId] ?? const <String>[]) {
        if (chosen.length >= group.count) break;
        if (options.contains(id) && !chosen.contains(id)) chosen.add(id);
      }

      slots.add(SpellChoiceSlot(
        groupId: groupId,
        name: group.name,
        // Acotado a lo elegible: sin un truco de Brujo conocido la invocación
        // no tiene a qué apuntar, y un cupo imposible de llenar trababa la
        // subida de nivel para siempre. Que no califique es cosa del
        // prerrequisito, no de este cupo.
        count: min(group.count, options.length),
        options: options,
        chosen: chosen,
        // La invocación se puede cambiar al subir de nivel, y con ella el
        // truco al que apunta.
        replaceable: true,
        grantsSpells: false,
      ));
      final bonus = mods[effect.ability] ?? 0;
      for (final id in chosen) {
        bonuses
            .putIfAbsent(id, () => [])
            .add(SpellDamageBonus(bonus: bonus, source: group.source));
      }
    }
    return (slots: slots, bonuses: bonuses);
  }

  _InnateResult _resolveInnate(
    Character c,
    SheetBuilder builder,
    Map<Ability, int> mods,
    int proficiencyBonus,
  ) {
    // Por conjuro concedido: dos fuentes del mismo (Alto Elfo e Influencia
    // Feérica dan Paso Brumoso) son una sola fila con los usos sumados. Como
    // filas sueltas compartían el id del recurso, gastar una gastaba las dos.
    final spells = <String, InnateSpell>{};
    final resources = <String, CharacterResource>{};
    for (final g in builder.grantedSpells) {
      final granted = repo.spell(g.spellId);
      if (granted == null) continue; // contenido incompleto: se ignora
      final spell = _replacementFor(c, g, granted);
      final ownMod = mods[g.ability] ?? 0;
      final ownUses = switch (g.use) {
        InnateSpellUse.atWill || InnateSpellUse.ritualOnly => 0,
        InnateSpellUse.proficiencyBonusPerLongRest => proficiencyBonus,
        // "Mínimo una": con Carisma 8 el rasgo no desaparece.
        InnateSpellUse.abilityModifierPerLongRest => max(1, ownMod),
        InnateSpellUse.oncePerLongRest || InnateSpellUse.oncePerShortRest => 1,
      };
      final prev = spells[granted.id];
      // ponytail: con aptitudes distintas la fila muestra la mejor, aunque los
      // usos de la otra fuente lancen con la suya; separarlos pide un recurso
      // por fuente y hoy solo cambiaría la CD de conjuros sin tirada.
      final ability = prev != null && (mods[prev.ability] ?? 0) >= ownMod
          ? prev.ability
          : g.ability;
      final mod = mods[ability] ?? 0;
      const shortRest = InnateSpellUse.oncePerShortRest;
      const longRest = InnateSpellUse.oncePerLongRest;
      final (use, freeUses) = switch (prev) {
        null => (g.use, ownUses),
        // Cualquier otra fuente del mismo conjuro da más que el ritual.
        InnateSpell(use: InnateSpellUse.ritualOnly) => (g.use, ownUses),
        _ when g.use == InnateSpellUse.ritualOnly => (prev.use, prev.freeUses),
        InnateSpell(use: InnateSpellUse.atWill) => (InnateSpellUse.atWill, 0),
        _ when g.use == InnateSpellUse.atWill => (InnateSpellUse.atWill, 0),
        // ponytail: un recurso recarga de una sola forma, así que al mezclar
        // descansos queda el corto y se pierde el uso del largo.
        InnateSpell(use: shortRest) when g.use == shortRest => (
            shortRest,
            prev.freeUses + ownUses,
          ),
        InnateSpell(use: shortRest) => (shortRest, prev.freeUses),
        _ when g.use == shortRest => (shortRest, ownUses),
        _ => (longRest, prev.freeUses + ownUses),
      };
      spells[granted.id] = InnateSpell(
        spellId: spell.id,
        name: spell.name,
        level: spell.level,
        ability: ability,
        use: use,
        saveDc: 8 + proficiencyBonus + mod,
        attackBonus: proficiencyBonus + mod,
        grantedSpellId: granted.id,
        replaceableFrom:
            {...?prev?.replaceableFrom, ...g.replaceableFrom}.toList(),
        freeUses: freeUses,
      );
      // Se indexa por el conjuro del contenido, no por el reemplazo: si no,
      // cambiar el truco devolvería los usos ya gastados.
      final resourceId = innateSpellResourceId(granted.id);
      if (use == InnateSpellUse.atWill || use == InnateSpellUse.ritualOnly) {
        resources.remove(resourceId);
      } else {
        resources[resourceId] = CharacterResource(
          id: resourceId,
          name: spell.name,
          max: freeUses,
          recharge:
              use == shortRest ? RechargeOn.shortRest : RechargeOn.longRest,
          description: localized(
            'Lanzarlo sin gastar espacio de conjuro. '
                'También podés lanzarlo gastando un espacio.',
            'Cast it without expending a spell slot. You can also cast it '
                'by expending a slot.',
          ),
        );
      }
    }
    return _InnateResult(spells.values.toList(), resources.values.toList());
  }

  /// Deriva los bloques de lanzamiento manteniendo el nivel y la lista de
  /// cada clase. Si una subclase declara el bloque (p.ej. un tercio), su
  /// declaración posterior reemplaza cualquier declaración anterior de esa
  /// misma clase.
  List<SpellcastingBlock> _spellcastingBlocks(
    SheetBuilder builder,
    Map<String, int> classLevels,
    Map<Ability, int> mods,
    int profBonus,
  ) {
    final byClass = <String, ({int level, SpellcastingEffect effect})>{};
    for (final source in builder.spellcastingSources) {
      final classId = source.classId ??
          (classLevels.length == 1 ? classLevels.keys.single : null);
      if (classId == null || !classLevels.containsKey(classId)) continue;
      byClass[classId] = (level: source.level, effect: source.effect);
    }
    return [
      for (final entry in byClass.entries)
        SpellcastingBlock(
          classId: entry.key,
          classLevel: classLevels[entry.key]!,
          spellcasting: _spellcastingFor(
            entry.value.effect,
            classLevels[entry.key]!,
            mods,
            profBonus,
            slotsLevel: classLevels[entry.key]!,
          ),
        ),
    ];
  }

  Spellcasting _spellcastingFor(
    SpellcastingEffect sc,
    int classLevel,
    Map<Ability, int> mods,
    int profBonus, {
    required int slotsLevel,
  }) {
    final abilityMod = mods[sc.ability]!;
    final prepared = sc.preparation == SpellPreparation.prepared
        ? preparedSpellsFor(sc.progression, classLevel, sc.spellList)
        : 0;
    final int cantripBonus;
    if (sc.cantripsKnown == 0) {
      cantripBonus = 0;
    } else if (sc.cantripIncreases != null) {
      cantripBonus =
          sc.cantripIncreases!.where((lv) => classLevel >= lv).length;
    } else if (sc.progression == CasterProgression.third) {
      // «When you reach Fighter level 10»: el nivel es el de la clase que
      // da el rasgo. El nivel total se lo regalaba a un Mago 9 / Pícaro 3.
      cantripBonus = classLevel >= 10 ? 1 : 0;
    } else {
      // Igual para el +1 del 4 y el del 10 de las listas de clase. Un
      // Guerrero 9 / Mago 1 se queda en los 3 trucos de nivel 1.
      cantripBonus = (classLevel >= 4 ? 1 : 0) + (classLevel >= 10 ? 1 : 0);
    }
    return Spellcasting(
      ability: sc.ability,
      progression: sc.progression,
      preparation: sc.preparation,
      preparedSwap: sc.preparedSwap,
      spellList: sc.spellList,
      saveDc: 8 + profBonus + abilityMod,
      attackBonus: profBonus + abilityMod,
      cantripsKnown: sc.cantripsKnown + cantripBonus,
      preparedCount: prepared,
      slotsByLevel: spellSlotsFor(sc.progression, slotsLevel),
    );
  }

  Spellcasting? _combinedSpellcasting(
    SheetBuilder builder,
    List<SpellcastingBlock> blocks,
    int totalLevel,
    Map<Ability, int> mods,
    int profBonus,
  ) {
    if (blocks.isEmpty) return null;
    final normal = blocks
        .where((b) => b.spellcasting.progression != CasterProgression.pact)
        .toList();
    if (normal.isEmpty) return blocks.last.spellcasting;
    final base = normal.last.spellcasting;
    if (normal.length == 1) return base;
    final combinedLevel = _combinedCasterLevel(normal);
    return base.copyWith(
      slotsByLevel: spellSlotsFor(CasterProgression.full, combinedLevel),
    );
  }

  int _combinedCasterLevel(List<SpellcastingBlock> blocks) {
    var level = 0;
    for (final block in blocks) {
      level += switch (block.spellcasting.progression) {
        CasterProgression.full => block.classLevel,
        CasterProgression.half => (block.classLevel + 1) ~/ 2,
        CasterProgression.third => block.classLevel ~/ 3,
        CasterProgression.none || CasterProgression.pact => 0,
      };
    }
    return level.clamp(0, 20);
  }

  Map<int, int> _pactSlots(List<SpellcastingBlock> blocks) {
    final slots = <int, int>{};
    for (final block in blocks
        .where((b) => b.spellcasting.progression == CasterProgression.pact)) {
      for (final entry in block.spellcasting.slotsByLevel.entries) {
        slots[entry.key] = (slots[entry.key] ?? 0) + entry.value;
      }
    }
    return slots;
  }

  String? _classIdFromSourceId(String id) {
    if (id.startsWith('class:')) {
      final remainder = id.substring('class:'.length);
      final separator = remainder.indexOf(':');
      return separator < 0 ? remainder : remainder.substring(0, separator);
    }
    if (id.startsWith('subclass:')) {
      final remainder = id.substring('subclass:'.length);
      final separator = remainder.indexOf(':');
      final subclassId =
          separator < 0 ? remainder : remainder.substring(0, separator);
      return repo.subclass(subclassId)?.classId;
    }
    return null;
  }

  String? _classIdFromScopedGroupId(String id, Map<String, int> classLevels) {
    final separator = id.indexOf(':');
    if (separator <= 0) return null;
    final classId = id.substring(0, separator);
    return classLevels.containsKey(classId) ? classId : null;
  }

  /// Velocidad final: base + bonos incondicionales (raza) + Movimiento sin
  /// Armadura, este último solo si no se lleva armadura (para el Monje, tampoco
  /// escudo; para el Bárbaro, solo lo anula la armadura pesada).
  /// Las velocidades distintas de caminar, con «igual a tu velocidad» ya
  /// resuelto contra [walk], la velocidad final. Gana la mayor por tipo.
  Map<MovementMode, int> _movementSpeeds(SheetBuilder b, int walk) {
    final out = <MovementMode, int>{};
    for (final e in b.movementSpeeds) {
      final feet = e.equalToWalk ? walk * e.walkMultiplier : e.feet;
      if (feet > (out[e.mode] ?? 0)) out[e.mode] = feet;
    }
    return out;
  }

  int _speed(Character c, SheetBuilder b) {
    var speed = b.speed;
    final equipped = c.inventory
        .where((e) => e.equipped)
        .map((e) => InventoryOps.resolve(e, repo));
    final armor = equipped
        .map((e) => e.armor)
        .whereType<Armor>()
        .where((e) => !e.isShield)
        .firstOrNull;
    final strReq = armor?.strengthRequirement;
    if (strReq != null &&
        !b.ignoresArmorStrength &&
        b.finalScore(Ability.strength) < strReq) {
      speed -= 10;
    }
    if (b.unarmoredMovementBonus != 0) {
      var voided = false;
      if (armor != null && !armor.isShield) {
        voided =
            b.unarmoredMovementHeavyOnly ? armor.category == 'heavy' : true;
      }
      final hasShield = equipped.any((e) => e.armor?.isShield == true);
      if (hasShield && !b.unarmoredMovementAllowShield) voided = true;
      if (!voided) speed += b.unarmoredMovementBonus;
    }
    return max(0, speed);
  }

  /// Tamaño final: el elegido si la especie ofrece la elección y el valor sigue
  /// siendo una de sus opciones; si no, el de la especie.
  ///
  /// Se revalida contra el catálogo en cada compilación a propósito: un
  /// personaje guardado puede traer un tamaño que la especie ya no ofrece
  /// —porque cambió de especie, o porque el homebrew que lo declaraba
  /// desapareció— y en ese caso vale más caer al valor de la especie que
  /// mostrar un tamaño que nada respalda.
  String _size(Character c, Race? race) {
    if (race == null) return c.chosenSize ?? 'Mediano';
    final chosen = c.chosenSize;
    if (chosen != null && race.sizeOptions.contains(chosen)) return chosen;
    return race.size;
  }

  int _armorClass(Character c, SheetBuilder b, Map<Ability, int> mods) {
    final dexMod = mods[Ability.dexterity]!;
    var ac = 10 + dexMod; // Sin armadura.
    final equipped = c.inventory
        .where((e) => e.equipped)
        .map((e) => InventoryOps.resolve(e, repo))
        .toList();
    final armor = equipped
        .map((e) => e.armor)
        .whereType<Armor>()
        .where((e) => !e.isShield)
        .firstOrNull;
    final shield = equipped.where((e) => e.armor?.isShield == true).firstOrNull;
    if (armor != null && !armor.isShield) {
      ac = armor.armorClassFor(dexMod);
    } else if (b.unarmoredDefenseOptions.isNotEmpty) {
      // Defensa sin Armadura (Bárbaro: +CON, Monje: +SAB), solo sin armadura.
      // El Monje la pierde si empuña un escudo; el Bárbaro la conserva.
      final selected = c.unarmoredDefenseClassId == null
          ? b.unarmoredDefenseOptions.first
          : b.unarmoredDefenseOptions
                  .where((o) => o.classId == c.unarmoredDefenseClassId)
                  .firstOrNull ??
              b.unarmoredDefenseOptions.first;
      final voidedByShield = shield != null && !selected.allowShield;
      if (!voidedByShield) {
        ac = 10 + dexMod + mods[selected.ability]!;
      }
    }
    if (shield != null) ac += shield.armor!.baseAc + shield.magicBonus;
    if (armor != null) {
      final armorEntry = equipped.firstWhere((e) => e.armor == armor);
      ac += armorEntry.magicBonus;
    }
    ac += b.acBonus;
    return ac;
  }

  _TargetChoiceResolution _resolveTargetChoices(
      Character c, SheetBuilder builder) {
    final slots = <TargetChoiceSlot>[];
    final entryIdsByGroup = <String, Set<String>>{};

    for (final effect in builder.targetChoiceSlots.values) {
      final eligibleEntryIds = <String>[];
      for (final entry in c.inventory) {
        final resolved = InventoryOps.resolve(entry, repo);
        final weapon = resolved.weapon;
        if (weapon == null) continue;

        final generated = entry.origin == 'effect-target:${effect.groupId}';
        final filter = generated ? effect.createFilter : effect.existingFilter;
        if (filter == null) continue;
        final isMagic =
            resolved.item?.isMagic == true || weapon.magicBonus != 0;
        if (_weaponMatches(filter, weapon, isMagic: isMagic)) {
          eligibleEntryIds.add(entry.entryId);
        }
      }

      final eligible = eligibleEntryIds.toSet();
      final chosen = <String>[];
      for (final entryId in c.effectTargets[effect.groupId] ?? const []) {
        if (chosen.length >= effect.count) break;
        if (eligible.contains(entryId) && !chosen.contains(entryId)) {
          chosen.add(entryId);
        }
      }
      entryIdsByGroup[effect.groupId] = chosen.toSet();

      final createFilter = effect.createFilter;
      final creatableWeaponIds = createFilter == null
          ? const <String>[]
          : [
              // Mismo criterio que los planes del Artífice: filtrar antes de
              // ordenar, en vez de ordenar todas las armas del catálogo.
              for (final weapon in sortedByName(
                repo.weapons.values.where(
                  (w) => _weaponMatches(
                    createFilter,
                    w,
                    isMagic: w.magicBonus != 0,
                  ),
                ),
                (w) => w.name,
              ))
                weapon.id,
            ];

      slots.add(TargetChoiceSlot(
        groupId: effect.groupId,
        name: effect.name,
        count: effect.count,
        replaceable: effect.replaceable,
        eligibleEntryIds: List.unmodifiable(eligibleEntryIds),
        creatableWeaponIds: List.unmodifiable(creatableWeaponIds),
        chosenEntryIds: List.unmodifiable(chosen),
      ));
    }

    return _TargetChoiceResolution(
      slots: List.unmodifiable(slots),
      entryIdsByGroup: entryIdsByGroup,
    );
  }

  Attack _attack(Character c, Weapon w, Map<Ability, int> mods, int profBonus,
      SheetBuilder b,
      {int magicBonus = 0,
      String? magicSource,
      String? weaponId,
      String? sourceEntryId,
      String? name,
      String? catalogName,
      bool isMagic = false,
      Set<String> activeTargetGroups = const {},
      bool wieldedAlone = false,
      bool offHand = false,
      bool Function(WeaponRuleEffect)? conditionsMet,
      Map<int, ActiveModeEffect> ruleModes = const {},
      bool asBonusAction = false,
      List<Ability> extraAbilities = const []}) {
    final unarmed = w.id == unarmedStrikeId;
    final normalAbilities = <Ability>[];
    if (w.isFinesse) {
      normalAbilities.addAll([Ability.strength, Ability.dexterity]);
    } else if (w.isRanged) {
      normalAbilities.add(Ability.dexterity);
    } else {
      normalAbilities.add(Ability.strength);
    }
    normalAbilities.addAll(extraAbilities);

    final context = _WeaponAttackContext(
      // Todos somos competentes con el golpe sin armas (2024).
      proficient: unarmed || w.isProficientWith(b.weaponProficiencies),
      abilityOptions: normalAbilities,
      damageTypeOptions: [w.damageType],
      extraAttacks: b.maxExtraAttack,
    );
    final twoHanded = c.weaponTwoHanded[w.id] ?? false;
    // Una mano: ni empuñada a dos manos ni un arma que las exige.
    final aloneInOneHand =
        wieldedAlone && !twoHanded && !w.properties.contains('two-handed');
    final byAbility = <int>[];
    void apply(int i) {
      final rule = b.weaponRules[i];
      context.apply(rule, mods, b.weaponRuleSources[i]);
      final mode = ruleModes[i];
      if (mode != null && rule.damageBonus != 0) {
        context.modeNames[mode.id] = mode.name;
        context.modeDamage[mode.id] =
            (context.modeDamage[mode.id] ?? 0) + rule.damageBonus;
      }
    }

    for (var i = 0; i < b.weaponRules.length; i++) {
      final rule = b.weaponRules[i];
      final targetGroupId = rule.targetGroupId;
      if (targetGroupId != null &&
          !activeTargetGroups.contains(targetGroupId)) {
        continue;
      }
      if (!_weaponMatches(rule.filter, w, isMagic: isMagic)) continue;
      if (rule.aloneInOneHand && !aloneInOneHand) continue;
      if (conditionsMet != null && !conditionsMet(rule)) continue;
      if (rule.whenAbility != null) {
        byAbility.add(i);
        continue;
      }
      apply(i);
    }

    var abilityUsed = context.abilityOptions.first;
    for (final candidate in context.abilityOptions.skip(1)) {
      if (mods[candidate]! > mods[abilityUsed]!) abilityUsed = candidate;
    }
    // Recién ahora se sabe con qué se ataca: el daño de Furia es para el
    // ataque que usa Fuerza, y un estoque que termina usando Destreza no lo
    // lleva aunque pudiera usar Fuerza.
    for (final i in byAbility) {
      if (b.weaponRules[i].whenAbility == abilityUsed) apply(i);
    }
    final abilityMod = mods[abilityUsed]!;
    final proficient = context.proficient;
    // El bono mágico suma al ataque y al daño. Vive en el arma y no como
    // efecto porque ningún efecto sabe decir "solo esta arma".
    final baseAbility = w.isFinesse
        ? abilityUsed == Ability.strength || abilityUsed == Ability.dexterity
        : abilityUsed == (w.isRanged ? Ability.dexterity : Ability.strength);
    final abilityReason = !baseAbility
        ? 'feature'
        : w.isFinesse
            ? 'finesse'
            : w.isRanged
                ? 'ranged'
                : 'melee';
    final magicParts = [
      if (w.magicBonus != 0)
        AttackPart(kind: 'magic', amount: w.magicBonus, source: w.name),
      if (magicBonus != 0)
        AttackPart(
            kind: 'magic', amount: magicBonus, source: magicSource ?? w.name),
    ];
    AttackPart? proficiencyPart;
    if (proficient) {
      // La regla solo se nombra si sin ella no había competencia.
      final reason = unarmed
          ? 'unarmed'
          : !w.isProficientWith(b.weaponProficiencies)
              ? 'feature'
              : (w.category == 'simple' || w.category == 'martial') &&
                      b.weaponProficiencies.contains(w.category)
                  ? w.category
                  : 'weapon';
      proficiencyPart = AttackPart(
        kind: 'proficiency',
        amount: profBonus,
        source: reason == 'feature' ? context.proficiencySource : '',
        reason: reason,
      );
    }
    // El total es la suma de las partes y no al revés: así el desglose no
    // puede decir otra cosa que el número.
    final attackParts = [
      AttackPart(
          kind: 'ability',
          amount: abilityMod,
          source: abilityUsed.name,
          reason: abilityReason),
      if (proficiencyPart != null) proficiencyPart,
      ...magicParts,
      ...context.attackParts,
    ];
    final attackBonus = attackParts.fold(0, (sum, p) => sum + p.amount);

    final weaponDice = (twoHanded && w.versatileDice != null)
        ? w.versatileDice!
        : w.damageDice;
    // «Podés tirar el dado de Artes Marciales en lugar del daño normal»: es
    // una opción, así que se queda el mayor y nunca empeora el arma.
    final ruleDie = context.damageDie;
    final dice = ruleDie != null && _diceMax(ruleDie) > _diceMax(weaponDice)
        ? ruleDie
        : weaponDice;

    // 2024: la propiedad de Maestría solo se aplica con armas con las que sos
    // competente. `proficient` sale de la ficha compilada, así que una subclase
    // o dote que conceda la categoría también habilita la maestría.
    final hasMastery = w.mastery != null &&
        b.weaponMasterySlots > 0 &&
        c.weaponMasteryChoices.contains(w.id) &&
        proficient;

    // 2024: el ataque de mano secundaria no suma el modificador al daño, pero
    // solo cuando es **positivo**; un modificador negativo se sigue restando.
    // El estilo Combate con Dos Armas lo devuelve, y llega acá como efecto
    // ([OffHandAbilityDamageEffect]), no como el id de la dote.
    final damageMod =
        (offHand && !b.offHandAbilityDamage && abilityMod > 0) ? 0 : abilityMod;

    // Mellar (Nick) no cambia el daño: cambia la economía de acciones, porque
    // permite hacer el ataque extra dentro de la acción de Atacar.
    final nick = hasMastery && w.mastery == 'nick';
    final action = asBonusAction || (offHand && !nick)
        ? AttackAction.bonusAction
        : AttackAction.action;

    final damageParts = [
      AttackPart(
          kind: 'dice',
          source: dice == weaponDice ? '' : context.damageDieSource,
          dice: dice),
      AttackPart(
          kind: 'ability',
          amount: damageMod,
          source: abilityUsed.name,
          reason: damageMod != abilityMod ? 'offHand' : abilityReason),
      ...magicParts,
      ...context.damageParts,
      for (final (i, e) in context.extraDamage.indexed)
        AttackPart(
            kind: 'extra',
            source: context.extraSources[i],
            dice: e.dice,
            type: e.type),
    ];

    return Attack(
      weaponId: weaponId ?? w.id,
      baseWeaponId: w.id,
      sourceEntryId: sourceEntryId,
      name: name ?? w.name,
      catalogName: catalogName,
      attackBonus: attackBonus,
      proficient: proficient,
      abilityUsed: abilityUsed,
      damage:
          _damageString(dice, damageParts.fold(0, (sum, p) => sum + p.amount)),
      attackParts: List.unmodifiable(attackParts),
      damageParts: List.unmodifiable(damageParts),
      reach: w.isRanged
          ? null
          : w.properties.contains('reach')
              ? 10
              : 5,
      damageType: w.damageType,
      damageTypeOptions: List.unmodifiable(context.damageTypeOptions),
      extraDamage: List.unmodifiable(context.extraDamage),
      spellcastingFocus: context.spellcastingFocus,
      // El golpe de acción adicional es uno solo: Ataque Adicional multiplica
      // la acción de Atacar, no la adicional.
      attacksPerAction: asBonusAction ? 1 : 1 + context.extraAttacks,
      critRange: context.critRange,
      modeBonuses: [
        for (final e in context.modeDamage.entries)
          ModeDamageBonus(
            modeId: e.key,
            name: context.modeNames[e.key]!,
            amount: e.value,
          ),
      ],
      mastery: hasMastery ? w.mastery : null,
      offHand: offHand,
      action: action,
      range: w.rangeNormal == 0 ? null : (w.rangeNormal, w.rangeLong),
    );
  }

  /// Suma al ataque el dado extra propio del arma del rasgo.
  Attack _grantedAttack(GrantedWeaponEffect g, Attack a) =>
      switch ((g.extraDamageDice, g.extraDamageType)) {
        (final dice?, final type?) => a.copyWith(extraDamage: [
            ...a.extraDamage,
            WeaponExtraDamage(dice: dice, type: type),
          ], damageParts: [
            ...a.damageParts,
            AttackPart(kind: 'extra', source: g.name, dice: dice, type: type),
          ]),
        _ => a,
      };

  ActiveMode _activeModeView(
    ActiveModeEffect mode,
    String? classId, {
    required ActiveModeBlock? blockedBy,
    required bool on,
    required String? variant,
    required List<ActiveModeVariant> variants,
    required int tempHp,
    required List<String> endsConditions,
    required List<String> resistances,
    required List<String> conditionImmunities,
    required List<Advantage> advantages,
    required List<Attack> attacks,
  }) {
    final resourceId = mode.resourceId;
    // El mayor que puso en algún ataque, no la suma: el arma y el puño llevan
    // la misma regla dos veces y el cartel dice «+2», no «+4».
    var damage = 0;
    for (final a in attacks) {
      for (final b in a.modeBonuses) {
        if (b.modeId == mode.id && b.amount > damage) damage = b.amount;
      }
    }
    final rulesAbility = [
      for (final e in mode.effects)
        if (e is WeaponRuleEffect && e.whenAbility != null) e.whenAbility!,
    ].firstOrNull;
    return ActiveMode(
      id: mode.id,
      name: mode.name,
      resourceKey: resourceId == null
          ? null
          : classId == null
              ? resourceId
              : '$classId:$resourceId',
      variants: List.unmodifiable(variants),
      tempHpOnActivate: tempHp,
      endsConditions: List.unmodifiable(endsConditions),
      endsWhenIncapacitated: mode.endsWhenIncapacitated,
      requiresMode: mode.requiresMode,
      multiSelect: mode.multiSelect,
      blockedBy: blockedBy,
      active: on,
      activeVariant: variant,
      resistances: List.unmodifiable(resistances),
      conditionImmunities: List.unmodifiable(conditionImmunities),
      advantages: List.unmodifiable(advantages),
      damageBonus: damage,
      damageAbility: damage > 0 ? rulesAbility : null,
      noSpellcasting: mode.noSpellcasting,
    );
  }

  /// La regla solo retoca números fijos del ataque: el rango de crítico o un
  /// bono plano al ataque o al daño.
  bool _onlyFlatTweaks(WeaponRuleEffect r) =>
      !r.grantsProficiency &&
      r.abilityOptions.isEmpty &&
      r.damageTypeOptions.isEmpty &&
      !r.spellcastingFocus &&
      r.extraAttacks == 0 &&
      r.extraDamageDice == null &&
      r.damageDie == null &&
      !r.bonusActionAttack;

  bool _weaponMatches(WeaponFilter filter, Weapon weapon,
      {required bool isMagic}) {
    // Va primero: el golpe sin armas solo lo alcanza un filtro que lo pida, y
    // ese filtro no alcanza ninguna arma.
    if (filter.unarmed || weapon.id == unarmedStrikeId) {
      return filter.unarmed && weapon.id == unarmedStrikeId;
    }
    if (filter.magic != null && filter.magic != isMagic) return false;
    if (filter.melee != null && filter.melee != !weapon.isRanged) return false;
    if (filter.categories.isNotEmpty &&
        !filter.categories.contains(weapon.category)) return false;
    if (filter.properties.isNotEmpty &&
        !filter.properties.every(weapon.properties.contains)) return false;
    return true;
  }

  String _damageString(String dice, int mod) {
    if (mod == 0) return dice;
    return mod > 0 ? '$dice + $mod' : '$dice - ${mod.abs()}';
  }
}

/// Máximo de una tirada «NdM» (o de un número fijo, como el «1» del golpe
/// sin armas). Alcanza para elegir el mayor de dos dados de un solo término.
int _diceMax(String dice) {
  final m = RegExp(r'^(\d+)d(\d+)$').firstMatch(dice.trim());
  if (m == null) return int.tryParse(dice.trim()) ?? 0;
  return int.parse(m[1]!) * int.parse(m[2]!);
}

class _TargetChoiceResolution {
  final List<TargetChoiceSlot> slots;
  final Map<String, Set<String>> entryIdsByGroup;

  const _TargetChoiceResolution({
    required this.slots,
    required this.entryIdsByGroup,
  });
}

class _WeaponAttackContext {
  bool proficient;
  final List<Ability> abilityOptions;
  final List<String> damageTypeOptions;
  bool spellcastingFocus = false;
  int extraAttacks;
  final List<AttackPart> attackParts = [];
  final List<AttackPart> damageParts = [];
  String proficiencySource = '';
  String? damageDie;
  String damageDieSource = '';
  int critRange = 20;
  final Map<String, int> modeDamage = {};
  final Map<String, String> modeNames = {};
  final List<WeaponExtraDamage> extraDamage = [];

  /// La fuente de cada [extraDamage], en el mismo orden.
  final List<String> extraSources = [];

  _WeaponAttackContext({
    required this.proficient,
    required Iterable<Ability> abilityOptions,
    required Iterable<String> damageTypeOptions,
    this.extraAttacks = 0,
  })  : abilityOptions = abilityOptions.toSet().toList(),
        damageTypeOptions = damageTypeOptions.toSet().toList();

  void apply(WeaponRuleEffect rule, Map<Ability, int> mods, String source) {
    if (rule.grantsProficiency && proficiencySource.isEmpty) {
      proficiencySource = source;
    }
    proficient = proficient || rule.grantsProficiency;
    for (final ability in rule.abilityOptions) {
      if (!abilityOptions.contains(ability)) abilityOptions.add(ability);
    }
    for (final type in rule.damageTypeOptions) {
      if (!damageTypeOptions.contains(type)) damageTypeOptions.add(type);
    }
    spellcastingFocus = spellcastingFocus || rule.spellcastingFocus;
    extraAttacks = max(extraAttacks, rule.extraAttacks);
    void part(List<AttackPart> parts, int amount) {
      if (amount == 0) return;
      parts.add(AttackPart(kind: 'feature', amount: amount, source: source));
    }

    part(attackParts, rule.attackBonus);
    if (rule.attackBonusAbility case final a?) {
      part(attackParts, max(1, mods[a]!));
    }
    part(damageParts, rule.damageBonus);
    // Los tramos de Artes Marciales llegan como reglas sueltas por nivel: se
    // queda la que da el dado mayor.
    critRange = min(critRange, rule.critRange ?? 20);
    final die = rule.damageDie;
    if (die != null &&
        (damageDie == null || _diceMax(die) > _diceMax(damageDie!))) {
      damageDie = die;
      damageDieSource = source;
    }
    final dice = rule.extraDamageDice;
    final type = rule.extraDamageType;
    if (dice != null && type != null) {
      extraDamage.add(WeaponExtraDamage(dice: dice, type: type));
      extraSources.add(source);
    }
  }
}

/// Par de listas que sale de resolver los conjuros concedidos por rasgos.
class _InnateResult {
  final List<InnateSpell> spells;
  final List<CharacterResource> resources;
  const _InnateResult(this.spells, this.resources);
}
