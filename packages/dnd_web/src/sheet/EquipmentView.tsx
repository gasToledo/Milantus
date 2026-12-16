import { useState, useSyncExternalStore, type KeyboardEvent, type ReactNode } from 'react';
import * as Dialog from '@radix-ui/react-dialog';
import {
  Axe,
  Backpack,
  CircleHelp,
  Crosshair,
  Gem,
  Hammer,
  Minus,
  Package,
  PawPrint,
  Plus,
  Shield,
  Shirt,
  Sword,
  Target,
  TriangleAlert,
  WandSparkles,
  Wrench,
  X,
  type LucideIcon,
} from 'lucide-react';
import { catalogLabel, formatCost, type Attack, type InventoryLine, type MoveTarget } from '../engine';
import { useLang, useTexts } from '../i18n/context';
import type { Texts } from '../i18n/texts';
import { cx } from '../ui/cx';
import { ThinBar } from '../ui/data';
import { frameOf, ownPortrait, splitFrame, thumbnailUrl } from '../ui/portrait';
import { signed } from './format';
import { coinLabels } from './ItemCatalog';
import { Charges, groupOf, ItemMenu, loadText, MiniTag, type Ask, type Group } from './InventoryTab';
import type { SheetModel } from './model';

type Json = Record<string, unknown>;

/** Una casilla elegida: la línea y, si es un arma partida en dos manos, cuál. */
interface Pick {
  entry: string;
  off: boolean;
}

interface Tile extends Pick {
  line: InventoryLine;
  attack?: Attack;
  /** Un arma ligera con la secundaria marcada son dos casillas. */
  split: boolean;
}

/** Ícono por familia y, en las armas, una tabla chica por arma base. */
const FAMILY_ICONS: Record<Group, LucideIcon> = {
  weapon: Sword,
  armor: Shirt,
  ammunition: Target,
  focus: WandSparkles,
  magic: Gem,
  tool: Wrench,
  container: Backpack,
  pack: Backpack,
  mount: PawPrint,
  gear: Package,
  missing: CircleHelp,
};
const WEAPON_ICONS: Record<string, LucideIcon> = {
  warhammer: Hammer,
  'light-hammer': Hammer,
  maul: Hammer,
  handaxe: Axe,
  battleaxe: Axe,
  greataxe: Axe,
};

const WIDE = '(min-width: 900px)';
const subscribeWide = (onChange: () => void) => {
  const query = window.matchMedia(WIDE);
  query.addEventListener('change', onChange);
  return () => query.removeEventListener('change', onChange);
};

/** Lo que el catálogo sabe de una línea: para el tipo, el ícono y las filas. */
function lookup({ character, catalog }: SheetModel, line: InventoryLine) {
  const inventory = (character as unknown as { inventory?: { entryId: string; baseItemId?: string | null }[] }).inventory;
  const base = inventory?.find((e) => e.entryId === line.entryId)?.baseItemId ?? line.itemId;
  const find = (list: unknown, id: string) => (list as Json[]).find((x) => x.id === id);
  return {
    base,
    weapon: line.kind === 'weapon' ? find(catalog.weapons, base) : undefined,
    armor: line.kind === 'armor' ? find(catalog.armor, base) : undefined,
    item: find(catalog.items, line.itemId),
  };
}

function iconOf(model: SheetModel, line: InventoryLine): LucideIcon {
  const { base, weapon, armor } = lookup(model, line);
  if (armor?.category === 'shield') return Shield;
  if (line.kind === 'weapon') {
    const ranged = ((weapon?.properties as string[] | undefined) ?? []).includes('ranged');
    return WEAPON_ICONS[base] ?? (ranged ? Crosshair : Sword);
  }
  return FAMILY_ICONS[groupOf(line)];
}

function typeOf(model: SheetModel, line: InventoryLine, t: Texts): string {
  const { weapon, armor, item } = lookup(model, line);
  const rarity = typeof item?.rarity === 'string' ? item.rarity : '';
  if (rarity) return `${t.gearMagicType} · ${catalogLabel('rarity', rarity).toLowerCase()}`;
  if (weapon) return t.gearWeaponType[weapon.category === 'martial' ? 'martial' : 'simple'];
  if (armor) return t.gearArmorType[armor.category as keyof Texts['gearArmorType']] ?? t.invSlot.armor;
  if (line.kind === null) return t.itemGroups.missing;
  const category = typeof item?.category === 'string' ? catalogLabel('itemCategory', item.category) : t.itemGroups.gear;
  return line.bundleSize > 1 ? `${category} · ${t.gearBundleOf(line.bundleSize)}` : category;
}

function figureOf(line: InventoryLine, attack: Attack | undefined): string | undefined {
  if (attack) return signed(attack.attackBonus);
  if (line.maxCharges === null) return undefined;
  const left = line.charges ?? line.maxCharges;
  return line.maxCharges > 0 ? `${left} / ${line.maxCharges}` : String(left);
}

/**
 * La vista «Equipo» del inventario: lo que está en uso dibujado alrededor del
 * retrato, la mochila en grilla y el detalle de lo elegido (panel fijo a la
 * derecha; en pantalla angosta, hoja inferior). La mochila se mira por lugar
 * (`EquipoB.dc.html` del lienzo): «Sueltos» o un contenedor, con pills; el
 * buscador con texto mira todo. No calcula ninguna cifra:
 * ataque y daño son de `sheet.attacks`, la CA de `sheet.armorClass`. La bolsa,
 * los filtros y los diálogos los pone `InventoryTab`, que comparte con la lista.
 */
export function EquipmentView({
  model,
  lines,
  pack,
  rest,
  controls,
  actions,
  emptyPack,
  bag,
  format,
  canTransmute,
  onTransmute,
  onAsk,
  searching,
  onMove,
  heldCount,
}: {
  model: SheetModel;
  lines: InventoryLine[];
  /** Lo de la mochila que pasa el buscador y el filtro. */
  pack: InventoryLine[];
  /** Todo lo de la mochila, filtrado o no. */
  rest: InventoryLine[];
  /** Buscador y Todos/Mágicos. */
  controls: ReactNode;
  /** Agregar objeto, planos y cupos. */
  actions: ReactNode;
  /** El estado vacío que corresponda, o `null` si hay casillas. */
  emptyPack: ReactNode;
  bag: ReactNode;
  format: (n: number) => string;
  canTransmute: (line: InventoryLine) => boolean;
  onTransmute: (line: InventoryLine) => void;
  onAsk: (kind: Ask['kind'], line: InventoryLine) => void;
  /** El buscador tiene texto: se ve todo lo que coincide, esté donde esté. */
  searching: boolean;
  onMove: (line: InventoryLine, target: MoveTarget | null) => void;
  /** Cuántas líneas guarda un contenedor (0 si no es). */
  heldCount: (line: InventoryLine) => number;
}) {
  const t = useTexts();
  const { sheet, write } = model;
  // El lugar elegido (un contenedor) o `null`, «Sueltos». No se guarda: si el
  // contenedor deja de existir (se borró o se vendió), vuelve a «Sueltos».
  const [place, setPlace] = useState<string | null>(null);
  const containers = lines.filter((l) => l.isContainer);
  const current = containers.find((c) => c.entryId === place) ?? null;
  const wide = useSyncExternalStore(subscribeWide, () => window.matchMedia(WIDE).matches);
  const [picked, setPicked] = useState<Pick | null>(null);

  const isShield = (l: InventoryLine) => lookup(model, l).armor?.category === 'shield';
  const plain = (line: InventoryLine): Tile => ({ entry: line.entryId, off: false, line, split: false });

  // Una casilla por (línea, mano): sin secundaria marcada, un arma ×2 es una.
  const hands = lines
    .filter((l) => l.equipped && l.kind === 'weapon')
    .flatMap((line): Tile[] => {
      const rows = sheet.attacks.filter((a) => a.sourceEntryId === line.entryId);
      const main = rows.find((a) => !a.offHand);
      const off = rows.find((a) => a.offHand);
      if (!main && !off) return [plain(line)];
      const split = !!main && !!off;
      return [
        ...(main ? [{ entry: line.entryId, off: false, line, attack: main, split }] : []),
        ...(off ? [{ entry: line.entryId, off: true, line, attack: off, split }] : []),
      ];
    })
    // La secundaria va al final, en el lugar de la casilla punteada.
    .sort((a, b) => Number(a.off) - Number(b.off));
  const armor = lines.filter((l) => l.equipped && l.kind === 'armor' && !isShield(l)).map(plain);
  const shields = lines.filter((l) => l.equipped && l.kind === 'armor' && isShield(l)).map(plain);
  const worn = (l: InventoryLine) => l.equipped && (l.kind === 'weapon' || l.kind === 'armor');
  const attuned = lines.filter((l) => l.attuned && !worn(l)).map(plain);
  const used = lines.filter((l) => l.equipped && !l.attuned && !worn(l)).map(plain);
  // Con texto en el buscador, todo lo que coincide; si no, lo del lugar
  // elegido («Sueltos» trae también los contenedores, como casillas).
  const packTiles = (searching ? pack : pack.filter((l) => l.containerEntryId === (current?.entryId ?? null))).map(plain);
  const nameOf = (id: string | null) => lines.find((l) => l.entryId === id)?.name;
  const placeKey = searching ? 'search' : (current?.entryId ?? 'loose');

  const all = [...hands, ...armor, ...shields, ...attuned, ...used, ...rest.map(plain)];
  // Si la mano elegida dejó de existir, la otra casilla de la misma línea.
  const chosen = picked && (all.find((x) => x.entry === picked.entry && x.off === picked.off) ?? all.find((x) => x.entry === picked.entry));
  // El panel de escritorio nunca está vacío; en el teléfono solo se abre al tocar.
  const selected = chosen ?? (wide ? all[0] : undefined);
  // Se anota lo que se muestra: equipar o agregar algo no hace saltar el panel.
  if (wide && selected && (picked?.entry !== selected.entry || picked.off !== selected.off)) {
    setPicked({ entry: selected.entry, off: selected.off });
  }

  const tile = (x: Tile) => {
    const Icon = iconOf(model, x.line);
    const figure = figureOf(x.line, x.attack);
    const on = selected?.entry === x.entry && selected.off === x.off;
    // Partida en dos manos, ninguna de las dos repite la cantidad.
    const quantity = !x.split && x.line.quantity > 1 ? `×${x.line.quantity}` : null;
    return (
      <button
        key={`${x.entry}:${x.off}`}
        type="button"
        aria-pressed={on}
        aria-label={[x.line.name, x.off ? t.gearOffTag : null, quantity, figure].filter(Boolean).join(', ')}
        onClick={() => setPicked({ entry: x.entry, off: x.off })}
        className={cx(
          'pick relative flex min-h-[104px] w-full min-w-0 flex-col items-center gap-1.5 rounded-[var(--radius-card)] border px-1.5 pt-3 pb-2 text-on-surface',
          on ? 'border-gold bg-gold-soft' : 'border-hairline bg-plaque',
        )}
        data-entry={x.entry}
      >
        {quantity && <span className="num absolute top-1.5 right-2 text-[11px] text-on-surface-variant">{quantity}</span>}
        <Icon size={26} strokeWidth={1.75} aria-hidden="true" />
        <span className="line-clamp-2 text-center text-[12px] leading-[1.25] break-words">{x.line.name}</span>
        {/* Al buscar en toda la mochila, dónde está lo que se encontró. */}
        {searching && x.line.containerEntryId && (
          <span className="line-clamp-1 text-center text-[11px] text-text-muted">{t.gearIn(nameOf(x.line.containerEntryId) ?? '')}</span>
        )}
        {x.off && <span className="text-[10px] tracking-[1px] text-text-muted uppercase">{t.gearOffTag}</span>}
        {figure && <span className="num gold-ink mt-auto text-[13px]">{figure}</span>}
      </button>
    );
  };
  const empty = (label: string) => (
    <span className="flex min-h-[104px] items-center justify-center rounded-[var(--radius-card)] border border-dashed border-hairline p-2 text-center text-[12px] text-text-muted">
      {label}
    </span>
  );

  const detail = selected && (
    <ItemDetail
      key={`${selected.entry}:${selected.off}`}
      model={model}
      tile={selected}
      sheetMode={!wide}
      format={format}
      menu={
        write && (
          <ItemMenu
            line={selected.line}
            t={t}
            write={write}
            onAsk={(kind) => onAsk(kind, selected.line)}
            canTransmute={canTransmute(selected.line)}
            onTransmute={() => onTransmute(selected.line)}
            onMove={(target) => onMove(selected.line, target)}
            heldCount={heldCount(selected.line)}
            openPack
          />
        )
      }
    />
  );

  const card = 'card @container flex min-w-0 flex-col gap-3.5 p-4 shell:px-5 shell:py-[18px]';
  // Con lugar, las casillas miden siempre lo mismo y arrancan a la izquierda:
  // con columnas proporcionales, un grupo solo quedaba pegado a la derecha y
  // las casillas se estiraban hasta llenar la pantalla.
  const wornGrid = 'grid grid-cols-3 gap-2 @min-[620px]:flex @min-[620px]:flex-wrap @min-[620px]:[&>*]:w-[148px]';

  return (
    <>
      {bag}
      <div className="grid items-start gap-4 shell:grid-cols-[minmax(0,1fr)_300px]">
        <div className="flex min-w-0 flex-col gap-4">
          <section aria-labelledby="h-gear" className={card} data-card="gear">
            <h2 id="h-gear" className="flex items-center gap-2">
              <Shield size={18} aria-hidden="true" className="shrink-0 text-gold" />
              <span className="font-display text-[16px] text-on-surface">{t.gearHeading}</span>
            </h2>
            <div className="grid grid-cols-[minmax(0,1fr)_112px_minmax(0,1fr)] items-center gap-2 @min-[620px]:grid-cols-[104px_168px_104px_minmax(0,1fr)] @min-[620px]:gap-4">
              <div className="flex min-w-0 flex-col gap-2.5">{armor.length ? armor.map(tile) : empty(t.invSlot.armor)}</div>
              <Portrait model={model} />
              <div className="flex min-w-0 flex-col gap-2.5">{shields.length ? shields.map(tile) : empty(t.invSlot.shield)}</div>
              <div className="col-span-full flex min-w-0 flex-col gap-2 self-start border-t border-hairline pt-3.5 @min-[620px]:col-span-1 @min-[620px]:border-t-0 @min-[620px]:border-l @min-[620px]:pt-0 @min-[620px]:pl-4">
                <p className="eyebrow">{t.gearHands}</p>
                <div className="grid grid-cols-3 gap-2 @min-[620px]:grid-cols-[repeat(auto-fill,minmax(104px,1fr))]">
                  {hands.map(tile)}
                  {hands.length === 0 && empty(t.gearNoWeapons)}
                  {!hands.some((x) => x.off) && empty(t.invOffHand)}
                </div>
              </div>
            </div>
            {(attuned.length > 0 || used.length > 0) && (
              <div className="flex flex-col gap-3.5 border-t border-hairline pt-3.5 @min-[620px]:flex-row @min-[620px]:flex-wrap @min-[620px]:gap-x-6">
                {attuned.length > 0 && (
                  <div className="flex min-w-0 flex-col gap-2">
                    <p className="eyebrow">{t.attunedNote}</p>
                    <div className={wornGrid}>{attuned.map(tile)}</div>
                  </div>
                )}
                {used.length > 0 && (
                  <div className="flex min-w-0 flex-col gap-2">
                    <p className="eyebrow">{t.invInUse}</p>
                    <div className={wornGrid}>{used.map(tile)}</div>
                  </div>
                )}
              </div>
            )}
          </section>

          <section aria-labelledby="h-pack" className={card} data-card="pack">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 id="h-pack" className="flex min-w-0 items-center gap-2">
                <Backpack size={18} aria-hidden="true" className="shrink-0 text-gold" />
                <span className="font-display text-[16px] text-on-surface">{t.packHeading}</span>
                <span className="text-[12px] text-text-muted tabular-nums">{t.itemsCount(rest.length)}</span>
              </h2>
              <div className="flex flex-wrap items-center gap-2 [&>*]:min-h-10">{actions}</div>
            </div>
            {controls}
            {containers.length > 0 && (
              <Places
                containers={containers}
                looseCount={rest.filter((l) => l.containerEntryId === null).length}
                current={current}
                onPick={setPlace}
                format={format}
              />
            )}
            {current && !searching && (
              <PlaceSummary key={current.entryId} line={current} count={lines.filter((l) => l.containerEntryId === current.entryId).length} format={format} />
            )}
            {/* Cambiar de pill o buscar remonta la grilla con `key`, así entra
                con `.step-in` como un paso nuevo en vez de cambiar de golpe. */}
            {emptyPack ??
              (packTiles.length === 0 ? (
                <p key={placeKey} className="step-in text-[13px] text-text-muted">{t.gearPlaceEmpty}</p>
              ) : (
              <div key={placeKey} className="step-in grid grid-cols-3 gap-2 @min-[620px]:grid-cols-[repeat(auto-fill,minmax(104px,1fr))]" data-field="pack">
                {packTiles.map(tile)}
              </div>
            ))}
          </section>
        </div>
        {wide && detail && (
          <aside aria-label={t.gearDetail} className="card sticky top-4 flex max-h-[calc(100vh-32px)] min-w-0 flex-col gap-4 overflow-y-auto px-5 py-[18px]">
            {detail}
          </aside>
        )}
      </div>
      {!wide && (
        <Dialog.Root open={!!detail} onOpenChange={(open) => !open && setPicked(null)}>
          <Dialog.Portal>
            <Dialog.Overlay className="pop-overlay fixed inset-0 z-40 bg-scrim" />
            <Dialog.Content
              aria-describedby={undefined}
              className="card step-in fixed inset-x-0 bottom-0 z-40 flex max-h-[85vh] flex-col gap-4 overflow-y-auto rounded-b-none border-x-0 border-b-0 px-4 pt-4 pb-6"
              style={{ borderTopLeftRadius: 'var(--radius-pill)', borderTopRightRadius: 'var(--radius-pill)' }}
            >
              <Dialog.Close
                aria-label={t.close}
                className="absolute top-2.5 right-2.5 inline-flex h-11 w-11 items-center justify-center rounded-[var(--radius-nav)] text-on-surface-variant hover:bg-plaque hover:text-gold"
              >
                <X size={18} aria-hidden="true" />
              </Dialog.Close>
              {detail}
            </Dialog.Content>
          </Dialog.Portal>
        </Dialog.Root>
      )}
    </>
  );
}

/** Lo que lleva un contenedor en corto: «50 / 30 lb», «20 / 20 flechas».
 *  `null` sin capacidad. */
function loadShort(line: InventoryLine, format: (n: number) => string, t: Texts, lang: string): string | null {
  const load = line.load;
  if (!load || load.max === null) return null;
  return `${format(load.used)} / ${loadText(load, line.fits ?? [], format, t, lang).max}`;
}

/**
 * Las pills de lugar: «Sueltos N» y una por contenedor con su carga (en
 * carmesí si se pasa). Son pestañas: flechas para recorrerlas y una sola en el
 * orden de tabulación. En angosto se deslizan de costado en una línea.
 */
function Places({
  containers,
  looseCount,
  current,
  onPick,
  format,
}: {
  containers: InventoryLine[];
  looseCount: number;
  current: InventoryLine | null;
  onPick: (id: string | null) => void;
  format: (n: number) => string;
}) {
  const t = useTexts();
  const lang = useLang();
  const ids = [null, ...containers.map((c) => c.entryId)];
  const keys = (e: KeyboardEvent<HTMLDivElement>) => {
    const step = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!step) return;
    e.preventDefault();
    const at = ids.indexOf(current?.entryId ?? null);
    const next = ids[(at + step + ids.length) % ids.length] ?? null;
    onPick(next);
    e.currentTarget.querySelector<HTMLElement>(`[data-place="${next ?? ''}"]`)?.focus();
  };
  const pill = (id: string | null, label: string, extra: ReactNode) => {
    const on = (current?.entryId ?? null) === id;
    return (
      <button
        key={id ?? ''}
        type="button"
        role="tab"
        aria-selected={on}
        tabIndex={on ? 0 : -1}
        onClick={() => onPick(id)}
        data-place={id ?? ''}
        className={cx(
          'pick flex h-8 flex-none items-center gap-2 rounded-[var(--radius-pill)] border px-3.5 text-[12.5px] whitespace-nowrap @max-[620px]:h-9',
          on ? 'border-gold bg-gold-soft text-gold' : 'border-hairline text-on-surface-variant',
        )}
      >
        {label}
        {extra}
      </button>
    );
  };
  return (
    <div
      role="tablist"
      aria-label={t.gearPlaces}
      onKeyDown={keys}
      className="scroll-fade flex flex-wrap gap-2 @max-[620px]:-mx-4 @max-[620px]:flex-nowrap @max-[620px]:overflow-x-auto @max-[620px]:px-4"
    >
      {pill(null, t.invLoose, <span className="text-text-muted tabular-nums">{looseCount}</span>)}
      {containers.map((c) => {
        const load = loadShort(c, format, t, lang);
        return pill(
          c.entryId,
          c.name,
          load && <span className={cx('tabular-nums', c.load?.over ? 'font-bold text-crimson' : 'text-text-muted')}>{load}</span>,
        );
      })}
    </div>
  );
}

/** Arriba del contenido de un contenedor: cuántas líneas, de qué paquete vino
 *  y la barra de capacidad, con «Pasado» si se pasa. En angosto, la barra en
 *  su propia línea a todo el ancho. */
function PlaceSummary({ line, count, format }: { line: InventoryLine; count: number; format: (n: number) => string }) {
  const t = useTexts();
  const lang = useLang();
  const load = line.load;
  const over = load?.over ?? false;
  const text = load && load.max !== null ? loadText(load, line.fits ?? [], format, t, lang) : null;
  return (
    <div className="step-in mx-0.5 flex flex-wrap items-center gap-x-2.5 gap-y-1.5">
      <span className="text-[12px] text-text-muted @max-[620px]:basis-full">
        {[String(count), line.fromPack ? t.invFromPack(line.fromPack) : null].filter(Boolean).join(' · ')}
      </span>
      {text && load && (
        <span className="ml-auto flex items-center gap-2.5 @max-[620px]:ml-0 @max-[620px]:basis-full">
          <span className="w-[72px] @max-[620px]:flex-1">
            <ThinBar
              value={load.used}
              max={load.max ?? 0}
              label={t.invCapacityLabel(text.used, text.max)}
              valueText={t.invCapacityLabel(text.used, text.max)}
              colorClassName={over ? 'bg-crimson' : 'bg-gold'}
              height={4}
            />
          </span>
          {over && (
            <span className="flex items-center gap-1 text-[12px] text-crimson">
              <TriangleAlert size={14} aria-hidden="true" />
              {t.invOverCapacity}
            </span>
          )}
        </span>
      )}
    </div>
  );
}

/** El retrato del personaje (o su inicial) con la CA abajo. */
function Portrait({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, sheet } = model;
  const [failed, setFailed] = useState<string | null>(null);
  const own = ownPortrait(character);
  const url = own && own !== failed ? splitFrame(own).url : null;
  // El encuadre es circular; acá solo sirve para centrar el rectángulo.
  const key = (character as unknown as { portraitPaths?: string[] }).portraitPaths?.[0];
  const frame = key ? frameOf(character, key) : null;
  return (
    <div className="relative flex h-[136px] flex-col items-center justify-center overflow-hidden rounded-[var(--radius-card)] border-2 border-gold bg-plaque @min-[620px]:h-[224px]">
      {url ? (
        <img
          src={thumbnailUrl(url, 224)}
          alt=""
          onError={() => setFailed(own)}
          className="absolute inset-0 h-full w-full object-cover"
          style={frame ? { objectPosition: `${frame[0] * 100}% ${frame[1] * 100}%` } : undefined}
          data-portrait
        />
      ) : (
        <span aria-hidden="true" className="font-display mb-[30px] text-[40px] leading-none text-gold @min-[620px]:text-[64px]">
          {Array.from(character.name)[0]?.toUpperCase()}
        </span>
      )}
      <p className="absolute inset-x-0 bottom-0 flex items-baseline justify-center gap-2 border-t border-hairline bg-plaque py-2" data-field="gear-ac">
        <span className="sr-only">{t.acLabel(sheet.armorClass)}</span>
        <span aria-hidden="true" className="text-[10px] tracking-[1.2px] text-text-muted">
          {t.acShort}
        </span>
        <span aria-hidden="true" className="font-display text-[24px] leading-none text-gold">
          {sheet.armorClass}
        </span>
      </p>
    </div>
  );
}

/** El detalle de una casilla. Sin `write` no hay ningún control que escriba. */
function ItemDetail({
  model,
  tile,
  sheetMode,
  format,
  menu,
}: {
  model: SheetModel;
  tile: Tile;
  /** En la hoja del teléfono: objetivos de 44 px y lugar para cerrar. */
  sheetMode: boolean;
  format: (n: number) => string;
  menu: ReactNode;
}) {
  const t = useTexts();
  const lang = useLang();
  const { sheet, write } = model;
  const { line, attack, off } = tile;
  const { weapon } = lookup(model, line);
  const Icon = iconOf(model, line);
  const entry = line.entryId;
  const slots = sheet.targetChoiceSlots.filter((s) => s.chosenEntryIds.includes(entry)).map((s) => s.name);
  const notes = [...slots, line.needsBase ? t.invNoBase : null].filter(Boolean);
  // En el panel el título es un `h2`; en la hoja, además, nombra el diálogo.
  const title = <h2 className="font-display text-[18px] leading-[1.25] break-words text-on-surface" data-field="name">{line.name}</h2>;
  const type = typeOf(model, line, t);

  const rows: [string, string][] = [];
  const properties = ((weapon?.properties as string[] | undefined) ?? []).filter((p) => p !== 'ranged');
  if (properties.length > 0) {
    const named = properties.map((p) => {
      const name = catalogLabel('weaponProperty', p).toLowerCase();
      if (p === 'versatile' && weapon?.versatileDice) return `${name} (${String(weapon.versatileDice)})`;
      if ((p === 'thrown' || p === 'ammunition') && Number(weapon?.rangeNormal) > 0) {
        return `${name} (${String(weapon!.rangeNormal)}/${String(weapon!.rangeLong)})`;
      }
      return name;
    });
    const text = named.join(', ');
    rows.push([t.codexProperties, text.charAt(0).toUpperCase() + text.slice(1)]);
  }
  if (typeof weapon?.mastery === 'string') rows.push([t.codexMastery, catalogLabel('mastery', weapon.mastery)]);
  if (attack?.range) rows.push([t.codexRange, t.codexRangeFeet(attack.range[0], attack.range[1])]);
  rows.push([t.codexWeight, `${format(line.weight)} ${t.pounds}${line.quantity > 1 ? ` ${t.gearEach}` : ''}`]);
  rows.push([t.gearValue, formatCost(line.costCp, coinLabels(t))]);
  const capacity = loadShort(line, format, t, lang);

  const target = sheetMode ? 'h-11 w-11' : 'h-9 w-9';
  const step = cx(
    'inline-flex shrink-0 items-center justify-center rounded-[var(--radius-nav)] text-on-surface-variant hover:bg-plaque hover:text-gold disabled:pointer-events-none disabled:opacity-40',
    target,
  );
  const pill = (label: string, on: boolean, act: () => void) => (
    <button
      type="button"
      aria-pressed={on}
      onClick={act}
      className={cx(
        'pick rounded-[var(--radius-pill)] border px-3.5 text-[13px]',
        sheetMode ? 'min-h-11 min-w-11' : 'min-h-9',
        on ? 'border-gold bg-gold-soft font-semibold text-gold' : 'border-hairline text-on-surface-variant',
      )}
    >
      {label}
    </button>
  );
  const pills = write && (line.equippable || line.requiresAttunement || (line.equipped && (line.twoHanded !== null || line.offHand !== null)));

  return (
    <>
      <div className={cx('flex items-start gap-3', sheetMode && 'pr-11')}>
        <span className="flex h-[52px] w-[52px] shrink-0 items-center justify-center rounded-[var(--radius-card)] border border-hairline bg-plaque">
          <Icon size={26} strokeWidth={1.75} aria-hidden="true" />
        </span>
        <div className="min-w-0 flex-1">
          {sheetMode ? <Dialog.Title asChild>{title}</Dialog.Title> : title}
          <p className="mt-[3px] text-[12.5px] text-on-surface-variant">
            {[line.customName && line.catalogName, type, off && t.invOffHand.toLowerCase()].filter(Boolean).join(' · ')}
          </p>
          {(line.replica || line.homebrew) && (
            <span className="mt-1 flex flex-wrap gap-1.5">
              {line.replica && <MiniTag>{t.invReplica}</MiniTag>}
              {line.homebrew && <MiniTag>{t.homebrewTag}</MiniTag>}
            </span>
          )}
          {notes.length > 0 && <p className="mt-1 text-[12px] text-text-muted">{notes.join(' · ')}</p>}
        </div>
        <span className={sheetMode ? '[&>button]:h-11 [&>button]:w-11' : '[&>button]:h-9 [&>button]:w-9'}>{menu}</span>
      </div>

      {attack && (
        <dl className="flex gap-2">
          {[
            [t.gearAttack, signed(attack.attackBonus)],
            ...(attack.damageText ? [[t.attackDamage, attack.damageText]] : []),
          ].map(([label, value]) => (
            <div key={label} className="plaque flex-auto px-3 py-2.5">
              <dt className="plaque-label">{label}</dt>
              <dd className="num gold-ink mt-[5px] text-[15px]">{value}</dd>
            </div>
          ))}
        </dl>
      )}

      {pills && (
        <div className="flex flex-wrap gap-2">
          {line.equippable &&
            pill(line.equipped ? t.colEquipped : t.invEquipShort, line.equipped, () =>
              write.act({ type: 'equip', entry, value: !line.equipped }),
            )}
          {/* Las marcas de empuñadura se muestran con el arma en la mano. */}
          {line.equipped && line.twoHanded !== null && pill(t.invTwoHanded, line.twoHanded, () => write.act({ type: 'twoHanded', entry }))}
          {line.equipped && line.offHand !== null && pill(t.invOffHand, line.offHand, () => write.act({ type: 'offHand', entry }))}
          {line.requiresAttunement &&
            pill(line.attuned ? t.attunedNote : t.invAttune, line.attuned, () => write.act({ type: 'attune', entry, value: !line.attuned }))}
        </div>
      )}

      {line.maxCharges !== null && (
        <div className="flex items-center justify-between gap-2.5">
          <p className="eyebrow">{t.gearCharges}</p>
          {/* Las mismas cargas de la lista, con las medidas del panel. */}
          <span
            className={cx(
              '[&>span]:mt-0 [&_[role=img]]:gap-[5px] [&_[role=img]>span]:h-[9px] [&_[role=img]>span]:w-[9px]',
              sheetMode ? '[&_button]:h-11 [&_button]:w-11' : '[&_button]:h-9 [&_button]:w-9',
            )}
          >
            <Charges line={line} t={t} write={write} />
          </span>
        </div>
      )}

      {line.description && <p className="text-[13.5px] leading-[1.55] whitespace-pre-line text-on-surface">{line.description}</p>}

      <dl>
        {rows.map(([label, value]) => (
          <div key={label} className="flex gap-3 border-b border-hairline py-2 text-[13px]">
            <dt className="w-[92px] shrink-0 text-on-surface-variant">{label}</dt>
            <dd className="min-w-0 break-words text-on-surface">{value}</dd>
          </div>
        ))}
        {capacity && (
          <div className="flex gap-3 border-b border-hairline py-2 text-[13px]">
            <dt className="w-[92px] shrink-0 text-on-surface-variant">{t.gearCapacity}</dt>
            <dd className={cx('num min-w-0', line.load?.over ? 'text-crimson' : 'text-on-surface')}>{capacity}</dd>
          </div>
        )}
      </dl>

      {line.note && (
        <div>
          <p className="eyebrow">{t.gearNote}</p>
          <p className="text-[13.5px] leading-[1.55] break-words text-on-surface">{line.note}</p>
        </div>
      )}

      <div className="flex items-center justify-between gap-2.5">
        <p className="eyebrow">{t.gearQuantity}</p>
        <span className="inline-flex items-center gap-1.5">
          {write && (
            <button
              type="button"
              aria-label={t.invRemoveOne(line.name)}
              disabled={line.quantity <= 1}
              onClick={() => write.act({ type: 'setQuantity', entry, value: line.quantity - 1 })}
              className={step}
            >
              <Minus size={16} aria-hidden="true" />
            </button>
          )}
          <span className="num" data-field="quantity">
            ×{line.quantity}
          </span>
          {write && (
            <button
              type="button"
              aria-label={t.invAddOne(line.name)}
              onClick={() => write.act({ type: 'setQuantity', entry, value: line.quantity + 1 })}
              className={step}
            >
              <Plus size={16} aria-hidden="true" />
            </button>
          )}
        </span>
      </div>
    </>
  );
}
