import 'character.dart' show Character, DiaryEntry;
import 'content_source.dart';
import 'creature.dart';
import 'data_version.dart';

/// Qué ficha de juego lleva un PNJ. Se elige al crearlo y **no cambia**: cada
/// tipo se edita con un constructor distinto (ninguno, el editor de bloques o
/// el creador de personajes), y pasar de uno a otro no tiene una conversión
/// que no pierda datos.
enum NpcSheetKind {
  /// El tabernero: nombre, trasfondo y nada que tirar. En combate entra fijo
  /// como neutral, sin PG.
  none('Sin estadísticas'),

  /// Un bloque como los del bestiario, **copiado** y propio del PNJ.
  block('Bloque propio'),

  /// Una ficha de personaje real, con clase, niveles y dotes.
  character('Ficha de personaje');

  const NpcSheetKind(this.label);

  /// Nombre en español, para la UI.
  final String label;

  String toJson() => name;

  /// Un valor desconocido cae en [none], que es el tipo que no promete nada:
  /// leerlo como `block` o `character` haría buscar una ficha que no está.
  static NpcSheetKind fromJson(String? v) {
    for (final k in NpcSheetKind.values) {
      if (k.name == v) return k;
    }
    return NpcSheetKind.none;
  }
}

/// Estado de un PNJ **dentro de una campaña**. No es del PNJ: el mismo puede
/// estar muerto en una mesa y vivo en otra, por eso vive en el vínculo y no en
/// [Npc].
enum NpcStatus {
  alive('Vivo'),
  dead('Muerto'),
  unknown('Desconocido');

  const NpcStatus(this.label);

  final String label;

  String toJson() => name;

  /// Tolerante hacia [alive], que es el estado con el que nace todo vínculo.
  static NpcStatus fromJson(String? v) {
    for (final s in NpcStatus.values) {
      if (s.name == v) return s;
    }
    return NpcStatus.alive;
  }
}

/// Un personaje no jugador de la biblioteca del DM.
///
/// Es un **documento de usuario** y no contenido de catálogo, aunque su bloque
/// se parezca a una criatura: guarda texto del DM (trasfondo, notas) que hay
/// que poder migrar. Por eso lleva [currentSchemaVersion] y [migrateJson],
/// igual que [Note].
///
/// No dice nada de campañas: en qué mesas está y si sigue vivo en cada una es
/// del vínculo (`campaign_npcs`), no del PNJ.
class Npc {
  /// Versión del formato de este documento. Mismo contrato que
  /// `Note.currentSchemaVersion`.
  ///
  /// - 2: las notas pasan de `{id, date, text}` a [DiaryEntry], las mismas
  ///   tarjetas del Diario del personaje (imagen, enlace y texto).
  /// - 3: una nota puede combinar texto, imagen y enlace a la vez: el enlace
  ///   pasa de `body` a `url` y `kind` deja de guardarse (`DiaryEntry`).
  /// - 4: suma [portraitFrames]. Es opcional y no hay nada que migrar: el número
  ///   sube para que un motor anterior rechace el PNJ en vez de guardarlo de
  ///   vuelta sin los encuadres.
  static const int currentSchemaVersion = 4;

  final String id;
  final String name;
  final NpcSheetKind sheetKind;

  /// El bloque de juego, solo para [NpcSheetKind.block].
  ///
  /// **Es una copia, no una referencia.** Si apuntara a la criatura del
  /// catálogo, regenerar el bestiario o borrar el homebrew de origen cambiaría
  /// o rompería al PNJ sin avisar — y exportarlo obligaría a llevarse la
  /// criatura atrás.
  final Creature? block;

  /// De qué criatura se copió [block], o null si se armó de cero. Es lo que el
  /// jugador ve en sus batallas en lugar del nombre propio del PNJ.
  final String? baseCreatureId;
  final String? baseCreatureName;

  /// La ficha real, solo para [NpcSheetKind.character]: una fila de
  /// `characters` marcada como PNJ.
  final String? characterId;

  /// Una o dos líneas para interpretarlo en la mesa.
  final String speech;

  /// Cómo se ve. Es lo único escrito a mano que viaja al generador de
  /// retratos; el trasfondo y las notas nunca.
  final String appearance;

  final String background;

  /// Tags libres, ya normalizados por [normalizeTags].
  final List<String> tags;

  /// Notas del DM sobre el PNJ. Son **globales**: se ven igual desde cualquier
  /// campaña donde esté el PNJ, decisión del usuario — lo anotado sobre alguien
  /// sirve en todas las mesas.
  ///
  /// Son [DiaryEntry] y no un tipo propio para que el DM use las mismas
  /// tarjetas que el Diario (imagen, enlace, texto): un segundo tipo obligaba a
  /// un segundo editor. El jugador nunca las ve: no hay ruta que las exponga.
  final List<DiaryEntry> notes;

  /// Retratos propios, para [NpcSheetKind.none] y [NpcSheetKind.block]. Un PNJ
  /// con ficha de personaje usa los de su ficha.
  final List<String> portraitPaths;
  final Map<String, String> portraitPrompts;

  /// El encuadre circular de cada retrato propio, con el mismo formato que
  /// `Character.portraitFrames`.
  final Map<String, List<double>> portraitFrames;

  Npc({
    required this.id,
    required this.name,
    required this.sheetKind,
    this.block,
    this.baseCreatureId,
    this.baseCreatureName,
    this.characterId,
    this.speech = '',
    this.appearance = '',
    this.background = '',
    List<String> tags = const [],
    this.notes = const [],
    this.portraitPaths = const [],
    this.portraitPrompts = const {},
    this.portraitFrames = const {},
  }) : tags = normalizeTags(tags);

  /// Un bloque para empezar de cero. CA y PG en 0 y no en blanco: el evaluador
  /// de fórmulas no acepta un campo vacío, y un 0 dice «falta completar» sin
  /// inventar un número que el DM pueda confundir con uno elegido.
  static Creature emptyBlock(String name) => Creature(
        id: 'bloque-propio',
        name: name,
        source: ContentSource.homebrew,
        ac: '0',
        hp: '0',
        availableToCharacters: false,
      );

  /// Un PNJ recién elegido, todavía sin guardar: lo que los clientes le mandan
  /// a `POST /api/npcs`. El id es provisorio, porque lo asigna el servidor.
  ///
  /// El bloque es una **copia** de [base], por lo mismo que dice [block]. Solo un
  /// PNJ con bloque usa [base]: en los otros tipos se ignora.
  factory Npc.draft({
    required String name,
    required NpcSheetKind kind,
    Creature? base,
  }) {
    final isBlock = kind == NpcSheetKind.block;
    return Npc(
      id: 'nuevo',
      name: name,
      sheetKind: kind,
      block: !isBlock
          ? null
          : base == null
              ? emptyBlock(name)
              : Creature.fromJson(base.toJson()),
      baseCreatureId: isBlock ? base?.id : null,
      baseCreatureName: isBlock ? base?.name : null,
    );
  }

  /// Tiene números con los que pelear. Un PNJ sin estadísticas entra al
  /// combate igual, pero fijo como neutral y sin PG.
  bool get hasStats => sheetKind != NpcSheetKind.none;

  /// Sin vacíos y sin dos tags que solo difieran en mayúsculas: «waterdeep»
  /// y «Waterdeep» son el mismo grupo, y el que queda es el primero que se
  /// escribió. Sin esto, la biblioteca terminaba con tres Waterdeep.
  static List<String> normalizeTags(Iterable<String> tags) {
    final seen = <String>{};
    return [
      for (final raw in tags)
        if (raw.trim() case final t when t.isNotEmpty)
          if (seen.add(t.toLowerCase())) t,
    ];
  }

  /// Compara tags sin distinguir mayúsculas, que es lo que usan los filtros.
  bool hasTag(String tag) =>
      tags.any((t) => t.toLowerCase() == tag.trim().toLowerCase());

  /// El tipo no se puede cambiar, así que no hay `sheetKind` acá.
  Npc copyWith({
    String? name,
    Creature? block,
    String? characterId,
    String? speech,
    String? appearance,
    String? background,
    List<String>? tags,
    List<DiaryEntry>? notes,
    List<String>? portraitPaths,
    Map<String, String>? portraitPrompts,
    Map<String, List<double>>? portraitFrames,
  }) =>
      Npc(
        id: id,
        name: name ?? this.name,
        sheetKind: sheetKind,
        block: block ?? this.block,
        baseCreatureId: baseCreatureId,
        baseCreatureName: baseCreatureName,
        characterId: characterId ?? this.characterId,
        speech: speech ?? this.speech,
        appearance: appearance ?? this.appearance,
        background: background ?? this.background,
        tags: tags ?? this.tags,
        notes: notes ?? this.notes,
        portraitPaths: portraitPaths ?? this.portraitPaths,
        portraitPrompts: portraitPrompts ?? this.portraitPrompts,
        portraitFrames: portraitFrames ?? this.portraitFrames,
      );

  Map<String, dynamic> toJson() => {
        'schemaVersion': currentSchemaVersion,
        'id': id,
        'name': name,
        'sheetKind': sheetKind.toJson(),
        if (block != null) 'block': block!.toJson(),
        if (baseCreatureId != null) 'baseCreatureId': baseCreatureId,
        if (baseCreatureName != null) 'baseCreatureName': baseCreatureName,
        if (characterId != null) 'characterId': characterId,
        if (speech.isNotEmpty) 'speech': speech,
        if (appearance.isNotEmpty) 'appearance': appearance,
        if (background.isNotEmpty) 'background': background,
        if (tags.isNotEmpty) 'tags': tags,
        if (notes.isNotEmpty) 'notes': [for (final n in notes) n.toJson()],
        if (portraitPaths.isNotEmpty) 'portraitPaths': portraitPaths,
        if (portraitPrompts.isNotEmpty) 'portraitPrompts': portraitPrompts,
        if (portraitFrames.isNotEmpty) 'portraitFrames': portraitFrames,
      };

  factory Npc.fromJson(Map<String, dynamic> source) {
    final j = migrateJson(source);
    final block = j['block'];
    return Npc(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      sheetKind: NpcSheetKind.fromJson(j['sheetKind'] as String?),
      block: block is Map
          ? Creature.fromJson(block.cast<String, dynamic>())
          : null,
      baseCreatureId: j['baseCreatureId'] as String?,
      baseCreatureName: j['baseCreatureName'] as String?,
      characterId: j['characterId'] as String?,
      speech: j['speech'] as String? ?? '',
      appearance: j['appearance'] as String? ?? '',
      background: j['background'] as String? ?? '',
      // Lo que no sea texto se descarta en vez de romper la biblioteca entera.
      tags: [
        for (final t in (j['tags'] as List? ?? const []))
          if (t is String) t,
      ],
      notes: [
        for (final n in (j['notes'] as List? ?? const []))
          if (n is Map) DiaryEntry.fromJson(n.cast<String, dynamic>()),
      ],
      portraitPaths: [
        for (final p in (j['portraitPaths'] as List? ?? const []))
          if (p is String) p,
      ],
      portraitPrompts: {
        for (final e in ((j['portraitPrompts'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      },
      portraitFrames: {
        // Tolera basura, como la ficha: un encuadre torcido vuelve a centrar.
        for (final e in ((j['portraitFrames'] as Map?) ?? const {}).entries)
          if (e.key is String)
            if (Character.normalizeFrame(e.value) case final frame?)
              e.key as String: frame,
      },
    );
  }

  static int schemaVersionOf(Map<String, dynamic> json) {
    final value = json['schemaVersion'] ?? 1;
    if (value is! int || value < 1) {
      throw const FormatException(
        'La versión del PNJ debe ser un entero positivo.',
      );
    }
    return value;
  }

  /// Mismo contrato que `Note.migrateJson`: no muta la entrada, y rechaza una
  /// versión futura en vez de guardarla de vuelta perdiendo los campos que
  /// esta versión no entiende.
  static Map<String, dynamic> migrateJson(Map<String, dynamic> source) {
    final version = schemaVersionOf(source);
    if (version > currentSchemaVersion) {
      throw UnsupportedDataVersionException(
        dataType: 'PNJ',
        found: version,
        supported: currentSchemaVersion,
      );
    }
    final migrated = Map<String, dynamic>.from(source);
    if (version < 2) {
      // v1 → v2: la nota `{id, date, text}` pasa a ser una entrada de texto sin
      // título. El texto viejo queda **entero en el cuerpo**: partirlo para
      // inventar un título perdería el orden de las líneas, y el DM puede
      // titularla al editarla. La fecha de la nota es la de creación, que es lo
      // que decía.
      migrated['notes'] = [
        for (final (i, raw) in (source['notes'] as List? ?? const []).indexed)
          if (raw is Map)
            {
              'entryId': (raw['id'] as String?)?.isNotEmpty == true
                  ? raw['id']
                  : 'nota-$i',
              'kind': 'text',
              'title': '',
              if ((raw['text'] as String?)?.isNotEmpty == true)
                'body': raw['text'],
              if (raw['date'] != null) 'createdAt': raw['date'],
            },
      ];
    }
    if (version < 3) {
      // v2 → v3: mismo paso que la v25 del Diario del personaje, porque las
      // notas son las mismas entradas. Se copia cada nota; la entrada no se muta.
      migrated['notes'] = [
        for (final n in (migrated['notes'] as List? ?? const []))
          n is Map ? DiaryEntry.migrateJson(Map<String, dynamic>.from(n)) : n,
      ];
    }
    migrated['schemaVersion'] = currentSchemaVersion;
    return migrated;
  }
}
