import { useCallback, useEffect, useMemo, useRef, useState, type MouseEvent, type PointerEvent, type ReactNode } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
// `Map` con alias: taparía el de JavaScript.
import { Map as MapIcon, Monitor } from 'lucide-react';
import { campaignMapImageHref, campaignMapQuery, deleteCampaignMap, uploadCampaignMap, type StoredCampaignMap } from '../../api/campaignMap';
import { ApiError, type DmCampaign } from '../../api/client';
import { useCampaignMembers, useSheetCatalog, useTableCatalog } from '../../api/queries';
import { scenariosQuery, type Scenario } from '../../api/scenarios';
import { mapPlaceStates, type CampaignMapPlace, type CharacterFields } from '../../engine';
import { useLang, useTexts } from '../../i18n/context';
import { classAccent } from '../../sheet/sheetStyle';
import { Button } from '../../ui/Button';
import { ConfirmDialog } from '../../ui/ConfirmDialog';
import { cx } from '../../ui/cx';
import { SectionRule } from '../../ui/data';
import { showNotice } from '../../ui/notices';
import { AppBusyLabel, AppErrorView } from '../../ui/status';
import { ScenarioEditorDialog } from '../scenarios/ScenarioEditorDialog';
import { MapCanvas, spotIn, type MapMember, type Spot } from './MapCanvas';
import { BRUSH_SIZES, CharactersPanel, FogPanel, PlaceCard, PlacesPanel, type BrushSize } from './MapTools';
import { MapTableView } from './MapTableView';
import { useMapWriter } from './mapWriter';
import { NewPlaceDialog } from './NewPlaceDialog';
import { PopMenu } from './PopMenu';

type Tool = 'places' | 'fog' | 'characters';

const ACCEPT = 'image/png,image/jpeg,image/webp,image/gif';

/** El punto tocado, como fracción del mapa. */
const spotOf = (e: MouseEvent<HTMLElement>): Spot => spotIn(e.currentTarget.getBoundingClientRect(), e.clientX, e.clientY);

/** La sección Mapa de una campaña. Lo escribe solo su DM; los jugadores lo ven
 *  si lo marca visible. */
export function CampaignMapView({ campaign }: { campaign: DmCampaign }) {
  const t = useTexts();
  const client = useQueryClient();
  const query = useQuery(campaignMapQuery(campaign.id));
  const fileRef = useRef<HTMLInputElement>(null);
  const [uploading, setUploading] = useState(false);
  const onSaveFailed = useCallback(() => showNotice(t.mapSaveError, 'error'), [t]);
  const writer = useMapWriter(campaign.id, onSaveFailed);

  const upload = async (file: File) => {
    setUploading(true);
    try {
      await writer.settle();
      const stored = await uploadCampaignMap(campaign.id, file);
      client.setQueryData(campaignMapQuery(campaign.id).queryKey, stored);
    } catch (e) {
      showNotice(e instanceof ApiError && e.status === 413 ? t.dmScenarioImageTooLarge : t.mapUploadFail, 'error');
    } finally {
      setUploading(false);
    }
  };
  const pickImage = () => fileRef.current?.click();

  const remove = async () => {
    await writer.discard();
    await deleteCampaignMap(campaign.id);
    client.setQueryData(campaignMapQuery(campaign.id).queryKey, null);
  };

  return (
    <div className="flex flex-col gap-4">
      <input
        ref={fileRef}
        type="file"
        accept={ACCEPT}
        data-field="map-image"
        className="hidden"
        onChange={(e) => {
          const file = e.target.files?.[0];
          if (file) void upload(file);
          e.target.value = '';
        }}
      />
      {query.data ? (
        <MapEditor campaign={campaign} stored={query.data} writer={writer} uploading={uploading} onChangeImage={pickImage} onDelete={remove} />
      ) : (
        <>
          <Header campaign={campaign} />
          {query.isError ? (
            <AppErrorView title={t.mapLoadFail} message={t.errorBody} onRetry={() => query.refetch()} />
          ) : query.data === undefined ? (
            <AppBusyLabel label={t.mapLoading} />
          ) : uploading ? (
            <AppBusyLabel label={t.mapUploading} />
          ) : (
            // Sin la tarjeta de `AppEmptyState`: el lienzo lo muestra suelto,
            // en el medio de la pantalla y con el ícono del mapa.
            <div data-empty="empty" className="flex min-h-[60vh] flex-col items-center justify-center gap-3.5 text-center">
              <MapIcon size={44} strokeWidth={1.5} aria-hidden="true" className="text-text-muted" />
              <p role="status" className="font-display text-[20px] text-on-surface">
                {t.mapEmpty}
              </p>
              <Button className="min-h-11" onClick={pickImage}>
                {t.mapUpload}
              </Button>
            </div>
          )}
        </>
      )}
    </div>
  );
}

function Header({ campaign, actions }: { campaign: DmCampaign; actions?: ReactNode }) {
  const t = useTexts();
  return (
    <>
      <header className="flex flex-wrap items-start gap-3">
        <div className="min-w-0 flex-[1_1_200px]">
          <p className="mb-1.5 text-[13px] break-words text-on-surface-variant">{campaign.name}</p>
          <h1 data-dm-title tabIndex={-1} className="font-display text-[30px] leading-tight font-normal text-on-surface outline-none">
            {t.dmSectionMap}
          </h1>
        </div>
        {actions}
      </header>
      <SectionRule className="my-0" />
    </>
  );
}

function MapEditor({
  campaign,
  stored,
  writer,
  uploading,
  onChangeImage,
  onDelete,
}: {
  campaign: DmCampaign;
  stored: StoredCampaignMap;
  writer: ReturnType<typeof useMapWriter>;
  uploading: boolean;
  onChangeImage: () => void;
  onDelete: () => Promise<void>;
}) {
  const t = useTexts();
  const lang = useLang();
  const { map } = stored;
  const image = campaignMapImageHref(campaign.id, stored.imageVersion);
  const members = useCampaignMembers(campaign.id);
  const catalog = useSheetCatalog(lang);
  const tableCatalog = useTableCatalog(catalog.data, members.data);
  const scenarios = useQuery(scenariosQuery);
  const people = useMemo<MapMember[]>(
    () =>
      (members.data ?? []).map((m) => {
        const character = m.character as unknown as CharacterFields;
        return { id: m.memberId, name: character.name, color: tableCatalog ? classAccent(tableCatalog, character.classId) : 'var(--gold)' };
      }),
    [members.data, tableCatalog],
  );

  const [tool, setTool] = useState<Tool>('places');
  const [selected, setSelected] = useState<string | null>(null);
  const [member, setMember] = useState<string | null>(null);
  const [reveal, setReveal] = useState(true);
  const [size, setSize] = useState<BrushSize>('medium');
  /** El lugar que se está moviendo, con la posición del puntero. */
  const [moving, setMoving] = useState<{ id: string; spot?: Spot } | null>(null);
  /** Agregando un lugar: primero se toca el punto y después se elige cuál. */
  const [adding, setAdding] = useState<{ spot?: Spot } | null>(null);
  const [openScenario, setOpenScenario] = useState<Scenario | null>(null);
  const [deleting, setDeleting] = useState(false);
  const [showing, setShowing] = useState(false);
  const painting = useRef(false);
  const mapRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!moving && !adding) return;
    const onKey = (e: KeyboardEvent) => {
      // Un diálogo abierto encima ya se quedó con ese Escape.
      if (e.key !== 'Escape' || e.defaultPrevented) return;
      setMoving(null);
      setAdding(null);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [moving, adding]);

  // Mientras se mueve un lugar, el pin sigue al puntero sin guardar nada.
  const shown = useMemo(
    () => (moving?.spot ? { ...map, places: map.places.map((p) => (p.id === moving.id ? { ...p, ...moving.spot } : p)) } : map),
    [map, moving],
  );
  const states = useMemo(() => mapPlaceStates(shown), [shown]);
  const place = map.places.find((p) => p.id === selected);
  const scenarioOf = (p: CampaignMapPlace) => scenarios.data?.find((s) => s.id === p.scenarioId);
  const opener = (p: CampaignMapPlace) => {
    const scenario = scenarioOf(p);
    return scenario && (() => setOpenScenario(scenario));
  };
  /** Un toque en el mapa está esperando un punto: los pines no se tocan. */
  const waiting = moving !== null || adding !== null;
  const brushing = !waiting && tool === 'fog';

  const paint = (e: PointerEvent<HTMLDivElement>) => writer.edit({ type: 'fogPaint', ...spotOf(e), r: BRUSH_SIZES[size], reveal });

  const onMapClick = (e: MouseEvent<HTMLDivElement>) => {
    const spot = spotOf(e);
    if (adding) setAdding({ spot });
    else if (moving) {
      writer.edit({ type: 'placeMove', place: moving.id, ...spot });
      setMoving(null);
    } else if (tool === 'places') setSelected(null);
  };

  /** Una fila del panel soltada en la pantalla: fuera del mapa no pasa nada. */
  const dropMember = (id: string, clientX: number, clientY: number) => {
    const box = mapRef.current?.getBoundingClientRect();
    if (!box || clientX < box.left || clientX > box.right || clientY < box.top || clientY > box.bottom) return;
    writer.edit({ type: 'tokenPlace', member: id, ...spotIn(box, clientX, clientY) });
  };

  const pickTool = (next: Tool) => {
    setTool(next);
    setSelected(null);
    setMoving(null);
  };

  const actions = !adding && (
    <>
      <button
        type="button"
        role="switch"
        aria-checked={map.shared}
        data-action="map-share"
        onClick={() => writer.edit({ type: 'share', shared: !map.shared })}
        className="flex h-11 items-center gap-2.5 rounded-[var(--radius-card)] border border-hairline pr-3.5 pl-2.5 text-[14px] text-on-surface hover:border-gold"
      >
        <span aria-hidden="true" className={cx('relative h-5 w-9 shrink-0 rounded-[var(--radius-pill)] transition-colors duration-150', map.shared ? 'bg-gold' : 'bg-hairline')}>
          <span className={cx('absolute top-0.5 size-4 rounded-full transition-[left] duration-150', map.shared ? 'left-[18px] bg-on-primary' : 'left-0.5 bg-on-surface-variant')} />
        </span>
        {map.shared ? t.mapShared : t.mapNotShared}
      </button>
      <PopMenu
        label={t.mapMoreActions}
        className="size-11 rounded-[var(--radius-card)] border border-hairline"
        items={[
          { label: t.mapChangeImage, onSelect: onChangeImage },
          { label: t.mapDelete, danger: true, onSelect: () => setDeleting(true) },
        ]}
      />
      <Button icon={Monitor} className="min-h-11" onClick={() => setShowing(true)}>
        {t.npcShowTable}
      </Button>
    </>
  );

  const tools: [Tool, string][] = [
    ['places', t.mapPlaces],
    ['fog', t.mapFog],
    ['characters', t.mapCharacters],
  ];

  return (
    <>
      <Header campaign={campaign} actions={actions} />
      {uploading && <AppBusyLabel label={t.mapUploading} />}
      <div className="flex flex-col gap-4 lg:flex-row lg:items-start">
        <div className="flex min-w-0 flex-1 flex-col gap-2.5">
          {!adding && (
            <div role="tablist" aria-label={t.mapTool} className="flex self-start rounded-[var(--radius-pill)] border border-hairline bg-surface p-[3px]">
              {tools.map(([id, label]) => (
                <button
                  key={id}
                  type="button"
                  role="tab"
                  aria-selected={tool === id}
                  onClick={() => pickTool(id)}
                  className={cx('h-9 rounded-[var(--radius-pill)] px-4 text-[13px]', tool === id ? 'bg-gold-soft text-gold' : 'text-on-surface-variant hover:text-gold')}
                >
                  {label}
                </button>
              ))}
            </div>
          )}
          <div className="relative">
            <MapCanvas
              ref={mapRef}
              map={shown}
              image={image}
              members={people}
              translucent
              states={states}
              selectedPlace={moving?.id ?? selected}
              selectedMember={tool === 'characters' ? member : null}
              onPlace={
                waiting
                  ? undefined
                  : (id) => {
                      setTool('places');
                      setSelected(id);
                    }
              }
              onMember={
                waiting
                  ? undefined
                  : (id) => {
                      setTool('characters');
                      setMember(id);
                      setSelected(null);
                    }
              }
              onPlaceDrop={!waiting && tool === 'places' ? (id, spot) => writer.edit({ type: 'placeMove', place: id, ...spot }) : undefined}
              onMemberDrop={!waiting && tool === 'characters' ? (id, spot) => writer.edit({ type: 'tokenPlace', member: id, ...spot }) : undefined}
              following={moving?.id}
              data-map
              className={cx(
                'rounded-[var(--radius-card)] border',
                waiting || tool === 'fog' ? 'cursor-crosshair border-gold' : 'border-hairline',
                // Pintar con el dedo no puede desplazar la página.
                brushing && 'touch-none',
                adding && '[&>img]:opacity-55',
              )}
              onClick={onMapClick}
              onPointerDown={(e) => {
                if (!brushing || e.button !== 0 || (e.target as Element).closest('button')) return;
                e.currentTarget.setPointerCapture(e.pointerId);
                painting.current = true;
                paint(e);
              }}
              onPointerMove={(e) => {
                if (moving) setMoving({ id: moving.id, spot: spotOf(e) });
                else if (painting.current) paint(e);
              }}
              onPointerUp={() => (painting.current = false)}
              onPointerCancel={() => (painting.current = false)}
            >
              {adding?.spot && (
                <span
                  aria-hidden="true"
                  className="absolute size-9 -translate-x-1/2 -translate-y-full rounded-full border-[1.5px] border-dashed border-text-muted bg-plaque outline-2 outline-offset-[3px] outline-[var(--gold-light)]"
                  style={{ left: `${adding.spot.x * 100}%`, top: `${adding.spot.y * 100}%` }}
                />
              )}
            </MapCanvas>
            {adding && (
              <div className="absolute top-4 left-1/2 z-10 flex w-max max-w-[calc(100%-16px)] -translate-x-1/2 items-center gap-3.5 rounded-[var(--radius-pill)] border border-hairline bg-surface py-2 pr-2 pl-[18px] text-[14px] text-on-surface">
                <span role="status">{t.mapPickSpot}</span>
                <Button tone="secondary" shape="pill" onClick={() => setAdding(null)}>
                  {t.cancel}
                </Button>
              </div>
            )}
            {adding?.spot && (
              <NewPlaceDialog
                used={new Set(map.places.flatMap((p) => (p.scenarioId ? [p.scenarioId] : [])))}
                onClose={() => setAdding(null)}
                onAdd={({ scenario, tableText, hidden }) => {
                  const id = crypto.randomUUID();
                  writer.edit({ type: 'placeAdd', id, scenarioId: scenario.id, name: scenario.name, tableText, hidden, ...adding.spot! });
                  setAdding(null);
                  setSelected(id);
                }}
              />
            )}
            {!waiting && tool === 'places' && place && (
              <PlaceCard
                key={place.id}
                place={place}
                state={states[place.id]!}
                scenario={scenarioOf(place)}
                onClose={() => setSelected(null)}
                onEdit={writer.edit}
                onOpenScenario={opener(place)}
              />
            )}
          </div>
        </div>
        {!adding && (
          <aside className="card flex flex-col gap-1.5 px-3 py-4 lg:w-[300px] lg:shrink-0">
            {tool === 'places' ? (
              <PlacesPanel
                map={map}
                states={states}
                selected={selected}
                onSelect={setSelected}
                onMove={(id) => {
                  setSelected(null);
                  setMoving({ id });
                }}
                onEdit={writer.edit}
                onOpenScenario={opener}
                onAdd={() => {
                  setSelected(null);
                  setMoving(null);
                  setAdding({});
                }}
              />
            ) : tool === 'fog' ? (
              <FogPanel reveal={reveal} size={size} onReveal={setReveal} onSize={setSize} onEdit={writer.edit} />
            ) : members.isError ? (
              <AppErrorView title={t.dmTableReadFail} onRetry={() => members.refetch()} />
            ) : (
              <CharactersPanel map={map} members={people} selected={member} onSelect={setMember} onDrop={dropMember} onEdit={writer.edit} />
            )}
          </aside>
        )}
      </div>
      {openScenario && <ScenarioEditorDialog initial={openScenario} onClose={() => setOpenScenario(null)} />}
      {deleting && (
        <ConfirmDialog
          title={t.mapDelete}
          body={t.mapDeleteBody}
          confirmLabel={t.mapDelete}
          errorText={t.mapDeleteError}
          onConfirm={onDelete}
          onClose={() => setDeleting(false)}
        />
      )}
      {showing && <MapTableView map={map} image={image} members={people} onClose={() => setShowing(false)} />}
    </>
  );
}
