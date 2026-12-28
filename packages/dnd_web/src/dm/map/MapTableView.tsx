import { useEffect, useMemo, useState } from 'react';
import * as Dialog from '@radix-ui/react-dialog';
import { Maximize, Minimize, X } from 'lucide-react';
import type { MapPing } from '../../api/campaignMap';
import { mapPlayerView, type CampaignMapDoc } from '../../engine';
import { useTexts } from '../../i18n/context';
import { useWakeLock } from '../../ui/wakeLock';
import { MapCanvas, type MapMember } from './MapCanvas';
import { MapViewport } from './MapViewport';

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
export function MapTable({ map, image, members, ping }: TableProps) {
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
export function FullscreenButton() {
  const t = useTexts();
  const [on, setOn] = useState(() => document.fullscreenElement !== null);
  useEffect(() => {
    const sync = () => setOn(document.fullscreenElement !== null);
    document.addEventListener('fullscreenchange', sync);
    return () => {
      document.removeEventListener('fullscreenchange', sync);
      // Al volver al editor no tiene que quedar puesta.
      if (document.fullscreenElement) void document.exitFullscreen().catch(() => {});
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
 * «Mostrar a la mesa»: el mapa a pantalla completa, para girar la pantalla hacia
 * los jugadores, como el del PNJ. No tiene ruta ni le manda nada a nadie; la que
 * se deja fija en otra pantalla es `MapScreenPage`.
 */
export function MapTableView({ onClose, ...table }: TableProps & { onClose: () => void }) {
  const t = useTexts();
  return (
    <Dialog.Root open onOpenChange={(open) => !open && onClose()}>
      <Dialog.Portal>
        <Dialog.Content data-map-table className="pop-overlay fixed inset-0 z-50 flex items-center justify-center bg-plaque outline-none">
          <Dialog.Title className="sr-only">{t.npcShowTable}</Dialog.Title>
          <Dialog.Description className="sr-only">{t.mapImageAlt}</Dialog.Description>
          {/* Antes que el mapa, y «Volver» primero: es lo que toma el foco al abrir. */}
          <div className="absolute top-5 right-5 z-10 flex flex-row-reverse gap-2">
            <Dialog.Close className={CONTROL}>
              <X size={16} aria-hidden="true" />
              {t.mapBack}
            </Dialog.Close>
            <FullscreenButton />
          </div>
          <MapTable {...table} />
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
