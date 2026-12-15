import { useId, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import * as CollapsiblePrimitive from '@radix-ui/react-collapsible';
import * as TabsPrimitive from '@radix-ui/react-tabs';
import { ChevronDown, type LucideIcon } from 'lucide-react';
import { Link, navigate } from '../router';
import { cx } from './cx';

/** El aspecto de la tira y de cada pestaña, compartido con las pestañas que no
 *  son URLs (las campañas de la ficha). El filete va pintado de fondo y no como
 *  borde: así el subrayado de la pestaña activa lo tapa sin salirse 1 px de la
 *  tira, que con `overflow-x-auto` se volvía scrolleable en vertical (una barra
 *  fantasma). */
const TAB_RULE = 'bg-[linear-gradient(var(--hairline),var(--hairline))] bg-[length:100%_1px] bg-bottom bg-no-repeat';
export const TAB_LIST = `flex gap-1 overflow-x-auto ${TAB_RULE}`;
export const TAB_TRIGGER =
  'flex shrink-0 items-center gap-2 border-b-2 border-transparent px-3 py-2.5 text-[14px] text-on-surface-variant transition-colors duration-[120ms] ease-out hover:text-on-surface data-[state=active]:border-gold data-[state=active]:font-semibold data-[state=active]:text-gold';

/**
 * Pestañas **enlazables**: cada una es una URL propia (se comparte, se abre en
 * otra pestaña, «atrás» vuelve a la anterior), y además se manejan como
 * pestañas (flechas, Inicio/Fin, `role="tab"` con `aria-selected`), que es lo
 * que Radix Tabs pone. `manual`: mover el foco con las flechas no navega;
 * Enter o Espacio sí. Cambiar de página por solo enfocar sería un tirón.
 *
 * El panel lo dibuja quien llama con `TabPanel`, solo el de la pestaña activa:
 * el resto ni se monta.
 */
export function LinkTabs({
  label,
  value,
  tabs,
  listClassName,
  end,
  children,
}: {
  label: string;
  value: string;
  /** Para ocultar la tira donde otra navegación ya hace de pestañas (el panel
   *  lateral de la ficha desde 900 px). */
  listClassName?: string;
  tabs: { value: string; label: string; href: string; icon?: LucideIcon }[];
  /** Una acción de todo lo que las pestañas recorren (exportar la ficha), al
   *  final de la tira y sobre el mismo filete. Va afuera de la lista: dentro
   *  de un `tablist` solo puede haber pestañas. */
  end?: ReactNode;
  children: ReactNode;
}) {
  const list = (
    <TabsPrimitive.List
      aria-label={label}
      className={cx(TAB_LIST, end ? 'min-w-0 flex-1' : listClassName)}
    >
      {tabs.map(({ value: v, label: l, href, icon: Icon }) => (
        <TabsPrimitive.Trigger key={v} value={v} asChild>
          <Link href={href} className={TAB_TRIGGER}>
            {Icon && <Icon size={16} aria-hidden="true" />}
            {l}
          </Link>
        </TabsPrimitive.Trigger>
      ))}
    </TabsPrimitive.List>
  );
  return (
    <TabsPrimitive.Root
      value={value}
      activationMode="manual"
      onValueChange={(next) => {
        const tab = tabs.find((t) => t.value === next);
        if (tab) navigate(tab.href);
      }}
    >
      {end ? (
        <div className={cx('flex items-center gap-1', TAB_RULE, listClassName)}>
          {list}
          {end}
        </div>
      ) : (
        list
      )}
      {children}
    </TabsPrimitive.Root>
  );
}

export function TabPanel({
  value,
  className = 'pt-4',
  children,
}: {
  value: string;
  className?: string;
  children: ReactNode;
}) {
  return (
    <TabsPrimitive.Content value={value} className={`focus-visible:outline-offset-4 ${className}`}>
      {children}
    </TabsPrimitive.Content>
  );
}

/**
 * El cuerpo de algo que se pliega, que el «Buscar en la página» del navegador
 * encuentra aunque esté cerrado: plegado lleva `hidden="until-found"` y, si la
 * búsqueda cae adentro, el navegador lo muestra y avisa con `beforematch`
 * ([onFound] lo abre). El `Collapsible` de Radix no sirve para esto: desmonta
 * lo cerrado, y Ctrl+F no encontraba un rasgo ni un conjuro plegados. Donde
 * falta `until-found` (Safari) queda un `hidden` común, como antes.
 *
 * Anima con las mismas `.fold-content` de `index.css`: mide el alto en
 * `--radix-collapsible-content-height`, la variable que esas reglas leen, y
 * oculta recién al terminar de plegarse. Al montar y al abrirse por una
 * búsqueda no anima: el navegador ya está llevando la vista al resultado, y un
 * alto que crece lo correría.
 */
export function FoldContent({
  id,
  open,
  onFound,
  className,
  children,
}: {
  id: string;
  open: boolean;
  onFound: () => void;
  className?: string;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDivElement>(null);
  // Lo último que se mostró: anima solo un cambio de verdad, no el montaje
  // (ni el segundo de `StrictMode`) ni la apertura por una búsqueda.
  const shown = useRef<boolean | null>(null);
  const onFoundRef = useRef(onFound);
  useLayoutEffect(() => {
    onFoundRef.current = onFound;
  });

  useLayoutEffect(() => {
    const el = ref.current!;
    const found = () => {
      shown.current = true;
      onFoundRef.current();
    };
    el.addEventListener('beforematch', found);
    return () => el.removeEventListener('beforematch', found);
  }, []);

  useLayoutEffect(() => {
    const el = ref.current!;
    const changed = shown.current !== null && shown.current !== open;
    shown.current = open;
    if (open) el.removeAttribute('hidden');
    if (!changed) {
      delete el.dataset.state;
      if (!open) el.setAttribute('hidden', 'until-found');
      return;
    }
    el.style.setProperty('--radix-collapsible-content-height', `${el.scrollHeight}px`);
    el.dataset.state = open ? 'open' : 'closed';
    if (open) return;
    // `getAnimations` ya ve la animación recién pedida; con «reducir
    // movimiento» dura cero y oculta enseguida.
    let cancelled = false;
    void Promise.all(el.getAnimations().map((a) => a.finished))
      .then(() => !cancelled && el.setAttribute('hidden', 'until-found'))
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [open]);

  return (
    <div ref={ref} id={id} className={cx('fold-content', className)}>
      {children}
    </div>
  );
}

/**
 * Lista de entradas plegables (rasgos, dotes): varias abiertas a la vez, todas
 * cerradas al empezar. El botón, con `aria-expanded`, va dentro de un
 * encabezado de nivel [headingLevel], así que la lista se recorre por títulos.
 */
export function Accordion({
  items,
  headingLevel = 3,
}: {
  items: { id: string; title: ReactNode; meta?: ReactNode; content: ReactNode }[];
  headingLevel?: 3 | 4;
}) {
  return (
    <div className="divide-y divide-hairline">
      {items.map((item) => (
        <AccordionItem key={item.id} item={item} headingLevel={headingLevel} />
      ))}
    </div>
  );
}

function AccordionItem({
  item,
  headingLevel,
}: {
  item: { title: ReactNode; meta?: ReactNode; content: ReactNode };
  headingLevel: 3 | 4;
}) {
  const [open, setOpen] = useState(false);
  const contentId = useId();
  const H = headingLevel === 3 ? 'h3' : 'h4';
  return (
    <div className="py-0.5">
      <H className="flex">
        <button
          type="button"
          aria-expanded={open}
          aria-controls={contentId}
          onClick={() => setOpen(!open)}
          className="group flex w-full items-center gap-2 rounded-[var(--radius-nav)] py-2 text-left"
        >
          <span className="min-w-0 flex-1 font-medium break-words text-on-surface">{item.title}</span>
          {item.meta}
          <ChevronDown
            size={16}
            aria-hidden="true"
            className="shrink-0 text-text-muted transition-transform group-aria-expanded:rotate-180"
          />
        </button>
      </H>
      {/* El margen va adentro: en el cuerpo quedaría fuera del alto que se
          anima y saltaría al final. */}
      <FoldContent
        id={contentId}
        open={open}
        onFound={() => setOpen(true)}
        className="text-[13px] whitespace-pre-line text-on-surface-variant"
      >
        <div className="pb-2.5">{item.content}</div>
      </FoldContent>
    </div>
  );
}

/**
 * Un grupo del panel que se pliega (las campañas terminadas del Modo DM): el
 * rótulo es el botón, con `aria-expanded` de Radix, y lleva la misma voz que
 * el rótulo de un `NavGroup`. [defaultOpen] solo vale al montar: quien la
 * usa cambia la `key` si necesita que vuelva a abrirse.
 */
export function NavCollapsible({
  label,
  defaultOpen = false,
  children,
}: {
  label: string;
  defaultOpen?: boolean;
  children: ReactNode;
}) {
  return (
    <CollapsiblePrimitive.Root defaultOpen={defaultOpen}>
      <CollapsiblePrimitive.Trigger className="group eyebrow flex w-full items-center gap-1 rounded-[var(--radius-nav)] px-3 pt-1 pb-1.5 text-left">
        <span className="min-w-0 flex-1">{label}</span>
        <ChevronDown
          size={14}
          aria-hidden="true"
          className="shrink-0 text-text-muted transition-transform group-data-[state=open]:rotate-180"
        />
      </CollapsiblePrimitive.Trigger>
      <CollapsiblePrimitive.Content className="fold-content">{children}</CollapsiblePrimitive.Content>
    </CollapsiblePrimitive.Root>
  );
}
