/// Una migración de esquema con nombre estable. El nombre (no un número
/// suelto) es lo que queda registrado como aplicado, así que insertar una
/// migración en medio de la lista no desordena el historial de otra
/// instalación.
class Migration {
  final String id;
  final String sql;

  const Migration({required this.id, required this.sql});
}

/// Migraciones en el orden en que deben aplicarse. Cada entrada es
/// acumulativa e irreversible, igual que las de `Character.migrateJson`:
/// nunca se edita una ya publicada, solo se agregan nuevas al final.
const List<Migration> migrations = [
  Migration(
    id: '0001_init',
    sql: '''
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE characters (
  user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  document JSONB NOT NULL,
  name TEXT NOT NULL GENERATED ALWAYS AS (document ->> 'name') STORED,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, id)
);

CREATE INDEX characters_user_id_name_idx ON characters (user_id, name);

CREATE TABLE homebrew_content (
  user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  category TEXT NOT NULL,
  id TEXT NOT NULL,
  document JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, category, id)
);

CREATE TABLE account_settings (
  user_id UUID PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  document JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
''',
  ),
  Migration(
    id: '0002_accounts_oidc_and_sessions',
    sql: '''
ALTER TABLE accounts ADD COLUMN oidc_subject TEXT UNIQUE;

-- El token de sesión nunca se guarda en claro: si la base se filtra, no debe
-- entregar sesiones válidas. Se guarda su hash SHA-256 (columna `token_hash`);
-- la cookie del navegador lleva el token, no el hash.
CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX sessions_user_id_idx ON sessions (user_id);
''',
  ),
  Migration(
    id: '0003_sessions_expires_at_idx',
    sql: '''
-- `PostgresSessionStore.deleteExpired` barre por `expires_at` en cada login. Sin este
-- índice ese barrido es un recorrido completo de la tabla, que es justo el
-- caso que importa: la tabla se limpia por primera vez cuando ya venía
-- creciendo sin freno.
CREATE INDEX sessions_expires_at_idx ON sessions (expires_at);
''',
  ),
  Migration(
    id: '0004_sessions_profile',
    sql: '''
-- Caché de lo que el proveedor OIDC afirmó al abrir esta sesión: sirve para
-- mostrar en pantalla con qué cuenta se entró. El dueño del dato sigue siendo
-- el proveedor; acá vence junto con la sesión que lo produjo.
--
-- Todas nullable: las sesiones abiertas antes de este despliegue siguen siendo
-- válidas, simplemente no tienen perfil que mostrar.
--
-- `logout_url` ya trae el `id_token_hint`, así que cerrar sesión también cierra
-- la del proveedor. No es una credencial de acceso: no sirve para llamar a
-- ninguna API, solo para terminar esta misma sesión.
ALTER TABLE sessions
  ADD COLUMN display_name TEXT,
  ADD COLUMN email        TEXT,
  ADD COLUMN picture_url  TEXT,
  ADD COLUMN logout_url   TEXT;
''',
  ),
  Migration(
    id: '0005_characters_created_at',
    sql: '''
-- Cuándo entró el personaje a la cuenta, para poder ordenar el roster por
-- antigüedad. No sale del documento: ese lo manda el cliente y no puede fijar
-- su propia fecha de alta. `updated_at` no sirve para esto porque cambia con
-- cada edición.
--
-- Los personajes que ya existían quedan todos con la fecha de la migración: no
-- hay forma de reconstruir cuándo se crearon, y entre ellos el orden por fecha
-- será arbitrario hasta que se creen personajes nuevos.
ALTER TABLE characters
  ADD COLUMN created_at TIMESTAMPTZ NOT NULL DEFAULT now();
''',
  ),
  Migration(
    id: '0006_campaigns_and_character_sharing',
    sql: '''
-- Primera vez que una cuenta puede leer algo de otra. Hasta acá cada tabla era
-- de un solo dueño y toda consulta filtraba por `user_id`; lo que sigue abre
-- esa puerta, y la abre únicamente cuando el dueño del personaje la abrió
-- antes con un código generado por él.
CREATE TABLE campaigns (
  dm_user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  document JSONB NOT NULL,
  name TEXT NOT NULL GENERATED ALWAYS AS (document ->> 'name') STORED,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, id)
);

CREATE INDEX campaigns_dm_user_id_name_idx ON campaigns (dm_user_id, name);

-- El vínculo es una referencia viva, no una copia: guarda a qué personaje
-- apuntar, y la ficha se lee de su fila real en cada consulta. Nunca hay dos
-- versiones del mismo personaje que puedan desalinearse.
--
-- Tiene clave sustituta además de la combinación natural porque el vínculo se
-- corta desde los dos lados: con un id opaco, la URL con la que el jugador
-- deja de compartir no necesita nombrar al DM.
--
-- Las dos rutas de borrado en cascada son intencionales: si se va la cuenta
-- del DM se van sus campañas y con ellas estos vínculos; si el jugador borra
-- su personaje (o su cuenta), el vínculo se va solo y nunca queda una
-- referencia colgada apuntando a una ficha que ya no existe.
CREATE TABLE campaign_members (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  owner_user_id UUID NOT NULL,
  character_id TEXT NOT NULL,
  linked_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (dm_user_id, campaign_id, owner_user_id, character_id),
  FOREIGN KEY (dm_user_id, campaign_id)
    REFERENCES campaigns (dm_user_id, id) ON DELETE CASCADE,
  FOREIGN KEY (owner_user_id, character_id)
    REFERENCES characters (user_id, id) ON DELETE CASCADE
);

-- Para "¿en qué campañas está este personaje?", que es la pregunta que hace la
-- ficha del jugador. La combinación única de arriba arranca por `dm_user_id`,
-- así que no sirve para buscar por dueño.
CREATE INDEX campaign_members_owner_idx
  ON campaign_members (owner_user_id, character_id);

-- El código nunca se guarda en claro, por la misma razón que el token de
-- sesión (ver `0002`): un volcado de la base no debe entregar accesos válidos.
-- La fila se borra al canjearse, así que un código sirve una sola vez.
CREATE TABLE character_share_codes (
  code_hash TEXT PRIMARY KEY,
  owner_user_id UUID NOT NULL,
  character_id TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (owner_user_id, character_id)
    REFERENCES characters (user_id, id) ON DELETE CASCADE
);

-- El barrido de vencidos corre en el camino de escritura, igual que el de
-- `sessions`: sin este índice sería un recorrido completo de la tabla.
CREATE INDEX character_share_codes_expires_at_idx
  ON character_share_codes (expires_at);

-- Avisos pendientes de ver. Quien ejecuta una acción recibe respuesta en el
-- momento; esta tabla existe para la otra parte, que no estaba mirando cuando
-- pasó. Es genérica a propósito: los avisos de capítulo que vienen después
-- usan esta misma vía.
--
-- No guarda el texto sino qué pasó (`kind` más los datos en `payload`): el
-- mensaje en español lo redacta el cliente, así se puede corregir una
-- redacción sin migrar la base.
CREATE TABLE user_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  kind TEXT NOT NULL,
  payload JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  seen_at TIMESTAMPTZ
);

-- Índice parcial: la única consulta es "lo que esta cuenta todavía no vio", y
-- los avisos ya vistos no tienen por qué ocupar lugar en él.
CREATE INDEX user_events_pending_idx
  ON user_events (user_id, created_at) WHERE seen_at IS NULL;
''',
  ),
  Migration(
    id: '0007_encounters',
    sql: '''
-- Un combate activo por campaña, y la clave primaria lo garantiza: no hay
-- estado "¿cuál de los dos combates abiertos es el bueno?" que resolver
-- después. El documento entero se reemplaza en cada guardado (orden de
-- iniciativa, ronda, turno, PG de los monstruos) igual que una ficha: no hay
-- rutas finas de "avanzar turno" o "dañar monstruo" que puedan discrepar
-- entre sí.
CREATE TABLE encounters (
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  document JSONB NOT NULL,
  started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, campaign_id),
  FOREIGN KEY (dm_user_id, campaign_id)
    REFERENCES campaigns (dm_user_id, id) ON DELETE CASCADE
);

-- El log de un combate cerrado. Hoy se graba y no se muestra: cuando exista
-- el Cuaderno de campaña se reagrupa por capítulo, y lo jugado hasta entonces
-- no se pierde por no tener todavía dónde mostrarlo.
CREATE TABLE encounter_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  document JSONB NOT NULL,
  ended_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (dm_user_id, campaign_id)
    REFERENCES campaigns (dm_user_id, id) ON DELETE CASCADE
);

CREATE INDEX encounter_logs_campaign_idx
  ON encounter_logs (dm_user_id, campaign_id, ended_at DESC);
''',
  ),
  Migration(
    id: '0008_chapters',
    sql: '''
-- Los tramos en que se divide una campaña. Misma forma que `campaigns` y
-- `encounters`: documento JSONB, y la campaña como dueña vía clave foránea en
-- cascada.
--
-- Tabla propia y no una lista adentro del documento de la campaña: así
-- renombrar una campaña no reescribe todos sus capítulos, y el documento de
-- la campaña no crece sin techo con cada tramo que se juega.
CREATE TABLE chapters (
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  id TEXT NOT NULL,
  document JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, campaign_id, id),
  FOREIGN KEY (dm_user_id, campaign_id)
    REFERENCES campaigns (dm_user_id, id) ON DELETE CASCADE
);

-- Se listan siempre en orden de alta dentro de una campaña, que es el orden en
-- que el DM los planificó.
CREATE INDEX chapters_campaign_idx
  ON chapters (dm_user_id, campaign_id, created_at);
''',
  ),
  Migration(
    id: '0009_notes',
    sql: '''
-- Las notas del Cuaderno de campaña: la mitad que el DM escribe a mano. La
-- otra mitad —los combates cerrados— ya vive en `encounter_logs`, que hasta
-- ahora se grababa sin que nadie la leyera.
--
-- Misma forma que `chapters`, con una clave foránea de más: la nota cuelga de
-- un capítulo, no de la campaña suelta. Borrar el capítulo se lleva sus notas,
-- que es lo que corresponde — el cuaderno es una línea de tiempo **por
-- capítulo** y una nota huérfana no tendría dónde mostrarse.
--
-- Ningún jugador lee una nota: es material del DM, como la descripción de un
-- capítulo. Por eso la tabla no cruza cuentas y filtra por `dm_user_id` como
-- cualquier tabla de un solo dueño.
CREATE TABLE notes (
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  chapter_id TEXT NOT NULL,
  id TEXT NOT NULL,
  document JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, campaign_id, id),
  FOREIGN KEY (dm_user_id, campaign_id, chapter_id)
    REFERENCES chapters (dm_user_id, campaign_id, id) ON DELETE CASCADE
);

-- Se listan por capítulo y, dentro de él, de la más vieja a la más nueva: el
-- cuaderno se lee como un diario.
CREATE INDEX notes_chapter_idx
  ON notes (dm_user_id, campaign_id, chapter_id, created_at);

-- Un combate cerrado también cuelga de un capítulo, porque el cuaderno es una
-- línea de tiempo por capítulo. Lo resuelve el servidor al archivar, mirando
-- cuál estaba en marcha: el cliente del DM no tiene por qué saberlo.
--
-- Es nullable y **sin** clave foránea, a diferencia de `notes`, por dos
-- motivos distintos: los combates archivados antes de esta migración no tienen
-- capítulo que declarar, y borrar un capítulo no puede borrar el registro de
-- que ese combate se jugó. Una nota es un borrador y se va con su capítulo; un
-- combate pasó, y eso no se deshace.
ALTER TABLE encounter_logs ADD COLUMN chapter_id TEXT;
''',
  ),
  Migration(
    id: '0010_npcs',
    sql: '''
-- La ficha de un PNJ con ficha de personaje es una fila más de `characters`:
-- así el guardado, el compilador, la subida de nivel y los retratos funcionan
-- sin aprender nada nuevo. Lo que la separa de un personaje jugador es esta
-- columna, y **cada consulta de las rutas de jugador filtra por ella dentro
-- del `WHERE`**: listado, borrado, emisión de códigos y canje. Sin el filtro,
-- el villano del DM aparecería en «Mis personajes» o podría entrar a una mesa
-- como si fuera un jugador.
ALTER TABLE characters
  ADD COLUMN kind TEXT NOT NULL DEFAULT 'player'
  CHECK (kind IN ('player', 'npc'));

-- La biblioteca de PNJ del DM. Tabla de un solo dueño, como `notes`: ningún
-- jugador lee de acá, por ninguna ruta.
--
-- `character_id` apunta a la ficha de los PNJ que la tienen. En cascada: si la
-- ficha se va (solo puede irse borrando el PNJ, porque la ruta de personajes
-- no alcanza a las de tipo `npc`), el PNJ no queda apuntando a nada.
CREATE TABLE npcs (
  dm_user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  document JSONB NOT NULL,
  name TEXT NOT NULL GENERATED ALWAYS AS (document ->> 'name') STORED,
  character_id TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, id),
  FOREIGN KEY (dm_user_id, character_id)
    REFERENCES characters (user_id, id) ON DELETE CASCADE
);

CREATE INDEX npcs_dm_user_id_name_idx ON npcs (dm_user_id, name);

-- En qué campañas está cada PNJ y cómo está en cada una. El estado es del
-- vínculo y no del PNJ: el mismo puede estar muerto en una mesa y vivo en
-- otra. Es columna y no JSON porque es lo único que guarda y se cuenta.
--
-- Las dos claves foráneas comparten `dm_user_id`, así que un vínculo entre el
-- PNJ de una cuenta y la campaña de otra **no se puede escribir**, ni siquiera
-- con una consulta mal armada. Borrar la campaña se lleva sus vínculos, no sus
-- PNJ; borrar el PNJ se lleva los suyos.
CREATE TABLE campaign_npcs (
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  npc_id TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'alive'
    CHECK (status IN ('alive', 'dead', 'unknown')),
  linked_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, campaign_id, npc_id),
  FOREIGN KEY (dm_user_id, campaign_id)
    REFERENCES campaigns (dm_user_id, id) ON DELETE CASCADE,
  FOREIGN KEY (dm_user_id, npc_id)
    REFERENCES npcs (dm_user_id, id) ON DELETE CASCADE
);

-- Para «¿en qué campañas está este PNJ?», que es lo que pregunta la
-- biblioteca. La clave primaria arranca por campaña y no sirve para eso.
CREATE INDEX campaign_npcs_npc_idx ON campaign_npcs (dm_user_id, npc_id);
''',
  ),
  Migration(
    id: '0011_campaign_npcs_current_hp',
    sql: '''
-- Los PG con que un PNJ terminó su último combate **en esta campaña**. Van en
-- el vínculo y no en el PNJ por lo mismo que el estado: el compañero herido en
-- una mesa llega entero a otra. NULL es «entero» — así un PNJ que nunca
-- peleó, o al que le suben los PG máximos, no queda clavado en un número viejo.
ALTER TABLE campaign_npcs
  ADD COLUMN current_hp INTEGER CHECK (current_hp >= 0);
''',
  ),
  Migration(
    id: '0012_level_up_logs',
    sql: '''
-- Cuándo un personaje vinculado **efectivamente** subió de nivel: lo graba el
-- servidor al guardar la ficha del jugador, no el DM al cerrar un capítulo que
-- lo otorga — otorgar es un aviso, y el jugador puede tardar o no subir nunca.
-- Una fila por nivel ganado y por campaña del personaje.
--
-- Mismas foráneas que `encounter_logs`, y por el mismo motivo: borrar la
-- campaña se lleva el registro, pero borrar un capítulo no, porque la subida
-- ya pasó. Por eso `chapter_id` es nullable y sin clave foránea.
--
-- Columnas y no un documento: no hay nada que migrar en lo que pasó, y el
-- nombre se copia ahora para que renombrar al personaje después no reescriba
-- lo que dice el cuaderno.
--
-- El id es una secuencia y no un UUID porque también desempata el orden: dos
-- niveles ganados en un mismo guardado comparten `created_at`.
CREATE TABLE level_up_logs (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  chapter_id TEXT,
  character_name TEXT NOT NULL,
  level INTEGER NOT NULL,
  class_id TEXT NOT NULL,
  class_level INTEGER NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (dm_user_id, campaign_id)
    REFERENCES campaigns (dm_user_id, id) ON DELETE CASCADE
);

CREATE INDEX level_up_logs_campaign_idx
  ON level_up_logs (dm_user_id, campaign_id, created_at DESC);
''',
  ),
  Migration(
    id: '0013_api_tokens',
    sql: '''
-- Tokens personales para conectar Claude Code (u otro cliente MCP) a la
-- cuenta. Como las sesiones, se guarda solo el hash: un volcado de la base no
-- alcanza para usarlos. Vencen solos; revocar es borrar la fila.
CREATE TABLE api_tokens (
  id TEXT PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  token_hash TEXT NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_used_at TIMESTAMPTZ,
  expires_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX api_tokens_user_idx ON api_tokens (user_id, created_at DESC);
''',
  ),
  Migration(
    id: '0014_mcp_oauth',
    sql: '''
-- Los tokens personales de 0013 se reemplazaron por OAuth con Zitadel: el
-- MCP valida los access tokens del proveedor y no guarda ninguno propio.
DROP TABLE api_tokens;

-- Qué hizo el MCP, por cuenta. Sin argumentos ni resultados, a propósito:
-- ver `McpAuditRepository`. Se barre a los 90 días.
CREATE TABLE mcp_audit_log (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  tool TEXT NOT NULL,
  outcome TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX mcp_audit_log_created_idx ON mcp_audit_log (created_at);
''',
  ),
  Migration(
    id: '0015_item_grants',
    sql: '''
-- Objetos que un DM le reparte a un personaje al cerrar un capítulo y que el
-- jugador todavía no aceptó. Es una bandeja: el DM nunca escribe la ficha, el
-- jugador agrega el objeto a su mochila cuando lo acepta.
--
-- Cuelga del personaje y no de la campaña a propósito: si el DM borra la mesa,
-- el regalo sigue en pie. Se va solo con el personaje (o la cuenta).
-- `campaign_name` y `chapter_name` son texto de cuando se repartió, por lo
-- mismo: la fila no puede depender de una campaña que ya no existe.
CREATE TABLE item_grants (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id UUID NOT NULL,
  character_id TEXT NOT NULL,
  campaign_name TEXT NOT NULL,
  chapter_name TEXT NOT NULL,
  item JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (owner_user_id, character_id)
    REFERENCES characters (user_id, id) ON DELETE CASCADE
);

CREATE INDEX item_grants_owner_idx
  ON item_grants (owner_user_id, character_id, created_at);
''',
  ),
  Migration(
    id: '0016_scenarios',
    sql: '''
CREATE TABLE scenarios (
  dm_user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  id UUID NOT NULL DEFAULT gen_random_uuid(),
  name TEXT NOT NULL CHECK (length(btrim(name)) > 0),
  description TEXT NOT NULL DEFAULT '',
  character_keys TEXT[] NOT NULL DEFAULT '{}',
  image BYTEA,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (dm_user_id, id)
);
''',
  ),
  Migration(
    id: '0017_scripts',
    sql: '''
-- La biblioteca de guiones del DM: contenido reutilizable entre campañas,
-- como `npcs`. Ningún jugador lee de acá, por ninguna ruta.
CREATE TABLE scripts (
  dm_user_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  document JSONB NOT NULL,
  name TEXT NOT NULL GENERATED ALWAYS AS (document ->> 'name') STORED,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, id)
);

-- Qué guion usa un capítulo y hasta dónde llegó la mesa. Es del capítulo y
-- no del guion: el mismo guion va por otro hito en otra campaña. Columnas y
-- no un documento: son tres conjuntos de ids, sin nada que migrar.
-- Las dos foráneas comparten `dm_user_id`: un capítulo de una cuenta no
-- puede usar el guion de otra ni con una consulta mal armada. Borrar el
-- capítulo o el guion se lleva la fila.
CREATE TABLE chapter_scripts (
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  chapter_id TEXT NOT NULL,
  script_id TEXT NOT NULL,
  reached TEXT[] NOT NULL DEFAULT '{}',
  chosen JSONB NOT NULL DEFAULT '{}',
  shared TEXT[] NOT NULL DEFAULT '{}',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, campaign_id, chapter_id),
  FOREIGN KEY (dm_user_id, campaign_id, chapter_id)
    REFERENCES chapters (dm_user_id, campaign_id, id) ON DELETE CASCADE,
  FOREIGN KEY (dm_user_id, script_id)
    REFERENCES scripts (dm_user_id, id) ON DELETE CASCADE
);

-- Para «¿en cuántas campañas se usa este guion?».
CREATE INDEX chapter_scripts_script_idx ON chapter_scripts (dm_user_id, script_id);

-- El hito en marcha cuando se escribió cada entrada del Registro. Lo pone el
-- servidor al crear la fila, como `chapter_id` en los combates. Sin foránea:
-- un hito vive dentro de un documento, y una entrada no se pierde porque
-- alguien borre ese hito del guion.
ALTER TABLE notes ADD COLUMN milestone_id TEXT;
ALTER TABLE encounter_logs ADD COLUMN milestone_id TEXT;
ALTER TABLE level_up_logs ADD COLUMN milestone_id TEXT;
''',
  ),
  Migration(
    id: '0018_level_up_snapshots',
    sql: '''
-- La ficha antes y después de la subida (`levelUpSnapshot` del motor), para que
-- el DM pueda ver qué eligió el jugador. Se copian en el momento: la ficha
-- viva sigue cambiando y ya no diría qué pasó en esta subida.
--
-- NULL en las filas anteriores: lo que se eligió entonces no quedó anotado en
-- ningún lado, y la pantalla no las ofrece. Las dos van juntas o no van.
-- Dos niveles ganados en un mismo guardado llevan la misma pareja.
ALTER TABLE level_up_logs
  ADD COLUMN sheet_before JSONB,
  ADD COLUMN sheet_after JSONB,
  ADD CHECK ((sheet_before IS NULL) = (sheet_after IS NULL));
''',
  ),
  Migration(
    id: '0019_renown_grants',
    sql: '''
-- Renombre con una casa dragonmarcada que un DM le avisa a un personaje y que
-- su jugador todavía no anotó. Es una bandeja como `item_grants`: el DM nunca
-- escribe la ficha, el jugador suma (o resta) el número en su propia sesión.
--
-- Cuelga del personaje y no de la campaña a propósito: si el DM borra la mesa,
-- el aviso sigue en pie. Se va solo con el personaje (o la cuenta).
-- `campaign_name` y `house_name` son texto de cuando se avisó, por lo mismo.
-- El tope de 20 es el del motor (`adjustRenownEarned`).
CREATE TABLE renown_grants (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id UUID NOT NULL,
  character_id TEXT NOT NULL,
  campaign_name TEXT NOT NULL,
  house_id TEXT NOT NULL,
  house_name TEXT NOT NULL,
  amount INTEGER NOT NULL CHECK (amount <> 0 AND amount BETWEEN -20 AND 20),
  reason TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (owner_user_id, character_id)
    REFERENCES characters (user_id, id) ON DELETE CASCADE
);

CREATE INDEX renown_grants_owner_idx
  ON renown_grants (owner_user_id, character_id, created_at);
''',
  ),
  Migration(
    id: '0020_campaign_maps',
    sql: '''
-- El mapa de una campaña: uno como mucho, del DM, y se va con ella. El
-- documento es `CampaignMap` del motor; la imagen va en la fila, como la
-- portada de un escenario.
--
-- Hay dos versiones a propósito. `version` sube con cada guardado, y el DM
-- guarda varias veces por minuto mientras pinta niebla: si la URL de la imagen
-- dependiera de ella, cada trazo haría bajar de nuevo la imagen entera a todos
-- los jugadores. `image_version` sube solo cuando cambia la imagen, y es la que
-- va en `?v=`.
CREATE TABLE campaign_maps (
  dm_user_id UUID NOT NULL,
  campaign_id TEXT NOT NULL,
  document JSONB NOT NULL,
  image BYTEA NOT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  image_version INTEGER NOT NULL DEFAULT 1,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (dm_user_id, campaign_id),
  FOREIGN KEY (dm_user_id, campaign_id)
    REFERENCES campaigns (dm_user_id, id) ON DELETE CASCADE
);
''',
  ),
  Migration(
    id: '0021_campaign_maps_many',
    sql: '''
-- Una campaña pasa a tener varios mapas (uno por ciudad, por acto…), cada uno
-- con su nombre, y uno solo en la mesa. El id y el nombre son de la fila: el
-- documento `CampaignMap` sigue siendo el de un mapa.
ALTER TABLE campaign_maps
  ADD COLUMN id TEXT,
  ADD COLUMN name TEXT,
  ADD COLUMN created_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- Los mapas que ya existen: un id nuevo y, de nombre, el de su campaña.
UPDATE campaign_maps m
SET id = gen_random_uuid()::text, name = c.name
FROM campaigns c
WHERE c.dm_user_id = m.dm_user_id AND c.id = m.campaign_id;

ALTER TABLE campaign_maps
  ALTER COLUMN id SET NOT NULL,
  ALTER COLUMN name SET NOT NULL,
  DROP CONSTRAINT campaign_maps_pkey,
  ADD PRIMARY KEY (dm_user_id, id);

CREATE INDEX campaign_maps_campaign_idx
  ON campaign_maps (dm_user_id, campaign_id, created_at);

-- Uno solo visible por campaña, aunque un handler se equivoque.
CREATE UNIQUE INDEX campaign_maps_one_shared
  ON campaign_maps (dm_user_id, campaign_id)
  WHERE (document ->> 'shared')::boolean;
''',
  ),
];
