import 'ability.dart';
import 'content_source.dart';
import 'damage_type.dart';
import 'spell_slots.dart';

/// Tipo de descanso que recarga un recurso.
enum RechargeOn { shortRest, longRest, none }

RechargeOn _rechargeFromJson(String? v) => switch (v) {
      'short' => RechargeOn.shortRest,
      'long' => RechargeOn.longRest,
      _ => RechargeOn.none,
    };

String _rechargeToJson(RechargeOn v) => switch (v) {
      RechargeOn.shortRest => 'short',
      RechargeOn.longRest => 'long',
      RechargeOn.none => 'none',
    };

/// Un [Effect] es la unidad atómica y **serializable** de lo que un rasgo hace.
///
/// Razas, clases, trasfondos, dotes y objetos son *datos* que declaran una
/// lista de efectos; el [CharacterCompiler] los interpreta para producir la
/// ficha derivada. Esto hace que contenido oficial y homebrew usen exactamente
/// la misma maquinaria: agregar contenido nuevo es cargar JSON, no programar.
sealed class Effect {
  const Effect();

  Map<String, dynamic> toJson();

  /// Deserializa un efecto despachando según el campo `type`.
  factory Effect.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String;
    return switch (type) {
      'abilityScoreBonus' => AbilityScoreBonusEffect(
          ability: Ability.fromKey(json['ability'] as String),
          amount: json['amount'] as int,
        ),
      'abilityScoreChoice' => AbilityScoreChoiceEffect(
          amount: json['amount'] as int? ?? 1,
          max: json['max'] as int? ?? 30,
          options: [
            for (final key in json['options'] as List? ?? const [])
              Ability.fromKey(key as String),
          ],
        ),
      'setAbilityScore' => SetAbilityScoreEffect(
          ability: Ability.fromKey(json['ability'] as String),
          score: json['score'] as int,
        ),
      'savingThrowBonus' => SavingThrowBonusEffect(
          json['amount'] as int? ?? 0,
          fromAbility: json['fromAbility'] != null
              ? Ability.fromKey(json['fromAbility'] as String)
              : null,
          minimum: json['minimum'] as int? ?? 0,
        ),
      'speedBonus' => SpeedBonusEffect(json['feet'] as int),
      'setSpeed' => SetSpeedEffect(json['feet'] as int),
      'darkvision' => DarkvisionEffect(
          json['range'] as int,
          stacking: json['stacking'] as bool? ?? false,
        ),
      'movementSpeed' => MovementSpeedEffect(
          MovementMode.fromKey(json['mode'] as String),
          feet: json['feet'] as int? ?? 0,
          equalToWalk: json['equalToWalk'] as bool? ?? false,
          walkMultiplier: json['walkMultiplier'] as int? ?? 1,
        ),
      'sense' => SenseEffect(
          Sense.fromKey(json['sense'] as String),
          range: json['range'] as int? ?? 0,
          rangePerLevel: json['rangePerLevel'] as int? ?? 0,
        ),
      'skillProficiency' => SkillProficiencyEffect(json['skill'] as String),
      'savingThrowProficiency' => SavingThrowProficiencyEffect(
          Ability.fromKey(json['ability'] as String),
        ),
      'armorProficiency' => ArmorProficiencyEffect(json['category'] as String),
      'weaponProficiency' =>
        WeaponProficiencyEffect(json['category'] as String),
      'toolProficiency' => ToolProficiencyEffect(json['tool'] as String),
      'resistance' => ResistanceEffect(json['damageType'] as String),
      // El contenido viejo metía el id de un estado en `damageType`. Se lee
      // como inmunidad a estado para que un homebrew anterior no siga
      // figurando como inmunidad al daño.
      'immunity' => conditionIds.contains(json['damageType'])
          ? ConditionImmunityEffect(json['damageType'] as String)
          : ImmunityEffect(json['damageType'] as String),
      'conditionImmunity' => ConditionImmunityEffect(
          json['condition'] as String? ?? json['damageType'] as String? ?? '',
        ),
      'passiveTrait' => PassiveTraitEffect(
          name: json['name'] as String,
          description: json['description'] as String? ?? '',
          resourceId: json['resourceId'] as String?,
          castingTimes: [
            for (final t in json['castingTimes'] as List? ?? const [])
              t as String,
          ],
        ),
      'grantFeat' => GrantFeatEffect(featId: json['featId'] as String?),
      'weaponMasterySlots' => WeaponMasterySlotsEffect(json['count'] as int),
      'attunementSlots' => AttunementSlotsEffect(json['count'] as int),
      'extraAttack' => ExtraAttackEffect(json['extra'] as int),
      'bonusMaxHpFlat' => BonusMaxHpFlatEffect(json['amount'] as int),
      'bonusMaxHpPerLevel' => BonusMaxHpPerLevelEffect(
          json['perLevel'] as int,
          perClassLevel: json['perClassLevel'] as bool? ?? false,
        ),
      'armorClassBonus' => ArmorClassBonusEffect(json['amount'] as int),
      'advantage' => AdvantageEffect(
          roll: AdvantageRoll.fromKey(json['roll'] as String),
          abilities: [
            for (final key in json['abilities'] as List? ?? const [])
              Ability.fromKey(key as String),
          ],
          skill: json['skill'] as String?,
          conditions: (json['conditions'] as List? ?? const [])
              .whereType<String>()
              .toList(),
          vsSpells: json['vsSpells'] as bool? ?? false,
        ),
      'initiativeBonus' => InitiativeBonusEffect(
          amount: json['amount'] as int? ?? 0,
          addProficiency: json['addProficiency'] as bool? ?? false,
          fromAbility: json['fromAbility'] != null
              ? Ability.fromKey(json['fromAbility'] as String)
              : null,
        ),
      'unarmoredDefense' => UnarmoredDefenseEffect(
          Ability.fromKey(json['ability'] as String),
          allowShield: json['allowShield'] as bool? ?? false,
        ),
      'unarmoredMovement' => UnarmoredMovementEffect(
          json['feet'] as int,
          allowShield: json['allowShield'] as bool? ?? false,
          heavyArmorOnly: json['heavyArmorOnly'] as bool? ?? false,
        ),
      'spellcasting' => SpellcastingEffect(
          ability: Ability.fromKey(json['ability'] as String),
          progression:
              CasterProgression.fromJson(json['progression'] as String?),
          preparation:
              SpellPreparation.fromJson(json['preparation'] as String?),
          preparedSwap: PreparedSwap.fromJson(json['preparedSwap'] as String?),
          spellList: json['spellList'] as String,
          cantripsKnown: json['cantripsKnown'] as int? ?? 0,
          cantripIncreases: (json['cantripIncreases'] as List?)
              ?.map((e) => e as int)
              .toList(),
        ),
      'resource' => ResourceEffect(
          id: json['id'] as String,
          name: json['name'] as String,
          max: json['max'] as int? ?? 0,
          recharge: _rechargeFromJson(json['recharge'] as String?),
          shortRestRecovery: json['shortRestRecovery'] as int? ?? 0,
          description: json['description'] as String? ?? '',
          maxPerLevel: json['maxPerLevel'] as bool? ?? false,
          levelMultiplier: json['levelMultiplier'] as int? ?? 1,
          pool: json['pool'] as bool? ?? false,
          maxFromAbility: json['maxFromAbility'] != null
              ? Ability.fromKey(json['maxFromAbility'] as String)
              : null,
          maxFromProficiency: json['maxFromProficiency'] as bool? ?? false,
          proficiencyMultiplier: json['proficiencyMultiplier'] as int? ?? 1,
          saveDcAbility: json['saveDcAbility'] != null
              ? Ability.fromKey(json['saveDcAbility'] as String)
              : null,
          saveAbility: json['saveAbility'] != null
              ? Ability.fromKey(json['saveAbility'] as String)
              : null,
          damageByLevel: {
            for (final e in (json['damageByLevel'] as Map? ?? const {}).entries)
              int.parse(e.key as String): e.value as String,
          },
        ),
      'activeMode' => ActiveModeEffect(
          id: json['id'] as String,
          name: json['name'] as String,
          resourceId: json['resourceId'] as String?,
          endsInHeavyArmor: json['endsInHeavyArmor'] as bool? ?? false,
          noSpellcasting: json['noSpellcasting'] as bool? ?? false,
          endsWhenIncapacitated: json['endsWhenIncapacitated'] as bool? ?? true,
          tempHpPerProficiency: json['tempHpPerProficiency'] as int? ?? 0,
          requiresMode: json['requiresMode'] as String?,
          multiSelect: json['multiSelect'] as bool? ?? false,
          effects: Effect.listFromJson(json['effects']),
          variants: [
            for (final v in json['variants'] as List? ?? const [])
              ActiveModeVariant.fromJson((v as Map).cast<String, dynamic>()),
          ],
        ),
      'modeExtension' => ModeExtensionEffect(
          modeId: json['modeId'] as String,
          effects: Effect.listFromJson(json['effects']),
          variants: [
            for (final v in json['variants'] as List? ?? const [])
              ActiveModeVariant.fromJson((v as Map).cast<String, dynamic>()),
          ],
          tempHpPerLevel: json['tempHpPerLevel'] as int? ?? 0,
          endsConditions: (json['endsConditions'] as List? ?? const [])
              .whereType<String>()
              .toList(),
        ),
      'scalingDice' => ScalingDiceEffect({
          for (final e in (json['byLevel'] as Map).entries)
            int.parse(e.key as String): e.value as String,
        }),
      'companion' => CompanionEffect(
          id: json['id'] as String,
          name: json['name'] as String,
          creatureIds: (json['creatureIds'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
          maxActive: json['maxActive'] as int? ?? 1,
          requiresSpell: json['requiresSpell'] as String?,
          payWith: json['payWith'] as String?,
          untilLongRest: json['untilLongRest'] as bool? ?? false,
        ),
      'wildShapeForms' => WildShapeFormsEffect(
          count: json['count'] as int,
          maxCr: json['maxCr'] as num,
          allowFly: json['allowFly'] as bool? ?? false,
        ),
      'castWhileWildShaped' => const CastWhileWildShapedEffect(),
      'wildShapeBoost' => WildShapeBoostEffect(
          maxCrLevelDivisor: json['maxCrLevelDivisor'] as int?,
          armorClassBase: json['armorClassBase'] as int?,
          armorClassAbility: json['armorClassAbility'] == null
              ? null
              : Ability.fromKey(json['armorClassAbility'] as String),
          tempHpPerLevel: json['tempHpPerLevel'] as int? ?? 0,
          damageTypeOptions: (json['damageTypeOptions'] as List? ?? const [])
              .whereType<String>()
              .toList(),
          savingThrowBonuses: {
            for (final e
                in (json['savingThrowBonuses'] as Map? ?? const {}).entries)
              Ability.fromKey(e.key as String):
                  Ability.fromKey(e.value as String),
          },
        ),
      'offHandAbilityDamage' => const OffHandAbilityDamageEffect(),
      'whileArmored' =>
        WhileArmoredEffect(Effect.listFromJson(json['effects'])),
      'grantedWeapon' => GrantedWeaponEffect(
          id: json['id'] as String,
          name: json['name'] as String,
          damageDice: json['damageDice'] as String,
          damageType: json['damageType'] as String,
          properties: (json['properties'] as List? ?? const [])
              .whereType<String>()
              .toList(),
          abilityOptions: [
            for (final a in json['abilityOptions'] as List? ?? const [])
              Ability.fromKey(a as String),
          ],
          bonus: json['bonus'] as int? ?? 0,
          rangeNormal: json['rangeNormal'] as int? ?? 0,
          rangeLong: json['rangeLong'] as int? ?? 0,
          extraDamageDice: json['extraDamageDice'] as String?,
          extraDamageType: json['extraDamageType'] as String?,
          bonusAction: json['bonusAction'] as bool? ?? false,
        ),
      'noArmorStrengthRequirement' => const NoArmorStrengthRequirementEffect(),
      'heroicInspirationOnLongRest' =>
        const HeroicInspirationOnLongRestEffect(),
      'halfProficiencyUnskilled' => const HalfProficiencyUnskilledEffect(),
      'targetChoice' => TargetChoiceEffect(
          groupId: json['groupId'] as String,
          name: json['name'] as String? ?? '',
          count: json['count'] as int? ?? 1,
          replaceable: json['replaceable'] as bool? ?? false,
          existingFilter: json.containsKey('existingFilter')
              ? WeaponFilter.fromJson(
                  (json['existingFilter'] as Map?)?.cast<String, dynamic>(),
                )
              : null,
          createFilter: json.containsKey('createFilter')
              ? WeaponFilter.fromJson(
                  (json['createFilter'] as Map?)?.cast<String, dynamic>(),
                )
              : null,
        ),
      'weaponRule' => WeaponRuleEffect(
          targetGroupId: json['targetGroupId'] as String?,
          filter: WeaponFilter.fromJson(
            (json['filter'] as Map?)?.cast<String, dynamic>(),
          ),
          grantsProficiency: json['grantsProficiency'] as bool? ?? false,
          abilityOptions: (json['abilityOptions'] as List? ?? const [])
              .map((e) => Ability.fromKey(e as String))
              .toList(),
          damageTypeOptions: (json['damageTypeOptions'] as List? ?? const [])
              .whereType<String>()
              .toList(),
          spellcastingFocus: json['spellcastingFocus'] as bool? ?? false,
          extraAttacks: json['extraAttacks'] as int? ?? 0,
          attackBonus: json['attackBonus'] as int? ?? 0,
          attackBonusAbility: json['attackBonusAbility'] == null
              ? null
              : Ability.fromKey(json['attackBonusAbility'] as String),
          damageBonus: json['damageBonus'] as int? ?? 0,
          aloneInOneHand: json['aloneInOneHand'] as bool? ?? false,
          extraDamageDice: json['extraDamageDice'] as String?,
          extraDamageType: json['extraDamageType'] as String?,
          damageDie: json['damageDie'] as String?,
          requiresNoArmor: json['requiresNoArmor'] as bool? ?? false,
          onlyWielding: [
            for (final f in json['onlyWielding'] as List? ?? const [])
              WeaponFilter.fromJson((f as Map).cast<String, dynamic>()),
          ],
          bonusActionAttack: json['bonusActionAttack'] as bool? ?? false,
          critRange: json['critRange'] as int?,
          extraDamageLevelDivisor: json['extraDamageLevelDivisor'] as int?,
          whenAbility: json['whenAbility'] == null
              ? null
              : Ability.fromKey(json['whenAbility'] as String),
        ),
      'featureChoice' => FeatureChoiceEffect(
          groupId: json['groupId'] as String,
          name: json['name'] as String,
          featCategory:
              json['featCategory'] as String? ?? json['groupId'] as String,
          count: json['count'] as int? ?? 1,
          replaceable: json['replaceable'] as bool? ?? false,
          options: (json['options'] as List? ?? const [])
              .map((e) => FeatureOption.fromJson(e as Map<String, dynamic>))
              .toList(),
        ),
      'itemChoice' => ItemChoiceEffect(
          groupId: json['groupId'] as String,
          name: json['name'] as String,
          countByLevel: (json['countByLevel'] as Map? ?? const {})
              .map((k, v) => MapEntry(int.parse(k as String), v as int)),
          options: (json['options'] as List? ?? const [])
              .map((e) =>
                  ItemChoiceOption.fromJson((e as Map).cast<String, dynamic>()))
              .toList(),
          replaceable: json['replaceable'] as bool? ?? false,
        ),
      'grantSpell' => GrantSpellEffect(
          spellId: json['spellId'] as String,
          ability: Ability.fromKey(json['ability'] as String),
          use: InnateSpellUse.fromJson(json['use'] as String?),
          replaceableFrom: (json['replaceableFrom'] as List? ?? const [])
              .whereType<String>()
              .toList(),
        ),
      'alwaysPreparedSpell' => AlwaysPreparedSpellEffect(
          spellId: json['spellId'] as String,
        ),
      'spellListAddition' => SpellListAdditionEffect(
          spellId: json['spellId'] as String?,
          fromClasses: (json['fromClasses'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
        ),
      'checkFloor' => CheckFloorEffect(
          d20: json['d20'] as int?,
          fromScore: json['fromScore'] == null
              ? null
              : Ability.fromKey(json['fromScore'] as String),
        ),
      'proficiencyChoice' => ProficiencyChoiceEffect(
          groupId: json['groupId'] as String?,
          name: json['name'] as String?,
          count: json['count'] as int? ?? 1,
          includeSkills: json['includeSkills'] as bool? ?? true,
          skills: (json['skills'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
          includeTools: json['includeTools'] as bool? ?? false,
          tools: (json['tools'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
          replaceable: json['replaceable'] as bool? ?? false,
          fallbackFor: json['fallbackFor'] as String?,
          expertise: json['expertise'] as bool? ?? false,
          allowNewProficiency: json['allowNewProficiency'] as bool? ?? false,
        ),
      'prepareSpellListAdditions' => const PrepareSpellListAdditionsEffect(),
      'abilityScoreBonusFromFeatChoice' =>
        AbilityScoreBonusFromFeatChoiceEffect(
          featCategory: json['featCategory'] as String,
          amount: json['amount'] as int? ?? 1,
        ),
      'abilityCheckBonus' => AbilityCheckBonusEffect(
          ability: Ability.fromKey(json['ability'] as String),
          fromAbility: Ability.fromKey(json['fromAbility'] as String),
          minimum: json['minimum'] as int? ?? 0,
        ),
      'skillBonus' => SkillBonusEffect(
          skill: json['skill'] as String,
          fromAbility: Ability.fromKey(json['fromAbility'] as String),
          minimum: json['minimum'] as int? ?? 0,
        ),
      'language' => LanguageEffect(json['language'] as String),
      'languageChoice' => LanguageChoiceEffect(
          groupId: json['groupId'] as String,
          name: json['name'] as String? ?? '',
          count: json['count'] as int? ?? 1,
          standardOnly: json['standardOnly'] as bool? ?? false,
        ),
      'spellChoice' => SpellChoiceEffect(
          groupId: json['groupId'] as String,
          name: json['name'] as String? ?? '',
          count: json['count'] as int? ?? 1,
          minLevel: json['minLevel'] as int? ?? 0,
          maxLevel: json['maxLevel'] as int?,
          maxLevelFromSlots: json['maxLevelFromSlots'] as bool? ?? false,
          fromClasses: (json['fromClasses'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
          schools: (json['schools'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
          castingTimes: (json['castingTimes'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
          freeCast: json['freeCast'] == null
              ? null
              : InnateSpellUse.fromJson(json['freeCast'] as String?),
          replaceable: json['replaceable'] as bool? ?? false,
          ritualOnly: json['ritualOnly'] as bool? ?? false,
          countFromProficiency: json['countFromProficiency'] as bool? ?? false,
          ability: json['ability'] == null
              ? null
              : Ability.fromKey(json['ability'] as String),
        ),
      'spellDamageBonus' => SpellDamageBonusEffect(
          groupId: json['groupId'] as String,
          name: json['name'] as String? ?? '',
          ability: Ability.fromKey(json['ability'] as String),
          fromClasses: (json['fromClasses'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
        ),
      'schoolSpellDamageBonus' => SchoolSpellDamageBonusEffect(
          school: json['school'] as String?,
          cantripsOnly: json['cantripsOnly'] as bool? ?? false,
          ability: Ability.fromKey(json['ability'] as String),
          fromClasses: (json['fromClasses'] as List? ?? const [])
              .map((e) => e as String)
              .toList(),
        ),
      'leveled' => LeveledEffect(
          minLevel: json['minLevel'] as int,
          effects: Effect.listFromJson(json['effects']),
        ),
      _ => throw ArgumentError('Tipo de efecto desconocido: "$type"'),
    };
  }

  static List<Effect> listFromJson(dynamic json) => (json as List? ?? const [])
      .map((e) => Effect.fromJson(e as Map<String, dynamic>))
      .toList();
}

class ItemChoiceOption {
  final String itemId;
  final int minLevel;
  const ItemChoiceOption({required this.itemId, this.minLevel = 1});

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        if (minLevel != 1) 'minLevel': minLevel,
      };

  factory ItemChoiceOption.fromJson(Map<String, dynamic> json) =>
      ItemChoiceOption(
        itemId: json['itemId'] as String,
        minLevel: json['minLevel'] as int? ?? 1,
      );
}

/// Elección de planos: conocer una opción no aplica los efectos del objeto.
class ItemChoiceEffect extends Effect {
  final String groupId;
  final String name;
  final Map<int, int> countByLevel;
  final List<ItemChoiceOption> options;
  final bool replaceable;

  const ItemChoiceEffect({
    required this.groupId,
    required this.name,
    required this.countByLevel,
    this.options = const [],
    this.replaceable = false,
  });

  int countAt(int level) {
    var result = 0;
    for (final entry in countByLevel.entries) {
      if (entry.key <= level && entry.value > result) result = entry.value;
    }
    return result;
  }

  @override
  Map<String, dynamic> toJson() => {
        'type': 'itemChoice',
        'groupId': groupId,
        'name': name,
        'countByLevel': {
          for (final e in countByLevel.entries) '${e.key}': e.value
        },
        'options': options.map((e) => e.toJson()).toList(),
        if (replaceable) 'replaceable': true,
      };
}

/// Suma (o resta) puntos a una característica. Fuente: trasfondo 2024, ASI, dote.
class AbilityScoreBonusEffect extends Effect {
  final Ability ability;
  final int amount;
  const AbilityScoreBonusEffect({required this.ability, required this.amount});
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'abilityScoreBonus', 'ability': ability.name, 'amount': amount};
}

/// La dote concede "+[amount] a una característica a tu elección, hasta un
/// máximo de [max]". Lo declaran los trece dones épicos.
///
/// Es un **marcador**, igual que [FeatureChoiceEffect]: no aplica nada. La
/// característica elegida no vive en un mapa propio sino en el
/// `AsiChoice.abilityIncreases` del nivel donde se tomó la dote, porque un don
/// épico solo se puede tomar en un nivel de Mejora de Característica y ese
/// registro ya existe. Es la razón por la que un `AsiChoice` puede traer dote
/// **y** aumentos a la vez, que es la única excepción a que sean excluyentes.
///
/// [max] existe porque el techo normal de una característica es 20 y estos lo
/// suben a 30; quien valida lee este número en vez de tenerlo escrito.
class AbilityScoreChoiceEffect extends Effect {
  final int amount;
  final int max;

  /// Entre qué características se elige; vacío es cualquiera. El Don del
  /// Ataque Imparable sube solo FUE o DES, y el del Recuerdo de Conjuros
  /// solo INT, SAB o CAR: sin esto el asistente ofrecía las seis.
  final List<Ability> options;

  const AbilityScoreChoiceEffect({
    this.amount = 1,
    this.max = 30,
    this.options = const [],
  });

  /// Las características que se pueden elegir.
  List<Ability> get allowed => options.isEmpty ? Ability.values : options;

  @override
  Map<String, dynamic> toJson() => {
        'type': 'abilityScoreChoice',
        'amount': amount,
        'max': max,
        if (options.isNotEmpty) 'options': [for (final a in options) a.name],
      };
}

/// Fija un mínimo de puntuación mientras la fuente está activa.
class SetAbilityScoreEffect extends Effect {
  final Ability ability;
  final int score;
  const SetAbilityScoreEffect({required this.ability, required this.score});
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'setAbilityScore', 'ability': ability.name, 'score': score};
}

/// Bono a todas las salvaciones: plano (Anillo/Capa de Protección) o igual al
/// modificador de una característica (Aura de Protección del Paladín).
///
/// El del Aura se guarda como referencia a la característica, igual que
/// [InitiativeBonusEffect]: el Carisma sube con las mejoras y un `amount`
/// fijo quedaría viejo. La ficha lo muestra siempre, aunque la regla lo
/// apague si el paladín está incapacitado: eso es estado de la mesa.
class SavingThrowBonusEffect extends Effect {
  final int amount;

  /// Suma además el modificador de esta característica.
  final Ability? fromAbility;

  /// Piso de lo que aporta [fromAbility]. El Aura dice «mínimo +1».
  final int minimum;

  const SavingThrowBonusEffect(
    this.amount, {
    this.fromAbility,
    this.minimum = 0,
  });
  @override
  Map<String, dynamic> toJson() => {
        'type': 'savingThrowBonus',
        'amount': amount,
        if (fromAbility != null) 'fromAbility': fromAbility!.name,
        if (minimum != 0) 'minimum': minimum,
      };
}

/// Suma pies a la velocidad base.
class SpeedBonusEffect extends Effect {
  final int feet;
  const SpeedBonusEffect(this.feet);
  @override
  Map<String, dynamic> toJson() => {'type': 'speedBonus', 'feet': feet};
}

/// Fija la velocidad base (usada por la raza).
class SetSpeedEffect extends Effect {
  final int feet;
  const SetSpeedEffect(this.feet);
  @override
  Map<String, dynamic> toJson() => {'type': 'setSpeed', 'feet': feet};
}

/// Visión en la oscuridad, en pies. Se queda con el mayor alcance concedido.
///
/// Con [stacking] es la regla «la ganás con 60 pies; si ya la tenías, su
/// alcance aumenta 60 pies» (Vista Umbral, el Búho del Corazón Salvaje): a un
/// Enano con 120 lo deja en 180 en vez de no sumarle nada.
class DarkvisionEffect extends Effect {
  final int range;
  final bool stacking;
  const DarkvisionEffect(this.range, {this.stacking = false});
  @override
  Map<String, dynamic> toJson() => {
        'type': 'darkvision',
        'range': range,
        if (stacking) 'stacking': true,
      };
}

/// Tipos de velocidad además de la de caminar.
enum MovementMode {
  fly,
  swim,
  climb,
  burrow;

  static MovementMode fromKey(String key) =>
      values.firstWhere((m) => m.name == key);
}

/// Una velocidad que no es la de caminar: «velocidad trepando igual a tu
/// velocidad» (Errante, Atleta) o un número fijo.
///
/// [equalToWalk] se resuelve con la velocidad **final**, después del
/// Movimiento sin Armadura y de los bonos de Errante: por eso es una marca y
/// no un número copiado del contenido. Si dos fuentes dan la misma, gana la
/// mayor.
class MovementSpeedEffect extends Effect {
  final MovementMode mode;
  final int feet;
  final bool equalToWalk;

  /// Con [equalToWalk], cuántas veces la de caminar: la Adaptación Acuática
  /// de la Revelación en Carne nada al doble.
  final int walkMultiplier;

  const MovementSpeedEffect(
    this.mode, {
    this.feet = 0,
    this.equalToWalk = false,
    this.walkMultiplier = 1,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'movementSpeed',
        'mode': mode.name,
        if (feet != 0) 'feet': feet,
        if (equalToWalk) 'equalToWalk': true,
        if (walkMultiplier != 1) 'walkMultiplier': walkMultiplier,
      };
}

/// Sentidos además de la visión en la oscuridad, que tiene su efecto propio
/// desde antes y lo leen la Forma Salvaje y la vista del DM.
enum Sense {
  blindsight,
  tremorsense,
  truesight,
  telepathy;

  static Sense fromKey(String key) => values.firstWhere((s) => s.name == key);
}

/// Un sentido con su alcance en pies: fijo ([range]) o que crece con el nivel
/// ([rangePerLevel], la telepatía del Kalashtar es 10 × nivel). Si dos
/// fuentes dan el mismo, gana el mayor.
class SenseEffect extends Effect {
  final Sense sense;
  final int range;
  final int rangePerLevel;

  const SenseEffect(this.sense, {this.range = 0, this.rangePerLevel = 0});

  @override
  Map<String, dynamic> toJson() => {
        'type': 'sense',
        'sense': sense.name,
        if (range != 0) 'range': range,
        if (rangePerLevel != 0) 'rangePerLevel': rangePerLevel,
      };
}

class SkillProficiencyEffect extends Effect {
  final String skill;
  const SkillProficiencyEffect(this.skill);
  @override
  Map<String, dynamic> toJson() => {'type': 'skillProficiency', 'skill': skill};
}

class SavingThrowProficiencyEffect extends Effect {
  final Ability ability;
  const SavingThrowProficiencyEffect(this.ability);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'savingThrowProficiency', 'ability': ability.name};
}

/// Competencia con armadura: 'light' | 'medium' | 'heavy' | 'shield'.
class ArmorProficiencyEffect extends Effect {
  final String category;
  const ArmorProficiencyEffect(this.category);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'armorProficiency', 'category': category};
}

/// Competencia con armas: 'simple' | 'martial' | o el id de un arma concreta.
class WeaponProficiencyEffect extends Effect {
  final String category;
  const WeaponProficiencyEffect(this.category);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'weaponProficiency', 'category': category};
}

class ToolProficiencyEffect extends Effect {
  final String tool;
  const ToolProficiencyEffect(this.tool);
  @override
  Map<String, dynamic> toJson() => {'type': 'toolProficiency', 'tool': tool};
}

class ResistanceEffect extends Effect {
  final String damageType;
  const ResistanceEffect(this.damageType);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'resistance', 'damageType': damageType};
}

class ImmunityEffect extends Effect {
  final String damageType;
  const ImmunityEffect(this.damageType);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'immunity', 'damageType': damageType};
}

/// Inmunidad a un estado (`charmed`, `frightened`, `poisoned`…), no a un tipo
/// de daño. Antes viajaba en [ImmunityEffect] y la ficha la listaba como si
/// el personaje no recibiera ese daño.
class ConditionImmunityEffect extends Effect {
  final String condition;
  const ConditionImmunityEffect(this.condition);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'conditionImmunity', 'condition': condition};
}

/// Rasgo pasivo/narrativo que se muestra en la ficha (Segundo Aliento,
/// Oleada de Acción, Inspiración Heroica, etc.).
class PassiveTraitEffect extends Effect {
  final String name;
  final String description;

  /// Una opción mágica de una reserva compartida, visible también en Magia.
  final String? resourceId;

  /// Cómo se usa la opción, en el mismo vocabulario en español que
  /// `Spell.castingTime`. Es una lista porque Golpe Guiado no gasta acción en
  /// el ataque propio y gasta la reacción en el ajeno. No se deduce de la
  /// prosa: varias no lo dicen, y en inglés cambia.
  final List<String> castingTimes;
  const PassiveTraitEffect(
      {required this.name,
      this.description = '',
      this.resourceId,
      this.castingTimes = const []});
  @override
  Map<String, dynamic> toJson() => {
        'type': 'passiveTrait',
        'name': name,
        'description': description,
        if (resourceId != null) 'resourceId': resourceId,
        if (castingTimes.isNotEmpty) 'castingTimes': castingTimes,
      };
}

/// Concede una dote. Si [featId] es null, es una dote **a elección** del
/// jugador (p.ej. la dote de origen 2024 que otorga el trasfondo).
class GrantFeatEffect extends Effect {
  final String? featId;
  const GrantFeatEffect({this.featId});
  @override
  Map<String, dynamic> toJson() => {'type': 'grantFeat', 'featId': featId};
}

/// Concede un conjuro concreto por fuera de la magia de clase (linajes de
/// especie, dotes). La característica declarada sirve como valor por defecto;
/// el compilador puede reemplazarla por la elegida para la especie.
///
/// Si [use] es `oncePerLongRest`, el compilador además crea el recurso que
/// registra ese uso gratuito, para que la ficha lo muestre y lo gaste como
/// cualquier otro.
class GrantSpellEffect extends Effect {
  final String spellId;
  final Ability ability;
  final InnateSpellUse use;

  /// Clases de cuyas listas se puede **reemplazar** este truco tras un descanso
  /// largo. Vacío —el caso normal— significa que el conjuro es fijo.
  ///
  /// Es el mecanismo del Alto Elfo ("conocés Prestidigitación; al terminar un
  /// descanso largo podés cambiarlo por otro truco de la lista de Mago") y del
  /// Don Feérico del Khoravar, que puede cambiarlo por uno de **tres** listas
  /// —Clérigo, Druida o Mago— y por eso esto es una lista y no un solo id.
  ///
  /// Se declara por id de clase y no enumerando conjuros para que agregar
  /// contenido no toque el motor: las opciones salen de `spellsForList`, la
  /// misma consulta que usa la magia de clase.
  ///
  /// El reemplazo elegido vive en `Character.innateCantripChoices`, no acá:
  /// esto es contenido y aquello es la elección del jugador.
  final List<String> replaceableFrom;

  const GrantSpellEffect({
    required this.spellId,
    required this.ability,
    this.use = InnateSpellUse.atWill,
    this.replaceableFrom = const [],
  });
  @override
  Map<String, dynamic> toJson() => {
        'type': 'grantSpell',
        'spellId': spellId,
        'ability': ability.name,
        'use': use.toJson(),
        'replaceableFrom': replaceableFrom,
      };
}

/// Un conjuro que el personaje **siempre tiene preparado** por un rasgo: los
/// Conjuros de Juramento del Paladín, los de subclase del Artífice.
///
/// No es lo mismo que [GrantSpellEffect], y por eso son dos efectos. Un conjuro
/// innato se lanza sin gastar espacio, con su propia CD y un límite de usos
/// propio. Este se lanza **con los espacios normales de la clase**, como
/// cualquier conjuro preparado; lo único que cambia es que no ocupa un cupo de
/// `preparedCount` y no se puede desmarcar.
class AlwaysPreparedSpellEffect extends Effect {
  final String spellId;
  const AlwaysPreparedSpellEffect({required this.spellId});
  @override
  Map<String, dynamic> toJson() => {
        'type': 'alwaysPreparedSpell',
        'spellId': spellId,
      };
}

/// Un conjuro que se **suma a la lista** de la que el personaje elige: los
/// Conjuros de la Marca de las dotes de marca dracónica.
///
/// Es el tercero y más débil de los efectos de conjuro, y por eso no alcanzaba
/// con los otros dos. [GrantSpellEffect] lo hace lanzable sin espacio;
/// [AlwaysPreparedSpellEffect] lo deja preparado sin ocupar cupo. Este **no
/// concede nada**: solo habilita a elegirlo, gastando el cupo normal, como si
/// figurara en la lista de la clase desde el principio.
///
/// Si el personaje no lanza conjuros, no hace nada, que es justo lo que dice la
/// regla ("si tenés Lanzamiento de Conjuros o Magia de Pacto…").
///
/// Con [fromClasses] en vez de [spellId] suma **listas enteras** (Secretos
/// Mágicos del Bardo), y solo a la clase que trae el rasgo. Los trucos quedan
/// afuera: la regla habla de conjuros preparados.
class SpellListAdditionEffect extends Effect {
  final String? spellId;
  final List<String> fromClasses;
  const SpellListAdditionEffect({this.spellId, this.fromClasses = const []});
  @override
  Map<String, dynamic> toJson() => {
        'type': 'spellListAddition',
        if (spellId != null) 'spellId': spellId,
        if (fromClasses.isNotEmpty) 'fromClasses': fromClasses,
      };
}

/// Un piso en las pruebas: el jugador tira igual, pero el resultado no baja de
/// cierto número.
///
/// - [d20]: en las pruebas con una competencia, un dado menor cuenta como este
///   (Talento Fiable: 10).
/// - [fromScore]: en pruebas y salvaciones de esa característica, el total no
///   baja de su puntuación (Poderío Indómito).
class CheckFloorEffect extends Effect {
  final int? d20;
  final Ability? fromScore;
  const CheckFloorEffect({this.d20, this.fromScore});
  @override
  Map<String, dynamic> toJson() => {
        'type': 'checkFloor',
        if (d20 != null) 'd20': d20,
        if (fromScore != null) 'fromScore': fromScore!.name,
      };
}

/// Declara "elegí [count] competencias": Habilidoso (tres, entre habilidades y
/// herramientas) y Mente Aguda (una, entre cinco habilidades).
///
/// Es un **marcador**, igual que [FeatureChoiceEffect]: el [SheetBuilder] lo
/// acumula pero no aplica nada. La elección la resuelve la UI y la escribe en
/// `Character.chosenProficiencies`; el compilador la aplica por separado.
///
/// No se mezcla con el `skillChoiceCount` de especie y clase a propósito. Esa
/// elección es fija —siempre las mismas para un personaje— mientras que esta
/// aparece y desaparece con la dote, y además puede caer sobre una herramienta,
/// que `Character.chosenSkills` no sabe representar.
class ProficiencyChoiceEffect extends Effect {
  final String? groupId;
  final String? name;

  /// Cuántas competencias concede.
  final int count;
  final bool includeSkills;

  /// Habilidades elegibles. **Vacío significa todas**, misma convención que
  /// `skillChoiceFrom` en especie y clase.
  final List<String> skills;

  /// Si además se puede elegir cualquier herramienta. Habilidoso dice
  /// "habilidades o herramientas"; Mente Aguda, solo habilidades.
  final bool includeTools;
  final List<String> tools;
  final bool replaceable;
  final String? fallbackFor;

  /// La elección concede **Pericia** (bonificador por competencia duplicado) en
  /// vez de competencia: Pericia del Pícaro y del Bardo, Académico del Mago,
  /// Explorador Hábil del Explorador.
  ///
  /// Cambia de dónde salen las opciones: solo las habilidades en las que ya sos
  /// competente, porque Pericia se apoya sobre una competencia que ya tenés.
  /// Por eso el compilador la resuelve en una segunda pasada, después de las
  /// competencias, y por eso los slots viajan en una lista aparte de
  /// [ComputedSheet]. Con [expertise] se ignoran [includeTools] y [tools]: la
  /// Pericia es siempre sobre una habilidad.
  final bool expertise;

  /// Variante "competencia, **o** Pericia si ya eras competente" (Mente Aguda).
  /// Las opciones no se filtran a lo que ya tenés, y una habilidad sin
  /// competencia concede competencia normal en vez de Pericia.
  final bool allowNewProficiency;

  const ProficiencyChoiceEffect({
    this.groupId,
    this.name,
    required this.count,
    this.includeSkills = true,
    this.skills = const [],
    this.includeTools = false,
    this.tools = const [],
    this.replaceable = false,
    this.fallbackFor,
    this.expertise = false,
    this.allowNewProficiency = false,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'proficiencyChoice',
        if (groupId != null) 'groupId': groupId,
        if (name != null) 'name': name,
        'count': count,
        'includeSkills': includeSkills,
        'skills': skills,
        'includeTools': includeTools,
        'tools': tools,
        'replaceable': replaceable,
        if (fallbackFor != null) 'fallbackFor': fallbackFor,
        if (expertise) 'expertise': true,
        if (allowNewProficiency) 'allowNewProficiency': true,
      };
}

/// Declara una elección abierta: "elegí [count] opciones del catálogo
/// [featCategory]". Estilo de Combate e Invocaciones Sobrenaturales son el mismo
/// problema y se resuelven con este efecto.
///
/// Es un **marcador**, igual que [GrantFeatEffect] sin `featId`: el
/// [SheetBuilder] lo acumula pero no aplica nada. La UI resuelve la elección y
/// la escribe en `Character.featureChoices`; los efectos de las opciones
/// elegidas los aplica el compilador por separado.
///
/// Va dentro de un rasgo de clase, así hereda el nivel de `featuresUpTo` en vez
/// de necesitar un campo aparte. [count] es el total **acumulado** a ese nivel,
/// no el incremento: se declara un efecto por cada nivel en que la cantidad
/// crece y gana el mayor, misma convención que [ResourceEffect] (los tramos de
/// Furia) y [WeaponMasterySlotsEffect].
///
/// Agregar un catálogo nuevo es agregar dotes con la categoría que nombra
/// [featCategory]: ni el motor ni la aplicación llevan lista de ids.
class FeatureChoiceEffect extends Effect {
  /// Identificador del grupo, la clave con la que se guarda la elección.
  final String groupId;

  /// Rótulo para la UI ("Estilo de Combate", "Invocaciones Sobrenaturales").
  final String name;

  /// Categoría de [Feat] que provee las opciones. Suele coincidir con
  /// [groupId], y en ese caso el JSON puede omitirla. Se ignora cuando el
  /// efecto trae [options] propias.
  final String featCategory;

  /// Cantidad total de opciones a este nivel.
  final int count;

  /// Si al subir de nivel se puede cambiar una elección ya hecha.
  final bool replaceable;

  /// Opciones declaradas por el propio rasgo, para las elecciones de clase que
  /// **no** son dotes: Orden Primordial del Druida y Orden Divina del Clérigo.
  /// Vacío es el caso normal y las opciones salen de [featCategory].
  final List<FeatureOption> options;

  const FeatureChoiceEffect({
    required this.groupId,
    required this.name,
    required this.featCategory,
    this.count = 1,
    this.replaceable = false,
    this.options = const [],
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'featureChoice',
        'groupId': groupId,
        'name': name,
        'featCategory': featCategory,
        'count': count,
        'replaceable': replaceable,
        if (options.isNotEmpty)
          'options': options.map((o) => o.toJson()).toList(),
      };
}

/// Una de las opciones en línea de un [FeatureChoiceEffect].
///
/// Es deliberadamente más chica que `Feat`: no tiene categoría, ni
/// prerrequisito, ni es repetible. Una orden de clase no se toma en el nivel 4
/// ni compite con las dotes, así que meterla en el catálogo de dotes la
/// mostraría donde no corresponde y movería sus conteos.
class FeatureOption {
  final String id;
  final String name;
  final String description;
  final ContentSource source;
  final List<Effect> effects;

  const FeatureOption({
    required this.id,
    required this.name,
    required this.source,
    this.description = '',
    this.effects = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        if (description.isNotEmpty) 'description': description,
        'effects': effects.map((e) => e.toJson()).toList(),
      };

  factory FeatureOption.fromJson(Map<String, dynamic> json) => FeatureOption(
        id: json['id'] as String,
        name: json['name'] as String,
        source: ContentSource.fromJson(json['source'] as String?),
        description: json['description'] as String? ?? '',
        effects: Effect.listFromJson(json['effects']),
      );
}

/// Deja **siempre preparados** los conjuros que otros rasgos hayan sumado a la
/// lista elegible. Marca Dracónica Potente: "tenés siempre preparados los
/// conjuros de tu lista de Conjuros de la Marca, si la tenés".
///
/// Se resuelve al final, cuando ya se aplicaron todos los rasgos: la dote no
/// sabe qué marca tiene el personaje ni tiene por qué saberlo.
class PrepareSpellListAdditionsEffect extends Effect {
  const PrepareSpellListAdditionsEffect();
  @override
  Map<String, dynamic> toJson() => {'type': 'prepareSpellListAdditions'};
}

/// Suma [amount] a la característica que el personaje eligió como aptitud
/// mágica de una dote de [featCategory].
///
/// Marca Dracónica Potente sube "la característica de lanzamiento que usa tu
/// dote de marca", y esa característica la eligió el jugador al tomar la marca
/// (vive en `Character.featSpellcastingAbilities`). Sin esto habría que partir
/// la dote en una variante por característica, que movería el conteo del
/// catálogo y ofrecería combinaciones que la regla no permite.
class AbilityScoreBonusFromFeatChoiceEffect extends Effect {
  final String featCategory;
  final int amount;

  const AbilityScoreBonusFromFeatChoiceEffect({
    required this.featCategory,
    this.amount = 1,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'abilityScoreBonusFromFeatChoice',
        'featCategory': featCategory,
        'amount': amount,
      };
}

/// Suma el modificador de [fromAbility] (con piso [minimum]) a las pruebas de
/// [ability], incluidas las de sus habilidades.
///
/// No toca las salvaciones: una prueba de Carisma no es una salvación de
/// Carisma. Existe por el Glamour de Otro Mundo del Errante Feérico, que suma
/// Sabiduría (mínimo +1) a toda prueba de Carisma. [SkillBonusEffect] no
/// alcanza: ese nombra una habilidad, y acá la regla es la característica.
class AbilityCheckBonusEffect extends Effect {
  final Ability ability;
  final Ability fromAbility;
  final int minimum;

  const AbilityCheckBonusEffect({
    required this.ability,
    required this.fromAbility,
    this.minimum = 0,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'abilityCheckBonus',
        'ability': ability.name,
        'fromAbility': fromAbility.name,
        'minimum': minimum,
      };
}

/// Suma un bonificador a las pruebas de una habilidad concreta, tomado del
/// modificador de otra característica y con un piso.
///
/// Existe por Orden Divina (Taumaturgo) y Orden Primordial (Naturalista):
/// "un bonificador igual a tu modificador por Sabiduría (mínimo de +1)" a
/// Inteligencia (Conocimiento arcano) y otra habilidad. No es competencia ni
/// Pericia —no escala con el bonificador por competencia y no habilita nada—,
/// así que no se puede modelar con [SkillProficiencyEffect].
class SkillBonusEffect extends Effect {
  final String skill;

  /// De qué característica sale el bonificador.
  final Ability fromAbility;

  /// Piso del bonificador. El SRD dice "mínimo de +1".
  final int minimum;

  const SkillBonusEffect({
    required this.skill,
    required this.fromAbility,
    this.minimum = 0,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'skillBonus',
        'skill': skill,
        'fromAbility': fromAbility.name,
        'minimum': minimum,
      };
}

/// Concede un idioma concreto: el Druídico del Druida, la Jerga de Ladrones
/// del Pícaro.
///
/// Es el único camino por el que se obtiene un idioma **inusual**: los dos que
/// elige el jugador salen de la tabla de estándar y viven en
/// `Character.languages`. Un id que el catálogo no conoce se conserva igual
/// —el homebrew puede inventar idiomas— y se muestra capitalizado.
class LanguageEffect extends Effect {
  final String language;
  const LanguageEffect(this.language);
  @override
  Map<String, dynamic> toJson() => {'type': 'language', 'language': language};
}

/// Declara "elegí [count] idiomas": la Jerga de Ladrones del Pícaro concede el
/// suyo **y otro a elección** de las tablas de idiomas.
///
/// Es un **marcador**, como [SpellChoiceEffect]: lo resuelve el compilador,
/// que es quien sabe qué idiomas ya tiene el personaje para no ofrecerlos dos
/// veces. La elección vive en `Character.languageChoices`.
class LanguageChoiceEffect extends Effect {
  /// Clave con la que se guarda la elección.
  final String groupId;

  /// Rótulo para la UI. Vacío significa "usá el nombre del rasgo".
  final String name;

  final int count;

  /// Si el pozo se limita a la tabla de estándar. El Pícaro dice "de las
  /// tablas" —en plural— así que puede tomar uno inusual; un rasgo que diga
  /// "un idioma estándar" declara esto en true.
  final bool standardOnly;

  const LanguageChoiceEffect({
    required this.groupId,
    this.name = '',
    this.count = 1,
    this.standardOnly = false,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'languageChoice',
        'groupId': groupId,
        if (name.isNotEmpty) 'name': name,
        'count': count,
        'standardOnly': standardOnly,
      };
}

/// Declara "elegí [count] conjuros de un pozo filtrado; quedan **siempre
/// preparados**". Conjuros Característicos y Maestría sobre Conjuros del Mago,
/// Descubrimientos Mágicos del Colegio del Conocimiento.
///
/// Es un **marcador**, igual que [ProficiencyChoiceEffect]: el [SheetBuilder]
/// no aplica nada. Lo resuelve el compilador, que es quien tiene el repositorio
/// para filtrar el pozo y el bloque de lanzamiento para saber hasta qué nivel
/// llega. La elección del jugador vive en `Character.spellChoices`.
///
/// Lo elegido se vuelca en `ComputedSheet.alwaysPreparedSpellIds`, que es el
/// punto único por el que el resto del sistema deja de cobrarle cupo de
/// preparados: a partir de ahí nada distingue esto de un conjuro que el
/// contenido concedió con [AlwaysPreparedSpellEffect].
///
/// Dos diferencias con [FeatureChoiceEffect] que conviene tener presentes:
///
/// - **[groupId] es obligatorio y un efecto declara un cupo.** Aquel funde por
///   grupo quedándose con el mayor `count`; [ProficiencyChoiceEffect] suma.
///   Acá ninguna de las dos: cuando la elección crece por tramos se declara
///   **otro grupo**, con el nivel en el id, que es la convención que ya usa la
///   Pericia (`class:bard:expertise-2` y `-9`). Dos efectos con el mismo
///   [groupId] producirían dos cupos leyendo la misma lista guardada.
/// - **[fromClasses] son ids de clase, no de conjuro**, por la misma razón que
///   [GrantSpellEffect.replaceableFrom]: agregar contenido no puede tocar el
///   motor. El pozo sale de la misma consulta que usa la magia de clase.
class SpellChoiceEffect extends Effect {
  /// Identificador del grupo, la clave con la que se guarda la elección.
  final String groupId;

  /// Rótulo para la UI. Vacío significa "usá el nombre del rasgo".
  final String name;

  /// Cuántos conjuros concede.
  final int count;

  /// Nivel mínimo elegible. 0 incluye trucos.
  final int minLevel;

  /// Techo propio del rasgo (Conjuros Característicos: nivel 3 y solo 3).
  /// `null` significa que el rasgo no impone uno.
  final int? maxLevel;

  /// Además, techo por los espacios que el personaje tenga. Es la forma de
  /// "trucos o conjuros para los que tengas espacios" de Descubrimientos
  /// Mágicos, que sube sola al subir de nivel.
  final bool maxLevelFromSlots;

  /// Listas de clase de las que se puede elegir. **Vacío significa todas**,
  /// misma convención que [ProficiencyChoiceEffect.skills].
  final List<String> fromClasses;

  /// Escuelas elegibles. Vacío significa todas.
  final List<String> schools;

  /// Tiempos de lanzamiento elegibles, por coincidencia **exacta**. Maestría
  /// sobre Conjuros pide "tiempo de lanzamiento de una acción", y comparar por
  /// subcadena metería "Acción Adicional".
  ///
  /// Es el filtro más frágil de los cuatro, porque `Spell.castingTime` es texto
  /// libre: un homebrew que escriba el valor distinto queda fuera del pozo en
  /// silencio. Se acepta porque la alternativa —ofrecer conjuros que la regla
  /// prohíbe— es peor, y porque el contenido oficial usa un puñado de valores
  /// que un test vigila.
  final List<String> castingTimes;

  /// Si además se puede lanzar sin gastar espacio, y con qué frecuencia.
  /// `null` es el caso normal: solo queda siempre preparado.
  final InnateSpellUse? freeCast;

  /// Si una elección ya hecha se puede cambiar más adelante.
  final bool replaceable;

  /// Restringe el pozo a los conjuros con la etiqueta Ritual. Lanzador Ritual
  /// es el único caso: "una cantidad de conjuros de nivel 1 con la etiqueta
  /// Ritual igual a tu bonificador por competencia".
  final bool ritualOnly;

  /// El cupo es el bonificador por competencia en vez de [count]. Lo usa
  /// Lanzador Ritual, cuyo pozo crece solo con el nivel en vez de declarar un
  /// grupo por tramo.
  final bool countFromProficiency;

  /// Característica del lanzamiento gratuito cuando el contenido la fija.
  /// La Marca Dracónica Aberrante usa Constitución; sin esto caería en la de
  /// la clase, que para un Guerrero no existe. `null` deja que mande la
  /// elegida por el personaje y, si tampoco hay, la de la clase.
  final Ability? ability;

  const SpellChoiceEffect({
    required this.groupId,
    this.name = '',
    this.count = 1,
    this.minLevel = 0,
    this.maxLevel,
    this.maxLevelFromSlots = false,
    this.fromClasses = const [],
    this.schools = const [],
    this.castingTimes = const [],
    this.freeCast,
    this.replaceable = false,
    this.ritualOnly = false,
    this.countFromProficiency = false,
    this.ability,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'spellChoice',
        'groupId': groupId,
        if (name.isNotEmpty) 'name': name,
        'count': count,
        'minLevel': minLevel,
        if (maxLevel != null) 'maxLevel': maxLevel,
        if (maxLevelFromSlots) 'maxLevelFromSlots': true,
        'fromClasses': fromClasses,
        'schools': schools,
        'castingTimes': castingTimes,
        if (freeCast != null) 'freeCast': freeCast!.toJson(),
        'replaceable': replaceable,
        if (ritualOnly) 'ritualOnly': true,
        if (countFromProficiency) 'countFromProficiency': true,
        if (ability != null) 'ability': ability!.name,
      };
}

/// Suma el modificador de [ability] al daño de un **truco que el personaje ya
/// conoce**, elegido por el jugador: Descarga Agónica.
///
/// No es un [SpellChoiceEffect], aunque la elección se parezca y se guarde en
/// el mismo `Character.spellChoices`. Aquel **concede** conjuros y los vuelca
/// en los siempre preparados; este no concede nada, solo agrega un número a
/// algo que ya se tenía. Si compartieran efecto, elegir un truco para la
/// invocación lo haría aparecer como conocido aunque se lo hubiera olvidado.
///
/// El pozo son los trucos conocidos de alguna lista de [fromClasses] (vacío =
/// todas). La regla pide además "que cause daño", pero los conjuros no tienen
/// daño estructurado: la condición queda en la prosa del rasgo, y elegir uno
/// sin daño no rompe nada, solo no suma.
///
/// Si la fuente se aplica varias veces —la invocación es repetible—, cada
/// copia suma un cupo al mismo [groupId], y un truco no se puede elegir dos
/// veces.
class SpellDamageBonusEffect extends Effect {
  final String groupId;

  /// Rótulo del cupo. Vacío significa "usá el nombre del rasgo".
  final String name;
  final Ability ability;
  final List<String> fromClasses;

  const SpellDamageBonusEffect({
    required this.groupId,
    required this.ability,
    this.name = '',
    this.fromClasses = const [],
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'spellDamageBonus',
        'groupId': groupId,
        if (name.isNotEmpty) 'name': name,
        'ability': ability.name,
        'fromClasses': fromClasses,
      };
}

/// Suma el modificador de [ability] al daño de **todos** los conjuros que pasen
/// el filtro: la Evocación Potenciada del Evocador (INT a los de evocación) y el
/// Lanzamiento Potente del Clérigo y del Druida (SAB a sus trucos).
///
/// A diferencia de [SpellDamageBonusEffect] no hay nada que elegir, así que no
/// abre cupo: el bono aparece solo en cada conjuro que califica.
class SchoolSpellDamageBonusEffect extends Effect {
  /// Escuela tal como la guarda `Spell.school` («Evocación»). `null` es
  /// cualquiera.
  final String? school;

  /// Solo trucos.
  final bool cantripsOnly;
  final Ability ability;

  /// Listas de clase de las que tiene que ser el conjuro (vacío = todas): la
  /// regla dice «conjuro de mago».
  final List<String> fromClasses;

  const SchoolSpellDamageBonusEffect({
    this.school,
    this.cantripsOnly = false,
    required this.ability,
    this.fromClasses = const [],
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'schoolSpellDamageBonus',
        if (school != null) 'school': school,
        if (cantripsOnly) 'cantripsOnly': true,
        'ability': ability.name,
        'fromClasses': fromClasses,
      };
}

/// Envuelve efectos que **solo aplican a partir de [minLevel]**.
///
/// Existe porque una dote se aplica entera y sin nivel, mientras que un rasgo de
/// clase o subclase hereda el suyo de `featuresUpTo`. Cuando un catálogo de
/// [FeatureChoiceEffect] tiene que crecer por tramos —la tabla de conjuros del
/// Círculo de la Tierra escalona 3/5/7/9 y su resistencia llega a 10— la dote
/// necesita declarar ese nivel por su cuenta.
///
/// **Lo expande [CharacterCompiler] en `applySource`, no [SheetBuilder]**, y la
/// diferencia importa. El compilador guarda la lista de efectos de cada fuente
/// para las pasadas que resuelven competencias, Pericia y elección de conjuros,
/// y esas pasadas hacen `whereType<...>()` sobre ella. Si el desenvuelto viviera
/// en el builder, la lista guardada conservaría el envoltorio y una elección
/// escalonada por nivel sería **invisible** para ellas: un defecto que entraría
/// en verde. Expandir antes de repartir es la única forma de que todas vean lo
/// mismo.
///
/// [minLevel] es nivel de **personaje**, no de clase. Hoy son el mismo número
/// —cada personaje usa una sola clase— y un futuro multiclase tendrá que
/// revisarlo, igual que `featuresUpTo`.
class LeveledEffect extends Effect {
  final int minLevel;
  final List<Effect> effects;

  const LeveledEffect({required this.minLevel, required this.effects});

  @override
  Map<String, dynamic> toJson() => {
        'type': 'leveled',
        'minLevel': minLevel,
        'effects': [for (final e in effects) e.toJson()],
      };
}

/// El ataque de mano secundaria suma el modificador de característica al daño.
///
/// Por la regla 2024 ese modificador se omite cuando es **positivo**; este
/// efecto lo devuelve. Hoy solo lo concede el estilo Combate con Dos Armas,
/// pero el motor no pregunta por esa dote: pregunta por el efecto, así un
/// homebrew puede conceder lo mismo sin tocar código.
class OffHandAbilityDamageEffect extends Effect {
  const OffHandAbilityDamageEffect();
  @override
  Map<String, dynamic> toJson() => {'type': 'offHandAbilityDamage'};
}

/// El personaje obtiene Inspiración Heroica al terminar un descanso largo
/// (rasgo Ingenioso del Humano).
///
/// **No es un [ResourceEffect] a propósito.** Como recurso se renderizaría
/// solo y el descanso ya lo recargaría, pero un recurso declarado por el
/// Humano dejaría al elfo sin poder tenerla nunca — y la Inspiración Heroica
/// se la concede el DM a quien quiera. Por eso el estado vive en
/// Efectos que rigen **solo con armadura puesta** (el escudo no cuenta): lo
/// que da la Armadura Arcana del Armero según su modelo.
///
/// Lo desenvuelve el compilador antes de repartir, igual que [LeveledEffect],
/// y por el mismo motivo: así las pasadas que filtran por tipo ven lo mismo
/// que el builder.
class WhileArmoredEffect extends Effect {
  final List<Effect> effects;
  const WhileArmoredEffect(this.effects);
  @override
  Map<String, dynamic> toJson() => {
        'type': 'whileArmored',
        'effects': [for (final e in effects) e.toJson()],
      };
}

/// Un arma que da un rasgo y no la mochila: el arma especial de cada modelo
/// de la Armadura Arcana. Aparece como un ataque más y pasa por las mismas
/// reglas de arma (Ataque Adicional, maestrías no tiene).
///
/// Un mismo [id] declarado de nuevo reemplaza al anterior, así que el dado o
/// el bono que suben con el nivel se escriben como `leveled` con el arma
/// entera.
class GrantedWeaponEffect extends Effect {
  final String id;
  final String name;
  final String damageDice;
  final String damageType;

  /// Las de un arma del catálogo: `reach`, `ranged`… Cuenta como arma simple.
  final List<String> properties;

  /// Características que puede usar además de las normales (el Armero ataca
  /// con INT).
  final List<Ability> abilityOptions;

  /// Bono al ataque y al daño (Armero Mejorado: +1).
  final int bonus;

  /// Alcance en pies, como en `Weapon`; 0 si no tiene.
  final int rangeNormal;
  final int rangeLong;

  /// Dado que se tira aparte al acertar, como
  /// [WeaponRuleEffect.extraDamageDice]: el 1d6 de relámpago del Lanzarrayos.
  /// El «una vez por turno» queda en el texto, igual que en la Furia Divina.
  final String? extraDamageDice;
  final String? extraDamageType;

  const GrantedWeaponEffect({
    required this.id,
    required this.name,
    required this.damageDice,
    required this.damageType,
    this.properties = const [],
    this.abilityOptions = const [],
    this.bonus = 0,
    this.rangeNormal = 0,
    this.rangeLong = 0,
    this.extraDamageDice,
    this.extraDamageType,
    this.bonusAction = false,
  });

  /// Se ataca con acción adicional (la segunda Hoja Psíquica): Ataque
  /// Adicional no la multiplica.
  final bool bonusAction;

  @override
  Map<String, dynamic> toJson() => {
        'type': 'grantedWeapon',
        'id': id,
        'name': name,
        'damageDice': damageDice,
        'damageType': damageType,
        if (properties.isNotEmpty) 'properties': properties,
        if (abilityOptions.isNotEmpty)
          'abilityOptions': [for (final a in abilityOptions) a.name],
        if (bonus != 0) 'bonus': bonus,
        if (rangeNormal != 0) 'rangeNormal': rangeNormal,
        if (rangeLong != 0) 'rangeLong': rangeLong,
        if (extraDamageDice != null) 'extraDamageDice': extraDamageDice,
        if (extraDamageType != null) 'extraDamageType': extraDamageType,
        if (bonusAction) 'bonusAction': true,
      };
}

/// La armadura no le exige Fuerza (Armadura Arcana): la advertencia de «tu
/// velocidad baja 10 pies» no aplica.
class NoArmorStrengthRequirementEffect extends Effect {
  const NoArmorStrengthRequirementEffect();
  @override
  Map<String, dynamic> toJson() => {'type': 'noArmorStrengthRequirement'};
}

/// `CombatState.heroicInspiration` y esto solo declara *quién la gana solo*.
///
/// ponytail: el Guerrero Heroico del Campeón la gana al empezar su turno y la
/// dote Músico se la reparte a los aliados tras un descanso. Ninguno de los dos
/// entra por acá, porque su disparador no es el descanso largo del propio
/// personaje; siguen siendo texto de rasgo hasta que ese disparador exista.
class HeroicInspirationOnLongRestEffect extends Effect {
  const HeroicInspirationOnLongRestEffect();
  @override
  Map<String, dynamic> toJson() => {'type': 'heroicInspirationOnLongRest'};
}

/// Suma la mitad del bonificador por competencia, redondeada hacia abajo, a
/// las pruebas de habilidades en las que el personaje no es competente
/// (Aprendiz de Mucho del Bardo).
///
/// Solo habilidades: el SRD 2024 lo acota a «una prueba de característica que
/// utilice una habilidad en la que no seas competente», así que la iniciativa
/// y las pruebas sin habilidad no lo llevan, aunque en 2014 sí.
class HalfProficiencyUnskilledEffect extends Effect {
  const HalfProficiencyUnskilledEffect();
  @override
  Map<String, dynamic> toJson() => {'type': 'halfProficiencyUnskilled'};
}

/// Filtro serializable para reglas que modifican ataques con armas.
///
/// No resuelve inventario ni consulta catálogos: es solo la parte declarativa.
/// [CharacterCompiler] lo cruza con cada arma equipada. Los campos nulos o las
/// listas vacías significan "sin restricción", de modo que el mismo mecanismo
/// sirve tanto para todas las armas mágicas como para una familia concreta.
///
/// El golpe sin armas **no es un arma** y ningún filtro lo alcanza salvo que
/// lo pida con [unarmed]. Es la regla 2024 y es también lo seguro: Duelo o
/// Tiro con Arco no pueden empezar a sumarle al puño solo porque el filtro
/// dice «cuerpo a cuerpo».
class WeaponFilter {
  final bool? magic;
  final bool? melee;
  final List<String> categories;
  final List<String> properties;

  /// `true` apunta **solo** al golpe sin armas; lo demás del filtro se ignora.
  /// Para «armas cuerpo a cuerpo y golpes sin armas» se declaran dos reglas.
  final bool unarmed;

  const WeaponFilter({
    this.magic,
    this.melee,
    this.categories = const [],
    this.properties = const [],
    this.unarmed = false,
  });

  bool get isEmpty =>
      magic == null &&
      melee == null &&
      categories.isEmpty &&
      properties.isEmpty &&
      !unarmed;

  Map<String, dynamic> toJson() => {
        if (magic != null) 'magic': magic,
        if (melee != null) 'melee': melee,
        if (categories.isNotEmpty) 'categories': categories,
        if (properties.isNotEmpty) 'properties': properties,
        if (unarmed) 'unarmed': true,
      };

  factory WeaponFilter.fromJson(Map<String, dynamic>? json) => WeaponFilter(
        unarmed: json?['unarmed'] as bool? ?? false,
        magic: json?['magic'] as bool?,
        melee: json?['melee'] as bool?,
        categories: (json?['categories'] as List? ?? const [])
            .whereType<String>()
            .toList(),
        properties: (json?['properties'] as List? ?? const [])
            .whereType<String>()
            .toList(),
      );
}

/// Elección de ejemplares de arma para que otras reglas puedan apuntarlos.
///
/// El efecto no conoce inventario ni clases. Declara dos vías independientes:
/// [existingFilter] permite vincular un ejemplar que el personaje ya lleva y
/// [createFilter] permite crear uno desde el catálogo de armas. `null` impide
/// esa vía; un filtro vacío permite cualquier arma.
class TargetChoiceEffect extends Effect {
  final String groupId;
  final String name;
  final int count;
  final bool replaceable;
  final WeaponFilter? existingFilter;
  final WeaponFilter? createFilter;

  const TargetChoiceEffect({
    required this.groupId,
    required this.name,
    this.count = 1,
    this.replaceable = false,
    this.existingFilter,
    this.createFilter,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'targetChoice',
        'groupId': groupId,
        'name': name,
        'count': count,
        if (replaceable) 'replaceable': true,
        if (existingFilter != null) 'existingFilter': existingFilter!.toJson(),
        if (createFilter != null) 'createFilter': createFilter!.toJson(),
      };
}

/// Modificadores que una fuente aplica a los ataques de armas que coincidan.
///
/// Es deliberadamente una regla de **arma**, no de clase: el Herrero de
/// Batalla puede ofrecer Inteligencia para toda arma mágica, mientras que una
/// regla con [targetGroupId] puede quedar limitada al ejemplar elegido por un
/// vínculo. El motor nunca necesita preguntar qué clase o dote la concedió.
class WeaponRuleEffect extends Effect {
  /// Grupo de objetivo dinámico. Null aplica la regla solo por [filter].
  final String? targetGroupId;
  final WeaponFilter filter;
  final bool grantsProficiency;
  final List<Ability> abilityOptions;
  final List<String> damageTypeOptions;
  final bool spellcastingFocus;

  /// Ataques adicionales permitidos con el arma. Como Ataque Adicional, no se
  /// acumulan entre fuentes: al resolver gana el mayor.
  final int extraAttacks;

  /// Bonos fijos al ataque y al daño: Tiro con Arco, Duelo.
  final int attackBonus;
  final int damageBonus;

  /// Suma el modificador de esta característica al ataque, mínimo +1: el Arma
  /// Sagrada suma Carisma. Se resuelve al armar el ataque, que es cuando se
  /// conocen los modificadores finales.
  final Ability? attackBonusAbility;

  /// Solo cuando el arma se empuña en una mano y no hay otra arma equipada,
  /// que es la condición de Duelo. El escudo no es un arma y no cuenta.
  final bool aloneInOneHand;

  /// Dados de daño que se suman en cada acierto, con su propio tipo: los
  /// Golpes Radiantes del Paladín (1d8 radiante). Van aparte de
  /// [damageBonus] porque no se suman al número del arma sino que se tiran
  /// al lado, y la resistencia del objetivo se mira por tipo.
  final String? extraDamageDice;

  /// Tipo de [extraDamageDice]. Con `|` son opciones que el jugador elige al
  /// pegar: la Furia Divina del Fanático es `necrotic|radiant`.
  final String? extraDamageType;

  /// Suma a [extraDamageDice] el nivel de la fuente dividido por esto
  /// (redondeando hacia abajo): «1d6 más la mitad de tu nivel de Bárbaro» es
  /// `2`. Lo resuelve el builder, que es quien sabe el nivel.
  final int? extraDamageLevelDivisor;

  /// Dado que reemplaza al del arma **si es mayor**: el de Artes Marciales
  /// (1d6 → 1d12) o el 1d4 del Matón de Taberna. Si varias reglas lo dan, gana
  /// el mayor; los tramos por nivel se declaran con `leveled`.
  final String? damageDie;

  /// La regla se apaga con armadura puesta o escudo empuñado: Artes Marciales
  /// y el Daño Bárdico de la Danza.
  final bool requiresNoArmor;

  /// La regla solo vale si **cada** arma en la mano coincide con alguno de
  /// estos filtros; con las manos vacías vale siempre. Es el «desarmado o
  /// empuñando únicamente armas de monje» de Artes Marciales: con una espada
  /// larga en la mano, ni el puño recibe el dado. Vacío = sin condición.
  final List<WeaponFilter> onlyWielding;

  /// Suma una fila aparte para atacar como acción adicional: el golpe sin
  /// armas extra de Artes Marciales. Solo tiene sentido con
  /// `filter.unarmed`, que es lo único que no depende de qué hay en la mano.
  final bool bonusActionAttack;

  /// Resultado mínimo del d20 que es crítico con las armas que coinciden:
  /// 19 con Crítico Mejorado, 18 con Crítico Superior. Gana el menor.
  final int? critRange;

  /// La regla vale solo si el ataque termina usando esta característica: el
  /// daño de Furia es para «un ataque que use la Fuerza», con arma o sin
  /// armas, y no para un tipo de arma. Se mira **después** de elegir la
  /// característica, así que no sirve para ofrecer una opción nueva.
  final Ability? whenAbility;

  const WeaponRuleEffect({
    this.targetGroupId,
    this.filter = const WeaponFilter(),
    this.grantsProficiency = false,
    this.abilityOptions = const [],
    this.damageTypeOptions = const [],
    this.spellcastingFocus = false,
    this.extraAttacks = 0,
    this.attackBonus = 0,
    this.attackBonusAbility,
    this.damageBonus = 0,
    this.aloneInOneHand = false,
    this.extraDamageDice,
    this.extraDamageType,
    this.damageDie,
    this.requiresNoArmor = false,
    this.onlyWielding = const [],
    this.bonusActionAttack = false,
    this.critRange,
    this.whenAbility,
    this.extraDamageLevelDivisor,
  });

  /// La misma regla con [extraDamageDice] reemplazado: el builder la usa para
  /// dejar resuelto el «más la mitad de tu nivel».
  WeaponRuleEffect withExtraDamageDice(String dice) => WeaponRuleEffect(
        targetGroupId: targetGroupId,
        filter: filter,
        grantsProficiency: grantsProficiency,
        abilityOptions: abilityOptions,
        damageTypeOptions: damageTypeOptions,
        spellcastingFocus: spellcastingFocus,
        extraAttacks: extraAttacks,
        attackBonus: attackBonus,
        attackBonusAbility: attackBonusAbility,
        damageBonus: damageBonus,
        aloneInOneHand: aloneInOneHand,
        extraDamageDice: dice,
        extraDamageType: extraDamageType,
        damageDie: damageDie,
        requiresNoArmor: requiresNoArmor,
        onlyWielding: onlyWielding,
        bonusActionAttack: bonusActionAttack,
        critRange: critRange,
        whenAbility: whenAbility,
      );

  @override
  Map<String, dynamic> toJson() => {
        'type': 'weaponRule',
        if (targetGroupId != null) 'targetGroupId': targetGroupId,
        if (!filter.isEmpty) 'filter': filter.toJson(),
        if (grantsProficiency) 'grantsProficiency': true,
        if (abilityOptions.isNotEmpty)
          'abilityOptions': abilityOptions.map((a) => a.name).toList(),
        if (damageTypeOptions.isNotEmpty)
          'damageTypeOptions': damageTypeOptions,
        if (spellcastingFocus) 'spellcastingFocus': true,
        if (extraAttacks != 0) 'extraAttacks': extraAttacks,
        if (attackBonus != 0) 'attackBonus': attackBonus,
        if (attackBonusAbility != null)
          'attackBonusAbility': attackBonusAbility!.name,
        if (damageBonus != 0) 'damageBonus': damageBonus,
        if (aloneInOneHand) 'aloneInOneHand': true,
        if (extraDamageDice != null) 'extraDamageDice': extraDamageDice,
        if (extraDamageType != null) 'extraDamageType': extraDamageType,
        if (damageDie != null) 'damageDie': damageDie,
        if (requiresNoArmor) 'requiresNoArmor': true,
        if (onlyWielding.isNotEmpty)
          'onlyWielding': [for (final f in onlyWielding) f.toJson()],
        if (bonusActionAttack) 'bonusActionAttack': true,
        if (critRange != null) 'critRange': critRange,
        if (whenAbility != null) 'whenAbility': whenAbility!.name,
        if (extraDamageLevelDivisor != null)
          'extraDamageLevelDivisor': extraDamageLevelDivisor,
      };
}

/// Cantidad de armas en las que se puede elegir Maestría (Guerrero 2024: 3).
class WeaponMasterySlotsEffect extends Effect {
  final int count;
  const WeaponMasterySlotsEffect(this.count);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'weaponMasterySlots', 'count': count};
}

/// Cuántos objetos mágicos puede tener sintonizados el personaje: el Artífice
/// llega a 4, 5 y 6 y el Ladrón a 4. Gana el mayor, como con las maestrías,
/// así cada tramo declara el total y no el incremento. Sin efecto vale la
/// regla general, `baseAttunementSlots`.
class AttunementSlotsEffect extends Effect {
  final int count;
  const AttunementSlotsEffect(this.count);
  @override
  Map<String, dynamic> toJson() => {'type': 'attunementSlots', 'count': count};
}

/// Un estado que el personaje prende y apaga en la mesa: la Furia, la
/// Transformación del Cambiante, la Revelación Celestial.
///
/// Mientras está activo, el compilador aplica [effects] —y los de la
/// [variants] elegida al activarlo— como una fuente más. No hay una función
/// aparte que «transforme» la ficha como `applyWildShape`: una resistencia,
/// una ventaja o una regla de arma pasan por la misma maquinaria que las de
/// cualquier rasgo, y la vista del DM, que compila la ficha del jugador, ve
/// la Furia sin enterarse de que existe.
///
/// Si declara [resourceId], activarlo gasta un uso de ese recurso. La
/// duración no se modela: se termina a mano, al llegar a 0 PG o al descansar
/// (ver `CombatOps`).
///
/// Los [effects] heredan el nivel de la fuente que declara el estado, así
/// que los tramos van con `leveled` como en cualquier rasgo de clase.
class ActiveModeEffect extends Effect {
  final String id;
  final String name;
  final String? resourceId;

  /// No se puede activar con armadura pesada puesta, y ponérsela lo apaga
  /// (la Furia).
  final bool endsInHeavyArmor;

  /// Mientras está activo no se lanzan conjuros ni se mantiene la
  /// concentración (la Furia). Hoy la ficha solo lo dice; no bloquea nada.
  final bool noSpellcasting;

  /// Quedar incapacitado lo termina. La Furia y el Vuelo Dracónico sí; la
  /// Forma Grande, la Revelación Celestial y la Transformación del
  /// Cambiaformas duran lo suyo aunque el personaje caiga.
  final bool endsWhenIncapacitated;

  /// PG temporales al activarlo, por bonificador por competencia: la
  /// Transformación del Cambiaformas da el doble.
  final int tempHpPerProficiency;

  /// Solo se puede prender con este otro estado activo, y se apaga con él: el
  /// Poder de lo Salvaje se elige al entrar en Furia.
  final String? requiresMode;

  /// Se eligen **varias** variantes a la vez y cada una gasta un uso del
  /// recurso: la Revelación en Carne da un beneficio por punto de hechicería.
  final bool multiSelect;

  final List<Effect> effects;

  /// Opciones que se eligen **cada vez** que se activa (Oso, Águila o Lobo
  /// del Corazón Salvaje). Vacío: el estado no tiene variantes.
  final List<ActiveModeVariant> variants;

  const ActiveModeEffect({
    required this.id,
    required this.name,
    this.resourceId,
    this.endsInHeavyArmor = false,
    this.noSpellcasting = false,
    this.endsWhenIncapacitated = true,
    this.tempHpPerProficiency = 0,
    this.requiresMode,
    this.multiSelect = false,
    this.effects = const [],
    this.variants = const [],
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'activeMode',
        'id': id,
        'name': name,
        if (resourceId != null) 'resourceId': resourceId,
        if (endsInHeavyArmor) 'endsInHeavyArmor': true,
        if (noSpellcasting) 'noSpellcasting': true,
        if (!endsWhenIncapacitated) 'endsWhenIncapacitated': false,
        if (tempHpPerProficiency != 0)
          'tempHpPerProficiency': tempHpPerProficiency,
        if (requiresMode != null) 'requiresMode': requiresMode,
        if (multiSelect) 'multiSelect': true,
        'effects': [for (final e in effects) e.toJson()],
        if (variants.isNotEmpty)
          'variants': [for (final v in variants) v.toJson()],
      };
}

/// Una de las opciones de un [ActiveModeEffect].
class ActiveModeVariant {
  final String id;
  final String name;

  /// Qué hace, para el diálogo en que se elige. Hace falta aunque la variante
  /// tenga efectos: el Águila y el Lobo no cambian ningún número de la ficha
  /// y su regla vive solo acá.
  final String description;
  final List<Effect> effects;

  /// Sus efectos no rigen con armadura puesta (el escudo no cuenta): el
  /// Halcón vuela «si no llevás armadura». La variante sigue elegida.
  final bool requiresNoArmor;

  const ActiveModeVariant({
    required this.id,
    required this.name,
    this.description = '',
    this.effects = const [],
    this.requiresNoArmor = false,
  });

  factory ActiveModeVariant.fromJson(Map<String, dynamic> j) =>
      ActiveModeVariant(
        id: j['id'] as String,
        name: j['name'] as String,
        description: j['description'] as String? ?? '',
        effects: Effect.listFromJson(j['effects']),
        requiresNoArmor: j['requiresNoArmor'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (description.isNotEmpty) 'description': description,
        if (requiresNoArmor) 'requiresNoArmor': true,
        'effects': [for (final e in effects) e.toJson()],
      };
}

/// Le agrega algo a un estado activable que declaró **otra** fuente: la
/// subclase que cambia la Furia de la clase (Corazón Salvaje, Fanático,
/// Árbol del Mundo, Berserker).
///
/// Es un efecto aparte y no una segunda declaración de [ActiveModeEffect] con
/// el mismo id porque esa reemplazaría a la primera —gana la de mayor
/// nivel—, y la Furia del Fanático tiene que seguir siendo la Furia: mismas
/// resistencias, mismo daño, más lo suyo.
///
/// Los [effects] se aplican con el nivel de la fuente que extiende, así que
/// sus tramos van con `leveled` como en cualquier rasgo.
class ModeExtensionEffect extends Effect {
  final String modeId;
  final List<Effect> effects;
  final List<ActiveModeVariant> variants;

  /// PG temporales al activar, por nivel de la fuente: la Vitalidad del Árbol
  /// da tantos como el nivel de Bárbaro.
  final int tempHpPerLevel;

  /// Estados que terminan al activarlo: la Furia Irracional del Berserker
  /// termina asustado y hechizado.
  final List<String> endsConditions;

  const ModeExtensionEffect({
    required this.modeId,
    this.effects = const [],
    this.variants = const [],
    this.tempHpPerLevel = 0,
    this.endsConditions = const [],
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'modeExtension',
        'modeId': modeId,
        if (effects.isNotEmpty)
          'effects': [for (final e in effects) e.toJson()],
        if (variants.isNotEmpty)
          'variants': [for (final v in variants) v.toJson()],
        if (tempHpPerLevel != 0) 'tempHpPerLevel': tempHpPerLevel,
        if (endsConditions.isNotEmpty) 'endsConditions': endsConditions,
      };
}

/// Dados de un rasgo que crecen con el nivel y no son un recurso: el Ataque
/// Furtivo (1d6 a 10d6). Lo que sí es un recurso lleva sus dados en
/// [ResourceEffect.damageByLevel].
///
/// Los tramos son del nivel **de la fuente**: el de Pícaro para el Ataque
/// Furtivo, no el del personaje, que en un multiclase daría de más. La ficha
/// lo muestra con el nombre del rasgo, así que el efecto no lleva texto.
class ScalingDiceEffect extends Effect {
  final Map<int, String> byLevel;
  const ScalingDiceEffect(this.byLevel);
  @override
  Map<String, dynamic> toJson() => {
        'type': 'scalingDice',
        'byLevel': {for (final e in byLevel.entries) '${e.key}': e.value},
      };
}

/// Ataques adicionales por acción de Ataque (Guerrero nivel 5+).
class ExtraAttackEffect extends Effect {
  final int extra;
  const ExtraAttackEffect(this.extra);
  @override
  Map<String, dynamic> toJson() => {'type': 'extraAttack', 'extra': extra};
}

class BonusMaxHpFlatEffect extends Effect {
  final int amount;
  const BonusMaxHpFlatEffect(this.amount);
  @override
  Map<String, dynamic> toJson() => {'type': 'bonusMaxHpFlat', 'amount': amount};
}

/// PG máximos adicionales por nivel.
///
/// Por defecto el nivel es el del personaje: Duro (+2) y Dureza Enana (+1).
/// [perClassLevel] usa el nivel de la clase que concede el rasgo. Resistencia
/// Dracónica es 1 por nivel de Hechicero, que es lo mismo que «+3 al obtener
/// el rasgo en nivel 3 y +1 por cada nivel de Hechicero que venga después».
class BonusMaxHpPerLevelEffect extends Effect {
  final int perLevel;
  final bool perClassLevel;
  const BonusMaxHpPerLevelEffect(this.perLevel, {this.perClassLevel = false});
  @override
  Map<String, dynamic> toJson() => {
        'type': 'bonusMaxHpPerLevel',
        'perLevel': perLevel,
        if (perClassLevel) 'perClassLevel': true,
      };
}

/// Bonus plano a la Clase de Armadura (p.ej. estilo de combate Defensa).
/// (El condicionamiento "solo con armadura" es un refinamiento futuro; por
/// ahora se aplica de forma plana.)
/// A qué tirada se aplica una [AdvantageEffect].
enum AdvantageRoll {
  savingThrow('save'),
  abilityCheck('check'),
  initiative('initiative'),
  deathSave('deathSave');

  final String key;
  const AdvantageRoll(this.key);

  static AdvantageRoll fromKey(String key) =>
      values.firstWhere((r) => r.key == key);
}

/// Ventaja permanente en un tipo de tirada: la Astucia Gnoma, Sentir el
/// Peligro, Instinto Salvaje.
///
/// La ficha **solo la muestra**: los dados se tiran en la mesa y el número de
/// la salvación no cambia. Existe para que la ventaja aparezca al lado de la
/// tirada a la que se aplica, en vez de perdida en la prosa de un rasgo.
///
/// Lo que la acota es estructurado y no prosa, así no hay texto que traducir y
/// la ficha puede decidir dónde mostrarla:
/// - [abilities] y [skill] dicen qué salvación o prueba; vacío y null es
///   «todas».
/// - [conditions] son ids de estado: la ventaja vale para evitarlos o
///   terminarlos (la Resistencia Enana contra `poisoned`).
/// - [vsSpells] la limita a las salvaciones contra conjuros (Abjurador).
///
/// Las que dependen de un estado activable (Furia, Forma Grande) no van acá:
/// esperan a que ese estado exista en la ficha.
class AdvantageEffect extends Effect {
  final AdvantageRoll roll;
  final List<Ability> abilities;
  final String? skill;
  final List<String> conditions;
  final bool vsSpells;

  const AdvantageEffect({
    required this.roll,
    this.abilities = const [],
    this.skill,
    this.conditions = const [],
    this.vsSpells = false,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'advantage',
        'roll': roll.key,
        if (abilities.isNotEmpty)
          'abilities': abilities.map((a) => a.name).toList(),
        if (skill != null) 'skill': skill,
        if (conditions.isNotEmpty) 'conditions': conditions,
        if (vsSpells) 'vsSpells': true,
      };
}

class ArmorClassBonusEffect extends Effect {
  final int amount;
  const ArmorClassBonusEffect(this.amount);
  @override
  Map<String, dynamic> toJson() =>
      {'type': 'armorClassBonus', 'amount': amount};
}

/// Bonificador permanente a la iniciativa, que la ficha suma al mod. de
/// Destreza.
///
/// Existe por la dote Alerta (2024), que suma el bonificador por competencia,
/// y por Emboscador Temible (Acechador en la Penumbra), que suma el mod. de
/// Sabiduría. Los dos se guardan como referencia y no como número porque
/// cambian solos: el bonificador sube con el nivel y la Sabiduría con una
/// mejora de característica, y un `amount` fijo quedaría viejo.
///
/// Las ventajas a la iniciativa (Instinto Salvaje, Asesinar) no son esto —no
/// mueven el modificador— y siguen como rasgo pasivo, igual que los dados que
/// se tiran en el momento (Atlas del Aventurero, Juego de Pies Acompasado).
class InitiativeBonusEffect extends Effect {
  final int amount;

  /// Suma además el bonificador por competencia del nivel total.
  final bool addProficiency;

  /// Suma además el modificador de esta característica, con piso en 0: las
  /// reglas que lo dan dicen "podés sumar", y nadie elige sumar un negativo.
  final Ability? fromAbility;

  const InitiativeBonusEffect({
    this.amount = 0,
    this.addProficiency = false,
    this.fromAbility,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'initiativeBonus',
        'amount': amount,
        'addProficiency': addProficiency,
        if (fromAbility != null) 'fromAbility': fromAbility!.name,
      };
}

/// Defensa sin Armadura: cuando no se lleva armadura, la CA base pasa a ser
/// 10 + mod. de Destreza + mod. de [ability]. El Bárbaro usa Constitución y el
/// Monje Sabiduría. Si hay armadura equipada, este efecto se ignora.
///
/// [allowShield]: el Bárbaro conserva la Defensa sin Armadura con escudo; el
/// Monje la pierde si empuña un escudo (regla 2024).
class UnarmoredDefenseEffect extends Effect {
  final Ability ability;
  final bool allowShield;
  const UnarmoredDefenseEffect(this.ability, {this.allowShield = false});
  @override
  Map<String, dynamic> toJson() => {
        'type': 'unarmoredDefense',
        'ability': ability.name,
        'allowShield': allowShield,
      };
}

/// Movimiento sin Armadura: aumenta la velocidad en [feet] pies, pero **solo
/// mientras no se lleve armadura** (el Monje también lo pierde con escudo). Se
/// acumula con otros del mismo tipo (Monje: +10/+15/+20 por nivel).
///
/// [allowShield]: si un escudo no anula el bono (Bárbaro sí lo permite; Monje no).
/// [heavyArmorOnly]: si solo la armadura **pesada** lo anula (Movimiento Rápido
/// del Bárbaro), en vez de cualquier armadura (Monje).
class UnarmoredMovementEffect extends Effect {
  final int feet;
  final bool allowShield;
  final bool heavyArmorOnly;
  const UnarmoredMovementEffect(
    this.feet, {
    this.allowShield = false,
    this.heavyArmorOnly = false,
  });
  @override
  Map<String, dynamic> toJson() => {
        'type': 'unarmoredMovement',
        'feet': feet,
        'allowShield': allowShield,
        'heavyArmorOnly': heavyArmorOnly,
      };
}

/// Concede lanzamiento de conjuros: característica de lanzamiento, progresión de
/// espacios, forma de obtención (preparados/conocidos) y de qué lista de clase
/// se nutre. La CD y el bono de ataque de conjuro se derivan en la ficha.
class SpellcastingEffect extends Effect {
  final Ability ability;
  final CasterProgression progression;
  final SpellPreparation preparation;

  /// Cuándo se cambian los preparados (solo dice algo con `prepared`).
  final PreparedSwap preparedSwap;

  /// Id de la lista de conjuros de la que se nutre (p.ej. 'wizard').
  final String spellList;

  /// Trucos conocidos a nivel 1 (por simplicidad, valor base; el escalado por
  /// nivel puede refinarse luego con efectos gated).
  final int cantripsKnown;

  /// Niveles de **clase** en los que se gana un truco adicional. `null`
  /// conserva el escalado por defecto (+1 al nivel de clase 4 y +1 al 10;
  /// para `third`, solo +1 al nivel de clase 10). El Artífice, con trucos a
  /// niveles 10 y 14, declara los suyos. Es el nivel de la clase y no el del
  /// personaje: si no, un Guerrero 9 / Mago 1 se lleva los trucos del 4 y del 10.
  final List<int>? cantripIncreases;

  const SpellcastingEffect({
    required this.ability,
    required this.progression,
    required this.preparation,
    this.preparedSwap = PreparedSwap.longRestAll,
    required this.spellList,
    this.cantripsKnown = 0,
    this.cantripIncreases,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'spellcasting',
        'ability': ability.name,
        'progression': progression.toJson(),
        'preparation': preparation.toJson(),
        'preparedSwap': preparedSwap.toJson(),
        'spellList': spellList,
        'cantripsKnown': cantripsKnown,
        if (cantripIncreases != null) 'cantripIncreases': cantripIncreases,
      };
}

/// Plantilla de un recurso consumible (Segundo Aliento, Oleada de Acción).
///
/// El máximo puede ser fijo ([max]), escalar con el nivel de personaje
/// ([maxPerLevel] = true, p.ej. Puntos de Enfoque del Monje = nivel de Monje),
/// escalar con un modificador de característica ([maxFromAbility], p.ej.
/// Magia de Manitas del Artífice = mod. de Inteligencia) o escalar con el
/// bonificador por competencia ([maxFromProficiency], p.ej. Linaje gigante del
/// Goliat y Ataque de aliento del Dracónido).
///
/// Cómo entra [max] en cada caso:
/// - con [maxPerLevel] es el término constante y **se suma** al nivel, para
///   pozos del tipo "1 + nivel de Brujo" (Luz Sanadora del Patrón Celestial);
///   con `max: 0` queda el nivel pelado, que es el caso del Monje y el
///   Hechicero. [levelMultiplier] multiplica el nivel antes de sumar: la
///   reserva de Imponer las Manos es 5 × nivel de Paladín;
/// - con [maxFromAbility] es el piso (normalmente 1, "mínimo una vez");
/// - con [maxFromProficiency] se ignora, porque el bonificador nunca baja de 2.
///   Ahí el que escala es [proficiencyMultiplier], para "dos veces tu
///   bonificador por competencia" (Energía Psiónica del Guerrero Psiónico y de
///   la Cuchilla Espiritual).
///
/// Para recursos con tramos por nivel (p.ej. Furia del Bárbaro: 2/3/4/5/6) se
/// declaran varios ResourceEffect con el mismo [id] a distintos niveles: el de
/// mayor nivel aplicable sobrescribe a los previos. Eso depende de que los
/// rasgos lleguen ordenados por nivel, que es lo que garantiza
/// `featuresUpToLevel`.
class ResourceEffect extends Effect {
  final String id;
  final String name;
  final int max;
  final RechargeOn recharge;
  final int shortRestRecovery;
  final String description;
  final bool maxPerLevel;

  /// Factor sobre el nivel. Solo se lee cuando [maxPerLevel] es true.
  final int levelMultiplier;

  /// Se gasta en cantidades y no de a un uso: una reserva de puntos que se
  /// reparte (Imponer las Manos). La ficha la muestra como número y pregunta
  /// cuánto gastar, porque 100 casilleros no se leen y curar 7 PG eran
  /// siete toques.
  final bool pool;
  final Ability? maxFromAbility;
  final bool maxFromProficiency;

  /// Factor sobre el bonificador por competencia. Solo se lee cuando
  /// [maxFromProficiency] es true.
  final int proficiencyMultiplier;

  /// Característica de la CD que impone el uso (8 + mod. + competencia), o
  /// null si no pide salvación. Existe por el Ataque de Aliento: la prosa ya
  /// decía la fórmula, pero la ficha mostraba solo los usos y el jugador
  /// tenía que hacer la cuenta en la mesa.
  final Ability? saveDcAbility;

  /// Salvación que hace el objetivo contra [saveDcAbility].
  final Ability? saveAbility;

  /// Dados de daño por tramo de nivel de personaje: gana el mayor tramo
  /// alcanzado. Vacío si el uso no causa daño.
  final Map<int, String> damageByLevel;

  const ResourceEffect({
    required this.id,
    required this.name,
    required this.max,
    required this.recharge,
    this.shortRestRecovery = 0,
    this.description = '',
    this.maxPerLevel = false,
    this.levelMultiplier = 1,
    this.pool = false,
    this.maxFromAbility,
    this.maxFromProficiency = false,
    this.proficiencyMultiplier = 1,
    this.saveDcAbility,
    this.saveAbility,
    this.damageByLevel = const {},
  });
  @override
  Map<String, dynamic> toJson() => {
        'type': 'resource',
        'id': id,
        'name': name,
        'max': max,
        'recharge': _rechargeToJson(recharge),
        if (shortRestRecovery > 0) 'shortRestRecovery': shortRestRecovery,
        'description': description,
        'maxPerLevel': maxPerLevel,
        if (levelMultiplier != 1) 'levelMultiplier': levelMultiplier,
        if (pool) 'pool': true,
        if (maxFromAbility != null) 'maxFromAbility': maxFromAbility!.name,
        if (maxFromProficiency) 'maxFromProficiency': true,
        if (proficiencyMultiplier != 1)
          'proficiencyMultiplier': proficiencyMultiplier,
        if (saveDcAbility != null) 'saveDcAbility': saveDcAbility!.name,
        if (saveAbility != null) 'saveAbility': saveAbility!.name,
        if (damageByLevel.isNotEmpty)
          'damageByLevel': {
            for (final e in damageByLevel.entries) '${e.key}': e.value,
          },
      };
}

/// Concede un compañero invocable: el Cañón Arcano, el Defensor de Acero, un
/// familiar, un corcel.
///
/// Es el **único** punto donde se cablea una criatura a un personaje; el
/// catálogo de `creatures.json` son perfiles puros que no saben quién los
/// invoca.
///
/// Varios rasgos pueden declarar el mismo [id] para hacerlo crecer: el
/// Artillero lo hace a nivel 3, a nivel 9 (el cañón pasa a ser el Explosivo) y
/// a nivel 15 (dos a la vez). **Gana la declaración de mayor nivel**, igual que
/// con [ResourceEffect], así que cada una tiene que traer el cuadro completo y
/// no solo lo que cambia.
class CompanionEffect extends Effect {
  /// Id estable de la opción, no de la criatura: es lo que ata una instancia
  /// guardada en la ficha con el rasgo que la concede.
  final String id;

  /// Rótulo para la UI ("Cañón Arcano", "Familiar").
  final String name;

  /// Formas elegibles. Una sola para el cañón o el defensor; veinticuatro para
  /// el familiar, que elige forma al invocarlo.
  final List<String> creatureIds;

  final int maxActive;

  /// El compañero solo existe si el personaje tiene este conjuro (Encontrar
  /// Familiar, Hallar Corcel). Null = lo concede el rasgo por sí solo.
  final String? requiresSpell;

  /// Id de un recurso con que se paga la invocación, como alternativa a un
  /// espacio de conjuro de nivel 1 o más (Compañero Salvaje: «un espacio o un
  /// uso de Forma Salvaje»). Null = el rasgo no cobra, o cobra el conjuro de
  /// [requiresSpell].
  final String? payWith;

  /// El compañero se va al terminar un descanso largo (el familiar del
  /// Compañero Salvaje).
  final bool untilLongRest;

  const CompanionEffect({
    required this.id,
    required this.name,
    required this.creatureIds,
    this.maxActive = 1,
    this.requiresSpell,
    this.payWith,
    this.untilLongRest = false,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'companion',
        'id': id,
        'name': name,
        'creatureIds': creatureIds,
        'maxActive': maxActive,
        if (requiresSpell != null) 'requiresSpell': requiresSpell,
        if (payWith != null) 'payWith': payWith,
        if (untilLongRest) 'untilLongRest': true,
      };
}

/// Formas de Forma Salvaje que el druida puede tener anotadas, y el pozo del
/// que salen.
///
/// A diferencia de [CompanionEffect], no nombra criaturas: las formas legales
/// son *todas* las bestias del catálogo que entren en el filtro, y son
/// sesenta y pico. Enumerarlas en el contenido sería copiar el catálogo dentro
/// de la clase y tener que tocar el Druida cada vez que se suma una bestia.
///
/// La tabla del Druida sube las tres cosas a la vez a niveles 2, 4 y 8, así que
/// **gana la declaración de mayor nivel** —igual que [ResourceEffect] y
/// [CompanionEffect]— y cada una trae el cuadro completo.
class WildShapeFormsEffect extends Effect {
  /// Cuántas formas puede tener anotadas a la vez.
  final int count;

  /// Valor de desafío máximo de una forma (`0.25`, `0.5`, `1`).
  final num maxCr;

  /// Si se admiten bestias con velocidad de vuelo (recién a nivel 8).
  final bool allowFly;

  const WildShapeFormsEffect({
    required this.count,
    required this.maxCr,
    this.allowFly = false,
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'wildShapeForms',
        'count': count,
        'maxCr': maxCr,
        'allowFly': allowFly,
      };
}

/// Lo que el Círculo de la Luna le agrega a la Forma Salvaje (Formas de
/// Círculo, nivel 3, y Formas de Círculo Mejoradas, nivel 6).
///
/// No es un estado activable: la forma ya es el estado, y estas reglas valen
/// mientras dure. Los números que dependen del nivel o de un modificador se
/// resuelven con el nivel de la fuente (el de Druida) al compilar, y
/// `applyWildShape` los aplica sobre la ficha de la bestia.
class WildShapeBoostEffect extends Effect {
  /// El VD máximo pasa a ser el nivel de la fuente dividido por esto
  /// (redondeando hacia abajo), si le gana al de la tabla.
  final int? maxCrLevelDivisor;

  /// La CA en forma es [armorClassBase] + el modificador de
  /// [armorClassAbility] si supera la de la bestia.
  final int? armorClassBase;
  final Ability? armorClassAbility;

  /// PG temporales al transformarse, por nivel de la fuente. Reemplaza al
  /// «tu nivel de Druida» de la regla base; no se suman (los PG temporales
  /// nunca se acumulan).
  final int tempHpPerLevel;

  /// Tipos de daño que pueden elegir los ataques de la bestia (Resplandor
  /// Lunar: radiante).
  final List<String> damageTypeOptions;

  /// Salvación → característica cuyo modificador se le suma (Dureza
  /// Acrecentada: SAB a las de CON).
  final Map<Ability, Ability> savingThrowBonuses;

  const WildShapeBoostEffect({
    this.maxCrLevelDivisor,
    this.armorClassBase,
    this.armorClassAbility,
    this.tempHpPerLevel = 0,
    this.damageTypeOptions = const [],
    this.savingThrowBonuses = const {},
  });

  @override
  Map<String, dynamic> toJson() => {
        'type': 'wildShapeBoost',
        if (maxCrLevelDivisor != null) 'maxCrLevelDivisor': maxCrLevelDivisor,
        if (armorClassBase != null) 'armorClassBase': armorClassBase,
        if (armorClassAbility != null)
          'armorClassAbility': armorClassAbility!.name,
        if (tempHpPerLevel != 0) 'tempHpPerLevel': tempHpPerLevel,
        if (damageTypeOptions.isNotEmpty)
          'damageTypeOptions': damageTypeOptions,
        if (savingThrowBonuses.isNotEmpty)
          'savingThrowBonuses': {
            for (final e in savingThrowBonuses.entries)
              e.key.name: e.value.name,
          },
      };
}

/// Levanta la prohibición de lanzar conjuros en Forma Salvaje (Conjurar como
/// Bestia, nivel 18 del Druida).
///
/// Es un efecto y no un `if (nivel >= 18)` en la pantalla: el nivel al que se
/// concede cada cosa vive en el contenido, y un número de regla escrito en Dart
/// es el que después nadie encuentra cuando la regla cambia.
class CastWhileWildShapedEffect extends Effect {
  const CastWhileWildShapedEffect();

  @override
  Map<String, dynamic> toJson() => {'type': 'castWhileWildShaped'};
}
