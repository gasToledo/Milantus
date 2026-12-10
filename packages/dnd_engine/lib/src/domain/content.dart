import 'ability.dart';
import 'content_source.dart';
import 'effects.dart';
import 'content_language.dart';

/// Raza (o especie, en terminología 2024).
class Race {
  final String id;
  final String name;
  final ContentSource source;

  /// Tipo de criatura de la especie (Humanoide, Feérico, Aberración, etc.).
  final String creatureType;

  /// Tamaño de la especie. Cuando [sizeOptions] no está vacío es solo el valor
  /// por defecto: el que manda es el elegido por el personaje.
  final String size;

  /// Tamaños entre los que elige el jugador al seleccionar la especie. Vacío
  /// significa "sin elección": el tamaño es [size] y no hay nada que preguntar.
  final List<String> sizeOptions;

  final int speed;
  final List<Effect> effects;

  /// Cantidad de competencias de habilidad a elegir libremente y de qué lista
  /// (vacía = cualquiera). Ej.: Humano 2024 → 1 habilidad ("Habilidoso").
  final int skillChoiceCount;
  final List<String> skillChoiceFrom;

  /// Identificador del ícono (mapeado a un ícono de Material en la app).
  /// Null = ícono genérico.
  final String? iconId;

  /// Línea de sabor para las tarjetas de selección. Null = sin tagline.
  final String? tagline;

  /// Presentación narrativa de la especie, separada de sus reglas mecánicas.
  final String description;

  const Race({
    required this.id,
    required this.name,
    required this.source,
    this.creatureType = 'Humanoide',
    this.size = 'Mediano',
    this.sizeOptions = const [],
    this.speed = 30,
    this.effects = const [],
    this.skillChoiceCount = 0,
    this.skillChoiceFrom = const [],
    this.iconId,
    this.tagline,
    this.description = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        'creatureType': creatureType,
        'size': size,
        'sizeOptions': sizeOptions,
        'speed': speed,
        'skillChoiceCount': skillChoiceCount,
        'skillChoiceFrom': skillChoiceFrom,
        'iconId': iconId,
        'tagline': tagline,
        'description': description,
        'effects': effects.map((e) => e.toJson()).toList(),
      };

  factory Race.fromJson(Map<String, dynamic> j) => Race(
        id: j['id'] as String,
        name: j['name'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        creatureType: j['creatureType'] as String? ?? 'Humanoide',
        size: j['size'] as String? ?? 'Mediano',
        sizeOptions: (j['sizeOptions'] as List? ?? const [])
            .whereType<String>()
            .toList(),
        speed: j['speed'] as int? ?? 30,
        effects: Effect.listFromJson(j['effects']),
        skillChoiceCount: j['skillChoiceCount'] as int? ?? 0,
        skillChoiceFrom: (j['skillChoiceFrom'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        iconId: j['iconId'] as String?,
        tagline: j['tagline'] as String?,
        description: j['description'] as String? ?? '',
      );
}

/// Rasgo de clase que se obtiene a un nivel concreto.
class ClassFeature {
  final int level;
  final String name;
  final String description;
  final List<Effect> effects;

  const ClassFeature({
    required this.level,
    required this.name,
    this.description = '',
    this.effects = const [],
  });

  Map<String, dynamic> toJson() => {
        'level': level,
        'name': name,
        'description': description,
        'effects': effects.map((e) => e.toJson()).toList(),
      };

  factory ClassFeature.fromJson(Map<String, dynamic> j) => ClassFeature(
        level: j['level'] as int,
        name: j['name'] as String,
        description: j['description'] as String? ?? '',
        effects: Effect.listFromJson(j['effects']),
      );
}

/// Los rasgos de [all] hasta [level] inclusive, **en orden de nivel**.
///
/// Ordenar acá no es cosmético: es lo que hace cierta la convención de que
/// varios [ResourceEffect] con el mismo id declaran tramos y **gana el de mayor
/// nivel**. Quien la aplica es `SheetBuilder.applyEffect`, que hace
/// `_resources[id] = e`, o sea gana *el último aplicado*. Los arrays del
/// contenido no están ordenados por nivel (el Guerrero declara
/// 1,1,1,4,4,10,10,16,2,2,5,…), así que sin este orden la convención solo se
/// cumple por casualidad, cuando el autor del contenido declaró los tramos
/// ascendentes.
///
/// El desempate por posición original es necesario porque `List.sort` de Dart
/// no es estable, y entre dos rasgos del mismo nivel el orden del contenido es
/// el que decide (p.ej. cuál de dos efectos sobre el mismo campo pisa al otro).
List<ClassFeature> featuresUpToLevel(List<ClassFeature> all, int level) {
  final selected = [
    for (final (i, f) in all.indexed)
      if (f.level <= level) (i, f),
  ];
  selected.sort((a, b) {
    final (ai, af) = a;
    final (bi, bf) = b;
    return af.level != bf.level
        ? af.level.compareTo(bf.level)
        : ai.compareTo(bi);
  });
  return [for (final (_, f) in selected) f];
}

/// Competencias y requisitos que una clase concede al entrar por multiclase.
/// Es distinto de las competencias iniciales completas de [CharacterClass].
class MulticlassRules {
  final List<Ability> abilityRequirements;
  final String abilityRequirementMode;
  final List<String> armorProficiencies;
  final List<String> weaponProficiencies;
  final List<String> toolProficiencies;
  final List<String> instrumentProficiencies;
  final int skillChoiceCount;
  final List<String> skillChoiceFrom;

  const MulticlassRules({
    this.abilityRequirements = const [],
    this.abilityRequirementMode = 'all',
    this.armorProficiencies = const [],
    this.weaponProficiencies = const [],
    this.toolProficiencies = const [],
    this.instrumentProficiencies = const [],
    this.skillChoiceCount = 0,
    this.skillChoiceFrom = const [],
  });

  bool meetsAbilityRequirements(Map<Ability, int> scores) {
    final met = abilityRequirements
        .where((ability) => (scores[ability] ?? 0) >= 13)
        .length;
    return abilityRequirementMode == 'any'
        ? met > 0
        : met == abilityRequirements.length;
  }

  String get requirementLabel => abilityRequirements.isEmpty
      ? localized('sin requisito declarado', 'no declared requirement')
      : abilityRequirements.map((ability) => '${ability.label} 13+').join(
            abilityRequirementMode == 'any'
                ? localized(' o ', ' or ')
                : localized(' y ', ' and '),
          );

  Map<String, dynamic> toJson() => {
        'abilityRequirements': [
          for (final ability in abilityRequirements) ability.name,
        ],
        'abilityRequirementMode': abilityRequirementMode,
        'armorProficiencies': armorProficiencies,
        'weaponProficiencies': weaponProficiencies,
        'toolProficiencies': toolProficiencies,
        'instrumentProficiencies': instrumentProficiencies,
        'skillChoiceCount': skillChoiceCount,
        'skillChoiceFrom': skillChoiceFrom,
      };

  factory MulticlassRules.fromJson(Map<String, dynamic> j) => MulticlassRules(
        abilityRequirements: (j['abilityRequirements'] as List? ?? const [])
            .map((e) => Ability.fromKey(e as String))
            .toList(),
        abilityRequirementMode: j['abilityRequirementMode'] as String? ?? 'all',
        armorProficiencies: (j['armorProficiencies'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        weaponProficiencies: (j['weaponProficiencies'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        toolProficiencies: (j['toolProficiencies'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        instrumentProficiencies:
            (j['instrumentProficiencies'] as List? ?? const [])
                .map((e) => e as String)
                .toList(),
        skillChoiceCount: j['skillChoiceCount'] as int? ?? 0,
        skillChoiceFrom: (j['skillChoiceFrom'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
      );
}

class CharacterClass {
  final String id;
  final String name;
  final ContentSource source;
  final int hitDie;
  final List<Ability> savingThrows;
  final List<String> armorProficiencies;
  final List<String> weaponProficiencies;
  final int skillChoiceCount;
  final List<String> skillChoiceFrom;

  /// Nivel al que se elige subclase (Guerrero 2024: nivel 3).
  final int subclassLevel;

  /// Niveles de Mejora de Característica (ASI). El Guerrero suma extras (6 y 14).
  final List<int> asiLevels;

  /// Color de acento de la clase, en hex ("#RRGGBB"), para la personalización
  /// visual. Null = sin acento propio (la UI usa el color por defecto).
  final String? accentColor;

  /// Identificador del ícono de la clase (mapeado a un ícono de Material en la
  /// app, p.ej. "shield" → Icons.shield). Null = ícono genérico.
  final String? iconId;

  final List<ClassFeature> features;
  final List<StartingEquipmentOption> startingEquipment;
  final MulticlassRules? multiclass;

  /// Reparto sugerido del conjunto estándar (15, 14, 13, 12, 10, 8), de la
  /// tabla «Conjunto estándar por clase» del SRD. Vacío si el contenido no lo
  /// trae (homebrew, clases fuera del SRD): la creación entonces no sugiere.
  final Map<Ability, int> suggestedScores;

  const CharacterClass({
    required this.id,
    required this.name,
    required this.source,
    required this.hitDie,
    this.savingThrows = const [],
    this.armorProficiencies = const [],
    this.weaponProficiencies = const [],
    this.skillChoiceCount = 0,
    this.skillChoiceFrom = const [],
    this.subclassLevel = 3,
    this.asiLevels = const [4, 8, 12, 16, 19],
    this.accentColor,
    this.iconId,
    this.features = const [],
    this.startingEquipment = const [],
    this.multiclass,
    this.suggestedScores = const {},
  });

  /// Rasgos activos hasta [level] inclusive, en orden de nivel.
  List<ClassFeature> featuresUpTo(int level) =>
      featuresUpToLevel(features, level);

  /// Rasgos ganados exactamente al alcanzar [level] (para mostrarlos al subir).
  List<ClassFeature> featuresAt(int level) =>
      features.where((f) => f.level == level).toList();

  bool isAsiLevel(int level) => asiLevels.contains(level);

  factory CharacterClass.fromJson(Map<String, dynamic> j) => CharacterClass(
        id: j['id'] as String,
        name: j['name'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        hitDie: j['hitDie'] as int,
        savingThrows: (j['savingThrows'] as List? ?? const [])
            .map((e) => Ability.fromKey(e as String))
            .toList(),
        armorProficiencies: (j['armorProficiencies'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        weaponProficiencies: (j['weaponProficiencies'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        skillChoiceCount: j['skillChoiceCount'] as int? ?? 0,
        skillChoiceFrom: (j['skillChoiceFrom'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        subclassLevel: j['subclassLevel'] as int? ?? 3,
        asiLevels: (j['asiLevels'] as List?)?.map((e) => e as int).toList() ??
            const [4, 8, 12, 16, 19],
        accentColor: j['accentColor'] as String?,
        iconId: j['iconId'] as String?,
        features: (j['features'] as List? ?? const [])
            .map((e) => ClassFeature.fromJson(e as Map<String, dynamic>))
            .toList(),
        startingEquipment: (j['startingEquipment'] as List? ?? const [])
            .map((e) => StartingEquipmentOption.fromJson(
                (e as Map).cast<String, dynamic>()))
            .toList(),
        suggestedScores: {
          for (final e in ((j['suggestedScores'] as Map?) ?? const {}).entries)
            Ability.fromKey(e.key as String): e.value as int,
        },
        multiclass: (j['multiclass'] as Map?) == null
            ? null
            : MulticlassRules.fromJson(
                (j['multiclass'] as Map).cast<String, dynamic>()),
      );
}

/// Subclase (Camino Primario, Escuela Arcana, Dominio, etc.). Pertenece a una
/// clase (`classId`) y aporta rasgos por nivel igual que la clase base. Se
/// elige al `subclassLevel` de la clase (2024: nivel 3 en todas). Oficial y
/// homebrew comparten este modelo.
class Subclass {
  final String id;
  final String name;
  final String classId;
  final ContentSource source;
  final String description;
  final List<ClassFeature> features;

  const Subclass({
    required this.id,
    required this.name,
    required this.classId,
    required this.source,
    this.description = '',
    this.features = const [],
  });

  /// Rasgos de subclase activos hasta [level] inclusive, en orden de nivel.
  List<ClassFeature> featuresUpTo(int level) =>
      featuresUpToLevel(features, level);

  /// Rasgos de subclase ganados exactamente al alcanzar [level].
  List<ClassFeature> featuresAt(int level) =>
      features.where((f) => f.level == level).toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'classId': classId,
        'source': source.toJson(),
        'description': description,
        'features': features.map((f) => f.toJson()).toList(),
      };

  factory Subclass.fromJson(Map<String, dynamic> j) => Subclass(
        id: j['id'] as String,
        name: j['name'] as String,
        classId: j['classId'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        description: j['description'] as String? ?? '',
        features: (j['features'] as List? ?? const [])
            .map((e) => ClassFeature.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Linaje de especie (Linaje Élfico, Ascendencia Dracónica, Legado Diabólico,
/// Ascendencia de Gigante…). Es el equivalente de [Subclass] para las especies:
/// pertenece a una especie (`raceId`) y aporta rasgos por nivel.
///
/// En 2024 no hay "subrazas": cada especie que lo requiere ofrece una elección
/// interna que se hace al crear el personaje y que puede seguir dando
/// beneficios a niveles superiores. Oficial y homebrew comparten este modelo.
class Lineage {
  final String id;
  final String name;
  final String raceId;
  final ContentSource source;
  final String description;
  final List<ClassFeature> features;

  const Lineage({
    required this.id,
    required this.name,
    required this.raceId,
    required this.source,
    this.description = '',
    this.features = const [],
  });

  /// Rasgos activos hasta [level] inclusive, en orden de nivel.
  List<ClassFeature> featuresUpTo(int level) =>
      featuresUpToLevel(features, level);

  /// Rasgos ganados exactamente al alcanzar [level].
  List<ClassFeature> featuresAt(int level) =>
      features.where((f) => f.level == level).toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'raceId': raceId,
        'source': source.toJson(),
        'description': description,
        'features': features.map((f) => f.toJson()).toList(),
      };

  factory Lineage.fromJson(Map<String, dynamic> j) => Lineage(
        id: j['id'] as String,
        name: j['name'] as String,
        raceId: j['raceId'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        description: j['description'] as String? ?? '',
        features: (j['features'] as List? ?? const [])
            .map((e) => ClassFeature.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Trasfondo. En 2024 otorga una distribución de +característica, competencias
/// fijas y una **dote de origen**.
class Background {
  final String id;
  final String name;
  final ContentSource source;

  /// Las tres características entre las que se reparte el aumento (2024).
  final List<Ability> abilityOptions;
  final List<String> skillProficiencies;
  final List<String> toolProficiencies;
  final String description;
  final String? originFeatId;
  final List<Effect> effects;
  final List<StartingEquipmentOption> startingEquipment;

  /// Identificador del ícono (mapeado a un ícono de Material en la app).
  final String? iconId;

  /// Línea de sabor para las tarjetas de selección.
  final String? tagline;

  const Background({
    required this.id,
    required this.name,
    required this.source,
    this.abilityOptions = const [],
    this.skillProficiencies = const [],
    this.toolProficiencies = const [],
    this.description = '',
    this.originFeatId,
    this.effects = const [],
    this.startingEquipment = const [],
    this.iconId,
    this.tagline,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        'abilityOptions': abilityOptions.map((a) => a.name).toList(),
        'skillProficiencies': skillProficiencies,
        'toolProficiencies': toolProficiencies,
        'description': description,
        'originFeatId': originFeatId,
        'iconId': iconId,
        'tagline': tagline,
        'effects': effects.map((e) => e.toJson()).toList(),
        'startingEquipment': startingEquipment.map((e) => e.toJson()).toList(),
      };

  factory Background.fromJson(Map<String, dynamic> j) => Background(
        id: j['id'] as String,
        name: j['name'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        abilityOptions: (j['abilityOptions'] as List? ?? const [])
            .map((e) => Ability.fromKey(e as String))
            .toList(),
        skillProficiencies: (j['skillProficiencies'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        toolProficiencies: (j['toolProficiencies'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        description: j['description'] as String? ?? '',
        originFeatId: j['originFeatId'] as String?,
        effects: Effect.listFromJson(j['effects']),
        iconId: j['iconId'] as String?,
        tagline: j['tagline'] as String?,
        startingEquipment: (j['startingEquipment'] as List? ?? const [])
            .map((e) => StartingEquipmentOption.fromJson(
                (e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// Una alternativa cerrada de equipo inicial (A, B o C).
class StartingEquipmentOption {
  final String id;
  final String label;
  final List<EquipmentGrant> grants;

  const StartingEquipmentOption({
    required this.id,
    required this.label,
    this.grants = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'grants': grants.map((e) => e.toJson()).toList(),
      };

  factory StartingEquipmentOption.fromJson(Map<String, dynamic> j) =>
      StartingEquipmentOption(
        id: j['id'] as String,
        label: j['label'] as String? ?? j['id'] as String,
        grants: (j['grants'] as List? ?? const [])
            .map((e) =>
                EquipmentGrant.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// Un objeto, una cantidad de monedas o una elección dentro de un paquete.
class EquipmentGrant {
  final String? itemId;
  final int quantity;
  final Map<String, int> coins;
  final List<String> chooseFromItemIds;
  final int chooseCount;

  const EquipmentGrant({
    this.itemId,
    this.quantity = 1,
    this.coins = const {},
    this.chooseFromItemIds = const [],
    this.chooseCount = 1,
  });

  bool get isChoice => chooseFromItemIds.isNotEmpty;

  Map<String, dynamic> toJson() => {
        if (itemId != null) 'itemId': itemId,
        if (quantity != 1) 'quantity': quantity,
        if (coins.isNotEmpty) 'coins': coins,
        if (chooseFromItemIds.isNotEmpty)
          'chooseFromItemIds': chooseFromItemIds,
        if (chooseCount != 1) 'chooseCount': chooseCount,
      };

  factory EquipmentGrant.fromJson(Map<String, dynamic> j) => EquipmentGrant(
        itemId: j['itemId'] as String?,
        quantity: j['quantity'] as int? ?? 1,
        coins: (j['coins'] as Map? ?? const {})
            .map((k, v) => MapEntry(k as String, v as int)),
        chooseFromItemIds: (j['chooseFromItemIds'] as List? ?? const [])
            .whereType<String>()
            .toList(),
        chooseCount: j['chooseCount'] as int? ?? 1,
      );
}

/// Prerrequisitos de una dote (p.ej. Forcejeador exige Fuerza 13, Iniciado
/// Mágico exige ser competente con conjuros). Todos los campos son opcionales
/// y se combinan con Y lógico; ausentes = sin restricción de ese tipo.
class FeatPrerequisite {
  /// Puntuación mínima requerida por característica. Se combinan con Y lógico:
  /// hay que cumplirlas todas.
  final Map<Ability, int> minAbilityScores;

  /// Puntuaciones mínimas de las que basta cumplir **una**. El PHB 2024 usa
  /// mucho esta forma ("Fuerza o Destreza 13 o más"), que [minAbilityScores]
  /// no puede expresar porque exige todas sus entradas.
  final Map<Ability, int> anyAbilityScores;

  /// Competencia requerida (id o categoría de arma/armadura/herramienta),
  /// o 'spellcasting' para exigir alguna competencia de lanzamiento.
  final String? requiredProficiency;

  /// Dotes de las que hay que tener **alguna**. Forge of the Artificer las usa
  /// para encadenar marcas: Marca Mayor de Tormenta exige Marca de Tormenta.
  final List<String> requiredFeatIds;

  /// Categoría de dote de la que hay que tener alguna. Cubre la forma
  /// "cualquier dote de Marca Dracónica", que no se puede escribir como lista
  /// sin repetir las trece.
  final String? requiredFeatCategory;

  /// Nombre de un rasgo de clase que debe haber obtenido el personaje.
  /// Permite expresar requisitos como "rasgo Estilo de combate" sin fingir
  /// que se trata de una competencia.
  final String? requiredClassFeature;

  /// Clase que hay que tener para poder elegir esta opción. Existe por los dos
  /// estilos de combate que en XPHB no son dotes abiertas sino una alternativa
  /// concreta de una clase: Guerrero Bendito es solo del Paladín y Guerrero
  /// Druídico solo del Explorador. Es singular a propósito: no hay ninguna
  /// opción 2024 elegible por dos clases y no por las demás.
  final String? requiredClassId;

  final int? minLevel;

  const FeatPrerequisite({
    this.minAbilityScores = const {},
    this.anyAbilityScores = const {},
    this.requiredProficiency,
    this.requiredFeatIds = const [],
    this.requiredFeatCategory,
    this.requiredClassFeature,
    this.requiredClassId,
    this.minLevel,
  });

  bool get isEmpty =>
      minAbilityScores.isEmpty &&
      anyAbilityScores.isEmpty &&
      requiredProficiency == null &&
      requiredFeatIds.isEmpty &&
      requiredFeatCategory == null &&
      requiredClassFeature == null &&
      requiredClassId == null &&
      minLevel == null;

  Map<String, dynamic> toJson() => {
        'minAbilityScores': _abilityMapToJson(minAbilityScores),
        'anyAbilityScores': _abilityMapToJson(anyAbilityScores),
        'requiredProficiency': requiredProficiency,
        'requiredFeatIds': requiredFeatIds,
        'requiredFeatCategory': requiredFeatCategory,
        'requiredClassFeature': requiredClassFeature,
        'requiredClassId': requiredClassId,
        'minLevel': minLevel,
      };

  factory FeatPrerequisite.fromJson(Map<String, dynamic> j) => FeatPrerequisite(
        minAbilityScores: _abilityMapFromJson(j['minAbilityScores']),
        anyAbilityScores: _abilityMapFromJson(j['anyAbilityScores']),
        requiredProficiency: j['requiredProficiency'] as String?,
        requiredFeatIds: (j['requiredFeatIds'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        requiredFeatCategory: j['requiredFeatCategory'] as String?,
        requiredClassFeature: j['requiredClassFeature'] as String?,
        requiredClassId: j['requiredClassId'] as String?,
        minLevel: j['minLevel'] as int?,
      );
}

Map<String, int> _abilityMapToJson(Map<Ability, int> m) =>
    {for (final e in m.entries) e.key.name: e.value};

Map<Ability, int> _abilityMapFromJson(dynamic j) => {
      for (final e in (j as Map? ?? const {}).entries)
        Ability.fromKey(e.key as String): e.value as int,
    };

/// Dote. `category`: 'origin' | 'general' | 'fighting-style' | 'dragonmark' |
/// 'epic-boon'.
///
/// Las dos últimas vienen de Forge of the Artificer. `dragonmark` se elige como
/// dote de origen (los trasfondos de casa la conceden a nivel 1) o en cualquier
/// elección libre posterior; `epic-boon` solo a nivel 19 o más.
class Feat {
  final String id;
  final String name;
  final ContentSource source;
  final String category;
  final String description;
  final bool repeatable;
  final String? exclusiveGroup;
  final List<Effect> effects;
  final FeatPrerequisite? prerequisite;

  /// Características entre las que el personaje elige la aptitud mágica de los
  /// conjuros de esta dote. Iniciado en la Magia y las Marcas Dracónicas dicen
  /// "Inteligencia, Sabiduría o Carisma (se elige al tomar la dote)".
  ///
  /// Vacío es el caso normal: la característica la fija el contenido en cada
  /// efecto. La elección vive en `Character.featSpellcastingAbilities`.
  final List<Ability> spellcastingAbilityOptions;

  const Feat({
    required this.id,
    required this.name,
    required this.source,
    this.category = 'general',
    this.description = '',
    this.repeatable = false,
    this.exclusiveGroup,
    this.effects = const [],
    this.prerequisite,
    this.spellcastingAbilityOptions = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        'category': category,
        'description': description,
        'repeatable': repeatable,
        if (exclusiveGroup != null) 'exclusiveGroup': exclusiveGroup,
        'effects': effects.map((e) => e.toJson()).toList(),
        'prerequisite': prerequisite?.toJson(),
        if (spellcastingAbilityOptions.isNotEmpty)
          'spellcastingAbilityOptions':
              spellcastingAbilityOptions.map((a) => a.name).toList(),
      };

  factory Feat.fromJson(Map<String, dynamic> j) => Feat(
        id: j['id'] as String,
        name: j['name'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        category: j['category'] as String? ?? 'general',
        description: j['description'] as String? ?? '',
        repeatable: j['repeatable'] as bool? ?? false,
        exclusiveGroup: j['exclusiveGroup'] as String?,
        effects: Effect.listFromJson(j['effects']),
        prerequisite: j['prerequisite'] == null
            ? null
            : FeatPrerequisite.fromJson(
                (j['prerequisite'] as Map).cast<String, dynamic>()),
        spellcastingAbilityOptions:
            (j['spellcastingAbilityOptions'] as List? ?? const [])
                .map((e) => Ability.fromKey(e as String))
                .toList(),
      );

  /// Las marcas dracónicas son mutuamente excluyentes por regla de Forge.
  String? get effectiveExclusiveGroup =>
      exclusiveGroup ?? (category == 'dragonmark' ? 'dragonmark' : null);
}

class Weapon {
  final String id;
  final String name;
  final ContentSource source;

  /// 'simple' | 'martial'.
  final String category;

  /// Dado de daño base, p.ej. "1d8".
  final String damageDice;
  final String damageType;

  /// Propiedades: finesse, versatile, two-handed, light, heavy, thrown,
  /// ranged, ammunition, reach, loading.
  final List<String> properties;

  /// Dado de daño a dos manos si es versátil, p.ej. "1d10".
  final String? versatileDice;

  /// Propiedad de Maestría 2024 (sap, graze, nick, cleave, ...).
  final String? mastery;

  /// La Lanza de caballería es el único caso 2024 en el que `two-handed` no es
  /// incondicional: solo exige dos manos si quien la empuña **no** está
  /// montado. Se modela como calificador de la propiedad y no borrándola, para
  /// que un arma sin el campo (todo el homebrew anterior) siga siendo estricta.
  final bool twoHandedUnlessMounted;

  /// Peso en libras. 0 = sin peso declarado (homebrew viejo).
  final double weight;

  /// Precio en piezas de cobre. Se guarda en cobre y no en oro decimal porque
  /// la tabla del capítulo 6 tiene precios de 5 pc y 1 pp: con `double` en oro
  /// la suma del inventario acumula error de redondeo.
  final int costCp;

  /// Alcance normal y largo en pies, la columna "Alcance" del capítulo 6. 0 en
  /// las armas cuerpo a cuerpo, que no traen esa columna: el alcance de un
  /// ataque melé sale de la propiedad `reach` y es el mismo para todas.
  ///
  /// Dos enteros y no la cadena "20/60" del manual porque más allá del normal
  /// la tirada tiene desventaja: es un número con el que hay que comparar, no
  /// solo un texto que mostrar.
  final int rangeNormal;
  final int rangeLong;

  /// Bonificador mágico del arma (+1, +2, +3), que suma al ataque y al daño.
  ///
  /// Vive en el arma y no como efecto porque un efecto no tiene forma de decir
  /// "solo esta arma": `ArmorClassBonusEffect` y compañía son planos. Un arma
  /// mágica es un arma más del catálogo, homebrew o no.
  final int magicBonus;

  /// Texto libre: la leyenda de un arma mágica u homebrew.
  final String description;

  const Weapon({
    required this.id,
    required this.name,
    required this.source,
    required this.category,
    required this.damageDice,
    required this.damageType,
    this.properties = const [],
    this.versatileDice,
    this.mastery,
    this.twoHandedUnlessMounted = false,
    this.weight = 0,
    this.costCp = 0,
    this.rangeNormal = 0,
    this.rangeLong = 0,
    this.magicBonus = 0,
    this.description = '',
  });

  bool get isRanged => properties.contains('ranged');

  /// "20/60 pies" para mostrar, o null si el arma no declara alcance.
  String? get rangeLabel => rangeNormal == 0
      ? null
      : '$rangeNormal/$rangeLong ${localized('pies', 'feet')}';
  bool get isFinesse => properties.contains('finesse');

  /// Propiedad Ligera: requisito del ataque de mano secundaria (2024).
  bool get isLight => properties.contains('light');

  /// Si el arma exige dos manos en este contexto. Única puerta de entrada a
  /// `two-handed`: compilador, validación y ficha preguntan acá para no
  /// resolver la excepción de la lanza cada uno por su cuenta.
  bool requiresTwoHands({bool mounted = false}) =>
      properties.contains('two-handed') && !(mounted && twoHandedUnlessMounted);

  /// Claves de competencia que habilitan esta arma: su id, su categoría y la
  /// media categoría por alcance.
  ///
  /// La media categoría existe porque hay rasgos que no conceden la categoría
  /// entera: el Artillero recibe las armas marciales **a distancia**. Vive en
  /// el arma y no en cada consumidor para que el compilador y el wizard de
  /// creación decidan lo mismo.
  Set<String> get proficiencyKeys => {
        id,
        category,
        '$category-${isRanged ? 'ranged' : 'melee'}',
        for (final property in const ['light', 'finesse'])
          if (properties.contains(property)) '$category-$property',
      };

  /// Si [proficiencies] —las de una ficha compilada o las de una clase—
  /// alcanzan para ser competente con esta arma.
  bool isProficientWith(Iterable<String> proficiencies) =>
      proficiencies.any(proficiencyKeys.contains);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        'category': category,
        'damageDice': damageDice,
        'damageType': damageType,
        'properties': properties,
        'versatileDice': versatileDice,
        'mastery': mastery,
        if (twoHandedUnlessMounted) 'twoHandedUnlessMounted': true,
        'weight': weight,
        'costCp': costCp,
        if (rangeNormal != 0) 'rangeNormal': rangeNormal,
        if (rangeLong != 0) 'rangeLong': rangeLong,
        if (magicBonus != 0) 'magicBonus': magicBonus,
        'description': description,
      };

  factory Weapon.fromJson(Map<String, dynamic> j) => Weapon(
        id: j['id'] as String,
        name: j['name'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        category: j['category'] as String,
        damageDice: j['damageDice'] as String,
        damageType: j['damageType'] as String,
        properties: (j['properties'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
        versatileDice: j['versatileDice'] as String?,
        mastery: j['mastery'] as String?,
        twoHandedUnlessMounted: j['twoHandedUnlessMounted'] as bool? ?? false,
        weight: (j['weight'] as num? ?? 0).toDouble(),
        costCp: j['costCp'] as int? ?? 0,
        rangeNormal: j['rangeNormal'] as int? ?? 0,
        rangeLong: j['rangeLong'] as int? ?? 0,
        magicBonus: j['magicBonus'] as int? ?? 0,
        description: j['description'] as String? ?? '',
      );
}

/// Qué parte de la economía del turno consume lanzar un conjuro. Se deriva de
/// `Spell.castingTime`, que es texto libre del contenido.
///
/// En mesa lo que se decide con esto es "¿puedo lanzarlo *además* de lo que ya
/// hice este turno?": acción, adicional y reacción compiten entre sí, y todo lo
/// que tarda minutos u horas ([longer]) no compite con nada porque no entra en
/// un turno.
enum SpellActionType { action, bonusAction, reaction, longer }

/// Conjuro. Es contenido como cualquier otro: oficial y homebrew comparten
/// este modelo. `level` 0 = truco (cantrip). `classes` lista los ids de clase
/// cuya lista lo incluye (p.ej. ['wizard', 'sorcerer']).
class Spell {
  final String id;
  final String name;
  final ContentSource source;
  final int level;
  final String school;
  final String castingTime;
  final String range;

  /// Pies a los que el conjuro te mueve o te teletransporta, cuando el alcance
  /// es Personal y el texto 2024 da una sola distancia. Null si no hay un
  /// desplazamiento fijo: Puerta Dimensional ya lo dice el alcance, y
  /// Teletransporte no tiene una distancia única.
  final int? moveFeet;
  final String components;
  final String duration;
  final bool concentration;
  final bool ritual;
  final String description;

  /// Solo el texto de la mejora con un espacio superior (o por nivel de
  /// personaje, en un truco), sin el rótulo: lo pone la interfaz según el
  /// nivel. Vacío si el conjuro no mejora.
  final String higherLevel;
  final List<String> classes;

  const Spell({
    required this.id,
    required this.name,
    required this.source,
    required this.level,
    this.school = '',
    this.castingTime = 'Acción',
    this.range = '',
    this.moveFeet,
    this.components = '',
    this.duration = '',
    this.concentration = false,
    this.ritual = false,
    this.description = '',
    this.higherLevel = '',
    this.classes = const [],
  });

  bool get isCantrip => level == 0;

  /// El orden importa: "Acción Adicional" también empieza con "Acción", así que
  /// la adicional tiene que descartarse antes que la principal.
  SpellActionType get actionType {
    final t = castingTime.toLowerCase();
    if (t.startsWith('acción adicional')) return SpellActionType.bonusAction;
    if (t.startsWith('reacción')) return SpellActionType.reaction;
    if (t.startsWith('acción')) return SpellActionType.action;
    return SpellActionType.longer;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        'level': level,
        'school': school,
        'castingTime': castingTime,
        'range': range,
        if (moveFeet != null) 'moveFeet': moveFeet,
        'components': components,
        'duration': duration,
        'concentration': concentration,
        'ritual': ritual,
        'description': description,
        if (higherLevel.isNotEmpty) 'higherLevel': higherLevel,
        'classes': classes,
      };

  factory Spell.fromJson(Map<String, dynamic> j) => Spell(
        id: j['id'] as String,
        name: j['name'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        level: j['level'] as int,
        school: j['school'] as String? ?? '',
        castingTime: j['castingTime'] as String? ?? 'Acción',
        range: j['range'] as String? ?? '',
        moveFeet: j['moveFeet'] as int?,
        components: j['components'] as String? ?? '',
        duration: j['duration'] as String? ?? '',
        concentration: j['concentration'] as bool? ?? false,
        ritual: j['ritual'] as bool? ?? false,
        description: j['description'] as String? ?? '',
        higherLevel: j['higherLevel'] as String? ?? '',
        classes: (j['classes'] as List? ?? const [])
            .map((e) => e as String)
            .toList(),
      );
}

class Armor {
  final String id;
  final String name;
  final ContentSource source;

  /// 'light' | 'medium' | 'heavy' | 'shield'.
  final String category;
  final int baseAc;
  final bool addDexMod;
  final int? maxDexBonus;
  final int? strengthRequirement;
  final bool stealthDisadvantage;

  /// Peso en libras. 0 = sin peso declarado (homebrew viejo).
  final double weight;

  /// Precio en piezas de cobre. Ver [Weapon.costCp].
  final int costCp;

  /// Texto libre: la leyenda de una armadura mágica u homebrew.
  final String description;

  const Armor({
    required this.id,
    required this.name,
    required this.source,
    required this.category,
    required this.baseAc,
    this.addDexMod = false,
    this.maxDexBonus,
    this.strengthRequirement,
    this.stealthDisadvantage = false,
    this.weight = 0,
    this.costCp = 0,
    this.description = '',
  });

  bool get isShield => category == 'shield';

  /// La CA de quien la lleva con [dexMod] de Destreza, sin escudo ni bonos.
  ///
  /// Vive en el modelo y no adentro del compilador porque también la lee el
  /// formulario homebrew, que muestra cómo va a quedar la CA mientras se arma
  /// la armadura: una copia de la cuenta en la pantalla se separaría de esta.
  int armorClassFor(int dexMod) {
    if (!addDexMod) return baseAc;
    final cap = maxDexBonus;
    return baseAc + (cap == null || dexMod < cap ? dexMod : cap);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        'category': category,
        'baseAc': baseAc,
        'addDexMod': addDexMod,
        'maxDexBonus': maxDexBonus,
        'strengthRequirement': strengthRequirement,
        'stealthDisadvantage': stealthDisadvantage,
        'weight': weight,
        'costCp': costCp,
        'description': description,
      };

  factory Armor.fromJson(Map<String, dynamic> j) => Armor(
        id: j['id'] as String,
        name: j['name'] as String,
        source: ContentSource.fromJson(j['source'] as String?),
        category: j['category'] as String,
        baseAc: j['baseAc'] as int,
        addDexMod: j['addDexMod'] as bool? ?? false,
        maxDexBonus: j['maxDexBonus'] as int?,
        strengthRequirement: j['strengthRequirement'] as int?,
        stealthDisadvantage: j['stealthDisadvantage'] as bool? ?? false,
        weight: (j['weight'] as num? ?? 0).toDouble(),
        costCp: j['costCp'] as int? ?? 0,
        description: j['description'] as String? ?? '',
      );
}

/// Objeto de inventario que no es arma ni armadura: equipo de aventurero,
/// herramientas, munición, canalizadores, paquetes, contenedores y objetos
/// mágicos.
///
/// Es un solo tipo con campos opcionales y no una jerarquía (`Gear`, `Tool`,
/// `Container`) porque nada en el motor ramifica por "es una herramienta": la
/// [category] es un dato de presentación. Un tipo por familia multiplicaría los
/// cinco puntos de carga del catálogo, el formulario homebrew y los tests sin
/// comprar ninguna regla.
class Item {
  final String id;
  final String name;
  final ContentSource source;

  /// 'gear' | 'tool' | 'ammunition' | 'focus' | 'pack' | 'container' |
  /// 'mount' | 'magic'.
  final String category;

  /// Peso en libras de un paquete de [bundleSize] unidades.
  final double weight;

  /// Precio en piezas de cobre. Ver [Weapon.costCp].
  final int costCp;

  /// Cantidad incluida en una compra. Es mayor que 1 para munición: el peso y
  /// el precio de "Flechas" corresponden al paquete de 20 de la tabla.
  final int bundleSize;

  /// Texto libre. En el catálogo oficial es la descripción del manual; en un
  /// objeto del jugador es donde viven las cartas, las notas y los libros.
  final String description;

  /// null = objeto mundano. 'common' | 'uncommon' | 'rare' | 'very-rare' |
  /// 'legendary' | 'artifact'.
  final String? rarity;

  /// Cargas del objeto lleno, o null si no funciona con cargas (todo el
  /// catálogo mundano y la mayoría del mágico). **0 significa que el máximo lo
  /// fija la mesa**: la Ladrona de nueve vidas trae "1d8 + 1 cargas", que se
  /// tiran cuando el objeto aparece y no salen del catálogo.
  final int? maxCharges;

  /// Cuánto recupera al amanecer: una fórmula ("1d6 + 4"), la palabra "todas",
  /// o null si no recupera nada por sí solo —el Talismán del bien puro se
  /// deshace con la última carga, y la Estatuilla vuelve a cargarse recién a
  /// los 7 días, que no es un amanecer cualquiera—.
  final String? rechargeAmount;

  final bool requiresAttunement;

  /// Bonificador estable aplicado al arma, armadura o escudo base.
  final int magicBonus;

  /// `weapon`, `armor` o `shield` cuando el objeto es una plantilla mágica.
  final String? baseItemKind;

  /// Bases concretas admitidas. Vacío significa cualquier base del tipo.
  final List<String> eligibleBaseItemIds;

  /// Propiedad que la base tiene que tener (`ammunition`, `thrown`). Va por
  /// propiedad y no por lista de ids cuando la regla habla de un tipo de arma:
  /// una lista cerrada deja afuera a toda arma homebrew que la cumpla.
  final String? eligibleBaseProperty;

  /// Efectos que el objeto aporta a la ficha mientras está equipado (y
  /// sintonizado, si lo exige). Vacío = objeto sin mecánica, que es el caso de
  /// todo el catálogo mundano.
  final List<Effect> effects;

  /// Qué clase de objeto mágico es, para los planos del Artífice:
  /// `wondrous`, `potion`, `scroll` o null (arma, armadura, anillo…).
  final String? magicItemType;

  /// Maldito: el Artífice no lo replica.
  final bool cursed;

  /// El manual le da varias rarezas según la variante; [rarity] es solo la de
  /// presentación, así que no cuenta como una rareza concreta.
  final bool variableRarity;

  /// Lo que trae un paquete (id → cantidad). Vacío si no es paquete. Al
  /// recibirlo, el motor lo abre en estos objetos (`InventoryOps.openPack`).
  final Map<String, int> contents;

  /// Cuánto entra en el contenedor, o null si el manual no lo dice en libras
  /// ni en piezas (un barril, un cofre: solo volumen).
  final ItemCapacity? capacity;

  /// Lo que lleva adentro no suma a la carga (Bolsa de contención, Morral
  /// práctico, Agujero portátil). El contenedor sí pesa lo suyo.
  final bool contentsWeightless;

  const Item({
    required this.id,
    required this.name,
    required this.source,
    required this.category,
    this.weight = 0,
    this.costCp = 0,
    this.bundleSize = 1,
    this.description = '',
    this.rarity,
    this.maxCharges,
    this.rechargeAmount,
    this.requiresAttunement = false,
    this.magicBonus = 0,
    this.baseItemKind,
    this.eligibleBaseItemIds = const [],
    this.eligibleBaseProperty,
    this.effects = const [],
    this.magicItemType,
    this.cursed = false,
    this.variableRarity = false,
    this.contents = const {},
    this.capacity,
    this.contentsWeightless = false,
  });

  bool get isMagic => rarity != null;

  /// Si se le pueden guardar objetos adentro. La categoría sola no alcanza:
  /// la Bolsa de contención es un objeto mágico.
  bool get isContainer =>
      category == 'container' || capacity != null || contentsWeightless;

  bool get isPack => contents.isNotEmpty;

  /// Lo que [magicItemType], [cursed] y [variableRarity] dicen, leído de una
  /// descripción **en castellano** del manual («Objeto maravilloso, común»,
  /// «… rareza variable», «maldición»).
  ///
  /// El catálogo oficial guarda los tres datos (los escribe
  /// `tool/apply_magic_item_kinds.dart`) porque su descripción se traduce por
  /// superposición y deducirlos del inglés cambiaría qué puede replicar el
  /// Artífice. Esto queda para un objeto que no los trae —el homebrew—, que
  /// se lee como siempre.
  static ({String? type, bool cursed, bool variableRarity}) magicTraitsFrom(
    String description,
  ) {
    final d = description.trimLeft().toLowerCase();
    return (
      type: d.startsWith('objeto maravilloso')
          ? 'wondrous'
          : d.startsWith('poción')
              ? 'potion'
              : d.startsWith('pergamino')
                  ? 'scroll'
                  : null,
      cursed: d.contains('maldici') || d.contains('maldito'),
      variableRarity: d.contains('rareza variable'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source.toJson(),
        'category': category,
        'weight': weight,
        'costCp': costCp,
        if (bundleSize != 1) 'bundleSize': bundleSize,
        if (description.isNotEmpty) 'description': description,
        if (rarity != null) 'rarity': rarity,
        if (maxCharges != null) 'maxCharges': maxCharges,
        if (rechargeAmount != null) 'rechargeAmount': rechargeAmount,
        if (requiresAttunement) 'requiresAttunement': true,
        if (magicBonus != 0) 'magicBonus': magicBonus,
        if (baseItemKind != null) 'baseItemKind': baseItemKind,
        if (eligibleBaseItemIds.isNotEmpty)
          'eligibleBaseItemIds': eligibleBaseItemIds,
        if (eligibleBaseProperty != null)
          'eligibleBaseProperty': eligibleBaseProperty,
        if (effects.isNotEmpty)
          'effects': [for (final e in effects) e.toJson()],
        if (magicItemType != null) 'magicItemType': magicItemType,
        if (cursed) 'cursed': true,
        if (variableRarity) 'variableRarity': true,
        if (contents.isNotEmpty) 'contents': contents,
        if (capacity != null) 'capacity': capacity!.toJson(),
        if (contentsWeightless) 'contentsWeightless': true,
      };

  factory Item.fromJson(Map<String, dynamic> j) {
    final description = j['description'] as String? ?? '';
    // Un objeto que no declara ninguno de los tres datos los toma de su
    // descripción; uno que declara alguno, los declara todos.
    final declared = j.containsKey('magicItemType') ||
        j.containsKey('cursed') ||
        j.containsKey('variableRarity');
    final derived = declared ? null : magicTraitsFrom(description);
    return Item(
      id: j['id'] as String,
      name: j['name'] as String,
      source: ContentSource.fromJson(j['source'] as String?),
      category: j['category'] as String,
      weight: (j['weight'] as num? ?? 0).toDouble(),
      costCp: j['costCp'] as int? ?? 0,
      bundleSize: (j['bundleSize'] as int? ?? 1).clamp(1, 1 << 30),
      description: description,
      rarity: j['rarity'] as String?,
      maxCharges: j['maxCharges'] as int?,
      rechargeAmount: j['rechargeAmount'] as String?,
      requiresAttunement: j['requiresAttunement'] as bool? ?? false,
      magicBonus: j['magicBonus'] as int? ?? 0,
      baseItemKind: j['baseItemKind'] as String?,
      eligibleBaseItemIds: (j['eligibleBaseItemIds'] as List? ?? const [])
          .whereType<String>()
          .toList(),
      eligibleBaseProperty: j['eligibleBaseProperty'] as String?,
      effects: Effect.listFromJson(j['effects']),
      magicItemType: derived?.type ?? j['magicItemType'] as String?,
      cursed: derived?.cursed ?? j['cursed'] as bool? ?? false,
      variableRarity:
          derived?.variableRarity ?? j['variableRarity'] as bool? ?? false,
      contents: {
        for (final e in (j['contents'] as Map? ?? const {}).entries)
          if (e.value is int && (e.value as int) > 0) e.key as String: e.value,
      },
      capacity: j['capacity'] is Map
          ? ItemCapacity.fromJson((j['capacity'] as Map).cast())
          : null,
      contentsWeightless: j['contentsWeightless'] as bool? ?? false,
    );
  }
}

/// Cuánto entra en un contenedor: libras (una mochila, 30 lb) o piezas de
/// ciertos objetos (una aljaba, 20 flechas). Pasarse no bloquea: avisa.
class ItemCapacity {
  /// Libras, o null si la capacidad va en [units].
  final double? pounds;

  /// Piezas, o null si va en [pounds].
  final int? units;

  /// Con [units]: qué objetos entran y cuántas piezas ocupa cada uno (el
  /// estuche de mapas: un papel ocupa 1, un pergamino 2). Lo que no está acá
  /// no entra.
  final Map<String, int> fits;

  const ItemCapacity.pounds(double this.pounds)
      : units = null,
        fits = const {};

  const ItemCapacity.units(int this.units, this.fits) : pounds = null;

  Map<String, dynamic> toJson() => {
        if (pounds != null) 'pounds': pounds,
        if (units != null) 'units': units,
        if (fits.isNotEmpty) 'fits': fits,
      };

  factory ItemCapacity.fromJson(Map<String, dynamic> j) => j['units'] is int
      ? ItemCapacity.units(j['units'] as int, {
          for (final e in (j['fits'] as Map? ?? const {}).entries)
            e.key as String: e.value as int,
        })
      : ItemCapacity.pounds((j['pounds'] as num? ?? 0).toDouble());
}

/// Denominaciones de moneda, de menor a mayor. Las claves son las que viajan
/// en `Character.coins`; las etiquetas, las abreviaturas del SRD en español.
const coinDenominations = <String>['cp', 'sp', 'ep', 'gp', 'pp'];
const coinValueCp = <String, int>{
  'cp': 1,
  'sp': 10,
  'ep': 50,
  'gp': 100,
  'pp': 1000,
};
const coinLabels = <String, String>{
  'cp': 'pc',
  'sp': 'pp',
  'ep': 'pe',
  'gp': 'po',
  'pp': 'ppt',
};

/// Las abreviaturas del SRD en inglés. Ojo: ahí «pp» es platino, no plata.
const coinLabelsEn = <String, String>{
  'cp': 'cp',
  'sp': 'sp',
  'ep': 'ep',
  'gp': 'gp',
  'pp': 'pp',
};

/// Cincuenta monedas pesan una libra, sin importar el metal (capítulo 6).
const coinsPerPound = 50;

/// Espacios de sintonización de la regla general (capítulo 6,
/// "Sintonización"). El tope de cada personaje es `ComputedSheet
/// .attunementSlots`, que un rasgo puede subir (Artífice, Ladrón).
const baseAttunementSlots = 3;

/// `Attack.baseWeaponId` del golpe sin armas, que todo personaje tiene.
///
/// No vive en el catálogo de armas porque no es un arma: si estuviera ahí se
/// podría comprar, equipar y elegir para la maestría. El compilador lo arma con
/// [unarmedStrike].
const unarmedStrikeId = 'unarmed-strike';

/// El golpe sin armas 2024: 1 + mod. de Fuerza contundente. El «1» es un dado
/// sin caras a propósito: así una regla con `damageDie` (Artes Marciales) lo
/// reemplaza por la misma comparación que usa con cualquier arma.
Weapon get unarmedStrike => Weapon(
      id: unarmedStrikeId,
      name: localized('Golpe sin armas', 'Unarmed Strike'),
      source: ContentSource.srd2024,
      category: 'simple',
      damageDice: '1',
      damageType: 'bludgeoning',
    );

/// Peso legible en libras, conservando centésimas (las monedas pesan de a
/// 1/50 lb y el dardo pesa 1/4 lb) pero sin ceros finales.
String formatPounds(double value) =>
    value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// Formatea un precio guardado en cobre con la denominación más grande que lo
/// exprese sin fracción: 1500 → "15 po", 5 → "5 pc".
///
/// Solo cobre, plata y oro. El manual cotiza en esas tres y nada más: con
/// electro, "50 pc" saldría como "1 pe", y con platino el catalejo de 1000 po
/// saldría como "100 ppt". Las cinco denominaciones existen igual en la bolsa
/// del personaje, que es otra cosa que un precio de tabla.
///
/// Vive en el motor y no en la app para que la ficha, el catálogo homebrew y
/// los tests no formateen cada uno a su manera. Las abreviaturas sí las pone
/// la app ([labels]): en inglés «pp» es platino y no plata, así que un precio
/// con las de acá leído en inglés no queda sin traducir, queda mal.
String formatCost(int cp, {Map<String, String> labels = coinLabels}) {
  if (cp == 0) return '—';
  for (final key in const ['gp', 'sp']) {
    final value = coinValueCp[key]!;
    if (cp >= value && cp % value == 0) {
      return '${cp ~/ value} ${labels[key]}';
    }
  }
  return '$cp ${labels['cp']}';
}

/// Nombre de cada rareza (`Item.rarity`), de la más común a la más rara: el
/// orden de las claves es el que usan los filtros.
Map<String, String> get itemRarityLabels => localized(
      const {
        'common': 'Común',
        'uncommon': 'Infrecuente',
        'rare': 'Raro',
        'very-rare': 'Muy raro',
        'legendary': 'Legendario',
        'artifact': 'Artefacto',
      },
      const {
        'common': 'Common',
        'uncommon': 'Uncommon',
        'rare': 'Rare',
        'very-rare': 'Very Rare',
        'legendary': 'Legendary',
        'artifact': 'Artifact',
      },
    );

/// Nombre de cada categoría de dote (`Feat.category`). Incluye las que no se
/// eligen como dote —invocaciones, terrenos del druida—: el catálogo las guarda
/// como dotes y el Códice las muestra igual.
Map<String, String> get featCategoryLabels => localized(
      const {
        'origin': 'De origen',
        'general': 'General',
        'fighting-style': 'Estilo de combate',
        'epic-boon': 'Don épico',
        'dragonmark': 'Marca dracónica',
        'warlock-invocation': 'Invocación sobrenatural',
        'druid-land': 'Terreno del Círculo de la Tierra',
        'metamagic': 'Metamagia',
        'maneuver': 'Maniobra',
      },
      const {
        'origin': 'Origin',
        'general': 'General',
        'fighting-style': 'Fighting Style',
        'epic-boon': 'Epic Boon',
        'dragonmark': 'Dragonmark',
        'warlock-invocation': 'Eldritch Invocation',
        'druid-land': 'Circle of the Land terrain',
        'metamagic': 'Metamagic',
        'maneuver': 'Maneuver',
      },
    );

/// Nombre de cada familia de objeto común (`Item.category`).
Map<String, String> get itemCategoryLabels => localized(
      const {
        'gear': 'Equipo',
        'tool': 'Herramienta',
        'ammunition': 'Munición',
        'focus': 'Canalizador',
        'pack': 'Paquete',
        'container': 'Contenedor',
        'mount': 'Montura o vehículo',
      },
      const {
        'gear': 'Gear',
        'tool': 'Tool',
        'ammunition': 'Ammunition',
        'focus': 'Focus',
        'pack': 'Pack',
        'container': 'Container',
        'mount': 'Mount or vehicle',
      },
    );

/// Una fila de la tabla de baratijas: lo que sale con [roll] en un d100 (el
/// «00» del manual es 100). El texto va en [name] porque así lo busca la
/// superposición de idioma (`content_translation.dart`).
class Trinket {
  final String id;
  final String name;
  final int roll;
  final ContentSource source;

  const Trinket({
    required this.id,
    required this.name,
    required this.roll,
    this.source = ContentSource.srd2024,
  });

  factory Trinket.fromJson(Map<String, dynamic> j) => Trinket(
        id: j['id'] as String,
        name: j['name'] as String,
        roll: (j['roll'] as num).toInt(),
        source: ContentSource.fromJson(j['source'] as String?),
      );
}

/// Un rango del Renombre con las casas dragonmarcadas (Favorecido, Reconocido…).
/// Es contenido y no una constante: los umbrales, el estipendio y los textos
/// salen del catálogo, nunca del cliente. Las filas vienen en orden de
/// [minScore] creciente (lo exige `content_integrity_test`).
class RenownRank {
  final String id;
  final String name;
  final int minScore;

  /// Estilo de vida que sostiene el estipendio, ya con su idioma.
  final String lifestyle;
  final int gpPerDay;

  /// Lo que el rango da a **toda** casa; lo propio de cada una está en
  /// [DragonmarkedHouse.perks].
  final List<String> benefits;
  final ContentSource source;

  const RenownRank({
    required this.id,
    required this.name,
    required this.minScore,
    required this.lifestyle,
    required this.gpPerDay,
    this.benefits = const [],
    this.source = ContentSource.foa2025,
  });

  factory RenownRank.fromJson(Map<String, dynamic> j) => RenownRank(
        id: j['id'] as String,
        name: j['name'] as String,
        minScore: (j['minScore'] as num).toInt(),
        lifestyle: j['lifestyle'] as String,
        gpPerDay: (j['gpPerDay'] as num).toInt(),
        benefits: [for (final b in j['benefits'] as List? ?? const []) '$b'],
        source: ContentSource.fromJson(j['source'] as String?),
      );
}

/// Una de las trece casas dragonmarcadas de Eberron. Une cada casa con el
/// trasfondo de su heredero y con sus dotes de marca: es lo que permite saber,
/// sin que nadie lo anote, de qué casa habla un trasfondo o una dote.
class DragonmarkedHouse {
  final String id;

  /// Sin «Casa»: la interfaz compone «Casa Cannith» / «House Cannith».
  final String name;
  final String heirBackgroundId;
  final String markFeatId;
  final String greaterMarkFeatId;

  /// Lo propio de la casa por rango (`favored`, `recognized`), en minúscula
  /// porque se muestra tras «Cannith:».
  final Map<String, String> perks;
  final ContentSource source;

  const DragonmarkedHouse({
    required this.id,
    required this.name,
    required this.heirBackgroundId,
    required this.markFeatId,
    required this.greaterMarkFeatId,
    this.perks = const {},
    this.source = ContentSource.foa2025,
  });

  factory DragonmarkedHouse.fromJson(Map<String, dynamic> j) =>
      DragonmarkedHouse(
        id: j['id'] as String,
        name: j['name'] as String,
        heirBackgroundId: j['heirBackgroundId'] as String,
        markFeatId: j['markFeatId'] as String,
        greaterMarkFeatId: j['greaterMarkFeatId'] as String,
        perks: {
          for (final e in (j['perks'] as Map? ?? const {}).entries)
            '${e.key}': '${e.value}',
        },
        source: ContentSource.fromJson(j['source'] as String?),
      );
}

/// Una entrada de la caja de herramientas del DM (trampas, enfermedades,
/// maldiciones, entorno, miedo, venenos, fabricación y objetos conscientes) o
/// de los servicios (nivel de vida, alojamiento, asalariados y conjuros
/// pagados). Es texto de consulta: el motor no aplica nada de esto.
class DmToolboxEntry {
  /// Los tipos de entrada, en el orden en que se listan.
  static const kinds = [
    'trap',
    'disease',
    'curse',
    'environment',
    'fear',
    'poison',
    'crafting',
    'sentient',
  ];

  /// Los de `services.json`, que reusa este modelo.
  static const serviceKinds = [
    'lifestyle',
    'lodging',
    'hirelings',
    'spellcasting',
  ];

  final String id;
  final String kind;
  final String name;
  final String? subtitle;
  final String description;

  /// Los subtítulos de una entrada de reglas.
  final List<({String title, String text})> sections;
  final ContentSource source;

  const DmToolboxEntry({
    required this.id,
    required this.kind,
    required this.name,
    this.subtitle,
    required this.description,
    this.sections = const [],
    this.source = ContentSource.srd2024,
  });

  factory DmToolboxEntry.fromJson(Map<String, dynamic> j) => DmToolboxEntry(
        id: j['id'] as String,
        kind: j['kind'] as String,
        name: j['name'] as String,
        subtitle: j['subtitle'] as String?,
        description: j['description'] as String,
        sections: [
          for (final s in (j['sections'] as List? ?? const []).cast<Map>())
            (title: s['title'] as String, text: s['text'] as String),
        ],
        source: ContentSource.fromJson(j['source'] as String?),
      );
}
