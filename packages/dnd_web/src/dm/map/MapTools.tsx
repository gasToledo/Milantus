// El panel lateral de cada herramienta y la tarjeta del lugar tocado.
import { useState } from 'react';
import { createPortal } from 'react-dom';
import { MapPin, X } from 'lucide-react';
import { scenarioImageHref, type Scenario } from '../../api/scenarios';
import type { CampaignMapDoc, CampaignMapPlace, MapAction, PlaceState } from '../../engine';
import { useTexts } from '../../i18n/context';
import { AppDialog } from '../../ui/AppDialog';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { SectionRule } from '../../ui/data';
import { Medallion } from '../../ui/Medallion';
import { initials, type MapMember } from './MapCanvas';
import { PopMenu } from './PopMenu';
import { useDrag } from './useDrag';

const PANEL_TITLE = 'font-display px-1.5 pb-1 text-[18px] text-on-surface';
const SECTION = 'eyebrow px-1.5 pt-2.5 pb-1';

export function PlacesPanel({
  map,
  states,
  selected,
  onSelect,
  onMove,
  onEdit,
  onOpenScenario,
  onAdd,
}: {
  map: CampaignMapDoc;
  states: Record<string, PlaceState>;
  selected: string | null;
  onSelect: (id: string) => void;
  onMove: (id: string) => void;
  onEdit: (action: MapAction) => void;
  /** `undefined` si el lugar no tiene escenario o se borró. */
  onOpenScenario: (place: CampaignMapPlace) => (() => void) | undefined;
  onAdd: () => void;
}) {
  const t = useTexts();
  // Qué lugar va en cada grupo lo dice el motor.
  const groups = (
    [
      ['visible', t.mapGroupVisible],
      ['fogged', t.mapGroupFogged],
      ['hidden', t.mapGroupHidden],
    ] as const
  )
    .map(([state, label]) => ({ state, label, places: map.places.filter((p) => states[p.id] === state) }))
    .filter((g) => g.places.length > 0);
  return (
    <>
      <h2 className={PANEL_TITLE}>{t.mapPlaces}</h2>
      {groups.map((group) => (
        <div key={group.state} data-place-group={group.state}>
          <h3 className={SECTION}>{group.label(group.places.length)}</h3>
          <ul>
            {group.places.map((place) => {
              const openScenario = onOpenScenario(place);
              return (
                <li key={place.id} className={cx('flex items-center rounded-[var(--radius-nav)] hover:bg-gold-soft', selected === place.id && 'bg-gold-soft')}>
                  <button
                    type="button"
                    onClick={() => onSelect(place.id)}
                    className="flex min-h-11 min-w-0 flex-1 items-center gap-2.5 px-1.5 text-left text-[14px] text-on-surface"
                  >
                    <span
                      aria-hidden="true"
                      className={cx(
                        'size-2.5 shrink-0 rounded-full',
                        group.state === 'visible' && 'bg-gold',
                        group.state === 'fogged' && 'border-[1.5px] border-gold',
                        group.state === 'hidden' && 'border-[1.5px] border-dashed border-text-muted',
                      )}
                    />
                    <span className="min-w-0 break-words">{place.name}</span>
                  </button>
                  <PopMenu
                    label={t.mapPlaceActions(place.name)}
                    className="h-11 w-9"
                    items={[
                      {
                        label: place.hidden ? t.mapShowOnTable : t.mapHideFromTable,
                        onSelect: () => onEdit({ type: 'placeUpdate', place: place.id, hidden: !place.hidden }),
                      },
                      { label: t.mapMovePlace, onSelect: () => onMove(place.id) },
                      ...(openScenario ? [{ label: t.mapOpenScenario, onSelect: openScenario }] : []),
                      { label: t.mapRemovePlace, danger: true, onSelect: () => onEdit({ type: 'placeRemove', place: place.id }) },
                    ]}
                  />
                </li>
              );
            })}
          </ul>
        </div>
      ))}
      <button
        type="button"
        data-action="map-add-place"
        onClick={onAdd}
        className="mt-2.5 h-11 rounded-[var(--radius-card)] border border-dashed border-hairline text-[14px] text-gold hover:border-gold"
      >
        {t.mapAddPlace}
      </button>
    </>
  );
}

export function PingPanel() {
  const t = useTexts();
  return (
    <>
      <h2 className={PANEL_TITLE}>{t.mapPing}</h2>
      <p className="px-1.5 py-1 text-[14px] leading-normal text-on-surface">{t.mapPingHint}</p>
    </>
  );
}

/** El radio del pincel, como fracción del ancho del mapa. */
export const BRUSH_SIZES = { small: 0.05, medium: 0.08, large: 0.13 } as const;
export type BrushSize = keyof typeof BRUSH_SIZES;

function Choice({ label, on, onClick }: { label: string; on: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-pressed={on}
      onClick={onClick}
      className={cx(
        'h-10 flex-1 rounded-[var(--radius-pill)] border text-[13px] transition-colors duration-[120ms]',
        on ? 'border-gold bg-gold-soft text-gold' : 'border-hairline text-on-surface hover:border-gold',
      )}
    >
      {label}
    </button>
  );
}

export function FogPanel({
  reveal,
  size,
  onReveal,
  onSize,
  onEdit,
}: {
  reveal: boolean;
  size: BrushSize;
  onReveal: (reveal: boolean) => void;
  onSize: (size: BrushSize) => void;
  onEdit: (action: MapAction) => void;
}) {
  const t = useTexts();
  return (
    <>
      <h2 className={PANEL_TITLE}>{t.mapFog}</h2>
      <h3 className={SECTION}>{t.mapBrush}</h3>
      <div className="flex gap-1.5 px-1.5">
        <Choice label={t.mapReveal} on={reveal} onClick={() => onReveal(true)} />
        <Choice label={t.mapCover} on={!reveal} onClick={() => onReveal(false)} />
      </div>
      <h3 className={cx(SECTION, 'pt-3.5')}>{t.mapSize}</h3>
      <div className="flex gap-1.5 px-1.5">
        <Choice label={t.mapSizeSmall} on={size === 'small'} onClick={() => onSize('small')} />
        <Choice label={t.mapSizeMedium} on={size === 'medium'} onClick={() => onSize('medium')} />
        <Choice label={t.mapSizeLarge} on={size === 'large'} onClick={() => onSize('large')} />
      </div>
      <div className="mx-1.5 mt-4 mb-2.5 h-px bg-hairline" aria-hidden="true" />
      {[true, false].map((all) => (
        <Button key={String(all)} tone="secondary" className="mx-1.5 min-h-11" onClick={() => onEdit({ type: 'fogAll', reveal: all })}>
          {all ? t.mapRevealAll : t.mapCoverAll}
        </Button>
      ))}
    </>
  );
}

export function CharactersPanel({
  map,
  players,
  npcs,
  selected,
  onSelect,
  onDrop,
  onEdit,
}: {
  map: CampaignMapDoc;
  players: readonly MapMember[];
  npcs: readonly MapMember[];
  selected: string | null;
  onSelect: (id: string) => void;
  /** La fila se soltó en ese punto de la pantalla. */
  onDrop: (id: string, clientX: number, clientY: number) => void;
  onEdit: (action: MapAction) => void;
}) {
  const t = useTexts();
  const chosen = [...players, ...npcs].find((m) => m.id === selected);
  const drag = useDrag();
  /** La ficha que sigue al puntero mientras se arrastra una fila. */
  const [ghost, setGhost] = useState<{ member: MapMember; x: number; y: number } | null>(null);
  const group = (title: string, members: readonly MapMember[], empty: string) => (
    <>
      <h2 className={PANEL_TITLE}>{title}</h2>
      {/* El aviso va en el grupo del elegido, a la vista de su fila. */}
      {chosen && members.includes(chosen) && (
        <p role="status" className="px-1.5 pt-1 pb-1.5 text-[13px] text-gold">
          {t.mapTokenHint(chosen.name)}
        </p>
      )}
      {members.length === 0 && <p className="px-1.5 text-[13px] text-on-surface-variant">{empty}</p>}
      <ul>
        {members.map((member) => {
          const placed = map.tokens[member.id] !== undefined;
          return (
            <li key={member.id} className={cx('flex items-center rounded-[var(--radius-nav)] hover:bg-gold-soft', selected === member.id && 'bg-gold-soft')}>
              <button
                type="button"
                aria-pressed={selected === member.id}
                onClick={() => onSelect(member.id)}
                {...drag({
                  move: (e) => setGhost({ member, x: e.clientX, y: e.clientY }),
                  drop: (e) => {
                    setGhost(null);
                    onDrop(member.id, e.clientX, e.clientY);
                  },
                  cancel: () => setGhost(null),
                })}
                className="flex min-h-12 min-w-0 flex-1 cursor-grab touch-none items-center gap-2.5 px-1.5 text-left"
              >
                <Medallion name={member.name} accent={member.color} size={36} portrait={member.portrait} initials={initials(member.name)} initialsSize={11} />
                <span className="flex min-w-0 flex-col">
                  <span className="text-[14px] break-words text-on-surface">{member.name}</span>
                  <span className="text-[12px] text-on-surface-variant">{placed ? t.mapOnMap : t.mapOffMap}</span>
                </span>
              </button>
              {placed && (
                <button type="button" onClick={() => onEdit({ type: 'tokenRemove', member: member.id })} className="h-9 px-2.5 text-[12px] text-on-surface-variant hover:text-gold">
                  {t.mapTokenRemove}
                </button>
              )}
            </li>
          );
        })}
      </ul>
    </>
  );
  return (
    <>
      {group(t.mapPlayers, players, t.mapNoMembers)}
      <SectionRule className="my-2" />
      {group(t.mapNpc, npcs, t.mapNoNpcs)}
      {ghost &&
        createPortal(
          <span
            aria-hidden="true"
            className="pointer-events-none fixed z-50 flex -translate-x-1/2 -translate-y-1/2 rounded-full motion-safe:-translate-y-[calc(50%+2px)] motion-safe:scale-108"
            style={{ left: ghost.x, top: ghost.y }}
          >
            <Medallion name={ghost.member.name} accent={ghost.member.color} size={38} portrait={ghost.member.portrait} initials={initials(ghost.member.name)} border={2.5} />
          </span>,
          document.body,
        )}
    </>
  );
}

export function PlaceCard({
  place,
  state,
  scenario,
  onClose,
  onEdit,
  onOpenScenario,
  at,
}: {
  /** Dónde se ve el pin, como fracción de la caja del mapa: sigue al zoom. */
  at: { x: number; y: number };
  place: CampaignMapPlace;
  state: PlaceState;
  scenario: Scenario | undefined;
  onClose: () => void;
  onEdit: (action: MapAction) => void;
  onOpenScenario: (() => void) | undefined;
}) {
  const t = useTexts();
  const [editing, setEditing] = useState(false);
  const [text, setText] = useState('');
  // Al lado del pin, del lado donde sobra lugar. En un teléfono va debajo del
  // mapa, donde estas posiciones no cuentan.
  // Con zoom el pin puede quedar fuera de la caja: la tarjeta no lo sigue más
  // allá del borde.
  const x = Math.min(Math.max(at.x * 100, 0), 100);
  const position = {
    ...(x > 55 ? { right: `${103 - x}%` } : { left: `${x + 3}%` }),
    top: `${Math.min(Math.max(at.y * 100 - 25, 3), 38)}%`,
  };
  return (
    <div role="dialog" aria-label={place.name} className="card fade-in z-10 mt-2.5 overflow-hidden md:absolute md:mt-0 md:w-[300px]" style={position}>
      <div className="flex h-[84px] items-center justify-center bg-gold-soft text-text-muted">
        {scenario?.hasImage ? (
          <img src={scenarioImageHref(scenario)} alt="" className="h-full w-full object-cover" />
        ) : (
          <MapPin size={26} strokeWidth={1.6} aria-hidden="true" />
        )}
      </div>
      <div className="flex flex-col gap-2 px-4 pt-3 pb-4">
        <div className="flex items-center gap-2">
          <h2 className="font-display min-w-0 flex-1 text-[20px] break-words text-on-surface">{place.name}</h2>
          <button type="button" aria-label={t.close} onClick={onClose} className="flex size-8 shrink-0 items-center justify-center text-on-surface-variant hover:text-gold">
            <X size={16} aria-hidden="true" />
          </button>
        </div>
        <span
          className={cx(
            'self-start rounded-[var(--radius-pill)] border px-2.5 py-[3px] text-[11px]',
            state === 'visible' ? 'border-gold text-gold' : 'border-hairline text-on-surface-variant',
          )}
        >
          {state === 'visible' ? t.mapPlaceVisible : state === 'fogged' ? t.mapPlaceFogged : t.mapPlaceHidden}
        </span>
        <h3 className="eyebrow pt-0.5">{t.mapForTable}</h3>
        {place.tableText && <p className="max-h-32 overflow-y-auto text-[13px] leading-normal break-words whitespace-pre-wrap text-on-surface">{place.tableText}</p>}
        <button
          type="button"
          onClick={() => {
            setText(place.tableText);
            setEditing(true);
          }}
          className="h-8 self-start text-[13px] text-gold hover:underline"
        >
          {t.mapEditTableText}
        </button>
        <div className="flex gap-2 pt-1">
          <Button className="min-h-10" onClick={() => onEdit({ type: 'placeUpdate', place: place.id, hidden: !place.hidden })}>
            {place.hidden ? t.mapShow : t.mapHide}
          </Button>
          {onOpenScenario && (
            <Button tone="secondary" className="min-h-10" onClick={onOpenScenario}>
              {t.mapOpenScenario}
            </Button>
          )}
        </div>
      </div>
      {editing && (
        <AppDialog
          open
          onOpenChange={(open) => !open && setEditing(false)}
          title={t.mapEditTableText}
          actions={[
            { label: t.cancel },
            { label: t.commonSave, primary: true, onSelect: () => onEdit({ type: 'placeUpdate', place: place.id, tableText: text.trim() }) },
          ]}
        >
          <textarea
            autoFocus
            rows={5}
            aria-label={t.mapForTable}
            value={text}
            onChange={(e) => setText(e.target.value)}
            className="w-full resize-y rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3 py-2 text-[14px] leading-[1.55] text-on-surface"
          />
        </AppDialog>
      )}
    </div>
  );
}
