// Repone las tablas de los objetos mágicos en `magic_items.json`.
//
//     dart tool/apply_magic_item_tables.dart
//
// `extract_magic_item_text.dart` lee el PDF con `pdftotext -raw`, que pierde
// las columnas: dos mitades de una tabla quedan mezcladas en cada renglón, o
// la tabla entera en uno solo. Acá cada tabla va escrita a partir del SRD
// 5.2.1 en español, en la forma que dibuja el Códice: una línea de encabezado
// y una por fila, con las columnas separadas por « · », y el título (si tiene)
// solo en la línea de antes. Las tablas que el libro imprime en dos mitades
// van como una sola.
//
// Parchea, no genera. Va después de `apply_magic_item_bases.dart` y antes de
// `apply_voseo.dart`; los extremos de cada tramo son texto que el voseo no
// cambia, así que sirve igual antes y después. Es idempotente: una tabla que
// ya está no se toca, y si falta el tramo roto que espera, aborta.

import 'dart:convert';
import 'dart:io';

const _catalog = 'lib/assets/srd_2024/magic_items.json';

/// Por id de objeto: dónde empieza y dónde termina cada tramo roto (los dos
/// incluidos) y la tabla que lo reemplaza.
const _tablas = <String, List<(String, String, String)>>{
  'alfombra-voladora': [
    (
      '1d100 Tamaño',
      '800 libras 30 pies',
      r'''
1d100 · Tamaño · Capacidad · Velocidad volando
01–20 · 3 pies × 5 pies · 200 libras · 80 pies
21–55 · 4 pies × 6 pies · 400 libras · 60 pies
56–80 · 5 pies × 7 pies · 600 libras · 40 pies
81–00 · 6 pies × 9 pies · 800 libras · 30 pies'''
    ),
  ],
  'amuleto-de-los-planos': [
    (
      '1d100 Destino',
      'en el Plano Astral.',
      r'''
1d100 · Destino
01–60 · Un sitio al azar en el plano de existencia nombrado.
61–70 · Un sitio al azar en un Plano Interior, que se determina tirando 1d6: si sale un 1, el Plano de la Tierra; si sale un 2, el Plano del Agua; si sale un 3, el Plano del Aire; si sale un 4, el Plano del Fuego; si sale un 5, los Parajes Feéricos; si sale un 6, el Páramo Sombrío.
71–80 · Un sitio al azar en un Plano Exterior, que se determina tirando 1d8: si sale un 1, Arbórea; si sale un 2, Arcadia; si sale un 3, Bitopía; si sale un 4, Elíseo; si sale un 5, Mechanus; si sale un 6, el Monte Celestia; si sale un 7, las Tierras de las Bestias; si sale un 8, Ysgard.
81–90 · Un sitio al azar en un Plano Exterior, que se determina tirando 1d8: si sale un 1, el Abismo; si sale un 2, Aqueronte; si sale un 3, Carceri; si sale un 4; Gehenna; si sale un 5, Hades; si sale un 6, Limbo; si sale un 7, los Nueve Infiernos; si sale un 8, Pandemónium.
91–00 · Un sitio al azar en el Plano Astral.'''
    ),
  ],
  'anillo-de-comandar-elementales': [
    (
      'Plano Conjuros (cargas)',
      'terremoto (5 cargas)',
      r'''
Plano · Conjuros (cargas)
Agua · Caminar sobre el agua (2 cargas), crear o destruir agua (1 carga), muro de hielo (3 cargas), tormenta de hielo (2 cargas), tsunami (5 cargas)
Aire · Caída de pluma (0 cargas), muro de viento (1 carga), ráfaga de viento (2 cargas), relámpago en cadena (3 cargas)
Fuego · Bola de fuego (2 cargas), manos ardientes (1 carga), muro de fuego (3 cargas), tormenta de fuego (4 cargas)
Tierra · Moldear la piedra (2 cargas), muro de piedra (3 cargas), piel pétrea (3 cargas), terremoto (5 cargas)'''
    ),
  ],
  'anillo-de-estrellas-fugaces': [
    (
      'Cantidad de esferas Daño',
      '4 2d4',
      r'''
Cantidad de esferas · Daño de relámpago
1 · 4d12
2 · 5d4
3 · 2d6
4 · 2d4'''
    ),
  ],
  'anillo-de-resistencia': [
    (
      '1d10 Tipo de daño',
      '10 Veneno Amatista',
      r'''
1d10 · Tipo de daño · Piedra preciosa
1 · Ácido · Perla
2 · Frío · Turmalina
3 · Fuego · Granate
4 · Fuerza · Zafiro
5 · Necrótico · Azabache
6 · Psíquico · Jade
7 · Radiante · Topacio
8 · Relámpago · Citrino
9 · Trueno · Espinela
10 · Veneno · Amatista'''
    ),
  ],
  'aparato-del-crustaceo': [
    (
      'Palancas del aparato del crustáceo Palanca',
      'La escotilla trasera se cierra.',
      r'''
Palancas del aparato del crustáceo
Palanca · Subida · Bajada
1 · Las patas se extienden, lo que permite que el aparato camine y nade. · Las patas se retraen, lo que reduce la velocidad y la velocidad nadando del aparato a 0 e impide que se beneficie de ningún bonificador a su velocidad.
2 · La persiana de la ventana delantera se abre. · La persiana de la ventana delantera se cierra.
3 · Las persianas de las ventanas laterales se abren (dos por lado). · Las persianas de las ventanas laterales se cierran (dos por lado).
4 · Se extienden dos pinzas desde la parte delantera del aparato. · Las pinzas se retraen.
5 · Cada pinza extendida lleva a cabo el siguiente ataque cuerpo a cuerpo: +8 a acertar, alcance 5 pies. Acierto: 7 (2d6) de daño contundente. · Cada pinza extendida lleva a cabo el siguiente ataque cuerpo a cuerpo: +8 a acertar, alcance 5 pies. Acierto: el objetivo tendrá el estado de agarrado (CD 15 para escapar).
6 · Si las patas están extendidas, el aparato camina o nada hacia delante. · Si las patas están extendidas, el aparato camina o nada hacia atrás.
7 · Si las patas están extendidas, el aparato gira 90 grados a la izquierda. · Si las patas están extendidas, el aparato gira 90 grados a la derecha.
8 · Unas linternas con forma de ojo emiten luz brillante en un radio de 30 pies y luz tenue 30 pies más allá. · La luz se apaga.
9 · El aparato desciende hasta 20 pies en un medio líquido. · El aparato asciende hasta 20 pies en un medio líquido.
10 · La escotilla trasera se abre. · La escotilla trasera se cierra.'''
    ),
  ],
  'armadura-de-resistencia': [
    (
      '1d10 Tipo de daño',
      '10 Veneno',
      r'''
1d10 · Tipo de daño
1 · Ácido
2 · Frío
3 · Fuego
4 · Fuerza
5 · Necrótico
6 · Psíquico
7 · Radiante
8 · Relámpago
9 · Trueno
10 · Veneno'''
    ),
  ],
  'baraja-de-ilusiones': [
    (
      'Baraja de ilusiones\n1d100',
      'El dueño de la baraja',
      r'''
Baraja de ilusiones
1d100 · Ilusión*
01–03 · Archimago
04–06 · Asesino
07–09 · Basilisco
10–12 · Berserker
13–15 · Caballero
16–18 · Capitán bandido
19–21 · Dragón rojo adulto
22–24 · Druida
25–27 · Erinia
28–30 · Ettin
31–33 · Gigante de escarcha
34–36 · Gigante de fuego
37–39 · Gigante de las colinas
40–42 · Gigante de las nubes
43–45 · Gólem de hierro
46–48 · Guerrero gnoll
49–51 · Guerrero goblin
52–54 · Guerrero hobgoblin
55–57 · Guerrero kobold
58–60 · Guerrero osgo
61–63 · Guerrero veterano
64–66 · Guiverno
67–69 · Íncubo
70–72 · Liche
73–75 · Medusa
76–78 · Naga guardiana
79–81 · Ogro
82–84 · Oni
85–87 · Sacerdote
88–90 · Saga de la noche
91–93 · Súcubo
94–96 · Troll
97–00 · El dueño de la baraja'''
    ),
  ],
  'baraja-misteriosa': [
    (
      'Baraja misteriosa 1d100',
      '93–00 96–00 Trono',
      r'''
Baraja misteriosa
1d100 (baraja de 13 cartas) · 1d100 (baraja de 22 cartas) · Carta
01–08 · 01–05 · Bufón
09–16 · 06–10 · Caballero
— · 11–14 · Calabozo
17–24 · 15–18 · Calavera
25–32 · 19–22 · Canalla
— · 23–27 · Cometa
33–36 · 28–31 · El Vacío
— · 32–36 · Equilibrio
— · 37–41 · Erudito
37–44 · 42–46 · Estrella
45–52 · 47–50 · Euríale
— · 51–54 · Garras
— · 55–59 · Gema
— · 60–64 · Hados
53–60 · 65–68 · Llamas
61–68 · 69–73 · Llave
— · 74–77 · Loco
69–76 · 78–82 · Luna
— · 83–86 · Rompecabezas
77–84 · 87–90 · Ruina
85–92 · 91–95 · Sol
93–00 · 96–00 · Trono'''
    ),
    (
      'MOD. SALV.',
      'Car 16 +3 +3',
      r'''
Característica · Puntuación · Mod. · Salv.
Fue · 16 · +3 · +3
Des · 16 · +3 · +3
Con · 16 · +3 · +3
Int · 16 · +3 · +3
Sab · 16 · +3 · +3
Car · 16 · +3 · +3'''
    ),
  ],
  'baston-de-curacion': [
    (
      'Conjuro Coste en cargas',
      'Restablecimiento menor 2',
      r'''
Conjuro · Coste en cargas
Curar heridas · 1 carga por nivel del conjuro (máximo 4 para un conjuro de nivel 4)
Curar heridas en masa · 5
Restablecimiento menor · 2'''
    ),
  ],
  'baston-de-enjambre-de-insectos': [
    (
      'Conjuro Coste en cargas',
      'Plaga de insectos 5',
      r'''
Conjuro · Coste en cargas
Insecto gigante · 4
Plaga de insectos · 5'''
    ),
  ],
  'baston-de-escarcha': [
    (
      'Conjuro Coste en cargas',
      'Tormenta de hielo 4',
      r'''
Conjuro · Coste en cargas
Cono de frío · 5
Muro de hielo · 4
Nube de oscurecimiento · 1
Tormenta de hielo · 4'''
    ),
  ],
  'baston-de-fuego': [
    (
      'Conjuro Coste en cargas',
      'Manos ardientes 1',
      r'''
Conjuro · Coste en cargas
Bola de fuego · 3
Manos ardientes · 1
Muro de fuego · 4'''
    ),
  ],
  'baston-de-los-bosques': [
    (
      'Conjuro Coste en cargas',
      'Piel robliza 2',
      r'''
Conjuro · Coste en cargas
Despertar · 5
Encantar animal · 1
Hablar con las plantas · 3
Hablar con los animales · 1
Localizar animales o plantas · 2
Muro de espinas · 6
Pasar sin rastro · 2
Piel robliza · 2'''
    ),
  ],
  'baston-de-los-magos': [
    (
      'Conjuro Coste en cargas',
      'Tormenta de hielo 4',
      r'''
Conjuro · Coste en cargas
Abrir · 2
Agrandar/reducir · 0
Bola de fuego (versión de nivel 7) · 7
Cerradura arcana · 0
Conjurar elemental · 7
Desplazamiento entre planos · 7
Detectar magia · 0
Disipar magia · 3
Esfera de llamas · 2
Invisibilidad · 2
Luz · 0
Mano de mago · 0
Muro de fuego · 4
Pasamuros · 5
Protección contra el bien y el mal · 0
Relámpago (versión de nivel 7) · 7
Telaraña · 2
Telequinesis · 5
Tormenta de hielo · 4'''
    ),
  ],
  'baston-de-poder': [
    (
      'Conjuro Coste en cargas',
      'Relámpago (versión de nivel 5) 5',
      r'''
Conjuro · Coste en cargas
Bola de fuego (versión de nivel 5) · 5
Cono de frío · 5
Globo de invulnerabilidad · 6
Inmovilizar monstruo · 5
Levitar · 2
Muro de fuerza · 5
Proyectil mágico · 1
Rayo debilitador · 1
Relámpago (versión de nivel 5) · 5'''
    ),
  ],
  'bolsa-de-judias': [
    (
      '1d100 Efecto',
      'o a otro plano de existencia.',
      r'''
1d100 · Efecto
01 · Brotan 5d4 hongos venenosos. Si una criatura come un hongo, tirá un dado. Si el resultado es impar, la criatura deberá superar una tirada de salvación de Constitución con CD 15 o recibirá 5d6 de daño de veneno y tendrá el estado de envenenada durante 1 hora. Si el resultado es par, la criatura obtendrá 5d6 puntos de golpe temporales que durarán 1 hora.
02–10 · Un géiser emerge del suelo y expulsa a borbotones agua, cerveza, mayonesa, té, vinagre, vino o aceite (a elección de tu DM). El chorro tiene una altura de 30 pies y dura 1d4 minutos.
11–20 · Un ent brota del suelo. Tirá cualquier dado. Si el resultado es impar, el ent es caótico malvado. Si el resultado es par, el ent es caótico bueno.
21–30 · Aparece una estatua de piedra animada e inmóvil con tu apariencia y te amenaza verbalmente. Si la abandonás y otros se acercan, la estatua te describirá como el más vil de los villanos y mandará a los recién llegados a buscarte y atacarte. Si estás en el mismo plano de existencia que la estatua, sabrá donde estás. La estatua se volverá inanimada al cabo de 24 horas.
31–40 · Surge una hoguera de llamas verdes que arderá durante 24 horas o hasta que la apaguen.
41–50 · Del suelo brotan tres hongos chillones.
51–60 · De entre la tierra surgen 1d4 + 4 sapos de color rosa intenso. Cuando se toque a uno, este se transforma en un monstruo Grande o más pequeño a elección de tu DM que actúa según su alineamiento y naturaleza. El monstruo permanece durante 1 minuto y luego desaparece en una nube de humo rosa intenso.
61–70 · Un bulette hambriento sale excavando de la tierra y ataca.
71–80 · Crece un árbol frutal. Tiene 1d10 + 20 frutas, de las cuales 1d8 se comportan como pociones determinadas al azar. El árbol se desvanece tras 1 hora. La fruta recogida permanece y conserva la magia durante 30 días.
81–90 · Aparece un nido con 1d4 + 3 huevos de los colores del arcoíris. Cualquier criatura que se coma uno de estos huevos hace una tirada de salvación de Constitución con CD 20. Si la supera, aumentará su puntuación de característica más baja en 1 de forma permanente (se elegirá al azar la puntuación si hay varias puntuaciones que empatan como la más baja). Si la falla, la criatura recibirá 10d6 de daño de fuerza debido a una explosión interna.
91–95 · Una pirámide con una base cuadrada de 60 pies de lado emerge del suelo. Dentro hay un mausoleo con una momia, un señor de las momias u otro muerto viviente a elección de tu DM. El sarcófago contiene tesoros a elección de tu DM.
96–00 · Brota un tallo de judías gigante que crece hasta la altura que decida tu DM, que también elige adónde conduce la parte superior. Por ejemplo, podría dar a un hermoso mirador, al castillo de un gigante de las nubes o a otro plano de existencia.'''
    ),
  ],
  'bolsa-de-trucos': [
    (
      'Bolsa de trucos gris',
      '4 Pico de hacha 8 Tigre',
      r'''
Bolsa de trucos gris
1d8 · Criatura
1 · Comadreja
2 · Rata gigante
3 · Tejón
4 · Jabalí
5 · Pantera
6 · Tejón gigante
7 · Lobo terrible
8 · Alce gigante
Bolsa de trucos rojiza
1d8 · Criatura
1 · Rata
2 · Búho
3 · Mastín
4 · Cabra
5 · Cabra gigante
6 · Jabalí gigante
7 · León
8 · Oso pardo
Bolsa de trucos marrón
1d8 · Criatura
1 · Chacal
2 · Simio
3 · Babuino
4 · Pico de hacha
5 · Oso negro
6 · Comadreja gigante
7 · Hiena gigante
8 · Tigre'''
    ),
  ],
  'botella-de-ifrit': [
    (
      '1d10 Efecto',
      'después de 1 hora y la botella perderá su magia.',
      r'''
1d10 · Efecto
1 · El ifrit te ataca. Tras luchar durante 5 asaltos, el ifrit desaparecerá y la botella perderá su magia.
2–9 · El ifrit entiende tus idiomas y obedece tus órdenes durante 1 hora, tras lo cual volverá a la botella y un nuevo tapón le impedirá salir. El tapón no se puede quitar durante 24 horas. Las dos siguientes veces que se abra la botella, ocurrirá el mismo efecto. Si la botella se abre una cuarta vez, el ifrit se escapará y desaparecerá, y la botella perderá su magia.
10 · El ifrit entiende tus idiomas y puede lanzar deseo una vez para vos. Desaparecerá cuando conceda el deseo o después de 1 hora y la botella perderá su magia.'''
    ),
  ],
  'cinturon-de-fuerza-de-gigante': [
    (
      'Cinturón Fue Rareza',
      '(tormentas)\n29 Legendario',
      r'''
Cinturón · Fue · Rareza
Cinturón de fuerza de gigante (colinas) · 21 · Raro
Cinturón de fuerza de gigante (escarcha o piedra) · 23 · Muy raro
Cinturón de fuerza de gigante (fuego) · 25 · Muy raro
Cinturón de fuerza de gigante (nubes) · 27 · Legendario
Cinturón de fuerza de gigante (tormentas) · 29 · Legendario'''
    ),
  ],
  'collar-de-plegarias': [
    (
      '1d20 Cuenta Conjuro',
      'Guardián de la fe',
      r'''
1d20 · Cuenta · Conjuro
1–2 · Cuenta castigadora · Castigo brillante
3–8 · Cuenta curativa · Curar heridas (versión de nivel 2)
9–14 · Cuenta de bendición · Bendición
15 · Cuenta de caminar vientos · Viajar con el viento
16–19 · Cuenta de favor · Restablecimiento mayor
20 · Cuenta invocadora · Guardián de la fe'''
    ),
  ],
  'cota-de-escamas-de-dragon': [
    (
      'Dragón Resistencia Dragón',
      'Verde Veneno',
      r'''
Dragón · Resistencia
Azul · Relámpago
Blanco · Frío
Bronce · Relámpago
Cobre · Ácido
Negro · Ácido
Oro · Fuego
Oropel · Fuego
Plata · Frío
Rojo · Fuego
Verde · Veneno'''
    ),
  ],
  'cubo-de-fuerza': [
    (
      'Caras del cubo de fuerza Conjuro',
      'Muro de fuerza 5',
      r'''
Caras del cubo de fuerza
Conjuro · Coste en cargas
Armadura de mago · 1
Escudo · 1
Pequeña choza · 3
Esfera elástica · 4
Sanctasanctórum privado · 4
Muro de fuerza · 5'''
    ),
  ],
  'cuerno-del-valhalla': [
    (
      '1d100 Tipo de cuerno',
      'todas las armas marciales',
      r'''
1d100 · Tipo de cuerno · Espíritus · Requisito
01–40 · Plata · 2 · Ninguno
41–75 · Latón · 3 · Competencia con todas las armas sencillas
76–90 · Bronce · 4 · Entrenamiento con todas las armaduras medias
91–00 · Hierro · 5 · Competencia con todas las armas marciales'''
    ),
  ],
  'esfera-de-aniquilacion': [
    (
      '1d100 Resultado',
      'a un plano de existencia aleatorio.',
      r'''
1d100 · Resultado
01–50 · La esfera se destruye.
51–85 · La esfera atraviesa el portal o entra en el espacio extradimensional.
86–00 · Una grieta en el espacio envía la esfera y a todas las criaturas y objetos que se encuentren a 180 pies o menos de ella a un plano de existencia aleatorio.'''
    ),
  ],
  'ficha-de-pluma': [
    (
      'Fichas de pluma\n1d100',
      '86–00 Pájaro Rara',
      r'''
Fichas de pluma
1d100 · Símbolo · Rareza
01–15 · Abanico · Infrecuente
16–35 · Ancla · Infrecuente
36–60 · Árbol · Infrecuente
61–75 · Bote cisne · Rara
76–85 · Látigo · Rara
86–00 · Pájaro · Rara'''
    ),
  ],
  'gema-elemental': [
    (
      'Gema Elemental invocado',
      'Elemental de aire',
      r'''
Gema · Elemental invocado
Corindón rojo · Elemental de fuego
Diamante amarillo · Elemental de tierra
Esmeralda · Elemental de agua
Zafiro azul · Elemental de aire'''
    ),
  ],
  'manual-de-golems': [
    (
      '1d20 Gólem Tiempo Precio',
      '90 días 80 000 po',
      r'''
1d20 · Gólem · Tiempo · Precio
1–5 · Gólem de arcilla · 30 días · 65 000 po
6–17 · Gólem de carne · 60 días · 50 000 po
18 · Gólem de hierro · 120 días · 100 000 po
19–20 · Gólem de piedra · 90 días · 80 000 po'''
    ),
  ],
  'municion-asesina': [
    (
      '1d100 Tipo de criatura',
      '96–00 Plantas',
      r'''
1d100 · Tipo de criatura
01–10 · Aberraciones
11–15 · Autómatas
16–20 · Bestias
21–25 · Celestiales
26–30 · Cienos
31–40 · Dragones
41–50 · Elementales
51–60 · Feéricos
61–65 · Gigantes
66–70 · Humanoides
71–80 · Infernales
81–85 · Monstruosidades
86–95 · Muertos vivientes
96–00 · Plantas'''
    ),
  ],
  'orbe-dragontino': [
    (
      'Conjuro Coste en cargas',
      'Luz del día 1',
      r'''
Conjuro · Coste en cargas
Curar heridas (versión de nivel 9) · 4
Detectar magia · 0
Escudriñar (CD de salvación 18) · 3
Guarda contra la muerte · 2
Luz del día · 1'''
    ),
  ],
  'pergamino-de-conjuro': [
    (
      'Nivel del conjuro Rareza',
      '9 Legendario 19 +11',
      r'''
Nivel del conjuro · Rareza · CD de salvación · Bonificador de ataque
Truco · Común · 13 · +5
1 · Común · 13 · +5
2 · Infrecuente · 13 · +5
3 · Infrecuente · 15 · +7
4 · Raro · 15 · +7
5 · Raro · 17 · +9
6 · Muy raro · 17 · +9
7 · Muy raro · 18 · +10
8 · Muy raro · 18 · +10
9 · Legendario · 19 · +11'''
    ),
  ],
  'pocion-de-fuerza-de-gigante': [
    (
      'Poción Fue Rareza',
      '29 Legendaria',
      r'''
Poción · Fue · Rareza
Poción de fuerza de gigante (colinas) · 21 · Infrecuente
Poción de fuerza de gigante (escarcha o piedra) · 23 · Rara
Poción de fuerza de gigante (fuego) · 25 · Rara
Poción de fuerza de gigante (nubes) · 27 · Muy rara
Poción de fuerza de gigante (tormentas) · 29 · Legendaria'''
    ),
  ],
  'pocion-de-resistencia': [
    (
      '1d10 Tipo de daño',
      '10 Veneno',
      r'''
1d10 · Tipo de daño
1 · Ácido
2 · Frío
3 · Fuego
4 · Fuerza
5 · Necrótico
6 · Psíquico
7 · Radiante
8 · Relámpago
9 · Trueno
10 · Veneno'''
    ),
  ],
  'pociones-de-curacion': [
    (
      'Poción PG recuperados',
      '10d4 + 20 Muy rara',
      r'''
Poción · PG recuperados · Rareza
Poción de curación · 2d4 + 2 · Común
Poción de curación (mayor) · 4d4 + 4 · Infrecuente
Poción de curación (superior) · 8d4 + 8 · Rara
Poción de curación (suprema) · 10d4 + 20 · Muy rara'''
    ),
  ],
  'sombrero-de-multiples-conjuros': [
    (
      '1d100 Efecto',
      'si no se consume o destruye antes.',
      r'''
1d100 · Efecto
01–50 · Lanzás un conjuro aleatorio que determinás tirando 1d10: si el resultado es 1, agrandar/reducir (efecto de agrandar); si es 2, agrandar/reducir (efecto de reducir); si es 3, bola de fuego; si es 4, fuego feérico; si es 5, fuerza fantasmal; si es 6, invisibilidad (sobre vos); si es 7, nube apestosa; si es 8, polimorfar; si es 9, ráfaga de viento; si es 10, relámpago.
51–55 · Creerás que ha sucedido algo asombroso y tendrás el estado de aturdido hasta el final de tu siguiente turno.
56–60 · Un enjambre inofensivo de mariposas llena un cubo de 10 pies de lado a 30 pies o menos de vos. El enjambre se dispersa pasado 1 minuto.
61–65 · Sacás un objeto no mágico del sombrero. Tirá 1d4 para determinar el objeto: si el resultado es 1, un vial de ácido; si es 2, una antorcha encendida; si es 3, un frasco de fuego de alquimista; si es 4, una palanqueta.
66–70 · Sufrís unas “náuseas mágicas” y tenés el estado de envenenado durante 1 hora.
71–75 · Tenés el estado de petrificado hasta el final de tu siguiente turno.
76–80 · Sacás un objeto no mágico del sombrero. Tirá 1d4 para determinar el objeto: si el resultado es 1, una bolsa de abrojos; si es 2, una cuerda con un garfio de escalada atado en un extremo; si es 3, una daga; si es 4, una gema valorada en 50 po.
81–85 · Una criatura aparece en un espacio sin ocupar lo más cerca posible de vos. El animal no se encuentra bajo tu control, actúa con normalidad y desaparece tras 1 hora o cuando sus puntos de golpe se reduzcan a 0. Tirá 1d4 para determinar la criatura: si el resultado es 1, un camello; si es 2, un elefante; si es 3, una mula; si es 4, una serpiente constrictora.
86–90 · Un enjambre de murciélagos hostil surge del sombrero, ocupa tu espacio y te ataca.
91–95 · Un portal bidireccional y vertical de 10 pies de diámetro que conduce a otro plano de existencia se abre en un espacio sin ocupar a 30 pies o menos de vos y permanece abierto hasta el final de tu siguiente turno. Tu DM establece adónde lleva.
96–00 · Sacás un objeto mágico del sombrero. Tirá 1d6 para determinar la rareza del objeto: si el resultado es 1–3, común; si es 4–5, infrecuente; si es 6, raro. Tu DM elige el objeto, que desaparecerá tras 1 hora si no se consume o destruye antes.'''
    ),
  ],
  'tunica-de-objetos-utiles': [
    (
      '1d100 Parche',
      'Ariete portátil',
      r'''
1d100 · Parche
01–08 · Bolsa con 100 po
09–15 · Cofre de plata (1 pie de largo, 6 pulgadas de ancho y de alto) con un valor de 500 po
16–22 · Puerta de hierro (hasta 10 pies de ancho y 3 de alto, atrancada por el lado que elijas), que podés colocar en una abertura que esté a tu alcance; se adecuará al tamaño de la abertura y se instalará y afianzará ella sola
23–30 · 10 gemas con un valor de 100 po cada una
31–44 · Escalera de madera (24 pies de largo)
45–51 · Caballo de monta ensillado
52–59 · Pozo abierto (cubo de 10 pies de lado), que podés colocar en el suelo a 10 pies o menos de vos
60–68 · 4 pociones de curación
69–75 · Bote de remos (12 pies de largo)
76–83 · Pergamino de conjuro que contiene un conjuro de nivel 1, 2 o 3 (a tu elección)
84–90 · 2 mastines
91–96 · Ventana (2 pies por 4 pies, con una profundidad de hasta 2 pies), que podés colocar en una superficie vertical que esté a tu alcance
97–00 · Ariete portátil'''
    ),
  ],
  'varita-de-atadura': [
    (
      'Conjuro Coste en cargas',
      'Inmovilizar persona 2',
      r'''
Conjuro · Coste en cargas
Inmovilizar monstruo · 5
Inmovilizar persona · 2'''
    ),
  ],
  'varita-de-las-maravillas': [
    (
      'Efectos de la varita de las maravillas\n1d100',
      'u otro efecto mágico similar.',
      r'''
Efectos de la varita de las maravillas
1d100 · Efecto
01–20 · Lanzás un conjuro que se origina en el punto elegido. Tirá 1d10 para determinar el conjuro: si el resultado es 1–2, bola de fuego; si es 3–4, fuego feérico; si es 5–6, nube apestosa; si es 7–8, oscuridad; si es 9–10, ralentizar.
21–25 · No sucede nada en el punto de origen elegido. En vez de eso, creerás que ha sucedido algo asombroso y tendrás el estado de aturdido hasta el principio de tu siguiente turno.
26–30 · Lanzás ráfaga de viento. La línea que crea el conjuro se extiende desde vos hacia el punto de origen elegido.
31–35 · No sucede nada en el punto de origen elegido. En vez de eso, recibís 1d6 de daño psíquico.
36–40 · Una lluvia intensa cae durante 1 minuto en un cilindro de 120 pies de alto y 60 pies de radio centrado en el punto de origen elegido. Durante ese tiempo, el área de efecto se considera ligeramente oscura.
41–45 · Una nube de 600 mariposas de gran tamaño llena un cilindro de 60 pies de alto y 30 pies de radio centrado en el punto de origen elegido. Las mariposas permanecen 10 minutos. Durante ese tiempo, el área de efecto se considera muy oscura.
46–50 · Lanzás relámpago. La línea que crea el conjuro se extiende desde vos hacia el punto de origen elegido.
51–55 · La criatura más cercana al punto de origen aumenta de tamaño como si hubieras lanzado agrandar/reducir sobre ella. Si el objetivo no sos vos y no puede verse afectado por el conjuro, vos te convertís en el objetivo.
56–60 · Una criatura creada mediante magia aparece en un espacio sin ocupar lo más cercano posible al punto de origen elegido. La criatura no se encuentra bajo tu control, actúa con normalidad y desaparece tras 1 hora o cuando sus puntos de golpe se reduzcan a 0. Tirá 1d4 para determinar qué criatura aparece. Si el resultado es 1, un elefante; si es 2–3, una rata, y si es 4, un rinoceronte.
61–64 · Crece hierba en el suelo en un círculo de 60 pies de radio cuyo centro estará lo más cerca posible del punto de origen elegido. Si ya había hierba allí, crecerá hasta diez veces su tamaño normal y tendrá ese tamaño durante 1 minuto.
65–68 · Un objeto a elección de tu DM desaparece en el Plano Etéreo. El objeto no puede medir más de 10 pies en ninguna dimensión, debe encontrarse a 120 pies o menos del punto de origen elegido y nadie puede vestirlo o llevarlo. Si no hay objetos así dentro del alcance, no sucederá nada.
69–72 · No sucede nada en el punto de origen elegido. En vez de eso, encogés como si hubieras lanzado agrandar/reducir sobre vos y permanecés así durante 1 minuto.
73–77 · Crecen hojas en la criatura más cercana al punto de origen elegido. Salvo que se arranquen, las hojas se volverán marrones y caerán tras 24 horas.
78–82 · No sucede nada en el punto de origen elegido. En vez de eso, una explosión de luz resplandeciente y colorida se extiende desde vos en una emanación de 30 pies. Todas las criaturas situadas en la zona deberán superar una tirada de salvación de Constitución con CD 15 o tendrán el estado de cegadas durante 1 minuto. Las criaturas repetirán la tirada de salvación al final de cada uno de sus turnos y, si tienen éxito, se librarán del efecto.
83–87 · No sucede nada en el punto de origen elegido. En vez de eso, lanzás invisibilidad sobre vos.
88–92 · No sucede nada en el punto de origen elegido. En vez de eso, una ráfaga de 1d4 × 10 gemas, cada una con un valor de 1 po, sale disparada de la punta de la varita en una línea de 30 pies de largo y 5 pies de ancho hacia el punto de origen elegido. Cada gema hace 1 de daño contundente y el total de daño de las gemas se divide a partes iguales entre todas las criaturas situadas en la línea.
93–97 · Lanzás polimorfar haciendo objetivo a la criatura más cercana al punto de origen elegido. Tirá 1d4 para determinar la nueva forma del objetivo. Si el resultado es 1, se convertirá en una avispa gigante; si es 2, en un oso negro; si es 3–4, en una rana.
98–00 · La criatura más cercana al punto de origen elegido hace una tirada de salvación de Constitución con CD 15. Si la falla, tendrá el estado de apresada y empezará a convertirse en piedra. Mientras esté apresada de esta forma, la criatura repite la salvación al final de su siguiente turno. Si la supera, el efecto acaba. Si la falla, la criatura tendrá el estado de petrificada en lugar del de apresada. La petrificación dura hasta que se libere a la criatura mediante un conjuro restablecimiento mayor u otro efecto mágico similar.'''
    ),
  ],
  'varita-del-terror': [
    (
      'Conjuro Coste en cargas',
      'Terror (cono de 60 pies) 3',
      r'''
Conjuro · Coste en cargas
Orden imperiosa (solo “huye” o “póstrate”) · 1
Terror (cono de 60 pies) · 3'''
    ),
  ],
  'vela-de-invocacion': [
    (
      '1d100 Plano Exterior',
      '96–00 Ysgard',
      r'''
1d100 · Plano Exterior
01–05 · Abismo
06–10 · Aqueronte
11–17 · Arbórea
18–25 · Arcadia
26–33 · Bitopía
34–38 · Carceri
39–46 · Elíseo
47–51 · Gehenna
52–56 · Hades
57–61 · Limbo
62–69 · Mechanus
70–77 · Monte Celestia
78–82 · Nueve Infiernos
83–87 · Pandemónium
88–95 · Tierras de las Bestias
96–00 · Ysgard'''
    ),
  ],
};

void main() {
  final file = File(_catalog);
  final items = (jsonDecode(file.readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  final pendientes = _tablas.keys.toSet();
  var cambiadas = 0;

  for (final item in items) {
    final id = item['id'] as String;
    if (!pendientes.remove(id)) continue;
    var texto = item['description'] as String;
    for (final (inicio, fin, tabla) in _tablas[id]!) {
      if (texto.contains(tabla)) continue;
      final desde = texto.indexOf(inicio);
      final hasta = desde < 0 ? -1 : texto.indexOf(fin, desde);
      if (hasta < 0) _fail('$id: no encontré la tabla que empieza «$inicio».');
      final antes = texto.substring(0, desde).trimRight();
      final despues = texto.substring(hasta + fin.length).trimLeft();
      texto = [antes, tabla, if (despues.isNotEmpty) despues].join('\n');
      cambiadas++;
    }
    item['description'] = texto;
  }

  if (pendientes.isNotEmpty) _fail('No existen: ${pendientes.join(', ')}.');
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(items)}\n',
  );
  stdout.writeln('$cambiadas tablas repuestas.');
}

Never _fail(String mensaje) {
  stderr.writeln(mensaje);
  exit(1);
}
