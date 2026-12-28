import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'data_version.dart';

/// Una coordenada del mapa, como fracción de la imagen: así lugares y fichas
/// siguen en su sitio con cualquier tamaño de pantalla.
double mapCoordinate(num value) => value.toDouble().clamp(0.0, 1.0);

/// El ancho sobre el alto de la imagen. Uno absurdo queda cuadrado en vez de
/// romper el mapa: de él sale el tamaño de la grilla.
double mapAspect(Object? value) =>
    value is num && value.isFinite && value >= 0.1 && value <= 10
        ? value.toDouble()
        : 1.0;

/// La niebla: una grilla de bits donde 1 es tapado.
///
/// El tamaño es fijo (lo decide la forma de la imagen) para que pintar no haga
/// crecer el documento, como pasaría guardando cada trazo.
class FogMask {
  static const int cols = 128;

  final int rows;

  /// La celda `row * cols + col` es el bit `i & 7` del byte `i >> 3`, el menos
  /// significativo primero.
  final Uint8List bits;

  const FogMask._(this.rows, this.bits);

  static int _rowsFor(double aspect) => (cols / aspect).round().clamp(1, 512);

  static int _lengthFor(int rows) => (cols * rows + 7) ~/ 8;

  static FogMask _filled(int rows, bool covered) {
    final length = _lengthFor(rows);
    return FogMask._(
      rows,
      Uint8List(length)..fillRange(0, length, covered ? 0xFF : 0),
    );
  }

  /// Todo tapado, que es como nace un mapa: el DM destapa.
  factory FogMask.covered(double aspect) => _filled(_rowsFor(aspect), true);

  FogMask all({required bool covered}) => _filled(rows, covered);

  bool isCovered(double x, double y) {
    final col = (x * cols).floor().clamp(0, cols - 1);
    final row = (y * rows).floor().clamp(0, rows - 1);
    final i = row * cols + col;
    return bits[i >> 3] & (1 << (i & 7)) != 0;
  }

  /// Tapa o destapa un círculo y devuelve otra máscara. [r] es fracción del
  /// ancho, y el alto mide `1 / aspect` anchos: así el círculo se ve redondo.
  FogMask paint({
    required double x,
    required double y,
    required double r,
    required bool reveal,
    required double aspect,
  }) {
    final next = Uint8List.fromList(bits);
    for (var row = 0; row < rows; row++) {
      final dy = ((row + .5) / rows - y) / aspect;
      for (var col = 0; col < cols; col++) {
        final dx = (col + .5) / cols - x;
        if (sqrt(dx * dx + dy * dy) > r) continue;
        final i = row * cols + col;
        if (reveal) {
          next[i >> 3] &= ~(1 << (i & 7));
        } else {
          next[i >> 3] |= 1 << (i & 7);
        }
      }
    }
    return FogMask._(rows, next);
  }

  Map<String, dynamic> toJson() =>
      {'cols': cols, 'rows': rows, 'bits': base64Encode(bits)};

  /// `null` si no es la grilla que corresponde a [aspect].
  static FogMask? tryFromJson(Object? source, double aspect) {
    if (source is! Map) return null;
    final rows = _rowsFor(aspect);
    final raw = source['bits'];
    if (source['cols'] != cols || source['rows'] != rows || raw is! String) {
      return null;
    }
    try {
      final bits = base64Decode(raw);
      return bits.length == _lengthFor(rows) ? FogMask._(rows, bits) : null;
    } on FormatException {
      return null;
    }
  }
}

/// Un lugar marcado en el mapa.
class MapPlace {
  final String id;
  final String? scenarioId;

  /// Copia del nombre del escenario, como en los vínculos del guion: si se borra
  /// el escenario, el lugar sigue.
  final String name;
  final double x;
  final double y;
  final bool hidden;

  /// Lo único que lee el jugador además del nombre: la descripción del
  /// escenario es del DM y no le llega nunca.
  final String tableText;

  const MapPlace({
    required this.id,
    this.scenarioId,
    required this.name,
    required this.x,
    required this.y,
    this.hidden = false,
    this.tableText = '',
  });

  MapPlace copyWith({
    String? name,
    double? x,
    double? y,
    bool? hidden,
    String? tableText,
  }) =>
      MapPlace(
        id: id,
        scenarioId: scenarioId,
        name: name ?? this.name,
        x: x ?? this.x,
        y: y ?? this.y,
        hidden: hidden ?? this.hidden,
        tableText: tableText ?? this.tableText,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (scenarioId != null) 'scenarioId': scenarioId,
        'name': name,
        'x': x,
        'y': y,
        'hidden': hidden,
        'tableText': tableText,
      };

  static MapPlace? tryFromJson(Object? source) {
    if (source is! Map) return null;
    final id = source['id'];
    final name = source['name'];
    if (id is! String || id.trim().isEmpty) return null;
    if (name is! String || name.trim().isEmpty) return null;
    final scenarioId = source['scenarioId'];
    final x = source['x'];
    final y = source['y'];
    final tableText = source['tableText'];
    return MapPlace(
      id: id,
      scenarioId: scenarioId is String ? scenarioId : null,
      name: name,
      x: x is num ? mapCoordinate(x) : .5,
      y: y is num ? mapCoordinate(y) : .5,
      hidden: source['hidden'] == true,
      tableText: tableText is String ? tableText : '',
    );
  }
}

/// Cómo está un lugar para la mesa.
enum PlaceState { visible, fogged, hidden }

/// El mapa de una campaña: la imagen (que se guarda aparte; acá solo su forma),
/// los lugares, los personajes y la niebla. Lo escribe solo el DM. Los ids los
/// manda el cliente; el motor no genera.
class CampaignMap {
  /// Mismo contrato que `Script.currentSchemaVersion`.
  static const int currentSchemaVersion = 1;

  /// Ancho sobre alto de la imagen.
  final double aspect;

  /// Si los jugadores lo ven.
  final bool shared;
  final List<MapPlace> places;

  /// Por id de miembro de la campaña o de PNJ, que no se pisan: uno es un UUID
  /// y el otro empieza con `npc-`. Que exista lo mira el servidor, que es quien
  /// los conoce.
  final Map<String, ({double x, double y})> tokens;
  final FogMask fog;

  const CampaignMap({
    required this.aspect,
    this.shared = false,
    this.places = const [],
    this.tokens = const {},
    required this.fog,
  });

  factory CampaignMap.draft(double aspect) {
    final safe = mapAspect(aspect);
    return CampaignMap(aspect: safe, fog: FogMask.covered(safe));
  }

  CampaignMap copyWith({
    double? aspect,
    bool? shared,
    List<MapPlace>? places,
    Map<String, ({double x, double y})>? tokens,
    FogMask? fog,
  }) =>
      CampaignMap(
        aspect: aspect ?? this.aspect,
        shared: shared ?? this.shared,
        places: places ?? this.places,
        tokens: tokens ?? this.tokens,
        fog: fog ?? this.fog,
      );

  /// Ocultarlo gana sobre la niebla: destapar la zona no lo revela.
  PlaceState placeState(MapPlace p) => p.hidden
      ? PlaceState.hidden
      : fog.isCovered(p.x, p.y)
          ? PlaceState.fogged
          : PlaceState.visible;

  /// Lo que se le manda a un jugador. Los lugares que no ve se sacan acá y no en
  /// la pantalla, para que no viajen; el `scenarioId` tampoco, porque apunta a
  /// algo del DM.
  ///
  /// Tampoco viajan las fichas bajo la niebla, salvo la de [self]: cada uno sabe
  /// dónde está su personaje. Sin [self] es la vista que miran todos juntos.
  Map<String, dynamic> playerView({String? self}) => {
        ...copyWith(
          tokens: {
            for (final e in tokens.entries)
              if (e.key == self || !fog.isCovered(e.value.x, e.value.y))
                e.key: e.value,
          },
        ).toJson(),
        'places': [
          for (final p in places)
            if (placeState(p) == PlaceState.visible)
              p.toJson()..remove('scenarioId'),
        ],
      };

  Map<String, dynamic> toJson() => {
        'schemaVersion': currentSchemaVersion,
        'aspect': aspect,
        'shared': shared,
        'places': [for (final p in places) p.toJson()],
        'tokens': {
          for (final e in tokens.entries)
            e.key: {'x': e.value.x, 'y': e.value.y},
        },
        'fog': fog.toJson(),
      };

  /// Como `Script.fromJson`: lo que no se puede leer se descarta en vez de
  /// rechazar el mapa entero.
  factory CampaignMap.fromJson(Map<String, dynamic> source) {
    final j = migrateJson(source);
    final aspect = mapAspect(j['aspect']);
    final rawPlaces = j['places'];
    final rawTokens = j['tokens'];
    final seen = <String>{};
    return CampaignMap(
      aspect: aspect,
      shared: j['shared'] == true,
      places: [
        if (rawPlaces is List)
          for (final raw in rawPlaces)
            if (MapPlace.tryFromJson(raw) case final p? when seen.add(p.id)) p,
      ],
      tokens: {
        if (rawTokens is Map)
          for (final e in rawTokens.entries)
            if (e.value case {'x': final num x, 'y': final num y})
              e.key as String: (x: mapCoordinate(x), y: mapCoordinate(y)),
      },
      // Ante la duda no se muestra: una niebla ilegible tapa todo.
      fog: FogMask.tryFromJson(j['fog'], aspect) ?? FogMask.covered(aspect),
    );
  }

  static int schemaVersionOf(Map<String, dynamic> json) {
    final value = json['schemaVersion'] ?? 1;
    if (value is! int || value < 1) {
      throw const FormatException(
        'La versión del mapa debe ser un entero positivo.',
      );
    }
    return value;
  }

  /// Mismo contrato que `Script.migrateJson`: no muta la entrada, y rechaza una
  /// versión futura.
  static Map<String, dynamic> migrateJson(Map<String, dynamic> source) {
    final version = schemaVersionOf(source);
    if (version > currentSchemaVersion) {
      throw UnsupportedDataVersionException(
        dataType: 'mapa',
        found: version,
        supported: currentSchemaVersion,
      );
    }
    return Map<String, dynamic>.from(source)
      ..['schemaVersion'] = currentSchemaVersion;
  }
}
