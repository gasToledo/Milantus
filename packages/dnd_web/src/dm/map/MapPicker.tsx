import { useId } from 'react';
import { ChevronDown } from 'lucide-react';
import type { CampaignMapSummary } from '../../api/campaignMap';
import { useTexts } from '../../i18n/context';
import { cx } from '../../ui/cx';

const ITEM = 'flex min-h-10 w-full items-center gap-2.5 rounded-[var(--radius-nav)] px-3 text-left text-[14px] hover:bg-gold-soft';

/** El selector al lado del título: qué mapa se está editando. Un `popover` sin
 *  `role="menu"`, como `PopMenu`. */
export function MapPicker({
  maps,
  current,
  onPick,
  onNew,
}: {
  maps: readonly CampaignMapSummary[];
  current: CampaignMapSummary;
  onPick: (id: string) => void;
  onNew: () => void;
}) {
  const t = useTexts();
  const id = useId();
  const close = () => document.getElementById(id)?.hidePopover();
  return (
    <>
      <button
        type="button"
        popoverTarget={id}
        aria-label={t.mapPickerAria(current.name)}
        data-action="map-picker"
        className="flex h-9 max-w-full items-center gap-2 rounded-[var(--radius-pill)] border border-hairline pr-2.5 pl-3.5 text-[14px] text-on-surface hover:border-gold"
      >
        <span className="truncate">{current.name}</span>
        <ChevronDown size={16} aria-hidden="true" className="shrink-0" />
      </button>
      <div
        id={id}
        popover="auto"
        className="card m-auto max-w-[calc(100vw-32px)] min-w-[260px] flex-col p-1.5 text-on-surface supports-[position-area:block-end]:inset-auto supports-[position-area:block-end]:m-0 supports-[position-area:block-end]:mt-1 [&:popover-open]:flex [position-area:block-end_span-inline-start] [position-try-fallbacks:flip-block,flip-inline,flip-block_flip-inline]"
      >
        {maps.map((m) => (
          <button
            key={m.id}
            type="button"
            aria-current={m.id === current.id}
            onClick={() => {
              close();
              onPick(m.id);
            }}
            className={cx(ITEM, m.id === current.id && 'bg-gold-soft')}
          >
            <span aria-hidden="true" className="w-4 shrink-0 text-gold">
              {m.id === current.id && '✓'}
            </span>
            <span className="min-w-0 flex-1 break-words">{m.name}</span>
            {m.shared && <span className="shrink-0 rounded-[var(--radius-pill)] bg-gold-soft px-2 py-0.5 text-[12px] text-gold">{t.mapOnTable}</span>}
          </button>
        ))}
        <div className="mx-1 my-1.5 h-px bg-hairline" />
        <button
          type="button"
          onClick={() => {
            close();
            onNew();
          }}
          className={cx(ITEM, 'text-gold')}
        >
          <span aria-hidden="true" className="w-4 shrink-0 text-[18px] leading-none">
            +
          </span>
          {t.mapNew}
        </button>
      </div>
    </>
  );
}
