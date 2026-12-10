import 'dart:math';

import '../domain/ability.dart';
import '../domain/computed_sheet.dart';
import '../domain/content.dart';
import '../domain/effects.dart';

/// Acumulador mutable que los [Effect] van poblando. El [CharacterCompiler]
/// lo finaliza en un [ComputedSheet] inmutable.
/// Lo que suma de verdad el +[amount] fijo de una dote sobre una
/// característica en [score]: «hasta un máximo de 20» (PHB 2024, cap. 5), y
/// lo que pasaría se pierde. Lo usan el compilador, que lo aplica, y la subida
/// de nivel, que avisa antes de elegir la dote.
int cappedFeatIncrease(int amount, int score) =>
    min(amount, max(0, 20 - score));

class SheetBuilder {
  final Map<Ability, int> baseScores;

  /// Nivel de personaje, necesario para recursos que escalan (maxPerLevel).
  final int level;

  final Map<Ability, int> abilityBonuses = {
    for (final a in Ability.values) a: 0,
  };
  final Map<Ability, int> minimumAbilityScores = {};
  int savingThrowBonus = 0;

  /// Bonos a salvaciones que dependen de un modificador (Aura de Protección).
  /// Se guardan y se resuelven al final, como los de iniciativa, porque los
  /// modificadores definitivos todavía no existen mientras se aplican efectos.
  final List<SavingThrowBonusEffect> savingThrowAbilityBonuses = [];

  /// Total de salvaciones con [savingThrowAbilityBonuses] ya resueltos.
  int resolveSavingThrowBonus(Map<Ability, int> mods) =>
      savingThrowBonus +
      savingThrowAbilityBonuses.fold<int>(
        0,
        (sum, e) => sum + max(e.minimum, mods[e.fromAbility]!),
      );

  /// Los mismos aportes que suma [abilityBonuses], pero uno por uno y con su
  /// fuente. El mapa responde "cuánto"; esta lista responde "por qué".
  final List<AbilityBonus> abilityBonusSources = [];

  int speed = 30;
  int? darkvision;

  /// Alcances de visión en la oscuridad que se suman si ya había una. Se
  /// guardan aparte porque el resultado no puede depender del orden en que
  /// llegan las fuentes; ver [resolveDarkvision].
  final List<int> darkvisionStacking = [];

  /// Velocidades distintas de caminar, sin resolver: «igual a tu velocidad»
  /// necesita la velocidad final, que se conoce recién al compilar.
  final List<MovementSpeedEffect> movementSpeeds = [];

  final Map<Sense, int> senses = {};

  /// La visión en la oscuridad final: la mayor de las fijas y, encima, cada
  /// una de las que se suman. Sin ninguna fija, la primera que se suma pone
  /// la base (se gana con 60) y el resto suma.
  int? resolveDarkvision() {
    var out = darkvision;
    for (final range in darkvisionStacking) {
      out = out == null ? range : out + range;
    }
    return out;
  }

  /// Característica que suma a la CA por Defensa sin Armadura (null = ninguna).
  Ability? unarmoredDefenseAbility;

  /// Si la Defensa sin Armadura se conserva con escudo (Bárbaro sí, Monje no).
  bool unarmoredDefenseAllowShield = false;

  /// Bono de velocidad por Movimiento sin Armadura (acumulado), y sus
  /// condiciones. Solo se aplica si no se lleva armadura (ver condiciones).
  int unarmoredMovementBonus = 0;
  bool unarmoredMovementAllowShield = false;
  bool unarmoredMovementHeavyOnly = false;

  /// Rasgo de lanzamiento de conjuros activo (null = no lanza).
  SpellcastingEffect? spellcasting;

  final Set<Ability> saveProficiencies = {};
  final Set<String> skillProficiencies = {};

  /// Habilidades con Pericia. Lo llena el compilador en su segunda pasada, no
  /// [applyEffect]: las opciones dependen de qué competencias quedaron, y eso
  /// solo se sabe cuando ya se aplicaron todos los efectos.
  final Set<String> expertiseSkills = {};

  final Set<String> armorProficiencies = {};
  final Set<String> weaponProficiencies = {};
  final Set<String> toolProficiencies = {};
  final Set<String> resistances = {};
  final Set<String> immunities = {};
  final Set<String> conditionImmunities = {};

  /// Idiomas que conceden los rasgos. Los dos que elige el jugador y el Común
  /// los suma el compilador: no vienen de un efecto.
  final Set<String> languages = {};

  final List<PassiveTrait> passives = [];

  /// Bonificadores a habilidades concretas, sin resolver: el monto sale de un
  /// modificador de característica que todavía no está fijo cuando se aplican
  /// los efectos. Los resuelve [resolveSkillBonuses].
  final List<({SkillBonusEffect effect, String source})> skillBonusEffects = [];

  /// Bonos a todas las pruebas de una característica (Glamour de Otro Mundo).
  /// Se resuelven en [resolveAbilityCheckBonuses], cuando ya hay modificadores.
  final List<({AbilityCheckBonusEffect effect, String source})>
      abilityCheckBonusEffects = [];

  /// Conjuros concedidos por rasgos, sin resolver (el compilador los cruza con
  /// el repositorio para armar los [InnateSpell]).
  final List<GrantSpellEffect> grantedSpells = [];

  /// Conjuros siempre preparados por un rasgo. Se guardan por id: resolver
  /// nombre y nivel necesita el repositorio, que vive en el compilador.
  final Set<String> alwaysPreparedSpellIds = {};

  /// Las mismas concesiones, separadas por clase cuando el efecto proviene de
  /// una fuente de una clase multiclase. La colección global de arriba sigue
  /// siendo el contrato para la ficha completa.
  final Map<String, Set<String>> alwaysPreparedSpellIdsByClass = {};

  void addAlwaysPreparedSpell(String spellId, {String? sourceClassId}) {
    alwaysPreparedSpellIds.add(spellId);
    if (sourceClassId != null) {
      (alwaysPreparedSpellIdsByClass[sourceClassId] ??= {}).add(spellId);
    }
  }

  /// Conjuros que un rasgo suma a la lista elegible (Conjuros de la Marca).
  final Set<String> spellListAdditionIds = {};

  /// Listas enteras sumadas, por la clase que las suma (null: todas).
  final Map<String?, Set<String>> spellListAdditionClasses = {};

  /// Piso del d20 en pruebas con competencia, y características cuyo total no
  /// baja de la puntuación. Ver [CheckFloorEffect].
  int? checkFloorD20;
  final Set<Ability> checkFloorScores = {};

  /// Marca Dracónica Potente: lo sumado a la lista queda siempre preparado.
  bool prepareSpellListAdditions = false;

  /// Bonos a la característica que el personaje eligió para una dote, sin
  /// resolver: la elección vive en el personaje y solo el compilador la ve.
  final List<({AbilityScoreBonusFromFeatChoiceEffect effect, String source})>
      abilityBonusesFromFeatChoice = [];

  final Map<({String? classId, String id}),
      ({ResourceEffect effect, int level})> _resources = {};

  /// Fuentes de lanzamiento conservadas por clase para que el compilador no
  /// pierda el bloque anterior cuando aplica otro Spellcasting.
  final List<({String? classId, int level, SpellcastingEffect effect})>
      spellcastingSources = [];

  /// Fórmulas alternativas de CA sin armadura, en orden de contenido.
  final List<({String? classId, Ability ability, bool allowShield})>
      unarmoredDefenseOptions = [];

  /// Compañeros concedidos, por id de opción. **Gana el último**, que por el
  /// orden de `featuresUpTo` es el del nivel más alto: es la misma convención
  /// que los recursos, y es lo que deja al Artillero pasar del cañón base al
  /// Cañón Explosivo a nivel 9 y a dos cañones a nivel 15 redeclarando el
  /// mismo id.
  ///
  /// Se guardan crudos: resolver las formas contra el catálogo y descartar las
  /// que dependen de un conjuro que el personaje no tiene necesita el
  /// repositorio, que vive en el compilador.
  final Map<String, CompanionEffect> companions = {};

  /// Cupo de formas de Forma Salvaje, o null si el personaje no lo tiene. Uno
  /// solo y no un mapa: el rasgo es único y sus tres escalones (niveles 2, 4 y
  /// 8) se pisan entre sí, quedando el del nivel más alto.
  WildShapeFormsEffect? wildShapeForms;

  /// Puede lanzar conjuros transformado (Conjurar como Bestia, nivel 18).
  bool castWhileWildShaped = false;

  /// Lo que suman las Formas de Círculo, ya resuelto con el nivel de la
  /// fuente: VD máximo, PG temporales al entrar, tipos de daño. La CA y las
  /// salvaciones dependen de modificadores finales y se resuelven al armar el
  /// cupo.
  num? wildShapeMaxCr;
  int? wildShapeTempHp;
  final List<String> wildShapeDamageTypes = [];
  ({int base, Ability ability})? wildShapeArmorClass;
  final Map<Ability, Ability> wildShapeSaveBonuses = {};

  /// Elecciones abiertas declaradas por el contenido, por grupo. Gana la de
  /// mayor [FeatureChoiceEffect.count], porque el contenido declara el
  /// acumulado a cada nivel y no el incremento.
  final Map<String, FeatureChoiceEffect> featureChoiceSlots = {};
  final Map<String, ({ItemChoiceEffect effect, int level})> itemChoiceSlots =
      {};

  /// Elecciones de ejemplares concretos a los que pueden apuntar reglas. La
  /// resolución contra inventario queda en el compilador.
  final Map<String, TargetChoiceEffect> targetChoiceSlots = {};

  /// Reglas contextuales de ataque. Se conservan crudas porque decidir si una
  /// arma concreta coincide requiere inventario y catálogo, que pertenecen al
  /// compilador y no a este acumulador global.
  final List<WeaponRuleEffect> weaponRules = [];

  /// Nombre de la fuente de cada regla de [weaponRules], en el mismo orden:
  /// es lo que el desglose del ataque muestra al lado de su número.
  final List<String> weaponRuleSources = [];

  int weaponMasterySlots = 0;
  int attunementSlotCount = baseAttunementSlots;
  int maxExtraAttack = 0;

  /// El ataque de mano secundaria conserva el modificador de característica al
  /// daño (estilo Combate con Dos Armas).
  bool offHandAbilityDamage = false;

  /// El personaje gana Inspiración Heroica al terminar un descanso largo
  /// (rasgo Ingenioso del Humano). La ficha lo expone y `CombatOps.longRest`
  /// lo recibe como parámetro: el motor de descansos no conoce la ficha.
  bool heroicInspirationOnLongRest = false;

  /// Armas que dan los rasgos, por id: la última declaración gana (la de
  /// mayor nivel, que es la que llega después).
  final Map<String, GrantedWeaponEffect> grantedWeapons = {};

  bool ignoresArmorStrength = false;
  bool halfProficiencyUnskilled = false;
  int bonusMaxHpFlat = 0;
  int bonusMaxHpPerLevel = 0;
  int acBonus = 0;

  /// Efectos de iniciativa con su fuente. Se guardan sin resolver porque el
  /// bonificador por competencia y los modificadores finales se conocen recién
  /// al terminar de aplicar efectos; ver [resolveInitiativeBonuses].
  final List<({InitiativeBonusEffect effect, String source})>
      initiativeEffects = [];

  final List<Advantage> advantages = [];
  final List<ScalingDice> scalingDice = [];

  /// Estados activables declarados, por id, con el nivel de su fuente: sus
  /// efectos se aplican con ese nivel cuando están activos. Gana la
  /// declaración de mayor nivel, como con los recursos.
  final Map<String, ({ActiveModeEffect effect, int level, String? classId})>
      activeModes = {};

  /// Lo que otras fuentes le agregan a cada estado, por id de estado.
  final Map<
      String,
      List<
          ({
            ModeExtensionEffect effect,
            int level,
            String? classId,
            String name,
          })>> modeExtensions = {};

  SheetBuilder({required this.baseScores, this.level = 1});

  /// Resuelve las plantillas de recurso acumuladas a su [CharacterResource]
  /// final. Se hace acá, y no en [applyEffect], porque un [ResourceEffect]
  /// puede escalar con un modificador de característica ([maxFromAbility]),
  /// y los modificadores finales solo se conocen después de aplicar todos los
  /// efectos de bonus a características.
  List<CharacterResource> resolveResources(Map<Ability, int> mods, int level) {
    return _resources.entries.map((entry) {
      final e = entry.value.effect;
      final sourceLevel = entry.value.level;
      final max = e.maxFromProficiency
          ? proficiencyBonusForLevel(sourceLevel) * e.proficiencyMultiplier
          : e.maxFromAbility != null
              ? [e.max, mods[e.maxFromAbility]!].reduce((a, b) => a > b ? a : b)
              : (e.maxPerLevel
                  ? sourceLevel * e.levelMultiplier + e.max
                  : e.max);
      return CharacterResource(
        classId: entry.key.classId,
        id: e.id,
        name: e.name,
        max: max,
        recharge: e.recharge,
        shortRestRecovery: e.shortRestRecovery,
        description: e.description,
        saveDc: e.saveDcAbility == null
            ? null
            : 8 + proficiencyBonusForLevel(level) + mods[e.saveDcAbility]!,
        saveAbility: e.saveAbility,
        // Tramos por nivel de la fuente: el de la clase para los dados de
        // superioridad o la Inspiración Bárdica, que en un multiclase no
        // crecen con los niveles de otra clase. Una especie no trae nivel
        // propio y cae en el total, que es como escala el Aliento.
        damage: _tierFor(e.damageByLevel, sourceLevel),
        pool: e.pool,
      );
    }).toList();
  }

  /// El valor del mayor tramo alcanzado, o null si no se alcanzó ninguno.
  static String? _tierFor(Map<int, String> tiers, int level) {
    String? out;
    var best = 0;
    for (final MapEntry(:key, :value) in tiers.entries) {
      if (key <= level && key >= best) (best, out) = (key, value);
    }
    return out;
  }

  /// Igual que [resolveSkillBonuses], pero el bono cae en la característica
  /// entera: la ficha lo suma a la prueba y, por ahí, a cada habilidad.
  Map<Ability, List<SkillBonus>> resolveAbilityCheckBonuses(
    Map<Ability, int> mods,
  ) {
    final out = <Ability, List<SkillBonus>>{};
    for (final entry in abilityCheckBonusEffects) {
      final e = entry.effect;
      final mod = mods[e.fromAbility]!;
      final amount = mod > e.minimum ? mod : e.minimum;
      if (amount == 0) continue;
      (out[e.ability] ??= []).add(
        SkillBonus(amount: amount, source: entry.source),
      );
    }
    return out;
  }

  /// Resuelve los bonificadores a habilidades contra los modificadores ya
  /// calculados. Devuelve, por habilidad, cada aporte con su fuente: el total
  /// suelto no se puede explicar en la ficha.
  Map<String, List<SkillBonus>> resolveSkillBonuses(Map<Ability, int> mods) {
    final out = <String, List<SkillBonus>>{};
    for (final entry in skillBonusEffects) {
      final e = entry.effect;
      final mod = mods[e.fromAbility]!;
      final amount = mod > e.minimum ? mod : e.minimum;
      if (amount == 0) continue;
      (out[e.skill] ??= []).add(
        SkillBonus(amount: amount, source: entry.source),
      );
    }
    return out;
  }

  /// Resuelve los aportes a la iniciativa, cada uno con su fuente, para que la
  /// ficha pueda explicar el número y no solo mostrarlo.
  ///
  /// El bonificador por competencia y el modificador de una misma
  /// característica cuentan una sola vez aunque dos fuentes los declaren: son
  /// el mismo número, no dos bonos. El modificador tiene piso en 0 porque las
  /// reglas que lo dan dicen "podés sumar".
  List<InitiativeBonus> resolveInitiativeBonuses(
    Map<Ability, int> mods,
    int proficiencyBonus,
  ) {
    final out = <InitiativeBonus>[];
    var proficiencyTaken = false;
    final abilitiesTaken = <Ability>{};
    for (final (:effect, :source) in initiativeEffects) {
      var amount = effect.amount;
      if (effect.addProficiency && !proficiencyTaken) {
        proficiencyTaken = true;
        amount += proficiencyBonus;
      }
      if (effect.fromAbility case final a?
          when abilitiesTaken.add(a) && mods[a]! > 0) {
        amount += mods[a]!;
      }
      if (amount != 0) {
        out.add(InitiativeBonus(amount: amount, source: source));
      }
    }
    return out;
  }

  /// Suma [amount] a [a] y **anota de dónde vino**. El total sin la
  /// procedencia no se puede explicar después: es lo que hacía imposible
  /// responder "¿por qué tengo 20 de Inteligencia?" desde la ficha.
  ///
  /// [source] queda vacío solo si quien llama no sabe la fuente; la UI trata
  /// esos aportes como anónimos en vez de inventarles un nombre.
  void addAbilityBonus(Ability a, int amount, {String source = ''}) {
    abilityBonuses[a] = abilityBonuses[a]! + amount;
    abilityBonusSources.add(
      AbilityBonus(ability: a, amount: amount, source: source),
    );
  }

  /// El puntaje propio hasta acá: asignado más bonos, sin los mínimos que
  /// fija un objeto (Guanteletes de Fuerza de Ogro). Es contra lo que se mide
  /// el techo de 20 de una dote.
  int naturalScore(Ability a) => (baseScores[a] ?? 10) + abilityBonuses[a]!;

  int finalScore(Ability a) {
    final calculated = (baseScores[a] ?? 10) + abilityBonuses[a]!;
    final minimum = minimumAbilityScores[a] ?? calculated;
    return calculated > minimum ? calculated : minimum;
  }

  /// Interpreta un efecto sobre este acumulador. Único lugar donde la semántica
  /// de cada tipo de efecto vive; agregar contenido no toca este switch.
  ///
  /// [sourceName] es el nombre legible de la fuente que trajo el efecto, para
  /// que los bonus a características puedan explicarse. Lo pasa `applyAll`.
  void applyEffect(
    Effect e, {
    Ability? spellAbilityOverride,
    String sourceName = '',
    String? sourceClassId,
    int? sourceLevel,
  }) {
    switch (e) {
      case AbilityScoreBonusEffect(:final ability, :final amount):
        addAbilityBonus(ability, amount, source: sourceName);
      case SetAbilityScoreEffect(:final ability, :final score):
        final previous = minimumAbilityScores[ability] ?? 0;
        if (score > previous) minimumAbilityScores[ability] = score;
      case SavingThrowBonusEffect(:final amount, :final fromAbility):
        savingThrowBonus += amount;
        if (fromAbility != null) savingThrowAbilityBonuses.add(e);
      case SetSpeedEffect(:final feet):
        speed = feet;
      case SpeedBonusEffect(:final feet):
        speed += feet;
      case DarkvisionEffect(:final range, stacking: false):
        darkvision =
            (darkvision == null || range > darkvision!) ? range : darkvision;
      case DarkvisionEffect(:final range, stacking: true):
        darkvisionStacking.add(range);
      case MovementSpeedEffect():
        movementSpeeds.add(e);
      case SenseEffect(:final sense, :final range, :final rangePerLevel):
        final value = range + rangePerLevel * (sourceLevel ?? level);
        if (value > (senses[sense] ?? 0)) senses[sense] = value;
      case SkillProficiencyEffect(:final skill):
        skillProficiencies.add(skill);
      case SkillBonusEffect():
        skillBonusEffects.add((effect: e, source: sourceName));
      case AbilityCheckBonusEffect():
        abilityCheckBonusEffects.add((effect: e, source: sourceName));
      case PrepareSpellListAdditionsEffect():
        prepareSpellListAdditions = true;
      case AbilityScoreBonusFromFeatChoiceEffect():
        // Marcador: la característica la eligió el personaje y solo el
        // compilador la conoce.
        abilityBonusesFromFeatChoice.add((effect: e, source: sourceName));
      case AbilityScoreChoiceEffect():
        // Marcador sin nada que aplicar: el aumento ya viajó por el
        // `AsiChoice` del nivel donde se tomó la dote, y el compilador lo sumó
        // antes de llegar acá. Aplicarlo también sería contarlo dos veces.
        break;
      case SavingThrowProficiencyEffect(:final ability):
        saveProficiencies.add(ability);
      case ArmorProficiencyEffect(:final category):
        armorProficiencies.add(category);
      case WeaponProficiencyEffect(:final category):
        weaponProficiencies.add(category);
      case ToolProficiencyEffect(:final tool):
        toolProficiencies.add(tool);
      case ResistanceEffect(:final damageType):
        resistances.add(damageType);
      case ImmunityEffect(:final damageType):
        immunities.add(damageType);
      case ConditionImmunityEffect(:final condition):
        conditionImmunities.add(condition);
      case LanguageEffect(:final language):
        languages.add(language);
      case LanguageChoiceEffect():
        // Marcador: lo resuelve el compilador, que sabe qué idiomas ya tiene
        // el personaje y por eso puede armar el pozo sin repetidos.
        break;
      case PassiveTraitEffect(
          :final name,
          :final description,
          :final resourceId,
          :final castingTimes
        ):
        passives.add(PassiveTrait(
            name,
            description,
            resourceId == null
                ? null
                : sourceClassId == null
                    ? resourceId
                    : '$sourceClassId:$resourceId',
            castingTimes));
      case GrantFeatEffect():
        // La dote concreta ya está resuelta en Character.featIds y sus efectos
        // se aplican por separado; este efecto solo informa al wizard.
        break;
      case GrantSpellEffect():
        // Se guarda crudo: resolver nombre y nivel del conjuro necesita el
        // repositorio, que vive en el compilador.
        grantedSpells.add(
          spellAbilityOverride == null
              ? e
              : GrantSpellEffect(
                  spellId: e.spellId,
                  ability: spellAbilityOverride,
                  use: e.use,
                  replaceableFrom: e.replaceableFrom,
                ),
        );
      case AlwaysPreparedSpellEffect(:final spellId):
        addAlwaysPreparedSpell(spellId, sourceClassId: sourceClassId);
      case SpellListAdditionEffect(:final spellId, :final fromClasses):
        if (spellId != null) spellListAdditionIds.add(spellId);
        if (fromClasses.isNotEmpty) {
          (spellListAdditionClasses[sourceClassId] ??= {}).addAll(fromClasses);
        }
      case CheckFloorEffect(:final d20, :final fromScore):
        if (d20 != null) checkFloorD20 = d20;
        if (fromScore != null) checkFloorScores.add(fromScore);
      case ProficiencyChoiceEffect():
        // Marcador: la competencia concreta ya está en
        // Character.chosenProficiencies y el compilador la aplica. Los cupos
        // los arma él también, porque necesita saber de qué dote sale cada uno
        // y acá esa procedencia ya se perdió.
        break;
      case SpellChoiceEffect():
        // Marcador, igual que ProficiencyChoiceEffect: la elección vive en
        // Character.spellChoices y la resuelve el compilador, que tiene el
        // repositorio para filtrar el pozo y el bloque de lanzamiento para
        // saber hasta qué nivel llega.
        break;
      case SpellDamageBonusEffect():
      case SchoolSpellDamageBonusEffect():
        // Marcador: el cupo se cuenta por fuente y el pozo sale de los trucos
        // conocidos, dos cosas que acá todavía no se saben.
        break;
      case LeveledEffect(:final minLevel, :final effects):
        // Por el camino normal no llega ninguno: el compilador los expande en
        // `applySource` para que las pasadas que leen la lista de efectos de
        // cada fuente vean el contenido y no el envoltorio. Esto es la red para
        // quien use SheetBuilder directo, que es público.
        if ((sourceLevel ?? level) >= minLevel) {
          applyAll(
            effects,
            spellAbilityOverride: spellAbilityOverride,
            sourceName: sourceName,
            sourceClassId: sourceClassId,
            sourceLevel: sourceLevel,
          );
        }
      case HeroicInspirationOnLongRestEffect():
        heroicInspirationOnLongRest = true;
      case GrantedWeaponEffect(:final id):
        grantedWeapons[id] = e;
      case NoArmorStrengthRequirementEffect():
        ignoresArmorStrength = true;
      case WhileArmoredEffect():
        // Lo desenvuelve el compilador; por acá no llega.
        break;
      case HalfProficiencyUnskilledEffect():
        halfProficiencyUnskilled = true;
      case OffHandAbilityDamageEffect():
        offHandAbilityDamage = true;
      case WeaponRuleEffect(
          :final extraDamageLevelDivisor?,
          :final extraDamageDice?
        ):
        // «1d6 más la mitad de tu nivel»: se resuelve acá con el nivel de la
        // fuente, y la regla que queda es una regla común.
        final flat = (sourceLevel ?? level) ~/ extraDamageLevelDivisor;
        weaponRules.add(e.withExtraDamageDice(
            flat == 0 ? extraDamageDice : '$extraDamageDice + $flat'));
        weaponRuleSources.add(sourceName);
      case WeaponRuleEffect():
        weaponRules.add(e);
        weaponRuleSources.add(sourceName);
      case ModeExtensionEffect(:final modeId):
        // Como el estado mismo, solo se anota: sus efectos se aplican si el
        // estado está activo, con el nivel de esta fuente.
        (modeExtensions[modeId] ??= []).add((
          effect: e,
          level: sourceLevel ?? level,
          classId: sourceClassId,
          name: sourceName,
        ));
      case TargetChoiceEffect(:final groupId, :final count):
        final scopedId =
            sourceClassId == null ? groupId : '$sourceClassId:$groupId';
        final prev = targetChoiceSlots[scopedId];
        if (prev == null || count > prev.count) {
          targetChoiceSlots[scopedId] = e;
        }
      case FeatureChoiceEffect(:final groupId, :final count):
        final scopedId =
            sourceClassId == null ? groupId : '$sourceClassId:$groupId';
        final prev = featureChoiceSlots[scopedId];
        if (prev == null || count > prev.count) {
          featureChoiceSlots[scopedId] = e;
        }
      case ItemChoiceEffect(:final groupId):
        itemChoiceSlots[
            sourceClassId == null ? groupId : '$sourceClassId:$groupId'] = (
          effect: e,
          level: sourceLevel ?? level,
        );
      case WeaponMasterySlotsEffect(:final count):
        if (count > weaponMasterySlots) weaponMasterySlots = count;
      case AttunementSlotsEffect(:final count):
        if (count > attunementSlotCount) attunementSlotCount = count;
      case ExtraAttackEffect(:final extra):
        if (extra > maxExtraAttack) maxExtraAttack = extra;
      case BonusMaxHpFlatEffect(:final amount):
        bonusMaxHpFlat += amount;
      case BonusMaxHpPerLevelEffect(:final perLevel, :final perClassLevel):
        if (perClassLevel) {
          // El compilador pasa en [sourceLevel] el nivel de la clase de
          // origen. Se suma acá, como un bono fijo, para no mezclarlo con
          // Duro, que más abajo se multiplica por el nivel de personaje.
          bonusMaxHpFlat += perLevel * (sourceLevel ?? level);
        } else {
          bonusMaxHpPerLevel += perLevel;
        }
      case ArmorClassBonusEffect(:final amount):
        acBonus += amount;
      case InitiativeBonusEffect():
        initiativeEffects.add((effect: e, source: sourceName));
      case ActiveModeEffect(:final id):
        // Solo se anota: aplicar sus efectos depende de si está activo, y eso
        // lo decide el compilador con el estado de combate en la mano.
        activeModes[id] = (
          effect: e,
          level: sourceLevel ?? level,
          classId: sourceClassId,
        );
      case ScalingDiceEffect(:final byLevel):
        final dice = _tierFor(byLevel, sourceLevel ?? level);
        if (dice != null) {
          scalingDice.add(ScalingDice(name: sourceName, dice: dice));
        }
      case AdvantageEffect():
        advantages.add(Advantage(
          roll: e.roll,
          abilities: e.abilities,
          skill: e.skill,
          conditions: e.conditions,
          vsSpells: e.vsSpells,
          source: sourceName,
        ));
      case UnarmoredDefenseEffect(:final ability, :final allowShield):
        unarmoredDefenseOptions.add(
          (classId: sourceClassId, ability: ability, allowShield: allowShield),
        );
        unarmoredDefenseAbility = ability;
        unarmoredDefenseAllowShield = allowShield;
      case UnarmoredMovementEffect(
          :final feet,
          :final allowShield,
          :final heavyArmorOnly
        ):
        unarmoredMovementBonus += feet;
        unarmoredMovementAllowShield = allowShield;
        unarmoredMovementHeavyOnly = heavyArmorOnly;
      case SpellcastingEffect():
        spellcastingSources.add((
          classId: sourceClassId,
          level: sourceLevel ?? level,
          effect: e,
        ));
        // El último rasgo de lanzamiento queda como alias monoclase.
        spellcasting = e;
      case ResourceEffect(:final id):
        // El máximo puede depender de un modificador de característica que
        // todavía no está disponible acá; se resuelve en [resolveResources].
        _resources[(classId: sourceClassId, id: id)] = (
          effect: e,
          level: sourceLevel ?? level,
        );
      case CompanionEffect(:final id):
        companions[id] = e;
      case WildShapeFormsEffect():
        wildShapeForms = e;
      case CastWhileWildShapedEffect():
        castWhileWildShaped = true;
      case WildShapeBoostEffect():
        final sourceLvl = sourceLevel ?? level;
        if (e.maxCrLevelDivisor case final d?) {
          final cr = sourceLvl ~/ d;
          if (cr > (wildShapeMaxCr ?? 0)) wildShapeMaxCr = cr;
        }
        if (e.tempHpPerLevel > 0) {
          final hp = e.tempHpPerLevel * sourceLvl;
          if (hp > (wildShapeTempHp ?? 0)) wildShapeTempHp = hp;
        }
        if (e.armorClassBase case final base?) {
          wildShapeArmorClass = (
            base: base,
            ability: e.armorClassAbility ?? Ability.wisdom,
          );
        }
        for (final t in e.damageTypeOptions) {
          if (!wildShapeDamageTypes.contains(t)) wildShapeDamageTypes.add(t);
        }
        wildShapeSaveBonuses.addAll(e.savingThrowBonuses);
    }
  }

  void applyAll(
    Iterable<Effect> effects, {
    Ability? spellAbilityOverride,
    String sourceName = '',
    String? sourceClassId,
    int? sourceLevel,
  }) {
    for (final effect in effects) {
      applyEffect(
        effect,
        spellAbilityOverride: spellAbilityOverride,
        sourceName: sourceName,
        sourceClassId: sourceClassId,
        sourceLevel: sourceLevel,
      );
    }
  }
}
