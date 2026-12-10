import { useEffect, useEffectEvent, useMemo, useRef, useState, type ReactNode } from 'react';
import {
  Axe,
  BookMarked,
  BookOpen,
  Box,
  ChevronLeft,
  ChevronRight,
  GitBranch,
  Lightbulb,
  MapIcon,
  Medal,
  Network,
  ScrollText,
  Search,
  Shield,
  ShieldHalf,
  Users,
  WandSparkles,
  Wrench,
  X,
  ArrowLeft,
  type LucideIcon,
} from 'lucide-react';
import { APP_VERSION } from '../api/client';
import { useSheetCatalog } from '../api/queries';
import { abilityModifier } from '../engine';
import { useLang, useTexts } from '../i18n/context';
import { codexHref, Link, navigate, navigateBack, rosterHref, SHEET_TABS, type CodexCategory } from '../router';
import { backClick } from '../ui/backClick';
import { signed } from '../sheet/format';
import { HigherLevelNote } from '../sheet/HigherLevelNote';
import { SheetFooter, TAB_ICONS, tabLabel } from '../sheet/SheetPanel';
import { Button } from '../ui/Button';
import { cx } from '../ui/cx';
import { Eyebrow, Pill, READ_BLOCK, READ_PROSE, SectionHeading, SectionRule } from '../ui/data';
import { Tooltip } from '../ui/primitives';
import { NavGroup, NavItem, Shell, SidebarBack } from '../ui/Shell';
import { AppBusyLabel, AppEmptyState, AppErrorView } from '../ui/status';
import { CATEGORY_GROUPS, codexEntries, fold, type CodexEntry } from './entries';
import { useListFitsViewport } from './listHeight';
import { prefersReducedMotion, softEnter } from '../ui/motion';

/** Ícono por categoría, en lucide. */
export const ICONS: Record<CodexCategory, LucideIcon> = {
  glossary: Lightbulb,
  guides: MapIcon,
  races: Users,
  lineages: Network,
  classes: Shield,
  subclasses: GitBranch,
  backgrounds: ScrollText,
  feats: Medal,
  spells: BookOpen,
  magicItems: WandSparkles,
  weapons: Axe,
  armor: ShieldHalf,
  gear: Box,
  dmToolbox: Wrench,
};

const ALL_CATEGORIES = CATEGORY_GROUPS.flatMap((g) => g.categories);

/** Cuántas coincidencias por categoría muestra la búsqueda general antes de
 *  ofrecer «Ver las N»: con una letra, «a» encuentra casi todo el catálogo. */
const SEARCH_PREVIEW = 5;

/** Las puntuaciones de la tabla del glosario: el patrón se ve de un vistazo. */
const TABLE_SCORES = [8, 10, 12, 14, 16, 18, 20];

/**
 * El Códice: todo el contenido del juego para leer, sin crear un personaje ni
 * editar nada. Es de **solo lectura** a propósito: agregar algo a una ficha
 * tiene su lugar y editar contenido es Homebrew. Las criaturas no están: el
 * Códice lo abre cualquier jugador y los perfiles de los
 * monstruos son del DM (el Bestiario del Modo DM).
 *
 * Portada, categoría y entrada son URLs (`/codice/conjuros/fireball`); la
 * búsqueda general vive en el panel y no cambia la URL.
 */
export function CodexPage({ category, entryId }: { category: CodexCategory | null; entryId: string | null }) {
  const t = useTexts();
  const lang = useLang();
  const catalog = useSheetCatalog(lang);
  const [query, setQuery] = useState('');

  // Las entradas de cada categoría, armadas una vez por catálogo e idioma; el
  // detalle de cada una se arma recién al abrirla.
  const entries = useMemo(() => {
    if (!catalog.data) return null;
    return new Map(ALL_CATEGORIES.map((c) => [c, codexEntries(c, catalog.data!, t, lang)] as const));
  }, [catalog.data, t, lang]);

  const needle = fold(query.trim());
  const matches = useMemo(() => {
    if (!entries || !needle) return null;
    return new Map(ALL_CATEGORIES.map((c) => [c, entries.get(c)!.filter((e) => fold(e.name).includes(needle))] as const));
  }, [entries, needle]);

  // Elegir una categoría o una entrada cancela la búsqueda general: pedir
  // una categoría y seguir viendo resultados mezclados sería
  // contestar otra cosa.
  useEffect(() => setQuery(''), [category, entryId]);

  const failed = catalog.queries.filter((q) => q.isError);
  let body;
  if (failed.length > 0) {
    body = <AppErrorView as="h1" title={t.codexLoadError} message={t.errorBody} onRetry={() => failed.forEach((q) => q.refetch())} />;
  } else if (!entries) {
    body = <AppBusyLabel label={t.codexLoading} />;
  } else if (matches) {
    body = <SearchResults query={query.trim()} matches={matches} onClear={() => setQuery('')} />;
  } else if (category === null) {
    body = <Home entries={entries} />;
  } else {
    body = <CategoryView key={category} category={category} entries={entries.get(category)!} entryId={entryId} />;
  }

  return (
    <Shell
      panel={
        <>
          {/* Vuelve a Personajes con el mismo fundido con que se entró. */}
          <SidebarBack href={rosterHref()} onClick={(e) => backClick(e, () => navigateBack(rosterHref()))} />
          <div role="search" className="relative">
            <label htmlFor="codex-search" className="sr-only">
              {t.codexSearchAll}
            </label>
            <Search size={16} aria-hidden="true" className="pointer-events-none absolute top-2.5 left-3 text-text-muted" />
            <input
              id="codex-search"
              type="search"
              autoComplete="off"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t.packSearchHint}
              className="h-9 w-full rounded-[var(--radius-pill)] border border-hairline bg-plaque pr-8 pl-9 text-[13px] text-on-surface placeholder:text-text-muted"
            />
            {query !== '' && (
              <Tooltip content={t.rosterClearSearch}>
                <button
                  type="button"
                  aria-label={t.rosterClearSearch}
                  onClick={() => setQuery('')}
                  className="absolute inset-y-0 right-1 flex w-7 items-center justify-center text-text-muted hover:text-on-surface"
                >
                  <X size={14} aria-hidden="true" />
                </button>
              </Tooltip>
            )}
          </div>
          <NavGroup label={t.codexNavLabel}>
            <li>
              <NavItem href={codexHref()} icon={BookMarked} label={t.codexHome} active={!matches && category === null} internal />
            </li>
            {CATEGORY_GROUPS.map(({ group, categories }) => (
              <li key={group}>
                <Eyebrow className="px-3 pt-3.5 pb-1">{t.codexGroups[group]}</Eyebrow>
                <ul className="flex flex-col gap-0.5">
                  {categories.map((c) => {
                    // Buscando, el panel cuenta coincidencias: dice dónde hay
                    // algo sin tener que bajar por los resultados.
                    const count = matches ? matches.get(c)!.length : entries?.get(c)?.length;
                    return (
                      <li key={c}>
                        <NavItem
                          href={codexHref(c)}
                          icon={ICONS[c]}
                          label={t.codexCategories[c]}
                          active={!matches && category === c}
                          count={count}
                          muted={matches !== null && count === 0}
                          internal
                        />
                      </li>
                    );
                  })}
                </ul>
              </li>
            ))}
          </NavGroup>
        </>
      }
      footer={<SheetFooter version={APP_VERSION} />}
    >
      {body}
    </Shell>
  );
}

function Home({ entries }: { entries: Map<CodexCategory, CodexEntry[]> }) {
  const t = useTexts();
  return (
    <div className="flex flex-col gap-6">
      <header>
        <h1 data-page-title tabIndex={-1} className="font-display text-[30px] leading-tight text-on-surface outline-none">{t.codexTitle}</h1>
        <p className="mt-1.5 text-on-surface-variant">{t.codexIntro}</p>
      </header>
      {CATEGORY_GROUPS.map(({ group, categories }) => (
        <section key={group} aria-labelledby={`codex-group-${group}`} className="flex flex-col gap-2.5">
          <div className="flex items-center gap-2.5">
            <h2 id={`codex-group-${group}`} className="eyebrow">
              {t.codexGroups[group]}
            </h2>
            <span aria-hidden="true" className="h-px flex-1 bg-hairline" />
          </div>
          <ul className="grid gap-3 [grid-template-columns:repeat(auto-fill,minmax(min(260px,100%),1fr))]">
            {categories.map((c) => {
              const Icon = ICONS[c];
              const list = entries.get(c)!;
              return (
                <li key={c}>
                  <Link
                    href={codexHref(c)}
                    className="card block px-4 py-[15px] transition duration-[120ms] ease-out hover:border-gold motion-safe:active:translate-y-px"
                    data-category={c}
                  >
                    <span className="flex items-center gap-2.5">
                      <Icon size={20} aria-hidden="true" className="shrink-0 text-gold" />
                      <span className="font-display flex-1 text-[17px] text-on-surface">{t.codexCategories[c]}</span>
                      <span className="num text-[18px] text-on-surface-variant">
                        <span aria-hidden="true">{list.length}</span>
                        <span className="sr-only">{t.codexEntries(list.length)}</span>
                      </span>
                    </span>
                    {/* Una muestra y no un resumen: dice de qué se trata sin
                        prometer que estén todos. */}
                    <span aria-hidden="true" className="mt-2 block truncate text-[13px] text-text-muted">
                      {list
                        .slice(0, 3)
                        .map((e) => e.name)
                        .join(' · ')}
                    </span>
                  </Link>
                </li>
              );
            })}
          </ul>
        </section>
      ))}
    </div>
  );
}

/** Adónde lleva una entrada de la lista: el Códice, o el Homebrew del Modo DM
 *  (que monta esta misma vista con sus URL). */
type HrefOf = (category: CodexCategory, entryId?: string) => string;

/**
 * Una categoría: buscador, facetas, lista y entrada abierta. La exporta el
 * Homebrew del Modo DM, que la monta con lo propio de la cuenta, su cabecera
 * ([header], que reemplaza al `h1` del Códice) y sus URL ([hrefOf]): una ficha
 * del Códice y una del Homebrew no pueden quedar distintas.
 */
export function CategoryView({
  category,
  entries,
  entryId,
  hrefOf = codexHref,
  header,
  detailActions,
}: {
  category: CodexCategory;
  entries: CodexEntry[];
  entryId: string | null;
  hrefOf?: HrefOf;
  header?: ReactNode;
  /** Acciones de la entrada abierta, arriba a la derecha de su ficha. Solo el
   *  Homebrew las pasa (borrar, y con 7d2–7d4 editar y duplicar): el Códice no
   *  tiene qué hacer con una entrada, y su ficha queda igual. */
  detailActions?: (entry: CodexEntry) => ReactNode;
}) {
  const t = useTexts();
  // «Ver las N» de la búsqueda general llega con `?q=`: la lista arranca
  // filtrada por lo mismo.
  const [query, setQuery] = useState(() => new URLSearchParams(window.location.search).get('q') ?? '');
  const [facet, setFacet] = useState<string | null>(null);
  const label = t.codexCategories[category];
  // El glosario y las guías se leen en orden: la lista va numerada (el
  // glosario, además, agrupado), sin filtros, y el detalle dice dónde estás y
  // lleva al anterior y al siguiente.
  const reading = category === 'glossary' || category === 'guides';

  // Los valores del filtro salen de lo cargado, así una rareza o categoría de
  // homebrew nueva también aparece; van en el orden del motor.
  const facets = useMemo(() => {
    const ranks = new Map<string, number>();
    for (const e of entries) if (e.facet !== null && !ranks.has(e.facet)) ranks.set(e.facet, e.facetRank);
    return [...ranks.entries()].sort((a, b) => a[1] - b[1] || a[0].localeCompare(b[0])).map(([f]) => f);
  }, [entries]);

  const needle = fold(query.trim());
  const visible = entries.filter((e) => (facet === null || e.facet === facet) && (!needle || fold(e.name).includes(needle)));
  const open = entryId ? entries.find((e) => e.id === entryId) ?? null : null;

  // La entrada abierta queda a la vista en la lista: llegando por un enlace a
  // Bola de Fuego, estaría tres niveles más abajo.
  const listRef = useRef<HTMLElement>(null);
  useListFitsViewport(listRef);
  const lastOpen = useRef<string | null>(null);
  // Solo cuando cambia qué entrada está abierta. `open` en sí es el objeto de
  // la lista: rearmar el efecto con él robaría el foco al recargar el catálogo.
  const placeOpen = useEffectEvent(() => {
    const reduce = prefersReducedMotion();
    listRef.current
      ?.querySelector('[aria-current="true"]')
      ?.scrollIntoView({ block: 'nearest', behavior: reduce ? 'auto' : 'smooth' });
    // Debajo de 760 px se ve la lista o la entrada: lo que tenía el foco
    // (el enlace de la lista, o «Volver») se oculta y el foco caería al
    // documento. Al abrir va al título; al volver, a la entrada que estaba
    // abierta. En escritorio no se oculta nada y el foco se queda donde está.
    const active = document.activeElement as HTMLElement | null;
    const lost = !active || active === document.body || active.getClientRects().length === 0;
    if (lost) {
      const target = open
        ? document.getElementById('codex-entry-title')
        : lastOpen.current
          ? listRef.current?.querySelector<HTMLElement>(`[data-entry="${CSS.escape(lastOpen.current)}"]`)
          : null;
      target?.focus();
    }
    lastOpen.current = open?.id ?? null;
  });
  useEffect(() => {
    placeOpen();
  }, [open?.id]);

  return (
    <div className="flex flex-col gap-4">
      {header ?? (
        <header className="flex flex-wrap items-baseline gap-x-3.5 gap-y-1">
          <h1 data-page-title tabIndex={-1} className="font-display text-[30px] leading-tight text-on-surface outline-none">{label}</h1>
          <span className="text-text-muted tabular-nums">
            {category === 'glossary'
              ? t.codexTerms(entries.length)
              : category === 'guides'
                ? t.codexGuidesIntro
                : t.codexEntries(entries.length)}
          </span>
        </header>
      )}

      {/* Cuatro guías no piden buscador. */}
      {category !== 'guides' && (
        <div className="flex flex-wrap items-center gap-x-3.5 gap-y-2.5">
          <div role="search" className="relative min-w-[min(220px,100%)] flex-[1_1_220px] max-w-[320px]">
            <label htmlFor="codex-category-search" className="sr-only">
              {t.codexSearchIn(label)}
            </label>
            <input
              id="codex-category-search"
              type="search"
              autoComplete="off"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t.codexSearchIn(label)}
              className="h-9 w-full rounded-[var(--radius-pill)] border border-hairline bg-plaque px-4 text-[13px] text-on-surface placeholder:text-text-muted"
            />
          </div>
          {!reading && facets.length > 1 && (
            <div role="group" aria-label={t.codexFilterLabel} className="flex flex-wrap gap-1.5">
              {[null, ...facets].map((f) => (
                <button
                  key={f ?? '*'}
                  type="button"
                  aria-pressed={facet === f}
                  onClick={() => setFacet(f)}
                  className={cx(
                    'pick rounded-[var(--radius-pill)] border px-3 py-[5px] text-[12.5px] tabular-nums',
                    facet === f
                      ? 'border-gold bg-gold-soft font-semibold text-gold'
                      : 'border-hairline text-on-surface-variant hover:text-on-surface',
                  )}
                >
                  {f ?? t.codexAll}
                </button>
              ))}
            </div>
          )}
        </div>
      )}

      <div className="codex-split" data-open={open !== null}>
        <div>
          <section ref={listRef} aria-label={label} className="codex-list card p-1.5" data-field="codex-list">
            {visible.length === 0 ? (
              <div className="p-2">
                <AppEmptyState
                  kind="no-match"
                  message={t.codexNothingMatches}
                  actions={
                    <Button
                      tone="secondary"
                      onClick={() => {
                        setQuery('');
                        setFacet(null);
                      }}
                    >
                      {t.codexClearFilters}
                    </Button>
                  }
                />
              </div>
            ) : (
              <EntryList category={category} entries={visible} all={reading ? entries : null} openId={open?.id ?? null} hrefOf={hrefOf} />
            )}
            {/* El glosario y las herramientas del DM traen texto del SRD 5.2.1: la
                licencia CC BY exige esta declaración. */}
            {(category === 'glossary' || category === 'dmToolbox') && (
              <p className="mt-3 px-2.5 pb-2 text-[12px] leading-[1.5] text-text-muted">{t.glossaryAttribution}</p>
            )}
          </section>

          <div className="codex-detail min-w-0">
            {open ? (
              <>
                {/* Sin `back`: hojear no apila historial, y la pantalla
                    anterior ya no es la lista sino la que abrió el catálogo. */}
                <Link
                  href={hrefOf(category)}
                  className="codex-back mb-3 inline-flex items-center gap-1.5 text-[13px] text-on-surface-variant hover:text-gold"
                >
                  <ArrowLeft size={16} aria-hidden="true" className="text-gold" />
                  {t.luBack}
                </Link>
                <EntryDetail entry={open} reading={reading ? { category, entries } : null} actions={detailActions?.(open)} />
              </>
            ) : (
              <p className="card p-6 text-on-surface-variant">{t.codexPickEntry}</p>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

/**
 * Las entradas de la lista. Con [all] (el glosario) van bajo el nombre de su
 * grupo y con su número de lectura, que es el de la lista completa: filtrando,
 * «Estados» sigue siendo el 18.
 */
function EntryList({
  category,
  entries,
  all,
  openId,
  hrefOf,
}: {
  category: CodexCategory;
  entries: CodexEntry[];
  all: CodexEntry[] | null;
  openId: string | null;
  hrefOf: HrefOf;
}) {
  const item = (e: CodexEntry) => {
    const on = e.id === openId;
    const n = all ? all.indexOf(e) + 1 : null;
    return (
      <li key={e.id}>
        <Link
          href={hrefOf(category, e.id)}
          aria-current={on ? 'true' : undefined}
          className={cx(
            'block rounded-[var(--radius-nav)] px-3 py-2 transition-colors duration-[120ms] ease-out',
            n !== null && 'flex items-baseline gap-2.5',
            on ? 'bg-gold-soft text-gold' : 'text-on-surface hover:bg-plaque',
          )}
          data-entry={e.id}
        >
          {n !== null && (
            <span
              aria-hidden="true"
              className={cx('w-[26px] shrink-0 text-right text-[12px] tabular-nums', !on && 'text-text-muted')}
            >
              {n}
            </span>
          )}
          <span className="min-w-0">
            <span className={cx('block text-[14px]', on && 'font-semibold')}>{e.name}</span>
            {n === null && e.subtitle && (
              <span className="mt-0.5 block truncate text-[12px] text-text-muted">{e.subtitle}</span>
            )}
          </span>
        </Link>
      </li>
    );
  };
  const groups = [...new Set(entries.map((e) => e.subtitle))];
  // Sin grupos con nombre (las guías), una lista sola.
  if (!all || groups.every((g) => g === '')) return <ul>{entries.map(item)}</ul>;
  return (
    <div>
      {groups.map((g) => (
        <section key={g} aria-label={g}>
          <div className="flex items-center gap-2 px-2.5 pt-3.5 pb-1">
            <span className="font-display text-[15px] text-gold">{g}</span>
            <span aria-hidden="true" className="h-px flex-1 bg-hairline" />
          </div>
          <ul>{entries.filter((e) => e.subtitle === g).map(item)}</ul>
        </section>
      ))}
    </div>
  );
}

/** La entrada abierta: la «página» del manual. */
export function EntryDetail({
  entry,
  reading,
  actions,
}: {
  entry: CodexEntry;
  actions?: ReactNode;
  /** El glosario: la categoría y su lista completa, para la pista de lectura
   *  y el anterior y el siguiente. */
  reading: { category: CodexCategory; entries: CodexEntry[] } | null;
}) {
  const t = useTexts();
  const detail = useMemo(() => entry.detail(), [entry]);
  const source = (t.sources as Record<string, string>)[entry.source];
  // Cada entrada nueva entra suave, como un paso de asistente. Se anima el
  // mismo elemento en vez de remontarlo con `key`: así el foco sigue en
  // «Siguiente» mientras se lee de corrido.
  const articleRef = useRef<HTMLElement>(null);
  useEffect(() => {
    // Lado a lado la ficha scrollea sola y es el mismo elemento: la entrada
    // nueva arrancaría a la altura donde quedó la anterior.
    articleRef.current?.scrollTo({ top: 0 });
    softEnter(articleRef.current);
  }, [entry.id]);
  return (
    <article ref={articleRef} aria-labelledby="codex-entry-title" className="card px-5 py-6 sm:px-8 sm:py-7" data-field="codex-detail">
      {reading &&
        (reading.category === 'guides' ? (
          <Pill highlighted={false}>
            {t.codexGuideOf(reading.entries.indexOf(entry) + 1, reading.entries.length)}
          </Pill>
        ) : (
          <ReadingTrack entry={entry} entries={reading.entries} />
        ))}
      <div className="flex items-start gap-3">
        <div className="min-w-0 flex-1">
          {source && (
            <Pill highlighted={entry.source === 'srd_2024'}>
              <span aria-hidden="true">{source}</span>
              <span className="sr-only">{t.sourceLabel(source)}</span>
            </Pill>
          )}
          {/* `tabIndex`: en teléfono el foco viene acá al abrir la entrada. */}
          <h2
            id="codex-entry-title"
            tabIndex={-1}
            className="font-display mt-3.5 text-[34px] leading-[1.1] text-balance break-words text-on-surface outline-none"
          >
            {entry.name}
          </h2>
          {!reading && entry.subtitle && <p className="mt-1.5 text-[15px] text-on-surface-variant italic">{entry.subtitle}</p>}
        </div>
        {actions && <div className="flex shrink-0 gap-2">{actions}</div>}
      </div>
      <SectionRule className="my-[22px]" />

      {/* Todos los bloques comparten un ancho (`READ_BLOCK`) y la prosa, un
          largo de línea (`READ_PROSE`): en pantalla ancha las placas ya no se
          estiran más allá del texto. Las placas de una fila, a la misma altura. */}
      {detail.facts
        .filter((g) => g.length > 0)
        .map((group, i) => (
          <dl key={i} className={cx('mb-2.5 grid gap-2.5 [grid-template-columns:repeat(auto-fill,minmax(min(120px,100%),1fr))]', READ_BLOCK)}>
            {group.map((f) => (
              <div key={f.label} className="plaque px-3.5 py-[11px]">
                <dt className="plaque-label">{f.label}</dt>
                <dd className="mt-1.5 text-[15px] text-on-surface">{f.value}</dd>
              </div>
            ))}
          </dl>
        ))}

      {detail.prose && (
        <p className={cx('mt-5 text-[16px] leading-[1.65] whitespace-pre-line text-on-surface', READ_PROSE)}>{detail.prose}</p>
      )}

      {detail.note && (
        <HigherLevelNote
          label={detail.note.label}
          text={detail.note.text}
          className={cx('mt-3 text-[16px] leading-[1.65] text-on-surface', READ_PROSE)}
        />
      )}

      {detail.sections.map((s) => (
        <section key={s.title} className={cx('mt-6', READ_BLOCK)}>
          <SectionHeading>{s.title}</SectionHeading>
          <ul className="divide-y divide-hairline">
            {s.traits.map((tr, i) => (
              <li key={`${tr.name}-${i}`} className="py-2.5">
                {tr.name && <p className="font-medium text-on-surface">{tr.name}</p>}
                {tr.description && (
                  <p className={cx('mt-1 text-[14px] leading-[1.55] whitespace-pre-line text-on-surface-variant', READ_PROSE)}>{tr.description}</p>
                )}
              </li>
            ))}
          </ul>
        </section>
      ))}

      {detail.toolbox && <ToolboxBody toolbox={detail.toolbox} />}
      {detail.glossary && <GlossaryBody glossary={detail.glossary} />}
      {detail.guide && <GuideBody guide={detail.guide} />}

      {detail.related && (
        <div className="mt-6 flex flex-wrap items-center gap-2">
          <span className="mr-0.5 text-[13px] text-text-muted">{detail.related.title}</span>
          <ul className="contents">
            {detail.related.names.map((n) => (
              <Pill as="li" key={n} highlighted={false}>
                {n}
              </Pill>
            ))}
          </ul>
        </div>
      )}

      {reading && <ReadingSteps category={reading.category} entry={entry} entries={reading.entries} />}
    </article>
  );
}

/**
 * El grupo del término y dónde está en la lectura: un tramo por grupo y una
 * muesca por término, lo leído atenuado y el actual en oro.
 */
function ReadingTrack({ entry, entries }: { entry: CodexEntry; entries: CodexEntry[] }) {
  const t = useTexts();
  const at = entries.indexOf(entry);
  const groups = [...new Set(entries.map((e) => e.subtitle))];
  return (
    <div className="flex flex-wrap items-center gap-2.5">
      <Pill highlighted={false}>{entry.subtitle}</Pill>
      <span role="img" aria-label={t.codexTermOf(at + 1, entries.length)} className="flex items-center gap-1.5">
        {groups.map((g) => (
          <span key={g} className="flex gap-0.5">
            {entries
              .filter((e) => e.subtitle === g)
              .map((e) => {
                const i = entries.indexOf(e);
                return (
                  <span
                    key={e.id}
                    className={cx(
                      'size-1.5 rounded-full',
                      i === at ? 'bg-gold' : i < at ? 'bg-on-surface-variant' : 'bg-hairline',
                    )}
                  />
                );
              })}
          </span>
        ))}
      </span>
    </div>
  );
}

/** El texto de un término del glosario, con el ejemplo hundido en una placa:
 *  es lo que se busca con la vista al volver a la entrada. */
function GlossaryBody({ glossary }: { glossary: NonNullable<ReturnType<CodexEntry['detail']>['glossary']> }) {
  const t = useTexts();
  return (
    <div className={cx('flex flex-col gap-4', READ_BLOCK)}>
      {glossary.paragraphs.map((p, i) => (
        <p key={i} className={cx('text-[16px] leading-[1.65] text-on-surface', READ_PROSE)}>
          {p}
        </p>
      ))}
      {glossary.example && (
        <div className="plaque px-[18px] py-3.5">
          <p className="text-[12px] text-gold">{t.codexExample}</p>
          <p className="mt-1.5 text-[15px] leading-[1.6] text-on-surface tabular-nums">{glossary.example}</p>
        </div>
      )}
      {glossary.extra === 'modifiers' && (
        <div className="overflow-x-auto">
          <table className="plaque border-separate border-spacing-0 overflow-hidden tabular-nums">
            <tbody>
              <tr>
                <th scope="row" className="plaque-label border-r border-hairline px-3.5 py-2.5 text-left font-normal">
                  {t.codexScore}
                </th>
                {TABLE_SCORES.map((s) => (
                  <td key={s} className="border-r border-hairline px-3 py-2.5 text-center font-bold last:border-r-0">
                    {s}
                  </td>
                ))}
              </tr>
              <tr>
                <th
                  scope="row"
                  className="plaque-label border-t border-r border-hairline px-3.5 py-2.5 text-left font-normal"
                >
                  {t.codexModifier}
                </th>
                {TABLE_SCORES.map((s) => (
                  <td
                    key={s}
                    className="border-t border-r border-hairline px-3 py-2.5 text-center font-bold text-gold last:border-r-0"
                  >
                    {signed(abilityModifier(s))}
                  </td>
                ))}
              </tr>
            </tbody>
          </table>
        </div>
      )}
      {glossary.extra === 'conditions' && (
        <dl className="grid items-start gap-2.5 [grid-template-columns:repeat(auto-fill,minmax(min(260px,100%),1fr))]">
          {Object.values(t.conditionRules)
            .sort((a, b) => a.label.localeCompare(b.label))
            .map((c) => (
              <div key={c.label} className="plaque px-3.5 py-3">
                <dt className="text-[14px] font-semibold text-on-surface">{c.label}</dt>
                <dd className="mt-1 text-[13.5px] leading-normal text-on-surface-variant">{c.rule}</dd>
              </div>
            ))}
        </dl>
      )}
    </div>
  );
}

type ToolboxBlock =
  | { kind: 'facts'; facts: [string, string][] }
  | { kind: 'table'; caption: string | null; head: string[]; rows: string[][] }
  | { kind: 'list'; items: string[] }
  | { kind: 'para'; label: string | null; text: string };

// «Activador: …» al principio de una trampa; «Fiebre. …» como rótulo de
// párrafo. Un rótulo de más de cuatro palabras es una oración («Slippery ice
// is Difficult Terrain.»), no un rótulo.
const FACT = /^([A-ZÁÉÍÓÚÑ][^.:,;·]{0,20}): (.+)$/;
const LABEL = /^([A-ZÁÉÍÓÚÑ][^.:,;·]{0,38})\. (.+)$/;

/**
 * Parte el texto del SRD en bloques. El catálogo lo guarda como líneas
 * planas —así se corrige a mano y se traduce por huella—, y estas son sus
 * únicas formas: datos de cabecera, tablas con columnas separadas por « · »
 * (la primera fila es el encabezado y la línea corta de antes, su título),
 * viñetas y párrafos con rótulo.
 */
function toolboxBlocks(text: string, withFacts: boolean): ToolboxBlock[] {
  const out: ToolboxBlock[] = [];
  const lines = text.split('\n').filter((l) => l.trim() !== '');
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]!;
    const last = out.at(-1);
    if (line.includes(' · ')) {
      const columns = line.split(' · ').length;
      const rows: string[][] = [];
      while (i + 1 < lines.length && lines[i + 1]!.split(' · ').length === columns) rows.push(lines[++i]!.split(' · '));
      let caption: string | null = null;
      if (last?.kind === 'para' && !last.label && last.text.length < 60 && !/[.:]$/.test(last.text)) {
        out.pop();
        caption = last.text;
      }
      out.push({ kind: 'table', caption, head: line.split(' · '), rows });
      continue;
    }
    if (line.startsWith('• ')) {
      if (last?.kind === 'list') last.items.push(line.slice(2));
      else out.push({ kind: 'list', items: [line.slice(2)] });
      continue;
    }
    const fact = withFacts && out.every((b) => b.kind === 'facts') ? FACT.exec(line) : null;
    if (fact) {
      if (last?.kind === 'facts') last.facts.push([fact[1]!, fact[2]!]);
      else out.push({ kind: 'facts', facts: [[fact[1]!, fact[2]!]] });
      continue;
    }
    const label = LABEL.exec(line);
    out.push(
      label && label[1]!.split(' ').length <= 4
        ? { kind: 'para', label: label[1]!, text: label[2]! }
        : { kind: 'para', label: null, text: line },
    );
  }
  return out;
}

/**
 * Las herramientas del DM. A diferencia del resto del Códice, el texto va a
 * todo el ancho de la tarjeta: son reglas de consulta con tablas y rótulos,
 * no prosa de lectura corrida, y la medida de lectura las dejaba en la mitad.
 */
function ToolboxBody({ toolbox }: { toolbox: NonNullable<ReturnType<CodexEntry['detail']>['toolbox']> }) {
  return (
    <div className="flex flex-col gap-6">
      <ToolboxBlocks blocks={toolboxBlocks(toolbox.text, true)} />
      {toolbox.sections.map((s) => (
        <section key={s.title}>
          <SectionHeading>{s.title}</SectionHeading>
          <div className="mt-2">
            <ToolboxBlocks blocks={toolboxBlocks(s.text, false)} />
          </div>
        </section>
      ))}
    </div>
  );
}

function ToolboxBlocks({ blocks }: { blocks: ToolboxBlock[] }) {
  return (
    <div className="flex flex-col gap-3 text-[16px] leading-[1.65] text-pretty text-on-surface">
      {blocks.map((b, i) => {
        switch (b.kind) {
          case 'facts':
            return (
              <dl key={i} className="grid gap-2.5 [grid-template-columns:repeat(auto-fill,minmax(min(260px,100%),1fr))]">
                {b.facts.map(([label, value]) => (
                  <div key={label} className="plaque px-3.5 py-[11px]">
                    <dt className="plaque-label">{label}</dt>
                    <dd className="mt-1.5 text-[15px] leading-normal">{value}</dd>
                  </div>
                ))}
              </dl>
            );
          case 'table':
            return (
              <div key={i} className="overflow-x-auto">
                <table className="plaque w-full border-separate border-spacing-0 overflow-hidden text-[15px] leading-normal tabular-nums">
                  {b.caption && <caption className="mb-2 text-left text-[14px] font-semibold">{b.caption}</caption>}
                  <thead>
                    <tr>
                      {b.head.map((h) => (
                        <th key={h} scope="col" className="plaque-label px-3.5 py-2.5 text-left font-normal">
                          {h}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {b.rows.map((row, r) => (
                      <tr key={r}>
                        {row.map((cell, c) => (
                          <td key={c} className="border-t border-hairline px-3.5 py-2.5 align-top">
                            {cell}
                          </td>
                        ))}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            );
          case 'list':
            return (
              <ul key={i} className="list-disc pl-5 marker:text-gold">
                {b.items.map((it) => (
                  <li key={it} className="mb-1 last:mb-0">
                    {it}
                  </li>
                ))}
              </ul>
            );
          case 'para':
            return (
              <p key={i}>
                {b.label && <strong className="font-semibold">{b.label}. </strong>}
                {b.text}
              </p>
            );
        }
      })}
    </div>
  );
}

/**
 * Una guía. El primer combate es una secuencia de verdad: pasos numerados y
 * unidos por una línea, que se siguen con el dedo en la mesa. La ficha va
 * pestaña por pestaña con el ícono que lleva en la ficha, para reconocerla.
 */
function GuideBody({ guide }: { guide: NonNullable<ReturnType<CodexEntry['detail']>['guide']> }) {
  const t = useTexts();
  return (
    <div className={cx('flex flex-col gap-4', READ_BLOCK)}>
      {guide.paragraphs.map((p, i) => (
        <p key={i} className={cx('text-[16px] leading-[1.7] text-on-surface', READ_PROSE)}>
          {p}
        </p>
      ))}
      {guide.steps && (
        <ol>
          {guide.steps.map((s, i) => (
            <li key={s.title} className="grid grid-cols-[32px_minmax(0,1fr)] gap-x-3.5">
              <div className="flex flex-col items-center">
                <span className="flex size-[30px] shrink-0 items-center justify-center rounded-full border border-gold bg-gold-soft text-[14px] font-bold text-gold tabular-nums">
                  {i + 1}
                </span>
                {i < guide.steps!.length - 1 && <span aria-hidden="true" className="my-1 w-px flex-1 bg-hairline" />}
              </div>
              <div className="pt-1 pb-5">
                <p className="text-[16px] font-semibold text-on-surface">{s.title}</p>
                <p className={cx('mt-1 text-[15px] leading-[1.65] text-on-surface', READ_PROSE)}>{s.text}</p>
              </div>
            </li>
          ))}
        </ol>
      )}
      {guide.tabs && (
        <dl className="flex flex-col gap-2.5">
          {SHEET_TABS.map((tab) => {
            const Icon = TAB_ICONS[tab];
            return (
              <div key={tab} className="plaque grid grid-cols-[auto_minmax(0,1fr)] gap-x-3 gap-y-1 px-4 py-3">
                <Icon size={18} aria-hidden="true" className="mt-0.5 text-gold" />
                <dt className="text-[15px] font-semibold text-on-surface">{tabLabel(t, tab)}</dt>
                <dd className="col-start-2 text-[15px] leading-[1.6] text-on-surface-variant">{guide.tabs![tab]}</dd>
              </div>
            );
          })}
        </dl>
      )}
      {guide.tip && (
        <div className="plaque px-[18px] py-3.5">
          <p className="text-[12px] text-gold">{t.codexTip}</p>
          <p className="mt-1.5 text-[15px] leading-[1.6] text-on-surface">{guide.tip}</p>
        </div>
      )}
    </div>
  );
}

/** Anterior y siguiente: cada término se apoya en los de antes. */
function ReadingSteps({
  category,
  entry,
  entries,
}: {
  category: CodexCategory;
  entry: CodexEntry;
  entries: CodexEntry[];
}) {
  const t = useTexts();
  const at = entries.indexOf(entry);
  const prev = entries[at - 1];
  const next = entries[at + 1];
  const step =
    'block rounded-[var(--radius-card)] border border-hairline px-3.5 py-2.5 text-on-surface transition duration-[120ms] ease-out hover:border-gold motion-safe:active:translate-y-px';
  return (
    <nav
      aria-label={t.codexKeepReading}
      className="mt-7 grid gap-2.5 border-t border-hairline pt-[18px] sm:grid-cols-2"
    >
      {prev ? (
        <Link href={codexHref(category, prev.id)} className={step} data-step="previous">
          <span className="flex items-center gap-1.5 text-[12px] text-text-muted">
            <ChevronLeft size={14} aria-hidden="true" />
            {t.codexPrevious}
          </span>
          <span className="mt-0.5 block text-[14px]">{prev.name}</span>
        </Link>
      ) : (
        <span className="max-sm:hidden" />
      )}
      {next && (
        <Link href={codexHref(category, next.id)} className={cx(step, 'text-right')} data-step="next">
          <span className="flex items-center justify-end gap-1.5 text-[12px] text-text-muted">
            {t.codexNext}
            <ChevronRight size={14} aria-hidden="true" />
          </span>
          <span className="mt-0.5 block text-[14px]">{next.name}</span>
        </Link>
      )}
    </nav>
  );
}

function SearchResults({
  query,
  matches,
  onClear,
}: {
  query: string;
  matches: Map<CodexCategory, CodexEntry[]>;
  onClear: () => void;
}) {
  const t = useTexts();
  // Agrupados por categoría: el mismo nombre puede ser un conjuro y un objeto,
  // y son cosas distintas.
  const groups = ALL_CATEGORIES.map((c) => ({ c, list: matches.get(c)! })).filter((g) => g.list.length > 0);
  const total = groups.reduce((n, g) => n + g.list.length, 0);
  if (total === 0) {
    return (
      <AppEmptyState
        kind="no-match"
        message={t.codexNoMatch(query)}
        actions={
          <Button tone="secondary" icon={X} onClick={onClear}>
            {t.rosterClearSearch}
          </Button>
        }
      />
    );
  }
  return (
    <div className="flex flex-col gap-4">
      <header className="flex flex-wrap items-baseline gap-x-3.5 gap-y-1">
        <h1 data-page-title tabIndex={-1} className="font-display text-[30px] leading-tight text-on-surface outline-none">{t.codexResultsTitle(query)}</h1>
        <span role="status" className="text-text-muted tabular-nums">
          {t.codexResultsCount(total, groups.length)}
        </span>
      </header>
      {groups.map(({ c, list }) => {
        const Icon = ICONS[c];
        return (
          <section key={c} aria-labelledby={`codex-results-${c}`} className="card px-4 pt-3.5 pb-2.5" data-results={c}>
            <h2 id={`codex-results-${c}`} className="mb-1.5 flex items-center gap-2">
              <Icon size={18} aria-hidden="true" className="text-gold" />
              <span className="font-display flex-1 text-[16px] text-on-surface">{t.codexCategories[c]}</span>
              <span className="text-[12px] text-text-muted tabular-nums">{list.length}</span>
            </h2>
            <ul>
              {list.slice(0, SEARCH_PREVIEW).map((e) => (
                <li key={e.id} className="border-t border-hairline">
                  <Link href={codexHref(c, e.id)} className="flex flex-wrap items-baseline gap-x-2.5 px-1 py-2 transition-colors duration-[120ms] ease-out hover:text-gold">
                    <span className="text-[14px] text-on-surface">{e.name}</span>
                    {e.subtitle && <span className="text-[12px] text-text-muted">{e.subtitle}</span>}
                  </Link>
                </li>
              ))}
            </ul>
            {list.length > SEARCH_PREVIEW && (
              <button
                type="button"
                onClick={() => navigate(`${codexHref(c)}?q=${encodeURIComponent(query)}`)}
                className="block w-full border-t border-hairline px-1 pt-2 pb-1 text-left text-[13px] text-gold hover:underline"
              >
                {t.codexSeeAll(list.length, t.codexCategories[c])}
              </button>
            )}
          </section>
        );
      })}
    </div>
  );
}
