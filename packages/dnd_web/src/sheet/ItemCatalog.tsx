import { useMemo, useState } from 'react';
import { Minus, Plus, Search } from 'lucide-react';
import { coinParts, formatAmount, formatCost, tradePreview, type Catalog, type JsonObject } from '../engine';
import { useLang, useTexts } from '../i18n/context';
import type { Texts } from '../i18n/texts';
import { AppDialog } from '../ui/AppDialog';
import { Button } from '../ui/Button';
import { cx } from '../ui/cx';
import { Eyebrow, Pill } from '../ui/data';
import { Tooltip } from '../ui/primitives';

/** Las familias del catálogo, en el orden de la mochila (`itemGroupOrder`). */
const FAMILIES = ['weapon', 'armor', 'ammunition', 'focus', 'magic', 'tool', 'container', 'pack', 'mount', 'gear'] as const;
export type Family = (typeof FAMILIES)[number];

/** Una fila del catálogo. */
export interface CatalogRow {
  id: string;
  name: string;
  family: Family;
  detail: string;
  weight: number;
  costCp: number;
  bundleSize: number;
  /** Una plantilla: se le elige el objeto base antes de agregarla o comprarla. */
  needsBase: boolean;
  /** En qué lista del catálogo vive (la categoría del homebrew y de un regalo). */
  category: 'weapons' | 'armor' | 'items';
  /** Si es del homebrew del DM y no del catálogo oficial. */
  homebrew: boolean;
}

/** Abreviaturas de las monedas en el idioma de la interfaz, para el motor. */
export function coinLabels(t: Texts): Record<string, string> {
  return Object.fromEntries(Object.entries(t.coins).map(([k, v]) => [k, v.abbr]));
}

const num = (v: unknown) => (typeof v === 'number' ? v : 0);
const str = (v: unknown) => (typeof v === 'string' ? v : '');

/**
 * Lo que puede entrar en la mochila: armas, armaduras y objetos, por nombre.
 * Es agrupar datos del catálogo, no una regla: lo mágico es lo que trae
 * rareza (`Item.isMagic`), igual que en el Códice.
 */
export function catalogRows(catalog: Catalog, t: Texts, lang: string): CatalogRow[] {
  const row = (e: JsonObject, category: CatalogRow['category'], family: Family, detail: string[]): CatalogRow => ({
    category,
    homebrew: e.source === 'homebrew',
    id: str(e.id),
    name: str(e.name) || str(e.id),
    family,
    detail: detail.join(' · '),
    weight: num(e.weight),
    costCp: num(e.costCp),
    bundleSize: Math.max(1, num(e.bundleSize)),
    needsBase: typeof e.baseItemKind === 'string',
  });
  const items = catalog.items.map((i) => {
    const family: Family =
      typeof i.rarity === 'string' ? 'magic' : (FAMILIES.find((f) => f === i.category) ?? 'gear');
    return row(i, 'items', family, [
      t.itemKinds[family],
      ...(num(i.bundleSize) > 1 ? [t.catalogBundleOf(num(i.bundleSize))] : []),
      ...(i.requiresAttunement === true ? [t.catalogAttunement] : []),
    ]);
  });
  return [
    ...catalog.weapons.map((w) => row(w, 'weapons', 'weapon', [t.itemKinds.weapon])),
    ...catalog.armor.map((a) => row(a, 'armor', 'armor', [a.category === 'shield' ? t.itemKinds.shield : t.itemKinds.armor])),
    ...items,
  ].sort((a, b) => a.name.localeCompare(b.name, lang));
}

/** Las pills de familia del catálogo. Solo las que hay: con homebrew, una pill
 *  fija ofrecería vacías. En un teléfono van en un renglón que se desliza:
 *  envueltas se comían la mitad del diálogo. */
export function FamilyFilter({
  rows,
  family,
  onChange,
  label,
  t,
}: {
  rows: CatalogRow[];
  family: Family | 'all';
  onChange: (f: Family | 'all') => void;
  label: string;
  t: Texts;
}) {
  const present = FAMILIES.filter((f) => rows.some((r) => r.family === f));
  return (
    <div role="group" aria-label={label} className="scroll-fade flex gap-1.5 overflow-x-auto pb-1 sm:flex-wrap">
      {(['all', ...present] as const).map((f) => (
        <button
          key={f}
          type="button"
          aria-pressed={family === f}
          onClick={() => onChange(f)}
          className={cx(
            'pick shrink-0 rounded-[var(--radius-pill)] border px-3 py-[3px] text-[12px]',
            family === f ? 'border-gold bg-gold-soft text-gold' : 'border-hairline text-on-surface-variant',
          )}
        >
          {f === 'all' ? t.packFilters.all : t.itemGroups[f]}
        </button>
      ))}
    </div>
  );
}

/**
 * «Agregar objeto»: buscador y pills de
 * familia sobre el catálogo. Cada fila tiene «Gratis» (botín: suma sin pagar y
 * el catálogo sigue abierto) y «Comprar», que se apaga y dice cuánto falta si
 * la bolsa no alcanza. La bolsa la cuenta el motor; lo único que se resta acá
 * es el precio contra ella para el aviso, y la compra la vuelve a validar el
 * motor.
 */
export function ItemCatalogDialog({
  catalog,
  coins,
  added,
  onAdd,
  onBuy,
  onClose,
}: {
  catalog: Catalog;
  coins: Record<string, number>;
  /** Cuántos se sumaron: lo cuenta quien agrega, porque elegir la base se puede
   *  cancelar. */
  added: number;
  onAdd: (row: CatalogRow) => void;
  onBuy: (row: CatalogRow) => void;
  onClose: () => void;
}) {
  const t = useTexts();
  const lang = useLang();
  const labels = coinLabels(t);
  const all = useMemo(() => catalogRows(catalog, t, lang), [catalog, t, lang]);
  const [query, setQuery] = useState('');
  const [family, setFamily] = useState<Family | 'all'>('all');
  const purse = tradePreview({ coins, price: {}, quantity: 0, buying: true }, labels);
  const pounds = useMemo(() => new Intl.NumberFormat(lang, { maximumFractionDigits: 2 }), [lang]);

  const needle = query.trim().toLowerCase();
  const matches = all.filter(
    (r) => (needle === '' || r.name.toLowerCase().includes(needle)) && (family === 'all' || r.family === family),
  );

  return (
    <AppDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={t.catalogAddTitle}
      width={560}
      actions={[{ label: t.close, primary: true }]}
    >
      <div className="flex flex-col gap-2.5">
        <div className="flex items-center justify-between gap-3">
          <Pill>{t.catalogBag(purse.purse)}</Pill>
        </div>
        <div className="relative">
          <Search size={16} aria-hidden="true" className="absolute top-1/2 left-3 -translate-y-1/2 text-text-muted" />
          <input
            type="search"
            autoFocus
            autoComplete="off"
            aria-label={t.catalogSearchHint}
            placeholder={t.catalogSearchHint}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            className="h-9 w-full rounded-[var(--radius-pill)] border border-hairline bg-plaque pr-3 pl-9 text-[13px] text-on-surface placeholder:text-text-muted"
          />
        </div>
        <FamilyFilter rows={all} family={family} onChange={setFamily} label={t.catalogAddTitle} t={t} />
        {matches.length === 0 ? (
          <p className="py-6 text-center text-[13px] text-text-muted">{t.catalogNoMatches}</p>
        ) : (
          <ul className="h-[min(46vh,420px)] divide-y divide-hairline overflow-y-auto" data-field="catalog">
            {matches.map((r) => {
              const missing = r.costCp - purse.purseCp;
              return (
                // Una sola línea por objeto: nombre y tipo, peso, precio y las dos
                // acciones compactas. Lo que falta para comprarlo no se repite en
                // cada fila: el precio se atenúa y «Comprar» lo dice al pasar.
                <li key={r.id} className="flex items-center gap-3 py-2" data-item={r.id}>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-[14px] text-on-surface">{r.name}</span>
                    <span className="block truncate text-[11.5px] text-on-surface-variant">{r.detail}</span>
                  </span>
                  <span className="hidden w-12 shrink-0 text-right text-[12.5px] text-on-surface-variant tabular-nums sm:block">
                    {r.weight === 0 ? '—' : `${pounds.format(r.weight)} ${t.pounds}`}
                  </span>
                  <span className={cx('w-14 shrink-0 text-right text-[12.5px] tabular-nums', missing > 0 ? 'text-text-muted' : 'text-gold')}>
                    {formatCost(r.costCp, labels)}
                  </span>
                  <span className="flex shrink-0 items-center gap-1">
                    <button
                      type="button"
                      aria-label={t.catalogAddFreeLabel(r.name)}
                      onClick={() => onAdd(r)}
                      className="inline-flex h-8 items-center rounded-[var(--radius-nav)] border px-2.5 text-[12.5px] font-medium transition-colors duration-[120ms] ease-out border-hairline text-on-surface hover:border-gold"
                    >
                      {t.catalogAddFree}
                    </button>
                    {/* Sin plata no se apaga del todo (`aria-disabled`): sigue en el
                        orden de tabulación y su tooltip dice cuánto falta. */}
                    <Tooltip content={missing > 0 ? t.catalogMissing(formatAmount(missing, labels)) : t.catalogBuyLabel(r.name)}>
                      <button
                        type="button"
                        aria-label={t.catalogBuyLabel(r.name)}
                        aria-disabled={missing > 0 || undefined}
                        onClick={missing > 0 ? undefined : () => onBuy(r)}
                        className={cx(
                          'inline-flex h-8 items-center rounded-[var(--radius-nav)] border px-2.5 text-[12.5px] font-medium transition-colors duration-[120ms] ease-out',
                          missing > 0 ? 'cursor-default border-hairline text-text-muted opacity-60' : 'border-gold bg-gold-soft text-gold hover:bg-plaque',
                        )}
                      >
                        {t.catalogBuy}
                      </button>
                    </Tooltip>
                  </span>
                </li>
              );
            })}
          </ul>
        )}
        {/* Sin explicación al pie: «Agregar» y «Comprar» ya dicen qué hacen. Solo
            el aviso de lo que se fue sumando. */}
        {added > 0 && (
          <p key={added} role="status" className="step-in text-[12px] text-on-surface-variant">
            {t.catalogAdded(added)}
          </p>
        )}
      </div>
    </AppDialog>
  );
}

/** Lo que se acordó en «Comprar» o «Vender». */
export interface Trade {
  quantity: number;
  unitCp: number;
  /** El total ya escrito, para el aviso. */
  total: string;
}

const PRICE_COINS = ['gp', 'sp', 'cp'] as const;

/**
 * Comprar o vender: cantidad con − y +, precio por
 * unidad en po, pp y pc que se puede corregir (regateo, otra ciudad) y la
 * cuenta del motor: qué sale de la bolsa, el vuelto y cómo queda, o cuánto
 * falta. Tres campos y no número + moneda: la mitad de 15 po son 7 po 5 pp.
 */
export function TradeDialog({
  buying,
  title,
  detail,
  bundleSize,
  catalogCp,
  maxQuantity,
  coins,
  onConfirm,
  onClose,
  note,
}: {
  buying: boolean;
  title: string;
  detail: string;
  /** Un aviso bajo el detalle: al vender un contenedor, qué pasa con lo de
   *  adentro. */
  note?: string;
  bundleSize: number;
  /** El precio de partida por unidad: el de catálogo al comprar, la mitad al
   *  vender. «Volver» lo repone. */
  catalogCp: number;
  /** Tope al vender (lo que hay). */
  maxQuantity?: number;
  coins: Record<string, number>;
  onConfirm: (trade: Trade) => void;
  onClose: () => void;
}) {
  const t = useTexts();
  const labels = coinLabels(t);
  // Un objeto con las tres claves y no un `Record<string, …>`: con
  // `noUncheckedIndexedAccess`, leer `price[k]` de un Record da `undefined`.
  const partsOf = (cp: number): Record<(typeof PRICE_COINS)[number], string> => {
    const p = coinParts(cp);
    return { gp: String(p.gp ?? 0), sp: String(p.sp ?? 0), cp: String(p.cp ?? 0) };
  };
  const [quantity, setQuantity] = useState(1);
  const [price, setPrice] = useState(() => partsOf(catalogCp));
  const preview = tradePreview(
    {
      coins,
      price: Object.fromEntries(PRICE_COINS.map((k) => [k, Math.max(0, Number.parseInt(price[k], 10) || 0)])),
      quantity,
      buying,
    },
    labels,
  );
  const bundle = bundleSize > 1;
  const blocked = preview.short !== null;
  const step = (label: string, Icon: typeof Minus, onClick?: () => void) => (
    <Tooltip content={label}>
      <button
        type="button"
        aria-label={label}
        disabled={!onClick}
        onClick={onClick}
        className="flex h-9 w-9 items-center justify-center rounded-[var(--radius-nav)] border border-hairline text-on-surface-variant hover:text-gold disabled:pointer-events-none disabled:opacity-40"
      >
        <Icon size={16} aria-hidden="true" />
      </button>
    </Tooltip>
  );

  return (
    <AppDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={title}
      actions={[
        { label: t.cancel },
        {
          label: buying ? t.catalogBuy : t.tradeSell,
          primary: true,
          disabled: blocked,
          onSelect: () => onConfirm({ quantity, unitCp: preview.unitCp, total: preview.total }),
        },
      ]}
    >
      <p className="text-[12.5px] text-on-surface-variant">{detail}</p>
      {note && <p className="mt-1 text-[12.5px] text-on-surface-variant">{note}</p>}

      <div className="mt-4 flex items-center gap-2">
        <div className="min-w-0 flex-1">
          <Eyebrow className="mb-1">{t.invQuantityTitle}</Eyebrow>
          <p className="text-[12.5px] text-on-surface-variant">
            {[
              t.tradeUnits(quantity, bundle),
              bundle ? t.tradeTotalUnits(quantity * bundleSize) : null,
              maxQuantity !== undefined ? t.tradeLeft(maxQuantity - quantity) : null,
            ]
              .filter(Boolean)
              .join(' · ')}
          </p>
        </div>
        {step(t.tradeOneLess, Minus, quantity > 1 ? () => setQuantity(quantity - 1) : undefined)}
        <span className="num w-11 text-center text-[22px]" data-field="trade-quantity">
          {quantity}
        </span>
        {step(
          t.tradeOneMore,
          Plus,
          maxQuantity === undefined || quantity < maxQuantity ? () => setQuantity(quantity + 1) : undefined,
        )}
      </div>

      <Eyebrow className="mt-4 mb-2">{buying ? t.tradeBuyPrice(bundle) : t.tradeSellPrice(bundle)}</Eyebrow>
      <div className="flex flex-wrap gap-2">
        {PRICE_COINS.map((k) => (
          <label key={k} className="flex items-center gap-1.5 rounded-[var(--radius-nav)] border border-hairline bg-plaque px-2.5">
            <input
              type="text"
              inputMode="numeric"
              aria-label={t.coins[k].name}
              value={price[k]}
              onChange={(e) => /^\d*$/.test(e.target.value) && setPrice({ ...price, [k]: e.target.value })}
              className="num h-9 w-16 bg-transparent text-right text-[14px] text-on-surface outline-none"
            />
            <span aria-hidden="true" className="text-[12px] text-text-muted">
              {t.coins[k].abbr}
            </span>
          </label>
        ))}
      </div>
      <div className="mt-1.5 flex flex-wrap items-center justify-between gap-2">
        <span className="text-[12.5px] text-on-surface-variant">
          {buying ? t.tradeCatalogPrice(formatCost(catalogCp, labels)) : t.tradeSuggested(formatAmount(catalogCp, labels))}
        </span>
        {preview.unitCp !== catalogCp && (
          <Button tone="secondary" onClick={() => setPrice(partsOf(catalogCp))}>
            {buying ? t.tradeBackCatalog : t.tradeBackSuggested}
          </Button>
        )}
      </div>

      <div className="plaque mt-4 p-4" data-field="trade-total">
        <div className="flex items-baseline justify-between gap-3">
          <Eyebrow>{buying ? t.tradeTotalBuy : t.tradeTotalSell}</Eyebrow>
          <span className="font-display text-[24px] text-gold tabular-nums">{preview.total}</span>
        </div>
        {preview.short !== null ? (
          <p className="mt-2.5 text-[13px] text-crimson">{t.tradeShort(preview.short)}</p>
        ) : (
          <>
            {preview.spent && (
              <p className="mt-2.5 text-[13px]">
                {[t.tradePaidFrom(preview.spent), preview.change ? t.tradeChange(preview.change) : null]
                  .filter(Boolean)
                  .join(' ')}
              </p>
            )}
            <p className="mt-1.5 text-[12.5px] text-on-surface-variant">
              {t.tradeBagAfter(preview.after, preview.afterCoins)}
            </p>
          </>
        )}
      </div>
    </AppDialog>
  );
}
