import { useId } from 'react';
import { EllipsisVertical } from 'lucide-react';
import { cx } from '../../ui/cx';

export interface PopMenuItem {
  label: string;
  danger?: boolean;
  onSelect: () => void;
}

/** El ⋮ del lienzo: un `popover` del navegador, sin `role="menu"` porque no hay
 *  navegación con flechas. Donde no hay anclaje CSS, queda centrado. */
export function PopMenu({ label, items, className }: { label: string; items: readonly PopMenuItem[]; className: string }) {
  const id = useId();
  return (
    <>
      <button type="button" popoverTarget={id} aria-label={label} className={cx('inline-flex shrink-0 items-center justify-center text-on-surface-variant hover:text-gold', className)}>
        <EllipsisVertical size={18} aria-hidden="true" />
      </button>
      <div
        id={id}
        popover="auto"
        className="card m-auto min-w-[200px] flex-col p-1.5 text-on-surface supports-[position-area:block-end]:inset-auto supports-[position-area:block-end]:m-0 supports-[position-area:block-end]:mt-1 [&:popover-open]:flex [position-area:block-end_span-inline-start] [position-try-fallbacks:flip-block,flip-inline,flip-block_flip-inline]"
      >
        {items.map((item) => (
          <button
            key={item.label}
            type="button"
            onClick={(e) => {
              e.currentTarget.closest<HTMLElement>('[popover]')?.hidePopover();
              item.onSelect();
            }}
            className={cx('flex min-h-10 w-full items-center rounded-[var(--radius-nav)] px-3 text-left text-[14px] hover:bg-gold-soft', item.danger && 'text-crimson')}
          >
            {item.label}
          </button>
        ))}
      </div>
    </>
  );
}
