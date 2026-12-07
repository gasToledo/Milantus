// Escribe `magicItemType`, `cursed` y `variableRarity` en los dos catálogos
// mágicos de `lib/assets/srd_2024/`, leyendo la descripción en español.
//
//     dart tool/apply_magic_item_kinds.dart
//
// Parchea, no genera: va después de `extract_magic_item_text.dart`, que es el
// que escribe la descripción, y antes de `apply_voseo.dart` (no la lee
// después, pero así el orden queda uno solo para todos los parches). Es
// idempotente.
//
// También escribe la capacidad de los contenedores mágicos (`_containers`).
//
// Existe porque los planos del Artífice dependen de esos tres datos y antes
// se deducían de la descripción al compilar. La descripción se traduce por
// superposición, así que deducirlos del inglés habría cambiado qué puede
// replicar el Artífice según el idioma. Lo verifica
// `content_integrity_test`, que además falla si alguien regenera el catálogo
// y se olvida de este paso.

import 'dart:convert';
import 'dart:io';

import 'package:dnd_engine/dnd_engine.dart';

/// Contenedores mágicos (SRD 5.2.1). Lo que llevan adentro no suma a la carga;
/// el contenedor sí pesa lo suyo. El Morral práctico tiene tres bolsillos
/// (200 + 200 + 500 lb) que se cuentan como uno solo de 900 lb, por decisión
/// de diseño: separarlos pediría bolsillos dentro del contenedor, que es un
/// segundo nivel. El Agujero
/// portátil no tiene tope en libras (es un pozo de 3 m), así que va sin barra.
const _containers = <String, Map<String, dynamic>>{
  'bolsa-de-contencion': {
    'capacity': {'pounds': 500},
    'contentsWeightless': true,
  },
  'morral-practico': {
    'capacity': {'pounds': 900},
    'contentsWeightless': true,
  },
  'agujero-portatil': {'contentsWeightless': true},
};

void main() {
  for (final archivo in ['magic_items.json', 'efa_magic_items.json']) {
    final file = File(
      '${_repoRoot()}/packages/dnd_engine/lib/assets/srd_2024/$archivo',
    );
    final data = (jsonDecode(file.readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    for (final item in data) {
      final traits = Item.magicTraitsFrom(item['description'] as String? ?? '');
      // Los tres siempre, aunque sean nulos o falsos: un objeto que declara
      // alguno no se lee más de la descripción (ver `Item.fromJson`).
      item['magicItemType'] = traits.type;
      item['cursed'] = traits.cursed;
      item['variableRarity'] = traits.variableRarity;
      final container = _containers[item['id']];
      if (container != null) item.addAll(container);
    }
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(data)}\n',
    );
  }
}

String _repoRoot() =>
    Directory.fromUri(Platform.script.resolve('../../..')).path;
