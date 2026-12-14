// El visor con zoom de las tres vistas. Acerca cambiando el ancho del mapa y no
// con `transform: scale`: así pines y fichas (en px) no crecen, y el arrastre,
// `spotIn` y la niebla (en `cqw`) siguen midiendo bien sin enterarse.
import { useEffect, useLayoutEffect, useRef, useState, type ComponentProps, type MouseEvent, type PointerEvent, type ReactNode } from 'react';
import { Minus, Plus, Scan } from 'lucide-react';
import { useTexts } from '../../i18n/context';
import { cx } from '../../ui/cx';
import type { Spot } from './MapCanvas';

const MIN = 1;
const MAX = 4;
/** Hasta acá sigue siendo un toque: el mismo margen que `useDrag`. */
const SLOP = 4;

/** El aumento (1 = el mapa entero) y el punto del mapa que queda en el centro,
 *  como fracción del mapa. */
interface View {
  z: number;
  cx: number;
  cy: number;
}

const clamp = (v: number, min: number, max: number) => Math.min(Math.max(v, min), max);

/** Dónde empieza el mapa en un eje de [size] px: si no lo llena, centrado; si
 *  lo llena, sin despegarse del borde. */
const axis = (center: number, size: number, map: number) => (map <= size ? (size - map) / 2 : clamp(size / 2 - center * map, size - map, 0));

export interface MapViewportApi {
  z: number;
  centerOn: (spot: Spot, zoom: number) => void;
  /** Un punto del mapa como fracción de la caja visible. */
  toBox: (spot: Spot) => Spot;
}

export function MapViewport({
  aspect,
  initial,
  pannable = true,
  onPinchStart,
  large = false,
  tight = false,
  crosshair = false,
  className,
  children,
  extra,
  after,
  ...rest
}: Omit<ComponentProps<'div'>, 'children'> & {
  aspect: number;
  /** `fill-height`: a lo alto de la caja y pegado a la izquierda. */
  initial: 'fit' | 'fill-height';
  pannable?: boolean;
  onPinchStart?: () => void;
  /** En la mesa: controles más grandes, en la esquina de la pantalla. */
  large?: boolean;
  /** En la ficha del jugador los controles van 2 px más cerca del borde. */
  tight?: boolean;
  crosshair?: boolean;
  children: ReactNode;
  /** Va dentro de la caja, abajo a la izquierda. */
  extra?: (api: MapViewportApi) => ReactNode;
  /** Va fuera de la caja, sin que la recorte. */
  after?: (api: MapViewportApi) => ReactNode;
}) {
  const t = useTexts();
  const ref = useRef<HTMLDivElement>(null);
  const [box, setBox] = useState({ w: 0, h: 0 });
  /** `null` hasta que se toca: el encuadre inicial sigue al tamaño de la caja. */
  const [picked, setView] = useState<View | null>(null);
  const [dragging, setDragging] = useState(false);
  const pointers = useRef(new Map<number, Spot>());
  /** Desde dónde se arrastra; `null` si ese puntero no mueve la vista. */
  const start = useRef<{ x: number; y: number; view: View } | null>(null);
  const dragged = useRef(false);

  useLayoutEffect(() => {
    const el = ref.current!;
    const measure = () => setBox({ w: el.clientWidth, h: el.clientHeight });
    measure();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  const { w, h } = box;
  /** El ancho del mapa entero a la vista. */
  const base = Math.min(w, h * aspect);

  /** El rectángulo del mapa dentro de la caja, con la vista ya acotada. */
  const frame = (view: View) => {
    const mw = base * view.z;
    const mh = mw / aspect;
    const left = axis(view.cx, w, mw);
    const top = axis(view.cy, h, mh);
    return { mw, mh, left, top, view: mw ? { z: view.z, cx: (w / 2 - left) / mw, cy: (h / 2 - top) / mh } : view };
  };
  const bounded = (view: View) => frame({ ...view, z: clamp(view.z, MIN, MAX) }).view;

  const first: View = initial === 'fit' || !base ? { z: 1, cx: 0.5, cy: 0.5 } : bounded({ z: (h * aspect) / base, cx: 0, cy: 0.5 });
  const current = picked ?? first;
  const { mw, mh, left, top } = frame(current);

  /** Lo que está en (ax, ay) de la caja queda en (toX, toY) con [z] de aumento. */
  const zoomed = (from: View, z: number, ax: number, ay: number, toX = ax, toY = ay): View => {
    const before = frame(from);
    const next = clamp(z, MIN, MAX);
    const width = base * next;
    const height = width / aspect;
    const x = toX - ((ax - before.left) / before.mw) * width;
    const y = toY - ((ay - before.top) / before.mh) * height;
    return bounded({ z: next, cx: (w / 2 - x) / width, cy: (h / 2 - y) / height });
  };
  const change = (next: (view: View) => View) => {
    if (base) setView((view) => next(view ?? first));
  };

  /** La posición de la pantalla en px de la caja, sin contar su borde. */
  const local = (clientX: number, clientY: number): Spot => {
    const el = ref.current!;
    const rect = el.getBoundingClientRect();
    return { x: clientX - rect.left - el.clientLeft, y: clientY - rect.top - el.clientTop };
  };

  // Nativo y no `onWheel`: React lo escucha en pasivo y la página se
  // desplazaría junto con el zoom.
  const wheel = useRef<(e: WheelEvent) => void>(() => {});
  wheel.current = (e) => {
    e.preventDefault();
    const at = local(e.clientX, e.clientY);
    change((view) => zoomed(view, view.z * (e.deltaY < 0 ? 1.2 : 1 / 1.2), at.x, at.y));
  };
  useEffect(() => {
    const el = ref.current!;
    const onWheel = (e: WheelEvent) => wheel.current(e);
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => el.removeEventListener('wheel', onWheel);
  }, []);

  const down = (e: PointerEvent<HTMLDivElement>) => {
    if (e.button !== 0) return;
    pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const alone = pointers.current.size === 1;
    if (alone) dragged.current = false;
    // ponytail: un pellizco que arranca justo sobre un pin arrastrable también
    // lo mueve; si molesta, `useDrag` tiene que soltarlo al segundo dedo.
    else onPinchStart?.();
    start.current = alone && pannable && !(e.target as Element).closest('button') ? { x: e.clientX, y: e.clientY, view: current } : null;
  };

  const move = (e: PointerEvent<HTMLDivElement>) => {
    const before = pointers.current.get(e.pointerId);
    if (!before) return;
    // Un mouse que se soltó afuera sin captura no avisa: se ve acá.
    if (e.pointerType === 'mouse' && e.buttons === 0) return up(e);
    const now = { x: e.clientX, y: e.clientY };
    const other = [...pointers.current].find(([id]) => id !== e.pointerId)?.[1];
    pointers.current.set(e.pointerId, now);
    if (other) {
      // Pellizco: el punto que estaba entre los dos dedos los sigue.
      const spread = Math.hypot(before.x - other.x, before.y - other.y);
      if (!spread) return;
      const factor = Math.hypot(now.x - other.x, now.y - other.y) / spread;
      const from = local((before.x + other.x) / 2, (before.y + other.y) / 2);
      const to = local((now.x + other.x) / 2, (now.y + other.y) / 2);
      dragged.current = true;
      change((view) => zoomed(view, view.z * factor, from.x, from.y, to.x, to.y));
      return;
    }
    const origin = start.current;
    if (!origin || !mw) return;
    const dx = now.x - origin.x;
    const dy = now.y - origin.y;
    if (!dragging && Math.hypot(dx, dy) <= SLOP) return;
    if (!dragging) {
      // Recién acá: capturar al apretar le robaría el clic al mapa.
      e.currentTarget.setPointerCapture(e.pointerId);
      setDragging(true);
    }
    dragged.current = true;
    change(() => bounded({ z: origin.view.z, cx: origin.view.cx - dx / mw, cy: origin.view.cy - dy / mh }));
  };

  function up(e: PointerEvent) {
    pointers.current.delete(e.pointerId);
    start.current = null;
    setDragging(false);
  }

  const api: MapViewportApi = {
    z: current.z,
    centerOn: (spot, zoom) => change(() => bounded({ z: zoom, cx: spot.x, cy: spot.y })),
    toBox: (spot) => (w && h ? { x: (left + spot.x * mw) / w, y: (top + spot.y * mh) / h } : spot),
  };

  const step = (factor: number) => change((view) => zoomed(view, view.z * factor, w / 2, h / 2));
  const button = cx(
    'flex items-center justify-center text-on-surface enabled:hover:bg-gold-soft disabled:cursor-default disabled:text-text-muted/50',
    large ? 'size-12' : 'size-11',
  );
  const icon = large ? 20 : 18;
  const minned = current.z <= MIN + 0.001;

  return (
    <div className="relative">
      <div
        {...rest}
        ref={ref}
        className={cx(
          // `clip` y no `hidden`: con `hidden`, el foco de un pin fuera de la
          // vista desplaza la caja por su cuenta y el encuadre queda corrido.
          'relative touch-none overflow-clip',
          crosshair ? 'cursor-crosshair' : pannable && !large && (dragging ? 'cursor-grabbing' : 'cursor-grab'),
          className,
        )}
        data-map-view
        // Con el teclado se llega a pines que quedaron fuera: la vista los trae.
        onFocus={(e) => {
          if (!e.target.matches(':focus-visible')) return;
          const pin = e.target.getBoundingClientRect();
          const seen = e.currentTarget.getBoundingClientRect();
          if (pin.left >= seen.left && pin.right <= seen.right && pin.top >= seen.top && pin.bottom <= seen.bottom) return;
          const dx = (pin.left + pin.right - seen.left - seen.right) / 2;
          const dy = (pin.top + pin.bottom - seen.top - seen.bottom) / 2;
          change((view) => bounded({ z: view.z, cx: view.cx + dx / mw, cy: view.cy + dy / mh }));
        }}
        onPointerDownCapture={down}
        onPointerMove={move}
        onPointerUp={up}
        onPointerCancel={up}
        // El navegador manda un clic al soltar: después de arrastrar no es un
        // toque. `detail` 0 es el teclado, que nunca se descarta.
        onClickCapture={(e: MouseEvent) => {
          if (!dragged.current || e.detail === 0) return;
          dragged.current = false;
          e.preventDefault();
          e.stopPropagation();
        }}
      >
        <div className="absolute" style={base ? { left, top, width: mw } : { left: 0, top: 0, width: '100%' }}>
          {children}
        </div>
        {extra?.(api)}
        <div
          role="group"
          aria-label={t.mapZoom}
          className={cx(
            'flex flex-col divide-y divide-hairline overflow-hidden rounded-[var(--radius-card)] border border-hairline bg-surface',
            large ? 'fixed right-5 bottom-5 opacity-85' : cx('absolute', tight ? 'right-2.5 bottom-2.5' : 'right-3 bottom-3'),
          )}
        >
          <button type="button" aria-label={t.mapZoomIn} disabled={current.z >= MAX - 0.001} onClick={() => step(1.5)} className={button}>
            <Plus size={icon} aria-hidden="true" />
          </button>
          <button type="button" aria-label={t.mapZoomOut} disabled={minned} onClick={() => step(1 / 1.5)} className={button}>
            <Minus size={icon} aria-hidden="true" />
          </button>
          <button type="button" aria-label={t.mapFit} title={t.mapFit} disabled={minned} onClick={() => change(() => ({ z: 1, cx: 0.5, cy: 0.5 }))} className={button}>
            <Scan size={icon} aria-hidden="true" />
          </button>
        </div>
      </div>
      {after?.(api)}
    </div>
  );
}
