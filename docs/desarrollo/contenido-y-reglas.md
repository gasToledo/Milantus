# Contenido y reglas

Guía vigente para modificar el catálogo de D&D de Milantus. Reemplaza las
instrucciones de corrección y la auditoría acumulativa de 2024, que mezclaban
estado actual con tareas ya cerradas.

## Alcance

Milantus implementa las reglas de 2024 y se mantiene únicamente como aplicación
web. Un cambio de contenido debe funcionar en todas las capas que alcance:
catálogo, dominio, personaje, compilador, servidor, cliente web y pruebas.

No se agrega compatibilidad de escritorio o móvil. Antes de crear un mecanismo,
se reutilizan los efectos y modelos existentes. Los campos nuevos son opcionales
cuando haga falta conservar compatibilidad con JSON anterior.

## Fuentes y precedencia

Las fuentes responden preguntas distintas:

1. El libro oficial de 2024 aplicable —Player's Handbook 2024 o *Eberron: Forge
   of the Artificer*— determina la mecánica de su contenido.
2. El SRD 5.2.1 oficial en español determina el contenido distribuible como
   `srd_2024` y es la autoridad para su texto y mecánica en español.
3. 5e.tools, filtrado por `XPHB` o `EFA`, sirve como fuente estructural para
   inventarios, identificadores y cruces; no sustituye al libro oficial.

No se incorporan reglas del PHB 2014, SRD 5.1 ni *Eberron: Rising from the Last
War*. Blogs, videos, wikias y resúmenes no son fuentes normativas.

Las procedencias persistidas son:

- `srd_2024`: contenido cubierto por SRD 5.2.1;
- `phb_2024`: contenido del PHB 2024 fuera del SRD;
- `foa_2025`: contenido de *Forge of the Artificer*.

`foa_2025` no se renombra: ya forma parte del contrato de datos.

## Reglas de implementación

- No cambiar identificadores existentes sin una migración explícita.
- Una descripción alcanza solo para reglas que no modifican estado ni valores
  que Milantus ya representa.
- Toda elección, competencia, conjuro concedido o recurso persistente debe
  modelarse y sobrevivir guardado, recarga, exportación e importación.
- Los documentos de usuario (`Character`, `Campaign`, `Chapter`, `Note`,
  `Encounter`, `EncounterLog` y `Npc`) usan esquema y migraciones. El catálogo no.
- No debilitar validaciones ni conteos para hacer pasar una modificación.
- Los cambios de contenido oficial deben preservar el fallback textual para
  homebrew antiguo cuando corresponda.
- Una opción mágica de una reserva compartida usa `passiveTrait.resourceId`.
  El motor entrega su `resourceKey` con la clase correspondiente y la ficha
  la muestra también en Magia → De rasgos, gastando esa misma reserva. Declara
  además `castingTimes`, en el vocabulario de los conjuros («Sin acción…» si no
  gasta ninguna), de donde salen sus íconos. Si la opción es un estado
  (Arma Sagrada), va solo como `activeMode`.
- Los conjuros oficiales declaran `concentration` y `ritual` explícitamente.
  La concentración se indica con la bandera, sin repetirla en `duration`.
  `components` incluye el detalle material, su valor mínimo y el consumo
  cuando la fuente los exige; ese texto también se traduce en `spells.en.json`.

## Catálogo actual

Fotografía del catálogo a diciembre de 2026. Ningún test fija estos números:
`content_integrity_test.dart` valida reglas (referencias, fórmulas,
procedencia), no cantidades.

| Contenido | Cantidad |
|---|---:|
| Clases | 13 |
| Subclases | 53 |
| Especies | 15 |
| Linajes | 28 |
| Trasfondos | 33 |
| Dotes y opciones equivalentes | 219 |
| Armas | 38 |
| Armaduras | 13 |
| Conjuros | 392 |
| Criaturas | 392 |
| Objetos mágicos SRD | 261 |
| Objetos mágicos EFA | 9 |
| Rangos de Renombre (`renown_ranks`) | 4 |
| Casas dragonmarcadas (`dragonmarked_houses`) | 13 |
| Herramientas del DM (`dm_toolbox`) | 27 |
| Servicios y nivel de vida (`services`) | 4 |

## Generación de catálogos

Las herramientas viven en `packages/dnd_engine/tool/`:

- `generate_bestiary.dart` genera `creatures.json` desde el PDF español y
  admite `--check` para comprobar reproducibilidad.
- `generate_items.dart` genera `items.json` (equipo, herramientas, munición,
  canalizadores y monturas y vehículos) y completa peso y precio de armas y
  armaduras. Animales y vehículos pesan 0 y llevan su peso o su perfil en la
  descripción: no los carga el personaje.
- `apply_structured_content.py` aplica el equipo inicial de los trasfondos y los
  planos del Artífice desde una revisión estructurada fijada (5e.tools); se
  corre con los archivos de origen como argumentos, ver su cabecera.
- `generate_magic_items.py` genera el catálogo base de objetos mágicos.
- `extract_magic_item_text.dart` reescribe sus descripciones desde
  `pdftotext -raw`: la lectura por columnas del generador mezclaba texto de
  objetos distintos y perdía los nombres en cursiva.
- `apply_magic_item_charges.dart` aplica las cargas a los catálogos mágicos.
- `apply_magic_item_kinds.dart` escribe si cada objeto mágico es maravilloso,
  poción o pergamino, maldito o de rareza variable, leído de su descripción
  en español. Los planos del Artífice dependen de eso, y la descripción se
  traduce: por eso queda como dato y no se deduce al compilar. También
  escribe la capacidad de los contenedores mágicos (ver abajo).
- `apply_magic_item_bases.dart` escribe `baseItemKind` en «Arma +N» y
  «Armadura +N» (el generador no lo hace): sin él, una réplica de esos
  objetos no tiene datos de arma ni de armadura.
- `apply_magic_item_tables.dart` repone las tablas de los objetos mágicos, que
  `-raw` desarma. Va después de `apply_magic_item_bases.dart` y antes de
  `apply_voseo.dart`. La forma es la de `dm_toolbox` y la que dibuja el Códice:
  columnas separadas por « · », la primera línea es el encabezado y el título,
  si hay, va solo en la anterior.
- `generate_dm_toolbox.dart` genera `dm_toolbox.json` (trampas, enfermedades,
  maldiciones, entorno, miedo, reglas de venenos, fabricación y objetos
  conscientes) y `services.json` (nivel de vida, alojamiento, asalariados y
  conjuros pagados), y agrega los venenos de ejemplo y la comida y bebida a
  `items.json` sin tocar el resto. Va después de `generate_items.dart`, que
  reescribe `items.json` entero y los perdería. Las tablas están transcriptas
  en la herramienta porque `-raw` las desarma.
- `apply_voseo.dart` pasa a voseo la prosa de todos los catálogos salvo el
  bestiario. Se corre después de cualquier generador: el SRD en español está
  en tuteo.

### Paquetes y contenedores

Tres campos de `Item` (`domain/content.dart`), que se omiten vacíos:

- `contents`: lo que trae un paquete (`{"backpack": 1, "rations": 7}`). Lo
  escribe `generate_items.dart` desde `_packContents`, junto con la prosa
  «Contiene: …». El motor abre el paquete al recibirlo (creación, compra y
  «Agregar»): el primer contenedor del contenido entra como línea propia y el
  resto va adentro.
- `capacity`: `{"pounds": 30}` o `{"units": 20, "fits": {"arrows": 1}}`. Con
  `units`, solo entran los ids de `fits`, y cada pieza ocupa lo que dice ahí;
  las piezas de una línea son `quantity × bundleSize`. Pasarse avisa y no
  bloquea.
- `contentsWeightless`: lo que va adentro no suma a la carga; el contenedor
  sí pesa lo suyo.

Un objeto es contenedor si su categoría es `container` o si tiene `capacity`
o `contentsWeightless`. Un contenedor no entra en otro.

| id | Capacidad | Otros | Dónde se carga |
|---|---|---|---|
| `backpack`, `sack` | 30 lb | | `generate_items.dart` (`_capacities`) |
| `basket` | 40 lb | | ídem |
| `pouch` | 6 lb | | ídem |
| `quiver` | 20 piezas, solo `arrows` | | ídem |
| `case-crossbow-bolt` | 20 piezas, solo `bolts` | | ídem |
| `case-map-or-scroll` | 10 piezas: `paper` 1, `parchment` 2 | | ídem |
| `barrel`, `bucket`, `chest` | sin capacidad (el manual da volumen) | | categoría `container` |
| `bolsa-de-contencion` | 500 lb | `contentsWeightless` | `apply_magic_item_kinds.dart` |
| `morral-practico` | 900 lb (los tres bolsillos como uno) | `contentsWeightless` | ídem |
| `agujero-portatil` | sin capacidad | `contentsWeightless` | ídem |

`content_integrity_test` verifica que todo id de `contents` y de `fits`
exista y que toda capacidad sea positiva.

`tool/data/` guarda las tablas que alimentan a los generadores
(`bestiario_ids.json`, `nombres_es.json`).

No se edita a mano un archivo generado. Si una extracción necesita una
excepción, se documenta en el generador y se cubre con una prueba.

## Traducción al inglés

El español es la fuente del catálogo. El inglés vive en una superposición
por catálogo, `X.en.json` junto a `X.json`, con solo los textos traducidos:

```json
{ "fireball": { "_es": "041c5f05", "name": "Fireball", "range": "150 feet" } }
```

La clave de primer nivel es el `id`; adentro, cada clave es la ruta del campo
en la entrada en español, con índices para las listas
(`features.3.effects.0.name`), porque los rasgos de clase no tienen id. `_es`
es la huella del español del que salió la traducción. Lo que no está
traducido se muestra en español. El formato y su aplicación están en
`packages/dnd_engine/lib/src/data/content_translation.dart`.

La escuela, el tiempo de lanzamiento, la duración y el alcance de un conjuro,
y el tamaño y el tipo de una especie **no** van en la superposición: son
vocabulario cerrado, el homebrew los guarda igual y el motor lee algunos. Se
traducen al mostrarlos, con la tabla de
`packages/dnd_engine/lib/src/domain/content_vocabulary.dart`; un valor nuevo
del catálogo se agrega ahí.

Es la excepción a «no se edita a mano»: la superposición se completa con una
herramienta y **se corrige a mano**, y la herramienta nunca pisa lo que ya
está traducido.

```bash
cd packages/dnd_engine && dart run tool/translate_content.dart --fill <directorio-5etools>
```

Agrega los nombres que encuentra en 5etools-src (cruce por id, que es su
slug) y lista lo que queda para traducir a mano. El
directorio se arma bajando, de la revisión pineada
`e5f3e77b303a92df10487207857200245e71957c` de `5etools-mirror-3/5etools-src`,
estos archivos de `data/`: `spells/spells-xphb.json`,
`spells/spells-efa.json`, `bestiary/bestiary-xmm.json`,
`bestiary/bestiary-efa.json`, `items.json`, `items-base.json`, `feats.json`,
`optionalfeatures.json`, `races.json`, `backgrounds.json` y los
`class/class-*.json` de las trece clases.

La traducción a mano sigue el glosario en inglés de
[Textos](textos.md). Lo que no es SRD (PHB 2024, EFA) se redacta como resumen
propio, igual que en español: nunca copiado del libro.

`content_integrity_test` falla si una superposición apunta a un id o una ruta
que ya no existe, si a una entrada le falta el nombre, o si el español cambió
después de traducirlo. Cuando el cambio del español no cambió el sentido —el
caso típico es `apply_voseo.dart`, que va después de cualquier generador—, se
recalculan las huellas:

```bash
cd packages/dnd_engine && dart run tool/translate_content.dart --refresh
```

Imprime qué entradas tocó. Se revisa ese diff antes de commitear: si el
sentido cambió, se corrige la traducción.

El mismo comando va después de **agregar o corregir a mano** una ruta de la
superposición: la huella cubre las rutas traducidas, así que sumar una la
cambia aunque el español sea el mismo. Un catálogo nuevo se
registra además en `PACKS` de `packages/dnd_web/src/api/catalog.ts`.

## Verificación

Ejecutar primero las suites focalizadas del cambio. Antes de entregar una
modificación transversal:

```powershell
cd packages/dnd_engine
dart format --output=none --set-exit-if-changed .
dart analyze
dart test

cd ../dnd_server
dart format --output=none --set-exit-if-changed bin lib test
dart analyze
dart test

cd ../dnd_web
npx tsc --noEmit
npm run build
```

Si cambió un documento persistido, probar su round-trip, la migración desde la
versión anterior y el rechazo de versiones futuras. Si cambió una experiencia
web, verificarla en el navegador; una prueba de Playwright solo si cumple el
listón de `CLAUDE.md` §Tests.

Una prueba automatizada o un build no demuestran una conexión real a
PostgreSQL, OIDC o servicios externos. Toda capa no ejecutada se declara como
limitación; no se marca como validada por inferencia.

## Límites deliberados vigentes

- «Lanzamiento de la Marca» registra su uso como recurso, pero el nivel y la
  restricción del espacio siguen descriptivos: modelarlos requiere un pozo de
  espacios separado.
- «Intuición Mejorada» de las marcas mayores sigue descriptiva porque el motor
  no representa bonificadores opcionales aplicados al momento de una tirada.
- Los conjuros de criaturas son navegables, pero sus usos diarios no se
  descuentan ni se persisten en `Encounter`.

Estos límites no son un backlog automático. Solo se implementan cuando exista
una necesidad de producto concreta.
