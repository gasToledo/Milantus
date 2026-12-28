# MCP de Milantus

Claude se conecta a Milantus como conector personalizado y trabaja sobre la
cuenta de quien lo conectó: sus personajes, las campañas que dirige o en las
que juega, su homebrew y el catálogo SRD. Vive en el mismo servidor, en
`POST /mcp`. Cómo configurarlo está en
[Despliegue](../operaciones/despliegue.md#conector-mcp-para-claude).

## Autorización

OAuth 2.1 con PKCE contra **Zitadel**, que es el servidor de autorización.
Milantus no emite tokens: los valida.

- `/.well-known/oauth-protected-resource/mcp` (RFC 9728) dice que el recurso
  es `…/mcp`, que el emisor es Zitadel y qué scopes pedir. Un 401 de `/mcp`
  lleva `WWW-Authenticate: Bearer resource_metadata="…"`, que es por donde
  Claude lo descubre.
- `requireMcpToken` (`lib/src/auth/mcp_token.dart`) valida el access token
  como **JWT con JWKS**: firma contra `/oauth/v2/keys`, emisor, vigencia y que
  la audiencia incluya el proyecto de Milantus. Sin llamada de red por pedido;
  las claves se recargan ante un `kid` desconocido, a lo sumo una vez por
  minuto. Por eso la app de Zitadel emite *Token Type: JWT*.
- Zitadel no soporta el parámetro `resource` (RFC 8707): la audiencia se pide
  como scope (`urn:zitadel:iam:org:project:id:{proyecto}:aud`), que la
  metadata publica y Claude pide solo.
- El `sub` se resuelve con `findOrCreateAccount`, la misma cuenta del login
  web. `requireSession` y la cookie no cambian, y el Bearer no abre `/api`.
- **Cliente:** un client ID fijo, público, registrado a mano en Zitadel. Zitadel
  no tiene CIMD todavía, y su registro dinámico habría que abrirlo a
  cualquiera. Cuando publique CIMD, Claude puede usar su identidad publicada
  sin tocar el servidor.

### Lectura y escritura

El token no lleva permisos: toda cuenta que autorizó el conector **lee** lo
suyo. **Escribir** depende de un interruptor de la propia cuenta,
`mcpWrite` en sus ajustes (Ajustes › Conectar con tu Asistente IA), apagado
salvo que la persona lo prenda. `requireMcpToken` lo lee en cada petición,
así que apagarlo corta la escritura en la llamada siguiente sin esperar a que
venza el token. Ninguna herramienta recibe el repositorio de ajustes: el
asistente no puede prenderlo.

Una herramienta de escritura con el interruptor apagado responde un error de
herramienta (no un 403: volver a autorizarse no cambiaría nada) que dice dónde
activarlo, y queda auditada como `sin_permiso`.

Antes eran roles del proyecto en Zitadel (`milantus_lectura` /
`milantus_escritura`) que había que otorgar a mano por cuenta; la metadata
ahora pide solo `openid` y la audiencia.

### La sección de Ajustes

`GET /api/mcp` (con la cookie) devuelve la URL del conector y el client ID
para copiarlos. Sin MCP en el servidor la ruta no existe, responde 404 y la
sección no se muestra.

## Las herramientas

`lib/src/app_mcp.dart`. Llaman a los repositorios con la cuenta del token: la
autorización es la del `WHERE`, y lo ajeno responde igual que lo inexistente.
Las validaciones que antes vivían solo en un handler (la nota en un capítulo
propio, crear y editar un PNJ) son funciones que usan los dos caminos. Las notas
de `crear_nota` llevan el hito en marcha igual que las de la app.

| Lectura | Escritura |
|---|---|
| `listar_personajes`, `ver_personaje`, `ver_jugador` | `aplicar_dano_o_curacion` |
| `listar_campanas`, `ver_campana` | `gestionar_condicion`, `descanso` |
| `ver_encuentro`, `buscar_catalogo` | `crear_nota` |
| `listar_homebrew`, `listar_pnj`, `ver_eventos` | `crear_pnj`, `actualizar_pnj`, `crear_homebrew`, `editar_homebrew` |
| `listar_guiones`, `ver_guion` | `crear_guion`, `editar_guion`, `asignar_guion`, `avanzar_guion` |
| | `crear_campana`, `crear_capitulo`, `crear_escenario`, `crear_escena_musica` |
| | `estado_campana`, `estado_capitulo`, `estado_pnj` |
| `opciones_ficha` | `editar_campana`, `editar_capitulo` |
| `listar_escenarios` | `editar_escenario`, `editar_escena_musica`, `vincular_imagen`, `pedir_subida_imagen` |
| | `combate`, `cerrar_combate` |
| | `editar_nota`, `borrar_nota` |
| | `dar_inspiracion`, `dar_renombre`, `dar_objetos` |
| `opciones_nivel` | `editar_ficha` |
| `ver_mapa` | `editar_mapa` |

- **Crear** campaña, capítulo, escenario y escena de música usa los mismos
  modelos y repositorios que la app: la campaña toma un id legible de su
  nombre, el capítulo nace planificado y la escena de música acepta solo
  lo que reconoce `MusicSource.parse`. La portada del escenario va por
  `vincular_imagen`; sus personajes vinculados quedan para la app.
- **Estados.** `estado_capitulo` valida lo mismo que la ruta de la app (uno
  solo en marcha, un cierre no se deshace) y cierra con `_completeChapter`,
  el mismo cierre de la app sin reparto: el botín llega como texto a todos.
  El reparto fino por personaje sigue en la app. `estado_pnj` usa
  `NpcRepository.link`, que suma el PNJ a la campaña si no estaba.
- **PNJ con estadísticas.** `crear_pnj` arma el bloque con `Npc.draft` (copia
  de una criatura, o el bloque entero validado con `Creature.fromJson`). La
  ficha sale de `CreationDraft`, el creador de la app: `opciones_ficha`
  aplica las acciones sin guardar y devuelve `viewJson` (lo pendiente y las
  opciones), y `crear_pnj` las vuelve a aplicar y confirma. Una acción que el
  creador no conoce se rechaza, porque él la ignoraría en silencio. La ficha
  nace en nivel 1; después se cambia con `editar_ficha`.
- **Editar** campaña y capítulo toca solo los campos que llegan. Un capítulo
  cerrado no se edita, como en la app; los objetos del catálogo del botín se
  eligen en la app. Escenario y escena de música, igual: el escenario guarda
  con `ScenarioDraft` sin tocar portada ni vínculos, y la escena vuelve a
  pasar por `MusicSource.parse`. `editar_homebrew` reemplaza el documento
  entero, con la validación de `crear_homebrew`, y solo si la entrada ya
  existe. `actualizar_pnj` cambia el bloque de un PNJ de tipo bloque; el tipo
  no cambia y la ficha de un PNJ con ficha va por `editar_ficha`.
- **Ficha de un jugador.** `ver_jugador` resuelve el vínculo con
  `findMember`, que filtra por el DM en la consulta, y calcula la ficha con
  el catálogo oficial más el homebrew del dueño que esa ficha usa
  (`homebrewUsedBy`), como la ruta de miembros de la app. Es la única lectura
  del MCP que pasa un `userId` ajeno al repositorio, y es correcta por la misma
  razón: sale de la fila de `campaign_members` ya autorizada. No hay
  herramienta que la escriba, y no trae el Diario: la ficha ajena de la app
  muestra el Trasfondo y no el Diario, y el MCP no ve más que el DM.
- **Notas.** `editar_nota` comprueba que la nota exista antes del `upsert`,
  como la ruta de la app, y revalida el capítulo con `_validateNote`.
  `borrar_nota` es la única herramienta que borra algo fuera del combate.
- **Avisos sueltos.** `dar_inspiracion`, `dar_renombre` y `dar_objetos`
  llaman a `_grantHeroicInspiration`, `_grantRenown` y `_giveItems`, los
  mismos núcleos que las rutas de la Mesa: son avisos y no escriben la ficha
  del jugador. `dar_objetos` además rechaza un id que no está en el catálogo
  de la cuenta. La subida de nivel llega solo al cerrar un
  capítulo, como en la app; el oro también, aunque la Mesa tiene además «Dar
  oro», que acá no tiene herramienta.
- **Ficha propia.** `editar_ficha` aplica acciones de `SheetActions` en
  orden, dentro de una transacción, y guarda una vez; después corre
  `_afterOwnCharacterSaved`, lo mismo que el `PUT` de la app, así cada nivel
  nuevo llega al Cuaderno del DM. Los retratos van por
  `vincular_imagen` (son archivos), y `addItem` y `buy` rechazan un objeto que no existe. `opciones_nivel` lee
  `LevelUp.viewJson`, la misma vista que el asistente de la web.
- **Ficha de un PNJ.** `ver_personaje`, `opciones_nivel` y `editar_ficha`
  aceptan `pnjId` en vez de `personajeId`: la ficha es del DM que la creó, no
  de un jugador, y se llega a ella por su PNJ (`findNpcSheet`). No pasa por
  `_afterOwnCharacterSaved`, porque no hay Cuaderno que avisar, y rechaza
  nombre, trasfondo y Diario, que en un PNJ viven en su documento. Daño,
  condiciones y descansos siguen siendo solo de personajes: los PG de un PNJ
  van por campaña.
- **Imágenes.** `vincular_imagen` recibe una dirección https y el servidor baja
  el archivo (`lib/src/mcp/remote_image.dart`): un modelo no puede escribir los
  bytes de una imagen dentro de la llamada. La
  dirección es entrada no confiable y el servidor comparte red con Postgres y
  Zitadel: solo https, solo IP públicas, conectando a la misma IP que se
  comprobó y revisando cada redirección, con tope de tamaño (el de los
  retratos) y de tiempo. El destino se comprueba antes de bajar nada. Escribe
  con `ScenarioDraft`, `NpcEdits` o `SheetActions`, como la app; el retrato de
  un PNJ con ficha va a su ficha, y la imagen de una vinculación que falla se
  borra del almacén.
- **Subir un archivo.** `pedir_subida_imagen` comprueba el destino y devuelve
  `PUT /api/mcp/imagenes/<token>`, al que el asistente manda los bytes con
  `curl` desde donde esté el archivo. Esa ruta no lleva cookie ni Bearer: la
  autoriza el token (256 bits), atado a una cuenta y un destino, que vence a
  los 10 minutos y se gasta al primer intento, antes de leer el cuerpo. Vuelve
  a mirar `mcpWrite`, así que apagar el interruptor corta también los enlaces
  entregados. Viven en memoria: un reinicio los pierde y se pide otro. Las dos
  entradas guardan con `_ImageLinker` (`lib/src/app_images.dart`).
- **Mapa.** `editar_mapa` aplica `CampaignMapEdits` y guarda con la versión
  leída: si el DM lo cambió en el medio, no pisa. La imagen, el nombre y
  «Señalar» quedan en la app; `ver_mapa` no devuelve la niebla.
- **Combate.** `combate` aplica acciones de `EncounterActions` en orden,
  dentro de una transacción con el encuentro bloqueado, y guarda una sola vez.
  El conector completa lo que la app arma antes de llamar al motor: el nombre
  del jugador sale de su fila de `campaign_members`; el PNJ se vincula a la
  campaña si no estaba y entra con su entrada como la sirve el servidor; en
  `start`, la iniciativa de cada jugador es obligatoria y la de monstruos y PNJ
  que falte sale de `suggestInitiatives`. `cerrar_combate` usa
  `_closeEncounter`, el mismo cierre que `DELETE .../encounter`.

- **La ficha** sale de `CharacterCompiler` con la Forma Salvaje y el Cansancio
  encima, como en la app. El servidor carga el catálogo SRD al arrancar
  (`DND_CONTENT_DIR`, que el Dockerfile copia a la imagen) y le suma el
  homebrew de la cuenta en cada llamada. Trae también habilidades, rasgos,
  resistencias e idiomas; las monedas y el inventario salen del personaje
  (no son reglas), con el nombre del catálogo resuelto.
- **Daño, condiciones y descansos** usan `CombatOps` sobre un personaje
  propio. El DM no escribe fichas ajenas tampoco por acá.
- **Campañas:** la vista del DM si la dirige; si juega, `_playerCampaignJson`,
  **la misma función** que `/api/characters/<id>/campaigns`: capítulo en curso,
  notas compartidas y poda en un solo lugar. Antes el MCP copiaba la poda a
  mano y se perdían esas dos cosas.
- **Compartir** es publicar: `crear_nota` es privada salvo `compartida`, y
  `avanzar_guion` con `compartir`. Las instrucciones le piden al modelo que lo
  haga solo si el DM lo pidió.
- **Guion:** las mismas reglas del motor que la app, sin nada propio.
  `crear_guion` y `editar_guion` reciben una lista de acciones de
  `ScriptEdits` y las aplican **todas o ninguna**; lo que el motor deja pasar
  en silencio porque la app no lo manda (una nota o un vínculo ilegibles, un
  campo de otro tipo) acá es un error, porque el modelo creería que lo
  guardó. `avanzar_guion` traduce `alcanzar`, `volver` y `compartir` a
  `ScriptProgressOps`; compartir crea la nota visible en el Registro como
  `sharedNote` de la web, recién después de que el motor acepta la acción.
  Todo pasa por `campaigns.find` y `chapters.find` de la cuenta, como
  `onChapter` en `app_scripts.dart`.
- **Lo que lee el modelo:** las `instructions` de `mcp_handler.dart` son la
  guía general (por dónde arrancar, qué no se negocia, qué se hace solo en la
  app, qué es un guion y su flujo), y cada descripción dice cuándo usar la
  herramienta, de dónde sale cada id y qué devuelve. Una descripción que
  afirma una regla (temporales, descansos) tiene que coincidir con
  `CombatOps`: ningún test lo compara. Además
  `_scriptActionsHelp` en `app_mcp.dart` es la referencia de cada acción. Un
  cambio en `ScriptEdits`, `ScriptNote` o `ScriptLink` pide actualizar ese
  texto: ningún test lo compara.
- Esquemas con `additionalProperties: false`, anotaciones `readOnlyHint` /
  `destructiveHint`, salida en `structuredContent` más un resumen, y listados
  paginados con `cursor`.

Afuera: borrar, importar respaldos, generar o encuadrar retratos, canjear
códigos, la imagen del mapa de la campaña y `/api/feedback`.

## Protocolo y operación

- HTTP «Streamable» en su forma mínima (`lib/src/mcp/mcp_handler.dart`): un
  POST por mensaje, respuesta JSON, sin SSE ni sesión. Escrito a mano: `dart_mcp`
  no trae Streamable HTTP y `mcp_dart` es una dependencia grande para cuatro
  métodos.
- Cada resultado lleva el dato en `structuredContent` y, además, el mismo JSON
  como texto después del resumen: los clientes que no leen `structuredContent`
  (Gemini) se quedaban sin ids.
- Un `Origin` que no sea la propia app responde 403.
- Tope de 60 llamadas por minuto y por cuenta (429).
- `mcp_audit_log`: cuenta, herramienta y resultado, sin argumentos, 90 días.

## Qué probar al tocar esto

`packages/dnd_server/test/mcp_test.dart`, con tokens firmados por una clave del
propio test: sin token, vencido y con otra audiencia (401 con la metadata);
una cuenta con el interruptor apagado intentando escribir (error de
herramienta, ficha sin tocar) y escribiendo al prenderlo; `Origin` ajeno; que la ficha, la
campaña y el guion de otra cuenta no se vean ni se toquen, comparando el
documento antes y después; y que una edición del guion con una acción rota no
guarde las anteriores. Corre contra los dobles en memoria: el SQL de `mcp_audit_repository`
y la conexión con Zitadel se prueban con el stack real.
