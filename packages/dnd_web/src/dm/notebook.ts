// Las entradas del Registro: notas, combates cerrados y subidas de nivel,
// intercaladas por capítulo. Es presentación (agrupar, titular, buscar), no
// reglas: el mismo criterio que la versión anterior, para que el DM siga
// leyendo su registro como lo leía. Nombres de criaturas y de clases salen del
// catálogo, en el idioma activo.
import type { DmChapter, DmEncounterLog, DmLevelUp, DmNote, DmNotebook, DmScript } from '../api/client';
import { nameOf } from '../api/catalog';
import { fold } from '../codex/entries';
import type { Catalog } from '../engine';
import type { Texts } from '../i18n/texts';

export type EntryKind = 'note' | 'fight' | 'levelUp';

export interface Entry {
  key: string;
  kind: EntryKind;
  /** `note:<id>`, `fight:<id>` o `levelUp:<id>`: cómo la nombra
   *  `DmChapter.entryOrder`. */
  orderKey: string;
  /** El id de la fila, para mover un combate o una subida a un capítulo. */
  entryId: string;
  /** `null` sin capítulo, o de uno que el DM borró: un combate no se borra con
   *  su capítulo y no hay que perderlo. */
  chapterId: string | null;
  /** El hito del guion en que pasó, o `null`. */
  milestoneId: string | null;
  /** Milisegundos, o `null` si no trae fecha (van primero). */
  at: number | null;
  title: string;
  /** Una nota es Markdown; lo demás lo escribió la app y va en párrafos. */
  markdown: boolean;
  body: string;
  rounds?: number;
  /** Una subida de nivel que guardó la ficha de antes y después. */
  hasDetail?: boolean;
  /** La nota original, solo en las entradas `note`: editarla la reenvía entera. */
  note?: DmNote;
}

/** Un monstruo del catálogo se nombra por el catálogo (`logGroupName`): así el
 *  registro sigue al idioma de la interfaz. Un PNJ trae su nombre propio. */
function groupName(m: NonNullable<DmEncounterLog['monsters']>[number], catalog: Catalog): string {
  if (m.npc || m.name === '') return m.name;
  return (m.creatureId ? nameOf(catalog.creatures, m.creatureId) : null) ?? m.name;
}

function logNames(
  group: NonNullable<DmEncounterLog['monsters']>,
  joiner: string,
  catalog: Catalog,
  mark: Mark,
): string {
  return group
    .map((m) => {
      const name = groupName(m, catalog);
      if (m.npc) return mark(name);
      return (m.count ?? 1) <= 1 ? name : `${name} ×${m.count}`;
    })
    .join(joiner);
}

const side = (log: DmEncounterLog, s: 'enemy' | 'ally' | 'neutral') =>
  (log.monsters ?? []).filter((m) => (m.side ?? 'enemy') === s);

function fightTitle(log: DmEncounterLog, t: Texts, catalog: Catalog): string {
  const enemies = side(log, 'enemy');
  // El título nombra solo a los enemigos: «contra» un aliado no se pelea.
  return enemies.length === 0
    ? t.dmFightTitle
    : t.dmFightAgainst(enemies.map((m) => groupName(m, catalog)).join(', '));
}

function fightBody(log: DmEncounterLog, t: Texts, catalog: Catalog, mark: Mark): string {
  const who = (log.players ?? []).length === 0 ? t.dmLogTheTable : (log.players ?? []).map(mark).join(', ');
  const allies = side(log, 'ally');
  const neutrals = side(log, 'neutral');
  const extra = [
    ...(allies.length > 0 ? [t.dmLogAllies(logNames(allies, ', ', catalog, mark))] : []),
    ...(neutrals.length > 0 ? [t.dmLogNeutrals(logNames(neutrals, ', ', catalog, mark))] : []),
  ];
  const enemies = side(log, 'enemy');
  const place = log.scenarioName?.trim() || null;
  if (enemies.length === 0) {
    return [place ? `${t.dmLogNoEnemies(who)} ${t.dmLogAt(mark(place))}` : t.dmLogNoEnemies(who), ...extra].join('\n\n');
  }
  const total = enemies.reduce((n, m) => n + (m.count ?? 1), 0);
  const down = enemies.reduce((n, m) => n + (m.defeated ?? 0), 0);
  // El sujeto va siempre explícito: «cayeron todos» a secas, al lado de
  // «Sagan contra Goblin ×3», se leería como que cayó el grupo.
  const fell = down === 0 ? t.dmLogNoneFell : down === total ? t.dmLogAllFell : t.dmLogSomeFell(down, total);
  const against = logNames(enemies, ` ${t.wordAnd} `, catalog, mark);
  // El lugar va con el nombre que tenía al cerrar; si el escenario sigue en
  // la Biblioteca, `mark` lo vuelve mención y se abre en el panel.
  const lead = place ? t.dmLogAgainstAt(who, against, mark(place), fell) : t.dmLogAgainst(who, against, fell);
  return [lead, ...extra].join('\n\n');
}

const ms = (iso: string | undefined): number | null => {
  const n = iso ? Date.parse(iso) : NaN;
  return Number.isNaN(n) ? null : n;
};

/** Todas las entradas del registro, de la más vieja a la más nueva: se lee como
 *  un diario. `sort` es estable: las que no traen fecha van primero en el orden
 *  en que las devolvió el servidor. */
/** Le pone la `@` a un nombre de un registro de combate si es de alguien que
 *  sigue en la campaña: así el Registro lo enlaza a su
 *  ficha. El que se fue queda como texto, sin una `@` suelta que no lleva a
 *  ningún lado. Un monstruo del bestiario no es nadie a quien abrirle la ficha. */
export type Mark = (name: string) => string;

export function buildEntries(
  notebook: DmNotebook,
  chapters: readonly DmChapter[],
  t: Texts,
  catalog: Catalog,
  mark: Mark = (name) => name,
): Entry[] {
  const known = new Set(chapters.map((c) => c.id));
  const chapterOf = (id: string | null | undefined) => (id && known.has(id) ? id : null);
  const entries: Entry[] = [
    ...notebook.notes.map(
      (n): Entry => ({
        key: `note-${n.id}`,
        kind: 'note',
        orderKey: `note:${n.id}`,
        entryId: n.id,
        chapterId: chapterOf(n.chapterId),
        milestoneId: n.milestoneId ?? null,
        at: ms(n.updatedAt),
        title: n.title,
        markdown: true,
        body: n.body ?? '',
        note: n,
      }),
    ),
    ...notebook.encounterLogs.map(
      (l, i): Entry => ({
        key: `fight-${l.id ?? i}`,
        kind: 'fight',
        orderKey: `fight:${l.id ?? i}`,
        entryId: l.id ?? '',
        chapterId: chapterOf(l.chapterId),
        milestoneId: l.milestoneId ?? null,
        at: ms(l.endedAt),
        title: fightTitle(l, t, catalog),
        markdown: false,
        body: fightBody(l, t, catalog, mark),
        rounds: l.rounds ?? 1,
      }),
    ),
    ...notebook.levelUps.map(
      (u: DmLevelUp): Entry => ({
        key: `levelup-${u.id}`,
        kind: 'levelUp',
        orderKey: `levelUp:${u.id}`,
        entryId: u.id,
        chapterId: chapterOf(u.chapterId),
        milestoneId: u.milestoneId ?? null,
        at: ms(u.at),
        title: t.dmLevelUpTitle(u.characterName, u.level),
        markdown: false,
        // «Pícaro 3»; si la clase ya no está en el catálogo, queda el id.
        body: `${nameOf(catalog.classes, u.classId) ?? u.classId} ${u.classLevel}`,
        hasDetail: u.hasDetail === true,
      }),
    ),
  ];
  return entries.sort((a, b) => {
    if (a.at === null || b.at === null) return a.at === b.at ? 0 : a.at === null ? -1 : 1;
    return a.at - b.at;
  });
}

/** Cuántas entradas no cuelgan de ningún capítulo que exista. */
export function looseCount(notebook: DmNotebook, chapters: readonly DmChapter[]): number {
  const known = new Set(chapters.map((c) => c.id));
  return [...notebook.notes, ...notebook.encounterLogs, ...notebook.levelUps].filter((e) => !known.has(e.chapterId ?? '')).length;
}

export interface MilestoneGroup {
  /** `null` es «Antes del guion». */
  id: string | null;
  /** «3. La mesa del comedor», o `null` en «Antes del guion». */
  heading: string | null;
  entries: Entry[];
}

/** Las entradas agrupadas por hito, en el orden de lectura del guion
 *  ([labels], ver `milestoneLabels`). Primero lo que no tiene hito o tiene uno
 *  que ya no está en el guion; los hitos sin entradas no figuran. Adentro de
 *  cada grupo se respeta el orden en que llegan. */
export function groupByMilestone(entries: readonly Entry[], script: DmScript, labels: ReadonlyMap<string, string>): MilestoneGroup[] {
  const titles = new Map(script.steps.flatMap((s) => (s.type === 'fork' ? s.paths : [s])).map((m) => [m.id, m.title]));
  const before: MilestoneGroup = { id: null, heading: null, entries: entries.filter((e) => !labels.has(e.milestoneId ?? '')) };
  const milestones = [...labels].map(
    ([id, number]): MilestoneGroup => ({
      id,
      heading: `${number}. ${titles.get(id) ?? ''}`,
      entries: entries.filter((e) => e.milestoneId === id),
    }),
  );
  return [before, ...milestones].filter((g) => g.entries.length > 0);
}

/** Las entradas de un capítulo en el orden en que las acomodó el DM
 *  (`entryOrder`): primero las ordenadas, y después lo que no figura —lo
 *  nuevo, o todo si nunca se ordenó— en el orden de fecha que ya traen. Una
 *  clave de algo que ya no existe (una nota borrada) no ocupa lugar. */
export function inChapterOrder(entries: readonly Entry[], order: readonly string[] | undefined): Entry[] {
  if (!order || order.length === 0) return [...entries];
  const at = new Map(order.map((key, i) => [key, i]));
  const placed = entries.filter((e) => at.has(e.orderKey)).sort((a, b) => at.get(a.orderKey)! - at.get(b.orderKey)!);
  return [...placed, ...entries.filter((e) => !at.has(e.orderKey))];
}

/** Una nota coincide por título o texto; un combate o una subida, por su título
 *  (que nombra a los enemigos o al personaje). Sin tildes ni mayúsculas. */
export function matches(entry: Entry, query: string): boolean {
  const q = fold(query.trim());
  if (q === '') return true;
  return fold(entry.title).includes(q) || (entry.kind === 'note' && fold(entry.body).includes(q));
}

/** «hoy», «ayer», «hace 5 días» o la fecha. */
export function stamp(at: number | null, now: number, t: Texts): string {
  if (at === null) return '';
  const days = Math.floor((now - at) / 86_400_000);
  if (days <= 0) return t.dmToday;
  if (days === 1) return t.dmYesterday;
  if (days < 30) return t.dmDaysAgo(days);
  const d = new Date(at);
  return `${d.getDate()}/${d.getMonth() + 1}/${d.getFullYear()}`;
}
