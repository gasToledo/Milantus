# Vínculo entre un personaje y una campaña

Estado: arquitectura vigente del Modo DM.

Hasta la incorporación del Modo DM, Milantus era estrictamente de un solo
dueño: toda tabla tenía `user_id` y toda consulta filtraba por él. Este
documento describe la única excepción a esa regla y por qué está construida
así, porque es la parte del servidor donde una equivocación expone la ficha de
otra persona.

## La regla

> Una cuenta solo alcanza datos de otra a través de una fila de
> `campaign_members`, y esa fila solo puede existir si el **dueño del
> personaje** emitió un código y alguien lo canjeó.

No hay ninguna otra puerta. El DM no puede llegar a un personaje escribiendo su
id, ni averiguando el de otra cuenta, ni pidiendo una campaña que no es suya.

## Las tres tablas

| Tabla | Para qué |
|---|---|
| `campaigns` | Las mesas que dirige una cuenta. Misma forma que `characters`: clave `(dm_user_id, id)` y documento JSONB. |
| `campaign_members` | El vínculo. Guarda a qué personaje apuntar, nunca una copia de la ficha. |
| `character_share_codes` | Códigos emitidos y todavía sin canjear, guardados como hash. |

`campaign_members` tiene **clave sustituta** además de la combinación natural
porque el vínculo se corta desde las dos puntas: con un id opaco, la URL con la
que el jugador deja de compartir no necesita nombrar al DM.

Sus dos claves foráneas en cascada son intencionales:

- se va la cuenta del DM → se van sus campañas → se van estos vínculos;
- el jugador borra su personaje (o su cuenta) → se van sus vínculos.

Nunca queda una referencia apuntando a una ficha que ya no existe.

## Por qué una referencia y no una copia

La alternativa —guardar la ficha al vincular— obligaría a sincronizar dos
copias y a decidir cuál gana cuando difieran. Leer siempre la fila real elimina
el problema de raíz: el DM ve lo que el jugador tiene ahora, y no hay ningún
momento en que las dos versiones puedan discrepar.

El costo es que un mismo personaje vinculado a dos campañas comparte sus puntos
de golpe entre ambas. Es un límite **aceptado a conciencia**: modelar estado por
campaña complicaría el modelo para todos con tal de cubrir un caso de borde. El
rodeo, si aparece, es crear un segundo personaje.

## El canje, en una sola sentencia

Consumir el código y crear el vínculo ocurren en un único `INSERT ... SELECT`
alimentado por un `DELETE ... RETURNING` dentro de un CTE
(`PostgresCampaignRepository.redeemShareCode`). Es atómico sin abrir una
transacción, y tiene una propiedad que importa: si el `INSERT` falla por clave
foránea, la sentencia entera se revierte y **el código no se quema**. Intentar
contra una campaña ajena no le cuesta su código al jugador.

Cero filas devueltas significa código inexistente, vencido o ya usado. Los tres
casos responden lo mismo —404, `Código inválido o vencido.`— porque
distinguirlos solo le serviría a quien esté probando códigos.

## Dónde vive la autorización

**Dentro de la consulta, no en el handler.** `deleteMember` es el ejemplo:

```sql
DELETE FROM campaign_members
WHERE id = @memberId AND (dm_user_id = @userId OR owner_user_id = @userId)
```

No existe forma de llamar a ese método y saltearse la comprobación, ni siquiera
por equivocación desde un handler nuevo. Lo mismo vale para `listMembers`,
`findMemberLink` y `listSharesForCharacter`: todos llevan el dueño en el
`WHERE`.

La consecuencia práctica es que **lo ajeno y lo inexistente responden igual**.
Es la misma regla que ya seguía `CharacterRepository.find`: si un 404 y un 403
se distinguieran, la API se convertiría en una forma de averiguar qué personajes
existen en otras cuentas.

## Retratos

`_portraitHandler` deriva la propiedad de la sesión, así que un DM recibiría 404
en el retrato de una ficha ajena. En vez de enseñarle campañas a ese handler
—código de seguridad ya probado— hay una ruta aparte en el espacio de la
campaña que valida la membresía y recién entonces lee del almacenamiento **del
dueño**:

```
GET /api/campaigns/<campaignId>/members/<memberId>/portrait/<fileName>
```

## Códigos

Ocho caracteres de un alfabeto de 30 símbolos sin los pares que se confunden al
dictar (`I`/`1`, `L`, `O`/`0`, `U`/`V`): unos 39 bits. Se muestra como
`XXXX-XXXX` y se normaliza antes de hashear, así que da igual si llega en
minúscula, con guion o con espacios de más.

La base guarda **solo el SHA-256**, igual que con los tokens de sesión: un
volcado no entrega accesos válidos. Vencen a las 24 horas y se barren en el
camino de escritura, como las sesiones.

No hay límite de intentos. Con 39 bits y solo adivinación por HTTP alcanza de
sobra; si alguna vez esto se expone a internet abierta, conviene revisarlo.

## Avisos

Las acciones entre cuentas le llegan a la otra parte a través de `user_events`.
La regla es simple: **quien ejecuta recibe respuesta en el momento; quien no
estaba mirando recibe un aviso persistido.**

El servidor guarda qué pasó (`kind` más los datos del `payload`), nunca la frase
armada. El texto vive en el cliente (`packages/dnd_web/src/events/messages.ts`),
así que corregir una redacción es cambiar una línea y no migrar la base. Un
`kind` que el cliente no conozca se ignora en silencio: el servidor puede ser
más nuevo que la pestaña abierta.

**Cinco formas en el cliente** (más una sexta, abajo) (`events/PendingEvents.tsx`, el campo
`display` de `events/messages.ts`): la Inspiración Heroica ocupa la pantalla
completa; un objeto del DM se abre como un cofre; el fin de capítulo es un
diálogo animado; y los demás avisos salen como tostada con su ícono si viene uno
solo, o juntos en la bandeja «Mientras no estabas» si son 2 o más. Las tres
pantallas van primero y de a uno. Ninguna escribe la ficha: «Ir a la ficha» e «Ir
a Inventario» solo navegan, y para ofrecerlos el `payload` de
`heroic_inspiration_granted`, de `item_granted` y de `chapter_completed` lleva
`characterId` (la ficha **del dueño del aviso**, de un vínculo ya autorizado);
un aviso viejo sin él no ofrece el botón.

Una sexta, el renombre (`display: 'renown'`), es un diálogo con el escudo de la
casa y es la excepción a «ninguna escribe»: no la escribe el servidor sino el
jugador, que con «Anotarlo en la ficha» aplica `adjustRenownEarned` desde su
propia sesión y saca la fila de `renown_grants` (ver «Avisar renombre»).

La Inspiración Heroica sigue el mismo molde: `POST
/api/campaigns/<id>/members/<memberId>/heroic-inspiration` solo deja un
`heroic_inspiration_granted` en la bandeja del dueño del personaje, resuelto a
través de `findMember` (que exige que la campaña sea de quien pide). Quien la
anota en su ficha es el jugador.

Terminar un combate (sin `discard`) deja un `encounter_finished` en la bandeja
del dueño de cada personaje que **peleó** en él (los combatientes jugadores del
encuentro, cruzados con `listMembers`), no a los demás miembros de la mesa. El
`payload` es solo `characterName` y `campaignName`: ni monstruos, ni rondas, ni
resultado, que son del Registro del DM. Descartar, o terminar sin combate
abierto, no avisa. Una prueba fija que el cuerpo no trae datos del combate.

`_deleteCharacterHandler` arma los avisos **antes** de borrar, porque la cascada
se lleva los vínculos y después ya no hay a quién avisarle.

## Capítulos

Los capítulos (migración `0008_chapters`) viven en su propia tabla, keyeada por
`(dm_user_id, campaign_id, id)` y con la misma clave foránea en cascada contra
`campaigns` que ya usan los encuentros. No van adentro del documento de la
campaña porque entonces renombrarla reescribiría todos sus capítulos, y ese
documento crecería sin techo.

**El objetivo de un capítulo cerrado no lo lee ningún jugador**: lo escribe el
DM y no viaja a ninguna cuenta ajena. La única excepción, decidida a
propósito, es el **capítulo en curso**: su nombre y su objetivo llegan al
jugador (ver «La vuelta del vínculo» más abajo). Al cerrarse, el objetivo deja
de viajar.

Lo que sí cambió: el jugador ahora ve el **nombre** y las recompensas de los
capítulos ya cerrados de su campaña, desde la pestaña Campaña de su ficha (ver
«La vuelta del vínculo» más abajo). `ChapterRepository` sigue sin cruzar cuentas
—filtra por `dm_user_id` como cualquier tabla de un solo dueño—; el cruce lo
hace la consulta de `listPlayerCampaignProjection`, que parte de una fila de
`campaign_members` del propio jugador.

### Dos reglas que no puede garantizar el documento

Un `Chapter` bien formado igual puede pedir algo inválido, así que el servidor
comprueba dos cosas antes de guardar (`_validChapterFromBody` en `app.dart`):

1. **Un `PUT` no puede cerrar un capítulo.** Cerrar le manda avisos a otras
   cuentas, y por una ruta de edición un reguardado idempotente los repetiría.
   El estado `completed` por `PUT` se rechaza con un 400 que apunta a
   `POST .../chapters/<id>/close`.
2. **Un solo capítulo en marcha por campaña.** Poner uno en `active` con otro ya
   corriendo devuelve 400 nombrando al que corre. Se comprueba en el handler y
   no con un índice único parcial sobre una columna generada: la restricción de
   base cambiaría un mensaje legible por una violación opaca, y el único riesgo
   que deja abierto (dos pestañas del mismo DM) es cosmético.

Las dos son 400 y no 409 porque en este proyecto "pedido inválido" se escribe
400 con mensaje, igual que "prohibido" se escribe 404.

### El aviso de cierre, y por qué no sube a nadie de nivel

`POST .../close` marca el capítulo como completado y le deja un `user_event` de
tipo `chapter_completed` **al dueño** de cada personaje vinculado (nunca al DM,
que ya vio la respuesta). El `payload` lleva `characterName`, `campaignName`,
`chapterName`, `grantsLevel`, `grantsGold`, `grantsItems` y `characterId` (el
personaje de ese dueño, para que el cliente ofrezca «Ir a Inventario»; un aviso
viejo sin él simplemente no lo ofrece); el texto lo redacta el cliente, como
todos los avisos.

`grantsLevel` es **solo un aviso**, igual que el oro y los objetos, y no por
timidez: `Character.level` y
`hpPerLevel` son dos listas que el asistente de subida mantiene en sincronía, y
subir el nivel sin agregar su entrada de PG dejaría al personaje con los PG de un
nivel menos. La subida tiene que pasar por ese asistente, que es del jugador.

`grantsGold` y `grantsItems` llegaron después y **siguieron la misma regla en vez
de romperla**. Se esperaba que el oro y los ítems abrieran la primera ruta por la
que el DM escribe la ficha de otra cuenta; no la abrieron. Un capítulo declara lo
que reparte, el aviso lo dice, y el jugador lo anota en su ficha — igual que el
nivel. Escribirle la bolsa desde acá habría pedido resolver el conflicto con el
jugador que justo está gastando en la taberna, más un historial para deshacerlo,
a cambio de ahorrarle tipear un número.

Así que sigue siendo cierto: **no existe ninguna ruta por la que el DM escriba la
ficha de otra cuenta**. Lo único que le escribe es un aviso en su bandeja, y hay
una prueba negativa que compara el documento del personaje antes y después de
cerrar un capítulo con botín («cerrar un capítulo con botín no toca la ficha del
jugador»). Si alguna vez se decide cruzar esa frontera, se entera ahí.

El botín se limpia al entrar (`Chapter.fromJson`): oro negativo o de otro tipo se
lee como cero y los nombres en blanco se descartan, en vez de rechazar el
capítulo entero — no hay nada que un DM pueda arreglar leyendo ese error.

Cerrar dos veces responde 200 y no vuelve a avisar.

**El nivel y el oro se deciden al cerrar.** El cuerpo de `POST .../close` acepta
además `grantsLevel` (booleano) y `grantsGold` (entero >= 0), los dos opcionales;
otro tipo o un oro negativo es un 400, validado antes de la primera escritura.
Si llegan, reemplazan a los del capítulo en el aviso de cada jugador y se guardan
en el capítulo completado (con y sin reparto de objetos), así que la lista de
Capítulos muestra lo que de verdad se dio. Sin ellos (MCP) rigen los del capítulo.
Sigue siendo un aviso: la ficha no se toca.

### Repartir objetos al cerrar (`item_grants`)

`POST .../close` acepta un cuerpo opcional `{ allocations: [{ memberId, items,
freeItems }], grantsLevel, grantsGold }` con el que el DM le da cada objeto del catálogo (o de su
homebrew) a personajes concretos. **Sin cuerpo** (el conector MCP)
todo sigue igual: todos reciben los nombres en el aviso y ningún regalo.

Con cuerpo, el servidor valida **antes de escribir nada**: un `memberId` que no
esté en `listMembers` de ese DM, una categoría que no sea `weapons`, `armor` o
`items`, o un homebrew que no esté en el homebrew **de quien cierra** es un 400
y no deja ni capítulo cerrado ni regalos. El documento de un homebrew lo lee el
servidor de la cuenta del DM; nunca se acepta uno del pedido.

Cada regalo es una fila de `item_grants` (migración `0015`), con el dueño del
personaje en la clave foránea contra `characters (user_id, id)` y en cada
`WHERE` del repositorio. Cuelga del personaje y no de la campaña a propósito:
si el DM borra la mesa, el regalo sigue en pie; se va con el personaje. Guarda
también el nombre de la campaña y del capítulo, como texto, por lo mismo.
`addAll` es la única escritura en la cuenta de otro, y su `ownerUserId` sale de
`campaign_members`, no del pedido.

- El capítulo cerrado guarda la **unión** de lo repartido (`grantsCatalog`,
  `grantsItems`), no a quién le tocó cada cosa: eso vive solo en la bandeja y en
  el aviso de cada jugador, y la campaña vista por el jugador no lo dice.
- El aviso `chapter_completed` de cada miembro lleva **solo lo suyo**, más
  `hasGrants: true` si le tocó algún objeto del catálogo. Un miembro sin objetos
  lo recibe igual, con su oro y su nivel.
- `GET /api/characters/<id>/item-grants` lista la bandeja **sin el documento**.
  `POST /api/item-grants/<id>/claim` devuelve `{ itemId, baseItemId, quantity }`
  y, si es homebrew, crea **la copia en la cuenta del jugador** (id
  `regalo-<id>`, que no pisa nada suyo) al aceptar él: contenido que el DM
  eligió darle, con su consentimiento. No borra la fila, así que si agregar el
  objeto falla se reintenta, y reclamar dos veces no duplica. `DELETE
  /api/item-grants/<id>` la saca. Lo ajeno y lo inexistente responden el mismo
  404.

### Dar un objeto fuera de un capítulo

`POST /api/campaigns/<id>/members/<memberId>/item-grants` (cuerpo `{ items:
[ChapterItem] }`) es el «Dar objeto…» de la Mesa. Autoriza como la Inspiración
Heroica: `campaigns.find` y `findMember` con la cuenta de quien pide, y lo
ajeno responde igual que lo inexistente. Una lista vacía, una categoría inválida
o texto libre son un 400, y un homebrew se lee del homebrew **del DM**, nunca
del pedido (la validación es la misma del reparto al cerrar: `_allocatedItem`).
En una transacción deja el regalo con `chapter_name` vacío y un aviso
`item_granted` (`characterName`, `campaignName`, `grantsItems`,
`hasGrants: true`) al dueño. La ficha no se toca. Solo se entrega lo que
existe: no hay texto libre en altas nuevas (los capítulos viejos que lo tienen
lo conservan).

### Dar oro fuera de un capítulo

`POST /api/campaigns/<id>/gold-grants` (cuerpo `{ gold, memberIds }`) es el «Dar
oro…» de la Mesa: la misma cantidad para cada personaje elegido, un entero de 1 a
999 999. Autoriza como «Dar objeto», vínculo por vínculo y **antes de la primera
escritura**: con uno ajeno o inexistente es un 404 y no recibe nadie. Usa la misma
bandeja, sin migración: la fila de `item_grants` lleva `gold`, y el aviso es un
`item_granted` con `grantsGold`. El jugador lo suma con la acción `addCoins`, con
su sesión; la ficha no se toca desde acá. El oro de un cierre de capítulo sigue
siendo solo texto en el aviso.

### Avisar renombre (`renown_grants`)

`POST /api/campaigns/<id>/members/<memberId>/renown` (cuerpo `{ houseId,
houseName, amount, reason? }`) es el «Renombre…» de la Mesa, con las casas
dragonmarcadas de Eberron. Es otro **aviso con bandeja**, con el molde exacto de
«Dar objeto»: autoriza con `campaigns.find` y `findMember`, y lo ajeno responde
igual que lo inexistente. `amount` es un entero distinto de 0 entre −20 y 20 (el
tope de `adjustRenownEarned`), `houseName` lleva de 1 a 80 caracteres y `reason`
hasta 200; lo demás es un 400. En una transacción deja una fila en
`renown_grants` (migración `0019`, con el dueño en la clave foránea y en cada
`WHERE`, y colgada del personaje como `item_grants`) y un `renown_granted`
(`characterName`, `campaignName`, `characterId`, `grantId`, `houseId`,
`houseName`, `amount`, `reason`) **solo al dueño**.

**El handler no lee ni escribe el documento del personaje**: ni siquiera mira si
la casa figura en su ficha. El jugador anota el número en su propia sesión con
la acción `adjustRenownEarned`, que sí lo comprueba (y deja lo ganado en 0 si
el aviso resta de más), y recién después saca la fila.
`GET /api/characters/<id>/renown-grants` lista la bandeja del personaje propio y
`DELETE /api/renown-grants/<id>` la saca; lo ajeno responde el mismo 404.

**La frontera se mantiene:** el reparto no escribe la ficha. Lo agrega el
jugador a su inventario, con su propia sesión, cuando acepta. Una prueba compara
el documento antes y después de cerrar con reparto.

### Las subidas de nivel en el Registro

Lo que el DM sí ve es la subida ya hecha: cuando el jugador guarda la ficha con
un nivel mayor que el guardado, el servidor anota una fila por nivel ganado en
cada campaña donde está vinculado, colgada del capítulo en marcha (o de ninguno),
y el Registro la muestra como entrada de la app: solo una suelta tiene menú,
para colgarla de un capítulo. Es un registro de lo
que pasó: si después el nivel baja, las filas no se borran.

Con cada fila va la foto de la ficha antes y después (`levelUpSnapshot` del
motor), escrita en la misma transacción que el `PUT`: después ya no hay de dónde
sacar la de antes. La foto no lleva Diario, trasfondo, personalidad, retratos,
monedas, aspecto, combate ni notas de los objetos. El inventario sí va, porque un
objeto mágico mueve los números. `GET /api/campaigns/<id>/level-ups/<entryId>`
la devuelve solo al DM de la campaña (404 para el resto, y para un aviso sin
foto), y el cliente la compara con `levelUpAudit`. Varios niveles en un guardado
comparten la misma pareja. Los avisos viejos no tienen foto y no se abren
(`hasDetail`).

## El Registro

Cada capítulo tiene su página de Registro, y la página «Sin capítulo» junta los
combates y las subidas de nivel que no cuelgan de ninguno. El nombre de las
rutas quedó del Cuaderno, la sección que reemplazó:
`GET /api/campaigns/<id>/notebook` devuelve en una sola respuesta las notas, los
registros de combate cerrados y las subidas de nivel (`notes`,
`encounterLogs`, `levelUps`): el cliente los reparte por capítulo, y pedirlos
por separado obligaría a esperar tres viajes para pintar uno. Las notas se
escriben con `POST/PUT/DELETE /api/campaigns/<id>/notes[/<noteId>]`; el servidor
solo exige un título y que el capítulo exista en esa campaña (`_validateNote`,
que comparte con el conector MCP).

Dos rutas acomodan el Registro sin reescribir lo que la app registró:

- `PUT /api/campaigns/<id>/chapters/<chapterId>/entry-order` guarda
  `Chapter.entryOrder`, el orden en que el DM arrastró las entradas de ese
  capítulo. Es aparte del `PUT` del capítulo porque ese rechaza uno cerrado, y
  ordenar un capítulo cerrado es lo normal. El orden **no viaja al jugador**:
  se poda en `_playerChapterJson` y en el capítulo en curso.
- `PUT /api/campaigns/<id>/{encounter-logs|level-ups}/<entryId>/chapter`
  cuelga de un capítulo un combate o una subida que quedó suelta (se jugó sin
  capítulo en marcha, o se borró el suyo). La regla va en el `WHERE`: la fila
  es del DM y hoy no cuelga de ningún capítulo vivo; lo que ya tiene capítulo
  no se mueve. El destino se busca antes entre los capítulos del propio DM.

Todo lo que hace «rica» a una nota vive en el cliente y **no toca el servidor**:
`Note.body` es texto plano que viaja y se guarda tal cual.

- **Markdown.** `MarkdownText` (`packages/dnd_web/src/ui/MarkdownText.tsx`) es
  un subconjunto escrito a mano —títulos, viñetas, párrafos, negrita e
  itálica— y nada más; sus límites y la salida si hace falta más están en su
  `ponytail:`. Lo comparte con el trasfondo del Diario.
- **Menciones.** `@Nombre` enlaza al personaje de la mesa, al PNJ de la
  campaña o al escenario con ese nombre, y tocarlo abre su ficha
  (`withMentions`, en `packages/dnd_web/src/ui/mentions.tsx`). Se resuelve por
  nombre exacto en el cliente; si un jugador y un PNJ se llaman igual, gana el
  jugador.
- **Registros de combate.** Los nombres de quienes pelearon se escriben con
  `@` solos cuando siguen en la campaña (`_mark`), así que enlazan igual que
  una mención. Quien se fue —un jugador que cortó el vínculo, un PNJ
  desvinculado— queda como texto, sin una `@` que no lleve a ningún lado.

El Registro es del DM: lo lee solo él. La única parte que cruza son las notas
que él marca «DM y Jugadores» (`Note.shared`), que el jugador lee en la pestaña
Campaña (ver «La vuelta del vínculo»); el resto no llega.

## El guion del capítulo

Cada capítulo puede usar un guion: una línea de hitos y bifurcaciones con notas
y vínculos (`Script`, en el motor). La migración `0017` agrega dos tablas y una
columna:

| Tabla | Para qué |
|---|---|
| `scripts` | La Biblioteca de guiones. Es de la cuenta, como `npcs`: el mismo guion sirve en varias campañas. |
| `chapter_scripts` | Qué guion usa un capítulo y su progreso (`reached`, `chosen`, `shared`). El progreso es del capítulo y no del guion: en otra campaña va por otro hito. |

Las dos claves foráneas de `chapter_scripts` comparten `dm_user_id`, así que un
capítulo no puede usar el guion de otra cuenta ni con una consulta mal armada.
Borrar el capítulo o el guion se lleva la fila.

Las rutas están en `app_scripts.dart` (`/api/scripts…` y
`/api/campaigns/<id>/chapters/<chapterId>/script`), con la cuenta de la sesión
adentro del `WHERE`: lo ajeno y lo inexistente responden igual.

- **El progreso lo aplica el servidor** con `ScriptProgressOps`
  (`POST …/script/progress`): el cliente manda la acción, nunca el progreso.
  Poner un guion en un capítulo (`PUT …/script`) lo deja en cero, también si es
  el mismo.
- **`milestone_id`** en `notes`, `encounter_logs` y `level_up_logs` es el hito
  en marcha cuando nació la entrada. Lo estampa el servidor al crear la fila
  (también en las notas del conector MCP) y pisa lo que mande el cliente. Editar
  una nota lo conserva; moverla de capítulo, igual que colgar de un capítulo un
  combate o una subida sueltos, lo borra. El documento guardado de la nota no
  lo lleva: vive en su columna. No tiene clave foránea, así que borrar un hito
  del guion no se lleva entradas.
- **Duplicar** conserva los ids de los pasos, así que un capítulo que usaba el
  original pasa a la copia sin perder el progreso.
- **El jugador nunca ve el guion.** Ninguna ruta le devuelve esas tablas, y
  `sharedNotes` y `battles` no llevan `milestoneId`; lo cubre la prueba
  negativa de `test/script_routes_test.dart`. La única lectura que dispara un
  pedido suyo es la que estampa el hito de una subida de nivel, con el
  `dmUserId` de su fila de `campaign_members`, y no vuelve en la respuesta.
- **«Compartir con los jugadores»** crea una nota del Registro común y
  corriente, con `shared: true`, y la marca en el progreso. Es la única forma en
  que algo del guion llega a la mesa: llega como nota, sin el hito, y con la
  misma regla de las demás (no se ve mientras el capítulo esté pendiente).

## El combate y el turno

El combat tracker (Fase 2 de Modo DM) agrega la **segunda** consulta del
servidor que cruza cuentas — la primera fue el vínculo mismo. Vive en dos
tablas nuevas (migración `0007_encounters`):

| Tabla | Para qué |
|---|---|
| `encounters` | El combate abierto de una campaña. Clave `(dm_user_id, campaign_id)`: no hay forma de tener dos combates abiertos a la vez en la misma mesa. |
| `encounter_logs` | Lo que queda al cerrar uno. Lo lee el Registro. |

Terminar un combate tiene dos salidas, y son intenciones distintas:
`DELETE .../encounter` lo archiva en `encounter_logs`, y
`DELETE .../encounter?discard=true` lo borra sin dejar rastro, para el que se
abrió por error o se armó mal. **Solo el valor exacto `true` descarta**:
cualquier otra cosa archiva, porque perder lo jugado tiene que ser una decisión
explícita y nunca lo que pasa si el parámetro viene mal escrito.

El documento de `encounters` se reemplaza entero en cada guardado
(`PUT /api/campaigns/<id>/encounter`), igual que una ficha. No hay rutas finas
de "avanzar turno" o "dañar monstruo": el cliente del DM es dueño del estado
completo. Convertir un monstruo en PNJ es la excepción porque escribe tres
documentos relacionados. `PUT .../encounter/<encuentro>/combatants/<fila>/npc`
recibe el borrador del PNJ con bloque, comprueba la criatura de origen y
bloquea el encuentro de la cuenta mientras crea el PNJ, lo vincula y guarda
la fila convertida. Si se reintenta sobre la misma fila ya convertida,
devuelve el mismo PNJ. El id del encuentro evita aplicar el reintento al
siguiente combate. React confirma lo pendiente de la cola antes del `PUT`.
Si se borra ese PNJ de la biblioteca durante un combate, la fila vuelve a ser
un monstruo con su estado de combate y el nombre que tenía antes de convertirse.
Para conversiones viejas se usa el nombre del perfil base cuando está disponible.

### `turnFor`, la consulta que ve el jugador

Es la única ruta de esta fase que ejecuta el **jugador**, no el DM
(`GET /api/characters/<id>/turn`). La autorización sigue la misma regla que
todo lo demás — dentro del `WHERE`, no en el handler:

```sql
SELECT m.id AS member_id, e.document
FROM campaign_members m
JOIN encounters e
  ON e.dm_user_id = m.dm_user_id AND e.campaign_id = m.campaign_id
WHERE m.owner_user_id = @userId AND m.character_id = @characterId
LIMIT 1
```

El `INNER JOIN` hace el trabajo: una membresía sin combate abierto no
devuelve fila, así que la falta de vínculo y la falta de combate responden
exactamente igual (`TurnStatus.none`). `LIMIT 1` resuelve el mismo borde ya
aceptado en el vínculo — un personaje en dos campañas con combate
simultáneo — quedándose con cualquiera de las dos, sin inventar una UI para
desempatar.

### Lo que el jugador nunca ve

`TurnStatus` (`packages/dnd_engine/lib/src/domain/encounter.dart`) tiene
deliberadamente cuatro valores y ninguno es "el orden completo" ni "quién más
está peleando": `none` / `waiting` / `next` / `active`. El servidor nunca le
manda al jugador el documento del combate, solo esa proyección de cuatro
estados. Es la misma frontera que ya separaba Modo DM del resto de la app,
aplicada a una superficie nueva.

El **lugar** del combate (`Encounter.scenarioId`, un escenario de la
Biblioteca) también es solo del DM. Al cerrar, el servidor lo busca entre los
escenarios de quien cierra —con el `WHERE` de siempre, así que un id ajeno o
borrado queda como «sin lugar»— y guarda en el registro el id y el **nombre de
ese momento** (`EncounterLog.scenarioName`), como el `publicName` de un PNJ:
borrar el escenario después no le quita el lugar a un combate jugado.
`EncounterLog.playerView()` saca los dos, y el aviso de combate terminado no lo
nombra.

### Por qué el turno es casi-en-vivo, y los avisos también

El cliente se refresca al entrar a una pantalla o después de una acción propia,
y tiene dos timers a propósito. Uno es el de los avisos (decisión del
2026-11-04): `PendingEvents` pide los avisos cada 30 s con la página visible
y al volver a la pestaña, porque el jugador deja la ficha abierta en la mesa y
sin eso el aviso de un capítulo cerrado o de un combate terminado no le llega
hasta que navegue. Sigue siendo una cola durable y de una sola entrega; el
turno es lo otro. El otro timer es el del turno: el aviso "preparate, seguís
vos" solo sirve si llega mientras la ficha está abierta, así que `useTurnStatus`
(`src/api/queries.ts`) sondea cada 5 segundos con combate abierto (20 si no hay
ninguno) y se pausa con la pestaña oculta. No usa la cola de avisos (`user_events`): esa cola es
para "esto pasó mientras no mirabas" y se entrega una sola vez; el turno es
"esto es verdad ahora", y si viajara por la misma vía se acumularían avisos de
rondas viejas sin vencer nunca.

Del lado del DM pasa lo mismo con las fichas de los jugadores: la Mesa y la
ficha de un miembro vuelven a pedir los miembros (`useCampaignMembers` con
`membersPollMs`) cada 5 segundos con combate abierto y cada 10 sin él, porque el
vínculo es referencia viva y el jugador anota daño, condiciones y estados en su
ficha. El Combate solo sondea con un combate abierto. Con la pestaña oculta se
pausa y al volver se pone al día.

La ficha de un miembro muestra Personaje, Combate, Inventario y Trasfondo
(`MEMBER_SHEET_TABS`), siempre de solo lectura. Las monedas se ven; las notas de
los objetos no, porque el jugador las escribió para sí. El nombre propio de un
objeto sí se ve: es como se lo llama en la mesa. Lo de las notas es qué se
muestra y no una barrera: la consulta de miembros trae la ficha entera.

### El homebrew de los jugadores

`GET /api/campaigns/<id>/members` trae con cada ficha el `homebrew` de la cuenta
de su dueño **que esa ficha usa** (`homebrewUsedBy` del motor: lo que nombra y lo
que eso nombra a su vez), y nada más de esa cuenta. Sin él, la Mesa, el Combate y
la ficha del miembro calculaban mal: la copia de un objeto regalado tiene un id
(`regalo-<id>`) que el catálogo del DM no conoce. El id del dueño sale de las
filas que autorizó `listMembers`, nunca de la petición.

En el cliente (`useTableCatalog`) completa el catálogo del DM y **nunca pisa** una
entrada oficial ni una suya. Es para leer fichas: los selectores, el Códice y la
lista de homebrew del DM siguen con su propio catálogo. El detalle de una subida
de nivel trae el suyo, según lo que usaban sus dos fotos, mientras el personaje
siga vinculado; con dos miembros del mismo id de personaje no viaja ninguno,
porque la fila no guarda de quién es.

### Los PG que el DM no toca

El DM **no** escribe la ficha del jugador en ningún momento — es una decisión
tomada explícitamente después de haber diseñado lo contrario, y vale la pena
dejar constancia de por qué se dio vuelta: en una mesa presencial el DM dice
"te pega por 8" y el jugador lo anota; que el DM edite en vivo la ficha ajena
es comportamiento de VTT, no de apoyo a la mesa. Cada jugador sigue anotando
sus propios PG. La única escritura del DM en toda esta fase son los PG de los
**monstruos**, que son suyos y efímeros — se pierden al cerrar el combate,
salvo el resumen que queda en `encounter_logs`.

La pantalla lo dice con todas las letras: en la planilla, donde la fila de un
monstruo lleva los −/+ de daño y cura, la de un jugador dice **«en su ficha»**.
No es una fila deshabilitada ni un control que no responde; es el motivo,
escrito en el lugar donde alguien iría a buscar el control.

### La columna del turno

`CombatView` (`packages/dnd_web/src/dm/CombatView.tsx`) es una
planilla con una columna a la derecha de dos solapas:

- **Del turno** — el perfil del monstruo que está jugando, con la iniciativa,
  los PG y la CA arriba y debajo el perfil de la criatura, armado con las
  mismas piezas que el Bestiario (`bestiary/CreatureProfile.tsx`), justamente
  para que una corrección de datos no quede arreglada en una sola. Los PG de esa tira salen del **encuentro** y no
  del catálogo, porque bajan a golpes y el máximo del libro dejaría de ser
  cierto en el primer ataque.
- **Efectos** — todas las anotaciones de la mesa en una sola lista, con de
  quién es cada una.

Cuando el turno es de un jugador **no hay perfil que mostrar**, y la solapa lo
dice en vez de caer a la ficha ajena: es la misma frontera de arriba, aplicada
al lugar donde más tentaba cruzarla.

El número del daño es uno solo para toda la mesa —el «golpe rápido» de la barra
de arriba— y no un campito por fila: un ataque hace el mismo daño al goblin que
le pega que al que tiene al lado, y antes había que tipearlo tantas veces como
enemigos hubiera.

### Sumar monstruos: dos puertas, una regla

Un monstruo entra al combate desde dos lugares: el diálogo «Sumar al combate»
de Combate y el perfil del Bestiario, que suma al combate de la campaña
seleccionada **sin salir del Bestiario**. Armar un encuentro son varias
criaturas distintas, y cada ida y vuelta a Combate perdía la búsqueda y los
filtros.

Las dos puertas construyen las copias con `withMonsters`
(`packages/dnd_engine/lib/src/engine/encounter_monsters.dart`): numeración sobre
lo ya guardado, PG promedio o tirados por copia, iniciativa solo si el combate
ya arrancó, y bando. Es una extensión en `engine/` y no un método de
`Encounter` porque tira dados, y `domain/` no depende de `engine/`.

Las dos también encolan sus escrituras: el diálogo se cierra antes de que el
servidor conteste, y dos sumas seguidas leerían el mismo combate. Combate
calcula sobre lo que dejó su escritura anterior; el Bestiario, que no tiene el
combate en memoria, lo lee (`GET`) recién cuando le toca el turno en la fila.
Entre dos pestañas abiertas sigue ganando la última escritura, igual que antes.

El buscador de criaturas compara sin acentos ni mayúsculas (`fold`, en
`codex/entries.ts`), con el rango de VD y el orden solo en el Bestiario.

### La dificultad del encuentro

Mientras el combate se arma, una banda dice qué tan difícil es. La cuenta es
de `encounterDifficulty` (`dnd_engine`), y es la del SRD 5.2.1 («Dificultad de
los encuentros de combate»): cada personaje aporta un presupuesto de PX por su
nivel, y cada enemigo gasta los PX de su VD.

**El presupuesto es un techo.** El encuentro es de la dificultad más baja en
cuyo presupuesto entra: el libro dice «sin excederlo» y llama moderado a un
encuentro de 1100 PX contra un presupuesto moderado de 1125.

Tres cosas no están en el libro y son criterio de la app:

- **Los aliados.** Un PNJ aliado con ficha es un personaje más y suma su
  nivel al presupuesto. Una criatura aliada —monstruo o PNJ con bloque—
  resta sus PX de los enemigos, y el neto no baja de cero. Los neutrales no
  cuentan.
- **Un enemigo con ficha de personaje** no tiene VD ni PX: es la cuenta de
  un personaje con el signo cambiado, y **descuenta** su nivel de los tres
  presupuestos. Un aliado y un enemigo del mismo nivel se cancelan. Si los
  enemigos con ficha igualan o superan a la mesa no queda presupuesto, y el
  encuentro es extremo aunque no haya PX enfrente.
- **«Extrema»**, el nombre de lo que se pasa del presupuesto alto.
- **Una criatura enemiga sin VD** (un homebrew que no lo cargó) no suma PX,
  y la banda lo dice en vez de callarlo.

La resta de niveles tiene un techo conocido: mide bien al villano con ficha
rodeado de criaturas, que es el caso habitual, y mal a un bando hecho casi
entero de personajes. Cuatro de nivel 3 contra tres de nivel 3 dejan el
presupuesto de un solo personaje y cero PX, y eso se lee «Baja».

Cuenta a quienes **entraron al combate**, no a la mesa entera: si alguien
faltó, el presupuesto es el de los que vinieron. Los dos avisos que acompañan
al número —más de dos enemigos por personaje, y un VD por encima del nivel
más bajo— son los de «Solución de problemas» del mismo capítulo: los PX no ven
cuántas acciones tiene cada bando.

No hay ruta nueva ni dato guardado: todo sale de lo que el cliente ya tiene
del combate, de la mesa y del catálogo.

Se puede apagar: `AppSettings.showEncounterDifficulty` es una preferencia de
la cuenta, prendida por defecto, que se cambia en la sección Ajustes.
Apagada no queda nada que delate la dificultad —ni la banda ni los PX de las
filas—, porque hay DM que prefieren no saberla. Es por cuenta y no por
campaña a propósito: por campaña pediría un campo en `Campaign` con su
migración, y no apareció el caso de quererla en una mesa y no en otra.

## La vuelta del vínculo: la campaña vista por el jugador

Hasta acá el vínculo era de una sola vía. El jugador compartía su ficha, el DM
la miraba, y lo único que volvía eran avisos sueltos en la bandeja. La pestaña
**Campaña** de la ficha (`packages/dnd_web/src/sheet/CampaignTab.tsx`)
es la vuelta, y la sirve **`GET /api/characters/<id>/campaigns`**.

Cuelga de `/api/characters/<id>/…` y no de `/api/campaigns/<id>/…` como todo el
resto, por la misma razón que `/shares` y `/turn`: es el jugador quien pregunta,
y el único nombre que tiene derecho a decir es el de su propio personaje. Una
ruta que le aceptara un id de campaña sería una forma de tantear cuáles existen.

**La autorización es un `WHERE`**: el handler comprueba que el personaje sea de
quien pide (`characters.find`) y llama a una sola consulta,
`CampaignRepository.listPlayerCampaignProjection`, cuyo CTE `linked` parte de
`m.owner_user_id = quien pide AND m.character_id = el personaje`. De ahí cuelgan
los otros bloques (compañeros de mesa, capítulos cerrados, batallas), así que
cada fila devuelta *es* la prueba de que este jugador está vinculado a esa
campaña. El handler **no** le entrega a ningún repositorio un `dmUserId`: ese
id vive y muere dentro del SQL, y el DTO (`PlayerCampaignProjection`) ni lo
lleva.

Ojo con lo que eso implica al probar: es SQL que ningún test ejecuta (los dobles
en memoria lo reimplementan), así que un cambio en esa consulta se revisa a
mano y contra el stack real.

Lo que la respuesta lleva **del texto del DM**, y es a propósito (decisión del
2026-11-11):

- **`currentChapter`**: el capítulo en marcha, con su nombre **y su objetivo**.
  Es el único capítulo cuyo `summary` llega a un jugador. La consulta lo arma en
  su propio CTE (`current_chapter`, con `DISTINCT ON` por vínculo, porque «un
  solo capítulo en marcha» se comprueba en el handler de escritura y no en la
  base) y el handler vuelve a exigir `state = active`.
- **`sharedNotes`**: las notas que el DM marcó «DM y Jugadores» (`Note.shared`,
  esquema 2; una nota nueva nace privada y una v1 se lee como privada), solo de
  capítulos **en marcha o cerrados**. El filtro (`shared = true` y el estado
  del capítulo de la nota) está en el `WHERE` del CTE `shared_notes`; el
  handler lo repite contra los capítulos que la propia proyección trae. Viajan
  `id`, `chapterId`, `title`, `body` y `updatedAt`: nunca el documento entero.

Lo que la respuesta **no** lleva, y no por olvido:

- **El objetivo de los capítulos cerrados.** `Chapter.summary` es lo que el DM
  escribe adentro del capítulo. Se poda dos veces: la consulta devuelve
  `document - 'summary'` y `_playerChapterJson` lo vuelve a quitar. Hay una
  prueba que busca el texto en el cuerpo entero de la respuesta — no en un
  campo, para que también agarre el día que alguien lo anide en otro lado.
- **Los capítulos pendientes**, ni sus notas, aunque estén marcadas para la
  mesa. El que está en marcha no va entre los cerrados (viaja aparte
  como `currentChapter`).
- **Las notas privadas**, que son las de siempre y el valor por defecto.
- **El id de la campaña y el del DM.** La clave de cada bloque es el
  `memberId`, que ya es el asa que el jugador tiene sobre el vínculo.

Dos decisiones de contenido que se ven raras si no se explican:

1. **Las batallas son las de la mesa entera**, no solo aquellas en las que peleó
   el personaje. `EncounterLog.players` guarda **nombres**, así que filtrar por
   nombre haría que renombrar un personaje le borrara el pasado. La pantalla usa
   el nombre solo para la línea «Con Mirna» / «Solo», que degrada sin romperse.
2. **Las batallas de un capítulo que no se muestra van a «Sin capítulo».** Son
   tres casos que dan lo mismo: sin capítulo en marcha, del capítulo activo (que
   no se muestra pero cuyas peleas ya pasaron), y de un capítulo que el DM borró
   — un combate no se borra con su capítulo, a diferencia de una nota.

La pestaña es de **solo lectura sin excepciones**. No escribe la ficha ni la
campaña: lo que el capítulo repartió ya llegó como aviso y lo anota el jugador.

## PNJ

Los PNJ son del **DM**, no de una mesa: viven en una biblioteca de la cuenta y
se vinculan a las campañas donde aparecen. La migración `0010_npcs` agrega dos
tablas y una columna:

| Tabla | Para qué |
|---|---|
| `npcs` | El documento `Npc` (`packages/dnd_engine/lib/src/domain/npc.dart`): nombre, cómo habla, apariencia, trasfondo, notas, tags, retratos y, según el tipo, un bloque propio o el id de su ficha. |
| `campaign_npcs` | El vínculo con una campaña y el estado **en esa** campaña: vivo, muerto o desconocido. El mismo villano puede estar muerto en una mesa y vivo en otra. |
| `characters.kind` | `player` o `npc`. La ficha de un PNJ «personaje jugable» es una fila de `characters` como cualquier otra, para reusar el compilador y la pantalla de ficha enteros. |

Quitar un PNJ de una campaña (`DELETE .../campaigns/<id>/npcs/<npcId>`) borra
solo el vínculo. Borrarlo de la biblioteca (`DELETE /api/npcs/<id>`) se lleva
los vínculos, su ficha y sus retratos por cascada. Son dos verbos distintos a
propósito: el primero es de todos los días y el segundo no se deshace.

### `characters.kind` y sus filtros

Que la ficha de un PNJ viva en `characters` tiene un precio: cada consulta que
antes suponía «toda fila es de un jugador» ahora tiene que decirlo. Filtran
`kind = 'player'`, en el `WHERE` como el resto de la autorización:

- `find`, `listForUser` y `exists` — un PNJ no aparece en «Mis personajes» ni
  en el respaldo, y su ficha no se abre por la ruta de personajes;
- `delete` — borrar por `/api/characters/<id>` con el id de una ficha de PNJ
  responde igual que un personaje inexistente y no toca ni la ficha ni sus
  retratos;
- `createShareCode` (`INSERT … SELECT … WHERE kind = 'player'`) y el canje —
  **la ficha de un PNJ nunca se comparte**. Si se pudiera, un jugador tendría
  por `campaign_members` una puerta a la biblioteca del DM.

Guardar sigue yendo por `upsert`, que solo actualiza el documento: la ficha de
un PNJ que se sube de nivel sigue siendo de un PNJ.

### Bandos, y lo que el jugador ve de las batallas

Cada combatiente tiene un bando (`CombatantSide`: aliado, enemigo, neutral).
Los jugadores son siempre aliados; un PNJ sin estadísticas es siempre neutral,
porque sin PG no puede ganar ni perder. `Encounter` y `EncounterLog` pasaron a
la versión 2 de esquema: la migración pone a los jugadores de aliados y a los
monstruos de enemigos, que es lo que eran.

El registro del combate guarda el nombre propio de cada PNJ y su bando, porque
el Registro es del DM. Al jugador le llega otra cosa: `EncounterLog.playerView()`
deja **solo a los enemigos**, y un PNJ se nombra por su criatura de base
(«Bandido») o por nada, que la pantalla lee como «un enemigo». Un aliado con
nombre propio que el grupo todavía no conoce no puede filtrarse por el
historial de batallas. La poda está en el engine para que el servidor y
el conector MCP no puedan implementarla distinto.

Terminar y guardar un combate acepta `deadNpcIds`: el servidor marca muertos,
en la misma transacción que cierra el combate, solo a los que además estaban
en ese combate — un id de otro PNJ de la cuenta no se toca por esta vía.

En la misma transacción se guardan los PG con que terminó cada PNJ que puede
perderlos (`campaign_npcs.current_hp`, `NULL` es entero), y el próximo combate
de **esa** campaña lo suma con ellos: el compañero herido sigue herido. Va en el
vínculo y no en el PNJ por lo mismo que el estado — en otra mesa llega entero.
Morir borra los PG guardados, y volver de la muerte (`dead` → `alive`) también:
el que resucita vuelve entero. Descartar el combate no guarda nada.

### Por qué exportar es un archivo

Pasarle un PNJ a otro DM **no** crea ninguna fila compartida: es un `.zip`
(`dnd_npc`, manifiesto `npc-bundle.json`) que el otro importa como copia
propia. Una biblioteca compartida entre cuentas sería una segunda puerta
además de `campaign_members`, y todo este documento existe para que haya una
sola. El archivo nunca lleva en qué campañas estaba ni su estado en cada una;
las notas viajan solo si quien exporta las marca.

El ZIP lo arma el servidor (`GET /api/npcs/<id>/export`, con el escritor del
motor) y la autorización vive en el `WHERE` de
`npcs.find`: un PNJ ajeno responde igual que uno inexistente. Qué viaja lo
decide quien exporta —`background`, `tags` y `notes` valen `true` solo con
`=1`—. La vista previa (`POST /api/npcs/import/preview`) pasa por la misma
lectura que la importación y **no escribe nada**: ni repositorios ni retratos.

El personaje que un jugador exportó desde «Mis personajes» (`dnd_bundle` con
un solo personaje) también entra como PNJ con ficha, y la misma ruta de
importación lo adopta **en el servidor** (`NpcBundleCodec.decodeForImport`),
así que sigue habiendo una sola puerta. Se lee con el decodificador validado
del respaldo, con sus límites de tamaño y de rutas, y no con el del cliente,
que abre el ZIP sin límites. Es el mismo criterio que el resto: el
jugador entrega un archivo, nadie lee su cuenta. Al revés no hay camino — un
PNJ nunca se traspasa a un jugador.

## Escenarios

Los lugares del DM (nombre, descripción, una portada y enlaces a personajes)
viven en `scenarios` (migración `0016_scenarios`), una tabla de un solo dueño
como `npcs`: toda consulta filtra por `dm_user_id` en el `WHERE` y ningún
jugador los lee por ninguna ruta. Son una pestaña de la Biblioteca
(`/dm/escenarios`).

Los enlaces se guardan como claves de texto, `npc:<id>` o
`member:<campaign_members.id>`, y no como claves foráneas: un escenario puede
apuntar a un PNJ de la biblioteca o a un personaje de una mesa. Al guardar, el
servidor compara cada clave contra `GET /api/scenarios/characters` —los PNJ
del DM y los miembros de **sus** campañas—, así que un escenario no puede
apuntar a una ficha que el DM no alcanza. Si después el PNJ se borra o el
jugador corta el vínculo, la clave queda y simplemente deja de aparecer: la
lectura cruza contra esa misma lista. El cliente solo manda `characterKeys`
cuando el DM tocó la selección, y entonces ya sin las vencidas.

Esa misma lista trae, para cada personaje, la clave de su primer retrato, su
encuadre y las campañas donde aparece (la del vínculo en un miembro, las de `campaign_npcs` en
un PNJ): con eso se dibujan los medallones y se filtra la Biblioteca por
campaña. La clave del retrato de un miembro es de la otra cuenta y no abre
nada por sí sola: el cliente la pide por la ruta del vínculo, que la resuelve
desde `campaign_members`.

La portada va en la fila (`BYTEA`), no en el almacén de retratos: es una por
escenario, del DM y sin variantes de tamaño. Tiene el mismo límite y la misma
validación de formato que un retrato, y se pide con `?v=<updatedAt>`, por lo
que se cachea como inmutable.

En la ficha del escenario, cada `@Nombre` de la descripción que coincide con un
personaje de esa lista u otro escenario es un enlace a su ficha. A diferencia
del Registro, no abre el panel lateral ni ofrece el selector de `@` al
escribir: la descripción no es de una campaña. En la tarjeta de la lista se
muestra sin la `@`.

## Mapa de la campaña

Los que el DM quiera por campaña (uno por ciudad, por acto…), en
`campaign_maps`, y **uno solo en la mesa**. La clave es `(dm_user_id, id)` y se
van en cascada con la campaña. En la fila van `name`, `created_at` (el orden de
la lista), el documento (`CampaignMap` del motor, con su `schemaVersion`: la
proporción de la imagen, los lugares, los personajes y PNJ ubicados, la niebla y
si es visible) y la imagen (`BYTEA`, con el límite y la validación de formato de un
retrato), como la portada de un escenario. El nombre es de la fila y no del
documento, así que el motor no cambió al pasar de uno a varios, y renombrar no
sube `version`: no hay nada que una pestaña abierta pueda pisar. La migración
`0021_campaign_maps_many` les dio a los que ya existían un id y, de nombre, el
de su campaña.

### Uno solo en la mesa

Lo garantiza la base y no el cliente: el índice único parcial
`campaign_maps_one_shared` sobre `(dm_user_id, campaign_id)`, solo para las filas
con `shared`, hace imposibles dos visibles aunque un handler se equivoque.

Por eso guardar un mapa visible apaga primero el que estaba, en **dos sentencias
dentro de una transacción** y no en una con CTE: Postgres revisa el índice fila
por fila y no garantiza en qué orden corren las dos actualizaciones de un CTE.
Al apagado le sube la `version`, así su pestaña abierta recibe un 409 en vez de
volver a prenderlo. Y si el guardado da 409, la transacción se deshace entera:
un guardado que no entra no puede haber dejado a la mesa sin mapa.

### Niebla y versiones

La niebla es una grilla de bits de 128 columnas y las filas que dé la
proporción: pintar no hace crecer el documento, como pasaría guardando cada
trazo. Por eso la proporción solo cambia junto con la imagen (un `PUT` del
documento con otra es un 400), y cambiar la imagen vuelve a taparlo todo: lo
destapado era de otra.

Hay **dos versiones** a propósito. `version` sube con cada guardado, y es la que
hace que una segunda pestaña reciba un 409 en vez de pisar. `image_version` sube
solo con la imagen, y es la que va en `?v=`: el DM guarda varias veces por
minuto mientras pinta, y si la URL dependiera de `version` cada trazo les haría
bajar la imagen entera de nuevo a todos los jugadores. Las de un mapa nuevo
arrancan en la hora y no en 1, para no repetir una que un navegador ya tiene en
caché: la URL de la imagen del jugador no dice de qué mapa es.

| Ruta | Quién | Qué hace |
| --- | --- | --- |
| `GET /api/campaigns/<id>/maps` | DM | La lista: id, nombre, si está visible, las dos versiones y lo que se está señalando. |
| `POST /api/campaigns/<id>/maps` | DM | Crea uno con nombre, imagen y proporción; nace tapado y oculto. |
| `GET /api/campaigns/<id>/maps/<mapId>` | DM | El mapa entero con su nombre y sus dos versiones. |
| `PUT /api/campaigns/<id>/maps/<mapId>` | DM | Guarda el documento sobre la `version` que leyó; 409 si cambió. Si viene visible, apaga el otro. |
| `DELETE /api/campaigns/<id>/maps/<mapId>` | DM | Lo borra, imagen incluida. |
| `PUT /api/campaigns/<id>/maps/<mapId>/name` | DM | Lo renombra (de 1 a 80 caracteres). |
| `PUT /api/campaigns/<id>/maps/<mapId>/image` | DM | Cambia la imagen y la proporción. |
| `GET /api/campaigns/<id>/maps/<mapId>/image?v=` | DM | La imagen, cacheada como inmutable. |
| `GET /api/characters/<id>/campaigns/<memberId>/map` | Jugador | El mapa podado y los personajes y PNJ que se ven en él. |
| `GET /api/characters/<id>/campaigns/<memberId>/map/image?v=` | Jugador | La imagen, cacheada como inmutable. |
| `GET /api/characters/<id>/campaigns/<memberId>/map/places/<placeId>/cover` | Jugador | La portada del escenario de un lugar a la vista. |
| `GET /api/characters/<id>/campaigns/<memberId>/map/portraits/<otherMemberId>/<archivo>` | Jugador | El retrato de un compañero o de un PNJ a la vista en el mapa. |
| `POST /api/campaigns/<id>/maps/<mapId>/ping` | DM | «Señalar»: un punto `{x, y}` del mapa, de 0 a 1. |

La ruta del jugador entra por el **id del vínculo** y no por el de la campaña,
que no le llega (`Campaign.playerView()`). Tampoco lleva el id de un mapa:
siempre es el que está en la mesa.

### Lo que el jugador nunca recibe

- **Los mapas que no están en la mesa**: ni documento, ni imagen, ni nombre. Si
  no hay ninguno visible es un 404, igual que una campaña ajena o una sin mapas.
- **Los lugares ocultos o bajo la niebla**, ni su portada.
- **El `scenarioId`** de los que sí ve: apunta a algo del DM. Del lugar lee el
  nombre, el «Texto para la mesa» y la portada; nunca la descripción del
  escenario, que el DM escribe para sí.
- **Las fichas bajo la niebla, salvo la propia** (cada uno sabe dónde está su
  personaje), ni el nombre de esos personajes: `members` lleva solo a los que
  quedan en el mapa después de la poda.
- **El nombre de un PNJ ubicado**: se ve su ficha con el retrato, pero viaja sin
  nombre, porque el grupo puede no conocerlo (la misma regla que en las batallas
  del jugador). «Mostrar a la mesa» tampoco lo dice, ni en las iniciales.

La poda es `CampaignMap.playerView()`, en el motor, y el servidor la aplica
antes de responder. «Mostrar a la mesa» dibuja esa misma vista en el
dispositivo del DM, sin `self`: la miran todos juntos, así que no se ve a nadie
bajo la niebla. Quien se fue de la mesa tampoco aparece, ni un PNJ que se quitó
de la campaña: sus fichas se sacan al leer, porque validarlas al guardar no
alcanza.

Personajes y PNJ comparten `tokens` en el documento, por id de vínculo o de PNJ.
Los PNJ salen de `NpcRepository.listForCampaign`, para el jugador con el
`dmUserId` y la campaña de la fila que `_forPlayer` ya autorizó.

**Riesgo aceptado:** la niebla se dibuja en el navegador y la imagen viaja
entera, así que con las herramientas del navegador se ve lo que hay debajo. Lo
que no viaja son los lugares ni las fichas tapadas.

### La autorización del jugador

Es una sola consulta (`_forPlayer` en `campaign_map_repository.dart`, la misma
para el mapa y para la imagen) que une `campaign_members` con `campaign_maps` y
exige en el `WHERE` el id del vínculo, la cuenta que pide, su ficha y que el
mapa esté visible, que como mucho es uno. La portada de un lugar lee el
escenario con el `dmUserId` de esa fila ya autorizada, nunca con algo de la
petición: es la excepción que describe `CLAUDE.md`.

### Los retratos del grupo

Es la única vía por la que un jugador lee algo del almacenamiento de otra cuenta,
así que exige cuatro cosas y cualquiera que falle responde el mismo 404
(`portrait_not_found`): vínculo propio con un mapa en la mesa (`_forPlayer`),
`otherMemberId` de la campaña **con ficha en la vista ya podada** de quien pide
(uno bajo la niebla no expone su retrato), y el nombre del archivo igual al
retrato actual de ese compañero. El `ownerUserId` con el que se lee el archivo
sale de la fila que la consulta del jugador ya autorizó, nunca de la petición, y
no viaja al cliente. Con el retrato de un PNJ es igual: el dueño es el DM de esa
fila.

El `ETag` del mapa no cambia por un retrato nuevo, igual que no cambia por el
nombre de un personaje: se ve con la próxima respuesta que sí cambie.

### Señalar

El punto señalado vive **en memoria del servidor**, no en el documento del mapa
ni le sube la `version`. Dura 8 s: con la ficha consultando cada 5, toda pestaña
abierta lo ve una vez. Mientras dura, la respuesta del jugador trae `ping` y su
`ETag` termina en `-p<id>`, para que no salga un 304. Solo lo puede mandar el DM
del mapa. Se pierde al reiniciar y no se comparte entre réplicas.

### Casi en vivo

La ficha consulta el mapa cada 5 s. La respuesta lleva `ETag`
(`"<mapId>-<version>-<nombre en Base64>"`) y `cache-control: private, no-cache`:
el navegador la guarda y la revalida solo, así que un mapa quieto cuesta un 304
sin cuerpo. El id está porque cambiar el mapa de la mesa por otro con el mismo
número de versión no puede responder 304: el jugador seguiría viendo el
anterior. El nombre, porque el jugador lo ve en el título de la tarjeta y
renombrar no sube la versión.

**«Mostrar a la mesa»** (`/dm/campanas/<id>/mapa/pantalla`) es el mapa solo,
para dejarlo fijo en un monitor o una tele mientras el DM edita en su equipo.
Entra con la cuenta del DM, así que no abre ninguna ruta nueva: consulta la lista
de mapas cada 2 s y vuelve a pedir el documento cuando sube su `version`. Muestra
el que está en la mesa, dibujado con la misma `playerView()`, y si no hay ninguno
visible lo dice. No pide los avisos de la cuenta: los marcaría como vistos y los
leería toda la mesa.

La imagen se pide con `?v=<mapId>-<imageVersion>` y se guarda como `immutable`:
la ruta del jugador es la misma para todos los mapas de la campaña, y
`imageVersion` sola puede repetirse entre dos.

La portada de un lugar también va con `ETag` y no con `?v=`: el jugador no conoce
el escenario ni su fecha, y la URL no cambiaría cuando el DM le cambia la
portada.

## Música

Las escenas de música viven **dentro del documento de la campaña**
(`Campaign.musicScenes`, esquema 2), no en una tabla: son pocas, se reordenan
juntas y solo las toca el DM, así que se guardan con el mismo
`PUT /api/campaigns/<id>` y su `WHERE`. No hay ruta nueva.

El costo es que la campaña ya no es entera del jugador. La proyección de
`GET /api/characters/<id>/campaigns` las poda dos veces: la consulta lee
`c.document - 'musicScenes' - 'memberOrder' - 'npcOrder'` y el handler
serializa con `Campaign.playerView()`. La prueba «las escenas de música y el
orden de la Mesa y de los PNJ no viajan» lo fija.

### El orden de la Mesa

`Campaign.memberOrder` (esquema 3) guarda en qué orden acomodó el DM a los
personajes de la Mesa: ids de vínculo, en el mismo documento y con la misma
doble poda que las escenas. Los que no figuran van al final en el orden del
servidor, y un id que ya no existe se ignora, así que echar a alguien no obliga a
limpiarlo. Como el `PUT` reemplaza el documento entero, quien lo cambia relee la
campaña antes de escribir (`editCampaign`) para no pisar las escenas.

`Campaign.npcOrder` (esquema 4) hace lo mismo con los PNJ de la sección PNJ de
la campaña: ids de PNJ, el mismo contrato y la misma doble poda. El orden de
la Biblioteca de PNJ, en cambio, no es de ninguna campaña: va en los ajustes de
la cuenta (`npcOrder`, junto al `characterOrder` del dashboard), que nunca
viajan a otra.

Milantus no guarda audio: cada escena es un enlace de YouTube o YouTube Music,
y suena el reproductor embebido de YouTube (`dm/MusicPlayer.tsx`).
El reproductor vive en la pantalla del Modo DM, no en una sección: cambiar de
sección no lo desmonta y salir del Modo DM lo descarta, que es lo que corta la
música. YouTube exige su reproductor a la vista, así que minimizarlo lo pausa.
Spotify se probó y se sacó en 0.29.0: su reproductor embebido pasa solo
vistas previas aunque el DM tenga la sesión iniciada, y sonar completo exige
su API, con Premium y un tope de cinco cuentas cargadas a mano. Al armar un combate pregunta por las escenas marcadas;
nunca cambia la música solo.

## Claude

Claude también opera el Modo DM, como conector MCP autorizado con Zitadel. Sus
herramientas llaman a los mismos repositorios con la cuenta del token, así que
la autorización es este mismo `WHERE`. El detalle está en [MCP](mcp.md).

## Qué probar al tocar esto

Las pruebas negativas de `packages/dnd_server/test/app_test.dart`, grupo
`/api/campaigns y compartir personajes`, son el contrato real:

- un código no se canjea dos veces;
- canjear contra una campaña ajena falla y no quema el código;
- sin vínculo, la campaña no muestra ninguna ficha;
- compartir un personaje ajeno responde como si no existiera;
- un tercero no puede cortar un vínculo del que no es parte;
- una cuenta no puede marcar vistos los avisos de otra.

El subgrupo `capítulos` agrega:

- los capítulos de una campaña ajena no se ven ni se tocan por ninguno de los
  cinco verbos;
- un `PUT` con `state: completed` se rechaza;
- no se pueden poner dos capítulos en marcha, y el error nombra al que corre;
- reguardar el que ya está en marcha (para corregirle el nombre) no choca contra
  sí mismo;
- cerrar avisa a cada jugador y a ninguno al DM, con `grantsLevel` según el
  capítulo;
- cerrar dos veces no repite el aviso;
- borrar la campaña se lleva sus capítulos.

El subgrupo `dar un objeto desde la Mesa` fija: regalo y aviso solo al dueño con la ficha intacta, el mismo 404 para lo ajeno y lo inexistente, 400 para lista vacía, categoría inválida, texto libre y homebrew ajeno.

El subgrupo `reparto de objetos` fija: cada dueño recibe solo lo suyo y el aviso
lleva lo suyo; la ficha no cambia; un `memberId` de otra mesa o un homebrew que
no es del DM es un 400 sin efectos; cerrar sin cuerpo no cambia; cerrar dos
veces no repite regalos; la campaña del jugador no dice a quién le tocó qué;
borrar el personaje se lleva sus regalos; listar, reclamar y resolver lo ajeno
responde como lo inexistente; y reclamar un homebrew crea la copia sin pisar
nada propio y sin duplicarse.

El subgrupo `campaña vista por el jugador` agrega:

- el jugador ve su campaña con los capítulos cerrados y las batallas;
- **el objetivo del capítulo no aparece en el cuerpo** — y la misma prueba
  comprueba primero que el DM sí lo ve, para no pasar por tener un capítulo sin
  objetivo;
- los capítulos `planned` y `active` no van entre los cerrados;
- una nota privada no se devuelve, ni una compartida de un capítulo pendiente;
  una compartida de un capítulo en marcha o cerrado sí;
- el objetivo llega solo del capítulo en curso (`currentChapter`), nunca de un
  cerrado;
- no viaja el id de la campaña ni el del DM;
- un personaje sin vínculos devuelve la lista vacía, no un error;
- preguntar por un personaje ajeno responde 404.

El subgrupo `cuaderno` (con `subidas de nivel`) agrega que el Registro de una
campaña ajena no se ve ni se toca, que una nota exige título y un capítulo
existente, y que el combate cerrado aparece pero el descartado no deja entrada.
Que la foto de una subida no lleve lo privado y no la lea otra cuenta también
está ahí.
`Conceder Inspiración Heroica` fija que el aviso le llega al dueño, que no toca
la ficha y que un DM ajeno recibe 404.
`Avisar renombre` fija lo mismo (aviso y bandeja del dueño, ficha intacta, el DM no
resuelve la bandeja) más el 404 de un vínculo de otra campaña y el 400 de un
monto de 0 o fuera de ±20.

El subgrupo `combate`, dentro del mismo archivo, agrega:

- un DM ajeno recibe 404 al leer o guardar el combate de otra cuenta;
- cerrar el combate borra el encuentro y deja el log grabado, incluso sin uno
  abierto (no hace nada, no es un error);
- borrar la campaña deja el combate inalcanzable;
- un jugador sin vínculo obtiene `none`, nunca un error que revele que el
  combate existe;
- un jugador no puede preguntar por el turno de un personaje ajeno.

`packages/dnd_server/test/npc_routes_test.dart` agrega las de PNJ:

- un PNJ ajeno responde como uno inexistente al leerlo, editarlo o borrarlo;
- la ficha de un PNJ no se lista, no se comparte y no se borra por la ruta de
  personajes;
- la batalla que ve el jugador no nombra a ningún PNJ, ni siquiera a los
  aliados, y nombra a los enemigos por su criatura;
- `deadNpcIds` ignora los PNJ que no estaban en ese combate.

`packages/dnd_server/test/script_routes_test.dart` agrega las del guion:

- un guion ajeno responde como uno inexistente;
- una acción de progreso inválida no guarda nada;
- el hito de una entrada lo pone el servidor y no el cliente, y moverla de
  capítulo lo borra;
- el jugador no ve el guion ni los hitos.

`packages/dnd_server/test/campaign_map_routes_test.dart` agrega las del mapa:

- guardar sobre una versión vieja es un 409, y la proporción solo cambia con la
  imagen;
- otra cuenta recibe 404 al listar, crear, leer, guardar, renombrar, subir la
  imagen o borrar, y el mapa queda igual;
- con dos mapas, prender uno apaga el otro y el jugador recibe el nuevo, aun
  mandando el `ETag` del anterior;
- un guardado con una versión vieja (409) no apaga el mapa de la mesa;
- renombrar cambia la lista, y un nombre vacío es un 400;
- borrar el mapa de la mesa deja al jugador en 404, aunque queden otros;
- el jugador recibe 404, del mapa y de la imagen, hasta que está visible;
- no le llegan los lugares ocultos ni los tapados, ni el `scenarioId`;
- la portada llega solo de un lugar a la vista;
- bajo la niebla cada jugador recibe solo su ficha, y la de quien dejó la mesa
  no viaja;
- un mapa sin cambios responde 304;
- el jugador lee el retrato de un compañero a la vista, y no el de uno bajo la
  niebla ni con otro nombre de archivo;
- un PNJ a la vista le llega al jugador sin nombre, y uno bajo la niebla o
  quitado de la campaña no le llega, ni su retrato;
- lo que el DM señala le llega al jugador con otro `ETag`, y otro DM recibe 404.

Ninguna se puede relajar para hacer pasar otra cosa.
