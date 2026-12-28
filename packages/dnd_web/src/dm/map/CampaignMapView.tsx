import { useCallback, useEffect, useMemo, useRef, useState, type MouseEvent, type PointerEvent, type ReactNode } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
// `Map` con alias: taparía el de JavaScript.
import { Map as MapIcon, Monitor } from 'lucide-react';
import {
  campaignMapImageHref,
  campaignMapQuery,
  campaignMapsQuery,
  createCampaignMap,
  deleteCampaignMap,
  pingCampaignMap,
  renameCampaignMap,
  uploadCampaignMap,
  type StoredCampaignMap,
} from '../../api/campaignMap';
import { ApiError, type DmCampaign } from '../../api/client';
import { useCampaignMembers, useCampaignNpcs, useSheetCatalog, useTableCatalog } from '../../api/queries';
import { scenariosQuery, type Scenario } from '../../api/scenarios';
import { mapPlaceStates, type CampaignMapPlace, type CharacterFields } from '../../engine';
import { useLang, useTexts } from '../../i18n/context';
import { classAccent } from '../../sheet/sheetStyle';
import { Button } from '../../ui/Button';
import { ConfirmDialog } from '../../ui/ConfirmDialog';
import { cx } from '../../ui/cx';
import { SectionRule } from '../../ui/data';
import { showNotice } from '../../ui/notices';
import { memberPortrait } from '../../ui/portrait';
import { AppBusyLabel, AppErrorView } from '../../ui/status';
import { npcPortrait } from '../npcs/npc';
import { ScenarioEditorDialog } from '../scenarios/ScenarioEditorDialog';
import { MapCanvas, spotIn, type MapMember, type Spot } from './MapCanvas';
import { MAP_IMAGE_TYPES, NewMapDialog, RenameMapDialog } from './MapDialog';
import { MapPicker } from './MapPicker';
import { BRUSH_SIZES, CharactersPanel, FogPanel, PingPanel, PlaceCard, PlacesPanel, type BrushSize } from './MapTools';
import { MapTableView } from './MapTableView';
import { MapViewport } from './MapViewport';
import { useMapWriter } from './mapWriter';
import { NewPlaceDialog } from './NewPlaceDialog';
import { PopMenu } from './PopMenu';
import { usePing } from './usePing';

type Tool = 'places' | 'fog' | 'characters' | 'ping';

/** El punto tocado, como fracción del mapa. */
const spotOf = (e: MouseEvent<HTMLElement>): Spot => spotIn(e.currentTarget.getBoundingClientRect(), e.clientX, e.clientY);

/** La sección Mapa de una campaña. Sus mapas los escribe solo su DM; los
 *  jugadores ven el que marca visible. */
export function CampaignMapView({ campaign }: { campaign: DmCampaign }) {
  const t = useTexts();
  const client = useQueryClient();
  const list = useQuery(campaignMapsQuery(campaign.id));
  const [picked, setPicked] = useState<string | null>(null);
  const current = list.data?.find((m) => m.id === picked) ?? list.data?.find((m) => m.shared) ?? list.data?.[0];
  // Se fija lo que se abrió: si no, apagar el interruptor del mapa en la mesa
  // saltaría al primero de la lista.
  if (current && current.id !== picked) setPicked(current.id);
  const mapId = current?.id ?? '';
  const query = useQuery({ ...campaignMapQuery(campaign.id, mapId), enabled: !!current });
  const fileRef = useRef<HTMLInputElement>(null);
  const [uploading, setUploading] = useState(false);
  const [creating, setCreating] = useState(false);
  const [renaming, setRenaming] = useState(false);
  const onSaveFailed = useCallback(() => showNotice(t.mapSaveError, 'error'), [t]);
  const writer = useMapWriter(campaign.id, mapId, onSaveFailed);

  const uploadFailed = (e: unknown) => showNotice(e instanceof ApiError && e.status === 413 ? t.dmScenarioImageTooLarge : t.mapUploadFail, 'error');
  const listKey = campaignMapsQuery(campaign.id).queryKey;

  /** Lo pendiente del mapa abierto sale antes de pasar a otro. */
  const open = async (id: string) => {
    await writer.settle();
    setPicked(id);
  };

  const create = async (name: string, file: File) => {
    try {
      await writer.settle();
      const stored = await createCampaignMap(campaign.id, name, file);
      await client.cancelQueries({ queryKey: listKey });
      client.setQueryData(campaignMapQuery(campaign.id, stored.id).queryKey, stored);
      const { id, version, imageVersion } = stored;
      client.setQueryData(listKey, (old) => [...(old ?? []), { id, name: stored.name, shared: false, version, imageVersion }]);
      setPicked(id);
      return true;
    } catch (e) {
      uploadFailed(e);
      return false;
    }
  };

  const rename = async (name: string) => {
    try {
      await renameCampaignMap(campaign.id, mapId, name);
    } catch {
      showNotice(t.mapSaveError, 'error');
      return false;
    }
    await client.cancelQueries({ queryKey: listKey });
    client.setQueryData(listKey, (old) => old?.map((m) => (m.id === mapId ? { ...m, name } : m)));
    client.setQueryData(campaignMapQuery(campaign.id, mapId).queryKey, (old) => old && { ...old, name });
    return true;
  };

  const upload = async (file: File) => {
    setUploading(true);
    try {
      await writer.settle();
      const stored = await uploadCampaignMap(campaign.id, mapId, file);
      client.setQueryData(campaignMapQuery(campaign.id, mapId).queryKey, stored);
    } catch (e) {
      uploadFailed(e);
    } finally {
      setUploading(false);
    }
  };

  const remove = async () => {
    await writer.discard();
    await deleteCampaignMap(campaign.id, mapId);
    await client.cancelQueries({ queryKey: listKey });
    client.setQueryData(listKey, (old) => old?.filter((m) => m.id !== mapId));
  };

  const picker = current && list.data && <MapPicker maps={list.data} current={current} onPick={(id) => void open(id)} onNew={() => setCreating(true)} />;

  return (
    <div className="flex flex-col gap-4">
      <input
        ref={fileRef}
        type="file"
        accept={MAP_IMAGE_TYPES}
        data-field="map-image"
        className="hidden"
        onChange={(e) => {
          const file = e.target.files?.[0];
          if (file) void upload(file);
          e.target.value = '';
        }}
      />
      {current && query.data ? (
        <MapEditor
          // Cambiar de mapa descarta la herramienta, el lugar elegido y demás.
          key={mapId}
          campaign={campaign}
          picker={picker}
          stored={query.data}
          writer={writer}
          uploading={uploading}
          onRename={() => setRenaming(true)}
          onChangeImage={() => fileRef.current?.click()}
          onDelete={remove}
        />
      ) : (
        <>
          <Header campaign={campaign} picker={picker} />
          {list.isError || query.isError ? (
            <AppErrorView title={t.mapLoadFail} message={t.errorBody} onRetry={() => (list.isError ? list.refetch() : query.refetch())} />
          ) : !list.data || current ? (
            <AppBusyLabel label={t.mapLoading} />
          ) : (
            // Sin la tarjeta de `AppEmptyState`: el lienzo lo muestra suelto,
            // en el medio de la pantalla y con el ícono del mapa.
            <div data-empty="empty" className="flex min-h-[60vh] flex-col items-center justify-center gap-3.5 text-center">
              <MapIcon size={44} strokeWidth={1.5} aria-hidden="true" className="text-text-muted" />
              <p role="status" className="font-display text-[20px] text-on-surface">
                {t.mapEmpty}
              </p>
              <Button className="min-h-11" onClick={() => setCreating(true)}>
                {t.mapUpload}
              </Button>
            </div>
          )}
        </>
      )}
      {creating && <NewMapDialog onCreate={create} onClose={() => setCreating(false)} />}
      {renaming && current && <RenameMapDialog initial={current.name} onRename={rename} onClose={() => setRenaming(false)} />}
    </div>
  );
}

function Header({ campaign, picker, actions }: { campaign: DmCampaign; picker?: ReactNode; actions?: ReactNode }) {
  const t = useTexts();
  return (
    <>
      <header className="flex flex-wrap items-start gap-3">
        <div className="min-w-0 flex-[1_1_200px]">
          <p className="mb-1.5 text-[13px] break-words text-on-surface-variant">{campaign.name}</p>
          <div className="flex flex-wrap items-center gap-3.5">
            <h1 data-dm-title tabIndex={-1} className="font-display text-[30px] leading-tight font-normal text-on-surface outline-none">
              {t.dmSectionMap}
            </h1>
            {picker}
          </div>
        </div>
        {actions}
      </header>
      <SectionRule className="my-0" />
    </>
  );
}

function MapEditor({
  campaign,
  picker,
  stored,
  writer,
  uploading,
  onRename,
  onChangeImage,
  onDelete,
}: {
  campaign: DmCampaign;
  picker: ReactNode;
  stored: StoredCampaignMap;
  writer: ReturnType<typeof useMapWriter>;
  uploading: boolean;
  onRename: () => void;
  onChangeImage: () => void;
  onDelete: () => Promise<void>;
}) {
  const t = useTexts();
  const lang = useLang();
  const { map } = stored;
  const image = campaignMapImageHref(campaign.id, stored.id, stored.imageVersion);
  const members = useCampaignMembers(campaign.id);
  const catalog = useSheetCatalog(lang);
  const tableCatalog = useTableCatalog(catalog.data, members.data);
  const npcs = useCampaignNpcs(campaign.id);
  const scenarios = useQuery(scenariosQuery);
  const players = useMemo<MapMember[]>(
    () =>
      (members.data ?? []).map((m) => {
        const character = m.character as unknown as CharacterFields;
        return {
          id: m.memberId,
          name: character.name,
          color: tableCatalog ? classAccent(tableCatalog, character.classId) : 'var(--gold)',
          portrait: memberPortrait(campaign.id, m.memberId, m.character),
        };
      }),
    [members.data, tableCatalog, campaign.id],
  );
  // En el orden de la sección PNJ: lo que no figura va al final.
  const npcOrder = campaign.npcOrder;
  const cast = useMemo<MapMember[]>(() => {
    const rank = (id: string) => {
      const i = npcOrder?.indexOf(id) ?? -1;
      return i < 0 ? Number.MAX_SAFE_INTEGER : i;
    };
    return (npcs.data ?? [])
      .map((entry) => ({ id: entry.npc.id, name: entry.npc.name ?? '', color: 'var(--gold)', portrait: npcPortrait(entry) }))
      .sort((a, b) => rank(a.id) - rank(b.id));
  }, [npcs.data, npcOrder]);
  // Los jugadores al final: se dibujan encima.
  const people = useMemo(() => [...cast, ...players], [cast, players]);
  // La mesa no lee el nombre de un PNJ, tampoco en sus iniciales: puede no
  // conocerlo. Es lo mismo que le llega al jugador.
  const tablePeople = useMemo(() => [...cast.map((npc) => ({ ...npc, name: t.mapNpc })), ...players], [cast, players, t]);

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
  const [ping, showPing] = usePing();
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
    else if (tool === 'ping') {
      showPing({ ...spot, id: (ping?.id ?? 0) + 1 });
      void pingCampaignMap(campaign.id, stored.id, spot).catch(() => showNotice(t.mapSaveError, 'error'));
    }
  };

  /** Una fila del panel soltada en la pantalla: fuera del mapa no pasa nada. */
  const dropMember = (id: string, clientX: number, clientY: number) => {
    // Con zoom el mapa sigue por debajo del panel: cuenta solo lo que se ve.
    const seen = mapRef.current?.closest('[data-map-view]')?.getBoundingClientRect();
    if (!seen || clientX < seen.left || clientX > seen.right || clientY < seen.top || clientY > seen.bottom) return;
    const box = mapRef.current!.getBoundingClientRect();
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
          { label: t.mapRename, onSelect: onRename },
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
    ['ping', t.mapPing],
  ];

  return (
    <>
      <Header campaign={campaign} picker={picker} actions={actions} />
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
            <MapViewport
              aspect={map.aspect}
              initial="fit"
              pannable={!brushing && !waiting}
              onPinchStart={() => (painting.current = false)}
              crosshair={waiting || tool === 'fog' || tool === 'ping'}
              className={cx(
                'rounded-[var(--radius-card)] border bg-plaque',
                waiting || tool === 'fog' || tool === 'ping' ? 'border-gold' : 'border-hairline',
              )}
              style={{ aspectRatio: map.aspect }}
              after={(view) =>
                !waiting &&
                tool === 'places' &&
                place && (
                  <PlaceCard
                    key={place.id}
                    at={view.toBox(place)}
                    place={place}
                    state={states[place.id]!}
                    scenario={scenarioOf(place)}
                    onClose={() => setSelected(null)}
                    onEdit={writer.edit}
                    onOpenScenario={opener(place)}
                  />
                )
              }
            >
              <MapCanvas
                ref={mapRef}
                map={shown}
                image={image}
                members={people}
                ping={ping}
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
                className={cx(adding && '[&>img]:opacity-55')}
                onClick={onMapClick}
                onPointerDown={(e) => {
                  if (!brushing || e.button !== 0 || !e.isPrimary || (e.target as Element).closest('button')) return;
                  e.currentTarget.setPointerCapture(e.pointerId);
                  painting.current = true;
                  paint(e);
                }}
                onPointerMove={(e) => {
                  if (moving) setMoving({ id: moving.id, spot: spotOf(e) });
                  else if (painting.current && e.isPrimary) paint(e);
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
            </MapViewport>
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
            ) : tool === 'ping' ? (
              <PingPanel />
            ) : tool === 'fog' ? (
              <FogPanel reveal={reveal} size={size} onReveal={setReveal} onSize={setSize} onEdit={writer.edit} />
            ) : members.isError || npcs.isError ? (
              <AppErrorView title={t.dmTableReadFail} onRetry={() => Promise.all([members.refetch(), npcs.refetch()])} />
            ) : (
              <CharactersPanel map={map} players={players} npcs={cast} selected={member} onSelect={setMember} onDrop={dropMember} onEdit={writer.edit} />
            )}
          </aside>
        )}
      </div>
      {openScenario && <ScenarioEditorDialog initial={openScenario} onClose={() => setOpenScenario(null)} />}
      {deleting && (
        <ConfirmDialog
          title={t.mapDelete}
          body={map.shared ? `${t.mapDeleteBody}\n\n${t.mapDeleteShared}` : t.mapDeleteBody}
          confirmLabel={t.mapDelete}
          errorText={t.mapDeleteError}
          onConfirm={onDelete}
          onClose={() => setDeleting(false)}
        />
      )}
      {showing && <MapTableView map={map} image={image} members={tablePeople} ping={ping} onClose={() => setShowing(false)} />}
    </>
  );
}
