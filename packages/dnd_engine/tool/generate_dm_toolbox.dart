// Genera `dm_toolbox.json` (trampas, enfermedades, maldiciones, entorno, miedo,
// reglas de venenos, fabricación y objetos conscientes) y `services.json`
// (nivel de vida, alojamiento, asalariados y conjuros pagados), y agrega a
// `items.json` los venenos de ejemplo y la comida y bebida, desde el SRD 5.2.1
// en español.
//
//     dart tool/generate_dm_toolbox.dart
//     dart tool/apply_voseo.dart
//     dart run tool/translate_content.dart --refresh
//
// En `items.json` solo inserta o reemplaza esos objetos. Si se corre
// `generate_items.dart`, que reescribe el archivo entero, hay que volver a
// correr este después.

import 'dart:convert';
import 'dart:io';

import 'extract_magic_item_text.dart' show pdfLines, reflow, unidades;

const _pdfPath = '../../referencias-locales/libros/SP_SRD_CC_v5.2.1.pdf';
const _pdftotext = r'C:\Program Files\Git\mingw64\bin\pdftotext.exe';
const _toolbox = 'lib/assets/srd_2024/dm_toolbox.json';
const _items = 'lib/assets/srd_2024/items.json';
const _services = 'lib/assets/srd_2024/services.json';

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

/// La comida y bebida que se compra suelta: (id, nombre, precio en pc). El SRD
/// en español imprime la comida lujosa a «3 po», entre la copiosa (2 pp) y la
/// aristocrática (6 pp); en inglés son 3 pp, y va ese. No traen peso.
const _comidas = [
  ('ale-mug', 'Cerveza (jarra)', 4),
  ('meal-squalid', 'Comida miserable', 1),
  ('meal-poor', 'Comida pobre', 2),
  ('meal-modest', 'Comida modesta', 10),
  ('meal-comfortable', 'Comida copiosa', 20),
  ('meal-wealthy', 'Comida lujosa', 30),
  ('meal-aristocratic', 'Comida aristocrática', 60),
  ('bread-loaf', 'Pan (hogaza)', 2),
  ('cheese-wedge', 'Queso (cuña)', 10),
  ('common-wine-bottle', 'Vino común', 20),
  ('fine-wine-bottle', 'Vino de calidad', 1000),
];

const _tablaComida = [
  'Comida, bebida y alojamiento',
  'Elemento · Precio',
  'Cerveza (jarra) · 4 pc',
  'Comida miserable · 1 pc',
  'Comida pobre · 2 pc',
  'Comida modesta · 1 pp',
  'Comida copiosa · 2 pp',
  'Comida lujosa · 3 pp',
  'Comida aristocrática · 6 pp',
  'Estancia en posada, miserable · 7 pc',
  'Estancia en posada, pobre · 1 pp',
  'Estancia en posada, modesta · 5 pp',
  'Estancia en posada, cómoda · 8 pp',
  'Estancia en posada, lujosa · 2 po',
  'Estancia en posada, aristocrática · 4 po',
  'Pan (hogaza) · 2 pc',
  'Queso (cuña) · 1 pp',
  'Vino común · 2 pp',
  'Vino de calidad · 10 po',
];

const _tablaNiveles = [
  'Nivel de vida · Precio por día',
  'Deplorable · Gratis',
  'Miserable · 1 pp',
  'Pobre · 2 pp',
  'Modesto · 1 po',
  'Cómodo · 2 po',
  'Lujoso · 4 po',
  'Aristocrático · 10 po',
];

/// El mensajero cobra «1 o 2 pc por kilómetro» en español: es la conversión de
/// los 2 pc por milla del original, la unidad que usa el catálogo.
const _tablaAsalariados = [
  'Asalariados',
  'Servicio · Remuneración',
  'Asalariado cualificado · 2 po al día',
  'Asalariado no cualificado · 2 pp al día',
  'Mensajero · 2 pc por milla',
];

const _tablaConjuros = [
  'Servicios de lanzamiento de conjuros',
  'Nivel del conjuro · Disponibilidad · Remuneración',
  'Truco · Aldea, pueblo o ciudad · 30 po',
  '1 · Aldea, pueblo o ciudad · 50 po',
  '2 · Aldea, pueblo o ciudad · 200 po',
  '3 · Solo pueblo o ciudad · 300 po',
  '4–5 · Solo pueblo o ciudad · 2000 po',
  '6–8 · Solo ciudad · 20 000 po',
  '9 · Solo ciudad · 100 000 po',
];

const _tablaPergaminos = [
  'Costes de pergaminos de conjuro',
  'Nivel del conjuro · Tiempo · Coste',
  'Truco · 1 día · 15 po',
  '1 · 1 día · 25 po',
  '2 · 3 días · 100 po',
  '3 · 5 días · 150 po',
  '4 · 10 días · 1000 po',
  '5 · 25 días · 1500 po',
  '6 · 40 días · 10 000 po',
  '7 · 50 días · 12 500 po',
  '8 · 60 días · 15 000 po',
  '9 · 120 días · 50 000 po',
];

const _tablaHerramientas = [
  'Herramientas para objetos mágicos',
  'Categoría de objetos · Herramienta necesaria',
  'Anillo · Herramientas de joyero',
  'Armadura · Herramientas de curtidor, herramientas de herrero o '
      'herramientas de tejedor, en función del tipo de armadura, según se '
      'indique en la descripción de las herramientas',
  'Arma · Herramientas de curtidor, herramientas de ebanista o herramientas '
      'de herrero, en función del tipo de arma, según se indique en la '
      'descripción de las herramientas',
  'Bastón · Herramientas de ebanista',
  'Objeto maravilloso · Herramientas de manitas o la herramienta necesaria '
      'para crear el objeto no mágico en el que se basa el objeto mágico',
  'Pergamino · Suministros de calígrafo',
  'Poción · Suministros de alquimista o útiles de herborista',
  'Vara · Herramientas de ebanista',
  'Varita · Herramientas de ebanista',
];

const _tablaFabricacion = [
  'Tiempo y precio de fabricación de objetos mágicos',
  'Rareza del objeto · Tiempo · Precio',
  'Común · 5 días · 50 po',
  'Infrecuente · 10 días · 200 po',
  'Raro · 50 días · 2000 po',
  'Muy raro · 125 días · 20 000 po',
  'Legendario · 250 días · 100 000 po',
  'El tiempo y el precio se reducen a la mitad si es un objeto consumible '
      'distinto a un pergamino de conjuro, cuyo tiempo y coste de fabricación '
      'se indican en el capítulo “Equipo”.',
];

const _tablaAlineamiento = [
  'Alineamiento del objeto consciente',
  '1d100 · Alineamiento',
  '01–15 · Legal bueno',
  '16–35 · Neutral bueno',
  '36–50 · Caótico bueno',
  '51–63 · Legal neutral',
  '64–73 · Neutral',
  '74–85 · Caótico neutral',
  '86–89 · Legal malvado',
  '90–96 · Neutral malvado',
  '97–00 · Caótico malvado',
];

const _tablaComunicacion = [
  'Comunicación del objeto consciente',
  '1d10 · Comunicación',
  '1–6 · El objeto se comunica transmitiendo emociones a la criatura que lo '
      'lleva o empuña.',
  '7–9 · El objeto habla uno o más idiomas.',
  '10 · El objeto habla uno o más idiomas. Además, puede comunicarse '
      'telepáticamente con cualquier criatura que lo lleve o empuñe.',
];

const _tablaSentidos = [
  'Sentidos del objeto consciente',
  '1d4 · Sentidos',
  '1 · Oído y visión estándar hasta 30 pies.',
  '2 · Oído y visión estándar hasta 60 pies.',
  '3 · Oído y visión estándar hasta 120 pies.',
  '4 · Oído y visión en la oscuridad hasta 120 pies.',
];

const _tablaProposito = [
  'Propósito especial del objeto consciente',
  '1d10 · Propósito especial',
  '1 · Alineado. El objeto quiere derrotar o destruir a aquellos de '
      'alineamiento diametralmente opuesto. Un objeto de este tipo nunca es '
      'neutral.',
  '2 · Buscador de alma gemela. El objeto busca otro objeto mágico '
      'consciente; por ejemplo, uno similar a él.',
  '3 · Buscador de conocimiento. El objeto anhela conocimientos o está '
      'decidido a resolver un misterio, desvelar un secreto o descifrar una '
      'enigmática profecía.',
  '4 · Buscador de gloria. El objeto quiere ser conocido como el mejor '
      'objeto mágico del mundo, por lo que buscará la fama y notoriedad de '
      'quien lo porte.',
  '5 · Buscador del creador. El objeto busca a su creador y quiere saber por '
      'qué lo creó.',
  '6 · Buscador del destino. El objeto está convencido de que tanto él como '
      'quien lo posee tendrán papeles clave en sucesos futuros.',
  '7 · Destructor. El objeto ansía la destrucción e incita a su usuario a '
      'luchar de forma arbitraria.',
  '8 · Perdición. El objeto busca destruir o derrotar criaturas de un cierto '
      'tipo, como autómatas, infernales o muertos vivientes.',
  '9 · Protector. El objeto quiere defender a un tipo de criatura en '
      'particular, como elfos u hombres lobo.',
  '10 · Templario. El objeto quiere defender a los siervos e intereses de '
      'una deidad concreta.',
];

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
const _cortadas = [
  ('carca jeante', 'carcajeante'),
  // Un renglón que termina en comilla o paréntesis que abre.
  ('“ ', '“'),
  ('( ', '('),
];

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
  'Abarcan el alojamiento',
  'Podrías exponerte',
  'Para ello, deben usar',
  'Por cada día de inscripción',
  'Si un pergamino requiere varios días',
  'Para crear otros objetos mágicos',
  'Otros tipos de objetos también',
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

Future<List<String>> _paginas(int desde, int hasta) async {
  final result = await Process.run(
    _pdftotext,
    ['-raw', '-enc', 'UTF-8', '-f', '$desde', '-l', '$hasta', _pdfPath, '-'],
    stdoutEncoding: utf8,
  );
  if (result.exitCode != 0) _fallar('pdftotext falló: ${result.stderr}');
  // El capítulo de equipo corta palabras con un guion de no separación.
  return pdfLines(
    (result.stdout as String).replaceAll(RegExp('\u2011\r?\n'), ''),
  );
}

/// La prosa que va desde el renglón que empieza con [desde] hasta el que es
/// exactamente [hasta], sin incluirlo.
String _tramo(List<String> lines, String desde, String hasta) {
  final i = lines.indexWhere((l) => l.startsWith(desde));
  final j = i < 0 ? -1 : lines.indexOf(hasta, i + 1);
  if (j < 0) _fallar('No se encontró el tramo «$desde» – «$hasta»');
  return _texto(lines.sublist(i, j));
}

/// Los servicios (p. 110–111), la fabricación (p. 112–113 y 226) y los objetos
/// conscientes (p. 226–228).
Future<
    ({
      List<Map<String, dynamic>> services,
      List<Map<String, dynamic>> toolbox
    })> _equipoYObjetos() async {
  final equipo = await _paginas(110, 113);
  final magia = await _paginas(226, 228);

  Map<String, dynamic> entrada(
    String kind,
    String name,
    List<String> description, [
    List<(String, String)> sections = const [],
  ]) =>
      {
        'id': _id(name),
        'kind': kind,
        'name': name,
        'source': 'srd_2024',
        'description': description.join('\n'),
        if (sections.isNotEmpty)
          'sections': [
            for (final (title, text) in sections)
              {'title': title, 'text': text},
          ],
      };

  const niveles = [
    ('Deplorable', 'Deplorable (gratis)'),
    ('Miserable', 'Miserable (1 pp al día)'),
    ('Pobre', 'Pobre (2 pp al día)'),
    ('Modesto', 'Modesto (1 po al día)'),
    ('Cómodo', 'Cómodo (2 po al día)'),
    ('Lujoso', 'Lujoso (4 po al día)'),
    ('Aristocrático', 'Aristocrático (10 po al día)'),
  ];
  final services = [
    entrada(
      'lifestyle',
      'Nivel de vida',
      [
        _tramo(equipo, 'Los gastos relativos', niveles.first.$2),
        ..._tablaNiveles,
      ],
      [
        for (var i = 0; i < niveles.length; i++)
          (
            niveles[i].$1,
            // El primer renglón del tramo es el título del nivel.
            _tramo(
              equipo.sublist(equipo.indexOf(niveles[i].$2) + 1),
              '',
              i + 1 < niveles.length ? niveles[i + 1].$2 : 'Comida, bebida',
            ),
          ),
      ],
    ),
    entrada('lodging', 'Comida, bebida y alojamiento', [
      _tramo(equipo, 'La tabla “Comida, bebida', _tablaComida.first),
      ..._tablaComida,
    ]),
    entrada('hirelings', 'Asalariados', [
      _tramo(equipo, 'Los asalariados cualificados', 'Asalariados'),
      ..._tablaAsalariados,
    ]),
    entrada('spellcasting', 'Servicios de lanzamiento de conjuros', [
      _tramo(equipo, 'La mayoría de poblaciones', _tablaConjuros.first),
      ..._tablaConjuros,
    ]),
  ];

  /// Un apartado con su título como rótulo del primer párrafo.
  String apartado(
    List<String> lines,
    String titulo,
    String desde,
    String hasta,
  ) =>
      '$titulo. ${_tramo(lines, desde, hasta)}';

  final toolbox = [
    entrada(
      'crafting',
      'Fabricación',
      // El libro no tiene una introducción común: son cuatro secciones.
      [],
      [
        (
          'Fabricar objetos no mágicos',
          [
            _tramo(equipo, 'Para fabricar un objeto no mágico', 'Herramientas'),
            apartado(equipo, 'Herramientas', 'La sección “Herramientas”',
                'Materias primas'),
            apartado(
                equipo, 'Materias primas', 'Para crear un objeto se', 'Tiempo'),
            apartado(equipo, 'Tiempo', 'Para determinar cuántos días',
                'Elaborar pociones'),
          ].join('\n'),
        ),
        (
          'Elaborar pociones de curación',
          _tramo(equipo, 'Los personajes que tengan competencia',
              'Elaborar pergaminos'),
        ),
        (
          'Elaborar pergaminos de conjuro',
          [
            _tramo(equipo, 'Un lanzador de conjuros puede', 'Tiempo y coste'),
            apartado(equipo, 'Tiempo y coste', 'Preparar un pergamino',
                'Requisitos para inscribir'),
            apartado(equipo, 'Requisitos para inscribir',
                'Para elaborar un pergamino', 'Trucos'),
            apartado(equipo, 'Trucos', 'Si el conjuro inscrito',
                _tablaPergaminos.first),
            ..._tablaPergaminos,
          ].join('\n'),
        ),
        (
          'Fabricar objetos mágicos',
          [
            _tramo(magia, 'El capítulo “Equipo” contiene',
                'Competencia en Conocimiento'),
            apartado(magia, 'Competencia en Conocimiento arcano',
                'Para fabricar un objeto mágico, tus', 'Herramientas'),
            apartado(magia, 'Herramientas', 'La tabla “Herramientas',
                _tablaHerramientas.first),
            ..._tablaHerramientas,
            apartado(magia, 'Conjuros', 'Si un objeto mágico permite',
                'Tiempo y precio'),
            apartado(
                magia,
                'Tiempo y precio',
                'Fabricar un objeto mágico conlleva',
                'Tiempo y precio de fabricación de objetos'),
            ..._tablaFabricacion,
          ].join('\n'),
        ),
      ],
    ),
    entrada(
      'sentient',
      'Objetos mágicos conscientes',
      [
        _tramo(magia, 'Algunos objetos mágicos tienen consciencia',
            'Atributos de objetos mágicos'),
        _tramo(magia, 'Cuando decidas hacer consciente', 'Características'),
      ],
      [
        (
          'Características',
          _tramo(magia, 'Un objeto mágico consciente tiene puntuaciones',
              'Alineamiento'),
        ),
        (
          'Alineamiento',
          [
            _tramo(magia, 'Un objeto mágico consciente posee', 'Comunicación'),
            ..._tablaAlineamiento,
          ].join('\n'),
        ),
        (
          'Comunicación',
          [
            _tramo(magia, 'Un objeto consciente se comunica', 'Sentidos'),
            ..._tablaComunicacion,
          ].join('\n'),
        ),
        (
          'Sentidos',
          [
            _tramo(magia, 'Un objeto consciente puede apreciar',
                'Propósito especial'),
            ..._tablaSentidos,
          ].join('\n'),
        ),
        (
          'Propósito especial',
          [
            _tramo(magia, 'Puedes darle a un objeto consciente',
                _tablaAlineamiento.first),
            ..._tablaProposito,
          ].join('\n'),
        ),
        (
          'Conflicto',
          // El Códice marca como rótulo hasta cuatro palabras.
          _tramo(magia, 'Cuando el portador de un objeto consciente',
                  'Objetos mágicos de la A')
              .replaceFirst('Hora de cambiar de manos.', 'Cambio de manos.'),
        ),
      ],
    ),
  ];
  return (services: services, toolbox: toolbox);
}

Future<void> main() async {
  final lines = await _paginas(212, 221);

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

  final extra = await _equipoYObjetos();
  entries.addAll(extra.toolbox);

  const encoder = JsonEncoder.withIndent('  ');
  File(_services).writeAsStringSync('${encoder.convert(extra.services)}\n');
  File(_toolbox).writeAsStringSync('${encoder.convert(entries)}\n');

  final file = File(_items);
  final items = (jsonDecode(file.readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  final comidas = [
    for (final (id, name, costCp) in _comidas)
      <String, dynamic>{
        'id': id,
        'name': name,
        'source': 'srd_2024',
        'category': 'gear',
        'weight': 0.0,
        'costCp': costCp,
      },
  ];
  for (final item in [...poisons, ...comidas]) {
    final id = item['id'] as String;
    final at = items.indexWhere((i) => i['id'] == id);
    if (at >= 0) {
      items[at] = item;
      continue;
    }
    // El archivo va ordenado por id.
    final next = items.indexWhere((i) => (i['id'] as String).compareTo(id) > 0);
    items.insert(next < 0 ? items.length : next, item);
  }
  file.writeAsStringSync('${encoder.convert(items)}\n');
  stdout.writeln(
    '${entries.length} entradas, ${extra.services.length} servicios, '
    '${poisons.length} venenos, ${comidas.length} comidas y bebidas',
  );
}
