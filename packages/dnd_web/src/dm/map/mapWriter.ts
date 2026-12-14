// Lo que se escribe en un mapa: la acción la aplica el motor, se ve al instante
// en la caché y se guarda en fila, como el guion (`script/scriptWriter.ts`).
import { useMemo } from 'react';
import { useQueryClient, type QueryClient } from '@tanstack/react-query';
import { campaignMapQuery, campaignMapsQuery, saveCampaignMap } from '../../api/campaignMap';
import { createSaveQueue } from '../../api/saveQueue';
import { mapEdit, type CampaignMapDoc, type MapAction } from '../../engine';

// 600 ms: un trazo de niebla es una acción por cada punto, y la espera lo junta
// entero en un solo guardado. La fila va por mapa.
const queue = createSaveQueue<{ client: QueryClient; campaignId: string; map: CampaignMapDoc }>(async (mapId, { client, campaignId, map }) => {
  const { queryKey } = campaignMapQuery(campaignId, mapId);
  const stored = client.getQueryData(queryKey);
  if (!stored) return;
  const version = await saveCampaignMap(campaignId, mapId, map, stored.version);
  // Una lectura en vuelo traería la versión de antes y el próximo guardado
  // chocaría consigo mismo.
  await client.cancelQueries({ queryKey });
  client.setQueryData(queryKey, (old) => old && { ...old, version });

  const list = campaignMapsQuery(campaignId).queryKey;
  const maps = client.getQueryData(list) ?? [];
  if (maps.find((m) => m.id === mapId)?.shared === map.shared) return;
  // Al ponerlo en la mesa, el servidor apaga el que estaba y le sube la
  // versión: su copia se descarta, o la próxima edición ahí daría 409.
  if (map.shared) {
    for (const other of maps.filter((m) => m.shared && m.id !== mapId)) {
      void client.resetQueries({ queryKey: campaignMapQuery(campaignId, other.id).queryKey });
    }
  }
  await client.invalidateQueries({ queryKey: list });
}, 600);

export function useMapWriter(campaignId: string, mapId: string, onFailed: () => void) {
  const client = useQueryClient();
  return useMemo(() => {
    const { queryKey } = campaignMapQuery(campaignId, mapId);
    return {
      edit(action: MapAction): void {
        // La base es lo último que se pidió guardar y no la caché: una relectura
        // en el medio puede haberla atrasado.
        const before = queue.latest(mapId)?.map ?? client.getQueryData(queryKey)?.map;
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
        queue.schedule(mapId, { client, campaignId, map }, (ok) => {
          if (ok) return;
          // Un 409 (otra pestaña lo cambió) o un corte: lo pendiente se
          // descarta y se relee, porque reintentar volvería a chocar. La lista
          // también: si el choque fue con otro mapa que se puso en la mesa, la
          // marca «En la mesa» del selector quedaría en el equivocado.
          onFailed();
          void queue.drop(mapId).then(() =>
            Promise.all([
              client.invalidateQueries({ queryKey }),
              client.invalidateQueries({ queryKey: campaignMapsQuery(campaignId).queryKey }),
            ]),
          );
        });
      },
      /** Antes de cambiar la imagen o de pasar a otro mapa: lo pendiente sale
       *  primero, porque después el servidor lo rechazaría (proporción vieja, o
       *  una versión que el otro mapa acaba de subir). */
      async settle(): Promise<void> {
        await queue.flush(mapId).catch(() => queue.drop(mapId));
      },
      /** Antes de borrar el mapa. */
      discard: (): Promise<void> => queue.drop(mapId),
    };
  }, [client, campaignId, mapId, onFailed]);
}
