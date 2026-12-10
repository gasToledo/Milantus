// Genera `dm_toolbox.json` (trampas, enfermedades, maldiciones, entorno, miedo
// y reglas de venenos) y agrega a `items.json` los venenos de ejemplo, desde el
// capítulo «Herramientas del juego» del SRD 5.2.1 en español.
//
//     dart tool/generate_dm_toolbox.dart
//     dart tool/apply_voseo.dart
//     dart run tool/translate_content.dart --refresh
//
// En `items.json` solo inserta o reemplaza esos venenos. Si se corre
// `generate_items.dart`, que reescribe el archivo entero, hay que volver a
// correr este después.

import 'dart:convert';
import 'dart:io';

import 'extract_magic_item_text.dart' show pdfLines, reflow, unidades;

const _pdfPath = '../../referencias-locales/libros/SP_SRD_CC_v5.2.1.pdf';
const _pdftotext = r'C:\Program Files\Git\mingw64\bin\pdftotext.exe';
const _toolbox = 'lib/assets/srd_2024/dm_toolbox.json';
const _items = 'lib/assets/srd_2024/items.json';

const _traps = [
  'Aguja envenenada',
  'Dardos envenenados',
  'Estatua que escupe fuego',
  'Pozo con pinchos',
  'Pozo escondido',
  'Red que cae',
  'Roca rodante',
  'Techo que se hunde',
];
const _diseases = [
  'Fiebre carcajeante',
  'Plaga de las alcantarillas',
  'Vista podrida',
];
const _environment = [
  'Agua helada',
  'Aguas profundas',
  'Altitud elevada',
  'Calor extremo',
  'Frío extremo',
  'Hielo delgado',
  'Hielo resbaladizo',
  'Precipitaciones intensas',
  'Viento fuerte',
];
const _curses = [
  'Imponer maldición',
  'Criaturas malditas',
  'Objetos mágicos malditos',
  'Maldiciones narrativas',
  'Maldiciones ambientales',
];

/// Las tablas, cotejadas a mano contra el PDF: `-raw` las lee celda por celda y
/// parte los encabezados y las filas largas. Cada una reemplaza el tramo que va
/// del renglón `desde` al renglón `hasta` (o al final de la sección).
const _tablas = <String, ({String desde, String? hasta, List<String> filas})>{
  'Aguja envenenada': (
    desde: 'Niveles Daño de veneno CD de salvación',
    hasta: null,
    filas: [
      'Niveles · Daño de veneno · CD de salvación',
      '5–10 · 11 (2d10) · 13',
      '11–16 · 22 (4d10) · 15',
      '17–20 · 55 (10d10) · 17',
    ],
  ),
  'Estatua que escupe fuego': (
    desde: 'Niveles Daño de fuego Área de efecto',
    hasta: null,
    filas: [
      'Niveles · Daño de fuego · Área de efecto',
      '5–10 · 22 (4d10) · Cono de 30 pies',
      '11–16 · 55 (10d10) · Cono de 60 pies',
      '17–20 · 99 (18d10) · Cono de 120 pies',
    ],
  ),
  'Pozo con pinchos': (
    desde: 'Niveles',
    hasta: null,
    filas: [
      'Niveles · Profundidad del pozo · Daño',
      '5–10 · 30 pies · 10 (3d6) contundente más 13 (3d8) perforante',
      '11–16 · 60 pies · 21 (6d6) contundente más 36 (8d8) perforante',
      '17–20 · 120 pies · 42 (12d6) contundente más 57 (13d8) perforante',
    ],
  ),
  'Pozo escondido': (
    desde: 'Niveles',
    hasta: null,
    filas: [
      'Niveles · Profundidad del pozo · Daño contundente',
      '5–10 · 30 pies · 10 (3d6)',
      '11–16 · 60 pies · 21 (6d6)',
      '17–20 · 120 pies · 42 (12d6)',
    ],
  ),
  'Techo que se hunde': (
    desde: 'Niveles Daño contundente CD de salvación',
    hasta: null,
    filas: [
      'Niveles · Daño contundente · CD de salvación',
      '5–10 · 22 (4d10) · 15',
      '11–16 · 55 (10d10) · 17',
      '17–20 · 99 (18d10) · 19',
    ],
  ),
  'Efectos de miedo': (
    desde: 'Muestras de CD de miedos',
    hasta: '20',
    filas: [
      'Muestras de CD de miedos',
      'Ejemplo · CD de salvación',
      'Cuando un personaje abra un sarcófago, de él surge una aparición '
          'inofensiva pero aterradora. · 10',
      'Un personaje activa una trampa mágica que crea una manifestación '
          'ilusoria de sus miedos más profundos que solo él puede ver. · 15',
      'Se abre un portal al Abismo y muestra un reino de tormento, matanzas '
          'y pesadillas. · 20',
    ],
  ),
  'Efectos de estrés psicológico': (
    desde: 'Muestras de efectos de estrés psicológico',
    hasta: '20 9d6',
    filas: [
      'Muestras de efectos de estrés psicológico',
      'Ejemplo · CD de salvación · Daño psíquico',
      'Un personaje ingiere una sustancia alucinógena que distorsiona su '
          'percepción de la realidad. · 10 · 1d6',
      'Un personaje toca un ídolo infernal que desgarra su mente y amenaza '
          'con hacerla añicos. · 15 · 3d6',
      'Una trampa mágica lanza a un personaje al Reino Lejano hasta el final '
          'de su próximo turno. · 20 · 9d6',
    ],
  ),
};

/// Renglones que abren párrafo aunque el anterior no termine en punto: la
/// ficha de cada trampa no puntúa sus datos.
const _abrenParrafo = [
  'Activador:',
  'Duración:',
  'Una cerradura esconde',
  'Si una criatura pisa la placa',
  'Cuando una criatura pise',
  'Un pozo de',
  'Este pozo de',
  'Esta trampa usa',
  'Esta trampa utiliza',
];

/// Palabras que el PDF corta sin guion.
const _cortadas = [('carca jeante', 'carcajeante')];

/// Oraciones que arrancan renglón en el PDF justo después de un punto: el corte
/// por párrafos las toma como párrafo nuevo y siguen el anterior.
const _siguen = [
  'Una maldición que dure 1 minuto',
  'Por ejemplo, quizá',
  'Al final de cada uno de sus turnos, la criatura repetirá',
  'Si la supera, su nivel',
  'Si el nivel de cansancio',
  'Las criaturas que tengan resistencia o inmunidad al daño de frío superan',
  'Si el peso total',
  'Las criaturas que entren en hielo',
  'Estos efectos pueden suprimirse con el conjuro calmar emociones o '
      'eliminarse',
  'Contener la respiración',
  'Si una criatura recibe daño cortante',
  'Si la supera, el personaje recogerá',
  'Si una criatura la abre',
  'Si la supera, solo sufrirá',
  'La criatura repetirá la tirada de salvación al final',
  'Si la supera, detectará los orificios',
  'El cable trampa está',
  'Para ello, deberá',
  'La roca puede atravesar',
  'Si la supera, detectará el cable trampa y la sección',
];

String _texto(List<String> lines) {
  final parrafos = <List<String>>[[]];
  for (final line in lines) {
    if (_abrenParrafo.any(line.startsWith)) parrafos.add([]);
    parrafos.last.add(line);
  }
  var text = unidades(
    [
      for (final p in parrafos)
        if (p.isNotEmpty) reflow(p)
    ].join('\n'),
  );
  for (final inicio in _siguen) {
    text = text.replaceAll('\n$inicio', ' $inicio');
  }
  for (final (a, b) in _cortadas) {
    text = text.replaceAll(a, b);
  }
  return text;
}

String _id(String name) {
  var s = name.toLowerCase();
  for (final (a, b) in const [
    ('á', 'a'),
    ('é', 'e'),
    ('í', 'i'),
    ('ó', 'o'),
    ('ú', 'u'),
    ('ñ', 'n'),
  ]) {
    s = s.replaceAll(a, b);
  }
  return s
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
}

Never _fallar(String mensaje) {
  stderr.writeln(mensaje);
  exit(1);
}

Future<void> main() async {
  final result = await Process.run(
    _pdftotext,
    ['-raw', '-enc', 'UTF-8', '-f', '212', '-l', '221', _pdfPath, '-'],
    stdoutEncoding: utf8,
  );
  if (result.exitCode != 0) _fallar('pdftotext falló: ${result.stderr}');
  final lines = pdfLines(result.stdout as String);

  // El libro se recorre una sola vez y en orden: [hasta] devuelve los renglones
  // desde donde quedó hasta el título pedido, y deja el cursor después de él.
  var cursor = 0;
  List<String> hasta(Pattern titulo) {
    final i = lines.indexWhere(
      (l) => titulo is RegExp ? titulo.hasMatch(l) : l == titulo,
      cursor,
    );
    if (i < 0) _fallar('No se encontró «$titulo» en el PDF');
    final antes = lines.sublist(cursor, i);
    cursor = i + 1;
    return antes;
  }

  List<String> conTabla(String titulo, List<String> cuerpo) {
    final tabla = _tablas[titulo];
    if (tabla == null) return cuerpo;
    final from = cuerpo.indexOf(tabla.desde);
    final to = tabla.hasta == null
        ? cuerpo.length - 1
        : cuerpo.indexOf(tabla.hasta!, from);
    if (from < 0 || to < 0) _fallar('No se encontró la tabla de «$titulo»');
    return [
      ...cuerpo.sublist(0, from),
      ...cuerpo.sublist(to + 1),
    ];
  }

  /// La prosa de una sección con su tabla, si tiene, al final.
  String seccion(String titulo, List<String> cuerpo) => [
        _texto(conTabla(titulo, cuerpo)),
        ...?_tablas[titulo]?.filas,
      ].join('\n');

  final entries = <Map<String, dynamic>>[];
  void entrada(
    String kind,
    String name,
    String description, {
    String? subtitle,
    List<(String, String)> sections = const [],
  }) {
    entries.add({
      'id': _id(name),
      'kind': kind,
      'name': name,
      'source': 'srd_2024',
      if (subtitle != null) 'subtitle': subtitle,
      'description': description,
      if (sections.isNotEmpty)
        'sections': [
          for (final (title, text) in sections) {'title': title, 'text': text},
        ],
    });
  }

  /// Los cuerpos de [titulos], que van seguidos y terminan en [fin].
  Map<String, List<String>> tramos(List<String> titulos, Pattern fin) => {
        for (var i = 0; i < titulos.length; i++)
          titulos[i]: hasta(i + 1 < titulos.length ? titulos[i + 1] : fin),
      };

  // Maldiciones. La introducción define las dos cosas: cada oración va a la
  // entrada que le toca.
  hasta('enfermedades mágicas');
  final intro = _texto(hasta('Maldiciones')).replaceAll('\n', ' ');
  final corte = intro.indexOf('Una enfermedad mágica es');
  final cierre = intro.indexOf('En las siguientes secciones');
  if (corte < 0 || cierre < 0) _fallar('Cambió la introducción de maldiciones');
  final maldiciones = _texto(hasta(_curses.first));
  final curses = tramos(_curses, 'Enfermedades mágicas');
  // La posesión es un párrafo con título dentro de las ambientales.
  final ambientales = curses[_curses.last]!;
  final posesion =
      ambientales.indexWhere((l) => l.startsWith('Posesión demoníaca. '));
  if (posesion < 0) _fallar('No se encontró la posesión demoníaca');
  entrada(
    'curse',
    'Maldiciones',
    '${intro.substring(0, corte).trim()}\n$maldiciones',
    sections: [
      for (final t in _curses.take(_curses.length - 1)) (t, _texto(curses[t]!)),
      (_curses.last, _texto(ambientales.sublist(0, posesion))),
      (
        'Posesión demoníaca',
        _texto(ambientales.sublist(posesion))
            .replaceFirst('Posesión demoníaca. ', ''),
      ),
    ],
  );

  // Enfermedades.
  final contagio = _texto(hasta('Descanso y recuperación'));
  final descanso = _texto(hasta('Ejemplos de enfermedades'));
  final ejemplos = _texto(hasta(_diseases.first));
  entrada(
    'disease',
    'Enfermedades mágicas',
    '${intro.substring(corte, cierre).trim()}\n$contagio',
    sections: [
      ('Descanso y recuperación', descanso),
      ('Ejemplos de enfermedades', ejemplos),
    ],
  );
  tramos(_diseases, 'Efectos ambientales').forEach((name, cuerpo) {
    // El primer renglón es «Enfermedad mágica».
    entrada(
      'disease',
      name,
      _texto(cuerpo.sublist(1)),
      subtitle: cuerpo.first,
    );
  });

  // Entorno.
  hasta(_environment.first);
  tramos(_environment, 'Miedo y estrés psicológico').forEach((name, cuerpo) {
    entrada('environment', name, _texto(cuerpo));
  });

  // Miedo y estrés.
  final miedo = _texto(hasta('Efectos de miedo'));
  const miedos = [
    'Efectos de miedo',
    'Efectos de estrés psicológico',
    'Efectos prolongados',
  ];
  entrada(
    'fear',
    'Miedo y estrés psicológico',
    miedo,
    sections: [
      for (final e in tramos(miedos, 'Veneno').entries)
        (e.key, seccion(e.key, e.value)),
    ],
  );

  // Reglas de venenos.
  final venenos = _texto(hasta('Comprar venenos'));
  final comprar = _texto(hasta('Recoger veneno'));
  final recoger = _texto(hasta('Venenos de ejemplo'));
  entrada(
    'poison',
    'Venenos',
    venenos,
    sections: [('Comprar venenos', comprar), ('Recoger veneno', recoger)],
  );

  // Los venenos de ejemplo son equipo: «Nombre (400 po)», el tipo y el efecto.
  final titulo = RegExp(r'^(.+) \((\d+) po\)$');
  hasta(titulo);
  cursor--;
  final fin = lines.indexOf('Trampas', cursor);
  final starts = [
    for (var i = cursor; i < fin; i++)
      if (titulo.hasMatch(lines[i])) i,
  ];
  final poisons = <Map<String, dynamic>>[
    for (var n = 0; n < starts.length; n++)
      () {
        final m = titulo.firstMatch(lines[starts[n]])!;
        final end = n + 1 < starts.length ? starts[n + 1] : fin;
        return <String, dynamic>{
          'id': _id(m[1]!),
          'name': m[1],
          'source': 'srd_2024',
          'category': 'gear',
          'weight': 0.0,
          'costCp': int.parse(m[2]!) * 100,
          'description': '${lines[starts[n] + 1]}\n'
              '${_texto(lines.sublist(starts[n] + 2, end))}',
        };
      }(),
  ];
  cursor = fin + 1;

  // Trampas.
  final trampas = _texto(hasta('Partes de una trampa'));
  final partes = _texto(hasta('Trampas de ejemplo'));
  entrada(
    'trap',
    'Trampas',
    trampas,
    sections: [('Partes de una trampa', partes)],
  );
  hasta(_traps.first);
  tramos(_traps, 'Encuentros de combate').forEach((name, cuerpo) {
    // La línea de gravedad llega hasta «Activador:»; la de la Roca rodante
    // ocupa dos renglones.
    final activador = cuerpo.indexWhere((l) => l.startsWith('Activador:'));
    entrada(
      'trap',
      name,
      seccion(name, cuerpo.sublist(activador)),
      subtitle: cuerpo.sublist(0, activador).join(' '),
    );
  });

  const encoder = JsonEncoder.withIndent('  ');
  File(_toolbox).writeAsStringSync('${encoder.convert(entries)}\n');

  final file = File(_items);
  final items = (jsonDecode(file.readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  for (final poison in poisons) {
    final id = poison['id'] as String;
    final at = items.indexWhere((i) => i['id'] == id);
    if (at >= 0) {
      items[at] = poison;
      continue;
    }
    // El archivo va ordenado por id.
    final next = items.indexWhere((i) => (i['id'] as String).compareTo(id) > 0);
    items.insert(next < 0 ? items.length : next, poison);
  }
  file.writeAsStringSync('${encoder.convert(items)}\n');
  stdout.writeln('${entries.length} entradas, ${poisons.length} venenos');
}
