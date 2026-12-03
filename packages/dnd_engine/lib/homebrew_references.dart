import 'dnd_engine.dart';

/// Busca coincidencias exactas en claves y valores del documento. Así las
/// referencias de inventario, conjuros y rasgos viajan con la ficha aunque
/// aparezcan en campos distintos.
List<Character> charactersUsing(
  String contentId,
  Iterable<Character> characters,
) =>
    [
      for (final character in characters)
        if (_mentions(character.toJson(), contentId)) character,
    ];

bool _mentions(Object? node, String id) => switch (node) {
      String value => value == id,
      Map<Object?, Object?> map => map.keys.any((key) => key == id) ||
          map.values.any((value) => _mentions(value, id)),
      Iterable<Object?> list => list.any((value) => _mentions(value, id)),
      _ => false,
    };

/// El homebrew que usa la ficha: sin él, del otro lado no abriría. Incluye lo
/// que ese homebrew nombra a su vez (un objeto sobre un arma base propia), y
/// nada más de la cuenta.
Map<String, List<Map<String, dynamic>>> homebrewUsedBy(
  Character sheet,
  Map<String, List<Map<String, dynamic>>> all,
) {
  // Los textos se juntan una sola vez: la Mesa pide esto cada pocos segundos y
  // recorrer la ficha por cada documento de la cuenta sería cuadrático.
  final mentioned = <String>{};
  _collectStrings(sheet.toJson(), mentioned);
  final used = <Map<String, dynamic>>{};
  for (var grew = true; grew;) {
    grew = false;
    for (final doc in all.values.expand((docs) => docs)) {
      if (!mentioned.contains('${doc['id']}') || !used.add(doc)) continue;
      _collectStrings(doc, mentioned);
      grew = true;
    }
  }
  return {
    for (final entry in all.entries)
      if (entry.value.where(used.contains).toList() case final docs
          when docs.isNotEmpty)
        entry.key: docs,
  };
}

void _collectStrings(Object? node, Set<String> into) {
  switch (node) {
    case String value:
      into.add(value);
    case Map<Object?, Object?> map:
      into.addAll(map.keys.whereType<String>());
      for (final value in map.values) {
        _collectStrings(value, into);
      }
    case Iterable<Object?> list:
      for (final value in list) {
        _collectStrings(value, into);
      }
  }
}
