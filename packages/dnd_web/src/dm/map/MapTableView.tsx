import { useMemo } from 'react';
import * as Dialog from '@radix-ui/react-dialog';
import { X } from 'lucide-react';
import type { MapPing } from '../../api/campaignMap';
import { mapPlayerView, type CampaignMapDoc } from '../../engine';
import { useTexts } from '../../i18n/context';
import { MapCanvas, type MapMember } from './MapCanvas';
import { MapViewport } from './MapViewport';

/**
 * «Mostrar a la mesa»: el mapa a pantalla completa, para girar la pantalla hacia
 * los jugadores, como el del PNJ. Dibuja lo que da `mapPlayerView`, así que un
 * lugar oculto o bajo la niebla no está ni siquiera tapado. No tiene ruta ni le
 * manda nada a nadie.
 */
export function MapTableView({
  map,
  image,
  members,
  ping,
  onClose,
}: {
  map: CampaignMapDoc;
  image: string;
  members: readonly MapMember[];
  ping: MapPing | null;
  onClose: () => void;
}) {
  const t = useTexts();
  const seen = useMemo(() => mapPlayerView(map), [map]);
  return (
    <Dialog.Root open onOpenChange={(open) => !open && onClose()}>
      <Dialog.Portal>
        <Dialog.Content data-map-table className="pop-overlay fixed inset-0 z-50 flex items-center justify-center bg-plaque outline-none">
          <Dialog.Title className="sr-only">{t.npcShowTable}</Dialog.Title>
          <Dialog.Description className="sr-only">{t.mapImageAlt}</Dialog.Description>
          {/* Antes que el mapa: es lo que toma el foco al abrir. */}
          <Dialog.Close className="absolute top-5 right-5 z-10 flex h-11 items-center gap-2 rounded-[var(--radius-pill)] border border-hairline bg-surface px-4 text-[14px] text-on-surface opacity-85 hover:text-gold hover:opacity-100">
            <X size={16} aria-hidden="true" />
            {t.mapBack}
          </Dialog.Close>
          {/* El mapa entero a la vista: manda el lado que primero toca el borde. */}
          <div style={{ width: `min(100vw, calc(100dvh * ${seen.aspect}))` }}>
            <MapViewport aspect={seen.aspect} initial="fit" large style={{ aspectRatio: seen.aspect }}>
              <MapCanvas map={seen} image={image} members={members} ping={ping} large />
            </MapViewport>
          </div>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
