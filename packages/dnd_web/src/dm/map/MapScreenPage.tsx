import { useEffect, useMemo, useRef, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Map as MapIcon, Maximize, Minimize } from 'lucide-react';
import { campaignMapImageHref, campaignMapQuery, campaignMapsQuery, type MapPing } from '../../api/campaignMap';
import { mapPlayerView, type CampaignMapDoc } from '../../engine';
import { useTexts } from '../../i18n/context';
import { AppBusyLabel, AppErrorView } from '../../ui/status';
import { useWakeLock } from '../../ui/wakeLock';
import { MapCanvas, type MapMember } from './MapCanvas';
import { MapViewport } from './MapViewport';
import { useMapPeople } from './useMapPeople';
import { usePing } from './usePing';

/** Cada cuánto se mira si el DM cambió algo. */
const POLL_MS = 2_000;

const CONTROL =
  'flex h-11 items-center gap-2 rounded-[var(--radius-pill)] border border-hairline bg-surface px-4 text-[14px] text-on-surface opacity-85 hover:text-gold hover:opacity-100';

interface TableProps {
  map: CampaignMapDoc;
  image: string;
  members: readonly MapMember[];
  ping: MapPing | null;
}

/**
 * El mapa como lo ve la mesa. Dibuja lo que da `mapPlayerView`, así que un lugar
 * oculto o bajo la niebla no está ni siquiera tapado.
 */
function MapTable({ map, image, members, ping }: TableProps) {
  const seen = useMemo(() => mapPlayerView(map), [map]);
  // Nadie toca esta pantalla durante la partida.
  useWakeLock(true);
  return (
    // El mapa entero a la vista: manda el lado que primero toca el borde.
    <div style={{ width: `min(100vw, calc(100dvh * ${seen.aspect}))` }}>
      <MapViewport aspect={seen.aspect} initial="fit" large style={{ aspectRatio: seen.aspect }}>
        <MapCanvas map={seen} image={image} members={members} ping={ping} large />
      </MapViewport>
    </div>
  );
}

/** Saca también las barras del navegador. Donde no se puede (iPhone), no está. */
function FullscreenButton() {
  const t = useTexts();
  const [on, setOn] = useState(() => document.fullscreenElement !== null);
  useEffect(() => {
    const sync = () => setOn(document.fullscreenElement !== null);
    document.addEventListener('fullscreenchange', sync);
    return () => {
      document.removeEventListener('fullscreenchange', sync);
    };
  }, []);
  if (!document.fullscreenEnabled) return null;
  const Icon = on ? Minimize : Maximize;
  return (
    <button
      type="button"
      data-action="map-fullscreen"
      onClick={() => void (on ? document.exitFullscreen() : document.documentElement.requestFullscreen()).catch(() => {})}
      className={CONTROL}
    >
      <Icon size={16} aria-hidden="true" />
      {on ? t.mapFullscreenExit : t.mapFullscreen}
    </button>
  );
}

/**
 * «Mostrar a la mesa»: el mapa para dejar fijo en una pantalla grande, en su propia pestaña o en otro
 * equipo con la cuenta del DM, mientras él sigue editando en la suya. Muestra el
 * que está en la mesa, sin nada que un jugador no pueda ver, y si el DM lo cambia
 * por otro o lo oculta, lo sigue.
 *
 * Va sin panel ni avisos de la cuenta: la mira toda la mesa.
 */
export function MapScreenPage({ campaignId }: { campaignId: string }) {
  const t = useTexts();
  // Se consulta la lista, que es liviana y trae la versión de cada mapa: el
  // documento se vuelve a pedir solo cuando cambia.
  const list = useQuery({ ...campaignMapsQuery(campaignId), refetchInterval: POLL_MS });
  const current = list.data?.find((m) => m.shared);
  const query = useQuery({ ...campaignMapQuery(campaignId, current?.id ?? ''), enabled: !!current });
  const stored = query.data;
  const { members, npcs, tablePeople } = useMapPeople(campaignId);

  // Con `dataUpdatedAt`, un pedido que falló se repite en la próxima consulta:
  // nadie está al lado de esta pantalla para tocar «Reintentar».
  const stale = !!current && (stored ? stored.version !== current.version : query.isError);
  const { refetch } = query;
  useEffect(() => {
    if (stale) void refetch();
  }, [stale, list.dataUpdatedAt, refetch]);

  // Alguien que se sumó a la campaña con la pantalla ya abierta.
  const { refetch: refetchMembers } = members;
  const { refetch: refetchNpcs } = npcs;
  const tokens = stored?.map.tokens;
  useEffect(() => {
    if (!tokens || !members.data || !npcs.data) return;
    const known = new Set([...members.data.map((m) => m.memberId), ...npcs.data.map((n) => n.npc.id)]);
    if (Object.keys(tokens).every((id) => known.has(id))) return;
    void refetchMembers();
    void refetchNpcs();
    // Solo cuando cambian las fichas: si de verdad no está, no insiste.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tokens]);

  const [ping, showPing] = usePing();
  /** El último pulso mostrado: viene en cada consulta mientras dura. */
  const seenPing = useRef<number | null>(null);
  const incoming = current?.ping;
  useEffect(() => {
    if (!incoming || incoming.id === seenPing.current) return;
    seenPing.current = incoming.id;
    showPing(incoming);
  }, [incoming, showPing]);

  return (
    <main data-map-screen className="fixed inset-0 flex items-center justify-center bg-plaque">
      <h1 className="sr-only">{t.dmSectionMap}</h1>
      <div className="absolute top-5 right-5 z-10">
        <FullscreenButton />
      </div>
      {current && stored ? (
        <MapTable
          // Otro mapa vuelve a verse entero.
          key={stored.id}
          map={stored.map}
          image={campaignMapImageHref(campaignId, stored.id, stored.imageVersion)}
          members={tablePeople}
          ping={ping}
        />
      ) : list.data && !current ? (
        <div role="status" className="flex flex-col items-center gap-3 px-4 text-center">
          <MapIcon size={44} strokeWidth={1.5} aria-hidden="true" className="text-text-muted" />
          <p className="font-display text-[20px] text-on-surface">{t.mapNotShown}</p>
        </div>
      ) : list.isError || query.isError ? (
        <AppErrorView title={t.mapLoadFail} message={t.errorBody} onRetry={() => (list.isError ? list.refetch() : query.refetch())} />
      ) : (
        <AppBusyLabel label={t.mapLoading} />
      )}
    </main>
  );
}
