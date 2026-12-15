import { useEffect, useRef, type ReactNode } from 'react';
import * as Dialog from '@radix-ui/react-dialog';
import type { LucideIcon } from 'lucide-react';
import { cx } from './cx';

/** Una celda de la barra de acciones. `primary` va en negrita y es el verbo
 *  de la acción; `tone` solo para el camino irreversible o la salida
 *  esperada (`diseno-web.md` §8, «Color de las acciones»). */
export interface DialogAction {
  label: string;
  onSelect?: () => void;
  primary?: boolean;
  tone?: 'gold' | 'crimson' | 'verdant';
  /** Cerrar al tocarla (por defecto sí: «Cancelar», «Entendido»). */
  closes?: boolean;
  /** Apagada: «Comprar» cuando la bolsa no alcanza. */
  disabled?: boolean;
}

type CloseWatcherLike = { onclose: (() => void) | null; destroy(): void };

/**
 * Cierra lo abierto con el «atrás» del sistema (el gesto o el botón de
 * Android). Un diálogo de Radix no lo escucha, y como cada pestaña es una URL,
 * «atrás» cambiaba de pantalla con el diálogo abierto y se perdía lo escrito.
 * `CloseWatcher` existe en Chrome y Edge; donde falta, todo queda como antes.
 *
 * `Esc` también es un pedido de cierre, pero de ese se encarga Radix (sabe si
 * lo tiene que cerrar primero un menú o un selector de adentro): el vigía lo
 * ignora, así nadie recibe el cierre dos veces.
 */
export function useCloseWatcher(open: boolean, close: () => void) {
  const closeRef = useRef(close);
  useEffect(() => {
    closeRef.current = close;
  });
  useEffect(() => {
    const Watcher = (window as { CloseWatcher?: new () => CloseWatcherLike }).CloseWatcher;
    if (!open || !Watcher) return;
    const watcher = new Watcher();
    // El pedido de cierre llega en la misma tarea que el `keydown`: el
    // `setTimeout` borra la marca recién después.
    let escape = false;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      escape = true;
      setTimeout(() => (escape = false));
    };
    document.addEventListener('keydown', onKeyDown, true);
    watcher.onclose = () => {
      if (!escape) closeRef.current();
    };
    return () => {
      document.removeEventListener('keydown', onKeyDown, true);
      watcher.destroy();
    };
  }, [open]);
}

const TONE: Record<NonNullable<DialogAction['tone']>, string> = {
  gold: 'text-gold',
  crimson: 'text-crimson',
  verdant: 'text-verdant',
};

/**
 * El molde de diálogo (`AppDialog`): una placa del sistema —`surface`, filete,
 * radio 12, sin elevación— sobre un velo que separa por oscurecimiento. Radix
 * pone el foco atrapado, `Esc` para cerrar, `aria-modal` y el título como
 * nombre accesible. Ancho de lectura 480 por defecto (560 si el cuerpo es una
 * ficha y no prosa); el cuerpo scrollea solo y la barra de acciones —celdas de
 * 48 px sobre la placa, separadas por filete— queda fija al pie.
 */
export function AppDialog({
  open,
  onOpenChange,
  title,
  icon: Icon,
  iconClassName = 'text-gold',
  description,
  children,
  actions,
  width = 480,
  bare = false,
  sheet = false,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  icon?: LucideIcon;
  iconClassName?: string;
  /** Lo que va bajo el título, fijo, y el lector anuncia al abrir; si no hay,
   *  no se inventa. */
  description?: ReactNode;
  children?: ReactNode;
  actions: DialogAction[];
  width?: number;
  /** Sin cabecera propia: el cuerpo dibuja su título (el tutorial lleva el
   *  medallón arriba). El título queda solo para el lector de pantalla. */
  bare?: boolean;
  /** En pantallas angostas, hoja pegada abajo y a todo el ancho; en anchas
   *  sigue centrado. */
  sheet?: boolean;
}) {
  useCloseWatcher(open, () => onOpenChange(false));
  return (
    <Dialog.Root open={open} onOpenChange={onOpenChange}>
      <Dialog.Portal>
        <Dialog.Overlay className="pop-overlay fixed inset-0 z-40 bg-scrim" />
        <Dialog.Content
          className={cx(
            'pop-dialog card fixed top-1/2 left-1/2 z-50 flex max-h-[min(85vh,720px)] w-[calc(100vw-32px)] -translate-x-1/2 -translate-y-1/2 flex-col overflow-hidden',
            // El `!` del ancho le gana al `maxWidth` en línea.
            sheet &&
              'max-sm:top-auto max-sm:bottom-0 max-sm:left-0 max-sm:w-full max-sm:max-w-none! max-sm:translate-x-0 max-sm:translate-y-0 max-sm:rounded-b-none max-sm:border-x-0 max-sm:border-b-0',
          )}
          style={{ maxWidth: width }}
        >
          {bare ? (
            <Dialog.Title className="sr-only">{title}</Dialog.Title>
          ) : (
            <div className="flex items-center gap-2.5 px-5 pt-5">
              {Icon && <Icon size={20} aria-hidden="true" className={cx('shrink-0', iconClassName)} />}
              <Dialog.Title className="font-display text-[20px] text-on-surface">{title}</Dialog.Title>
            </div>
          )}
          {description ? (
            // En un `div`: el detalle de un ataque pone más de una línea.
            <Dialog.Description asChild>
              <div className="px-5 pt-2 text-on-surface-variant">{description}</div>
            </Dialog.Description>
          ) : (
            // Sin descripción, Radix avisa en consola; se declara a propósito.
            <Dialog.Description className="sr-only">{title}</Dialog.Description>
          )}
          <div className={cx('min-h-0 flex-1 overflow-y-auto px-5 py-4', bare && 'px-6 pt-6 pb-5')}>{children}</div>
          <div className="flex border-t border-hairline bg-plaque">
            {actions.map((a, i) => {
              const cell = (
                <button
                  type="button"
                  onClick={a.onSelect}
                  disabled={a.disabled}
                  className={cx(
                    'min-h-12 flex-1 px-3 text-[14px] hover:bg-surface disabled:pointer-events-none disabled:opacity-40',
                    i > 0 && 'border-l border-hairline',
                    a.primary && 'font-bold',
                    a.tone ? TONE[a.tone] : a.primary ? 'text-gold' : 'text-on-surface',
                  )}
                >
                  {a.label}
                </button>
              );
              return a.closes === false ? (
                <span key={a.label} className="contents">
                  {cell}
                </span>
              ) : (
                <Dialog.Close key={a.label} asChild>
                  {cell}
                </Dialog.Close>
              );
            })}
          </div>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
