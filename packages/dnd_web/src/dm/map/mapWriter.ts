// Lo que se escribe en el mapa: la acción la aplica el motor, se ve al instante
// en la caché y se guarda en fila, como el guion (`script/scriptWriter.ts`).
import { useMemo } from 'react';
import { useQueryClient, type QueryClient } from '@tanstack/react-query';
import { campaignMapQuery, saveCampaignMap } from '../../api/campaignMap';
import { createSaveQueue } from '../../api/saveQueue';
import { mapEdit, type CampaignMapDoc, type MapAction } from '../../engine';

// 600 ms: un trazo de niebla es una acción por cada punto, y la espera lo junta
// entero en un solo guardado.
const queue = createSaveQueue<{ client: QueryClient; map: CampaignMapDoc }>(async (campaignId, { client, map }) => {
  const { queryKey } = campaignMapQuery(campaignId);
  const stored = client.getQueryData(queryKey);
  if (!stored) return;
  const version = await saveCampaignMap(campaignId, map, stored.version);
  // Una lectura en vuelo traería la versión de antes y el próximo guardado
  // chocaría consigo mismo.
  await client.cancelQueries({ queryKey });
  client.setQueryData(queryKey, (old) => old && { ...old, version });
}, 600);

export function useMapWriter(campaignId: string, onFailed: () => void) {
  const client = useQueryClient();
  return useMemo(() => {
    const { queryKey } = campaignMapQuery(campaignId);
    return {
      edit(action: MapAction): void {
        // La base es lo último que se pidió guardar y no la caché: una relectura
        // en el medio puede haberla atrasado.
        const before = queue.latest(campaignId)?.map ?? client.getQueryData(queryKey)?.map;
        if (!before) return;
        let map: CampaignMapDoc;
        try {
          map = mapEdit(before, action);
        } catch {
          onFailed();
          return;
        }
        void client.cancelQueries({ queryKey });
        client.setQueryData(queryKey, (old) => old && { ...old, map });
        queue.schedule(campaignId, { client, map }, (ok) => {
          if (ok) return;
          // Un 409 (otra pestaña lo cambió) o un corte: lo pendiente se
          // descarta y se relee, porque reintentar volvería a chocar.
          onFailed();
          void queue.drop(campaignId).then(() => client.invalidateQueries({ queryKey }));
        });
      },
      /** Antes de cambiar la imagen: lo pendiente sale primero, porque después
       *  el servidor rechazaría un documento con la proporción vieja. */
      async settle(): Promise<void> {
        await queue.flush(campaignId).catch(() => queue.drop(campaignId));
      },
      /** Antes de quitar el mapa. */
      discard: (): Promise<void> => queue.drop(campaignId),
    };
  }, [client, campaignId, onFailed]);
}
