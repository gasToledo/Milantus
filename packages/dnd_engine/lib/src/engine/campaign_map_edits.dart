import '../domain/campaign_map.dart';

/// Lo que se le puede escribir al mapa de una campaña, como `ScriptEdits` a un
/// guion. No muta la entrada. Toda coordenada se acota a 0..1.
///
/// - `share` con `shared`.
/// - `imageChanged` con `aspect`. La niebla vuelve a taparlo todo, porque lo
///   destapado era de otra imagen; lugares y fichas se conservan.
/// - `placeAdd` con `id`, `name` (recortado) y `x`, `y`; si vienen,
///   `scenarioId`, `hidden` y `tableText`.
/// - `placeUpdate` con `place` y los que vengan de `name` (recortado; vacío no
///   lo cambia), `tableText` (tal cual) y `hidden`.
/// - `placeMove` con `place`, `x`, `y`.
/// - `placeRemove` con `place`. Uno que no está deja igual.
/// - `fogPaint` con `x`, `y`, `r` (fracción del ancho, acotado a 0.005..0.5) y
///   `reveal`.
/// - `fogAll` con `reveal`.
/// - `tokenPlace` con `member` (un miembro o un PNJ), `x`, `y`.
/// - `tokenRemove` con `member`. Uno que no está deja igual.
///
/// Lanza `FormatException` ante lo que es un error del cliente y no del DM: una
/// acción desconocida, un lugar que no existe, un id nuevo repetido o un lugar
/// nuevo sin nombre.
class CampaignMapEdits {
  const CampaignMapEdits._();

  static CampaignMap apply(CampaignMap map, Map<String, dynamic> action) {
    double coordinate(String key) => mapCoordinate(action[key] as num);

    switch (action['type']) {
      case 'share':
        return map.copyWith(shared: action['shared'] as bool);
      case 'imageChanged':
        final aspect = mapAspect(action['aspect']);
        return map.copyWith(aspect: aspect, fog: FogMask.covered(aspect));
      case 'placeAdd':
        final id = action['id'];
        final name = (action['name'] as String? ?? '').trim();
        // Sin id o sin nombre, al releer el documento se descartaría.
        if (id is! String || id.trim().isEmpty || name.isEmpty) {
          throw const FormatException('Al lugar le falta el id o el nombre.');
        }
        if (map.places.any((p) => p.id == id)) {
          throw FormatException('El id "$id" ya está en el mapa.');
        }
        return map.copyWith(
          places: [
            ...map.places,
            MapPlace(
              id: id,
              scenarioId: action['scenarioId'] as String?,
              name: name,
              x: coordinate('x'),
              y: coordinate('y'),
              hidden: action['hidden'] as bool? ?? false,
              tableText: action['tableText'] as String? ?? '',
            ),
          ],
        );
      case 'placeUpdate':
        final name = (action['name'] as String?)?.trim();
        return _editPlace(
          map,
          action['place'],
          (p) => p.copyWith(
            name: name == null || name.isEmpty ? null : name,
            tableText: action['tableText'] as String?,
            hidden: action['hidden'] as bool?,
          ),
        );
      case 'placeMove':
        return _editPlace(
          map,
          action['place'],
          (p) => p.copyWith(x: coordinate('x'), y: coordinate('y')),
        );
      case 'placeRemove':
        return map.copyWith(
          places: [
            for (final p in map.places)
              if (p.id != action['place']) p,
          ],
        );
      case 'fogPaint':
        return map.copyWith(
          fog: map.fog.paint(
            x: coordinate('x'),
            y: coordinate('y'),
            r: (action['r'] as num).toDouble().clamp(0.005, 0.5),
            reveal: action['reveal'] as bool,
            aspect: map.aspect,
          ),
        );
      case 'fogAll':
        return map.copyWith(
          fog: map.fog.all(covered: !(action['reveal'] as bool)),
        );
      case 'tokenPlace':
        return map.copyWith(
          tokens: {
            ...map.tokens,
            action['member'] as String: (
              x: coordinate('x'),
              y: coordinate('y')
            ),
          },
        );
      case 'tokenRemove':
        return map.copyWith(tokens: {...map.tokens}..remove(action['member']));
      default:
        throw FormatException('Acción de mapa desconocida: ${action['type']}');
    }
  }

  static CampaignMap _editPlace(
    CampaignMap map,
    Object? id,
    MapPlace Function(MapPlace) edit,
  ) {
    if (!map.places.any((p) => p.id == id)) {
      throw FormatException('No existe el lugar "$id".');
    }
    return map.copyWith(
      places: [for (final p in map.places) p.id == id ? edit(p) : p],
    );
  }
}
