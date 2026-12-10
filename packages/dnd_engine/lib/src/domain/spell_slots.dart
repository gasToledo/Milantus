/// Tipo de progresión de espacios de conjuro de una clase.
enum CasterProgression {
  /// No lanza (o solo trucos sin espacios).
  none,

  /// Lanzador completo: Mago, Clérigo, Druida, Bardo, Hechicero.
  full,

  /// Semi-lanzador: Paladín, Explorador.
  half,

  /// Un tercio: subclases (Caballero Arcano, Embaucador Arcano).
  third,

  /// Magia de Pacto: Brujo (espacios pocos pero siempre del nivel más alto).
  pact;

  static CasterProgression fromJson(String? v) => switch (v) {
        'full' => CasterProgression.full,
        'half' => CasterProgression.half,
        'third' => CasterProgression.third,
        'pact' => CasterProgression.pact,
        _ => CasterProgression.none,
      };

  String toJson() => name;
}

/// Cómo obtiene sus conjuros la clase.
/// Cómo se puede lanzar un conjuro concedido por un rasgo (linaje, dote…),
/// aparte de la magia de clase.
/// Id del recurso que lleva la cuenta de los lanzamientos gratis de un conjuro
/// concedido por un rasgo.
///
/// Vive acá porque lo arman el compilador y lo lee la ficha: con la cadena
/// escrita a mano en los dos lados, renombrarla en uno la rompía en el otro sin
/// que nada avisara.
String innateSpellResourceId(String spellId) => 'innate-$spellId';

enum InnateSpellUse {
  /// A voluntad, sin límite. Es el caso de los trucos.
  atWill,

  /// Gratis una vez por descanso largo; además se puede lanzar gastando un
  /// espacio de conjuro, si el personaje tiene.
  oncePerLongRest,

  /// Gratis una vez por descanso **corto o largo**; además se puede lanzar
  /// gastando un espacio de conjuro. Es el caso de los Conjuros
  /// Característicos del Mago.
  oncePerShortRest,

  /// Gratis una cantidad de veces igual al bono de competencia por descanso
  /// largo; además se puede lanzar gastando un espacio de conjuro.
  proficiencyBonusPerLongRest,

  /// Gratis una cantidad de veces igual al modificador de la característica
  /// del conjuro (mínimo una) por descanso largo; además se puede lanzar
  /// gastando un espacio. Es Pasos del Feérico, que usaba el bono de
  /// competencia a falta de este valor y le daba 2 usos a un Brujo con +3.
  abilityModifierPerLongRest,

  /// Solo como ritual: sin usos gratis y sin gastar espacio (Hablante de la
  /// Naturaleza).
  ritualOnly;

  String toJson() => switch (this) {
        InnateSpellUse.atWill => 'atWill',
        InnateSpellUse.oncePerLongRest => 'oncePerLongRest',
        InnateSpellUse.oncePerShortRest => 'oncePerShortRest',
        InnateSpellUse.proficiencyBonusPerLongRest =>
          'proficiencyBonusPerLongRest',
        InnateSpellUse.abilityModifierPerLongRest =>
          'abilityModifierPerLongRest',
        InnateSpellUse.ritualOnly => 'ritualOnly',
      };

  static InnateSpellUse fromJson(String? v) => switch (v) {
        'oncePerLongRest' => InnateSpellUse.oncePerLongRest,
        'oncePerShortRest' => InnateSpellUse.oncePerShortRest,
        'proficiencyBonusPerLongRest' =>
          InnateSpellUse.proficiencyBonusPerLongRest,
        'abilityModifierPerLongRest' =>
          InnateSpellUse.abilityModifierPerLongRest,
        'ritualOnly' => InnateSpellUse.ritualOnly,
        _ => InnateSpellUse.atWill,
      };
}

enum SpellPreparation {
  /// Prepara conjuros de toda la lista de clase (Clérigo, Druida, Mago…).
  /// Cuándo se cambian lo dice [PreparedSwap], porque depende de la clase.
  prepared,

  /// Conoce un número fijo de conjuros (Hechicero, Bardo, Brujo 2024…).
  known;

  static SpellPreparation fromJson(String? v) =>
      v == 'known' ? SpellPreparation.known : SpellPreparation.prepared;

  String toJson() => name;
}

/// Cuándo se cambian los conjuros preparados. Cada clase lo dice distinto
/// (SRD 5.2.1, «Cambiar los conjuros preparados»), así que es un dato de la
/// clase y la UI no lo deduce.
enum PreparedSwap {
  /// Tras un descanso largo, los que quieras (Clérigo, Druida, Mago, Artífice).
  longRestAll,

  /// Tras un descanso largo, uno (Explorador, Paladín).
  longRestOne,

  /// Al subir un nivel de la clase, uno (Bardo, Brujo, Hechicero).
  levelUpOne;

  /// Desconocido o ausente es [longRestAll]: la regla general.
  static PreparedSwap fromJson(String? v) => PreparedSwap.values
      .firstWhere((e) => e.name == v, orElse: () => PreparedSwap.longRestAll);

  String toJson() => name;
}

/// Tabla del lanzador completo: nivel de personaje → espacios por nivel de
/// conjuro (índices 0..8 = niveles 1..9).
const List<List<int>> _fullTable = [
  [0, 0, 0, 0, 0, 0, 0, 0, 0], // (relleno para índice 0)
  [2, 0, 0, 0, 0, 0, 0, 0, 0],
  [3, 0, 0, 0, 0, 0, 0, 0, 0],
  [4, 2, 0, 0, 0, 0, 0, 0, 0],
  [4, 3, 0, 0, 0, 0, 0, 0, 0],
  [4, 3, 2, 0, 0, 0, 0, 0, 0],
  [4, 3, 3, 0, 0, 0, 0, 0, 0],
  [4, 3, 3, 1, 0, 0, 0, 0, 0],
  [4, 3, 3, 2, 0, 0, 0, 0, 0],
  [4, 3, 3, 3, 1, 0, 0, 0, 0],
  [4, 3, 3, 3, 2, 0, 0, 0, 0],
  [4, 3, 3, 3, 2, 1, 0, 0, 0],
  [4, 3, 3, 3, 2, 1, 0, 0, 0],
  [4, 3, 3, 3, 2, 1, 1, 0, 0],
  [4, 3, 3, 3, 2, 1, 1, 0, 0],
  [4, 3, 3, 3, 2, 1, 1, 1, 0],
  [4, 3, 3, 3, 2, 1, 1, 1, 0],
  [4, 3, 3, 3, 2, 1, 1, 1, 1],
  [4, 3, 3, 3, 3, 1, 1, 1, 1],
  [4, 3, 3, 3, 3, 2, 1, 1, 1],
  [4, 3, 3, 3, 3, 2, 2, 1, 1],
];

/// Tabla del semi-lanzador (Paladín/Explorador): niveles de conjuro 1..5.
/// Reglas 2024: obtienen lanzamiento y espacios ya a nivel 1.
const List<List<int>> _halfTable = [
  [0, 0, 0, 0, 0], // 0
  [2, 0, 0, 0, 0],
  [2, 0, 0, 0, 0],
  [3, 0, 0, 0, 0],
  [3, 0, 0, 0, 0],
  [4, 2, 0, 0, 0],
  [4, 2, 0, 0, 0],
  [4, 3, 0, 0, 0],
  [4, 3, 0, 0, 0],
  [4, 3, 2, 0, 0],
  [4, 3, 2, 0, 0],
  [4, 3, 3, 0, 0],
  [4, 3, 3, 0, 0],
  [4, 3, 3, 1, 0],
  [4, 3, 3, 1, 0],
  [4, 3, 3, 2, 0],
  [4, 3, 3, 2, 0],
  [4, 3, 3, 3, 1],
  [4, 3, 3, 3, 1],
  [4, 3, 3, 3, 2],
  [4, 3, 3, 3, 2],
];

/// Tabla de un tercio (subclases): niveles de conjuro 1..4.
const List<List<int>> _thirdTable = [
  [0, 0, 0, 0], // 0
  [0, 0, 0, 0], // 1
  [0, 0, 0, 0], // 2 (obtiene lanzamiento a nivel 3)
  [2, 0, 0, 0],
  [3, 0, 0, 0],
  [3, 0, 0, 0],
  [3, 0, 0, 0],
  [4, 2, 0, 0],
  [4, 2, 0, 0],
  [4, 2, 0, 0],
  [4, 3, 0, 0],
  [4, 3, 0, 0],
  [4, 3, 0, 0],
  [4, 3, 2, 0],
  [4, 3, 2, 0],
  [4, 3, 2, 0],
  [4, 3, 3, 0],
  [4, 3, 3, 0],
  [4, 3, 3, 0],
  [4, 3, 3, 1],
  [4, 3, 3, 1],
];

/// Magia de Pacto (Brujo): nivel de personaje → (cantidad, nivel de espacio).
const List<(int count, int slotLevel)> _pactTable = [
  (0, 0), // 0
  (1, 1),
  (2, 1),
  (2, 2),
  (2, 2),
  (2, 3),
  (2, 3),
  (2, 4),
  (2, 4),
  (2, 5),
  (2, 5),
  (3, 5),
  (3, 5),
  (3, 5),
  (3, 5),
  (3, 5),
  (3, 5),
  (4, 5),
  (4, 5),
  (4, 5),
  (4, 5),
];

// --- Conjuros preparados (tablas fijas del PHB 2024) ---
//
// A diferencia de 2014, la cantidad de conjuros preparados NO depende del
// modificador de característica: es una columna fija por clase que escala con el
// nivel de esa clase (el compilador pasa el nivel de clase, no el total).
// Índice = nivel (1..20); el 0 es relleno.

/// Clérigo, Druida y Bardo. Del 1 al 13 coinciden con el Mago; del 14 al 20
/// el PHB 2024 los deja un escalón (o más) por debajo.
const List<int> _preparedFull = [
  0,
  4,
  5,
  6,
  7,
  9,
  10,
  11,
  12,
  14,
  15,
  16,
  16,
  17,
  17,
  18,
  18,
  19,
  20,
  21,
  22,
];

/// Mago: la única lista completa que sigue subiendo 18, 19, 21… a partir
/// del nivel 14. El resto de los completos usa [_preparedFull].
const List<int> _preparedWizard = [
  0,
  4,
  5,
  6,
  7,
  9,
  10,
  11,
  12,
  14,
  15,
  16,
  16,
  17,
  18,
  19,
  21,
  22,
  23,
  24,
  25,
];

/// Hechicero: 2/4/6 en los tres primeros niveles y, desde el 4, la misma
/// columna que Clérigo, Druida y Bardo (no la del Mago).
const List<int> _preparedSorcerer = [
  0,
  2,
  4,
  6,
  7,
  9,
  10,
  11,
  12,
  14,
  15,
  16,
  16,
  17,
  17,
  18,
  18,
  19,
  20,
  21,
  22,
];

/// Semi-lanzadores (Paladín, Explorador).
const List<int> _preparedHalf = [
  0,
  2,
  3,
  4,
  5,
  6,
  6,
  7,
  7,
  9,
  9,
  10,
  10,
  11,
  11,
  12,
  12,
  14,
  14,
  15,
  15,
];

/// Magia de Pacto (Brujo).
const List<int> _preparedPact = [
  0,
  2,
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  10,
  11,
  11,
  12,
  12,
  13,
  13,
  14,
  14,
  15,
  15,
];

/// Un tercio (subclases: Caballero Arcano, Pícaro Arcano). Empiezan a nivel 3.
const List<int> _preparedThird = [
  0,
  0,
  0,
  3,
  4,
  4,
  4,
  5,
  6,
  6,
  7,
  8,
  8,
  9,
  10,
  10,
  11,
  11,
  11,
  12,
  13,
];

/// Conjuros preparados para una [progression] a [level], según las tablas fijas
/// de 2024. En los lanzadores completos [spellList] separa al Mago (columna
/// alta desde el nivel 14) y al Hechicero (2/4/6 al principio); Clérigo, Druida
/// y Bardo comparten [_preparedFull].
int preparedSpellsFor(
    CasterProgression progression, int level, String spellList) {
  final lv = level.clamp(0, 20);
  final table = switch (progression) {
    CasterProgression.none => const [0],
    CasterProgression.half => _preparedHalf,
    CasterProgression.third => _preparedThird,
    CasterProgression.pact => _preparedPact,
    CasterProgression.full => spellList == 'wizard'
        ? _preparedWizard
        : spellList == 'sorcerer'
            ? _preparedSorcerer
            : _preparedFull,
  };
  return lv < table.length ? table[lv] : table.last;
}

/// Espacios de conjuro disponibles para una [progression] a [level].
///
/// Devuelve un mapa **nivel de conjuro → cantidad** (solo entradas > 0). Para
/// [CasterProgression.pact] la única entrada es el nivel de espacio de pacto.
Map<int, int> spellSlotsFor(CasterProgression progression, int level) {
  final lv = level.clamp(0, 20);
  switch (progression) {
    case CasterProgression.none:
      return const {};
    case CasterProgression.pact:
      final (count, slotLevel) = _pactTable[lv];
      return count == 0 ? const {} : {slotLevel: count};
    case CasterProgression.full:
    case CasterProgression.half:
    case CasterProgression.third:
      final table = switch (progression) {
        CasterProgression.half => _halfTable,
        CasterProgression.third => _thirdTable,
        _ => _fullTable,
      };
      final row = table[lv];
      return {
        for (var i = 0; i < row.length; i++)
          if (row[i] > 0) i + 1: row[i],
      };
  }
}
