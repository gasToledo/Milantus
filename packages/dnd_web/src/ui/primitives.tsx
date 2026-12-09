// Las primitivas de Radix UI con el estilo del sistema, en un solo lugar. Radix
// es «headless»: trae el comportamiento accesible (foco, teclado, roles ARIA,
// portales) y nada de estilo, así que el lenguaje visual sigue siendo el de
// Milantus y no el de un kit. Acá solo se les pone la placa, el filete y los
// colores de los tokens; quien las usa no repite esas clases.
//
// Lo que no se importa no entra al bundle (Vite descarta los módulos de Radix
// que nadie usa), así que tener la pieza lista no cuesta nada hasta usarla.
import type { ComponentProps, CSSProperties, ReactNode } from 'react';
import * as DropdownMenuPrimitive from '@radix-ui/react-dropdown-menu';
import * as PopoverPrimitive from '@radix-ui/react-popover';
import * as ScrollAreaPrimitive from '@radix-ui/react-scroll-area';
import * as SelectPrimitive from '@radix-ui/react-select';
import * as SwitchPrimitive from '@radix-ui/react-switch';
import * as ToastPrimitive from '@radix-ui/react-toast';
import * as TooltipPrimitive from '@radix-ui/react-tooltip';
import { Check, ChevronDown, ChevronRight, CircleAlert, CircleCheck, Info, X, type LucideIcon } from 'lucide-react';
import { useTexts } from '../i18n/context';
import { cx } from './cx';

/** Placa flotante: la misma superficie que una tarjeta. Sin sombra: lo que la
 *  separa del fondo es el filete. */
const FLOATING = 'card z-50 p-1 text-[14px] text-on-surface';

// ── Tooltip ────────────────────────────────────────────────────────────────

export const TooltipProvider = TooltipPrimitive.Provider;

/**
 * Explicación corta al pasar el mouse **o** al enfocar con el teclado. No
 * reemplaza el nombre accesible: un botón de solo ícono lleva su
 * `aria-label` igual; el tooltip es para quien ve.
 */
export function Tooltip({ content, children }: { content: ReactNode; children: ReactNode }) {
  return (
    <TooltipPrimitive.Root>
      <TooltipPrimitive.Trigger asChild>{children}</TooltipPrimitive.Trigger>
      <TooltipPrimitive.Portal>
        <TooltipPrimitive.Content
          sideOffset={6}
          className="z-50 max-w-[260px] rounded-[var(--radius-nav)] border border-hairline bg-plaque px-2.5 py-1.5 text-[12px] text-on-surface"
        >
          {content}
        </TooltipPrimitive.Content>
      </TooltipPrimitive.Portal>
    </TooltipPrimitive.Root>
  );
}

// ── DropdownMenu ───────────────────────────────────────────────────────────

export const DropdownMenu = DropdownMenuPrimitive.Root;
export const DropdownMenuTrigger = DropdownMenuPrimitive.Trigger;

export function DropdownMenuContent(props: ComponentProps<typeof DropdownMenuPrimitive.Content>) {
  return (
    <DropdownMenuPrimitive.Portal>
      <DropdownMenuPrimitive.Content sideOffset={6} {...props} className={cx(FLOATING, 'menu-pop min-w-[180px]', props.className)} />
    </DropdownMenuPrimitive.Portal>
  );
}

const ITEM =
  'flex cursor-pointer items-center gap-2 rounded-[var(--radius-nav)] px-2.5 py-2 outline-none data-[highlighted]:bg-plaque data-[disabled]:opacity-50';

export function DropdownMenuItem(props: ComponentProps<typeof DropdownMenuPrimitive.Item>) {
  return <DropdownMenuPrimitive.Item {...props} className={cx(ITEM, props.className)} />;
}

/** Opción que se enciende y se apaga sin cerrar nada más que el menú: el tilde
 *  dorado dice si está marcada, y Radix la anuncia como `menuitemcheckbox`. */
export function DropdownMenuCheckboxItem({
  children,
  ...props
}: ComponentProps<typeof DropdownMenuPrimitive.CheckboxItem>) {
  return (
    <DropdownMenuPrimitive.CheckboxItem {...props} className={cx(ITEM, 'pr-8', props.className)}>
      {children}
      <DropdownMenuPrimitive.ItemIndicator className="ml-auto text-gold">
        <Check size={16} aria-hidden="true" />
      </DropdownMenuPrimitive.ItemIndicator>
    </DropdownMenuPrimitive.CheckboxItem>
  );
}

export const DropdownMenuRadioGroup = DropdownMenuPrimitive.RadioGroup;

/** Opción de un grupo excluyente: el tilde dorado dice cuál está elegida,
 *  y Radix lo anuncia como `menuitemradio` con `aria-checked`. */
export function DropdownMenuRadioItem({
  children,
  ...props
}: ComponentProps<typeof DropdownMenuPrimitive.RadioItem>) {
  return (
    <DropdownMenuPrimitive.RadioItem {...props} className={cx(ITEM, 'pr-8', props.className)}>
      {children}
      <DropdownMenuPrimitive.ItemIndicator className="ml-auto text-gold">
        <Check size={16} aria-hidden="true" />
      </DropdownMenuPrimitive.ItemIndicator>
    </DropdownMenuPrimitive.RadioItem>
  );
}

/** Un submenú («Mover a»): el disparador lleva la flecha y el contenido, la
 *  misma placa que el menú. Radix maneja el teclado (→ abre, ← vuelve). */
export const DropdownMenuSub = DropdownMenuPrimitive.Sub;

export function DropdownMenuSubTrigger({ children, ...props }: ComponentProps<typeof DropdownMenuPrimitive.SubTrigger>) {
  return (
    <DropdownMenuPrimitive.SubTrigger {...props} className={cx(ITEM, 'data-[state=open]:bg-plaque data-[state=open]:text-gold', props.className)}>
      {children}
      <ChevronRight size={14} aria-hidden="true" className="ml-auto" />
    </DropdownMenuPrimitive.SubTrigger>
  );
}

export function DropdownMenuSubContent(props: ComponentProps<typeof DropdownMenuPrimitive.SubContent>) {
  return (
    <DropdownMenuPrimitive.Portal>
      <DropdownMenuPrimitive.SubContent sideOffset={4} {...props} className={cx(FLOATING, 'menu-pop min-w-[200px]', props.className)} />
    </DropdownMenuPrimitive.Portal>
  );
}

export function DropdownMenuSeparator(props: ComponentProps<typeof DropdownMenuPrimitive.Separator>) {
  return <DropdownMenuPrimitive.Separator {...props} className={cx('mx-1.5 my-1 h-px bg-hairline', props.className)} />;
}

export function DropdownMenuLabel(props: ComponentProps<typeof DropdownMenuPrimitive.Label>) {
  return <DropdownMenuPrimitive.Label {...props} className={cx('eyebrow px-2.5 pt-1.5 pb-1', props.className)} />;
}

// ── Popover ────────────────────────────────────────────────────────────────

export const Popover = PopoverPrimitive.Root;
export const PopoverTrigger = PopoverPrimitive.Trigger;

export function PopoverContent(props: ComponentProps<typeof PopoverPrimitive.Content>) {
  return (
    <PopoverPrimitive.Portal>
      <PopoverPrimitive.Content
        sideOffset={6}
        collisionPadding={16}
        {...props}
        className={cx(FLOATING, 'float-pop max-w-[min(360px,calc(100vw-32px))] p-3', props.className)}
      />
    </PopoverPrimitive.Portal>
  );
}

// ── Select ─────────────────────────────────────────────────────────────────

/** Selección única con su rótulo visible (no un placeholder: el rótulo no
 *  desaparece al elegir). */
export function Select({
  label,
  value,
  onValueChange,
  options,
  className,
  labelAbove,
  disabled,
  onOpen,
  placeholder,
}: {
  label: string;
  value: string;
  onValueChange: (value: string) => void;
  /** Se llama al abrir el menú (los formularios del Homebrew explican lo que se toca). */
  onOpen?: () => void;
  options: { value: string; label: string }[];
  /** Sobre el botón: un formulario lo estira a todo el ancho. */
  className?: string;
  /** El rótulo visible lo pone quien lo usa (arriba, como en un campo de
   *  formulario): el botón no lo repite adentro, pero el `aria-label` queda. */
  labelAbove?: boolean;
  /** Apagado mientras una acción en curso no admite cambios. */
  disabled?: boolean;
  /** Lo que se ve con `value` vacío (nada elegido todavía). */
  placeholder?: string;
}) {
  return (
    <SelectPrimitive.Root value={value} onValueChange={onValueChange} disabled={disabled} onOpenChange={onOpen && ((o) => o && onOpen())}>
      <SelectPrimitive.Trigger
        aria-label={label}
        className={cx('plaque inline-flex min-h-9 items-center gap-2 rounded-[var(--radius-nav)] px-3 text-[13px] text-on-surface disabled:opacity-40', className)}
      >
        <span className="flex items-center gap-2">
          {!labelAbove && <span className="text-text-muted">{label}:</span>}
          <SelectPrimitive.Value placeholder={placeholder} />
        </span>
        <SelectPrimitive.Icon>
          <ChevronDown size={16} aria-hidden="true" className="text-text-muted" />
        </SelectPrimitive.Icon>
      </SelectPrimitive.Trigger>
      <SelectPrimitive.Portal>
        {/* Con una lista larga (los 26 tipos de efecto, los conjuros del catálogo)
            el menú se pasaba del borde y lo de abajo no se alcanzaba: el tope es
            el alto libre de la ventana, y el Viewport de Radix scrollea. */}
        <SelectPrimitive.Content
          position="popper"
          sideOffset={6}
          className={cx(FLOATING, 'float-pop max-h-[min(var(--radix-select-content-available-height),22rem)]')}
        >
          <SelectPrimitive.Viewport>
            {options.map((o) => (
              <SelectPrimitive.Item key={o.value} value={o.value} className={cx(ITEM, 'pr-8')}>
                <SelectPrimitive.ItemText>{o.label}</SelectPrimitive.ItemText>
                <SelectPrimitive.ItemIndicator className="ml-auto text-gold">
                  <Check size={16} aria-hidden="true" />
                </SelectPrimitive.ItemIndicator>
              </SelectPrimitive.Item>
            ))}
          </SelectPrimitive.Viewport>
        </SelectPrimitive.Content>
      </SelectPrimitive.Portal>
    </SelectPrimitive.Root>
  );
}

// ── Switch ─────────────────────────────────────────────────────────────────

/** Interruptor con su rótulo al lado, que también lo activa. Encendido es
 *  oro; el pulgar se mueve, así que el estado no depende solo del color. */
export function Switch({
  id,
  label,
  checked,
  onCheckedChange,
  disabled = false,
  labelledBy,
}: {
  id: string;
  label: string;
  checked: boolean;
  onCheckedChange: (checked: boolean) => void;
  disabled?: boolean;
  /** El id de un rótulo que ya dibuja quien lo usa (una fila de Ajustes):
   *  el interruptor no repite su `<label>` y lo nombra por `aria-labelledby`. */
  labelledBy?: string;
}) {
  return (
    <span className={`inline-flex items-center gap-2.5 ${disabled ? 'opacity-60' : ''}`}>
      <SwitchPrimitive.Root
        id={id}
        aria-labelledby={labelledBy}
        checked={checked}
        onCheckedChange={onCheckedChange}
        disabled={disabled}
        className="relative h-6 w-11 shrink-0 rounded-[var(--radius-pill)] border border-hairline bg-plaque data-[state=checked]:border-gold data-[state=checked]:bg-gold-soft"
      >
        <SwitchPrimitive.Thumb className="block h-[18px] w-[18px] translate-x-[2px] rounded-full bg-text-muted transition-transform data-[state=checked]:translate-x-[22px] data-[state=checked]:bg-gold" />
      </SwitchPrimitive.Root>
      {!labelledBy && (
        <label htmlFor={id} className="text-[14px] text-on-surface">
          {label}
        </label>
      )}
    </span>
  );
}

// ── ScrollArea ─────────────────────────────────────────────────────────────

/** Zona con scroll propio y barra fina del sistema (la del navegador, en
 *  tema oscuro, es un bloque gris que rompe el panel).
 *
 *  Sin alto fijo del contenedor (un trasfondo que crece hasta un tope), el
 *  tope va en [viewportClassName]: es el viewport el que scrollea. Con [label]
 *  la zona se puede enfocar con el teclado para scrollearla, y tiene nombre. */
export function ScrollArea({
  children,
  className,
  viewportClassName,
  label,
  type = 'hover',
}: {
  children: ReactNode;
  className?: string;
  viewportClassName?: string;
  label?: string;
  /** `auto`: la barra se ve siempre que haya algo más que leer. */
  type?: 'hover' | 'auto';
}) {
  return (
    <ScrollAreaPrimitive.Root type={type} className={cx('min-h-0 overflow-hidden', className)}>
      <ScrollAreaPrimitive.Viewport
        className={cx('h-full w-full [&>div]:!block', viewportClassName, label && 'focus-visible:outline-2 focus-visible:outline-gold')}
        {...(label ? { tabIndex: 0, role: 'region', 'aria-label': label } : {})}
      >
        {children}
      </ScrollAreaPrimitive.Viewport>
      <ScrollAreaPrimitive.Scrollbar orientation="vertical" className="flex w-1.5 touch-none p-px select-none">
        <ScrollAreaPrimitive.Thumb className="relative flex-1 rounded-full bg-hairline" />
      </ScrollAreaPrimitive.Scrollbar>
    </ScrollAreaPrimitive.Root>
  );
}

// ── Toast ──────────────────────────────────────────────────────────────────

export type ToastTone = 'info' | 'success' | 'error';

const TOAST_ICON = { info: Info, success: CircleCheck, error: CircleAlert } as const;
/** El tono del ícono de un aviso de la cola: `muted` para lo que solo informa. */
export const ICON_TONE = { gold: 'text-gold', verdant: 'text-verdant', muted: 'text-on-surface-variant' } as const;
export type IconTone = keyof typeof ICON_TONE;
const TOAST_COLOR = { info: 'text-gold', success: 'text-verdant', error: 'text-crimson' } as const;
/** Las duraciones de `showAppMessage`: el error se lee con más calma. Todas se
 *  cierran solas, pero ninguna sin X: el aviso se puede descartar antes. */
const TOAST_MS = { info: 3000, success: 3000, error: 6000 } as const;

export const ToastProvider = ToastPrimitive.Provider;

/** El lugar fijo de los avisos, abajo y a lo ancho en teléfono. */
export function ToastViewport() {
  return (
    <ToastPrimitive.Viewport className="fixed right-4 bottom-4 z-50 flex w-[min(380px,calc(100vw-32px))] flex-col gap-2 outline-none" />
  );
}

/** Un aviso (`showAppMessage`): ícono, color **y** texto, los tres; Radix lo
 *  anuncia como región viva. [action] es el «Deshacer» de `onUndo`: con él
 *  dura lo que un error, para que dé tiempo a tocarlo. [duration] gana sobre
 *  ese cálculo (los avisos de la cola, que se leen con calma). **Lleva siempre
 *  la X** para descartarlo sin esperar: un aviso que solo se cierra solo tapa
 *  lo que hay debajo. */
export function Toast({
  tone,
  message,
  open,
  onOpenChange,
  action,
  duration,
  icon,
  iconTone = 'gold',
  progress,
}: {
  tone: ToastTone;
  message: string;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  action?: { label: string; onSelect: () => void };
  duration?: number;
  /** El ícono de lo que pasó, en un cuadro de 30 px: reemplaza al del tono
   *  (los avisos de la cola, `events/messages.ts`). */
  icon?: LucideIcon;
  iconTone?: IconTone;
  /** Una barra al pie que se vacía en lo que dura el aviso; con el puntero
   *  encima se frena, igual que el cierre. Sin animaciones no se dibuja. */
  progress?: boolean;
}) {
  const t = useTexts();
  const Icon = TOAST_ICON[tone];
  const ms = duration ?? (action ? TOAST_MS.error : TOAST_MS[tone]);
  const Custom = icon;
  return (
    <ToastPrimitive.Root
      open={open}
      onOpenChange={onOpenChange}
      duration={ms}
      className={cx('card toast-root overflow-hidden', progress && 'notice-in')}
    >
      <div className={cx('flex gap-2.5 px-4 py-3', Custom ? 'items-start' : 'items-center')}>
        {Custom ? (
          <span aria-hidden="true" className="inline-flex size-[30px] shrink-0 items-center justify-center rounded-[9px] bg-plaque">
            <Custom size={16} className={ICON_TONE[iconTone]} />
          </span>
        ) : (
          <Icon size={20} aria-hidden="true" className={cx('shrink-0', TOAST_COLOR[tone])} />
        )}
        <ToastPrimitive.Description className={cx('min-w-0 flex-1 text-[14px] text-on-surface', Custom && 'pt-1 leading-[1.45]')}>
          {message}
        </ToastPrimitive.Description>
        {action && (
          <ToastPrimitive.Action
            altText={action.label}
            onClick={action.onSelect}
            className="shrink-0 rounded-[var(--radius-nav)] px-2 py-1 text-[14px] font-semibold text-gold hover:bg-plaque"
          >
            {action.label}
          </ToastPrimitive.Action>
        )}
        <ToastPrimitive.Close
          aria-label={t.closeNotice}
          title={t.closeNotice}
          className={cx(
            'inline-flex shrink-0 items-center justify-center rounded-[var(--radius-nav)] text-text-muted hover:bg-plaque',
            Custom ? '-my-0.5 -mr-1.5 size-[30px]' : '-my-1 -mr-2 size-8',
          )}
        >
          <X size={16} aria-hidden="true" />
        </ToastPrimitive.Close>
      </div>
      {progress && <div aria-hidden="true" className="toast-bar" style={{ '--toast-ms': `${ms}ms` } as CSSProperties} />}
    </ToastPrimitive.Root>
  );
}
