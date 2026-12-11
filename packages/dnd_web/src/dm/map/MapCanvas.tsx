import { useEffect, useRef, type ComponentProps, type CSSProperties, type MouseEvent } from 'react';
import { MapPin } from 'lucide-react';
import type { CampaignMapDoc, PlaceState } from '../../engine';
import { useTexts } from '../../i18n/context';
import { cx } from '../../ui/cx';

/** Un personaje ubicable: su nombre y el color de su clase. */
export interface MapMember {
  id: string;
  name: string;
  color: string;
}

export const initials = (name: string): string =>
  name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((word) => Array.from(word)[0]!.toUpperCase())
    .join('');

const at = (x: number, y: number): CSSProperties => ({ left: `${x * 100}%`, top: `${y * 100}%` });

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
  states,
  selectedPlace,
  selectedMember,
  onPlace,
  onMember,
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
  /** El estado de cada lugar, para decirlo en el nombre del pin. */
  states?: Record<string, PlaceState>;
  selectedPlace?: string | null;
  selectedMember?: string | null;
  /** Sin esto, los pines no son botones y el toque pasa al mapa. */
  onPlace?: (id: string) => void;
  onMember?: (id: string) => void;
  children?: ComponentProps<'div'>['children'];
}) {
  const t = useTexts();
  const tap = (fn: () => void) => (e: MouseEvent) => {
    e.stopPropagation();
    fn();
  };
  return (
    <div
      {...rest}
      className={cx('relative isolate w-full overflow-hidden bg-plaque select-none [container-type:inline-size]', className)}
      style={{ aspectRatio: map.aspect, ...style }}
    >
      <img src={image} alt={t.mapImageAlt} draggable={false} className="absolute inset-0 h-full w-full" />
      <Fog fog={map.fog} translucent={translucent} />
      {map.places.map((place) => {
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
        const shared = 'absolute flex -translate-x-1/2 -translate-y-full flex-col items-center gap-1';
        return onPlace ? (
          <button
            key={place.id}
            type="button"
            data-place={place.id}
            aria-label={t.mapPlaceAria(place.name, states?.[place.id] ?? 'visible')}
            onClick={tap(() => onPlace(place.id))}
            className={cx(shared, 'min-h-11 min-w-11 cursor-pointer')}
            style={at(place.x, place.y)}
          >
            {body}
          </button>
        ) : (
          <div key={place.id} className={shared} style={at(place.x, place.y)}>
            {body}
          </div>
        );
      })}
      {members.map((member) => {
        const spot = map.tokens[member.id];
        if (!spot) return null;
        const props = {
          title: member.name,
          'aria-label': member.name,
          className: cx(
            'absolute flex -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border-[2.5px] bg-surface font-bold text-on-surface',
            large ? 'size-11 text-[14px]' : 'size-[34px] text-[11px]',
            selectedMember === member.id && 'outline-2 outline-offset-2 outline-[var(--gold-light)]',
          ),
          style: { ...at(spot.x, spot.y), borderColor: member.color },
        };
        return onMember ? (
          <button key={member.id} type="button" {...props} onClick={tap(() => onMember(member.id))}>
            {initials(member.name)}
          </button>
        ) : (
          <span key={member.id} role="img" {...props}>
            {initials(member.name)}
          </span>
        );
      })}
      {children}
    </div>
  );
}

/** Celdas de margen alrededor de la grilla, repitiendo las del borde: sin ellas
 *  el difuminado dejaría ver la imagen en la orilla de un mapa tapado. */
const BLEED = 4;

/** La niebla, un píxel por celda de la grilla, estirada al tamaño del mapa y
 *  difuminada (1,4 % del ancho, como el lienzo aprobado). */
function Fog({ fog, translucent }: { fog: CampaignMapDoc['fog']; translucent: boolean }) {
  const ref = useRef<HTMLCanvasElement>(null);
  const { cols, rows, bits } = fog;
  const width = cols + BLEED * 2;
  const height = rows + BLEED * 2;
  useEffect(() => {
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
      className={cx('pointer-events-none absolute max-w-none text-plaque blur-[1.4cqw]', translucent && 'opacity-[0.62]')}
      style={{
        left: `${(-BLEED / cols) * 100}%`,
        top: `${(-BLEED / rows) * 100}%`,
        width: `${(width / cols) * 100}%`,
        height: `${(height / rows) * 100}%`,
      }}
    />
  );
}
