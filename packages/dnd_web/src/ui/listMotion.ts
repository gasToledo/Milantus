import { useEffect, useState } from 'react';
import { prefersReducedMotion } from './motion';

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
export function useListMotion<T>(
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
