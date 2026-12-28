import { useEffect, useRef, useState, type CSSProperties } from 'react';
import { Map as MapIcon } from 'lucide-react';
import { playerCampaignMapImageHref, playerMapPortraitHref, playerPlaceCoverHref } from '../api/campaignMap';
import { usePlayerCampaignMap } from '../api/queries';
import { initials, MapCanvas } from '../dm/map/MapCanvas';
import { MapViewport } from '../dm/map/MapViewport';
import { usePing } from '../dm/map/usePing';
import type { Catalog } from '../engine';
import { useTexts } from '../i18n/context';
import { AppDialog } from '../ui/AppDialog';
import { Card } from '../ui/Card';
import { Medallion } from '../ui/Medallion';
import { withFrame } from '../ui/portrait';
import { AppBusyLabel, AppErrorView } from '../ui/status';
import { classAccent } from './sheetStyle';

/** El mapa de la mesa en la ficha del jugador. Solo lectura: lo que se ve ya
 *  viene podado del servidor. */
export function CampaignMapCard({ characterId, memberId, catalog }: { characterId: string; memberId: string; catalog: Catalog }) {
  const t = useTexts();
  const query = usePlayerCampaignMap(characterId, memberId);
  const [selected, setSelected] = useState<string | null>(null);
  const data = query.data;
  // Se busca en lo último que llegó: si el DM oculta el lugar, la hoja se cierra.
  const place = data?.map.places.find((p) => p.id === selected);

  const members = data?.members.map((m) => ({
    id: m.id,
    name: m.name || t.mapNpc,
    color: classAccent(catalog, m.classId),
    portrait: m.portrait ? withFrame(playerMapPortraitHref(characterId, memberId, m.id, m.portrait), m.frame) : null,
  }));
  const me = members?.find((m) => m.id === memberId);

  const [ping, showPing] = usePing();
  /** El último pulso mostrado: un 200 que lo repite no lo reinicia. */
  const seenPing = useRef<number | null>(null);
  const incoming = data?.ping;
  const { dataUpdatedAt } = query;
  useEffect(() => {
    // Lo que sale de la caché al volver a la pestaña puede traer uno viejo.
    if (!incoming || incoming.id === seenPing.current || Date.now() - dataUpdatedAt > 8000) return;
    seenPing.current = incoming.id;
    showPing(incoming);
  }, [incoming, dataUpdatedAt, showPing]);

  return (
    <Card id={`map-${memberId}`} title={data ? t.mapTitleFor(data.name) : t.dmSectionMap} icon={MapIcon}>
      {data ? (
        <>
          {/* En el teléfono el mapa entero quedaría ilegible: abre a 440 px de
              alto y se recorre arrastrando. */}
          <MapViewport
            key={data.mapId}
            aspect={data.map.aspect}
            initial="fill-height"
            tight
            role="region"
            aria-label={t.mapImageAlt}
            className="h-[440px] rounded-[var(--radius-card)] border border-hairline bg-plaque sm:h-auto sm:[aspect-ratio:var(--aspect)]"
            style={{ '--aspect': data.map.aspect } as CSSProperties}
            extra={(view) => {
              const mine = data.map.tokens[memberId];
              return (
                mine &&
                me && (
                  <button
                    type="button"
                    onClick={() => view.centerOn(mine, Math.max(view.z, 3))}
                    className="absolute bottom-2.5 left-2.5 flex h-11 items-center gap-2 rounded-[var(--radius-pill)] border border-hairline bg-surface pr-3.5 pl-2.5 text-[14px] text-on-surface"
                  >
                    <Medallion name={me.name} accent={me.color} size={26} portrait={me.portrait} initials={initials(me.name)} initialsSize={9} />
                    {t.mapFindMe}
                  </button>
                )
              );
            }}
          >
            <MapCanvas
              map={data.map}
              image={playerCampaignMapImageHref(characterId, memberId, data.mapId, data.imageVersion)}
              members={members!}
              tokenSize={34}
              ping={ping}
              selectedPlace={selected}
              onPlace={setSelected}
            />
          </MapViewport>
          <p className="mt-3 text-[13px] text-text-muted sm:hidden">{t.mapSwipeHint}</p>
        </>
      ) : data === null ? (
        <div className="flex h-[440px] flex-col items-center justify-center gap-3 rounded-[var(--radius-card)] border border-hairline px-4 text-center">
          <MapIcon size={44} strokeWidth={1.5} aria-hidden="true" className="text-text-muted" />
          <p className="text-[15px] text-on-surface">{t.mapNotShown}</p>
        </div>
      ) : query.isError ? (
        <AppErrorView title={t.mapLoadFail} message={t.errorBody} onRetry={() => query.refetch()} />
      ) : (
        <AppBusyLabel label={t.mapLoading} />
      )}

      {place && (
        <AppDialog open onOpenChange={() => setSelected(null)} title={place.name} actions={[{ label: t.close }]} bare sheet>
          <div className="flex flex-col gap-2.5">
            {/* El tirador del lienzo: solo cuando es hoja. */}
            <div aria-hidden="true" className="-mt-3 h-1 w-10 self-center rounded-full bg-hairline sm:hidden" />
            <PlaceCover key={place.id} src={playerPlaceCoverHref(characterId, memberId, place.id)} />
            {/* El lector ya oyó el nombre como título del diálogo. */}
            <p aria-hidden="true" className="font-display text-[20px] break-words text-on-surface">
              {place.name}
            </p>
            {place.tableText && (
              <p className="text-[14px] leading-[1.5] break-words whitespace-pre-line text-on-surface-variant">{place.tableText}</p>
            )}
          </div>
        </AppDialog>
      )}
    </Card>
  );
}

/** La portada del escenario; si el lugar no tiene, queda el hueco. */
function PlaceCover({ src }: { src: string }) {
  const [failed, setFailed] = useState(false);
  return (
    <div className="h-[110px] shrink-0 overflow-hidden rounded-[var(--radius-card)] bg-gold-soft">
      {!failed && <img src={src} alt="" onError={() => setFailed(true)} className="h-full w-full object-cover" />}
    </div>
  );
}
