import { useEffect, useMemo, useState, type CSSProperties } from 'react';
import { Ban, EllipsisVertical, Flame, Gift, Music, PawPrint, Sparkles, Star, UserMinus, Zap } from 'lucide-react';
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger, Tooltip } from '../ui/primitives';
import { HP_CRITICAL_RATIO, hpTone, Pill, Pips, StatPlaque, ThinBar } from '../ui/data';
import { useTexts } from '../i18n/context';
import { labelOf } from '../i18n/texts';
import { Medallion } from '../ui/Medallion';
import { signed } from '../sheet/format';
import { isFallen, type RosterEntry } from '../dashboard/roster';
import { vtName } from '../ui/listTransition';
import { Link } from '../router';
import {
  companionsView,
  computeSheet,
  conditionTiers,
  type Catalog,
  type CharacterJson,
  type CompanionInstanceView,
  type ComputedSheet,
} from '../engine';
import { useHpPulse } from '../ui/hpPulse';
import { prefersReducedMotion } from '../ui/motion';
import { cx } from '../ui/cx';
import { summaryOf, titleOf } from '../sheet/ActiveModes';
import { DeathStable } from '../sheet/CombatTab';
import type { ActiveMode } from '../engine';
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
 * sigue dibujando hasta irse; `phase` da su clase. Lo que sale sin más se
 * sostiene [LEAVE_MS] con `leaving` para que salga como entró; con «reducir
 * movimiento», en el acto. Con [breakMs], lo que [breaks] elige pasa antes ese
 * tiempo `breaking` ([BREAK_REDUCED_MS] con «reducir movimiento», y después
 * sale en el acto) y sale carmesí; el resto de la misma lectura sale a su
 * ritmo. [breakMs] vale lo que se pidió en la lectura que quitó algo.
 * `removing` es true solo en esa lectura: otra lista la usa para romperse a
 * la par. `fresh`: las claves recién llegadas, [IGNITE_MS], para la ignición;
 * lo que ya estaba al montarse la tarjeta no cuenta, como el `wasActive` de
 * la ficha. Se deriva en el render y no en un efecto para que lo quitado no
 * desaparezca un cuadro antes de volver con `leaving`.
 */
function useListMotion<T>(
  items: T[],
  keyOf: (item: T) => string,
  breakMs = 0,
  breaks: (item: T) => boolean = () => true,
  leaveMs = LEAVE_MS,
): { gone: T[]; phase: (item: T) => string | false; removing: boolean; fresh: string[] } {
  const keys = items.map(keyOf);
  const sig = keys.join('|');
  const [state, setState] = useState({
    sig,
    items,
    // Rotos todavía en `breaking`; los que salen (`leaving`) y, de ellos, los
    // que vienen de romperse y salen carmesí.
    broken: [] as T[],
    leaving: [] as T[],
    scarred: [] as T[],
    breakFor: 0,
    fresh: [] as string[],
  });
  const justRemoved = state.sig !== sig && state.items.some((x) => !keys.includes(keyOf(x)));
  if (state.sig !== sig) {
    const before = state.items.map(keyOf);
    const isGone = (x: T) => !keys.includes(keyOf(x));
    const newly = state.items.filter(isGone);
    const broken = breakMs > 0 ? newly.filter(breaks) : [];
    const plain = newly.filter((x) => !broken.includes(x));
    setState({
      sig,
      items,
      broken: [...state.broken.filter(isGone), ...broken],
      leaving: [...state.leaving.filter(isGone), ...(prefersReducedMotion() ? [] : plain)],
      scarred: state.scarred.filter(isGone),
      breakFor: broken.length > 0 ? breakMs : state.breakFor,
      fresh: [...state.fresh.filter((k) => keys.includes(k)), ...keys.filter((k) => !before.includes(k) && !state.fresh.includes(k))],
    });
  }
  useEffect(() => {
    if (state.broken.length === 0) return;
    const reduced = prefersReducedMotion();
    const done = state.broken;
    const id = setTimeout(
      () =>
        setState((s) => ({
          ...s,
          broken: s.broken.filter((x) => !done.includes(x)),
          leaving: reduced ? s.leaving : [...s.leaving, ...done],
          scarred: reduced ? s.scarred : [...s.scarred, ...done],
        })),
      reduced ? BREAK_REDUCED_MS : state.breakFor,
    );
    return () => clearTimeout(id);
  }, [state.broken, state.breakFor]);
  useEffect(() => {
    if (state.leaving.length === 0) return;
    const done = state.leaving;
    const id = setTimeout(
      () => setState((s) => ({ ...s, leaving: s.leaving.filter((x) => !done.includes(x)), scarred: s.scarred.filter((x) => !done.includes(x)) })),
      leaveMs,
    );
    return () => clearTimeout(id);
  }, [state.leaving, leaveMs]);
  useEffect(() => {
    if (state.fresh.length === 0) return;
    const id = setTimeout(() => setState((s) => ({ ...s, fresh: [] })), IGNITE_MS);
    return () => clearTimeout(id);
  }, [state.fresh]);
  const phase = (x: T) =>
    state.broken.includes(x)
      ? 'breaking'
      : state.scarred.includes(x)
        ? 'breaking leaving'
        : state.leaving.includes(x) && 'leaving';
  return { gone: [...state.broken, ...state.leaving], phase, removing: justRemoved, fresh: state.fresh };
}

/** Lo que muestran las cuatro placas de [s], como texto para compararlas. Con
 *  varias lanzadoras hay una CD por clase: se muestran todas, sin repetir, y
 *  la placa no elige cuál es «la» del personaje. */
function plaqueValues(s: ComputedSheet, none: string): Record<'ac' | 'initiative' | 'dc' | 'passive', string> {
  const dcs = [
    ...new Set(
      (s.spellcastingBlocks.length > 0 ? s.spellcastingBlocks.map((b) => b.spellcasting) : s.spellcasting ? [s.spellcasting] : []).map(
        (c) => c.saveDc,
      ),
    ),
  ];
  return {
    ac: String(s.armorClass),
    initiative: signed(s.initiative),
    dc: dcs.length > 0 ? dcs.join(' / ') : none,
    passive: String(s.passivePerception),
  };
}

/** Hacia dónde salen las cinco chispas de la estrella (lámina «Movimiento al
 *  ganar y gastar la Inspiración»), en px desde su centro. */
const SPARKS: [number, number][] = [
  [0, -18],
  [16, -8],
  [14, 12],
  [-15, -10],
  [-12, 13],
];

/** Lo que dura la ruptura de la concentración (`.breaking`). */
const BREAK_MS = 300;

type Tiers = ReturnType<typeof conditionTiers>;

/** El lugar de una condición en la fila: siempre el mismo, nunca el de
 *  marcado. «No puede actuar», «con trabas» (un id que el motor no clasifica
 *  va al final de ese grupo), el Agotamiento y lo leve. Con `sort`, que es
 *  estable, los desconocidos quedan como se marcaron. */
function conditionRank(tiers: Tiers, id: string): number {
  if (id === 'exhaustion') return 300;
  const out = tiers.out.indexOf(id);
  if (out >= 0) return out;
  const hindered = tiers.hindered.indexOf(id);
  if (hindered >= 0) return 100 + hindered;
  const minor = tiers.minor.indexOf(id);
  return minor >= 0 ? 400 + minor : 200;
}

/** Una condición con el estilo de su nivel: rellena si no puede actuar, con
 *  borde carmesí si actúa con trabas, neutra si es leve. La del jugador y la
 *  de sus compañeros son la misma pill. */
function ConditionPill({ id, tiers, leaving = false }: { id: string; tiers: Tiers; leaving?: boolean }) {
  const t = useTexts();
  const out = tiers.out.includes(id);
  return (
    <Pill as="li" danger={!tiers.minor.includes(id)} solid={out} highlighted={false} className={cx('cond-pill', leaving && 'leaving')}>
      {labelOf(t.conditions, id)}
      {out && <span className="sr-only">{t.dmConditionOut}</span>}
    </Pill>
  );
}

/** Un compañero en juego: nombre, CA, PG con su barra y sus condiciones. La
 *  CA y los PG máximos son del motor (`companionsView`); la fila no recalcula
 *  nada. [phase] es la salida: `breaking` si se cortó la concentración que lo
 *  sostenía, `leaving` al irse. */
function CompanionRow({ c, tiers, phase }: { c: CompanionInstanceView; tiers: Tiers; phase: string | false }) {
  const t = useTexts();
  const max = c.maxHp ?? 0;
  const ratio = max === 0 ? 0 : Math.min(1, Math.max(0, c.currentHp / max));
  // Solo al bajar: un golpe late en carmesí; la `key` lo vuelve a disparar.
  const pulse = useHpPulse(c.currentHp);
  return (
    <li className={cx('comp-row rounded-[var(--radius-nav)] border border-hairline bg-plaque px-2.5 pt-[7px] pb-2', phase)}>
      <div className="flex items-center gap-2">
        <PawPrint size={14} aria-hidden="true" className="shrink-0 text-text-muted" />
        <p className="flex min-w-0 flex-1 items-center gap-1.5 text-[13px] leading-[1.3] font-medium">
          <span className="conc-text min-w-0 truncate">{c.name}</span>
          {c.concentration && (
            <>
              <Zap size={12} aria-hidden="true" className="shrink-0 text-gold" />
              <span className="sr-only">{t.dmCompanionConcentration}</span>
            </>
          )}
        </p>
        <p className="shrink-0 text-[12px] text-on-surface-variant">{t.compAc(c.armorClass ?? '')}</p>
        <p className="num shrink-0 text-[13px] whitespace-nowrap">
          <span
            key={pulse.key}
            className={cx('inline-block', ratio <= HP_CRITICAL_RATIO ? 'text-crimson' : 'text-on-surface', pulse.className === 'hp-pulse-down' && pulse.className)}
          >
            {c.currentHp}
          </span>
          <span className="text-[12px] font-normal text-text-muted"> {t.compHpMax(max)}</span>
          {/* Los temporales en oro junto a la cifra, como en la ficha. */}
          {c.tempHp > 0 && (
            <span key={c.tempHp} className="step-in ml-1 inline-block text-gold">
              <span aria-hidden="true">+{c.tempHp}</span>
              <span className="sr-only">{t.encTempAria(c.tempHp)}</span>
            </span>
          )}
        </p>
      </div>
      <div className="mt-[5px]">
        <ThinBar
          value={c.currentHp}
          max={max}
          label={t.compHpLabel(c.name)}
          valueText={t.hpValueText(c.currentHp, max)}
          colorClassName={hpTone(ratio).bar}
          height={4}
          temp={c.tempHp}
          trackClassName="bg-surface"
        />
      </div>
      {c.conditions.length > 0 && (
        <ul className="mt-1.5 flex flex-wrap gap-1" aria-label={t.conditionsHeading}>
          {[...c.conditions]
            .sort((a, b) => conditionRank(tiers, a) - conditionRank(tiers, b))
            .map((id) => (
              <ConditionPill key={id} id={id} tiers={tiers} />
            ))}
        </ul>
      )}
    </li>
  );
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
  catalog,
  href,
  portrait,
  actions,
  reorder,
}: {
  entry: RosterEntry;
  /** Para nombrar el conjuro de la concentración y armar los compañeros. */
  catalog: Catalog;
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

  // La Forma Salvaje: `entry.sheet` es el personaje sin la forma (lo que
  // muestra el dashboard), pero el DM necesita la CA, la iniciativa y la
  // pasiva de la bestia. El motor arma la ficha con la forma puesta; nivel y
  // PG siguen saliendo del personaje.
  const formId = character.combat?.wildShapeCreatureId ?? null;
  const formSheet = useMemo(() => {
    if (!formId) return null;
    try {
      return computeSheet(character as unknown as CharacterJson, catalog);
    } catch {
      return null;
    }
  }, [formId, character, catalog]);
  const own = sheet ? plaqueValues(sheet, t.dmNoValue) : null;
  const plaques = formSheet ? plaqueValues(formSheet, t.dmNoValue) : own;
  const changedIds = formSheet && own && plaques ? (Object.keys(own) as (keyof typeof own)[]).filter((k) => own[k] !== plaques[k]) : [];
  // El latido de las placas que cambian, solo al ponerse o sacarse la forma
  // en vivo (al montar la tarjeta no late). Al volver laten las mismas que
  // cambiaron al transformarse: ya no hay ficha de la bestia para comparar.
  const [flip, setFlip] = useState({ on: formId !== null, ids: changedIds, tick: 0 });
  if (flip.on !== (formId !== null)) {
    setFlip({ on: formId !== null, ids: formId !== null ? changedIds : flip.ids, tick: flip.tick + 1 });
  } else if (formId !== null && flip.ids.join() !== changedIds.join()) {
    setFlip({ ...flip, ids: changedIds });
  }
  const plaque = (id: keyof NonNullable<typeof own>, short: string, full: string) => (
    <StatPlaque
      dense
      id={id}
      changed={changedIds.includes(id)}
      label={
        <>
          <Abbr short={short} full={full} />
          {changedIds.includes(id) && <span className="sr-only">{t.dmFromBeast}</span>}
        </>
      }
      value={
        // `key`: cada giro vuelve a disparar el latido, después del giro.
        <span key={flip.tick} className={cx('inline-block', flip.tick > 0 && flip.ids.includes(id) && 'change-pulse [animation-delay:240ms]')}>
          {plaques![id]}
        </span>
      }
    />
  );

  const conditions = character.combat?.conditions ?? [];
  const exhaustion = character.combat?.exhaustion ?? 0;
  // La gravedad es una regla del motor: la UI solo la ordena y la pinta.
  const tiers = useMemo(() => conditionTiers(), []);
  // El nivel del Agotamiento que sale: mientras se va sigue diciendo el último.
  const [lastExhaustion, setLastExhaustion] = useState(exhaustion);
  if (exhaustion > 0 && exhaustion !== lastExhaustion) setLastExhaustion(exhaustion);
  const current = exhaustion > 0 ? [...conditions, 'exhaustion'] : conditions;
  const { gone } = useListMotion(current, (c) => c);
  const shown = [...current, ...gone].sort((a, b) => conditionRank(tiers, a) - conditionRank(tiers, b));
  // El sello mira solo lo marcado ahora: al quitar la condición se va en el
  // acto, mientras la pill todavía sale. Un caído ya está gris y manda.
  const cantAct = !fallen && conditions.some((c) => tiers.out.includes(c));

  // Las salvaciones de muerte, solo de un caído. Estable ya no tira: la banda
  // dice «Estable» en lugar de los puntos. Con tres fallos está sin vida.
  const stable = fallen && (character.combat?.stable ?? false);
  const successes = character.combat?.deathSuccesses ?? 0;
  const failures = character.combat?.deathFailures ?? 0;
  const dead = fallen && failures >= 3;
  const band = useListMotion(fallen ? ['saves'] : [], (k) => k);
  // Lo que cambió en vivo (al montar no late nada): los puntos recién
  // llenados hacen `pip-pop` y, al pasar a sin vida, se abre el anillo
  // `toll`. La `key` de cada grupo vuelve a disparar el latido.
  const [saves, setSaves] = useState({ successes, failures, dead, popS: [] as number[], popF: [] as number[], toll: false, tick: 0 });
  if (saves.successes !== successes || saves.failures !== failures || saves.dead !== dead) {
    const filled = (before: number, now: number) => Array.from({ length: Math.max(0, now - before) }, (_, i) => before + i + 1);
    setSaves({
      successes,
      failures,
      dead,
      popS: filled(saves.successes, successes),
      popF: filled(saves.failures, failures),
      toll: dead && !saves.dead,
      tick: saves.tick + 1,
    });
  }
  const pips = (pop: number[], max: number, left: number, label: string, tone?: 'crimson') => (
    <span key={saves.tick} className={cx(...pop.map((n) => `pip-pop-${n}`))}>
      <Pips max={max} left={left} label={label} tone={tone} />
    </span>
  );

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
  const conc = useListMotion(concentrating ? [concentrating] : [], (c) => c, BREAK_MS);

  // La Inspiración Heroica: una estrella sobre el medallón, que cae con
  // chispas solo al ganarla en vivo (`fresh`) y sube al gastarla (240 ms).
  const heroic = Boolean(character.combat?.heroicInspiration);
  const star = useListMotion(heroic ? ['star'] : [], (k) => k, 0, undefined, 240);
  // La Inspiración Bárdica: un dado a la vez, en la lista de estados.
  const bardDie = character.combat?.bardicInspirationDie ?? null;
  const bard = useListMotion(bardDie ? [String(bardDie)] : [], (k) => k);
  const shownBard = [...bard.gone, ...(bardDie ? [String(bardDie)] : [])];

  // Los compañeros en juego, del motor. Los que perdieron su forma (`gone`) y
  // los huérfanos son trámite del jugador en su ficha: la Mesa no los muestra.
  const companions = useMemo(
    () => companionsView(character as unknown as CharacterJson, catalog).instances.filter((c) => !c.gone),
    [character, catalog],
  );
  // ponytail: la clave es opción, forma y número de aparición entre iguales
  // (dos Cañones Arcanos). Si se va el primero de dos iguales, se anima la
  // salida del segundo. Sale cuando el motor le dé un id a cada instancia.
  // La clave viaja con la fila: la que sale conserva la suya.
  const keyed = companions.map((c, i) => ({
    c,
    key: `${c.optionId}:${c.creatureId}:${companions.slice(0, i).filter((o) => o.optionId === c.optionId && o.creatureId === c.creatureId).length}`,
  }));
  // Si en la misma lectura se cortó la concentración, los que dependían de
  // ella se rompen a la par de la línea; despedido o destruido, solo salen.
  const comp = useListMotion(
    keyed,
    (k) => k.key,
    conc.removing ? BREAK_MS : 0,
    (k) => k.c.concentration,
  );
  // La franja de la forma, primera de la lista: entra y sale con la opacidad.
  const form = useListMotion(formId ? [formId] : [], (id) => id);
  const shownForm = [...(formId ? [formId] : []), ...form.gone];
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
        {/* El medallón gira con la Forma Salvaje (`.ws-flip`, `index.css`): el
            frente es el personaje y el dorso, la huella sobre oro. */}
        <div className={cx('ws-flip relative size-[54px] shrink-0', formId && 'ws-beast')}>
          <div className="ws-flip-in relative size-full">
            <div className="ws-face ws-front absolute inset-0">
              <Medallion
                name={character.name}
                accent={entry.accent}
                size={54}
                muted={fallen}
                portrait={portrait}
                ring={cantAct || dead ? 'var(--crimson)' : undefined}
              />
            </div>
            <div
              aria-hidden="true"
              className={cx(
                'ws-face ws-back absolute inset-0 flex items-center justify-center rounded-full border-2 bg-gold-soft text-gold',
                cantAct || dead ? 'border-crimson' : 'border-gold',
              )}
            >
              <PawPrint size={26} strokeWidth={1.8} />
            </div>
          </div>
          {cantAct && (
            <>
              <span aria-hidden="true" className="seal-ring absolute inset-0 z-[2] rounded-full border-2 border-crimson" />
              <span
                aria-hidden="true"
                className="seal absolute -right-[3px] -bottom-[3px] z-[2] flex size-[22px] items-center justify-center rounded-full border-2 border-surface bg-crimson text-on-primary"
              >
                <Ban size={12} strokeWidth={3} />
              </span>
            </>
          )}
          {/* Al tercer fallo, en vivo: un anillo carmesí lento sale del medallón. */}
          {(heroic || star.gone.length > 0) && (
            // Espejo del sello: arriba a la derecha, sobre las dos caras.
            <span
              aria-hidden="true"
              className={cx(
                'hero-star absolute -top-[3px] -right-[3px] z-[2] flex size-[22px] items-center justify-center rounded-full border-2 border-surface bg-gold text-on-primary',
                star.fresh.length > 0 && 'fresh',
                star.gone.length > 0 && 'leaving',
              )}
            >
              <Star size={12} fill="currentColor" strokeWidth={0} />
              {SPARKS.map(([dx, dy]) => (
                <span key={`${dx}:${dy}`} className="hero-spark" style={{ '--dx': `${dx}px`, '--dy': `${dy}px` } as CSSProperties} />
              ))}
            </span>
          )}
          {dead && saves.toll && <span aria-hidden="true" className="toll absolute -inset-[2px] z-[2] rounded-full border-2 border-crimson" />}
        </div>
        <div className="min-w-0 flex-1">
          <h2 className={`font-display truncate text-[18px] leading-tight ${fallen ? 'text-on-surface-variant' : 'text-on-surface'}`}>
            {/* El enlace cubre la tarjeta entera (como en el dashboard) y su
                nombre es el del personaje: se lee igual que antes. */}
            <Link href={href} draggable={false} className="after:absolute after:inset-0 after:rounded-[var(--radius-card)] after:content-['']">
              {character.name}
            </Link>
            {heroic && <span className="sr-only">{t.dmHasHeroicInspiration}</span>}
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
              {/* Nunca hay más de una: si ya la tiene, concederla no cambiaría nada. */}
              <DropdownMenuItem
                onSelect={actions.onGrantInspiration}
                disabled={heroic}
                className={heroic ? 'text-text-muted data-[disabled]:opacity-100' : undefined}
              >
                <Sparkles size={15} aria-hidden="true" className={heroic ? undefined : 'text-gold'} />
                <span>
                  {t.dmGrantInspiration}
                  {heroic && <small className="mt-px block text-[12px] text-text-muted">{t.dmInspirationAlready}</small>}
                </span>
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

      {shownForm.length + shownModes.length + shownConc.length + shownBard.length > 0 && (
        <ul className="mt-3 flex flex-col gap-1.5" aria-label={t.dmActiveModes}>
          {shownForm.map((id) => (
            // La misma franja que un estado, con la huella y sin resumen ni ignición.
            <li
              key={id}
              className={cx(
                'mode-strip mode-enter flex min-h-10 items-center gap-2.5 rounded-[var(--radius-nav)] border border-gold bg-gold-soft px-3 py-[7px]',
                form.gone.includes(id) && 'leaving',
              )}
            >
              <PawPrint size={18} aria-hidden="true" className="shrink-0 text-gold" />
              <p className="min-w-0 flex-1 text-[13.5px] leading-[1.3] font-semibold text-gold">
                {t.wsTileTitle(nameOf(catalog.creatures, id) ?? id)}
              </p>
            </li>
          ))}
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
                conc.phase(c),
              )}
            >
              <Zap size={16} aria-hidden="true" className="shrink-0 text-gold" />
              <span className="conc-text min-w-0 truncate">{t.concentrating(nameOf(catalog.spells, c) ?? c)}</span>
            </li>
          ))}
          {shownBard.map((d) => (
            // La misma forma que la concentración: borde dorado, sin relleno.
            <li
              key={d}
              className={cx(
                'mode-enter flex min-h-[34px] min-w-0 items-center gap-2.5 rounded-[var(--radius-nav)] border border-gold px-3 py-[5px] text-[13px] leading-[1.3] text-on-surface',
                bard.gone.includes(d) && 'leaving',
              )}
            >
              <Music size={16} aria-hidden="true" className="shrink-0 text-gold" />
              <span className="min-w-0 truncate">
                {t.bardicInspiration} · <b className="font-bold text-gold tabular-nums">d{d}</b>
              </span>
            </li>
          ))}
        </ul>
      )}

      {sheet && (
        <>
          <div className="mt-3.5 flex items-baseline justify-between gap-2">
            <p className={`min-w-0 truncate text-[10px] tracking-[1.2px] uppercase ${fallen || critical ? 'font-semibold text-crimson' : 'text-text-muted'}`}>
              {dead ? t.dmHpLifeless : fallen ? t.hpLabelFallen : critical ? t.hpLabelCritical : t.hpLabelNormal}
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
          {(fallen || band.gone.length > 0) && (
            <div
              role="group"
              aria-label={t.deathSaves}
              className={cx(
                'death-band mt-2.5 flex min-h-[34px] items-center justify-between gap-3 rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3 py-1.5',
                band.gone.length > 0 && 'leaving',
              )}
            >
              {stable ? (
                // Al tercer éxito en vivo entra con la opacidad, como la banda.
                <DeathStable className="death-band" />
              ) : (
                <>
                  <div className="flex items-center gap-2">
                    <span className="plaque-label">{t.dmDeathSuccessesShort}</span>
                    {pips(saves.popS, 3, successes, t.deathSuccesses(successes))}
                  </div>
                  <div className="flex items-center gap-2">
                    <span className="plaque-label">{t.dmDeathFailuresShort}</span>
                    {pips(saves.popF, 3, failures, t.deathFailures(failures), 'crimson')}
                  </div>
                </>
              )}
            </div>
          )}

          <dl className="mt-3.5 grid grid-cols-4 gap-2">
            {plaque('ac', t.acShort, t.acFull)}
            {plaque('initiative', t.initiativeShort, t.initiative)}
            {plaque('dc', t.dmSpellDcShort, t.spellSaveDc)}
            {plaque('passive', t.dmPassiveShort, t.passivePerception)}
          </dl>
        </>
      )}

      {/* Solo si hay algo: la grilla de la Mesa ya no estira las tarjetas de
          una fila al alto de la mayor, y reservar el lugar no sirve de nada. */}
      {/* Sin vida no hay condiciones que leer. */}
      {shown.length > 0 && !dead && (
        <ul className="mt-3 flex flex-wrap gap-1.5" aria-label={t.conditionsHeading}>
          {shown.map((c) => {
            const leaving = gone.includes(c);
            if (c === 'exhaustion') {
              const level = exhaustion || lastExhaustion;
              return (
                <Pill key={c} as="li" danger className={cx('cond-pill gap-1.5', leaving && 'leaving')}>
                  {t.exhaustion(level)}
                  <span aria-hidden="true" className="inline-flex gap-0.5">
                    {[1, 2, 3, 4, 5, 6].map((i) => (
                      <span key={i} className={`size-[5px] rounded-full border border-current ${i <= level ? 'bg-current' : 'opacity-55'}`} />
                    ))}
                  </span>
                </Pill>
              );
            }
            return <ConditionPill key={c} id={c} tiers={tiers} leaving={leaving} />;
          })}
        </ul>
      )}

      {/* Los compañeros, todos a la vista: no hay pliegue aunque sean tres. */}
      {keyed.length + comp.gone.length > 0 && (
        <ul className="mt-3 flex flex-col gap-1.5 border-t border-hairline pt-3" aria-label={t.compTitle}>
          {[...keyed, ...comp.gone]
            .sort((a, b) => a.c.index - b.c.index)
            .map((k) => (
              <CompanionRow key={k.key} c={k.c} tiers={tiers} phase={comp.phase(k)} />
            ))}
        </ul>
      )}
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
