import type { CSSProperties, ReactNode } from 'react';
import { Info, Minus, Plus, type LucideIcon } from 'lucide-react';
import { cx } from './cx';
import { Tooltip } from './primitives';

// Las piezas que muestran números de la ficha. Ninguna calcula nada: reciben
// el valor ya resuelto por el motor (`computeSheet`) y solo deciden cómo se ve
// y cómo lo anuncia un lector de pantalla.

/** Una placa que se toca (abre un desglose, elige un archivo): el mismo aviso
 *  que las tarjetas que se tocan, el borde dorado al pasar y hundirse 1 px al
 *  apretarla. Sin fondo distinto: la placa ya es el fondo hundido. */
export const PLAQUE_BUTTON = 'cursor-pointer transition duration-[120ms] ease-out hover:border-gold motion-safe:active:translate-y-px';

/** Rótulo de sección en mayúsculas espaciadas (`Eyebrow`). */
export function Eyebrow({ children, className }: { children: ReactNode; className?: string }) {
  return <p className={cx('eyebrow', className)}>{children}</p>;
}

/**
 * Placa de la **banda táctica**: ícono y rótulo arriba, la cifra grande en
 * sans negrita con cifras tabulares (se compara con la de al lado), y todo
 * **centrado**. A la izquierda, una placa ancha con «−1» quedaba casi vacía
 * (se ajustó en el lienzo de diseño). `suffix` es la
 * unidad atenuada («pies», «/ 24»), en la misma línea y sobre la misma base
 * que la cifra; `footer` va abajo a todo el ancho (la barra de PG) y
 * `caption`, debajo de él (el porcentaje). Es un par `dt`/`dd`: va adentro de
 * un `<dl>`, que arma la grilla (`.tactical-band` en `index.css`).
 *
 * Con `onClick` toda la placa es un `button` (la Iniciativa abre su
 * desglose) y el rótulo lleva un ícono `Info` que lo anuncia. Pierde el par
 * `dt`/`dd` —un botón no es hijo válido de `dl`—, y el botón ya se anuncia
 * con rótulo y valor.
 *
 * Con [accent] (el color de la esquina de arriba) el borde se tiñe, en diagonal
 * hasta [accent2] (el de abajo), y [ornament] se dibuja detrás del texto;
 * `still` deja el adorno quieto en su estado final. Sin [accent] la placa es
 * la de siempre.
 */
export function StatTile({
  id,
  icon: Icon,
  label,
  value,
  suffix,
  valueClassName = 'text-on-surface',
  caption,
  footer,
  onClick,
  ornament,
  accent,
  accent2,
  still = false,
}: {
  id: string;
  icon?: LucideIcon;
  label: string;
  value: ReactNode;
  suffix?: ReactNode;
  valueClassName?: string;
  caption?: ReactNode;
  footer?: ReactNode;
  onClick?: () => void;
  ornament?: ReactNode;
  accent?: string | null;
  accent2?: string | null;
  still?: boolean;
}) {
  const Root = onClick ? 'button' : 'div';
  const Label = onClick ? 'span' : 'dt';
  const Body = onClick ? 'span' : 'dd';
  return (
    <Root
      {...(onClick ? { type: 'button' as const, onClick } : {})}
      className={cx(
        'plaque flex min-h-[96px] min-w-0 flex-col items-center px-4 py-3.5 text-center',
        onClick && PLAQUE_BUTTON,
        accent && 'orn-tile',
        still && 'orn-still',
      )}
      style={accent ? ({ '--class-accent': accent, '--class-accent-2': accent2 ?? accent } as CSSProperties) : undefined}
      data-stat={id}
    >
      {accent && ornament}
      <Label className="flex max-w-full items-center justify-center gap-1.5 text-[11px] tracking-[1.1px] text-text-muted uppercase">
        {Icon && <Icon size={14} aria-hidden="true" className="shrink-0 text-gold" />}
        <span className="truncate">{label}</span>
        {onClick && <Info size={13} aria-hidden="true" className="shrink-0" />}
      </Label>
      <Body className="flex w-full min-w-0 flex-1 flex-col">
        <span className="flex flex-1 items-center justify-center pt-2">
          <span className="leading-none whitespace-nowrap">
            <span className={cx('num text-[30px]', valueClassName)} data-field="value">
              {value}
            </span>
            {suffix && <span className="text-[14px] text-text-muted"> {suffix}</span>}
          </span>
        </span>
        {footer && <div className="w-full pt-2.5">{footer}</div>}
        {caption && <span className="mt-1 text-[11px] text-text-muted tabular-nums">{caption}</span>}
      </Body>
    </Root>
  );
}

/**
 * Rótulo en mayúsculas y valor en Georgia sobre la placa, centrado
 * (`StatPlaque`): las tiras cortas dentro de una tarjeta (CD, ataque de
 * conjuro). `dense` para tarjetas apretadas. Par `dt`/`dd`.
 */
export function StatPlaque({
  id,
  label,
  value,
  dense = false,
  valueClassName = 'text-gold',
  className,
  style,
  changed = false,
}: {
  id?: string;
  /** Texto, o un nodo cuando el rótulo visible es una abreviatura y el lector
   *  necesita la palabra completa. */
  label: ReactNode;
  value: ReactNode;
  dense?: boolean;
  valueClassName?: string;
  /** Para animar la placa desde afuera (la presentación al crear). */
  className?: string;
  style?: CSSProperties;
  /** Borde dorado: el valor no es el de siempre (la bestia de la Forma
   *  Salvaje, en la Mesa). Quien lo usa dice el porqué en el rótulo. */
  changed?: boolean;
}) {
  return (
    <div
      className={cx(
        'plaque flex min-w-0 flex-col items-center text-center transition-[border-color] duration-[180ms] ease-out',
        dense ? 'px-2 py-1.5' : 'px-3 py-2.5',
        changed && 'border-gold',
        className,
      )}
      style={style}
      data-stat={id}
    >
      <dt className={cx('text-text-muted uppercase', dense ? 'text-[8.5px] tracking-[0.5px]' : 'text-[10px] tracking-[1.2px]')}>
        {label}
      </dt>
      <dd
        className={cx('font-display mt-1 leading-none tabular-nums', dense ? 'text-[16px]' : 'text-[24px]', valueClassName)}
        data-field="value"
      >
        {value}
      </dd>
    </div>
  );
}

/**
 * La CA dentro de la silueta de un escudo, con filete dorado de 1.5 px. **Solo
 * para CA**, y solo donde la CA es el tema (Defensa): en la banda táctica va
 * una placa común. `label` es lo que anuncia el lector («Clase de armadura
 * 18»), porque el escudo solo no dice qué número es.
 */
export function ShieldBadge({ value, label, height = 64 }: { value: number; label: string; height?: number }) {
  const k = height / 52;
  return (
    <span role="img" aria-label={label} className="relative inline-flex shrink-0 items-center justify-center" style={{ width: height * 0.86, height }}>
      <svg viewBox="0 0 44 52" width="100%" height="100%" aria-hidden="true" className="absolute inset-0">
        <path
          d="M22 1.5 L41.5 8 V24 C41.5 37 33 46 22 50.5 C11 46 2.5 37 2.5 24 V8 Z"
          fill="var(--plaque)"
          stroke="var(--gold)"
          strokeWidth="1.5"
          strokeLinejoin="round"
        />
      </svg>
      <span className="font-display relative -mt-[6%] text-gold tabular-nums" style={{ fontSize: 20 * k }}>
        {value}
      </span>
    </span>
  );
}

/** El rótulo de una sección de lectura (rasgos, acciones) con un filete que
 *  corre hasta el borde del bloque, como las secciones de un bloque de
 *  estadísticas del libro. Lo comparten el Códice y el perfil de criatura. */
export function SectionHeading({ children }: { children: ReactNode }) {
  return (
    <h3 className="mb-1.5 flex items-center gap-3">
      <span className="eyebrow shrink-0">{children}</span>
      <span aria-hidden="true" className="h-px flex-1 bg-hairline" />
    </h3>
  );
}

/** El ancho de cada bloque de una ficha de lectura (Códice, perfil de
 *  criatura): uno solo, para que filetes y placas terminen en el mismo borde. */
export const READ_BLOCK = 'max-w-[760px]';
/** El largo de línea de la prosa de lectura, sin palabras sueltas al final.
 *  Nunca dentro de una tarjeta: ahí el texto va a todo el ancho (lo cuida el lint). */
export const READ_PROSE = 'max-w-[68ch] text-pretty';

/** Regla ornamental: filete con un rombo dorado de 7 px al centro. Decorativa:
 *  el lector la ignora. */
/** [className] es su margen y reemplaza al de 18 px: `cx` no resuelve
 *  conflictos, y con las dos clases manda el orden del CSS de Tailwind, no el
 *  del atributo (el `my-0` de las cabeceras perdía y quedaba un hueco).
 *  Con [accent] (el color de la ficha) el rombo lo toma en vez del oro. */
export function SectionRule({ className, accent }: { className?: string; accent?: string | null }) {
  return (
    <div aria-hidden="true" className={cx(className ?? 'my-[18px]', 'flex items-center gap-2')}>
      <span className="h-px flex-1 bg-hairline" />
      <span
        className={cx('h-[7px] w-[7px] rotate-45', accent ? 'orn-mark' : 'bg-gold')}
        style={accent ? ({ '--class-accent': accent } as CSSProperties) : undefined}
      />
      <span className="h-px flex-1 bg-hairline" />
    </div>
  );
}

/** Cápsula de radio 20 (`GoldPill`). `highlighted={false}` la vuelve neutra:
 *  el oro es información y no se gasta en lo que no la lleva. `danger` es el
 *  carmesí, solo para un estado que le pasa mal a alguien (envenenado). */
export function Pill({
  children,
  highlighted = true,
  danger = false,
  solid = false,
  as: Tag = 'span',
  className,
}: {
  children: ReactNode;
  highlighted?: boolean;
  danger?: boolean;
  /** Solo con `danger`: rellena de carmesí, para lo más grave (un jugador
   *  que no puede actuar, en la Mesa). */
  solid?: boolean;
  as?: 'span' | 'li';
  className?: string;
}) {
  return (
    <Tag
      className={cx(
        'inline-flex items-center gap-1 rounded-[var(--radius-pill)] border px-[9px] py-[2px] text-[11px]',
        danger
          ? solid
            ? 'border-crimson bg-crimson font-medium text-on-primary'
            : 'border-crimson text-crimson'
          : highlighted
            ? 'border-hairline bg-gold-soft text-gold'
            : 'border-hairline bg-plaque text-on-surface-variant',
        className,
      )}
    >
      {children}
    </Tag>
  );
}

/**
 * Usos restantes (`UsagePips`): llenos en oro, gastados atenuados. El color
 * no alcanza solo, así que `label` dice la cuenta («Canalizar divinidad: 1 de
 * 2») y los puntos quedan ocultos al lector.
 */
export function Pips({
  max,
  left,
  label,
  tone = 'gold',
}: {
  max: number;
  left: number;
  label: string;
  /** `crimson` solo para lo que cuenta en contra (los fallos de muerte). */
  tone?: 'gold' | 'crimson';
}) {
  return (
    <span role="img" aria-label={label} className="flex flex-wrap justify-end gap-1">
      {Array.from({ length: max }, (_, i) => (
        <span
          key={i}
          aria-hidden="true"
          className={cx(
            // Marcar o gastar uno se ve: el color cambia en 160 ms.
            'h-3 w-3 rounded-full border transition-colors duration-[160ms] ease-out',
            i >= left
              ? 'border-text-muted bg-transparent'
              : tone === 'crimson'
                ? 'border-crimson bg-crimson'
                : 'border-gold bg-gold',
          )}
        />
      ))}
    </span>
  );
}

/**
 * Barra fina de progreso (`ThinBar`): la de los PG. Es un `meter` con su
 * `aria-label`, `aria-valuenow` y el texto del valor: así el lector la lee
 * aunque la cifra de al lado no esté. Recorre el tramo al cambiar (220 ms,
 * apagado si el sistema pide menos movimiento).
 *
 * Con [temp] (PG temporales) la barra mide máximo + temporales y suma un tramo
 * dorado después de los PG, como la fila del Combate del DM.
 */
export function ThinBar({
  value,
  max,
  label,
  valueText,
  colorClassName = 'bg-gold',
  height = 5,
  temp = 0,
  trackClassName = 'bg-hairline',
}: {
  value: number;
  max: number;
  label: string;
  valueText?: string;
  colorClassName?: string;
  height?: number;
  temp?: number;
  /** El riel: `bg-surface` sobre una placa, donde el `hairline` no se ve
   *  (la fila de un compañero en la Mesa). */
  trackClassName?: string;
}) {
  const total = max + Math.max(0, temp);
  const share = (n: number) => (total <= 0 ? 0 : Math.min(1, Math.max(0, n / total)));
  const ratio = share(value);
  return (
    <div
      role="meter"
      aria-label={label}
      aria-valuemin={0}
      aria-valuemax={max}
      aria-valuenow={Math.max(0, Math.min(value, max))}
      aria-valuetext={valueText}
      className={cx('flex w-full overflow-hidden', trackClassName)}
      style={{ height, borderRadius: height / 2 }}
    >
      <div className={cx('thin-bar-fill h-full', colorClassName)} style={{ width: `${ratio * 100}%`, borderRadius: height / 2 }} />
      {/* Siempre montado (en cero sin temporales): así crece y se achica con la
          misma transición que los PG, en vez de aparecer de golpe. */}
      <div className="temp-stripes thin-bar-fill ml-px h-full" style={{ width: `${share(temp) * 100}%`, borderRadius: height / 2 }} />
    </div>
  );
}

/** El color de los PG según cuánto queda: verde con
 *  más de la mitad, oro hasta un cuarto, carmesí debajo. */
export const HP_CRITICAL_RATIO = 0.25;
export function hpTone(ratio: number): { bar: string; text: string } {
  if (ratio > 0.5) return { bar: 'bg-verdant', text: 'text-verdant' };
  if (ratio > HP_CRITICAL_RATIO) return { bar: 'bg-gold', text: 'text-gold' };
  return { bar: 'bg-crimson', text: 'text-crimson' };
}

/**
 * Gastar y recuperar un uso: dos botones de
 * ícono con su rótulo para el lector y su tooltip. Sin `onSpend` u
 * `onRecover` el botón queda deshabilitado (no quedan usos, o no hay nada
 * gastado): no desaparece, para que la fila no salte.
 */
export function SpendRecoverButtons({
  spendLabel,
  recoverLabel,
  onSpend,
  onRecover,
}: {
  spendLabel: string;
  recoverLabel: string;
  onSpend?: () => void;
  onRecover?: () => void;
}) {
  const button = (label: string, Icon: typeof Minus, onClick?: () => void) => (
    <Tooltip content={label}>
      <button
        type="button"
        aria-label={label}
        disabled={!onClick}
        onClick={onClick}
        className="flex h-8 w-8 items-center justify-center rounded-[var(--radius-nav)] text-on-surface-variant hover:bg-plaque hover:text-gold disabled:pointer-events-none disabled:opacity-40"
      >
        <Icon size={16} aria-hidden="true" />
      </button>
    </Tooltip>
  );
  return (
    <span className="flex shrink-0 items-center" data-controls="spend-recover">
      {button(spendLabel, Minus, onSpend)}
      {button(recoverLabel, Plus, onRecover)}
    </span>
  );
}
