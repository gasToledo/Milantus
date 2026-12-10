import 'dart:math' show max;

import 'ability.dart';
import 'content.dart';
import 'content_language.dart';
import 'creature.dart';
import 'damage_type.dart';
import 'effects.dart';
import 'skill.dart';
import 'spell_slots.dart';

/// `Map<Ability, int>` a JSON: claves por nombre y en el orden del enum, para
/// que el resultado sea determinista sin depender de cómo se armó el mapa.
Map<String, int> _abilityMapJson(Map<Ability, int> m) => {
      for (final a in Ability.values)
        if (m.containsKey(a)) a.name: m[a]!,
    };

/// `Map<int, int>` (nivel → cantidad) a JSON, con las claves ordenadas.
Map<String, int> _levelMapJson(Map<int, int> m) => {
      for (final k in (m.keys.toList()..sort())) '$k': m[k]!,
    };

/// Conjunto de cadenas a lista ordenada: un `Set` no tiene orden estable.
List<String> _sortedJson(Iterable<String> values) => values.toList()..sort();

/// Rasgo pasivo mostrado en la ficha.
class PassiveTrait {
  final String name;
  final String description;

  /// Reserva compartida de esta opción mágica; incluye la clase si hace falta.
  final String? resourceKey;

  /// Cómo se usa (`PassiveTraitEffect.castingTimes`).
  final List<String> castingTimes;
  const PassiveTrait(this.name,
      [this.description = '', this.resourceKey, this.castingTimes = const []]);

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        if (resourceKey != null) 'resourceKey': resourceKey,
        if (castingTimes.isNotEmpty) 'castingTimes': castingTimes,
      };
}

/// Recurso consumible con su máximo y cómo se recarga.
class CharacterResource {
  /// Clase que concede el recurso. Null mantiene la clave histórica para
  /// recursos de especie, trasfondo o dotes.
  final String? classId;
  final String id;
  final String name;
  final int max;
  final RechargeOn recharge;
  final int shortRestRecovery;
  final String description;

  /// CD ya calculada del uso y la salvación que la enfrenta, o null si el
  /// recurso no pide salvación.
  final int? saveDc;
  final Ability? saveAbility;

  /// Dados de daño del tramo de nivel actual, o null si no causa daño.
  final String? damage;

  /// Reserva que se gasta en cantidades. Ver [ResourceEffect.pool].
  final bool pool;

  const CharacterResource({
    this.classId,
    required this.id,
    required this.name,
    required this.max,
    required this.recharge,
    this.shortRestRecovery = 0,
    this.description = '',
    this.saveDc,
    this.saveAbility,
    this.damage,
    this.pool = false,
  });

  String get key => classId == null ? id : '$classId:$id';

  Map<String, dynamic> toJson() => {
        if (classId != null) 'classId': classId,
        'id': id,
        'name': name,
        'max': max,
        'recharge': recharge.name,
        'shortRestRecovery': shortRestRecovery,
        'description': description,
        if (saveDc != null) 'saveDc': saveDc,
        if (saveAbility != null) 'saveAbility': saveAbility!.name,
        if (damage != null) 'damage': damage,
        if (pool) 'pool': true,
      };
}

/// Compañero que el personaje puede invocar, con sus formas ya resueltas
/// contra el catálogo.
///
/// Las fórmulas de cada [Creature] **no** están evaluadas: el Corcel
/// Sobrenatural y el Sirviente Homúnculo dependen del nivel del espacio que se
/// gaste al invocarlos, y eso recién se sabe en la ficha. Quien pinta una
/// instancia llama a `Creature.resolve` con los `CreatureVars` del momento.
class CompanionOption {
  /// Id de la opción (no de la criatura): es lo que ata la instancia guardada
  /// en el personaje con el rasgo que la concede.
  final String id;
  final String name;

  /// Rasgo o dote que lo concedió, para mostrar de dónde sale.
  final String source;

  final List<Creature> forms;
  final int maxActive;

  /// Conjuro que hay que lanzar para invocarlo, o null si lo concede un rasgo
  /// por sí solo (el Cañón Arcano, el Defensor de Acero). Es lo que decide si
  /// invocarlo gasta un espacio y si arranca una concentración.
  final String? spellId;

  /// Nivel mínimo del espacio con que se lo puede invocar: el del conjuro que
  /// lo concede, o 0 si no depende de ninguno.
  ///
  /// Sin esto, las fórmulas que cuentan niveles *por encima* del suyo dan
  /// basura: un Espíritu infernal invocado con un espacio de nivel 1 sale con
  /// `50 + 15×(1−6)` = −25 puntos de golpe.
  final int minSpellLevel;

  /// Recurso que paga la invocación en lugar de un espacio (ver
  /// `CompanionEffect.payWith`).
  final String? payWith;

  /// Se va al terminar un descanso largo.
  final bool untilLongRest;

  const CompanionOption({
    required this.id,
    required this.name,
    required this.source,
    required this.forms,
    this.maxActive = 1,
    this.spellId,
    this.minSpellLevel = 0,
    this.payWith,
    this.untilLongRest = false,
  });

  /// Sus números dependen del nivel del espacio con que se lo invocó.
  /// Alcanza con mirar la primera forma: un compañero no mezcla formas que
  /// escalan con formas que no.
  bool get scalesWithSpellLevel =>
      forms.isNotEmpty && forms.first.scalesWithSpellLevel;

  /// Invocarlo cuesta un espacio o un uso: porque escala, o porque el rasgo
  /// cobra aunque la criatura no escale (Compañero Salvaje).
  bool get paid => scalesWithSpellLevel || payWith != null;

  /// Las fórmulas de las formas viajan sin evaluar, igual que acá: el cliente
  /// las resuelve con los `CreatureVars` del momento.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source,
        'forms': [for (final f in forms) f.toJson()],
        'maxActive': maxActive,
        if (spellId != null) 'spellId': spellId,
        'minSpellLevel': minSpellLevel,
        'scalesWithSpellLevel': scalesWithSpellLevel,
        if (payWith != null) 'payWith': payWith,
        if (untilLongRest) 'untilLongRest': true,
      };

  /// La forma que usa una instancia ya invocada.
  ///
  /// Si el id no está entre las formas **y el compañero tiene una sola**, se
  /// devuelve esa: es el caso del Artillero que sube a nivel 9 con el cañón en
  /// el suelo y pasa a tener el Cañón Explosivo. El compañero creció, no
  /// desapareció, y obligarlo a despedirlo y volver a invocarlo sería castigar
  /// al jugador por subir de nivel a mitad de combate.
  ///
  /// Con varias formas no se adivina: si un familiar apunta a una bestia que
  /// el catálogo ya no tiene, elegir otra por él sería inventarle la criatura.
  Creature? form(String creatureId) {
    for (final f in forms) {
      if (f.id == creatureId) return f;
    }
    return forms.length == 1 ? forms.single : null;
  }
}

/// Conjuro concedido por un rasgo (linaje, dote), por fuera de la magia de
/// clase. Trae su propia CD y bono de ataque porque se lanza con la
/// característica que fija el rasgo, que puede no ser la de la clase.
class InnateSpell {
  final String spellId;
  final String name;
  final int level;
  final Ability ability;
  final InnateSpellUse use;
  final int saveDc;
  final int attackBonus;

  /// Rasgo que lo concede, para mostrarlo en la ficha (p.ej. "Alto Elfo").
  final String source;

  /// Conjuro que declara el contenido, cuando [spellId] es un reemplazo
  /// elegido. Igual a [spellId] mientras no se haya cambiado nada.
  ///
  /// Es la clave de `Character.innateCantripChoices`: la UI la necesita para
  /// guardar o deshacer el cambio, porque el mapa se indexa por el conjuro
  /// original y no por el que se está lanzando.
  final String grantedSpellId;

  /// Clases de cuyas listas se puede reemplazar este truco tras un descanso
  /// largo; vacío si es fijo. Es el contrato con la aplicación: pregunta a la
  /// ficha en vez de mirar los efectos del linaje por su cuenta.
  final List<String> replaceableFrom;

  /// Lanzamientos gratis por descanso, o 0 si es a voluntad. Lo calcula el
  /// compilador porque depende del uso —bono de competencia, modificador de
  /// característica o una sola vez— y la ficha lo muestra tal cual en vez de
  /// rearmar la cuenta.
  final int freeUses;

  const InnateSpell({
    required this.spellId,
    required this.name,
    required this.level,
    required this.ability,
    required this.use,
    required this.saveDc,
    required this.attackBonus,
    this.source = '',
    String? grantedSpellId,
    this.replaceableFrom = const [],
    this.freeUses = 0,
  }) : grantedSpellId = grantedSpellId ?? spellId;

  bool get isCantrip => level == 0;

  /// Si el jugador puede cambiarlo tras un descanso largo.
  bool get isReplaceable => replaceableFrom.isNotEmpty;

  /// Si lo que se lanza no es lo que declara el contenido.
  bool get isReplaced => spellId != grantedSpellId;

  Map<String, dynamic> toJson() => {
        'spellId': spellId,
        'name': name,
        'level': level,
        'ability': ability.name,
        'use': use.toJson(),
        'saveDc': saveDc,
        'attackBonus': attackBonus,
        'source': source,
        'grantedSpellId': grantedSpellId,
        'replaceableFrom': replaceableFrom,
        'freeUses': freeUses,
      };
}

/// Una elección abierta que el personaje tiene que resolver, ya resuelta a su
/// cantidad final para el nivel actual.
///
/// Es el contrato entre el motor y la aplicación: la UI pregunta a la ficha
/// compilada qué falta elegir en vez de recorrer los rasgos de la clase por su
/// cuenta, así el nivel al que se concede cada elección vive solo en el
/// contenido.
/// Una elección de competencia pendiente, con sus opciones ya resueltas: la
/// ficha entrega ids concretos y la UI no vuelve a interpretar "vacío = todas".
class ProficiencyChoiceSlot {
  /// Dote que la concede. Habilidoso es repetible, así que puede repetirse.
  final String groupId;
  final String name;

  /// Cuántas competencias concede esta dote.
  final int count;

  /// Habilidades elegibles, ya expandidas.
  final List<String> skills;

  /// Herramientas elegibles, ya expandidas (vacío si la dote no las admite).
  final List<String> tools;
  final List<String> chosen;
  final bool replaceable;

  /// Este cupo concede **Pericia**, no competencia. La UI lo necesita para
  /// rotular y, sobre todo, para invertir el bloqueo: en un cupo normal una
  /// habilidad que ya tenés se muestra bloqueada, y acá es al revés, porque ser
  /// competente es el requisito para poder elegirla.
  final bool expertise;

  const ProficiencyChoiceSlot({
    required this.groupId,
    required this.name,
    required this.count,
    required this.skills,
    required this.tools,
    this.chosen = const [],
    this.replaceable = false,
    this.expertise = false,
  });

  /// Todo lo elegible, en el orden en que se muestra.
  List<String> get options => [...skills, ...tools];

  int get pending => (count - chosen.length).clamp(0, count);

  String get featId {
    if (!groupId.startsWith('feat:')) return groupId;
    final value = groupId.substring(5);
    final proficiency = value.indexOf(':proficiency');
    final base = proficiency < 0 ? value : value.substring(0, proficiency);
    final occurrence = base.lastIndexOf(':');
    if (occurrence < 0) return base;
    final suffix = base.substring(occurrence + 1);
    return int.tryParse(suffix) == null ? base : base.substring(0, occurrence);
  }

  String get featName => name;

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'name': name,
        'count': count,
        'skills': skills,
        'tools': tools,
        'chosen': chosen,
        'replaceable': replaceable,
        'expertise': expertise,
        'featId': featId,
      };
}

class FeatureChoiceSlot {
  final String groupId;
  final String name;

  /// Categoría de dote de la que salen las opciones.
  final String featCategory;

  /// Cuántas se pueden tener a este nivel.
  final int count;

  /// Si se puede cambiar una elección ya hecha al subir de nivel.
  final bool replaceable;

  /// Opciones que trae el propio rasgo. Cuando no está vacío reemplaza a
  /// [featCategory] como pozo: son elecciones de clase que no son dotes.
  final List<FeatureOption> options;

  const FeatureChoiceSlot({
    required this.groupId,
    required this.name,
    required this.featCategory,
    required this.count,
    required this.replaceable,
    this.options = const [],
  });

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'name': name,
        'featCategory': featCategory,
        'count': count,
        'replaceable': replaceable,
        if (options.isNotEmpty)
          'options': options.map((o) => o.toJson()).toList(),
      };
}

class ItemChoiceSlot {
  final String groupId;
  final String name;
  final int count;
  final int maxActive;
  final bool replaceable;
  final List<String> optionItemIds;
  final List<String> chosenItemIds;

  const ItemChoiceSlot({
    required this.groupId,
    required this.name,
    required this.count,
    required this.maxActive,
    required this.replaceable,
    this.optionItemIds = const [],
    this.chosenItemIds = const [],
  });

  int get pending => (count - chosenItemIds.length).clamp(0, count);

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'name': name,
        'count': count,
        'maxActive': maxActive,
        'replaceable': replaceable,
        'optionItemIds': optionItemIds,
        'chosenItemIds': chosenItemIds,
      };
}

/// Elección resuelta de ejemplares de arma para una regla contextual.
///
/// La UI recibe ids concretos y no reimplementa filtros ni consulta dotes.
class TargetChoiceSlot {
  final String groupId;
  final String name;
  final int count;
  final bool replaceable;
  final List<String> eligibleEntryIds;
  final List<String> creatableWeaponIds;
  final List<String> chosenEntryIds;

  const TargetChoiceSlot({
    required this.groupId,
    required this.name,
    required this.count,
    required this.replaceable,
    this.eligibleEntryIds = const [],
    this.creatableWeaponIds = const [],
    this.chosenEntryIds = const [],
  });

  int get pending => (count - chosenEntryIds.length).clamp(0, count);

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'name': name,
        'count': count,
        'replaceable': replaceable,
        'eligibleEntryIds': eligibleEntryIds,
        'creatableWeaponIds': creatableWeaponIds,
        'chosenEntryIds': chosenEntryIds,
      };
}

/// Una elección de idiomas pendiente, con el pozo ya resuelto: lo que el
/// personaje ya sabe por otra vía no se ofrece.
class LanguageChoiceSlot {
  final String groupId;
  final String name;
  final int count;

  /// Idiomas elegibles, ya sin los que el personaje sabe por otra vía.
  final List<String> options;

  /// Lo elegido, ya revalidado contra [options].
  final List<String> chosen;

  const LanguageChoiceSlot({
    required this.groupId,
    required this.name,
    required this.count,
    required this.options,
    this.chosen = const [],
  });

  int get pending => (count - chosen.length).clamp(0, count);

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'name': name,
        'count': count,
        'options': options,
        'chosen': chosen,
      };
}

/// Una elección de conjuros pendiente, con el pozo ya filtrado: la ficha
/// entrega ids concretos y la UI no vuelve a interpretar los filtros.
///
/// Lleva la forma autocontenida de [ProficiencyChoiceSlot] —[chosen] y
/// [pending] adentro— y no la declarativa de [FeatureChoiceSlot], porque
/// revalidar la elección contra el pozo es trabajo del compilador y no algo que
/// la UI deba repetir.
class SpellChoiceSlot {
  final String groupId;
  final String name;

  /// Cuántos conjuros concede este cupo.
  final int count;

  /// Conjuros elegibles, ya filtrados por nivel, lista, escuela y tiempo de
  /// lanzamiento, y sin lo que otro rasgo ya concede.
  final List<String> options;

  /// Lo elegido, ya revalidado contra [options]: lo guardado que dejó de
  /// calificar no llega hasta acá.
  final List<String> chosen;

  /// Si una elección ya hecha se puede cambiar más adelante.
  final bool replaceable;

  /// Si lo elegido se **concede** (queda siempre preparado) o solo se
  /// **señala** un conjuro que ya se conoce, como el truco de Descarga
  /// Agónica. Comparten cupo, pendiente y UI de elección; lo único que cambia
  /// es qué significa haber elegido, y la UI lo necesita para no prometer
  /// "no ocupa cupo" sobre algo que no se está sumando.
  final bool grantsSpells;

  const SpellChoiceSlot({
    required this.groupId,
    required this.name,
    required this.count,
    required this.options,
    this.chosen = const [],
    this.replaceable = false,
    this.grantsSpells = true,
  });

  int get pending => (count - chosen.length).clamp(0, count);

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'name': name,
        'count': count,
        'options': options,
        'chosen': chosen,
        'replaceable': replaceable,
        if (!grantsSpells) 'grantsSpells': false,
      };
}

/// Un bono al daño de un conjuro concreto y de dónde sale: "+4 (Descarga
/// Agónica)". Es un número ya resuelto; la ficha lo muestra sin recalcularlo.
class SpellDamageBonus {
  final int bonus;

  /// Rasgo que lo concede, para nombrarlo en la ficha.
  final String source;

  const SpellDamageBonus({required this.bonus, required this.source});

  Map<String, dynamic> toJson() => {'bonus': bonus, 'source': source};
}

/// Las formas de Forma Salvaje del druida: el pozo legal a su nivel y las que
/// tiene anotadas.
///
/// Lleva criaturas y no ids, igual que [CompanionOption]: la pantalla que
/// elige una forma muestra su CA, sus PG y su mordisco, y hacerla volver al
/// catálogo por cada una sería mandarla a buscar lo que la ficha ya tiene.
class WildShapeSlot {
  /// Cuántas formas puede tener anotadas.
  final int count;

  /// Bestias elegibles, ya filtradas por valor de desafío y vuelo, ordenadas
  /// por nombre.
  final List<Creature> options;

  /// Las anotadas, ya revalidadas contra [options]: una forma guardada que
  /// dejó de calificar —porque bajó de nivel— no llega hasta acá.
  final List<Creature> chosen;

  /// Puede lanzar conjuros transformado. Falso hasta nivel 18, y lo declara el
  /// contenido: acá no hay ningún número de nivel escrito.
  final bool canCast;

  /// PG temporales al transformarse, o null para los de la regla base (el
  /// nivel). Formas de Círculo da el triple del nivel de Druida.
  final int? tempHpOnEnter;

  /// CA mínima en forma, ya resuelta (13 + SAB de Formas de Círculo), o null.
  final int? armorClassFloor;

  /// Tipos de daño que los ataques de la bestia pueden elegir además del
  /// suyo (Resplandor Lunar).
  final List<String> damageTypeOptions;

  /// Bonos a salvaciones mientras dura la forma, ya resueltos (Dureza
  /// Acrecentada: SAB a CON).
  final Map<Ability, int> savingThrowBonuses;

  const WildShapeSlot({
    required this.count,
    required this.options,
    this.chosen = const [],
    this.canCast = false,
    this.tempHpOnEnter,
    this.armorClassFloor,
    this.damageTypeOptions = const [],
    this.savingThrowBonuses = const {},
  });

  int get pending => (count - chosen.length).clamp(0, count);

  Map<String, dynamic> toJson() => {
        'count': count,
        'options': [for (final c in options) c.toJson()],
        'chosen': [for (final c in chosen) c.toJson()],
        'canCast': canCast,
        'tempHpOnEnter': tempHpOnEnter,
        'armorClassFloor': armorClassFloor,
        'damageTypeOptions': damageTypeOptions,
        'savingThrowBonuses': _abilityMapJson(savingThrowBonuses),
      };
}

/// Qué economía de acción consume un ataque.
///
/// La resuelve el motor y no la ficha: derivarla en la UI de `offHand` y la
/// maestría sería reimplementar la regla fuera del motor.
enum AttackAction {
  action,
  bonusAction;

  static AttackAction fromJson(String? v) =>
      v == 'bonusAction' ? AttackAction.bonusAction : AttackAction.action;

  String toJson() => name;
}

/// Ataque calculado a partir del arma equipada.
/// Dados de daño con tipo propio que un ataque suma en cada acierto.
class WeaponExtraDamage {
  final String dice;

  /// Id de [DamageType].
  final String type;

  const WeaponExtraDamage({required this.dice, required this.type});

  Map<String, dynamic> toJson() => {'dice': dice, 'type': type};
}

/// Un renglón de la cuenta de un ataque: de dónde sale cada número. Lo arma
/// el motor para que la ficha lo explique sin sumar nada.
class AttackPart {
  /// 'ability' | 'proficiency' | 'magic' | 'feature' | 'exhaustion' |
  /// 'creature' | 'dice' | 'extra'
  final String kind;

  /// Lo que suma; 0 en 'dice' y 'extra'.
  final int amount;

  /// Nombre de la fuente, o el id de la característica en 'ability'.
  final String source;

  /// Por qué aplica, solo en 'ability' y 'proficiency'.
  final String? reason;

  /// Solo en 'dice' y 'extra'.
  final String? dice;

  /// Solo en 'extra': id de tipo de daño, o varios separados por `|`.
  final String? type;

  const AttackPart({
    required this.kind,
    this.amount = 0,
    this.source = '',
    this.reason,
    this.dice,
    this.type,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'amount': amount,
        'source': source,
        if (reason != null) 'reason': reason,
        if (dice != null) 'dice': dice,
        if (type != null) 'type': type,
      };
}

class Attack {
  final String weaponId;
  final String baseWeaponId;
  final String? sourceEntryId;
  final String name;

  /// Qué arma es según el catálogo, solo si [name] es un nombre propio.
  final String? catalogName;
  final int attackBonus;
  final bool proficient;
  final Ability abilityUsed;

  /// Cadena de daño lista para mostrar, p.ej. "1d8 + 3".
  final String damage;
  final String damageType;
  final List<String> damageTypeOptions;

  /// Dados que se tiran aparte en cada acierto, con su tipo (Golpes
  /// Radiantes). Ver [WeaponRuleEffect.extraDamageDice].
  final List<WeaponExtraDamage> extraDamage;

  /// Puede usarse como canalizador mientras esta regla de arma esté activa.
  final bool spellcastingFocus;

  /// Ataques permitidos con esta arma al realizar la acción de Atacar. Puede
  /// diferir del valor global cuando una regla está limitada a un objetivo.
  final int attacksPerAction;

  /// Maestría aplicada si el arma está entre las elegidas (2024).
  final String? mastery;

  /// Si el arma está empuñada en la mano secundaria.
  final bool offHand;

  /// Acción que consume. El ataque de mano secundaria es acción adicional,
  /// salvo que el arma aplique la maestría Mellar (Nick), que lo mete dentro
  /// de la acción de Atacar.
  final AttackAction action;

  /// Resultado mínimo del d20 que es crítico: 20 salvo que un rasgo lo baje
  /// (Crítico Mejorado del Campeón, 19).
  final int critRange;

  /// La parte del daño que pone cada estado activo, ya incluida en [damage].
  final List<ModeDamageBonus> modeBonuses;

  /// Alcance normal y largo en pies, o null. Va en el ataque y no se busca en
  /// el catálogo porque hay armas que no están ahí: las de la Armadura
  /// Arcana.
  final (int, int)? range;

  /// Las partes de [attackBonus]: suman exactamente eso.
  final List<AttackPart> attackParts;

  /// Las partes de [damage] (el dado primero; los `amount` suman su
  /// modificador) y los [extraDamage]. Vacía en los ataques de bestia, cuyo
  /// perfil trae el daño ya cerrado.
  final List<AttackPart> damageParts;

  /// Alcance cuerpo a cuerpo en pies; null a distancia y en las bestias.
  final int? reach;

  const Attack({
    required this.weaponId,
    String? baseWeaponId,
    this.sourceEntryId,
    required this.name,
    this.catalogName,
    required this.attackBonus,
    this.proficient = false,
    this.abilityUsed = Ability.strength,
    required this.damage,
    required this.damageType,
    List<String>? damageTypeOptions,
    this.extraDamage = const [],
    this.spellcastingFocus = false,
    this.attacksPerAction = 1,
    this.mastery,
    this.offHand = false,
    this.action = AttackAction.action,
    this.critRange = 20,
    this.modeBonuses = const [],
    this.range,
    this.attackParts = const [],
    this.damageParts = const [],
    this.reach,
  })  : baseWeaponId = baseWeaponId ?? weaponId,
        damageTypeOptions = damageTypeOptions ?? const [];

  /// El daño completo para mostrar: «1d8 + 6 Cortante + 1d8 Radiante».
  ///
  /// La ficha y la vista del DM armaban cada una «daño + tipo» a mano; con
  /// el daño extra, la que se olvidara de sumarlo mostraba menos de lo que
  /// el personaje pega.
  /// "90/300 pies" para mostrar, o null si el ataque no tiene alcance.
  String? get rangeLabel => switch (range) {
        (final normal, final long) =>
          '$normal/$long ${localized('pies', 'feet')}',
        null => null,
      };

  String get damageText => [
        '$damage ${DamageType.labelFor(damageType)}'.trim(),
        for (final extra in extraDamage) _extraText(extra.dice, extra.type),
      ].join(' + ');

  /// Lo que se tira en un crítico: cada dado dos veces, lo que se suma igual.
  /// Sin el tipo del daño principal, que ya está en [damageText]; los extras
  /// llevan el suyo porque cada uno puede ser distinto. Vacío sin desglose
  /// (bestias) o sin daño.
  String get critDamageText => damageParts.isEmpty
      ? ''
      : [
          if (damage.isNotEmpty) _doubleDice(damage),
          for (final extra in extraDamage)
            _extraText(_doubleDice(extra.dice), extra.type),
        ].join(' + ');

  static String _extraText(String dice, String type) =>
      '$dice ${type.split('|').map(DamageType.labelFor).join(localized(' o ', ' or '))}';

  static String _doubleDice(String text) => text.replaceAllMapped(
      RegExp(r'(\d+)d(\d+)'), (m) => '${int.parse(m[1]!) * 2}d${m[2]}');

  /// Copia con los campos indicados reemplazados.
  ///
  /// Existe para que las capas que se aplican **sobre** la ficha ya calculada
  /// —la Forma Salvaje, el Cansancio— no tengan que reconstruir los quince
  /// campos a mano. Reconstruir a mano es como se perdieron campos antes.
  Attack copyWith({
    String? weaponId,
    String? baseWeaponId,
    Object? sourceEntryId = _unset,
    String? name,
    Object? catalogName = _unset,
    int? attackBonus,
    bool? proficient,
    Ability? abilityUsed,
    String? damage,
    String? damageType,
    List<String>? damageTypeOptions,
    List<WeaponExtraDamage>? extraDamage,
    bool? spellcastingFocus,
    int? attacksPerAction,
    Object? mastery = _unset,
    bool? offHand,
    AttackAction? action,
    int? critRange,
    List<ModeDamageBonus>? modeBonuses,
    Object? range = _unset,
    List<AttackPart>? attackParts,
    List<AttackPart>? damageParts,
    Object? reach = _unset,
  }) =>
      Attack(
        weaponId: weaponId ?? this.weaponId,
        baseWeaponId: baseWeaponId ?? this.baseWeaponId,
        sourceEntryId: identical(sourceEntryId, _unset)
            ? this.sourceEntryId
            : sourceEntryId as String?,
        name: name ?? this.name,
        catalogName: identical(catalogName, _unset)
            ? this.catalogName
            : catalogName as String?,
        attackBonus: attackBonus ?? this.attackBonus,
        proficient: proficient ?? this.proficient,
        abilityUsed: abilityUsed ?? this.abilityUsed,
        damage: damage ?? this.damage,
        damageType: damageType ?? this.damageType,
        damageTypeOptions: damageTypeOptions ?? this.damageTypeOptions,
        extraDamage: extraDamage ?? this.extraDamage,
        spellcastingFocus: spellcastingFocus ?? this.spellcastingFocus,
        attacksPerAction: attacksPerAction ?? this.attacksPerAction,
        mastery: identical(mastery, _unset) ? this.mastery : mastery as String?,
        offHand: offHand ?? this.offHand,
        action: action ?? this.action,
        critRange: critRange ?? this.critRange,
        modeBonuses: modeBonuses ?? this.modeBonuses,
        range: identical(range, _unset) ? this.range : range as (int, int)?,
        attackParts: attackParts ?? this.attackParts,
        damageParts: damageParts ?? this.damageParts,
        reach: identical(reach, _unset) ? this.reach : reach as int?,
      );

  Map<String, dynamic> toJson() => {
        'weaponId': weaponId,
        'baseWeaponId': baseWeaponId,
        if (sourceEntryId != null) 'sourceEntryId': sourceEntryId,
        'name': name,
        if (catalogName != null) 'catalogName': catalogName,
        'attackBonus': attackBonus,
        'proficient': proficient,
        'abilityUsed': abilityUsed.name,
        'damage': damage,
        'damageType': damageType,
        'damageTypeOptions': damageTypeOptions,
        // El daño ya armado, con el «o» de un extra de dos tipos resuelto.
        'damageText': damageText,
        if (extraDamage.isNotEmpty)
          'extraDamage': [for (final e in extraDamage) e.toJson()],
        'spellcastingFocus': spellcastingFocus,
        'attacksPerAction': attacksPerAction,
        'mastery': mastery,
        'offHand': offHand,
        'action': action.toJson(),
        'critRange': critRange,
        'modeBonuses': [for (final b in modeBonuses) b.toJson()],
        if (range != null) 'range': [range!.$1, range!.$2],
        'attackParts': [for (final p in attackParts) p.toJson()],
        'damageParts': [for (final p in damageParts) p.toJson()],
        'critDamageText': critDamageText,
        if (reach != null) 'reach': reach,
      };
}

/// Bloque de lanzamiento de conjuros derivado. Presente solo si el personaje
/// tiene una clase (o rasgo) lanzadora.
class Spellcasting {
  final Ability ability;
  final CasterProgression progression;
  final SpellPreparation preparation;

  /// Cuándo se cambian los preparados: lo dice la clase, no la pantalla.
  final PreparedSwap preparedSwap;
  final String spellList;

  /// CD de salvación = 8 + competencia + mod. de característica de lanzamiento.
  final int saveDc;

  /// Bono de ataque de conjuro = competencia + mod. de característica.
  final int attackBonus;

  final int cantripsKnown;

  /// Conjuros que se pueden preparar (si [preparation] es prepared): nivel de
  /// clase lanzadora + mod. de característica (mínimo 1).
  final int preparedCount;

  /// Espacios de conjuro por nivel (nivel de conjuro → cantidad).
  final Map<int, int> slotsByLevel;

  const Spellcasting({
    required this.ability,
    required this.progression,
    required this.preparation,
    this.preparedSwap = PreparedSwap.longRestAll,
    required this.spellList,
    required this.saveDc,
    required this.attackBonus,
    required this.cantripsKnown,
    required this.preparedCount,
    required this.slotsByLevel,
  });

  /// Copia con los campos indicados reemplazados. Ver [Attack.copyWith].
  Spellcasting copyWith({
    Ability? ability,
    CasterProgression? progression,
    SpellPreparation? preparation,
    PreparedSwap? preparedSwap,
    String? spellList,
    int? saveDc,
    int? attackBonus,
    int? cantripsKnown,
    int? preparedCount,
    Map<int, int>? slotsByLevel,
  }) =>
      Spellcasting(
        ability: ability ?? this.ability,
        progression: progression ?? this.progression,
        preparation: preparation ?? this.preparation,
        preparedSwap: preparedSwap ?? this.preparedSwap,
        spellList: spellList ?? this.spellList,
        saveDc: saveDc ?? this.saveDc,
        attackBonus: attackBonus ?? this.attackBonus,
        cantripsKnown: cantripsKnown ?? this.cantripsKnown,
        preparedCount: preparedCount ?? this.preparedCount,
        slotsByLevel: slotsByLevel ?? this.slotsByLevel,
      );

  Map<String, dynamic> toJson() => {
        'ability': ability.name,
        'progression': progression.toJson(),
        'preparation': preparation.toJson(),
        'preparedSwap': preparedSwap.toJson(),
        'spellList': spellList,
        'saveDc': saveDc,
        'attackBonus': attackBonus,
        'cantripsKnown': cantripsKnown,
        'preparedCount': preparedCount,
        'slotsByLevel': {
          for (final e in slotsByLevel.entries) '${e.key}': e.value
        },
      };
}

/// Fuente de lanzamiento de conjuros de una clase dentro de una ficha
/// multiclase. Los espacios normales se combinan en [ComputedSheet], pero la
/// lista, la aptitud y la preparación permanecen en este bloque.
class SpellcastingBlock {
  final String classId;
  final int classLevel;
  final Spellcasting spellcasting;

  const SpellcastingBlock({
    required this.classId,
    required this.classLevel,
    required this.spellcasting,
  });

  Map<String, dynamic> toJson() => {
        'classId': classId,
        'classLevel': classLevel,
        'spellcasting': spellcasting.toJson(),
      };
}

/// Una fórmula alternativa de CA sin armadura concedida por una clase.
class ArmorClassFormula {
  final String? classId;
  final Ability ability;
  final bool allowShield;

  const ArmorClassFormula({
    this.classId,
    required this.ability,
    required this.allowShield,
  });

  Map<String, dynamic> toJson() => {
        'classId': classId,
        'ability': ability.name,
        'allowShield': allowShield,
      };
}

/// Un bonus a una característica junto con **de dónde salió**.
///
/// El total por sí solo no se puede explicar en la mesa: cuando el DM pregunta
/// por qué Inteligencia es 20 y no 18, la respuesta ("+2 del trasfondo") no se
/// puede reconstruir desde el número final. Por eso el acumulador de
/// `SheetBuilder` guarda además cada aporte con su fuente.
class AbilityBonus {
  final Ability ability;
  final int amount;

  /// Nombre legible de la fuente, tal como lo declara el contenido: el nombre
  /// del trasfondo, de la dote, de la especie. No es un id.
  final String source;

  const AbilityBonus({
    required this.ability,
    required this.amount,
    required this.source,
  });

  Map<String, dynamic> toJson() =>
      {'ability': ability.name, 'amount': amount, 'source': source};
}

/// Un aporte a las pruebas de una habilidad que no es competencia ni Pericia:
/// hoy solo el "+mod. de Sabiduría (mínimo +1)" de Orden Divina y Orden
/// Primordial. Lleva la fuente por el mismo motivo que [AbilityBonus].
class SkillBonus {
  final int amount;
  final String source;
  const SkillBonus({required this.amount, required this.source});

  Map<String, dynamic> toJson() => {'amount': amount, 'source': source};
}

/// Un aporte a la iniciativa además del mod. de Destreza: la dote Alerta
/// (bonificador por competencia), Emboscador Temible (mod. de Sabiduría).
/// Lleva la fuente por el mismo motivo que [AbilityBonus].
class InitiativeBonus {
  final int amount;
  final String source;
  const InitiativeBonus({required this.amount, required this.source});

  Map<String, dynamic> toJson() => {'amount': amount, 'source': source};
}

/// Un estado activable que el personaje tiene, y si está activo. Ver
/// [ActiveModeEffect].
class ActiveMode {
  final String id;
  final String name;

  /// Clave del recurso que gasta en `CombatState.resourceUsage`, o null.
  final String? resourceKey;

  /// Las del estado y las que le agregan otras fuentes (Oso, Águila, Lobo).
  final List<ActiveModeVariant> variants;

  /// PG temporales que da al activarlo (la Vitalidad del Árbol), ya
  /// resueltos con el nivel. `CombatOps.activateMode` los aplica.
  final int tempHpOnActivate;

  /// Estados que termina al activarlo (la Furia Irracional).
  final List<String> endsConditions;

  /// Quedar incapacitado lo termina (ver `ActiveModeEffect`).
  final bool endsWhenIncapacitated;

  /// Por qué no se puede activar ahora, o null si se puede. Uno que no
  /// termina al quedar incapacitado puede estar activo y bloqueado a la vez:
  /// sigue, pero no se vuelve a prender sin acciones.
  final ActiveModeBlock? blockedBy;

  bool get available => blockedBy == null;

  final bool active;

  /// Variante elegida al activarlo, o null. Si el estado admite varias
  /// ([multiSelect]), sus ids separados por coma.
  final String? activeVariant;

  /// Las variantes elegidas, ya resueltas: una, ninguna o varias.
  List<ActiveModeVariant> get chosenVariants {
    final ids = activeVariant?.split(',') ?? const <String>[];
    return [
      for (final v in variants)
        if (ids.contains(v.id)) v,
    ];
  }

  /// Ver `ActiveModeEffect.requiresMode` y `ActiveModeEffect.multiSelect`.
  final String? requiresMode;
  final bool multiSelect;

  /// Lo que el estado le suma a la ficha mientras está activo, para decirlo
  /// sin que la pantalla lo deduzca: las resistencias que trajo (no las que
  /// ya había), sus ventajas y el mayor bonificador al daño que dio a un
  /// ataque, con la característica que lo exige. Vacíos si está apagado.
  final List<String> resistances;

  /// Inmunidades a estados que trajo este modo (la Furia Irracional), para
  /// decirlo sin que la pantalla lo deduzca. Vacío si está apagado.
  final List<String> conditionImmunities;
  final List<Advantage> advantages;
  final int damageBonus;
  final Ability? damageAbility;
  final bool noSpellcasting;

  const ActiveMode({
    required this.id,
    required this.name,
    this.resourceKey,
    this.variants = const [],
    this.tempHpOnActivate = 0,
    this.endsConditions = const [],
    this.endsWhenIncapacitated = true,
    this.requiresMode,
    this.multiSelect = false,
    this.blockedBy,
    this.active = false,
    this.activeVariant,
    this.resistances = const [],
    this.conditionImmunities = const [],
    this.advantages = const [],
    this.damageBonus = 0,
    this.damageAbility,
    this.noSpellcasting = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'resourceKey': resourceKey,
        'variants': [for (final v in variants) v.toJson()],
        'tempHpOnActivate': tempHpOnActivate,
        'endsConditions': endsConditions,
        'endsWhenIncapacitated': endsWhenIncapacitated,
        'blockedBy': blockedBy?.name,
        'available': available,
        'active': active,
        'activeVariant': activeVariant,
        'requiresMode': requiresMode,
        'multiSelect': multiSelect,
        'resistances': resistances,
        'conditionImmunities': conditionImmunities,
        'advantages': [for (final a in advantages) a.toJson()],
        'damageBonus': damageBonus,
        'damageAbility': damageAbility?.name,
        'noSpellcasting': noSpellcasting,
      };
}

/// Por qué un estado activable no se puede prender ahora.
enum ActiveModeBlock {
  /// La Furia no se toma con armadura pesada puesta.
  heavyArmor,

  /// Incapacitado (o un estado que lo incluye): no se pueden tomar acciones.
  incapacitated,

  /// Pide otro estado activo que no está (el Poder de lo Salvaje, la Furia).
  needsMode,
}

/// Cuánto le suma un estado activo al daño de un ataque: «FURIA +2».
class ModeDamageBonus {
  final String modeId;
  final String name;
  final int amount;
  const ModeDamageBonus({
    required this.modeId,
    required this.name,
    required this.amount,
  });

  Map<String, dynamic> toJson() =>
      {'modeId': modeId, 'name': name, 'amount': amount};
}

/// Los dados de un rasgo al nivel actual: «Ataque Furtivo: 3d6». Ver
/// [ScalingDiceEffect].
class ScalingDice {
  final String name;
  final String dice;
  const ScalingDice({required this.name, required this.dice});

  Map<String, dynamic> toJson() => {'name': name, 'dice': dice};
}

/// Una ventaja permanente ya resuelta, con el rasgo que la da. Ver
/// [AdvantageEffect].
class Advantage {
  final AdvantageRoll roll;
  final List<Ability> abilities;
  final String? skill;
  final List<String> conditions;
  final bool vsSpells;
  final String source;

  const Advantage({
    required this.roll,
    this.abilities = const [],
    this.skill,
    this.conditions = const [],
    this.vsSpells = false,
    required this.source,
  });

  /// Solo vale en algunas tiradas de su tipo: contra un estado o contra
  /// conjuros. La ficha la muestra aparte y no en la fila de la salvación,
  /// para que no parezca que vale siempre.
  bool get conditional => conditions.isNotEmpty || vsSpells;

  Map<String, dynamic> toJson() => {
        'roll': roll.key,
        'abilities': [for (final a in abilities) a.name],
        'skill': skill,
        'conditions': conditions,
        'vsSpells': vsSpells,
        'source': source,
        'conditional': conditional,
      };
}

/// Centinela para distinguir "no se pasó el argumento" de "se pasó null" en
/// los `copyWith` de este archivo.
///
/// Hace falta de verdad, no es ceremonia: la Forma Salvaje tiene que poder
/// **borrar** la visión en la oscuridad del druida cuando la bestia no la
/// tiene, y sin centinela un `null` explícito sería indistinguible de no haber
/// pasado nada. Mismo recurso que usa `Character.copyWith` para desequipar.
const Object _unset = Object();

/// Resultado **derivado y de solo lectura** de compilar un personaje.
/// La UI de la ficha lee de aquí; nunca recalcula a mano.
class ComputedSheet {
  final int level;
  final int proficiencyBonus;
  final Map<String, int> classLevels;
  final Map<int, int> hitDiceBySize;
  final Map<Ability, int> abilityScores;
  final Map<Ability, int> abilityModifiers;

  /// Cada bonus que se sumó a una característica, con su fuente, **en el orden
  /// en que se aplicaron**. Es lo que permite explicar un valor final; el
  /// puntaje asignado en la creación no está acá, se deduce con
  /// [baseAbilityScore].
  final List<AbilityBonus> abilityBonuses;

  /// Modificador situacional que se suma a **toda prueba con d20** —prueba de
  /// característica, salvación, habilidad y tirada de ataque— y a nada más.
  ///
  /// Vive acá y **no descontado de [abilityModifiers]** porque ese mapa además
  /// alimenta el daño, la CD de conjuros, los PG máximos, la CA y la capacidad
  /// de carga, y nada de eso es una tirada. Hoy el único que lo mueve es el
  /// Cansancio (−2 por nivel, ver `applyExhaustion`); es un entero con signo y
  /// no una "penalización" positiva para que sumar sea siempre sumar.
  ///
  /// **Contrato, y es la trampa del doble conteo:** ningún consumidor suma
  /// esto a mano. O llama a un getter de tirada ([abilityCheck],
  /// [savingThrow], [skillModifier], [passivePerception]), que ya lo incluyen,
  /// o lee un entero plano ([initiative], [Attack.attackBonus],
  /// [Spellcasting.attackBonus]) que la capa **ya dejó ajustado**.
  final int d20Modifier;

  /// Si un rasgo le da Inspiración Heroica al terminar un descanso largo
  /// (Ingenioso, del Humano).
  ///
  /// Es solo la declaración de *quién la gana solo*: el estado —si la tiene
  /// ahora mismo— vive en `CombatState.heroicInspiration`, porque cualquier
  /// personaje puede tenerla si el DM se la concede.
  final bool heroicInspirationOnLongRest;

  /// La armadura no le exige Fuerza (Armadura Arcana del Armero).
  final bool ignoresArmorStrength;

  /// Aprendiz de Mucho: [skillModifier] suma la mitad del bonificador por
  /// competencia en las habilidades sin competencia.
  final bool halfProficiencyUnskilled;

  final Set<Ability> savingThrowProficiencies;
  final int savingThrowBonus;

  /// Bonos a una salvación sola, además de [savingThrowBonus]. Hoy los pone
  /// solo la Forma Salvaje del Círculo de la Luna (SAB a CON).
  final Map<Ability, int> savingThrowBonusByAbility;
  final Set<String> skillProficiencies;

  /// Habilidades con **Pericia**: el bonificador por competencia cuenta doble.
  /// Siempre es un subconjunto de [skillProficiencies] — el compilador lo
  /// garantiza, porque la Pericia se elige entre las competencias que ya tenés.
  /// Para leer el modificador de una habilidad no hace falta cruzar los dos
  /// conjuntos a mano: está [skillModifier].
  final Set<String> expertiseSkills;

  /// Aportes extra por habilidad, ya resueltos a número y con su fuente.
  /// [skillModifier] los suma; la ficha los muestra en el desglose.
  final Map<String, List<SkillBonus>> skillBonuses;

  /// Bonos a todas las pruebas de una característica (no a sus salvaciones).
  /// El Glamour de Otro Mundo suma Sabiduría a las de Carisma.
  final Map<Ability, List<SkillBonus>> abilityCheckBonuses;

  final Set<String> armorProficiencies;
  final Set<String> weaponProficiencies;
  final Set<String> toolProficiencies;

  final int maxHp;
  final int hitDie;
  final int armorClass;
  final List<ArmorClassFormula> unarmoredDefenseOptions;
  final String? selectedUnarmoredDefenseClassId;

  /// Peso total de la mochila en libras, monedas incluidas.
  ///
  /// Se calcula acá y no en la pantalla porque lo miran dos consumidores —la
  /// ficha y la validación— y dos cuentas separadas se desincronizan.
  final double carriedWeight;

  /// Tamaño ya resuelto: el elegido por el personaje si la especie ofrece la
  /// elección, y si no el de la especie. La UI lee esto y nunca `Race.size`,
  /// que para las especies con `sizeOptions` es solo el valor por defecto.
  final String size;

  final int speed;

  /// Mod. de Destreza más [initiativeBonuses]. Se guarda sumado porque es lo
  /// que lee casi todo el mundo; el desglose va al lado.
  final int initiative;

  /// Lo que se suma a la iniciativa además de la Destreza, con su fuente.
  final List<InitiativeBonus> initiativeBonuses;

  /// Ventajas permanentes, con su fuente. Para leerlas por tirada están
  /// [saveAdvantages], [skillAdvantages], [initiativeAdvantages] y
  /// [conditionalAdvantages].
  final List<Advantage> advantages;

  /// Dados de rasgos que no son recurso, al nivel actual (Ataque Furtivo).
  final List<ScalingDice> scalingDice;

  /// Estados activables (Furia), activos o no. Los números de la ficha ya
  /// incluyen los efectos de los activos.
  final List<ActiveMode> activeModes;
  final int? darkvision;

  /// Velocidades además de [speed], en pies (trepar 30, nadar 30).
  final Map<MovementMode, int> speeds;

  /// Sentidos además de [darkvision], con su alcance en pies.
  final Map<Sense, int> senses;

  final Set<String> resistances;
  final Set<String> immunities;

  /// Estados a los que el personaje es inmune (`charmed`, `poisoned`…). No van
  /// en [immunities]: eso es daño. Una que solo rige con un estado activo
  /// (Furia) entra cuando ese estado está prendido.
  final Set<String> conditionImmunities;

  final int weaponMasterySlots;

  /// Objetos mágicos que puede tener sintonizados: los 3 de la regla general
  /// o más, si un rasgo lo sube. Ver [AttunementSlotsEffect].
  final int attunementSlots;
  final int attacksPerAction;

  final List<Attack> attacks;
  final List<PassiveTrait> passives;
  final List<CharacterResource> resources;

  /// Compañeros invocables a este nivel (Cañón Arcano, Defensor de Acero,
  /// familiar, corcel). Vacío para la enorme mayoría de los personajes.
  final List<CompanionOption> companions;

  /// Conjuros concedidos por rasgos (linajes, dotes), fuera de la magia de clase.
  final List<InnateSpell> innateSpells;

  /// Conjuros que un rasgo mantiene **siempre preparados** (los de subclase del
  /// Artífice, los Conjuros de Juramento del Paladín).
  ///
  /// A diferencia de [innateSpells], se lanzan con los espacios normales de la
  /// clase: lo único que los distingue de un preparado común es que no ocupan
  /// cupo y no se pueden desmarcar. Van por id, igual que `Character.spellIds`;
  /// el nombre lo resuelve quien tenga el catálogo.
  final Set<String> alwaysPreparedSpellIds;

  /// Concesiones siempre preparadas agrupadas por clase de origen. No se
  /// persiste: permite que un editor de una fuente no quite concesiones de
  /// otra clase.
  final Map<String, Set<String>> alwaysPreparedSpellIdsByClass;

  /// Conjuros que un rasgo **suma a la lista** de la que el personaje elige
  /// (los Conjuros de la Marca de las dotes de marca dracónica).
  ///
  /// No están concedidos: elegirlos gasta el cupo normal, igual que cualquier
  /// conjuro de la lista de clase. Es el contrato con la aplicación, que
  /// pregunta a la ficha en vez de recorrer las dotes por su cuenta.
  final Set<String> spellListAdditionIds;

  /// Las que suma una clase solo a su propia lista (Secretos Mágicos). Para
  /// armar la lista elegible usá [spellListAdditionsFor].
  final Map<String, Set<String>> spellListAdditionIdsByClass;

  Set<String> spellListAdditionsFor(String classId) => {
        ...spellListAdditionIds,
        ...?spellListAdditionIdsByClass[classId],
      };

  /// Talento Fiable: en pruebas con competencia, un d20 menor cuenta como este.
  final int? checkFloorD20;

  /// Poderío Indómito: en pruebas y salvaciones de estas características el
  /// total no baja de la puntuación.
  final Set<Ability> checkFloorScores;

  /// Elecciones abiertas del personaje a este nivel (Estilo de Combate,
  /// Invocaciones Sobrenaturales…), con su cantidad ya resuelta.
  final List<FeatureChoiceSlot> featureChoiceSlots;
  final List<ItemChoiceSlot> itemChoiceSlots;
  final List<TargetChoiceSlot> targetChoiceSlots;

  /// Competencias que el personaje todavía tiene que elegir por una dote
  /// (Habilidoso, Mente Aguda), con sus opciones ya resueltas.
  ///
  /// Es el contrato con la aplicación: pregunta a la ficha cuántas faltan y de
  /// qué lista salen, en vez de recorrer las dotes por su cuenta.
  final List<ProficiencyChoiceSlot> proficiencyChoiceSlots;

  /// Cupos de **Pericia** pendientes o elegidos, en una lista aparte de
  /// [proficiencyChoiceSlots] a propósito.
  ///
  /// Mezclarlos rompería los consumidores del otro camino: el chequeo de
  /// duplicados de la validación dispararía siempre para una Pericia legal
  /// (la habilidad ya está entre las competencias, que es justamente el
  /// requisito), y la UI bloquea las opciones que ya tenés, que acá son las
  /// únicas elegibles.
  final List<ProficiencyChoiceSlot> expertiseChoiceSlots;

  /// Idiomas que sabe el personaje: Común, los dos elegidos en el origen, los
  /// que conceda un rasgo y los de una elección resuelta, ya unidos y sin
  /// repetir.
  final Set<String> languages;

  /// Idiomas que todavía tiene que elegir por un rasgo (Jerga de Ladrones).
  final List<LanguageChoiceSlot> languageChoiceSlots;

  /// Conjuros que el personaje todavía tiene que elegir por un rasgo, con el
  /// pozo ya filtrado (Conjuros Característicos, Descubrimientos Mágicos).
  ///
  /// Lo ya elegido no queda solo acá: también está en [alwaysPreparedSpellIds],
  /// que es por donde el resto del sistema lo ve.
  final List<SpellChoiceSlot> spellChoiceSlots;

  /// Bonos al daño por id de conjuro (Descarga Agónica sobre el truco
  /// elegido). Lista porque la regla admite varias fuentes sobre conjuros
  /// distintos y nada impide que un homebrew apile dos sobre el mismo.
  final Map<String, List<SpellDamageBonus>> spellDamageBonuses;

  /// Formas de Forma Salvaje, o null si el personaje no es druida.
  final WildShapeSlot? wildShape;

  /// El Renombre con cada casa dragonmarcada (ver `computeRenown`); vacío si la
  /// regla opcional está apagada o ninguna fuente nombra una casa.
  final List<HouseRenown> renown;

  /// Bloque de lanzamiento de conjuros, o null si el personaje no lanza.
  final Spellcasting? spellcasting;

  /// Fuentes de lanzamiento por clase. [spellcasting] se conserva como alias
  /// para consumidores monoclase y expone los espacios normales combinados.
  final List<SpellcastingBlock> spellcastingBlocks;
  final Map<int, int> normalSpellSlotsByLevel;
  final Map<int, int> pactSlotsByLevel;

  const ComputedSheet({
    required this.level,
    required this.proficiencyBonus,
    this.classLevels = const {},
    this.hitDiceBySize = const {},
    required this.abilityScores,
    required this.abilityModifiers,
    this.abilityBonuses = const [],
    this.d20Modifier = 0,
    this.heroicInspirationOnLongRest = false,
    this.ignoresArmorStrength = false,
    this.halfProficiencyUnskilled = false,
    required this.savingThrowProficiencies,
    this.savingThrowBonus = 0,
    this.savingThrowBonusByAbility = const {},
    required this.skillProficiencies,
    this.expertiseSkills = const {},
    this.skillBonuses = const {},
    this.abilityCheckBonuses = const {},
    required this.armorProficiencies,
    required this.weaponProficiencies,
    required this.toolProficiencies,
    required this.maxHp,
    required this.hitDie,
    required this.armorClass,
    this.unarmoredDefenseOptions = const [],
    this.selectedUnarmoredDefenseClassId,
    this.carriedWeight = 0,
    this.size = 'Mediano',
    required this.speed,
    required this.initiative,
    this.initiativeBonuses = const [],
    this.advantages = const [],
    this.scalingDice = const [],
    this.activeModes = const [],
    required this.darkvision,
    this.speeds = const {},
    this.senses = const {},
    required this.resistances,
    required this.immunities,
    this.conditionImmunities = const {},
    required this.weaponMasterySlots,
    this.attunementSlots = baseAttunementSlots,
    required this.attacksPerAction,
    required this.attacks,
    required this.passives,
    required this.resources,
    this.companions = const [],
    this.innateSpells = const [],
    this.alwaysPreparedSpellIds = const {},
    this.alwaysPreparedSpellIdsByClass = const {},
    this.spellListAdditionIds = const {},
    this.spellListAdditionIdsByClass = const {},
    this.checkFloorD20,
    this.checkFloorScores = const {},
    this.featureChoiceSlots = const [],
    this.itemChoiceSlots = const [],
    this.targetChoiceSlots = const [],
    this.proficiencyChoiceSlots = const [],
    this.expertiseChoiceSlots = const [],
    this.spellChoiceSlots = const [],
    this.spellDamageBonuses = const {},
    this.wildShape,
    this.renown = const [],
    this.languages = const {},
    this.languageChoiceSlots = const [],
    this.spellcasting,
    this.spellcastingBlocks = const [],
    this.normalSpellSlotsByLevel = const {},
    this.pactSlotsByLevel = const {},
  });

  /// Copia con los campos indicados reemplazados.
  ///
  /// Es la herramienta de las capas que se aplican **sobre** la ficha ya
  /// calculada: `applyWildShape` y `applyExhaustion`. Antes cada una
  /// reconstruía el objeto campo por campo, y así fue como la Forma Salvaje
  /// perdió `skillBonuses` y `carriedWeight` sin que nadie se enterara — un
  /// druida transformado se quedaba sin su bono de Orden Primordial y con la
  /// mochila en cero.
  ///
  /// Hay un test que compara los campos de la clase contra los parámetros de
  /// este método: un campo nuevo sin su parámetro acá se perdería en silencio.
  ComputedSheet copyWith({
    int? level,
    int? proficiencyBonus,
    Map<String, int>? classLevels,
    Map<int, int>? hitDiceBySize,
    Map<Ability, int>? abilityScores,
    Map<Ability, int>? abilityModifiers,
    List<AbilityBonus>? abilityBonuses,
    int? d20Modifier,
    bool? heroicInspirationOnLongRest,
    bool? ignoresArmorStrength,
    bool? halfProficiencyUnskilled,
    Set<Ability>? savingThrowProficiencies,
    int? savingThrowBonus,
    Map<Ability, int>? savingThrowBonusByAbility,
    Set<String>? skillProficiencies,
    Set<String>? expertiseSkills,
    Map<String, List<SkillBonus>>? skillBonuses,
    Map<Ability, List<SkillBonus>>? abilityCheckBonuses,
    Set<String>? armorProficiencies,
    Set<String>? weaponProficiencies,
    Set<String>? toolProficiencies,
    int? maxHp,
    int? hitDie,
    int? armorClass,
    List<ArmorClassFormula>? unarmoredDefenseOptions,
    Object? selectedUnarmoredDefenseClassId = _unset,
    double? carriedWeight,
    String? size,
    int? speed,
    int? initiative,
    List<InitiativeBonus>? initiativeBonuses,
    List<Advantage>? advantages,
    List<ScalingDice>? scalingDice,
    List<ActiveMode>? activeModes,
    Object? darkvision = _unset,
    Map<MovementMode, int>? speeds,
    Map<Sense, int>? senses,
    Set<String>? resistances,
    Set<String>? immunities,
    Set<String>? conditionImmunities,
    int? weaponMasterySlots,
    int? attunementSlots,
    int? attacksPerAction,
    List<Attack>? attacks,
    List<PassiveTrait>? passives,
    List<CharacterResource>? resources,
    List<CompanionOption>? companions,
    List<InnateSpell>? innateSpells,
    Set<String>? alwaysPreparedSpellIds,
    Map<String, Set<String>>? alwaysPreparedSpellIdsByClass,
    Set<String>? spellListAdditionIds,
    Map<String, Set<String>>? spellListAdditionIdsByClass,
    int? checkFloorD20,
    Set<Ability>? checkFloorScores,
    List<FeatureChoiceSlot>? featureChoiceSlots,
    List<ItemChoiceSlot>? itemChoiceSlots,
    List<TargetChoiceSlot>? targetChoiceSlots,
    List<ProficiencyChoiceSlot>? proficiencyChoiceSlots,
    List<ProficiencyChoiceSlot>? expertiseChoiceSlots,
    List<SpellChoiceSlot>? spellChoiceSlots,
    Map<String, List<SpellDamageBonus>>? spellDamageBonuses,
    Object? wildShape = _unset,
    List<HouseRenown>? renown,
    Set<String>? languages,
    List<LanguageChoiceSlot>? languageChoiceSlots,
    Object? spellcasting = _unset,
    List<SpellcastingBlock>? spellcastingBlocks,
    Map<int, int>? normalSpellSlotsByLevel,
    Map<int, int>? pactSlotsByLevel,
  }) =>
      ComputedSheet(
        level: level ?? this.level,
        proficiencyBonus: proficiencyBonus ?? this.proficiencyBonus,
        classLevels: classLevels ?? this.classLevels,
        hitDiceBySize: hitDiceBySize ?? this.hitDiceBySize,
        abilityScores: abilityScores ?? this.abilityScores,
        abilityModifiers: abilityModifiers ?? this.abilityModifiers,
        abilityBonuses: abilityBonuses ?? this.abilityBonuses,
        d20Modifier: d20Modifier ?? this.d20Modifier,
        heroicInspirationOnLongRest:
            heroicInspirationOnLongRest ?? this.heroicInspirationOnLongRest,
        ignoresArmorStrength: ignoresArmorStrength ?? this.ignoresArmorStrength,
        halfProficiencyUnskilled:
            halfProficiencyUnskilled ?? this.halfProficiencyUnskilled,
        savingThrowProficiencies:
            savingThrowProficiencies ?? this.savingThrowProficiencies,
        savingThrowBonus: savingThrowBonus ?? this.savingThrowBonus,
        savingThrowBonusByAbility:
            savingThrowBonusByAbility ?? this.savingThrowBonusByAbility,
        skillProficiencies: skillProficiencies ?? this.skillProficiencies,
        expertiseSkills: expertiseSkills ?? this.expertiseSkills,
        skillBonuses: skillBonuses ?? this.skillBonuses,
        abilityCheckBonuses: abilityCheckBonuses ?? this.abilityCheckBonuses,
        armorProficiencies: armorProficiencies ?? this.armorProficiencies,
        weaponProficiencies: weaponProficiencies ?? this.weaponProficiencies,
        toolProficiencies: toolProficiencies ?? this.toolProficiencies,
        maxHp: maxHp ?? this.maxHp,
        hitDie: hitDie ?? this.hitDie,
        armorClass: armorClass ?? this.armorClass,
        unarmoredDefenseOptions:
            unarmoredDefenseOptions ?? this.unarmoredDefenseOptions,
        selectedUnarmoredDefenseClassId:
            identical(selectedUnarmoredDefenseClassId, _unset)
                ? this.selectedUnarmoredDefenseClassId
                : selectedUnarmoredDefenseClassId as String?,
        carriedWeight: carriedWeight ?? this.carriedWeight,
        size: size ?? this.size,
        speed: speed ?? this.speed,
        initiative: initiative ?? this.initiative,
        initiativeBonuses: initiativeBonuses ?? this.initiativeBonuses,
        advantages: advantages ?? this.advantages,
        scalingDice: scalingDice ?? this.scalingDice,
        activeModes: activeModes ?? this.activeModes,
        darkvision: identical(darkvision, _unset)
            ? this.darkvision
            : darkvision as int?,
        speeds: speeds ?? this.speeds,
        senses: senses ?? this.senses,
        resistances: resistances ?? this.resistances,
        immunities: immunities ?? this.immunities,
        conditionImmunities: conditionImmunities ?? this.conditionImmunities,
        weaponMasterySlots: weaponMasterySlots ?? this.weaponMasterySlots,
        attunementSlots: attunementSlots ?? this.attunementSlots,
        attacksPerAction: attacksPerAction ?? this.attacksPerAction,
        attacks: attacks ?? this.attacks,
        passives: passives ?? this.passives,
        resources: resources ?? this.resources,
        companions: companions ?? this.companions,
        innateSpells: innateSpells ?? this.innateSpells,
        alwaysPreparedSpellIds:
            alwaysPreparedSpellIds ?? this.alwaysPreparedSpellIds,
        alwaysPreparedSpellIdsByClass:
            alwaysPreparedSpellIdsByClass ?? this.alwaysPreparedSpellIdsByClass,
        spellListAdditionIds: spellListAdditionIds ?? this.spellListAdditionIds,
        spellListAdditionIdsByClass:
            spellListAdditionIdsByClass ?? this.spellListAdditionIdsByClass,
        checkFloorD20: checkFloorD20 ?? this.checkFloorD20,
        checkFloorScores: checkFloorScores ?? this.checkFloorScores,
        featureChoiceSlots: featureChoiceSlots ?? this.featureChoiceSlots,
        itemChoiceSlots: itemChoiceSlots ?? this.itemChoiceSlots,
        targetChoiceSlots: targetChoiceSlots ?? this.targetChoiceSlots,
        proficiencyChoiceSlots:
            proficiencyChoiceSlots ?? this.proficiencyChoiceSlots,
        expertiseChoiceSlots: expertiseChoiceSlots ?? this.expertiseChoiceSlots,
        spellChoiceSlots: spellChoiceSlots ?? this.spellChoiceSlots,
        spellDamageBonuses: spellDamageBonuses ?? this.spellDamageBonuses,
        wildShape: identical(wildShape, _unset)
            ? this.wildShape
            : wildShape as WildShapeSlot?,
        renown: renown ?? this.renown,
        languages: languages ?? this.languages,
        languageChoiceSlots: languageChoiceSlots ?? this.languageChoiceSlots,
        spellcasting: identical(spellcasting, _unset)
            ? this.spellcasting
            : spellcasting as Spellcasting?,
        spellcastingBlocks: spellcastingBlocks ?? this.spellcastingBlocks,
        normalSpellSlotsByLevel:
            normalSpellSlotsByLevel ?? this.normalSpellSlotsByLevel,
        pactSlotsByLevel: pactSlotsByLevel ?? this.pactSlotsByLevel,
      );

  /// Toda la ficha como JSON, para el cliente que no corre el motor en Dart.
  ///
  /// Lleva los campos y además lo que la ficha **calcula** con ellos —
  /// salvaciones, pruebas, habilidades, Percepción pasiva, capacidad de
  /// carga—, para que quien la consuma no reimplemente ninguna suma. Las
  /// claves de los mapas por característica van por nombre y en el orden del
  /// enum; los conjuntos, ordenados.
  ///
  /// Un campo público nuevo hay que sumarlo acá: `computed_sheet_json_test`
  /// compara los campos de la clase contra las claves del resultado.
  Map<String, dynamic> toJson() => {
        'level': level,
        'proficiencyBonus': proficiencyBonus,
        'classLevels': {
          for (final k in _sortedJson(classLevels.keys)) k: classLevels[k]!,
        },
        'hitDiceBySize': _levelMapJson(hitDiceBySize),
        'abilityScores': _abilityMapJson(abilityScores),
        'abilityModifiers': _abilityMapJson(abilityModifiers),
        'abilityBonuses': [for (final b in abilityBonuses) b.toJson()],
        'd20Modifier': d20Modifier,
        'heroicInspirationOnLongRest': heroicInspirationOnLongRest,
        'ignoresArmorStrength': ignoresArmorStrength,
        'halfProficiencyUnskilled': halfProficiencyUnskilled,
        'savingThrowProficiencies': [
          for (final a in Ability.values)
            if (savingThrowProficiencies.contains(a)) a.name,
        ],
        'savingThrowBonus': savingThrowBonus,
        'savingThrowBonusByAbility': _abilityMapJson(savingThrowBonusByAbility),
        'skillProficiencies': _sortedJson(skillProficiencies),
        'expertiseSkills': _sortedJson(expertiseSkills),
        'skillBonuses': {
          for (final k in _sortedJson(skillBonuses.keys))
            k: [for (final b in skillBonuses[k]!) b.toJson()],
        },
        'abilityCheckBonuses': {
          for (final a in Ability.values)
            if (abilityCheckBonuses.containsKey(a))
              a.name: [for (final b in abilityCheckBonuses[a]!) b.toJson()],
        },
        'armorProficiencies': _sortedJson(armorProficiencies),
        'weaponProficiencies': _sortedJson(weaponProficiencies),
        'toolProficiencies': _sortedJson(toolProficiencies),
        'maxHp': maxHp,
        'hitDie': hitDie,
        'armorClass': armorClass,
        'unarmoredDefenseOptions': [
          for (final o in unarmoredDefenseOptions) o.toJson(),
        ],
        'selectedUnarmoredDefenseClassId': selectedUnarmoredDefenseClassId,
        'carriedWeight': carriedWeight,
        'size': size,
        'speed': speed,
        'initiative': initiative,
        'initiativeBonuses': [for (final b in initiativeBonuses) b.toJson()],
        'advantages': [for (final a in advantages) a.toJson()],
        'scalingDice': [for (final d in scalingDice) d.toJson()],
        'activeModes': [for (final m in activeModes) m.toJson()],
        'darkvision': darkvision,
        'speeds': {
          for (final m in MovementMode.values)
            if (speeds.containsKey(m)) m.name: speeds[m]!,
        },
        'senses': {
          for (final s in Sense.values)
            if (senses.containsKey(s)) s.name: senses[s]!,
        },
        'resistances': _sortedJson(resistances),
        'immunities': _sortedJson(immunities),
        'conditionImmunities': _sortedJson(conditionImmunities),
        'weaponMasterySlots': weaponMasterySlots,
        'attunementSlots': attunementSlots,
        'attacksPerAction': attacksPerAction,
        'attacks': [for (final a in attacks) a.toJson()],
        'passives': [for (final p in passives) p.toJson()],
        'resources': [for (final r in resources) r.toJson()],
        'companions': [for (final c in companions) c.toJson()],
        'innateSpells': [for (final i in innateSpells) i.toJson()],
        'alwaysPreparedSpellIds': _sortedJson(alwaysPreparedSpellIds),
        'alwaysPreparedSpellIdsByClass': {
          for (final k in _sortedJson(alwaysPreparedSpellIdsByClass.keys))
            k: _sortedJson(alwaysPreparedSpellIdsByClass[k]!),
        },
        'spellListAdditionIds': _sortedJson(spellListAdditionIds),
        'spellListAdditionIdsByClass': {
          for (final e in spellListAdditionIdsByClass.entries)
            e.key: _sortedJson(e.value),
        },
        'checkFloorD20': checkFloorD20,
        'checkFloorScores': [
          for (final a in Ability.values)
            if (checkFloorScores.contains(a)) a.name,
        ],
        'featureChoiceSlots': [for (final c in featureChoiceSlots) c.toJson()],
        'itemChoiceSlots': [for (final c in itemChoiceSlots) c.toJson()],
        'targetChoiceSlots': [for (final c in targetChoiceSlots) c.toJson()],
        'proficiencyChoiceSlots': [
          for (final c in proficiencyChoiceSlots) c.toJson(),
        ],
        'expertiseChoiceSlots': [
          for (final c in expertiseChoiceSlots) c.toJson(),
        ],
        'languages': _sortedJson(languages),
        'languageChoiceSlots': [
          for (final c in languageChoiceSlots) c.toJson()
        ],
        'spellChoiceSlots': [for (final c in spellChoiceSlots) c.toJson()],
        'spellDamageBonuses': {
          for (final k in _sortedJson(spellDamageBonuses.keys))
            k: [for (final b in spellDamageBonuses[k]!) b.toJson()],
        },
        'wildShape': wildShape?.toJson(),
        'renown': [for (final r in renown) r.toJson()],
        'spellcasting': spellcasting?.toJson(),
        'spellcastingBlocks': [for (final b in spellcastingBlocks) b.toJson()],
        'normalSpellSlotsByLevel': _levelMapJson(normalSpellSlotsByLevel),
        'pactSlotsByLevel': _levelMapJson(pactSlotsByLevel),
        // Lo que la ficha calcula con los campos de arriba. Va ya resuelto
        // para que el cliente no repita la suma (ver [skillModifier]).
        'baseAbilityScores': {
          for (final a in Ability.values)
            if (abilityScores.containsKey(a)) a.name: baseAbilityScore(a),
        },
        'abilityChecks': {
          for (final a in Ability.values)
            if (abilityModifiers.containsKey(a)) a.name: abilityCheck(a),
        },
        'savingThrows': {
          for (final a in Ability.values)
            if (abilityModifiers.containsKey(a)) a.name: savingThrow(a),
        },
        // Total mínimo de cada tirada, solo donde un rasgo pone un piso.
        'abilityCheckFloors': {
          for (final a in Ability.values)
            if (abilityCheckFloor(a) case final floor?) a.name: floor,
        },
        'savingThrowFloors': {
          for (final a in Ability.values)
            if (savingThrowFloor(a) case final floor?) a.name: floor,
        },
        'skillFloors': {
          for (final s in Skill.values)
            if (skillFloor(s.id) case final floor?) s.id: floor,
        },
        'skillModifiers': {
          for (final k in _sortedJson([for (final s in Skill.values) s.id]))
            k: skillModifier(k),
        },
        // Las ventajas ya filtradas por tirada (con su fuente): el cliente no
        // repite qué ventaja vale en qué fila.
        'saveAdvantages': {
          for (final a in Ability.values)
            if (abilityModifiers.containsKey(a))
              a.name: [for (final v in saveAdvantages(a)) v.toJson()],
        },
        'skillAdvantages': {
          for (final s in Skill.values)
            if (skillAdvantages(s.id).isNotEmpty)
              s.id: [for (final v in skillAdvantages(s.id)) v.toJson()],
        },
        'initiativeAdvantages': [
          for (final v in initiativeAdvantages) v.toJson(),
        ],
        'conditionalAdvantages': [
          for (final v in conditionalAdvantages) v.toJson(),
        ],
        'passivePerception': passivePerception,
        'carryingCapacity': carryingCapacity,
        'isEncumbered': isEncumbered,
      };

  /// Cuánto peso podés llevar: Fuerza × 15 libras (capítulo 1, "Carrying
  /// Capacity"). Getter y no campo guardado: es una multiplicación sobre una
  /// puntuación que ya está acá.
  int get carryingCapacity => (abilityScores[Ability.strength] ?? 10) * 15;

  /// Si la mochila pasa la capacidad. Solo informativo: en 2024 el núcleo no
  /// trae penalizaciones por sobrecarga, así que nada de esto toca la velocidad
  /// ni las tiradas.
  bool get isEncumbered => carriedWeight > carryingCapacity;

  /// Los bonus que recibió [a], en orden de aplicación.
  List<AbilityBonus> bonusesFor(Ability a) => [
        for (final b in abilityBonuses)
          if (b.ability == a) b
      ];

  /// El puntaje **antes** de cualquier bonus: lo que se asignó en la creación.
  /// Se deduce restando en vez de guardarse aparte, así no hay dos fuentes de
  /// verdad que se puedan desincronizar.
  int baseAbilityScore(Ability a) =>
      abilityScores[a]! -
      bonusesFor(a).fold<int>(0, (sum, b) => sum + b.amount);

  /// Modificador más lo situacional (Cansancio), sin los bonos que solo valen
  /// para pruebas. Las salvaciones salen de acá para no arrastrarlos.
  int _d20Base(Ability a) => abilityModifiers[a]! + d20Modifier;

  int abilityCheckBonus(Ability a) =>
      (abilityCheckBonuses[a] ?? const <SkillBonus>[]).fold(
        0,
        (sum, b) => sum + b.amount,
      );

  /// Prueba de característica: el modificador, lo situacional y los bonos a
  /// las pruebas de esa característica (Glamour de Otro Mundo).
  ///
  /// Único lugar donde vive esta suma, por el mismo motivo que
  /// [skillModifier]: la ficha leía `abilityModifiers` directo y una capa que
  /// baje las tiradas no tenía dónde entrar sin ensuciar el daño y la CD.
  int abilityCheck(Ability a) => _d20Base(a) + abilityCheckBonus(a);

  /// Tirada de salvación total para [a] (mod + competencia si aplica).
  ///
  /// No incluye [abilityCheckBonus]: sumar Sabiduría a las pruebas de Carisma
  /// no la suma a la salvación.
  int savingThrow(Ability a) =>
      _d20Base(a) +
      (savingThrowProficiencies.contains(a) ? proficiencyBonus : 0) +
      savingThrowBonus +
      (savingThrowBonusByAbility[a] ?? 0);

  /// Modificador total de una habilidad: **único lugar donde vive esta suma**.
  /// Antes la hacían a mano la Percepción pasiva y la ficha, cada una por su
  /// lado, y así fue como Pericia no llegó a ninguna de las dos.
  ///
  /// Un id que no está en el catálogo de habilidades devuelve 0 en vez de
  /// reventar: puede venir de contenido homebrew que inventó una habilidad.
  int skillModifier(String skillId) {
    final ability = Skill.fromId(skillId)?.ability;
    if (ability == null) return 0;
    return abilityCheck(ability) +
        (expertiseSkills.contains(skillId)
            ? proficiencyBonus * 2
            : skillProficiencies.contains(skillId)
                ? proficiencyBonus
                : halfProficiencyUnskilled
                    ? proficiencyBonus ~/ 2
                    : 0) +
        (skillBonuses[skillId] ?? const <SkillBonus>[])
            .fold(0, (sum, b) => sum + b.amount);
  }

  /// Total mínimo de una prueba de [a], o null si nada le pone piso.
  int? abilityCheckFloor(Ability a) =>
      checkFloorScores.contains(a) ? abilityScores[a] : null;

  /// Lo mismo para la salvación: el rasgo que mira la puntuación vale en las
  /// dos.
  int? savingThrowFloor(Ability a) => abilityCheckFloor(a);

  /// Total mínimo de una prueba de la habilidad: el mayor entre el d20 mínimo
  /// (solo con competencia) y la puntuación de su característica.
  int? skillFloor(String skillId) {
    final ability = Skill.fromId(skillId)?.ability;
    if (ability == null) return null;
    final byDie = checkFloorD20 != null && skillProficiencies.contains(skillId)
        ? checkFloorD20! + skillModifier(skillId)
        : null;
    final byScore = abilityCheckFloor(ability);
    if (byDie == null) return byScore;
    return byScore == null ? byDie : max(byDie, byScore);
  }

  /// Percepción pasiva: 10 + el modificador de Percepción, Pericia incluida.
  int get passivePerception => 10 + skillModifier('perception');

  /// Ventajas que valen en **toda** salvación de [a].
  List<Advantage> saveAdvantages(Ability a) => [
        for (final v in advantages)
          if (v.roll == AdvantageRoll.savingThrow &&
              !v.conditional &&
              (v.abilities.isEmpty || v.abilities.contains(a)))
            v,
      ];

  /// Ventajas que valen en toda prueba de la habilidad [skillId]: las que la
  /// nombran y las de su característica (Atletismo es una prueba de Fuerza).
  List<Advantage> skillAdvantages(String skillId) {
    final ability = Skill.fromId(skillId)?.ability;
    return [
      for (final v in advantages)
        if (v.roll == AdvantageRoll.abilityCheck &&
            !v.conditional &&
            (v.skill == null
                ? v.abilities.isEmpty || v.abilities.contains(ability)
                : v.skill == skillId))
          v,
    ];
  }

  List<Advantage> get initiativeAdvantages => [
        for (final v in advantages)
          if (v.roll == AdvantageRoll.initiative) v,
      ];

  /// Las que no caben en una fila: contra estados, contra conjuros y en las
  /// salvaciones contra muerte. La ficha las lista aparte.
  List<Advantage> get conditionalAdvantages => [
        for (final v in advantages)
          if (v.conditional || v.roll == AdvantageRoll.deathSave) v,
      ];
}

/// Una fila de «De dónde sale» del Renombre de una casa: el trasfondo o la dote
/// que la nombra y cuánto suma. [level] es el de la Mejora de Característica
/// que dio la dote; null en un trasfondo.
class RenownSource {
  /// `background` | `feat`.
  final String kind;
  final String id;
  final String name;
  final int amount;
  final int? level;

  const RenownSource({
    required this.kind,
    required this.id,
    required this.name,
    required this.amount,
    this.level,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'id': id,
        'name': name,
        'amount': amount,
        if (level != null) 'level': level,
      };
}

/// Lo que da un rango ya alcanzado: lo general de todas las casas y, aparte, lo
/// propio de esta ([house], null si el catálogo no trae nada para ese rango).
class RenownBenefit {
  final String rankId;
  final String name;
  final int minScore;
  final List<String> general;
  final String? house;

  const RenownBenefit({
    required this.rankId,
    required this.name,
    required this.minScore,
    this.general = const [],
    this.house,
  });

  Map<String, dynamic> toJson() => {
        'rankId': rankId,
        'name': name,
        'minScore': minScore,
        'general': general,
        'house': house,
      };
}

/// El Renombre del personaje con una casa dragonmarcada, ya calculado (ver
/// `computeRenown`). Los nombres vienen resueltos del catálogo, igual que en el
/// resto de [ComputedSheet].
class HouseRenown {
  final String houseId;

  /// Sin «Casa»: la interfaz compone «Casa Cannith».
  final String name;
  final List<RenownSource> sources;

  /// Lo que el jugador anotó como ganado en misiones.
  final int earned;

  /// Tiene la Marca Aberrante, así que el interruptor de [aberrantKnown] aplica.
  final bool canBeAberrant;

  /// La casa sabe de la Marca Aberrante: −2.
  final bool aberrantKnown;
  final int total;
  final String? rankId;
  final String? rankName;
  final String? nextRankId;
  final String? nextRankName;

  /// Puntaje del rango siguiente (null en el máximo) y del actual (0 sin rango):
  /// los extremos de la barra de progreso.
  final int? nextAt;
  final int prevAt;
  final int favorsUsed;

  /// Tantos favores como el puntaje con rango; 0 sin rango.
  final int favorsMax;

  /// Pidió más favores de los que el puntaje sostiene: la casa puede cobrarse
  /// uno.
  final bool overdrawn;
  final int? gpPerDay;
  final String? lifestyle;
  final List<RenownBenefit> benefits;

  const HouseRenown({
    required this.houseId,
    required this.name,
    this.sources = const [],
    this.earned = 0,
    this.canBeAberrant = false,
    this.aberrantKnown = false,
    required this.total,
    this.rankId,
    this.rankName,
    this.nextRankId,
    this.nextRankName,
    this.nextAt,
    this.prevAt = 0,
    this.favorsUsed = 0,
    this.favorsMax = 0,
    this.overdrawn = false,
    this.gpPerDay,
    this.lifestyle,
    this.benefits = const [],
  });

  Map<String, dynamic> toJson() => {
        'houseId': houseId,
        'name': name,
        'sources': [for (final s in sources) s.toJson()],
        'earned': earned,
        'canBeAberrant': canBeAberrant,
        'aberrantKnown': aberrantKnown,
        'total': total,
        'rankId': rankId,
        'rankName': rankName,
        'nextRankId': nextRankId,
        'nextRankName': nextRankName,
        'nextAt': nextAt,
        'prevAt': prevAt,
        'favorsUsed': favorsUsed,
        'favorsMax': favorsMax,
        'overdrawn': overdrawn,
        'gpPerDay': gpPerDay,
        'lifestyle': lifestyle,
        'benefits': [for (final b in benefits) b.toJson()],
      };
}
