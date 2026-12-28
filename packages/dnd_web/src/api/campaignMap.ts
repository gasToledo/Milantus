// Los mapas de la campaña: su DM (`/api/campaigns/<id>/maps`) y, solo para leer,
// el jugador, que recibe nada más que el visible. El documento lo escribe el
// motor; acá solo viaja.
import { queryOptions } from '@tanstack/react-query';
import type { CampaignMapDoc } from '../engine';
import type { PortraitFrame } from '../ui/portrait';
import { ApiError } from './client';
import { toBase64 } from './portraits';

export interface StoredCampaignMap {
  id: string;
  /** De la fila y no del documento: renombrar no sube la versión. */
  name: string;
  map: CampaignMapDoc;
  /** La del documento: guardar sobre una vieja da 409. */
  version: number;
  /** La de la imagen: va en su URL, que el navegador cachea para siempre. */
  imageVersion: number;
}

/** Una fila de la lista: sin el documento, con lo que el selector muestra. */
export interface CampaignMapSummary {
  id: string;
  name: string;
  shared: boolean;
  version: number;
  imageVersion: number;
  /** Lo que el DM está señalando, mientras dura: lo lee `MapScreenPage`. */
  ping?: MapPing;
}

const listPath = (campaignId: string) => `/api/campaigns/${encodeURIComponent(campaignId)}/maps`;
const pathFor = (campaignId: string, mapId: string) => `${listPath(campaignId)}/${encodeURIComponent(mapId)}`;

async function send(method: 'POST' | 'PUT' | 'DELETE', path: string, body?: unknown): Promise<Response> {
  const response = await fetch(path, {
    method,
    ...(body === undefined ? {} : { headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) }),
  });
  if (!response.ok) throw new ApiError(response.status, path);
  return response;
}

async function read<T>(path: string, signal: AbortSignal): Promise<T> {
  const response = await fetch(path, { signal });
  if (!response.ok) throw new ApiError(response.status, path);
  return (await response.json()) as T;
}

/** En el orden en que se crearon. */
export const campaignMapsQuery = (campaignId: string) =>
  queryOptions({
    queryKey: ['dm', 'campaigns', campaignId, 'maps'] as const,
    queryFn: async ({ signal }) => (await read<{ maps: CampaignMapSummary[] }>(listPath(campaignId), signal)).maps,
  });

// `map` en singular para que la clave de la lista no sea prefijo de esta.
export const campaignMapQuery = (campaignId: string, mapId: string) =>
  queryOptions({
    queryKey: ['dm', 'campaigns', campaignId, 'map', mapId] as const,
    queryFn: ({ signal }) => read<StoredCampaignMap>(pathFor(campaignId, mapId), signal),
  });

/** La proporción se mide acá porque el servidor no decodifica imágenes y de ella
 *  sale la grilla de niebla. */
async function imageBody(file: File): Promise<{ image: string; aspect: number }> {
  const bitmap = await createImageBitmap(file);
  const aspect = bitmap.width / bitmap.height;
  bitmap.close();
  return { image: toBase64(new Uint8Array(await file.arrayBuffer())), aspect };
}

/** Nace tapado y oculto. */
export async function createCampaignMap(campaignId: string, name: string, file: File): Promise<StoredCampaignMap> {
  const body = { name, ...(await imageBody(file)) };
  return (await send('POST', listPath(campaignId), body)).json() as Promise<StoredCampaignMap>;
}

/** Cambia la imagen de un mapa. */
export async function uploadCampaignMap(campaignId: string, mapId: string, file: File): Promise<StoredCampaignMap> {
  const body = await imageBody(file);
  return (await send('PUT', `${pathFor(campaignId, mapId)}/image`, body)).json() as Promise<StoredCampaignMap>;
}

/** Devuelve la versión nueva. */
export async function saveCampaignMap(campaignId: string, mapId: string, map: CampaignMapDoc, version: number): Promise<number> {
  const response = await send('PUT', pathFor(campaignId, mapId), { map, version });
  return ((await response.json()) as { version: number }).version;
}

export async function renameCampaignMap(campaignId: string, mapId: string, name: string): Promise<void> {
  await send('PUT', `${pathFor(campaignId, mapId)}/name`, { name });
}

export async function deleteCampaignMap(campaignId: string, mapId: string): Promise<void> {
  await send('DELETE', pathFor(campaignId, mapId));
}

/** «Señalar»: un pulso en ese punto para los jugadores. No toca el documento. */
export async function pingCampaignMap(campaignId: string, mapId: string, spot: { x: number; y: number }): Promise<void> {
  await send('POST', `${pathFor(campaignId, mapId)}/ping`, spot);
}

export const campaignMapImageHref = (campaignId: string, mapId: string, imageVersion: number): string =>
  `${pathFor(campaignId, mapId)}/image?v=${imageVersion}`;

/** El punto señalado. [id] cambia con cada toque: es como se sabe si ya se vio. */
export interface MapPing {
  x: number;
  y: number;
  id: number;
}

export interface PlayerCampaignMap {
  /** Ya podado por el servidor: lo oculto y lo tapado por la niebla no viaja. */
  map: CampaignMapDoc;
  /** Cuál de los mapas de la campaña está en la mesa. */
  mapId: string;
  name: string;
  imageVersion: number;
  /** Los que se ven en el mapa. Un PNJ viene con `name` y `classId` vacíos: el
   *  grupo puede no conocerlo. */
  members: { id: string; name: string; classId: string; portrait: string | null; frame: PortraitFrame | null }[];
  ping?: MapPing;
}

// La ruta del jugador entra por el vínculo y no por la campaña: la campaña que
// recibe no trae su id.
const playerPathFor = (characterId: string, memberId: string) =>
  `/api/characters/${encodeURIComponent(characterId)}/campaigns/${encodeURIComponent(memberId)}/map`;

/** `null` es el 404: oculto y sin mapa responden igual a propósito. */
export const playerCampaignMapQuery = (characterId: string, memberId: string) =>
  queryOptions({
    queryKey: ['characters', characterId, 'campaigns', memberId, 'map'] as const,
    queryFn: async ({ signal }): Promise<PlayerCampaignMap | null> => {
      const path = playerPathFor(characterId, memberId);
      const response = await fetch(path, { signal });
      if (response.status === 404) return null;
      if (!response.ok) throw new ApiError(response.status, path);
      return (await response.json()) as PlayerCampaignMap;
    },
  });

// La ruta es la misma para todos los mapas de la campaña: el id en `v` evita que
// otro mapa con la misma `imageVersion` salga de la caché.
export const playerCampaignMapImageHref = (characterId: string, memberId: string, mapId: string, imageVersion: number): string =>
  `${playerPathFor(characterId, memberId)}/image?v=${encodeURIComponent(mapId)}-${imageVersion}`;

/** El retrato de un compañero que está a la vista en el mapa. */
export const playerMapPortraitHref = (characterId: string, memberId: string, otherId: string, file: string): string =>
  `${playerPathFor(characterId, memberId)}/portraits/${encodeURIComponent(otherId)}/${encodeURIComponent(file)}`;

/** Sin `?v=`: el servidor la revalida con `ETag`, porque el DM puede cambiar la
 *  portada del escenario sin tocar el mapa. */
export const playerPlaceCoverHref = (characterId: string, memberId: string, placeId: string): string =>
  `${playerPathFor(characterId, memberId)}/places/${encodeURIComponent(placeId)}/cover`;
