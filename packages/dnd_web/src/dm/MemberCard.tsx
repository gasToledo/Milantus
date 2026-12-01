import { useEffect, useMemo, useState, type CSSProperties } from 'react';
import { Ban, EllipsisVertical, Flame, Gift, Sparkles, UserMinus, Zap } from 'lucide-react';
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger, Tooltip } from '../ui/primitives';
import { HP_CRITICAL_RATIO, hpTone, Pill, StatPlaque, ThinBar } from '../ui/data';
import { useTexts } from '../i18n/context';
import { labelOf } from '../i18n/texts';
import { Medallion } from '../ui/Medallion';
import { signed } from '../sheet/format';
import { isFallen, type RosterEntry } from '../dashboard/roster';
import { vtName } from '../ui/listTransition';
import { Link } from '../router';
import { conditionTiers } from '../engine';
import { prefersReducedMotion } from '../ui/motion';
import { cx } from '../ui/cx';
import { summaryOf, titleOf } from '../sheet/ActiveModes';
import type { ActiveMode, JsonObject } from '../engine';
import { nameOf } from '../api/catalog';

/** Lo que dura la salida de una condición, un estado o la concentración
 *  (`.leaving`, `index.css`). */
const LEAVE_MS = 180;
/** Lo que dura la ignición de un estado (`.mode-ignite`), como en
 *  `ActiveModeTile`. */
const IGNITE_MS = 700;
/** La ruptura de la concentración con «reducir movimiento»: sin el rayo que se
 *  sacude, alcanza para leer el carmesí y el tachado (lámina «Movimiento al
 *  concentrarse y perder la concentración»). */
const BREAK_REDUCED_MS = 120;

/**
 * Lo que entra y sale de una lista de la tarjeta (láminas «Movimiento: marcar y
 * quitar», «Movimiento al prender y apagar estados» y «Movimiento al
 * concentrarse y perder la concentración»). `gone`: lo recién quitado, que se
 * sostiene [LEAVE_MS] con `leaving` para que salga como entró; con «reducir
 * movimiento» sale en el acto. Con [breakMs], antes de salir pasa ese tiempo
 * `breaking` ([BREAK_REDUCED_MS] con «reducir movimiento», y después sale en
 * el acto). `fresh`: las claves recién llegadas, [IGNITE_MS], para la
 * ignición; lo que ya estaba al montarse la tarjeta no cuenta, como el
 * `wasActive` de la ficha. Se deriva en el render y no en un efecto para que
 * lo quitado no desaparezca un cuadro antes de volver con `leaving`.
 */
function useListMotion<T>(
  items: T[],
  keyOf: (item: T) => string,
  breakMs = 0,
): { gone: T[]; breaking: boolean; fresh: string[] } {
  const keys = items.map(keyOf);
  const sig = keys.join('|');
  const [state, setState] = useState({ sig, items, gone: [] as T[], breaking: false, fresh: [] as string[] });
  if (state.sig !== sig) {
    const before = state.items.map(keyOf);
    const justRemoved = state.items.some((x) => !keys.includes(keyOf(x)));
    const removed = [...state.gone, ...state.items].filter(
      (x, i, all) => !keys.includes(keyOf(x)) && all.findIndex((y) => keyOf(y) === keyOf(x)) === i,
    );
    setState({
      sig,
      items,
      gone: breakMs === 0 && prefersReducedMotion() ? [] : removed,
      breaking: breakMs > 0 && justRemoved ? true : state.breaking,
      fresh: [...state.fresh.filter((k) => keys.includes(k)), ...keys.filter((k) => !before.includes(k) && !state.fresh.includes(k))],
    });
  }
  useEffect(() => {
    if (state.gone.length === 0) return;
    const reduced = prefersReducedMotion();
    const ms = state.breaking ? (reduced ? BREAK_REDUCED_MS : breakMs) : LEAVE_MS;
    const id = setTimeout(
      () => setState((s) => (s.breaking && !reduced ? { ...s, breaking: false } : { ...s, gone: [], breaking: false })),
      ms,
    );
    return () => clearTimeout(id);
  }, [state.gone, state.breaking, breakMs]);
  useEffect(() => {
    if (state.fresh.length === 0) return;
    const id = setTimeout(() => setState((s) => ({ ...s, fresh: [] })), IGNITE_MS);
    return () => clearTimeout(id);
  }, [state.fresh]);
  return { gone: state.gone, breaking: state.breaking, fresh: state.fresh };
}

/**
 * Un jugador de la mesa, para leerlo de un vistazo: identidad, PG, cuatro
 * placas y los estados que tiene encima. Es la **ficha real** del jugador
 * (`GET /api/campaigns/:id/members` la lee en vivo, no es una copia) y el DM no
 * la escribe: la tarjeta lleva a su ficha completa ([href]), también de solo
 * lectura. Lo único que tiene son `actions` sobre el vínculo y los avisos
 * (conceder Inspiración Heroica, echar de la mesa), nunca sobre la ficha. Todo número sale de
 * `ComputedSheet`; de la ficha cruda solo lo que no es regla (PG actuales y
 * estados).
 *
 * Una cosa que el diseño traía y acá no está: el nombre del jugador. La API
 * de miembros devuelve la ficha y nada de la cuenta de su dueño, y sumarlo
 * sería abrir una puerta más entre cuentas (`modo-dm.md`).
 */
export function MemberCard({
  entry,
  spells,
  href,
  portrait,
  actions,
  reorder,
}: {
  entry: RosterEntry;
  /** El catálogo de conjuros, para nombrar el de la concentración. */
  spells: JsonObject[];
  href: string;
  portrait: string | null;
  actions?: { onGiveItem: () => void; onGrantInspiration: () => void; onRemove: () => void };
  /** Mover la tarjeta tomándola entera (`useHoldDrag`), con las mismas clases
   *  que `RosterCard`. Sin esto no se mueve (la ficha de un miembro no la usa). */
  reorder?: {
    item: Record<string, unknown>;
    dragging: boolean;
    over: boolean;
    /** Con «reducir movimiento» no sigue al puntero: se atenúa y se marca. */
    animated: boolean;
  };
}) {
  const t = useTexts();
  const { character, sheet } = entry;
  const fallen = isFallen(entry);
  const hp = character.combat?.currentHp ?? 0;
  const maxHp = sheet?.maxHp ?? 0;
  const ratio = maxHp === 0 ? 0 : Math.min(1, Math.max(0, hp / maxHp));
  const tempHp = character.combat?.tempHp ?? 0;
  const critical = !fallen && ratio <= HP_CRITICAL_RATIO;
  const classes = entry.classes
    .map((c) => (entry.classes.length > 1 ? `${c.name} ${c.level}` : c.name))
    .join(' · ');

  // Con varias lanzadoras hay una CD por clase: se muestran todas, sin
  // repetir, y la placa no elige cuál es «la» del personaje.
  const dcs = sheet
    ? [
        ...new Set(
          (sheet.spellcastingBlocks.length > 0
            ? sheet.spellcastingBlocks.map((b) => b.spellcasting)
            : sheet.spellcasting
              ? [sheet.spellcasting]
              : []
          ).map((s) => s.saveDc),
        ),
      ]
    : [];

  const conditions = character.combat?.conditions ?? [];
  const exhaustion = character.combat?.exhaustion ?? 0;
  // La gravedad es una regla del motor: la UI solo la ordena y la pinta.
  const tiers = useMemo(() => conditionTiers(), []);
  // El nivel del Agotamiento que sale: mientras se va sigue diciendo el último.
  const [lastExhaustion, setLastExhaustion] = useState(exhaustion);
  if (exhaustion > 0 && exhaustion !== lastExhaustion) setLastExhaustion(exhaustion);
  const current = exhaustion > 0 ? [...conditions, 'exhaustion'] : conditions;
  const { gone } = useListMotion(current, (c) => c);
  // Siempre el mismo orden, nunca el de marcado: «no puede actuar», «con
  // trabas» (un id que el motor no clasifica va al final de ese grupo), el
  // Agotamiento y lo leve. `sort` es estable: los desconocidos quedan como
  // se marcaron.
  const rank = (id: string) => {
    if (id === 'exhaustion') return 300;
    const out = tiers.out.indexOf(id);
    if (out >= 0) return out;
    const hindered = tiers.hindered.indexOf(id);
    if (hindered >= 0) return 100 + hindered;
    const minor = tiers.minor.indexOf(id);
    return minor >= 0 ? 400 + minor : 200;
  };
  const shown = [...current, ...gone].sort((a, b) => rank(a) - rank(b));
  // El sello mira solo lo marcado ahora: al quitar la condición se va en el
  // acto, mientras la pill todavía sale. Un caído ya está gris y manda.
  const cantAct = !fallen && conditions.some((c) => tiers.out.includes(c));

  // Los estados activables prendidos, en el orden del motor. Uno que se apaga
  // sale con el título y el resumen que tenía (`gone` guarda el objeto).
  const modes = sheet?.activeModes.filter((m) => m.active) ?? [];
  const modeMotion = useListMotion(modes, (m: ActiveMode) => m.id);
  // La que se apaga sale desde su lugar, no desde el final.
  const modeOrder = sheet?.activeModes.map((m) => m.id) ?? [];
  // La concentración es estado crudo de la ficha, no un resultado de reglas.
  // Al terminar o cambiar de conjuro, la vieja se rompe (300 ms) y sale
  // mientras la nueva entra: cada conjuro es su propio nodo (`key`). La Mesa
  // no sabe por qué se cortó, así que se ve igual por cualquier motivo.
  const concentrating = character.combat?.concentratingOn ?? null;
  const conc = useListMotion(concentrating ? [concentrating] : [], (c) => c, 300);
  const shownConc = [...conc.gone, ...(concentrating ? [concentrating] : [])];
  const shownModes = [...modes, ...modeMotion.gone].sort((a, b) => modeOrder.indexOf(a.id) - modeOrder.indexOf(b.id));

  return (
    // `roster-card`: la misma tarjeta de personaje que el dashboard, con su
    // hover, su presión, su foco y su animación de lista (`index.css`).
    <li
      className={`roster-card card relative flex min-w-0 flex-col p-4 ${
        // Sostenerla no puede seleccionar el texto ni abrir el menú del teléfono.
        reorder ? 'select-none [-webkit-touch-callout:none]' : ''
      } ${
        reorder?.dragging
          ? reorder.animated
            ? 'cursor-grabbing border-gold [&_*]:cursor-grabbing'
            : 'opacity-40'
          : ''
      } ${reorder?.over && !reorder.animated ? 'outline-2 outline-offset-1 outline-gold' : ''}`}
      data-member={character.id}
      {...reorder?.item}
      // Después del `item`, que trae su `style` para el arrastre. El nombre
      // identifica la tarjeta en las transiciones de la Mesa: único y un
      // identificador CSS válido.
      style={{ viewTransitionName: vtName('mc', character.id), ...(reorder?.item.style as CSSProperties | undefined) }}
    >
      <div className="flex items-center gap-3">
        {/* El sello va afuera del medallón, que recorta lo que se le sale
            (`overflow-hidden`). El envoltorio mide lo mismo que el círculo,
            así que el anillo lo calza con `inset-0` y el sello cae a -3 px:
            los -2 y -5 px de la lámina, medidos desde adentro del aro. */}
        <div className="relative shrink-0">
          <Medallion
            name={character.name}
            accent={entry.accent}
            size={54}
            muted={fallen}
            portrait={portrait}
            ring={cantAct ? 'var(--crimson)' : undefined}
          />
          {cantAct && (
            <>
              <span aria-hidden="true" className="seal-ring absolute inset-0 rounded-full border-2 border-crimson" />
              <span
                aria-hidden="true"
                className="seal absolute -right-[3px] -bottom-[3px] flex size-[22px] items-center justify-center rounded-full border-2 border-surface bg-crimson text-on-primary"
              >
                <Ban size={12} strokeWidth={3} />
              </span>
            </>
          )}
        </div>
        <div className="min-w-0 flex-1">
          <h2 className={`font-display truncate text-[18px] leading-tight ${fallen ? 'text-on-surface-variant' : 'text-on-surface'}`}>
            {/* El enlace cubre la tarjeta entera (como en el dashboard) y su
                nombre es el del personaje: se lee igual que antes. */}
            <Link href={href} draggable={false} className="after:absolute after:inset-0 after:rounded-[var(--radius-card)] after:content-['']">
              {character.name}
            </Link>
          </h2>
          <p className="mt-0.5 truncate text-[12.5px] text-on-surface-variant">
            {[entry.raceName, classes].filter(Boolean).join(' · ')}
          </p>
        </div>
        {sheet && (
          <div className="shrink-0 text-center">
            <p className="eyebrow">{t.levelWord}</p>
            <p className="stat-value mt-1" data-stat="level">
              {sheet.level}
            </p>
          </div>
        )}
        {actions && (
          // `relative z-10`: el enlace del nombre se estira sobre toda la
          // tarjeta y taparía el botón (como en `RosterCard`).
          <DropdownMenu>
            <Tooltip content={t.dmActionsOf(character.name)}>
              <DropdownMenuTrigger asChild>
                <button
                  type="button"
                  aria-label={t.dmActionsOf(character.name)}
                  data-action="member-actions"
                  className="relative z-10 -mt-3 -mr-2.5 -ml-1 inline-flex size-10 shrink-0 items-center justify-center self-start rounded-[var(--radius-nav)] text-text-muted hover:text-gold data-[state=open]:bg-gold-soft data-[state=open]:text-gold"
                >
                  <EllipsisVertical size={20} aria-hidden="true" />
                </button>
              </DropdownMenuTrigger>
            </Tooltip>
            <DropdownMenuContent align="end">
              <DropdownMenuItem onSelect={actions.onGiveItem}>
                <Gift size={15} aria-hidden="true" className="text-gold" />
                {t.dmGiveItemMenu}
              </DropdownMenuItem>
              <DropdownMenuItem onSelect={actions.onGrantInspiration}>
                <Sparkles size={15} aria-hidden="true" className="text-gold" />
                {t.dmGrantInspiration}
              </DropdownMenuItem>
              <DropdownMenuSeparator />
              <DropdownMenuItem onSelect={actions.onRemove} className="text-crimson">
                <UserMinus size={15} aria-hidden="true" />
                {t.dmRemoveFromTable}
              </DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        )}
      </div>

      {shownModes.length + shownConc.length > 0 && (
        <ul className="mt-3 flex flex-col gap-1.5" aria-label={t.dmActiveModes}>
          {shownModes.map((m) => {
            const summary = summaryOf(t, m);
            return (
              // `mode-strip` y `mode-ignite` son los de la ficha; la llama queda
              // quieta (sin `mode-on`): con varias tarjetas prendidas, el latido
              // distrae. El anillo sale del centro de la llama de 18 px.
              <li
                key={m.id}
                className={cx(
                  'mode-strip mode-enter flex min-h-10 items-center gap-2.5 rounded-[var(--radius-nav)] border border-gold bg-gold-soft px-3 py-[7px] [--mode-ring-x:21px]',
                  modeMotion.fresh.includes(m.id) && 'mode-ignite',
                  modeMotion.gone.includes(m) && 'leaving',
                )}
              >
                <Flame size={18} aria-hidden="true" className="mode-flame shrink-0 text-gold" />
                <div className="min-w-0 flex-1">
                  <p className="text-[13.5px] leading-[1.3] font-semibold text-gold">{titleOf(m)}</p>
                  {summary && <p className="mt-px truncate text-[12px] leading-[1.3] text-on-surface-variant">{summary}</p>}
                </div>
              </li>
            );
          })}
          {shownConc.map((c) => (
            <li
              key={c}
              className={cx(
                'conc-line flex min-h-[34px] min-w-0 items-center gap-2.5 rounded-[var(--radius-nav)] border border-gold px-3 py-[5px] text-[13px] leading-[1.3] text-on-surface',
                conc.gone.includes(c) && (conc.breaking ? 'breaking' : 'breaking leaving'),
              )}
            >
              <Zap size={16} aria-hidden="true" className="shrink-0 text-gold" />
              <span className="conc-text min-w-0 truncate">{t.concentrating(nameOf(spells, c) ?? c)}</span>
            </li>
          ))}
        </ul>
      )}

      {sheet && (
        <>
          <div className="mt-3.5 flex items-baseline justify-between gap-2">
            <p className={`min-w-0 truncate text-[10px] tracking-[1.2px] uppercase ${fallen || critical ? 'font-semibold text-crimson' : 'text-text-muted'}`}>
              {fallen ? t.hpLabelFallen : critical ? t.hpLabelCritical : t.hpLabelNormal}
            </p>
            <p className="num text-[14px]" data-stat="hp">
              <span className={fallen || critical ? 'text-crimson' : 'text-on-surface'}>{hp}</span>
              <span className="font-normal text-text-muted"> / {maxHp}</span>
              {/* Los temporales en oro, como en la ficha y el Combate del DM. */}
              {tempHp > 0 && (
                <span key={tempHp} className="step-in ml-1 inline-block text-gold" data-field="hp-temp">
                  <span aria-hidden="true">+{tempHp}</span>
                  <span className="sr-only">{t.encTempAria(tempHp)}</span>
                </span>
              )}
            </p>
          </div>
          <div className="mt-1.5">
            <ThinBar
              value={fallen ? 0 : hp}
              max={maxHp}
              label={t.dmHpAria(hp, maxHp)}
              valueText={`${hp} / ${maxHp}`}
              colorClassName={hpTone(ratio).bar}
              height={6}
              temp={fallen ? 0 : tempHp}
            />
          </div>

          <dl className="mt-3.5 grid grid-cols-4 gap-2">
            <StatPlaque dense id="ac" label={<Abbr short={t.acShort} full={t.acFull} />} value={sheet.armorClass} />
            <StatPlaque dense id="initiative" label={<Abbr short={t.initiativeShort} full={t.initiative} />} value={signed(sheet.initiative)} />
            <StatPlaque
              dense
              id="dc"
              label={<Abbr short={t.dmSpellDcShort} full={t.spellSaveDc} />}
              value={dcs.length > 0 ? dcs.join(' / ') : t.dmNoValue}
            />
            <StatPlaque dense id="passive" label={<Abbr short={t.dmPassiveShort} full={t.passivePerception} />} value={sheet.passivePerception} />
          </dl>
        </>
      )}

      {/* Los estados van en la misma tarjeta, aunque estén vacíos, para que
          las tarjetas de una fila no cambien de alto según quién está sano. */}
      <ul className="mt-3 flex min-h-6 flex-wrap gap-1.5" aria-label={t.conditionsHeading}>
        {shown.map((c) => {
          const leaving = gone.includes(c) ? ' leaving' : '';
          if (c === 'exhaustion') {
            const level = exhaustion || lastExhaustion;
            return (
              <Pill key={c} as="li" danger className={`cond-pill gap-1.5${leaving}`}>
                {t.exhaustion(level)}
                <span aria-hidden="true" className="inline-flex gap-0.5">
                  {[1, 2, 3, 4, 5, 6].map((i) => (
                    <span key={i} className={`size-[5px] rounded-full border border-current ${i <= level ? 'bg-current' : 'opacity-55'}`} />
                  ))}
                </span>
              </Pill>
            );
          }
          const out = tiers.out.includes(c);
          return (
            <Pill key={c} as="li" danger={!tiers.minor.includes(c)} solid={out} highlighted={false} className={`cond-pill${leaving}`}>
              {labelOf(t.conditions, c)}
              {out && <span className="sr-only">{t.dmConditionOut}</span>}
            </Pill>
          );
        })}
      </ul>
    </li>
  );
}

export function Abbr({ short, full }: { short: string; full: string }) {
  return (
    <>
      <span aria-hidden="true">{short}</span>
      <span className="sr-only">{full}</span>
    </>
  );
}
