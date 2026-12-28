# Changelog

Cambios visibles del producto, agrupados por versión. El formato y el flujo de
actualización están definidos en [Versionado y changelog](docs/desarrollo/versionado-y-changelog.md).

## [0.11.0+1] - 2026-09-22

### Nuevo

- Multiclase de personajes: historia ordenada de clases, subclases por clase,
  competencias parciales, fórmulas alternativas de CA y bloques de magia por
  fuente.
- Subida de nivel con elección de clase secundaria, advertencias de requisitos
  y persistencia de elecciones por clase.

### Modificado

- El motor combina espacios normales según el nivel de lanzador y separa los
  espacios de Magia de Pacto.
- Dashboard, ficha, Modo DM, ficha de miembro y retratos muestran la
  combinación de clases y niveles.
- La subida de nivel y el editor de conjuros conservan las elecciones de cada
  clase al revisar o modificar una fuente distinta.
- Los personajes de esquema 23 se leen mediante migración automática a esquema
  24; los respaldos y la API conservan el mismo contrato JSON.

### Eliminado

- El supuesto de que una ficha solo puede tener una clase en los cálculos de
  nivel, rasgos, recursos, conjuros y dados de golpe.

## [0.12.0+1] - 2026-09-23

### Nuevo

- PNJ en el Modo DM: una biblioteca propia del DM con PNJ sin estadísticas,
  con bloque copiado de una criatura o con ficha de personaje completa, con
  «cómo habla», apariencia, trasfondo, notas fechadas, tags y retrato.
- Cada campaña tiene su sección de PNJ con el estado de cada uno en esa mesa
  (vivo, muerto o desconocido); quitar un PNJ de una campaña no lo borra de la
  biblioteca.
- «Mostrar a la mesa» proyecta el retrato del PNJ y, si el DM quiere, su
  nombre, sin ningún otro dato.
- Exportar un PNJ a un `.zip` e importarlo en otra cuenta como copia propia,
  con su ficha, su homebrew y sus retratos; las campañas nunca viajan.
- Importar como PNJ el personaje que un jugador exportó desde «Mis
  personajes»: entra como PNJ con ficha, y su trasfondo y su Diario pasan al
  PNJ.
- Bandos en el combate: aliado, enemigo o neutral para PNJ y monstruos, con
  cambio de bando a mitad de combate y conteos «en pie» por bando.
- «Convertir en PNJ» desde la fila de un monstruo, conservando su lugar, sus
  PG, su bando y sus efectos.
- Al terminar y guardar un combate se puede marcar qué PNJ caídos murieron.
- El Bestiario filtra por rango de valor de desafío («VD desde» / «VD
  hasta») y ordena por nombre o por VD.
- «Sumar al combate de <campaña>» desde el perfil del Bestiario: suma las
  copias al combate de la campaña seleccionada sin salir del Bestiario ni
  perder la búsqueda y los filtros.

### Modificado

- El buscador de «Sumar al combate» encuentra criaturas sin importar acentos
  ni mayúsculas, muestra el VD de cada una y ya no corta la lista en 30
  resultados.

- «Sumar monstruo» pasa a ser «Sumar al combate», con solapas de PNJ y
  Bestiario; un PNJ no entra sin que el DM le elija bando.
- La tirada automática de iniciativa sigue siendo solo del bestiario: la de un
  PNJ se carga a mano.
- El Cuaderno del DM muestra aliados y neutrales en líneas propias; «cayeron N
  de M» cuenta solo enemigos.
- Las batallas que ve el jugador muestran solo a los enemigos y nombran a los
  PNJ por su criatura de base, nunca por su nombre propio.
- `Encounter` y `EncounterLog` pasan al esquema 2; los combates y registros
  anteriores se leen con los jugadores como aliados y los monstruos como
  enemigos.

### Eliminado

- Sin cambios.

## [0.13.0+1] - 2026-09-24

### Nuevo

- Una cuenta sin personajes ofrece probar con uno de ejemplo: lo suma como
  personaje propio y abre su ficha, para recorrerla antes de crear el primero.
- Creación de personaje: con el conjunto estándar se ofrece aplicar de un
  toque el reparto que el SRD sugiere para la clase elegida.

### Modificado

- Los avisos de error ya no muestran el nombre técnico de la excepción: dicen
  qué no se pudo hacer y, cuando lo hay, el motivo en castellano.
- Textos unificados según un glosario: «especie» en lugar de «raza»
  (incluido el primer paso de creación), «bonificador» en lugar de «bonus»,
  «Borrar» en todas las acciones de borrado y «archivo» en lugar de «pack» al
  importar homebrew. Los conteos ya no usan plurales entre paréntesis.
- Las características se abrevian como en el SRD en castellano (FUE, DES,
  CON, INT, SAB, CAR) y las distancias dicen «pies» en todas partes.
- En el tema claro, el texto de los botones dorados pasa a blanco y llega al
  contraste mínimo de accesibilidad (antes quedaba por debajo).
- Un cambio de PG, en la ficha o en el combate del DM, se marca con un destello
  carmesí si bajó y verde si subió, y la barra de la ficha recorre el tramo en
  vez de saltar.
- En el combate del DM, la marca de turno pasa de una fila a la siguiente sin
  saltar, y la planilla se desplaza para que la fila del turno quede a la
  vista.
- El contenido del SRD, el homebrew, los personajes y los ajustes se piden en
  paralelo al abrir la aplicación: el arranque con sesión tarda la mitad.
- Creación de personaje: el paso «Aptitudes» pasa a llamarse
  «Competencias», los métodos de puntuación usan los nombres del SRD
  («Conjunto estándar», «Coste en puntos»), los modificadores dejan de verse
  en carmesí, el resumen incluye las habilidades que da el trasfondo y el
  pie dice qué falta sin cortarse.
- Creación de personaje en el teléfono: cada paso arranca arriba, el stepper
  sigue al paso activo, y elegir especie, clase o trasfondo baja hasta su
  detalle, donde están el linaje, el aumento de características y las
  maestrías. Al terminar se abre la ficha del personaje nuevo.
- Creación de personaje: las opciones de equipo inicial dicen qué trae cada
  una antes de elegirla, y las tarjetas de trasfondo muestran su dote de
  origen y las características a las que suma.
- `dnd_engine`: las clases del catálogo SRD declaran su reparto sugerido
  (`suggestedScores`), y `Ability.code` separa los códigos de datos en inglés
  de la abreviatura que se muestra.

### Eliminado

- Sin cambios.

## [0.13.1+1] - 2026-09-24

### Nuevo

- Sin cambios.

### Modificado

- Los estilos de combate Duelo y Tiro con Arco suman en la ficha: +2 al daño
  con un arma cuerpo a cuerpo a una mano y sin otra arma, y +2 al ataque con
  armas a distancia. Antes eran solo texto.
- Al subir de nivel, el editor de conjuros muestra los preparados en la
  creación (abría en «0 de N»), y cambiarlos desde la ficha o la subida
  reemplaza de verdad los anteriores en vez de sumarse a ellos.
- El editor de conjuros nombra la clase («Paladín») y no su identificador.
- Los estilos «Guerrero Bendito» y «Guerrero Druídico» aparecían en inglés.
- Creación de personaje: el pie de faltantes ya no deja un punto antes de
  «(y N cosas más)».
- `dnd_engine`: `WeaponRuleEffect` admite bonos fijos al ataque y al daño con
  la condición de empuñar el arma sola en una mano, y `Character` resuelve los
  conjuros por clase con `spellIdsFor`, `cantripIdsFor` y `withClassSpells`.

### Eliminado

- Sin cambios.

## [0.14.0+1] - 2026-09-24

### Nuevo

- El Códice: todo el contenido del juego para leer sin crear un personaje
  ni editar nada. Se abre desde el panel lateral; tiene búsqueda en todo el
  catálogo, una lista con filtro por categoría (nivel de conjuro, rareza,
  categoría de dote) y el detalle de cada entrada. Las criaturas usan el
  Bestiario y el perfil del Modo DM, sin nada de combate.
- Un recurso puede declarar la CD que impone y el daño que causa por tramo de
  nivel; la ficha los muestra ya calculados. El Ataque de Aliento del
  Draconato es el primero: «CD 12 de DES · 1d10».
- En un teléfono, «Subir nivel» está en la barra de la ficha, sin abrir el
  menú.
- En el inventario, el nombre de un objeto mágico o de un paquete abre su
  descripción. Hasta ahora qué hacía un objeto no se podía leer en la app.

### Modificado

- Creación de personaje: los nombres de especie, clase y trasfondo usan hasta
  dos líneas (los «Heredero de Casa…» de Eberron se cortaban); el Draconato
  muestra su Ataque de Aliento y su visión en la oscuridad.
- Subida de nivel: la subclase elegida muestra los rasgos que da en ese nivel.
- Todo el catálogo pasa a voseo: subclases, clases, dotes, especies, conjuros
  y objetos mágicos tenían «puedes», «ganas» y plurales de vosotros
  («tenéis», «podéis») mezclados con el resto, y los objetos mágicos del SRD
  estaban enteros en tuteo. `tool/apply_voseo.dart` lo vuelve a aplicar
  después de regenerar, y un test falla si vuelve el tuteo.
- Las descripciones de los objetos mágicos se vuelven a extraer del PDF: ya
  no hay palabras partidas («pue-des»), títulos metidos en medio de una
  oración ni texto de un objeto en otro, y se leen por párrafos. Vuelven las
  frases que se cortaban (el Anillo de calidez, la Baraja misteriosa entera) y
  los nombres en cursiva que faltaban. Los centímetros pasan a pies y
  pulgadas, con la escala del manual (30 cm = 1 pie, 2,5 cm = 1 pulgada), y
  los pesos a libras y onzas (0,5 kg = 1 libra, 30 g = 1 onza), que es la
  unidad de la barra de carga. Los viajes pasan a millas (1,5 km = 1 milla) y
  los volúmenes a pies cúbicos.
- Los objetos mágicos cuyo texto dice cuánto pesan suman ese peso a la carga
  (la Bolsa de contención y el morral, 5 libras; el espejo atrapavidas, 50).
  Pesaban todos 0; los que el SRD no pesa siguen en 0.
- Creación de personaje: con escudo ya no se ofrece empuñar a dos manos, y la
  mano secundaria solo aparece con dos armas; las elecciones de objeto dicen
  si son de la clase o del trasfondo; «Coste en puntos» avisa los puntos sin
  gastar; con más de una elección de competencias, cada lista dice de qué
  origen es; las características muestran su nombre completo y su ayuda ya no
  tapa el valor.
- Subida de nivel: el total de pasos no cambia al resolver una elección; los
  puntos de golpe y las elecciones de rasgos figuran como decisiones y no
  como cambios automáticos; antes de tirar no se muestra un total que parece
  el resultado; el paso de conjuros dice cuántos hay preparados y avisa los
  cupos libres; y se corrigieron textos (sin género para el personaje, sin
  «compilar», voseo en Arma Sagrada, «También ganás»).

### Eliminado

- Sin cambios.

## [0.15.0+1] - 2026-09-24

### Nuevo

- Pacto del Grimorio pide los tres trucos y los dos rituales del Libro de las
  Sombras, al crear el personaje, al subir de nivel y desde la ficha. Quedan
  siempre preparados sin ocupar cupo.
- Descarga Agónica pide a qué truco de Brujo se aplica, y la ficha muestra el
  bono al daño en ese truco y en su detalle («+4 al daño (Descarga
  Agónica)»).
- El asistente de creación pide la aptitud mágica de la dote de origen cuando
  la deja elegir (Iniciado en la Magia del Acólito, entre otros).

### Modificado

- Pasos del Feérico da tantos usos gratis de Paso Brumoso como el modificador
  de Carisma (mínimo uno), como dice la regla. Daba el bonificador por
  competencia: 2 usos a un Brujo con +3.
- La subida de nivel no se confirma con un truco o un conjuro nuevo sin
  elegir, y el resumen marca la revisión de conjuros como decisión cuando el
  nivel trae cupo nuevo. La ficha avisa si faltan trucos o conjuros
  preparados.
- Las elecciones de conjuros de una invocación tomada en la misma subida
  aparecen en el paso de conjuros a elección; antes no se veían hasta
  confirmar.
- El equipo inicial arranca puesto: armadura, escudo y armas del paquete con
  los que la clase es competente. El paso lo explica y respeta lo que el
  jugador cambie a mano.
- Las opciones de conjuros con botón de información ya no desbordan la línea
  con nombres largos.

### Eliminado

- Sin cambios.

## [0.16.0+1] - 2026-09-26

### Nuevo

- La placa de Iniciativa de la ficha se toca y dice de dónde sale el número:
  la Destreza, cada bono con su fuente (Alerta, Emboscador Temible) y el
  Cansancio si lo hay.
- Al tirar iniciativa, cada jugador muestra su modificador junto al casillero
  («d20 + 4»), para ver si el número que canta cierra.

### Modificado

- El paso de conjuros de la subida de nivel muestra el cupo de trucos junto al
  de preparados y dice qué falta elegir. Con el conjuro listo y el truco
  pendiente decía «Conjuros actualizados» y el truco solo aparecía en el aviso
  del pie.
- La revisión final de la subida cuenta bien los trucos y conjuros elegidos:
  después de pasar por el editor mostraba «4 → 0».
- En el paso de conjuros a elección de la subida, los cupos que el nivel trae
  sin llenar van primero y los ya elegidos quedan abajo, bajo «Elegidos en
  niveles anteriores». El truco de Descarga Agónica aparecía al fondo, debajo
  del Libro de las Sombras y de Iniciado en la Magia ya completos.
- Homebrew es una sección del Modo DM, junto al Bestiario y los PNJ, y ya no
  está en el panel del jugador: crear contenido es trabajo del DM. El homebrew
  sigue siendo de la cuenta y se usa igual en sus personajes. En pantallas
  angostas sus categorías se abren desde la barra de la sección, y el menú del
  Modo DM sigue arriba para ir a otra.
- En pantallas angostas el Códice tiene la flecha de volver a la izquierda y
  las categorías en un botón a la derecha. El menú de categorías ocupaba el
  lugar de la flecha y no había forma de salir. La barra dice en qué categoría
  se está («Códice · Dotes»).
- En Homebrew, el botón de categorías usa otro ícono que el menú del Modo DM:
  en un teléfono eran dos ☰ iguales, uno encima del otro.
- Importar un PNJ con ficha suma su homebrew al catálogo en el momento. Se
  guardaba en la cuenta, pero la ficha mostraba esos objetos como «No está en
  el catálogo» hasta recargar la página.
- La dote Alerta suma el bonificador por competencia a la iniciativa, y el
  Emboscador Temible del Acechador en la Penumbra suma el modificador de
  Sabiduría. Los dos eran solo texto: un Guardia con DES +2 mostraba +2 en vez
  de +4. En Forma Salvaje el druida conserva esos bonos sobre la Destreza de
  la bestia.
- El paso Clase de la creación arranca sin clase elegida, igual que la
  especie. Mostraba al Guerrero marcado sin que nadie lo eligiera, también al
  crear un PNJ jugable.
- Las píldoras elegibles ya no llevan tilde al elegirlas: las ensanchaba, la
  fila se reacomodaba y el toque siguiente caía en otra opción (estilos de
  combate, idiomas, maestrías). La selección se sigue viendo por el borde, el
  fondo y el texto dorados.
- Borrar una campaña avisa todo lo que se pierde —capítulos, notas del
  Cuaderno, combate abierto e historial de combates— y que los PNJ se quedan en
  la biblioteca. Antes solo hablaba de los personajes, que no se pierden.
- En la lista de PNJ de la campaña, tocar el nombre abre el PNJ, como en la
  biblioteca. Antes solo se llegaba por ⋯ → «Abrir ficha».
- El creador de un PNJ jugable dice «Crear PNJ» y «¿Descartar este PNJ?» en
  vez de hablar de un personaje.
- Las filas del combate rotulan la CA; el número suelto no decía qué era.
- Los monstruos repetidos llevan todos número: con dos esqueletos quedan
  «Esqueleto 1» y «Esqueleto 2», y el que estaba solo pasa a ser el 1. La
  numeración sigue desde el número más alto, así que sacar uno no hace que el
  siguiente repita un número en uso.

### Eliminado

- El Códice ya no muestra las criaturas: lo abre cualquier jugador y los
  perfiles de los monstruos son del DM. Se siguen leyendo en el Bestiario del
  Modo DM.

## [0.17.0+1] - 2026-09-27

### Nuevo

- El editor de efectos del homebrew ofrece «Bonificador a la iniciativa», con
  un valor fijo y la opción de sumar el bonificador por competencia, como
  Alerta. Una dote propia que mejorara la iniciativa solo se podía cargar por
  JSON.
- Los objetos homebrew tienen «Otros efectos», con el mismo editor que las
  dotes: además de CA y resistencias, ya se puede armar una Capa de protección
  (salvaciones) o unos Guanteletes de fuerza de ogro (fijar la Fuerza).

### Modificado

- Elegir la categoría de una armadura homebrew trae la Destreza del manual:
  media hasta +2, pesada sin Destreza. Una armadura media se guardaba sumando
  la Destreza entera y la ficha daba un punto de CA de más con DES +3.
- En el editor de efectos, los valores dicen su unidad («Alcance en pies»,
  «Pies») y arrancan en el número del manual: la visión en la oscuridad nacía
  de un pie.
- Habilidades y tipos de daño salen en orden alfabético castellano en todo el
  homebrew; seguían el orden del manual en inglés.
- El formulario de criatura usa rótulos cortos con el ejemplo dentro del
  campo, y dice «Bonificador de ataque» e «Iniciativa» en vez de «Bono». Se
  cortaban en «Valor de desafío (p.ej. 1/4 o …». En la vista previa angosta,
  las placas dicen «PG» y «VD» en vez de «PUNTOS DE GO…».
- Las características de una criatura homebrew se cargan en dos filas de tres;
  quedaban cinco y Carisma sola abajo.
- La especie homebrew dice «Velocidad (pies)» en vez de «(ft)», y el lema
  aclara que se ve al elegirla.
- Un conjuro sin escuela ya no muestra «Truco ·» con el separador colgando.
- Los menús desplegables se abren con el fondo de las tarjetas, en toda la
  aplicación. Tenían el fondo violeta de Material.
- En los formularios del homebrew, el resumen de cada sección plegada queda
  contra el borde derecho; cambiaba de lugar según el largo del título.
- El Cuaderno resume un combate como «contra Esqueleto ×2»; decía «contra
  2 Esqueleto», sin plural.

### Eliminado

- Sin cambios.

## [0.18.0+1] - 2026-09-28

### Nuevo

- Comprar y vender con las monedas de la ficha. En «Agregar objeto» cada
  fila suma «Comprar» junto a «Agregar» (que sigue siendo gratis, para el
  botín), y arriba se ve la bolsa. Comprar pide la cantidad y el precio —el
  del catálogo, corregible en po · pp · pc—, muestra qué monedas salen, el
  vuelto y cómo queda la bolsa, y si no alcanza se deshabilita diciendo
  cuánto falta. «Vender…», en el menú de cada objeto, sugiere la mitad del
  precio. Las dos se deshacen desde el cartel y quedan anotadas en una
  entrada «Cuentas» del Diario, que se crea sola.
- Imponer las Manos es una reserva en Combate: 5 × nivel de Paladín, que se
  ve como «restantes / máximo» y se gasta o recupera en cantidades. Era solo
  texto.

### Modificado

- Un personaje de nivel 20 ya no puede subir a 21: la flecha de la barra y
  el ítem del panel dicen «Nivel máximo».
- El resumen de la subida de nivel ya no anuncia «Estilo de Combate — ELEGÍS
  VOS» en cada nivel cuando no hay nada que elegir; solo cuando falta elegir
  o se puede revisar. Una mejora de características completa ya no muestra
  en rojo «Elegí una dote para continuar».
- El Aura de Protección suma el mod. de Carisma (mínimo +1) a todas las
  salvaciones, y los Golpes Radiantes suman 1d8 radiante a las armas cuerpo
  a cuerpo, en la ficha y en la vista del DM. Las Auras de Entrega y de
  Coraje figuran en «Inmunidades».
- El estado hechizado dice «Hechizado» también en «Inmunidades», donde decía
  «Encantado».
- Don de la Fortaleza y Bendición de Siberys aparecen con su nombre en
  «Rasgos y dotes»; figuraban como «Mejora de Característica», que es otra
  dote. Maestro de Armas y Marca Dracónica Potente ya no repiten su +1 como
  un rasgo más.
- Don del Ataque Imparable ofrece su +1 solo en Fuerza o Destreza, y Don del
  Recuerdo de Conjuros solo en Inteligencia, Sabiduría o Carisma, como dice
  su texto. La ficha avisa si una elección anterior quedó en otra.
- La revisión de la subida de nivel dice «Recurso» para el Ataque de Aliento;
  decía «Recurso de clase».
- Las fichas de una sola clase guardadas antes de la multiclase ya no avisan
  que su Estilo de Combate «no se puede elegir más de una vez» ni que tienen
  elecciones de «un rasgo que ya no tenés». La migración había dejado una
  copia de cada elección por clase, y la validación la contaba como una
  segunda. Tampoco la suma el compilador: si el jugador cambiaba de estilo, la
  copia vieja seguía aplicando su dote.
- La creación de personajes ya no exige elegir el equipo de un trasfondo (o
  una clase) que no trae ninguno: con un trasfondo homebrew el paso pedía
  elegir en un desplegable vacío y no se podía terminar. Ahora dice que no
  trae equipo inicial.
- Toda dote tomada aparece en «Rasgos y dotes». Las homebrew, y Duro y tres de
  las Resilientes del catálogo, se aplicaban sin figurar en la ficha; ahora se
  muestran con su nombre y su descripción. Un rasgo sin descripción ya no abre
  un panel vacío.
- Al elegir una dote en la subida de nivel, el detalle dice qué concede
  («Concede: SAB +1 · Competencia: Percepción») cuando la dote no lo cuenta
  en un rasgo: las homebrew mostraban solo su descripción.
- El detalle de un trasfondo en la creación nombra las herramientas que da,
  que no se eligen en ningún paso.
- Un objeto homebrew con rareza se rotula «Objeto mágico» en el inventario y
  el buscador; decía «Equipo» y quedaba entre las mochilas.
- El aviso de una elección que quedó sin rasgo nombra el rasgo («Estilo de
  Combate (Guerrero)») en vez de su id interno.
- Los textos de reglas escritos en la app dicen «bonificador por
  competencia», como pide el glosario.
- Un montón de armas equipado es un ataque y un arma en la mano: ocho
  jabalinas eran ocho filas iguales en Ataques. Las armas ligeras siguen
  contando hasta dos, una por mano.

### Eliminado

- Sin cambios.

## [0.19.0+1] - 2026-09-28

### Nuevo

- La creación de personaje deja gastar el oro de partida. En el paso Equipo,
  entre «Equipo inicial» y «Equipo puesto», la sección «Compras» dice cuánto
  queda y abre el catálogo en modo compra: cada toque suma uno, sin diálogo,
  al precio del manual. La lista permite ajustar la cantidad o sacar algo, y
  lo comprado aparece en «Equipo puesto» (puesto si el personaje sabe
  usarlo). El Paladín que elegía 150 po nacía con el oro y sin forma de
  gastarlo hasta terminar.

### Modificado

- En la creación, el resumen de «Equipo inicial» muestra lo que traen las
  opciones, sin las compras. Si cambiar de opción deja compras que el oro ya
  no cubre, no se borran: el paso avisa cuánto falta y no se puede cerrar
  hasta ajustarlas.

### Eliminado

- Sin cambios.

## [0.20.0+1] - 2026-09-29

### Nuevo

- La aplicación se puede usar en inglés. El panel lateral tiene un selector de
  idioma (Español · English) sobre el de tema: la elección se recuerda en el
  navegador y, si no hay ninguna, se usa el idioma del navegador. Cambia toda
  la interfaz al instante —fichas, creación, subida de nivel, códice, homebrew
  y Modo DM—, el título de la pestaña y el idioma que declara la página, sin
  perder lo que se estaba escribiendo.
- Todo texto nuevo de la interfaz nace en los dos idiomas: un test falla si
  aparece texto visible suelto en un widget, y otro si una clave existe en un
  idioma y no en el otro.

### Modificado

- Los nombres del catálogo del reglamento (clases, dotes, conjuros, criaturas,
  condiciones), los avisos técnicos de red y de archivos, y el prompt del
  generador de retratos siguen en español por ahora: es la segunda etapa de
  este trabajo.
- Los tooltips propios de Material (menú de navegación, calendario) salen en el
  idioma elegido.
- En la creación, «Compras» pide elegir primero las opciones de equipo en vez
  de decir que no traen oro, y el catálogo ya no ofrece objetos mágicos.
- Un monto en cero se lee «0 po» en vez de «0 pc».
- En ancho de teléfono, el catálogo de objetos muestra los filtros en un solo
  renglón que se desliza, y los objetos sin peso ya no muestran una raya
  suelta entre los datos.
- El equipo recibido en la creación se pone solo hasta llenar las dos manos:
  el Guerrero ya no nace empuñando cuatro armas a la vez.

### Eliminado

- Sin cambios.

## [0.21.0+1] - 2026-10-06

### Nuevo

- Con la interfaz en inglés, el contenido del reglamento también está en
  inglés: nombres y descripciones de clases, subclases, especies, linajes,
  trasfondos, dotes, conjuros, criaturas, armas, armaduras y objetos, con los
  términos del SRD 5.2 en inglés. Cambiar de idioma rehace el catálogo al
  instante, con la ficha, el Códice o un combate abiertos.
- Los perfiles de criaturas muestran en inglés tipo, tamaño, sentidos,
  velocidad, idiomas, defensas, acciones y rasgos, y siguen sirviendo para
  Forma Salvaje, combate y planos del Artífice igual que en español.

### Modificado

- Los avisos de validación de la ficha, las líneas nuevas del diario de
  compras y ventas, las recompensas de capítulo y los errores (del servidor,
  de red y de archivos) salen en el idioma elegido.
- El prompt del generador de retratos va siempre en inglés, con cualquier
  idioma de interfaz.
- Los formularios homebrew y los filtros del Códice muestran escuela, tiempo
  de lanzamiento, tamaño y tipo en el idioma elegido; lo guardado no cambia.

### Eliminado

- Sin cambios.

## [0.22.0+1] - 2026-10-13

### Nuevo

- Dificultad del encuentro en el Modo DM: mientras se arma un combate, una
  banda dice si es de dificultad baja, moderada, alta o extrema según el
  presupuesto de PX del SRD 5.2.1, con el nivel de los personajes que
  entraron y el VD de cada enemigo. Cada fila muestra los PX que suma.
- Los aliados cuentan: un PNJ aliado con ficha suma su nivel al presupuesto,
  y una criatura aliada resta sus PX de los enemigos.
- Dos avisos del SRD acompañan al número: más de dos enemigos por personaje,
  y un enemigo cuyo VD supera el nivel más bajo de la mesa.
- Exportar un personaje incluye el homebrew que usa su ficha, y al
  importarlo ese homebrew entra con él. Si un id ya existe en la cuenta con
  otro contenido, no se importa nada y se explica por qué.
- El Códice muestra los efectos de cada dote («+1 CAR», el conjuro que
  concede) junto a su descripción.
- Las criaturas homebrew muestran su tipo y tamaño en el idioma de la
  interfaz.

### Modificado

- Dos armas iguales se reparten entre la mano principal y la secundaria; el
  aviso de combate con dos armas vuelve a funcionar, y las marcas de mano
  secundaria y a dos manos valen también para armas mágicas.
- Bestiario: los ataques conservan su daño extra («más 5 (2d4) de daño
  radiante»), los perfiles ya no arrastran títulos de grupo ni acciones de
  otra criatura, y las salvaciones en inglés nombran la característica
  entera.
- Rociada venenosa, Rayo nauseabundo, Shillelagh e Infligir heridas dicen lo
  que dice el SRD 5.2.1.
- Las dotes separadas por característica ya no repiten «(+1 a X o Y)».
- Con la interfaz en inglés, el Cuaderno, las batallas de la pestaña Campaña
  y la criatura de base de un PNJ nombran las criaturas en inglés; la fecha
  del diario sigue el orden de cada idioma.
- Revisión de los textos en inglés: «Hit Point Die», «bundle of N», errores
  que empiezan con «Could not», «Reach» y «Range» separados en el bestiario,
  y ocho nombres de objetos mágicos como los escribe el libro.
- La banda de cifras del bestiario ya no corta sus rótulos en pantallas
  angostas.
- El lector de pantalla anuncia una sola vez la insignia de procedencia y el
  cartel de guardado, y nombra el retrato con el nombre entero.
- La importación de un PNJ cuyo homebrew choca con el de la cuenta responde
  409 `homebrew_conflict` en lugar de 400 (`dnd_server`).
- `dnd_engine`: `encounterDifficulty` y `xpForChallengeRating`.

### Eliminado

- Sin cambios.

## [0.23.0+1] - 2026-10-13

### Nuevo

- Ajustes es una sección propia, que se abre desde el panel lateral en el
  Modo Jugador y en el Modo DM. Cada cambio se guarda al tocarlo.
- «Al abrir Milantus»: se puede elegir que la aplicación arranque en el Modo
  DM en lugar del roster de personajes.
- «Mostrar la dificultad del encuentro»: apagado, el Modo DM no muestra la
  banda de dificultad ni los PX de cada fila. Viene prendido.
- Un interruptor «Jugador | DM» en lo alto del panel lateral cambia de modo
  desde cualquiera de los dos.

### Modificado

- El panel lateral es el mismo en los dos modos. El del Modo DM recupera la
  marca, «Sugerencias y errores», la cuenta con «Cerrar sesión» y la versión,
  que antes solo estaban en el Modo Jugador.
- El tema y el idioma pasan del pie del panel a Ajustes. En la ficha siguen
  donde estaban.
- En el Modo DM, «Nueva campaña» pasa a ser una fila al pie de la lista de
  campañas. En una ventana baja la navegación del DM se desplaza para llegar
  a las secciones de la campaña.
- Dificultad del encuentro: un PNJ enemigo con ficha de personaje ya cuenta.
  Descuenta su nivel del presupuesto, igual que un aliado con ficha lo suma;
  antes quedaba fuera de la cuenta con el aviso «Sin VD».
- En un teléfono, los PX de la banda de dificultad quedan alineados al borde
  derecho.

### Eliminado

- Los botones «Modo DM» y «Modo Jugador» del pie del panel: los reemplaza el
  interruptor de arriba.
- El diálogo de Ajustes con «Cancelar» y «Guardar»: lo reemplaza la sección.

## [0.24.0+1] - 2026-10-13

### Nuevo

- Sin cambios.

### Modificado

- Los paneles de la ficha, el Códice y la creación de personaje arrancan como
  el menú principal: la marca arriba y, en el lugar del interruptor de modo,
  un «← Mis personajes» para volver. Al pie muestran la versión.
- En la ficha, el cartel de guardado pasa al pie del panel, junto a la
  versión.
- El buscador del Códice toma la forma de pill del resto del panel.

### Eliminado

- El tema y el idioma del panel de la ficha: se cambian desde Ajustes, en el
  menú principal.
- La barra superior del Códice en pantalla ancha: la salida está en el panel.
  En pantalla angosta sigue estando.

## [0.25.0+1] - 2026-10-14

### Nuevo

- «Pantalla encendida» en Ajustes: con una ficha o el Modo DM abiertos, el
  dispositivo no apaga la pantalla. Se recuerda en cada dispositivo por
  separado y se ofrece donde el navegador lo permite.

### Modificado

- Menos subtítulos en toda la app: Ajustes, la subida de nivel, el Códice,
  Homebrew, los formularios de homebrew y varios diálogos del Modo DM. Los
  que quedan explican algo que el rótulo no dice, y varios se acortaron.
- En el teléfono, la barra de arriba del Modo DM es la misma que la del Modo
  Jugador: la marca, sin «Modo DM» ni el botón de nueva campaña, que sigue en
  el menú lateral.
- En la subida de nivel, lo elegido se puede cambiar antes de confirmar.
- En un cupo de una sola opción, tocar otra opción reemplaza la elegida en vez
  de pedir que se desmarque primero.

### Eliminado

- El apartado «Retratos» de Ajustes: el proveedor se elige en la pantalla de
  retratos, que es donde se usa.

## [0.26.0+1] - 2026-10-20

### Nuevo

- El Cuaderno de campaña muestra cuándo un personaje vinculado subió de nivel:
  quién, a qué nivel y en qué clase, dentro del capítulo en marcha.
- Un retrato propio o una imagen del Diario pueden ser un GIF animado. Se
  anima en el retrato grande y en la entrada abierta; en los medallones, las
  listas y la grilla del Diario se ve quieto, con su primer cuadro.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [0.27.0+1] - 2026-10-22

### Nuevo

- La ficha se puede imprimir o guardar como PDF desde «Imprimir ficha», en el
  panel: tres hojas en blanco y negro para jugar con lápiz, con los PG, los
  espacios y los usos en blanco para marcar, y los conjuros sin su texto.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [0.28.0+1] - 2026-10-23

### Nuevo

- Música en el Modo DM: cada campaña guarda escenas enlazadas desde YouTube
  o Spotify, que suenan desde un reproductor que acompaña todas las secciones
  y se minimiza. Al armar un combate pregunta si poner la música de combate.
  Los jugadores no ven nada de esto.

### Modificado

- La ficha impresa deja más lugar para el lápiz: margen vertical más amplio,
  huecos más anchos, renglones vacíos en ataques e inventario, monedas y carga
  en blanco, casillas de Inspiración Heroica, Cansancio y conjuros preparados,
  y espacio para condiciones y notas. Las habilidades van en orden alfabético
  del idioma, el modificador de cada característica se lee primero y cada
  hoja lleva al pie el nombre y su número.
- En ventanas de poco alto, como las de una notebook, el panel lateral del
  Modo DM deja fijas al pie las secciones de la campaña en curso, y los
  paneles que scrollean (Modo DM, Códice, Homebrew) muestran su barra.
- Las campañas pasan a la versión 2 de su documento, que suma las escenas de
  música; las guardadas antes se leen sin escenas.

### Eliminado

- Sin cambios.

## [0.29.0+1] - 2026-10-23

### Nuevo

- Sin cambios.

### Modificado

- Las escenas de música aceptan enlaces de YouTube Music, además de los de
  YouTube.

### Eliminado

- Las escenas de Spotify. Su reproductor embebido pasa solo vistas previas de
  30 segundos aunque el DM tenga la sesión iniciada, y sonar completo exige
  conectar la cuenta con Premium y un tope de cinco cuentas. Una escena de
  Spotify ya guardada queda sin reproducir, para cambiarle el enlace o
  borrarla.

## [0.30.0+1] - 2026-10-26

### Nuevo

- La ficha cuenta los usos de rasgos que antes eran solo texto: Inspiración
  Bárdica (con su dado, que sube con el nivel), Indómito, Golpe de Suerte,
  Recuperación Arcana, Recuperación Mágica, Astucia Mágica, veintiún rasgos de
  subclase con usos por descanso y los de especie (Afinidad con la Piedra,
  Descarga de Adrenalina, Aguante Incansable, Vuelo Dracónico, Forma Grande,
  Revelación Celestial y Resistencia al Letargo).
- Se eligen el segundo Estilo de Combate del Campeón, las tres Competencias
  Adicionales del Colegio del Saber, los conjuros del Arcanum Místico, la
  habilidad de Ajeno a los Sueños del Kalashtar y el Aspecto de lo Salvaje del
  Corazón Salvaje.

### Modificado

- Furia, Canalizar Divinidad, Forma Salvaje y Energía Psiónica recuperan un
  uso tras un descanso corto y todos tras uno largo, como dice la regla; antes
  el descanso corto los devolvía todos. Sacerdote Guerrero se recupera también
  con el descanso corto.
- El Colegio de la Danza calcula su Defensa sin Armadura con Carisma.

### Eliminado

- Sin cambios.

## [0.31.0+1] - 2026-10-26

### Nuevo

- Todo personaje tiene el golpe sin armas en sus ataques: 1 + Fuerza
  contundente, con competencia.
- Artes Marciales: el Monje sin armadura ni escudo, desarmado o con solo armas
  de monje, usa Destreza y el dado de Artes Marciales (1d6 a 1d12 según el
  nivel) para el golpe sin armas y sus armas de monje, y suma el golpe sin
  armas como acción adicional. Golpes Potenciados ofrece el daño de fuerza.
- El golpe sin armas también aprovecha el Daño Bárdico del Colegio de la Danza,
  el 1d4 del Matón de Taberna, el 1d6 de Combate sin Armas y el 1d8 radiante de
  los Golpes Radiantes del Paladín.

### Modificado

- El aviso «No hay arma equipada» mira si hay alguna arma en la mano, ya que la
  lista de ataques siempre tiene el golpe sin armas.

### Eliminado

- Sin cambios.

## [0.32.0+1] - 2026-10-26

### Nuevo

- La ficha marca las ventajas permanentes: «VENTAJA» en la salvación, la
  habilidad o la iniciativa que la tiene, con el rasgo que la da, y al pie de
  Salvaciones las que valen contra un estado, contra conjuros o en las
  salvaciones de muerte (Astucia Gnoma, Resistencia Enana, Sentir el Peligro,
  Instinto Salvaje, Atleta Sobresaliente y otras).
- Aprendiz de Mucho: el Bardo suma la mitad de su bonificador por competencia
  a las habilidades en las que no es competente, Percepción pasiva incluida.
- El tope de objetos sintonizados sube con los rasgos que lo dicen: el
  Artífice llega a 4, 5 y 6 y el Ladrón a 4. El inventario y el aviso de
  exceso usan el tope del personaje.
- Los ataques del Campeón muestran su rango de crítico: 19–20 con Crítico
  Mejorado y 18–20 con Crítico Superior, con armas y sin armas.
- Los dados que crecen con el nivel se ven en la ficha: el Ataque Furtivo
  (1d6 a 10d6) en la tarjeta de ataques, y el dado de superioridad del
  Maestro de Batalla y los dados psiónicos debajo de sus usos.

### Modificado

- Fulgor Protector y Fulgor Protector Mejorado (Dominio de la Luz) describen
  la regla 2024: ya no conceden el truco Luz y la mejora da PG temporales al
  objetivo del ataque.
- El golpe sin armas se muestra con las manos vacías o cuando un rasgo lo
  mejora; al lado de un arma común ya no aparece.
- Los dados de un recurso de clase (Inspiración Bárdica, superioridad,
  psiónicos) crecen con el nivel de esa clase y no con el total del
  personaje, que en un multiclase daba de más.

### Eliminado

- Sin cambios.

## [0.33.0+1] - 2026-10-26

### Nuevo

- La Furia del Bárbaro se prende desde la banda táctica de la ficha, en
  cualquier pestaña: una placa con los usos que quedan, que gasta uno al
  activarla y se pone en dorado mientras dura. Con armadura pesada o sin usos
  no se puede activar.
- En Furia, la ficha la aplica entera (resistencia a contundente, perforante
  y cortante, ventaja en pruebas y salvaciones de FUE y +2/+3/+4 al daño con
  Fuerza) y lo dice: un cartel arriba con lo que cambia y «Terminar», «FURIA
  +2» en cada ataque afectado y la Furia al lado de sus resistencias.
- La Furia termina sola al caer a 0 PG y al descansar.

### Modificado

- El golpe sin armas no aparece al lado de un arma por un bono fijo al daño o
  al crítico: solo cuando un rasgo le cambia el dado, la característica o le
  suma dados propios.

### Eliminado

- Sin cambios.

## [0.34.0+1] - 2026-10-26

### Nuevo

- La placa de Velocidad dice al pie las otras velocidades: trepar, nadar,
  volar o excavar. Errante del Explorador, el Ladrón, Afinidad Acuática del
  Círculo del Mar, Pantera y Salmón del Corazón Salvaje, Atleta y Don de las
  Profundidades las dan.
- La tarjeta Sentidos suma visión ciega, sentir vibraciones, visión
  verdadera y telepatía: Sentidos Salvajes, Acechador, Lucha a Ciegas,
  Visión Bruja, Don de la Visión Verdadera, Telepático y la telepatía del
  Kalashtar (10 × nivel).
- En Forma Salvaje, la ficha toma las velocidades y los sentidos de la
  bestia.

### Modificado

- La visión en la oscuridad que se gana «o aumenta 60 si ya la tenías»
  (Vista Umbral, Artes Sombrías, el Búho) ahora suma sobre la de la especie.
  Vista Umbral daba 90 pies, que era la regla de 2014.
- El Cansancio resta también a trepar, nadar y volar, no solo a caminar.

### Eliminado

- Sin cambios.

## [0.35.0+1] - 2026-10-26

### Nuevo

- Las subclases del Bárbaro cambian la Furia:
  - Corazón Salvaje: al entrar en Furia se elige Oso (resistencia a todo
    salvo fuerza, necrótico, psíquico y radiante), Águila o Lobo, y el cartel
    dice cuál.
  - Árbol del Mundo: PG temporales iguales al nivel de Bárbaro al entrar en
    Furia.
  - Berserker: en Furia, inmune a asustado y hechizado, y entrar en Furia los
    termina.
  - Fanático: 1d6 + la mitad del nivel de daño necrótico o radiante en los
    ataques mientras dura, y la reserva de dados de Guerrero de los Dioses.

### Modificado

- Marcar Incapacitado, o un estado que lo incluye (Paralizado, Petrificado,
  Aturdido, Inconsciente), termina la Furia y la Forma Salvaje, y la Furia no
  se puede volver a prender mientras dure. Quitarlo vuelve a habilitarla sin
  recargar la ficha.
- Quedar incapacitado o caer a 0 PG corta la concentración, y con ella se van
  los compañeros invocados que la sostenían.

### Eliminado

- Sin cambios.

## [0.36.0+1] - 2026-10-27

### Nuevo

- Las transformaciones de especie se prenden desde la ficha, como la Furia:
  - Draconato: Vuelo Dracónico da velocidad volando igual a la de caminar.
  - Goliat: Forma Grande suma 10 pies de velocidad y ventaja en las pruebas
    de Fuerza.
  - Aasimar: Revelación Celestial pregunta Alas Celestiales, Resplandor
    Interior o Sudario Necrótico; las Alas dan velocidad volando.
  - Cambiante: la Transformación da PG temporales iguales al doble del
    bonificador por competencia, más lo de su naturaleza bestial (+1 a la CA,
    mordisco de 1d6 perforante como acción adicional, 10 pies de velocidad o
    ventaja en las pruebas de Sabiduría).

### Modificado

- Quedar incapacitado ya no termina todo estado activo: la Forma Grande, la
  Revelación Celestial y la Transformación siguen; la Furia y el Vuelo
  Dracónico terminan.

### Eliminado

- Sin cambios.

## [0.37.0+1] - 2026-10-27

### Nuevo

- Más transformaciones se prenden desde la ficha:
  - Hechicería Dracónica: Alas de Dragón dan 60 pies de vuelo.
  - Círculo de las Estrellas: Forma Estelar gasta un uso de Forma Salvaje y
    pregunta Arquero, Cáliz o Dragón; en nivel 10 el Dragón vuela y en nivel
    14 la forma da resistencia a contundente, perforante y cortante.
  - Círculo del Mar: Ira de los Mares gasta Forma Salvaje; en nivel 10 da
    vuelo y resistencia a frío, relámpago y trueno.
  - Juramento de Entrega: Arma Sagrada suma el Carisma (mínimo +1) al ataque
    cuerpo a cuerpo y deja elegir daño radiante.
  - Las formas de nivel 20 del Paladín: Halo Sagrado, Campeón Ancestral,
    Leyenda Viviente (ventaja en Carisma) y Ángel Vengador (60 pies de
    vuelo).
  - Trance de Orden, El Tercer Ojo (con visión en la oscuridad de 120 pies)
    y Afinidad con la Piedra del Enano (sentido del temblor de 60 pies).

### Modificado

- Corregidos a las reglas 2024 los textos de Ira de los Mares, Forma
  Estelar, Constelaciones Centelleantes, Arma Sagrada, Campeón Ancestral,
  Leyenda Viviente y Ángel Vengador.

### Eliminado

- Sin cambios.

## [0.38.0+1] - 2026-10-27

### Nuevo

- Las Formas del Círculo de la Luna cambian la Forma Salvaje: el valor de
  desafío máximo es el nivel de Druida entre 3, la CA es 13 + SAB si le gana
  a la de la bestia y transformarse da PG temporales iguales al triple del
  nivel. Desde el nivel 6, los ataques de la bestia pueden hacer daño
  radiante y la SAB se suma a las salvaciones de CON.
- Paso de Luz Lunar lleva la cuenta de sus usos (tantos como el mod. de SAB).
- El Hechicero elige sus opciones de Metamagia (2, 4 y 6 en los niveles 2, 10
  y 17) y el Maestro de Batalla sus maniobras (3, 5, 7 y 9 en los niveles 3,
  7, 10 y 15), con el texto de cada una en la ficha. Se pueden cambiar al
  subir de nivel.
- La ficha del miembro que ve el DM muestra la Forma Salvaje y los estados
  activos (con sus números ya aplicados) y marca las ventajas en salvaciones
  y habilidades.

### Modificado

- Corregido a las reglas 2024 el texto de Paso de Luz Lunar, y los Dados de
  Superioridad ya no nombran maniobras de 2014.
- El aviso al transformarse dice los PG temporales que de verdad se ganaron.
- Con muchos cupos de sintonización (el Artífice llega a seis), en el celular
  las casillas se reparten en filas y el nombre del objeto ya no se corta.

### Eliminado

- Sin cambios.

## [0.39.0+1] - 2026-10-27

### Nuevo

- La ficha del miembro que ve el DM muestra las resistencias e inmunidades
  del personaje, con el nombre del estado activo que da cada una.
- Guerrero de los Elementos: la Armonía con los Elementos se prende desde la
  ficha gastando 1 punto de concentración y deja elegir daño de ácido, frío,
  fuego, relámpago o trueno en los golpes sin armas; en nivel 11 da vuelo y
  nado, y en nivel 17 pregunta a qué elemento resistir. También da el truco
  Elementalismo, que faltaba.
- Evocación Potenciada: los conjuros de evocación de mago que causan daño
  muestran el bono de INT del Evocador de nivel 10.
- En el encuentro, la fila de cada jugador dice si está en Forma Salvaje o
  con un estado activo («Furia: Oso»), y se actualiza sola.
- Corazón Salvaje 14: el Poder de lo Salvaje se prende con la Furia activa
  (Halcón, León o Carnero) y se apaga con ella; el Halcón da vuelo si no
  llevás armadura.
- Hechicería Aberrante 14: la Revelación en Carne deja marcar varios
  beneficios y gasta un punto de hechicería por cada uno; la Adaptación
  Acuática da nado al doble de la velocidad y el Vuelo Reluciente, vuelo.
- Armero: el modelo de la Armadura Arcana (Acorazado, Guardián o Infiltrado)
  se elige en la ficha y se puede cambiar. Con la armadura puesta aparece el
  arma del modelo como un ataque más, con INT, +1 desde el nivel 9 y dado
  mayor en el 15; el Acorazado prende la Estatura Gigante desde la ficha, y
  el Infiltrado suma 5 pies de velocidad y ventaja en Sigilo. La armadura
  pesada ya no avisa que le falta Fuerza.

### Modificado

- Corregidos a las reglas 2024 los textos del Guerrero de los Elementos (el
  alcance de la Armonía es de 10 pies más, no 5).
- Corregidos a las reglas 2024 los textos del Poder de lo Salvaje y de la
  Revelación en Carne.
- Corregido el texto de la Armadura Arcana según Eberron: Forge of the
  Artificer.

### Eliminado

- Sin cambios.

## [0.40.0+1] - 2026-10-27

### Nuevo

- Claude Code se conecta al Modo DM: en Ajustes se crea un token personal y
  la app muestra el comando para conectarlo. Con él, Claude lista, crea y
  edita campañas, capítulos, notas del cuaderno y PNJ narrativos. Borrar,
  cerrar capítulos, combatir y tocar fichas sigue siendo desde la app.
- El Lanzarrayos del Infiltrado muestra su alcance (90/300 pies) y su 1d6 de
  relámpago adicional en la fila de ataque.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [0.41.0+1] - 2026-10-27

### Nuevo

- Milantus se agrega a Claude como conector personalizado: autoriza con la
  cuenta de Milantus y permite leer las fichas calculadas, las campañas, los
  combates, el catálogo y el homebrew, y aplicar daño, condiciones y descansos
  a personajes propios, crear notas y PNJ y cargar homebrew.

### Modificado

- La conexión con Claude Code ya no usa tokens personales: pasa por el mismo
  login de Milantus.

### Eliminado

- Los tokens personales de Ajustes.

## [0.42.0+1] - 2026-10-28

### Nuevo

- Tutoriales de una sola vez: una bienvenida que explica los modos Jugador y
  DM, y uno al entrar por primera vez a la ficha y a cada sección del Modo DM.
  Se pueden saltar de a uno o todos juntos, y Ajustes los vuelve a mostrar.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [0.43.0+1] - 2026-10-28

### Nuevo

- «Primeros pasos» en el Códice, para quien no conoce D&D: un glosario que
  explica los dados, el personaje, el combate, la magia y lo básico del DM, y
  cuatro guías (cómo es una partida, antes de crear tu personaje, tu primer
  combate y cómo leer tu ficha). Se encuentran también desde la búsqueda.

### Modificado

- Los tutoriales hablan pensando en quien recién empieza: cada uno pasa a dos
  o tres páginas, explica los términos de juego y la bienvenida suma una
  página para quien nunca jugó.

### Eliminado

- Sin cambios.

## [0.44.0+1] - 2026-10-29

### Nuevo

- El cliente nuevo (`/v2`, habilitado por cuenta) empieza a escribir en la
  ficha propia: daño, curación, PG temporales y las salvaciones de muerte a 0
  PG, con el estado del guardado al pie del panel y «Reintentar» si falla.
  Guarda igual que la app de siempre, así que lo anotado ahí se abre en ella
  sin cambios.

### Modificado

- El motor hace cada acción de partida de la ficha (PG, salvaciones, espacios,
  usos, dados de golpe y descansos) en una sola puerta que comparten los dos
  clientes; el tope de usos de un recurso y los PG de un compañero al
  descansar dejaron de calcularse en la pantalla.

### Eliminado

- Sin cambios.

## [0.45.0+1] - 2026-11-04

### Nuevo

- En `/v2`, la ficha propia también gasta y recupera espacios de conjuro y
  usos de recursos (con los puntos de una reserva en un diálogo) y gasta dados
  de golpe para curarse.
- En `/v2`, los descansos corto y largo de la ficha propia, con el mismo
  aviso que la app de siempre y «Deshacer».
- En `/v2`, el DM crea, edita, empieza y borra capítulos, y escribe, edita y
  borra las notas del Cuaderno. «Ver en el Cuaderno» abre en el capítulo elegido
  y guardar una nota lleva a su capítulo.
- El DM puede repartir objetos del catálogo o de su homebrew al cerrar un
  capítulo, a personajes concretos, desde `/v2`. El jugador los recibe en la
  bandeja «El DM te dio», de Inventario, y los agrega a su mochila o los
  descarta; el DM nunca escribe su ficha. Un objeto de homebrew se copia a la
  cuenta del jugador cuando lo acepta.
- Los avisos llegan también con la ficha abierta (se piden cada 30 segundos con
  la pestaña a la vista) y al terminar un combate: «Terminó el combate de …»,
  en `/v2` y en la app de siempre.
- Servidor: tabla `item_grants` (migración 0015), rutas para listar, reclamar y
  descartar regalos, y un reparto opcional al cerrar un capítulo.
- Motor (`dnd_engine`): los capítulos guardan los objetos del catálogo que
  reparten (`Chapter.grantsCatalog`, esquema 2).

### Modificado

- Los avisos de capítulo cerrado nombran también los objetos del catálogo, y en
  `/v2` dicen que hay objetos esperando en Inventario.
- La lista de capítulos de `/v2` ya no manda a la aplicación principal para
  crearlos.

### Eliminado

- Sin cambios.

## [0.46.0+1] - 2026-11-04

### Nuevo

- En `/v2`, el DM puede dar un objeto a un personaje desde el menú de su
  tarjeta en la Mesa («Dar objeto…»). El jugador recibe un aviso y lo encuentra
  en la bandeja «El DM te dio» de su Inventario; el DM no escribe su ficha.
- En `/v2`, el DM acomoda a los personajes de la Mesa tomando la tarjeta
  entera, y el orden se guarda con la campaña. Servidor y motor: la campaña pasa
  al esquema 3 con `memberOrder`, que no llega a los jugadores.
- En `/v2`, las tarjetas se pueden mover con el teclado: `Alt` más una flecha
  sobre la tarjeta enfocada.

### Modificado

- El aviso de objetos esperando en Inventario es ahora un círculo dorado con el
  número en el panel de la ficha.
- Los capítulos solo reparten objetos que existen en el catálogo o en el
  homebrew: ya no se puede sumar un nombre libre. Los capítulos que ya lo tenían
  lo conservan.
- Desde esta versión las funciones nuevas llegan solo a `/v2`; la app de
  siempre sigue leyendo los mismos datos, pero no suma novedades.

### Eliminado

- «Mover antes» y «Mover después» del menú de las tarjetas de personaje en
  `/v2`: se mueven tomándolas o con el teclado.

## [0.47.0+1] - 2026-11-06

### Nuevo

- El DM puede armar, jugar y cerrar combates desde `/v2`, con iniciativa,
  dificultad, efectos, defensas y acciones legendarias. Al armar puede elegir
  una escena de música. Desde el Bestiario puede sumar criaturas a la campaña
  sin salir de su perfil.
- Desde Combate se puede convertir un monstruo en PNJ en su misma fila.
  Si se borra ese PNJ durante el encuentro, la fila vuelve a ser un monstruo
  y conserva su estado de combate.
- En `/v2` el DM puede crear y editar PNJ, sus bloques, fichas y retratos,
  mostrar un retrato a la mesa y administrar las escenas de música.

### Modificado

- «Atrás» vuelve a la pantalla desde la que se abrió la vista y conserva el
  destino al cambiar de pestaña en una ficha.
- Las opciones de Canalizar Divinidad aparecen también en Magia → De rasgos,
  con su descripción y controles que comparten los usos del recurso.
- Los Anteojos de la noche otorgan 60 pies de visión en la oscuridad o suman
  60 pies al alcance existente, también cuando los replica un Artífice.
- La ficha del Clérigo muestra Chispa Divina y Expulsar Muertos Vivientes
  desde nivel 2, con sus reglas y el uso compartido de Canalizar Divinidad,
  en español e inglés.
- Las armaduras reducen la velocidad en 10 pies cuando no se alcanza su
  requisito de Fuerza; la Armadura Arcana del Armero conserva su excepción.
  El Dardo admite Fuerza o Destreza para ataque y daño por Sutileza.
- Los conjuros muestran sus materiales, valores mínimos y consumo en español
  e inglés. Se corrigen Contrahechizo, Guía, Palabra de Poder: Matar y los
  componentes de Palabra de Poder: Sanar, y se unifican las marcas de
  concentración y ritual.
- Cada nivel suma al menos 1 punto de golpe: el resultado del dado más
  Constitución, con ese piso. Un dado de 1 con Constitución negativa ya no
  baja los PG, y cambiar Constitución sigue corrigiendo los niveles ya
  ganados.
- Resistencia Dracónica suma tantos PG como niveles de Hechicero (3 al
  obtenerla y 1 más por cada nivel de Hechicero). Un Guerrero 10 / Hechicero
  3 gana 3, no 13. Duro y Dureza Enana siguen sumando por nivel de personaje.
- Clérigo, Druida, Bardo y Hechicero preparan, del nivel 13 al 20, 17, 17,
  18, 18, 19, 20, 21 y 22 conjuros. El Mago conserva 17, 18, 19, 21, 22, 23,
  24 y 25.
- Los trucos de más (niveles 4 y 10, y el del nivel 10 de Caballero Arcano y
  Embaucador Arcano) cuentan el nivel de esa clase. Un Guerrero 9 / Mago 1
  conoce 3 trucos de Mago.
- Al tomar una clase por multiclase, el Druida da armadura ligera y escudos;
  el Monje no da competencias; el Pícaro da armadura ligera, una habilidad de
  su lista y Herramientas de Ladrón, sin armas; el Explorador suma además una
  habilidad de su lista.
- La inmunidad a un estado (asustado, hechizado, envenenado) se muestra aparte
  de la inmunidad al daño. La del Berserker solo rige en Furia.
- Manto de Majestad deja Orden siempre preparado. El Mapa Estelar permite
  lanzar Saeta Guía sin espacio tantas veces como el modificador de Sabiduría
  (mínimo una) por descanso largo. Implementos de la Misericordia da
  Perspicacia, Medicina y el equipo de herborista. Glamour de Otro Mundo suma
  el modificador de Sabiduría (mínimo +1) a las pruebas de Carisma y una
  competencia entre Engaño, Interpretación y Persuasión.
- Versátil del Humano no acepta una dote que no sea de origen, aunque el dato
  de la especie deje el id vacío.

### Eliminado

- Sin cambios.

## [0.48.0+1] - 2026-11-11

### Nuevo

- Una entrada del Diario puede combinar texto, imagen y enlace a la vez (con un
  nombre opcional para el enlace); solo el título es obligatorio. Lo mismo
  vale para las notas de un PNJ. Esquema de personaje 25 y de PNJ 3
  (`dnd_engine`): el enlace que antes se guardaba como texto pasa a su propio
  campo.

### Modificado

- En `/v2`, las entradas del Diario son tarjetas a todo el ancho que muestran
  su contenido completo: se editan con el lápiz de la tarjeta y la imagen se
  amplía al tocarla. Desaparece el selector Texto | Imagen | Enlace y el
  diálogo de lectura.
- Los botones elegibles de `/v2` (opciones de asistentes, pestañas y celdas de
  conjuros, Inspiración Heroica, estados, pills de filtro, tarjetas de clase)
  reaccionan al pasar el mouse y al apretarlos.
- Capítulos y Cuaderno del DM ocupan todo el ancho del panel; la prosa de cada
  tarjeta conserva un ancho de lectura.
- Al importar un personaje exportado como PNJ, las entradas del Diario con
  imagen pasan con su texto y enlace, sin la imagen.

### Eliminado

- Sin cambios.

## [0.49.0+1] - 2026-11-11

### Nuevo

- El DM puede marcar cada nota del Cuaderno como «Solo DM» o «DM y
  Jugadores» (por defecto, privada; las existentes quedan privadas). En `/v2`
  el jugador ve, en la pestaña Campaña, la tarjeta «Capítulo en curso» con su
  nombre, su objetivo y las notas compartidas de ese capítulo, y «N notas de la
  mesa» plegadas bajo cada capítulo cerrado. Esquema de nota 2 (`dnd_engine`);
  el servidor suma `currentChapter` y `sharedNotes` a
  `GET /api/characters/<id>/campaigns`.

### Modificado

- El objetivo del capítulo en curso deja de ser exclusivo del DM: lo lee el
  jugador. El de los capítulos cerrados y los pendientes sigue sin llegarle.

### Eliminado

- Sin cambios.

## [0.50.0+1] - 2026-11-11

### Nuevo

- Los tutoriales llegan a `/v2`: diez, con sus páginas, que salen la primera
  vez que se entra a su pantalla (bienvenida, ficha propia, las cinco
  secciones de la campaña del DM, Bestiario, Biblioteca de PNJ y Homebrew). En
  Ajustes, «Tutoriales → Volver a verlos» los reinicia. Lo visto se comparte
  con la versión anterior de la app. «Modo DM» ya no menciona el selector
  «Modo», que `/v2` no tiene (el Códice «Primeros pasos» sí existe).

### Modificado

- El interruptor Jugador / DM queda fijo arriba del panel lateral de `/v2`: no
  se va con el scroll de la lista de campañas.

### Eliminado

- Sin cambios.

## [0.51.0+1] - 2026-11-11

### Nuevo

- Los formularios del Homebrew (especie, trasfondo, dote, conjuro, arma,
  armadura, objeto y criatura) explican lo que se toca: al elegir una categoría,
  marcar una propiedad o entrar a un número con regla, aparece qué significa en
  el juego. Va al costado, debajo de la vista previa, y en pantalla angosta
  debajo de la sección tocada. Los textos son los del motor, en español e inglés.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [0.52.0+1] - 2026-11-11

### Nuevo

- «Reportar este error» en las pantallas de error de `/v2`, al lado de
  «Reintentar»: abre «Sugerencias y errores» con «Un error» elegido y manda el
  detalle técnico en el correo.

### Modificado

- «Sugerencias y errores» y «Cerrar sesión» del menú de `/v2` ya no pasan por la
  versión anterior de la app: la sugerencia se envía desde un diálogo y cerrar
  la sesión sale por el proveedor, igual que antes.

### Eliminado

- Sin cambios.

## [0.52.1+1] - 2026-11-11

### Modificado

- Los tutoriales de `/v2` dicen lo que la app hace de verdad: el combate se arma
  sumando a los personajes (con «Sumar a todos»), las tiradas de iniciativa se
  cargan (las de monstruos y PNJ ya vienen tiradas), las recompensas de un
  capítulo llegan en el aviso y los objetos se suman desde Inventario, y el
  código para compartir sirve una sola vez y vence en 24 horas. «¿Primera vez
  con D&D?» vuelve a nombrar el Códice «Primeros pasos». En inglés, el DM
  *runs* a los PNJ y las mayúsculas siguen a 2024.
- Las reglas de los estados del Códice y del combate siguen el manual de 2024:
  Incapacitado ya no impide moverse, Aturdido no frena el movimiento, Agarrado,
  Invisible, Petrificado, Derribado, Apresado e Inconsciente tienen su texto
  completo, y los impactos críticos valen para cualquier ataque a 5 pies.
- La guía «Antes de crear tu personaje» suma los aumentos de característica y la
  dote de origen del trasfondo, y habla de conjuros en vez de hechizos.
- Tres rótulos del Homebrew en inglés ajustados a la terminología de 2024.

### Eliminado

- Sin cambios.

## [1.0.0+1] - 2026-11-11

### Nuevo

- La dirección principal de Milantus lleva a la versión nueva (`/v2`) a las
  cuentas habilitadas (`V2_USERS=*` habilita a todas).
- En Ajustes, «Usar la versión anterior» vuelve a abrir la versión anterior al
  entrar, en ese navegador; se apaga desde la misma pantalla.
- Los errores de la versión nueva llegan solos al equipo (sin datos de las
  fichas), con source maps para leer cada traza.

### Modificado

- En la versión nueva, un error al dibujar una pantalla ya no la deja en
  blanco: muestra el aviso con «Reintentar» y «Reportar este error», y el menú
  sigue funcionando.

### Eliminado

- Sin cambios.

## [1.1.0+1] - 2026-11-13

### Nuevo

- Quiz: rondas de diez preguntas de opción múltiple sobre uno de tus
  personajes (rasgos de clase y de especie, trasfondo y conjuros) o sobre las
  condiciones. El motor las arma desde el catálogo; muestra la respuesta
  correcta en cada pregunta, el resultado por tema al final y no guarda nada.
  Tiene su tutorial, y la bienvenida lo presenta.
- Los conjuros dicen cómo mejoran con un espacio de nivel superior, en la ficha
  y en el Códice.
- Las pestañas de conjuros explican qué es cada una, los trucos que dan los
  rasgos aparecen en «Trucos» y las reacciones tienen su propia pestaña.
- Las tarjetas de Combate y Personaje se acomodan arrastrándolas, y el orden se
  guarda en la cuenta.
- Al cerrar un capítulo, el DM decide el nivel, el oro y los objetos que da.
- Aviso al tirar iniciativa sin un capítulo en marcha.

### Modificado

- Si la ficha cambió en otra pestaña o dispositivo, la versión nueva no la
  pisa: carga la última y avisa.
- El fin de capítulo se avisa en un diálogo, y todas las tostadas se cierran
  con una X.
- La subida de nivel muestra los cupos que abre una elección nueva (el truco de
  Descarga Agónica del brujo, por ejemplo).
- Las competencias con armas muestran la categoría traducida.
- Cuaderno, capítulos, notas y trasfondo ocupan todo el ancho.
- Enredadera agarra a un objetivo Enorme o menor, con CD de escape igual a
  la del conjuro, y con un espacio superior agarra una criatura más.
- Piedad con los Moribundos estabiliza a una criatura a tu alcance con 0 PG
  que no esté muerta. El alcance de 15 pies y la mejora del truco siguen igual.
- Saber de Leyendas pide tiras de marfil. Disipar Magia dice «Disipás».
  Modificar Recuerdo alcanza un suceso de hasta hace 7 días (y los plazos
  siguientes). Crear Muertos Vivientes remite al Manual de Monstruos.
- En inglés, Armadura de Agathys dice Temporary Hit Points y Vigor Arcano,
  Hit Point Die. Las mejoras de los conjuros que no están en el SRD usan la
  misma frase que los del SRD, con los mismos dados.
- En la versión nueva, cambiar un truco innato muestra su mejora, con el
  mismo rótulo que la ficha y el Códice. El formulario de un conjuro propio
  llama a ese campo mejora de espacio superior o de truco.

### Eliminado

- Sin cambios.

## [1.2.0+1] - 2026-11-14

### Nuevo

- Las reglas generales del Quiz suman habilidades, maestrías y propiedades
  de arma, el daño de las armas y la CA y el tipo de las armaduras.
- En el Cuaderno, el DM acomoda las entradas de cada capítulo arrastrándolas,
  también en un capítulo cerrado; lo nuevo entra al final. Un combate o una
  subida de nivel sin capítulo se manda a uno desde su menú.

### Modificado

- Las acciones de las invocaciones muestran en placas la salvación, la
  curación, los PG temporales y el área, como ya mostraban el acierto y el
  daño de un ataque (el Cañón Arcano, el Defensor de Acero, el corcel, los
  espíritus y el ciempiés gigante).
- Editar una nota del Cuaderno ya no la manda al final del capítulo cuando el
  capítulo tiene un orden propio.
- Los capítulos pasan al esquema 3; los anteriores se leen sin orden propio.
- El Quiz corrige preguntas que tenían más de una respuesta o que se
  delataban: la CA de la armadura incluye el modificador de Destreza, el daño
  versátil no se ofrece como otra opción, los alcances «Personal» no se mezclan
  con «Personal (forma)», y un estado que incluye a otro no se usa de
  distractor. Las preguntas de clase nombran la clase, también en multiclase y
  para rasgos de niveles que todavía no se tienen. Cambiar de idioma a mitad
  de ronda no cambia las preguntas, solo el texto.

### Eliminado

- Sin cambios.

## [1.3.0+1] - 2026-11-16

### Nuevo

- En la sección PNJ de una campaña, el DM acomoda los PNJ arrastrándolos
  (o con Alt más una flecha), como los personajes de la Mesa. El orden se
  guarda en la campaña (esquema 4 en `dnd_engine`) y el servidor lo poda de
  lo que recibe el jugador.
- El Quiz se responde con las teclas A–D o 1–4.
- El Quiz pregunta hasta qué distancia te movés con un conjuro de alcance
  Personal que te teletransporta una distancia fija: Paso Brumoso (30 pies) y
  Paso Arbóreo (500 pies).

### Modificado

- Las preguntas de nivel de una progresión preguntan el contador («¿En qué
  nivel de Brujo conocés 7 Invocaciones Sobrenaturales?», «¿En qué nivel de
  Bárbaro tenés 4 usos de Furia?») en vez del nombre con paréntesis. «¿En qué
  nivel obtenés X?» queda para la primera vez que se obtiene el rasgo.
- El Quiz ya no pregunta el alcance cuando la respuesta es «Personal» sin
  área.
- Varios conjuros de 2024 con alcance Personal declaran el área que trae el
  manual: emanación, cono, línea, cubo o esfera. Controlar el Clima es una
  esfera de 5 millas.
- En /v2, las listas de tarjetas se acomodan con una animación en vez de
  saltar: los personajes, la Mesa, los capítulos, las entradas del Cuaderno y
  los PNJ de la campaña al ordenar, filtrar, sumar o quitar.
- Abrir y cerrar la ficha desde el dashboard, y cambiar de campaña o de
  sección en el Modo DM, es un fundido corto; el selector de modo desliza su
  fondo; los menús se abren desde su botón; botones y tarjetas responden al
  pasar el mouse y al apretar. Con «reducir movimiento», nada se mueve.
- El foco del teclado ya no se pierde al borrar, echar, quitar, empezar o
  cerrar algo, al responder el Quiz ni al abrir una entrada del Códice en el
  teléfono, y el veredicto del Quiz se anuncia al lector de pantalla.
- En el Códice, con la lista y la entrada lado a lado, la página queda fija y
  cada columna tiene su propio scroll.
- Corregido: el hover dorado de varias tarjetas, el borde del capítulo en
  curso y los acentos del Cuaderno no se veían.

### Eliminado

- Sin cambios.

## [1.4.0+1] - 2026-11-18

### Nuevo

- En la Biblioteca del DM de /v2 podés crear escenarios privados con un nombre,
  una imagen, una descripción y enlaces a fichas de personajes.

### Modificado

- La Biblioteca de PNJ ahora se llama Biblioteca y tiene pestañas para PNJ y
  Escenarios.

### Eliminado

- Sin cambios.

## [1.5.0+1] - 2026-11-19

### Nuevo

- En las notas del Cuaderno y en el objetivo de un capítulo, escribir @ abre la
  lista de personajes, PNJ y escenarios para nombrarlos, primero los de la
  campaña. Si no existe, se puede crear ahí mismo y la mención entra sola.
- Tocar una mención abre su ficha corta en un panel lateral, sin dejar la
  pantalla ni perder el borrador.
- El Cuaderno muestra el objetivo del capítulo abierto arriba de sus entradas.

### Modificado

- Los escenarios de la Biblioteca muestran su portada, sus personajes con
  retrato y se filtran por campaña; las tarjetas se ordenan arrastrando y la
  ficha sigue a la de un PNJ.
- El jugador lee las menciones de las notas compartidas sin la @.

### Eliminado

- Sin cambios.

## [1.6.0+1] - 2026-11-19

### Nuevo

- El combate tiene lugar: bajo el título de Combate se elige un escenario de la
  Biblioteca, primero los usados en la campaña, o se crea uno. Al terminar, el
  Cuaderno dice dónde se peleó y el lugar abre su ficha en el panel.

### Modificado

- Los escenarios que ya fueron lugar de un combate cuentan como usados en la
  campaña al nombrarlos con @.

### Eliminado

- Sin cambios.

## [2.0.0] - 2026-11-20

### Nuevo

- El Quiz repasa primero lo que fallaste. El progreso queda en este dispositivo
  y se puede borrar.

### Modificado

- La aplicación nueva es la única: se abre en la dirección de siempre, sin
  `/v2` (por ejemplo, `/personajes`). Los enlaces y marcadores viejos con
  `/v2` llevan a la misma pantalla.
- Con «Animaciones» apagadas en Ajustes, los botones y las placas ya no se
  hunden al apretarlos.
- Si se apaga un modo de la ficha antes de que termine el destello, la próxima
  vez que se prende vuelve a animarse.
- Los pasos de la bienvenida del Modo DM ya no parpadean al aparecer.
- Al cambiar de pantalla sin animación, el foco llega igual al título.
- En el Quiz, los tipos con más preguntas salen más seguido.

### Eliminado

- La versión anterior de la aplicación (Flutter) y el ajuste «Usar la versión
  anterior».
- La opción de mantener la pantalla encendida, que solo existía en la versión
  anterior.

## [Unreleased]

### Nuevo

- Sin cambios.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.1.0] - 2026-11-25

### Nuevo

- Encuadre del medallón: en el retrato de la ficha, «Encuadrar el medallón»
  deja mover y agrandar un círculo sobre la imagen, como en los avatares de
  Discord. Cada retrato guarda su encuadre, y el medallón de la ficha, de
  Mis personajes, de la Mesa y del Quiz lo respeta.

### Modificado

- La ficha de personaje pasa al esquema 26 por el encuadre de los retratos; las
  fichas anteriores se leen sin cambios y la migración es automática. Los
  respaldos todavía no incluyen el encuadre.
- En la ficha de un escenario, los «@Nombre» de la descripción llevan a la
  ficha del personaje, PNJ o escenario nombrado.
- Al cerrar sesión, o al entrar sin sesión, la aplicación lleva directo al
  inicio de sesión en vez de mostrar un aviso con un botón.

### Eliminado

- Sin cambios.

## [2.2.0] - 2026-11-26

### Nuevo

- Adornos de clase en la ficha: las placas de Puntos de golpe, Iniciativa,
  Velocidad y Competencia llevan un dibujo animado propio de la clase y el
  borde de su color. La animación corre una sola vez y respeta el movimiento
  reducido.

### Modificado

- Cambia el color de casi todas las clases (`dnd_engine`, catálogo), también
  en el medallón y en todo lo que ya lo usaba.

### Eliminado

- Sin cambios.

## [2.3.0] - 2026-11-26

### Nuevo

- «Personalizar ficha»: un panel donde se prenden o apagan los adornos y se
  elige, para cada esquina, la clase y el color. El estilo se guarda con el
  personaje y el DM lo ve igual.
- En multiclase, cada esquina es de una clase y el borde de las placas pasa en
  diagonal de un color al otro.

### Modificado

- «Acomodar tarjetas» pasa a «Personalizar ficha»: las tarjetas se acomodan y
  su orden se restaura con ese panel abierto.
- El medallón de la ficha y el rombo del separador toman el color de la esquina
  de arriba.
- Los adornos de clase se vuelven a animar cada vez que se abre la ficha, y no
  solo después de recargar la página.
- La ficha de personaje pasa al esquema 27 por el estilo (`dnd_engine`); las
  anteriores se leen sin cambios.

### Eliminado

- La barra «Acomodando las tarjetas».

## [2.4.0] - 2026-11-26

### Nuevo

- Cada ataque y cada conjuro de la ficha lleva delante un ícono de forma y color
  según lo que cuesta: acción, acción adicional, reacción o tiempo largo.
- «Lista completa de conjuros», en Personalizar ficha → Todas mis fichas: la
  lista de Combate muestra todo agrupado por nivel, sin seguir a la celda de
  espacios.

### Modificado

- El ataque con acción adicional se marca con su ícono y ya no con una etiqueta.

### Eliminado

- Sin cambios.

## [2.5.0] - 2026-11-27

### Nuevo

- En el Modo DM, los capítulos se reordenan tomando la tarjeta, igual que los
  personajes de la Mesa y los PNJ. El orden se guarda en la campaña y el
  jugador no lo recibe.

### Modificado

- El puntaje de característica escrito a mano en la creación acepta números de
  dos dígitos sin tener que llegar con las flechas.
- La campaña pasa al esquema 5 por el orden de los capítulos (`dnd_engine`);
  las anteriores se leen sin cambios.

### Eliminado

- Sin cambios.

## [2.6.0] - 2026-11-27

### Nuevo

- «Ajustar características»: desde «Revisar», un aviso de característica fuera
  de rango deja corregir los puntajes base sin rehacer el personaje.

### Modificado

- «Revisar» ofrece «Resolver» en los avisos de arma y armadura (lleva al
  Inventario) y en los de conjuros fuera de lista o de nivel (lleva a la
  pantalla de conjuros).

### Eliminado

- Sin cambios.

## [2.7.0] - 2026-11-27

### Nuevo

- Guion del capítulo en el Modo DM: una línea de hitos y de bifurcaciones de
  2 a 4 caminos, con notas de seis tipos (Leer en voz alta, Lore, Secreto,
  Tirada, Reacción e Idea) y vínculos a PNJ, escenarios, objetos, combates
  preparados y escenas de música. Los jugadores nunca lo ven.
- Modo «En juego»: marcar hitos alcanzados, elegir por qué camino sigue la
  mesa, volver a un hito, escribir notas desde el hito, compartir con los
  jugadores una nota de Leer en voz alta, de lore o un secreto, y empezar un
  combate preparado.
- Guiones en la Biblioteca: un mismo guion se usa en otras campañas, cada
  capítulo con su propio progreso, y «Duplicar» separa una copia sin perder
  lo avanzado.

### Modificado

- El Cuaderno pasa a ser el Registro de cada capítulo: cada capítulo tiene su
  página y, si tiene guion, las notas, los combates y las subidas de nivel se
  agrupan bajo el hito en que pasaron. Los enlaces viejos al Cuaderno llevan
  al Registro.
- Los combates y las subidas de nivel que no cuelgan de ningún capítulo están
  en «Sin capítulo», al final de la lista de Capítulos.

### Eliminado

- La sección Cuaderno de la barra lateral del Modo DM, reemplazada por el
  Registro de cada capítulo.

## [2.8.0] - 2026-11-30

### Nuevo

- Tocar un ataque en la ficha abre su detalle: qué es el número en oro, de dónde
  sale cada parte del bonificador de ataque y del daño, el daño crítico, el
  alcance, la maestría, las propiedades del arma y la descripción del objeto
  mágico.

### Modificado

- La etiqueta de maestría de un ataque ya no abre su propio diálogo: la regla
  está en el detalle del ataque.
- El motor entrega el desglose de cada ataque (`dnd_engine`).
- En los desgloses de características e iniciativa, las cifras de cada renglón
  van más livianas y solo el total queda en negrita.

### Eliminado

- Sin cambios.

## [2.9.0] - 2026-12-01

### Nuevo

- En las salvaciones de muerte, «20 natural» levanta al personaje con 1 PG y
  «1 natural» cuenta como dos fallos.
- Con tres éxitos, la ficha muestra «Estable» en lugar de los puntos: el
  personaje ya no tira hasta que se cura o recibe daño.

### Modificado

- El motor aplica el 20 y el 1 naturales y guarda si el personaje está
  estable (`dnd_engine`). Las fichas guardadas antes se leen como no estables.

### Eliminado

- Sin cambios.

## [2.10.0] - 2026-12-01

### Nuevo

- La ficha anota la Inspiración Bárdica que da un bardo: se elige el dado
  (d6, d8, d10 o d12) y tocarla lo gasta. Es uno solo a la vez y los
  descansos lo borran, porque dura una hora.

### Modificado

- El motor guarda el dado de Inspiración Bárdica y rechaza los que no son de
  la tabla del bardo (`dnd_engine`). Las fichas guardadas antes se leen sin
  dado.

### Eliminado

- Sin cambios.

## [2.11.0] - 2026-12-01

### Nuevo

- Recibir daño concentrado pide la salvación de Constitución: la ficha muestra
  la CD (10 o la mitad del daño, la mayor, hasta 30), el bono y «La superé» /
  «La fallé». Cada daño es una tirada aparte y fallarla termina la
  concentración.
- La Mesa y el Combate del DM muestran la tirada que debe cada jugador, con la
  próxima CD y cuántas le quedan. El Combate suma la concentración a la línea
  del jugador.

### Modificado

- El motor anota las salvaciones de concentración pendientes y las vacía al
  terminar o cambiar la concentración (`dnd_engine`). Las fichas guardadas
  antes se leen sin tiradas pendientes.
- La línea de concentración de la ficha se rompe al terminarla, como en la
  Mesa.

### Eliminado

- Sin cambios.

## [2.12.0] - 2026-12-01

### Nuevo

- La ficha de un jugador en la Mesa del DM suma la pestaña Trasfondo, con el
  trasfondo que el jugador escribió en su Diario. Las entradas del Diario
  siguen siendo solo del jugador.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.13.0] - 2026-12-02

### Nuevo

- El aviso de subida de nivel del Registro se abre y muestra al DM los cambios:
  el dado de golpe, la subclase, la dote o mejora, los conjuros que entraron y
  salieron, los rasgos nuevos y los números que cambiaron en la ficha. Los
  avisos anteriores a esta versión no lo tienen.
- El servidor guarda con cada subida la ficha de antes y de después, sin el
  Diario, el trasfondo, los retratos ni las monedas (`dnd_server`), y el motor
  las compara (`dnd_engine`).

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.14.0] - 2026-12-03

### Nuevo

- La pestaña Inventario suma la vista «Equipo», opcional: la armadura, el
  retrato con la CA, el escudo y las armas a mano; lo sintonizado y lo que está
  en uso; la mochila en casillas, y el detalle de lo elegido al costado (en el
  teléfono, en una hoja inferior). La lista sigue siendo la vista de siempre y
  la elección queda guardada en el dispositivo.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.15.0] - 2026-12-03

### Nuevo

- El DM ve el inventario de cada jugador en su ficha de la Mesa, en solo
  lectura y con las dos vistas. Las notas de los objetos no se muestran.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.15.1] - 2026-12-03

### Nuevo

- Sin cambios.

### Modificado

- El DM ve y calcula bien los objetos y demás homebrew que usan las fichas de
  sus jugadores (los que les regaló y los propios) en la Mesa, el Combate y la
  ficha del miembro. Antes figuraban como «No está en el catálogo».

### Eliminado

- Sin cambios.

## [2.15.2] - 2026-12-03

### Nuevo

- Sin cambios.

### Modificado

- El detalle de una subida de nivel, en el Registro del DM, reconoce el homebrew
  que usaba la ficha del jugador.

### Eliminado

- Sin cambios.

## [2.16.0] - 2026-12-03

### Nuevo

- Las armas, armaduras y escudos del inventario pueden llevar un nombre propio
  («Nombre…» en el menú del objeto). Debajo se lee qué objeto es, también en los
  ataques, y el buscador lo encuentra por los dos. De un montón se nombra uno.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.17.0] - 2026-12-07

### Nuevo

- Veinticinco criaturas de *Eberron: Forge of the Artificer* en el bestiario
  del DM: agentes de las casas marcadas por el dragón, la Garra Esmeralda, el
  Sueño Oscuro, Daask, Boromar, Tarkanan, umbragen y vulkoori.
- Monturas y vehículos para comprar o anotar en el inventario: animales,
  sillas, alimento, vehículos tirados por animales y barcos, con su capacidad
  de carga o su perfil en la descripción. Animales y vehículos no suman a la
  carga del personaje.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.18.0] - 2026-12-07

### Nuevo

- Contenedores en la mochila: lo que llevás puede ir suelto o guardado en una
  mochila, un saco, una aljaba o una Bolsa de contención, con «Mover a» en el
  menú de cada objeto. Cada contenedor muestra cuánto lleva de su capacidad y
  avisa en carmesí si se pasa, sin impedirlo. Lo que va en una Bolsa de
  contención, un Morral práctico o un Agujero portátil no suma a la carga.
- Los paquetes se abren solos al recibirlos (creación, compra y «Agregar»): la
  mochila llega con lo que trae adentro. Un paquete de una ficha anterior se
  abre con «Abrir paquete».

### Modificado

- La mochila ya no se agrupa por familia: lo suelto va en una sola lista y
  cada contenedor, debajo, con lo suyo. Borrar o vender un contenedor deja
  su contenido suelto.

### Eliminado

- Sin cambios.

## [2.19.0] - 2026-12-07

### Nuevo

- La Vista Equipo del inventario muestra los contenedores: una fila de pills
  elige qué mirar, «Sueltos» o cada contenedor con su carga, y con un
  contenedor elegido se ve su barra de capacidad y de qué paquete vino. El
  buscador encuentra en toda la mochila y dice en qué contenedor está cada
  cosa. El detalle de un contenedor muestra su capacidad.
- «Mover a» y «Abrir paquete» en el menú del detalle de la Vista Equipo.

### Modificado

- En la Vista Equipo, borrar un contenedor con algo adentro pregunta antes,
  como en la lista.

### Eliminado

- Sin cambios.

## [2.20.0] - 2026-12-07

### Nuevo

- «Exportar Markdown» baja la ficha como un archivo Markdown para dárselo a un
  asistente de IA sin explicarle el personaje desde cero: números ya
  calculados, estado actual, rasgos con su descripción, conjuros, inventario y
  trasfondo. El jugador lo encuentra en las acciones de su ficha, con el Diario
  incluido; el DM, en la ficha de un miembro de la Mesa, con lo mismo que ve
  en pantalla (sin el Diario ni las notas de los objetos).

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.21.0] - 2026-12-09

### Nuevo

- Baratija en la creación del personaje: en el paso Equipo, un bloque nuevo
  deja tirar un d100 o elegir de la tabla de las 100 baratijas del manual (con
  buscador por texto o número). La elegida entra a la mochila como un objeto
  «Baratija» sin peso ni costo, con su texto en la nota. Es opcional y no
  frena el paso. Componente afectado: `dnd_engine` (catálogo `trinkets` y
  acción `setTrinket` del borrador).
- Los personajes ya creados, que nacieron sin baratija, reciben el aviso
  «Te queda 1 cosa por elegir»: «Revisar» lleva a Elecciones, donde se tira, se
  elige de la tabla o se dice «No quiero baratija». Las fichas nuevas no lo
  reciben: quien termina sin baratija ya decidió. Las fichas anteriores se
  leen sin cambios, sin migración.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.22.0] - 2026-12-09

### Nuevo

- Renombre con las casas dragonmarcadas de Eberron (Forge of the Artificer),
  como regla opcional por personaje, apagada por defecto: se enciende en
  Elecciones → Origen. Con ella, la pestaña Personaje suma la tarjeta
  «Renombre», un bloque por casa con su rango (Favorecido, Reconocido,
  Celebrado o Preeminente), los favores pedidos, el estipendio, la barra hacia
  el rango siguiente, de dónde sale el puntaje y los beneficios alcanzados,
  generales y propios de la casa. El motor calcula el puntaje desde el
  trasfondo (Heredero +5, Agente de Casa +3) y las dotes de marca tomadas en una
  Mejora de Característica; el jugador anota lo ganado en misiones y los
  favores. La casa del Agente de Casa, de la Marca de Sombra y del Don de
  Siberys la elige el jugador, y quien tiene la Marca Aberrante marca qué casas
  saben de ella (−2). Componentes afectados: `dnd_engine` (catálogos
  `renown_ranks` y `dragonmarked_houses`, `RenownState`, `computeRenown` y
  cinco acciones de ficha) y `dnd_web`.

### Modificado

- La tarjeta «Renombre» entra en la tercera columna del orden de fábrica de
  Personaje, después de «Rasgos y dotes». Las fichas con un orden guardado la
  reciben al final de su columna de fábrica.
- «Cambiar elecciones» también aparece en una ficha con trasfondo de casa, de
  Agente de Casa o con una dote de marca, aunque no tenga nada por reemplazar.

### Eliminado

- Sin cambios.

## [2.23.0] - 2026-12-09

### Nuevo

- El DM puede avisarle renombre a un personaje de su mesa: en el ⋮ de la tarjeta
  de la Mesa, «Renombre…» (solo si el personaje lleva la regla del renombre y
  al menos una casa) abre un diálogo para elegir cuánto (de lo ganado en esa
  casa hacia abajo, hasta +20) y, si quiere, por qué, con la vista previa del
  puntaje y del cambio de rango. Es un aviso: el DM no escribe la ficha. Al
  jugador le llega un diálogo con el escudo de la casa; con «Anotarlo en la
  ficha» suma el renombre en su propia ficha, y con «Ahora no» el aviso queda
  arriba de la tarjeta Renombre, con «Anotar» y «Descartar». Componentes
  afectados: `dnd_engine`, `dnd_server` (tabla `renown_grants`, migración
  `0019`, y las rutas de aviso y bandeja) y `dnd_web`.

### Modificado

- El renombre ganado en misiones acepta saltos de hasta 20 en una sola
  acción, y un resultado negativo queda en 0 en vez de rechazarse. Los favores
  siguen moviéndose de a uno.

### Eliminado

- Sin cambios.

## [2.24.0] - 2026-12-09

### Nuevo

- El Códice explica el Renombre con las casas dragonmarcadas: una entrada nueva
  en el Glosario, en «Tu personaje», con los rangos, cómo se arma el puntaje y
  qué se anota a mano.
- Un tutorial de tres páginas sale la primera vez que la ficha propia muestra
  la tarjeta Renombre: qué es, qué anota el jugador y cómo llegan los avisos
  del DM.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.25.0] - 2026-12-09

### Nuevo

- El Glosario del Códice suma 107 términos del glosario de reglas del SRD 5.2.1,
  resumidos con ejemplos cuando ayudan: acciones, movimiento y entorno (cobertura,
  terreno difícil, saltos, peligros, sentidos), áreas de efecto, criaturas y
  objetos, y términos de mesa y campaña, además de más reglas de combate y magia.
  Llevan la procedencia SRD 5.2.1 y, al pie de la lista, la atribución CC BY 4.0.

### Modificado

- La lista del Glosario agrega los grupos Acciones, Movimiento y entorno, Áreas de
  efecto, Criaturas y objetos, y Mesa y campaña, y numera con lugar para tres
  dígitos.

### Eliminado

- Sin cambios.

## [2.26.0] - 2026-12-10

### Nuevo

- El Códice suma el grupo «Para el DM», con las Herramientas del DM del SRD 5.2.1:
  trampas con sus tablas por nivel, enfermedades mágicas, maldiciones, efectos
  ambientales, miedo y estrés psicológico y las reglas de venenos. Es material de
  consulta: nada se aplica solo en la ficha ni en el combate.
- Los 14 venenos de ejemplo se pueden comprar y llevar en el inventario; están en
  Equipo, con su precio por dosis.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.27.0] - 2026-12-10

### Modificado

- En el Códice y en los paneles de detalle, los objetos mágicos se leen con
  sus tablas, rótulos en negrita y viñetas.

### Corregido

- Las tablas de 40 objetos mágicos, que salían con las columnas mezcladas o en
  un solo renglón. En inglés suman sus encabezados, y la Vela de invocación
  recupera los nombres de los planos.

## [2.28.0] - 2026-12-10

### Nuevo

- El Códice suma la categoría «Servicios y nivel de vida»: nivel de vida,
  comida, bebida y alojamiento, asalariados y conjuros pagados.
- «Herramientas del DM» suma las reglas de fabricación (objetos no mágicos,
  pociones de curación, pergaminos y objetos mágicos) y los objetos mágicos
  conscientes.
- La cerveza, las seis comidas, el pan, el queso y los dos vinos se pueden
  comprar como equipo.

## [2.29.0] - 2026-12-10

### Nuevo

- Golpes Benditos (Clérigo) y Furia Elemental (Druida) se eligen en la ficha; con
  Lanzamiento Potente, la Sabiduría aparece sumada en cada truco que hace daño.
- Afinidad Elemental (Hechicero Dracónico) y Resistencia Infernal (Brujo Infernal)
  piden el tipo de daño y suman la resistencia; la Infernal se puede cambiar.
- Con Secretos Mágicos, el Bardo puede preparar conjuros de Clérigo, Druida y Mago.
- Talento Fiable y Poderío Indómito muestran el total mínimo («mín. 15») junto a
  las habilidades y salvaciones que corresponden.
- El Rebanaalmas tiene sus Hojas Psíquicas entre los ataques.
- Hablante de la Naturaleza suma Comunión con la Naturaleza (solo como ritual),
  Ilusiones Mejoradas suma Ilusión Menor, Aura de Celeridad suma 10 pies de
  velocidad y Defensas Seductoras, la inmunidad a hechizado.

### Modificado

- Resistencia Infernal ya no dice que solo vale contra daño no mágico.

### Eliminado

- Sin cambios.

## [2.30.0] - 2026-12-11

### Nuevo

- Cada campaña puede tener un mapa, en la sección «Mapa» del Modo DM: subís la
  imagen y marcás en ella los lugares de tus Escenarios, cada uno con un «Texto
  para la mesa» que es lo único que leen tus jugadores además del nombre y la
  portada.
- Una niebla tapa el mapa y la vas destapando (o volviendo a tapar) con un
  pincel, o toda de una vez. También podés ocultar un lugar aunque esté
  destapado.
- Ubicás a los personajes de tu grupo y los movés, igual que a los lugares,
  arrastrándolos.
- Vos elegís si el mapa está visible u oculto para los jugadores, y con
  «Mostrar a la mesa» lo ponés a pantalla completa en tu dispositivo.
- Cuando está visible, el jugador lo ve en la pestaña Campaña de su ficha y se
  actualiza solo. No le llegan los lugares ocultos ni los que tapa la niebla, ni
  dónde están los demás personajes que quedan bajo ella.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.31.0] - 2026-12-11

### Nuevo

- Una campaña puede tener varios mapas (por ejemplo, uno por ciudad o por acto),
  cada uno con su nombre, su niebla, sus lugares y sus personajes. Se cambia
  entre ellos desde la sección «Mapa», y ahí mismo se crean, renombran y borran.

### Modificado

- El interruptor «Visible para los jugadores» es de cada mapa, y prender uno
  apaga el que estaba: los jugadores ven siempre uno solo, el que está en la
  mesa.
- Los mapas que ya existían toman el nombre de su campaña.
- «Quitar mapa» ahora se llama «Borrar mapa».

### Eliminado

- Sin cambios.

## [2.32.0] - 2026-12-14

### Nuevo

- En la ficha del jugador, la tarjeta del mapa muestra el nombre del mapa que
  está en la mesa («Mapa · La cripta»), y se actualiza si el DM lo renombra.

### Modificado

- Al cambiar el mapa de la mesa, el jugador ya no puede ver la imagen del mapa
  anterior: dos mapas con el mismo número de imagen compartían la caché.
- Si dos pestañas del DM ponen dos mapas distintos en la mesa a la vez, la
  segunda recibe el aviso de que el mapa cambió en vez de un error, y el
  selector vuelve a marcar cuál está en la mesa.

### Eliminado

- Sin cambios.

## [2.33.0] - 2026-12-14

### Nuevo

- Sin cambios.

### Modificado

- En la ficha, si el personaje está en más de una campaña, la pestaña Campaña
  muestra una pestaña por mesa en vez de apilarlas: se cambia de una a otra sin
  bajar hasta el final. Con una sola campaña se ve como antes.

### Eliminado

- Sin cambios.

## [2.34.0] - 2026-12-14

### Nuevo

- El mapa de la campaña se puede acercar y recorrer en las tres vistas (el Modo
  DM, «Mostrar a la mesa» y la ficha del jugador): con la rueda o dos dedos,
  arrastrando y con los botones de la esquina.
- Las fichas del mapa muestran el retrato de cada personaje. Quien no tiene, sigue
  con sus iniciales.
- En la ficha del jugador, «Mi personaje» acerca el mapa y lo centra en su ficha.
- El DM puede «Señalar» un punto del mapa: los jugadores ven un pulso ahí
  durante unos segundos.

### Modificado

- En el teléfono, el mapa del jugador ya no se recorre deslizando de costado: se
  arrastra.

### Eliminado

- Sin cambios.

## [2.35.0] - 2026-12-16

### Nuevo

- Con un combate abierto, la ficha propia y el combate del DM no dejan que el
  teléfono apague la pantalla.
- El teléfono vibra al llegar tu turno (donde el navegador lo permite) y el
  título de la pestaña dice «Seguís vos» o «Es tu turno», también con otra
  pestaña al frente: durante el combate el turno se sigue consultando con la
  pestaña oculta.

### Modificado

- Las filas que se deslizan de costado en el teléfono (familias del catálogo,
  pestañas de la Campaña, fila del Equipo, pasos de los asistentes y clases de
  la subida de nivel) se desvanecen del lado donde queda más, y cada
  deslizamiento frena con un elemento entero.

### Eliminado

- Sin cambios.

## [2.39.0] - 2026-12-18

### Nuevo

- El conector edita campañas y capítulos (nombre, premisa, objetivo y lo que
  otorga el capítulo) y crea PNJ con bloque de criatura o con ficha de
  personaje de nivel 1, armada con el mismo creador que la app.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.38.0] - 2026-12-18

### Nuevo

- El conector del asistente crea campañas, capítulos, escenarios y escenas de
  música, para preparar una campaña desde cero sin salir del chat.
- El conector cambia el estado de campañas (en curso, en pausa, terminada),
  capítulos (planificado, en marcha, cerrado, con su aviso a los jugadores) y
  PNJ (vivo, muerto, desconocido) con las mismas reglas que la app.

### Modificado

- Las respuestas del conector llevan los datos también como texto, para los
  asistentes que no leen el contenido estructurado (Gemini).

### Eliminado

- Sin cambios.

## [2.37.0] - 2026-12-18

### Nuevo

- Ajustes suma «Conectar con tu Asistente IA»: la URL del conector y el client
  ID para copiar, y un interruptor que deja escribir al asistente.

### Modificado

- El conector lee siempre lo de la propia cuenta y escribe solo si la persona
  prendió el interruptor de Ajustes; con él apagado, el asistente recibe un
  aviso de dónde activarlo. Las cuentas que ya escribían tienen que prenderlo.

### Eliminado

- Los roles de Zitadel para leer y escribir por el conector: ya no hay que
  otorgarlos por cuenta.

## [2.36.0] - 2026-12-18

### Nuevo

- El conector de Claude trabaja con los guiones del Modo DM: lista y lee la
  Biblioteca, crea y edita guiones (hitos, bifurcaciones, notas y vínculos),
  los asigna a un capítulo, avanza hitos, elige caminos y comparte notas con
  los jugadores, con las mismas reglas que la app.

### Modificado

- Las instrucciones del conector son una guía completa para la IA: por dónde
  arrancar, qué no se negocia, qué se hace solo en la app y cómo se usa el
  guion; cada herramienta explica de dónde sale cada id y qué devuelve.
- Por el conector, un jugador ve de su campaña lo mismo que en la ficha: el
  capítulo en curso y las notas que compartió el DM, que antes faltaban.
- La ficha del conector suma habilidades, rasgos, resistencias, idiomas,
  monedas e inventario.
- Las notas que crea el conector se pueden compartir con los jugadores.

### Eliminado

- Sin cambios.

## [2.40.0] - 2026-12-18

### Nuevo

- El conector arma y lleva el combate de una campaña: suma jugadores,
  monstruos y PNJ, arranca con la iniciativa, pasa turnos, ajusta PG, notas,
  ventaja y acciones legendarias, y lo cierra o lo descarta.

### Modificado

- `ver_campana` devuelve el `memberId` de cada jugador, para sumarlo al
  combate.

### Eliminado

- Sin cambios.

## [2.41.0] - 2026-12-21

### Nuevo

- El conector edita homebrew, escenas de música y escenarios, y lista los
  escenarios de la Biblioteca.
- El conector edita y borra notas del Registro.
- El conector manda avisos sueltos a un jugador: Inspiración Heroica, renombre
  y objetos.
- El conector edita fichas propias con las mismas acciones que la app: subir
  de nivel (con el asistente de la app, y el DM lo ve en su Cuaderno), monedas,
  objetos, compras y ventas, equipo y conjuros.
- El conector lee y edita los mapas de campaña: lugares, fichas de los
  jugadores, niebla y si lo ven los jugadores.

### Modificado

- `actualizar_pnj` reemplaza también el bloque de criatura de un PNJ de tipo
  bloque.

### Eliminado

- Sin cambios.

## [2.42.0] - 2026-12-21

### Nuevo

- El conector lee la ficha calculada de un jugador de una campaña que dirige
  la cuenta (`ver_jugador`), solo para lectura.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.42.1] - 2026-12-21

### Nuevo

- Sin cambios.

### Modificado

- `ver_personaje` y `ver_jugador` devuelven también el trasfondo, la historia,
  el alineamiento, el rasgo de personalidad y las entradas del Diario.

### Eliminado

- Sin cambios.

## [2.42.2] - 2026-12-21

### Nuevo

- Sin cambios.

### Modificado

- `ver_personaje` y `ver_jugador` devuelven también las subclases, los trucos
  y conjuros elegidos de cada clase (preparados o conocidos, y los que concede
  un rasgo), los conjuros innatos, las dotes y las competencias con
  herramientas.
- `ver_jugador` ya no devuelve el Diario del jugador: es privado, y ni el DM lo
  ve en la app. Solo `ver_personaje`, con una ficha propia, lo incluye.

### Eliminado

- Sin cambios.

## [2.42.3] - 2026-12-21

### Nuevo

- Sin cambios.

### Modificado

- `crear_homebrew` y `editar_homebrew` rechazan un conjuro nombrado por su
  nombre en vez de su id: en la ficha quedaba como un conjuro sin nombre ni
  nivel que no se cruzaba con el catálogo.

### Eliminado

- Sin cambios.

## [2.43.0] - 2026-12-23

### Nuevo

- El retrato de un PNJ también se encuadra: «Encuadrar el medallón», en su
  taller de retratos, elige qué parte de la imagen muestra el círculo.

### Modificado

- Importar un PNJ conserva el encuadre de sus retratos.
- Los PNJ pasan al esquema 4; los anteriores se leen sin cambios.

### Eliminado

- Sin cambios.

## [2.43.1] - 2026-12-23

### Nuevo

- Sin cambios.

### Modificado

- Los medallones de Escenarios y del panel de menciones respetan el encuadre
  del retrato, tanto en los PNJ como en los personajes de los jugadores.

### Eliminado

- Sin cambios.

## [2.44.0] - 2026-12-23

### Nuevo

- El conector de Claude vincula imágenes: `vincular_imagen` pone la portada de
  un escenario o el retrato principal de un PNJ o de un personaje propio, a
  partir de la dirección https pública de un archivo. Milantus guarda su copia.
- El asistente también puede subir un archivo de tu computadora:
  `pedir_subida_imagen` le da un enlace de un solo uso que vence a los 10
  minutos. Hace falta un asistente que pueda leer el archivo y ejecutar
  comandos, como Claude Code.

### Modificado

- `listar_escenarios` dice si cada escenario tiene portada.

### Eliminado

- Sin cambios.

## [2.45.0] - 2026-12-23

### Nuevo

- El conector de Claude edita la ficha de un PNJ propio: le da objetos del
  catálogo o de tu homebrew, lo equipa, le cambia los conjuros y lo sube de
  nivel, con `editar_ficha`, `opciones_nivel` y `ver_personaje`.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.

## [2.46.0] - 2026-12-28

### Nuevo

- Los PNJ de la campaña se ubican en el mapa igual que los personajes: están en
  el mismo panel, debajo de los jugadores. Los jugadores ven su retrato cuando no
  los tapa la niebla, pero no su nombre.

### Modificado

- El panel de personajes del mapa separa «Jugadores» y «PNJ».
- El conector de Claude también ubica y saca PNJ del mapa.

### Eliminado

- Sin cambios.

## [2.47.0] - 2026-12-28

### Nuevo

- «Abrir en otra pantalla», en el mapa del Modo DM: el mapa que ven los
  jugadores, solo, en su propia pestaña, para dejarlo fijo en un monitor o una
  tele. Sigue los cambios del DM a los pocos segundos: niebla, fichas, lugares,
  lo que señala y el mapa que está en la mesa.
- «Pantalla completa», ahí y en «Mostrar a la mesa», para sacar también las barras
  del navegador.

### Modificado

- Con el mapa a la vista de la mesa, la pantalla no se apaga sola.

### Eliminado

- Sin cambios.

## [2.47.1] - 2026-12-28

### Nuevo

- Sin cambios.

### Modificado

- «Mostrar a la mesa», en el mapa del Modo DM, abre el mapa en vivo en su propia
  pestaña: es lo que hacía «Abrir en otra pantalla». Muestra el mapa que está
  visible para los jugadores.

### Eliminado

- El botón «Abrir en otra pantalla», que quedó unido a «Mostrar a la mesa».

## [2.48.0] - 2026-12-28

### Nuevo

- «Dar oro…», en el menú de cada personaje de la Mesa: el DM reparte oro a uno, a
  varios o a toda la mesa sin cerrar un capítulo. A cada jugador le llega un aviso
  y lo suma a su bolsa desde Inventario con un toque.

### Modificado

- Sin cambios.

### Eliminado

- Sin cambios.
