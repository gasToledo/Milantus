import { useState, type CSSProperties } from 'react';
import { Map as MapIcon } from 'lucide-react';
import { playerCampaignMapImageHref, playerPlaceCoverHref } from '../api/campaignMap';
import { usePlayerCampaignMap } from '../api/queries';
import { MapCanvas } from '../dm/map/MapCanvas';
import type { Catalog } from '../engine';
import { useTexts } from '../i18n/context';
import { AppDialog } from '../ui/AppDialog';
import { Card } from '../ui/Card';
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

  return (
    <Card id={`map-${memberId}`} title={data ? t.mapTitleFor(data.name) : t.dmSectionMap} icon={MapIcon}>
      {data ? (
        <>
          {/* En el teléfono el mapa entero quedaría ilegible: ocupa 440 px de
              alto y se recorre de costado. */}
          <div
            role="region"
            tabIndex={0}
            aria-label={t.mapImageAlt}
            className="overflow-auto rounded-[var(--radius-card)] border border-hairline bg-plaque"
          >
            <div className="mx-auto w-[calc(440px*var(--aspect))] sm:w-full" style={{ '--aspect': data.map.aspect } as CSSProperties}>
              <MapCanvas
                map={data.map}
                image={playerCampaignMapImageHref(characterId, memberId, data.mapId, data.imageVersion)}
                members={data.members.map((m) => ({ id: m.id, name: m.name, color: classAccent(catalog, m.classId) }))}
                selectedPlace={selected}
                onPlace={setSelected}
              />
            </div>
          </div>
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
