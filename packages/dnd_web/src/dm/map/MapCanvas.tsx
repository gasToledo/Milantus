import { useLayoutEffect, useRef, useState, type ComponentProps, type CSSProperties, type MouseEvent, type PointerEvent } from 'react';
import { MapPin } from 'lucide-react';
import type { MapPing } from '../../api/campaignMap';
import type { CampaignMapDoc, CampaignMapPlace, PlaceState } from '../../engine';
import { useTexts } from '../../i18n/context';
import { cx } from '../../ui/cx';
import { Medallion } from '../../ui/Medallion';
import { useDrag } from './useDrag';

/** Un personaje ubicable: su nombre y el color de su clase. */
export interface MapMember {
  id: string;
  name: string;
  color: string;
  /** La dirección con su encuadre, como la de `memberPortrait`. */
  portrait: string | null;
}

export const initials = (name: string): string =>
  name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((word) => Array.from(word)[0]!.toUpperCase())
    .join('');

export type Spot = { x: number; y: number };

const clamp01 = (v: number) => Math.min(Math.max(v, 0), 1);

/** El punto de la pantalla, como fracción del mapa dibujado en [box]. */
export function spotIn(box: DOMRect, clientX: number, clientY: number): Spot {
  return { x: clamp01((clientX - box.left) / box.width), y: clamp01((clientY - box.top) / box.height) };
}

const at = (x: number, y: number): CSSProperties => ({ left: `${x * 100}%`, top: `${y * 100}%` });

// Lo que otro movió se desliza hasta su lugar nuevo. Lo que se tiene agarrado
// no: tiene que seguir al puntero sin retraso.
const SLIDE = 'motion-safe:[transition:left_220ms_ease-in-out,top_220ms_ease-in-out,translate_120ms,scale_120ms]';
const HELD = 'z-10 motion-safe:[transition:translate_120ms,scale_120ms] motion-safe:scale-108';

/** Los lugares que acaban de aparecer, y los que se fueron y todavía se están
 *  desvaneciendo. Los de la primera vez no cuentan: abrir el mapa no anima. */
function usePresence(places: CampaignMapPlace[]) {
  const [state, setState] = useState({ places, entered: [] as string[], left: [] as CampaignMapPlace[] });
  if (state.places !== places) {
    const before = new Set(state.places.map((p) => p.id));
    const now = new Set(places.map((p) => p.id));
    setState({
      places,
      entered: [...state.entered, ...places.filter((p) => !before.has(p.id)).map((p) => p.id)],
      left: [...state.left, ...state.places].filter((p) => !now.has(p.id)),
    });
  }
  return {
    entered: new Set(state.entered),
    left: state.left,
    done: (id: string) =>
      setState((s) => ({ ...s, entered: s.entered.filter((e) => e !== id), left: s.left.filter((p) => p.id !== id) })),
  };
}

/**
 * El mapa dibujado: imagen, niebla, lugares y personajes. No sabe quién lo
 * mira: el DM lo usa con la niebla translúcida y pines que se tocan, y la mesa
 * con la niebla opaca. Las reglas (qué se ve) ya vienen resueltas en [map].
 */
export function MapCanvas({
  map,
  image,
  members,
  translucent = false,
  large = false,
  tokenSize = 38,
  ping,
  states,
  selectedPlace,
  selectedMember,
  onPlace,
  onMember,
  onPlaceDrop,
  onMemberDrop,
  following,
  className,
  style,
  children,
  ...rest
}: Omit<ComponentProps<'div'>, 'children'> & {
  map: CampaignMapDoc;
  image: string;
  members: readonly MapMember[];
  /** El DM ve a través de la niebla. */
  translucent?: boolean;
  /** Pines y fichas más grandes, para leer de lejos. */
  large?: boolean;
  /** El diámetro de las fichas; [large] manda 50. */
  tokenSize?: number;
  /** El punto que el DM está señalando. */
  ping?: MapPing | null;
  /** El estado de cada lugar, para decirlo en el nombre del pin. */
  states?: Record<string, PlaceState>;
  selectedPlace?: string | null;
  selectedMember?: string | null;
  /** Sin esto, los pines no son botones y el toque pasa al mapa. */
  onPlace?: (id: string) => void;
  onMember?: (id: string) => void;
  /** Con esto los pines se arrastran. */
  onPlaceDrop?: (id: string, spot: Spot) => void;
  onMemberDrop?: (id: string, spot: Spot) => void;
  /** El lugar que está siguiendo al puntero desde afuera («Mover en el mapa»). */
  following?: string;
  children?: ComponentProps<'div'>['children'];
}) {
  const t = useTexts();
  const size = large ? 50 : tokenSize;
  const tap = (fn: () => void) => (e: MouseEvent) => {
    e.stopPropagation();
    fn();
  };
  const presence = usePresence(map.places);
  const drag = useDrag();
  /** Lo que se está arrastrando. Al soltar guarda en `dropped` el mapa de ese
   *  momento y sigue mandando hasta que llega el nuevo: la caché avisa un
   *  instante después, y sin esto el pin volvería atrás y se deslizaría. */
  const [held, setHeld] = useState<{ key: string; spot: Spot; dropped?: CampaignMapDoc } | null>(null);
  const live = held && (!held.dropped || held.dropped === map) ? held : null;
  const grab = (key: string, from: Spot, onDrop: (spot: Spot) => void) => {
    // Se suma lo que se corrió el puntero a donde estaba: así no pega un salto
    // según de dónde se lo agarró.
    const spot = (e: PointerEvent, dx: number, dy: number): Spot => {
      const box = e.currentTarget.parentElement!.getBoundingClientRect();
      return { x: clamp01(from.x + dx / box.width), y: clamp01(from.y + dy / box.height) };
    };
    return drag({
      move: (e, dx, dy) => setHeld({ key, spot: spot(e, dx, dy) }),
      drop: (e, dx, dy) => {
        const to = spot(e, dx, dy);
        setHeld({ key, spot: to, dropped: map });
        onDrop(to);
      },
      cancel: () => setHeld(null),
    });
  };
  return (
    <div
      {...rest}
      className={cx('relative isolate w-full overflow-hidden bg-plaque select-none [container-type:inline-size]', className)}
      style={{ aspectRatio: map.aspect, ...style }}
    >
      <img src={image} alt={t.mapImageAlt} draggable={false} className="absolute inset-0 h-full w-full" />
      {/* La del DM cambia al instante, porque pinta en vivo. */}
      {translucent ? <Fog fog={map.fog} translucent /> : <ClearingFog fog={map.fog} />}
      {[...map.places, ...presence.left].map((place) => {
        const leaving = presence.left.includes(place);
        const key = `place:${place.id}`;
        const lifted = live?.key === key && !live.dropped;
        const spot = live?.key === key ? live.spot : place;
        const body = (
          <>
            <span
              className={cx(
                'flex items-center justify-center rounded-full border-[1.5px]',
                large ? 'size-10' : 'size-[34px]',
                place.hidden ? 'border-dashed border-text-muted bg-plaque text-text-muted' : 'border-gold bg-gold-soft text-gold',
                selectedPlace === place.id && 'outline-2 outline-offset-[3px] outline-[var(--gold-light)]',
              )}
            >
              <MapPin size={large ? 18 : 16} aria-hidden="true" />
            </span>
            <span
              className={cx(
                'rounded-[var(--radius-pill)] border border-hairline bg-surface whitespace-nowrap',
                large ? 'px-2.5 py-[3px] text-[14px]' : 'px-2 py-[3px] text-[12px]',
                place.hidden ? 'text-on-surface-variant' : 'text-on-surface',
              )}
            >
              {place.name}
            </span>
          </>
        );
        const shared = cx(
          'absolute -translate-x-1/2 -translate-y-full flex-col items-center gap-1',
          lifted ? cx(HELD, 'motion-safe:-translate-y-[calc(100%+2px)]') : following !== place.id && SLIDE,
        );
        if (leaving) {
          // Sin animaciones no se ve ni un instante.
          return (
            <div
              key={place.id}
              aria-hidden="true"
              className={cx(shared, 'pointer-events-none hidden motion-safe:flex motion-safe:animate-[list-card-out_150ms_ease-in_both]')}
              style={at(place.x, place.y)}
              onAnimationEnd={() => presence.done(place.id)}
            >
              {body}
            </div>
          );
        }
        const common = {
          className: cx(shared, 'flex', presence.entered.has(place.id) && 'motion-safe:animate-[list-card-in_180ms_ease-out_both]'),
          style: at(spot.x, spot.y),
          onAnimationEnd: () => presence.done(place.id),
        };
        return onPlace ? (
          <button
            key={place.id}
            type="button"
            data-place={place.id}
            aria-label={t.mapPlaceAria(place.name, states?.[place.id] ?? 'visible')}
            onClick={tap(() => onPlace(place.id))}
            {...(onPlaceDrop && grab(key, place, (to) => onPlaceDrop(place.id, to)))}
            {...common}
            className={cx(common.className, 'min-h-11 min-w-11', onPlaceDrop ? 'cursor-grab touch-none' : 'cursor-pointer')}
          >
            {body}
          </button>
        ) : (
          <div key={place.id} {...common}>
            {body}
          </div>
        );
      })}
      {members.map((member) => {
        const stored = map.tokens[member.id];
        if (!stored) return null;
        const key = `member:${member.id}`;
        const lifted = live?.key === key && !live.dropped;
        const spot = live?.key === key ? live.spot : stored;
        const props = {
          title: member.name,
          'aria-label': member.name,
          className: cx(
            'absolute flex -translate-x-1/2 -translate-y-1/2 rounded-full',
            selectedMember === member.id && 'outline-2 outline-offset-2 outline-[var(--gold-light)]',
            lifted ? cx(HELD, 'motion-safe:-translate-y-[calc(50%+2px)]') : SLIDE,
            onMemberDrop && 'cursor-grab touch-none',
          ),
          style: at(spot.x, spot.y),
        };
        const face = (
          <Medallion
            name={member.name}
            accent={member.color}
            size={size}
            portrait={member.portrait}
            initials={initials(member.name)}
            initialsSize={large ? 15 : undefined}
            border={large ? 3 : 2.5}
          />
        );
        return onMember ? (
          <button
            key={member.id}
            type="button"
            {...props}
            onClick={tap(() => onMember(member.id))}
            {...(onMemberDrop && grab(key, stored, (to) => onMemberDrop(member.id, to)))}
          >
            {face}
          </button>
        ) : (
          <span key={member.id} role="img" {...props}>
            {face}
          </span>
        );
      })}
      {ping && <Pulse key={ping.id} ping={ping} compact={size < 38} />}
      {children}
    </div>
  );
}

/** Dos aros que se abren y un punto. Sin movimiento queda un aro quieto. */
function Pulse({ ping, compact }: { ping: MapPing; compact: boolean }) {
  const centered = 'absolute -translate-x-1/2 -translate-y-1/2 rounded-full';
  const ring = cx(centered, 'border-[3px] border-[var(--gold-light)]', compact ? 'size-[84px]' : 'size-[110px]');
  const moving = 'motion-safe:animate-[map-ping_1.6s_ease-out_infinite_backwards]';
  return (
    <div aria-hidden="true" data-map-ping className="pointer-events-none absolute inset-0 z-20">
      <span className={cx(ring, moving, 'motion-reduce:scale-55 motion-reduce:opacity-90')} style={at(ping.x, ping.y)} />
      <span className={cx(ring, moving, 'motion-reduce:hidden')} style={{ ...at(ping.x, ping.y), animationDelay: '0.8s' }} />
      {/* El anillo es del color de la niebla, que es oscura en los dos temas. */}
      <span
        data-theme-preview="dark"
        className={cx(centered, 'bg-[var(--gold-light)] ring-[3px] ring-plaque', compact ? 'size-3' : 'size-3.5')}
        style={at(ping.x, ping.y)}
      />
    </div>
  );
}

/** Celdas de margen alrededor de la grilla, repitiendo las del borde: sin ellas
 *  el difuminado dejaría ver la imagen en la orilla de un mapa tapado. */
const BLEED = 4;

/** La niebla opaca. Cuando cambia, la anterior queda encima y se desvanece:
 *  lo destapado se aclara de a poco. Sin animaciones, cambia de una. */
function ClearingFog({ fog }: { fog: CampaignMapDoc['fog'] }) {
  const [state, setState] = useState<{ fog: CampaignMapDoc['fog']; old?: CampaignMapDoc['fog'] }>({ fog });
  if (state.fog.bits !== fog.bits) setState({ fog, old: state.fog });
  return (
    <>
      <Fog fog={fog} />
      {state.old && (
        <Fog
          key={state.old.bits}
          fog={state.old}
          className="opacity-0 motion-safe:transition-opacity motion-safe:duration-300 motion-safe:starting:opacity-100"
          onTransitionEnd={() => setState({ fog: state.fog })}
        />
      )}
    </>
  );
}

/** La niebla, un píxel por celda de la grilla, estirada al tamaño del mapa y
 *  difuminada (1,4 % del ancho, como el lienzo aprobado). */
function Fog({
  fog,
  translucent = false,
  className,
  onTransitionEnd,
}: {
  fog: CampaignMapDoc['fog'];
  translucent?: boolean;
  className?: string;
  onTransitionEnd?: () => void;
}) {
  const ref = useRef<HTMLCanvasElement>(null);
  const { cols, rows, bits } = fog;
  const width = cols + BLEED * 2;
  const height = rows + BLEED * 2;
  // Antes de pintar la pantalla: si no, se vería un cuadro sin niebla.
  useLayoutEffect(() => {
    const canvas = ref.current;
    const context = canvas?.getContext('2d');
    if (!canvas || !context) return;
    const bytes = atob(bits);
    context.clearRect(0, 0, width, height);
    context.fillStyle = getComputedStyle(canvas).color;
    const clamp = (value: number, max: number) => Math.min(Math.max(value, 0), max - 1);
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const i = clamp(y - BLEED, rows) * cols + clamp(x - BLEED, cols);
        if (bytes.charCodeAt(i >> 3) & (1 << (i & 7))) context.fillRect(x, y, 1, 1);
      }
    }
  }, [bits, cols, rows, width, height]);
  return (
    <canvas
      ref={ref}
      width={width}
      height={height}
      aria-hidden="true"
      // La niebla es oscura también en el tema claro: este atributo le da al
      // elemento los tokens del oscuro (`index.css`).
      data-theme-preview="dark"
      className={cx('pointer-events-none absolute max-w-none text-plaque blur-[1.4cqw]', translucent && 'opacity-[0.62]', className)}
      onTransitionEnd={onTransitionEnd}
      style={{
        left: `${(-BLEED / cols) * 100}%`,
        top: `${(-BLEED / rows) * 100}%`,
        width: `${(width / cols) * 100}%`,
        height: `${(height / rows) * 100}%`,
      }}
    />
  );
}
