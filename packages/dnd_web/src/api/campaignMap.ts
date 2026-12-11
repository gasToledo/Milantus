// El mapa de la campaña: su DM (`/api/campaigns/<id>/map`) y, solo para leer, el
// jugador. El documento lo escribe el motor; acá solo viaja.
import { queryOptions } from '@tanstack/react-query';
import type { CampaignMapDoc } from '../engine';
import { ApiError } from './client';
import { toBase64 } from './portraits';

export interface StoredCampaignMap {
  map: CampaignMapDoc;
  /** La del documento: guardar sobre una vieja da 409. */
  version: number;
  /** La de la imagen: va en su URL, que el navegador cachea para siempre. */
  imageVersion: number;
}

const pathFor = (campaignId: string) => `/api/campaigns/${encodeURIComponent(campaignId)}/map`;

async function send(method: 'PUT' | 'DELETE', path: string, body?: unknown): Promise<Response> {
  const response = await fetch(path, {
    method,
    ...(body === undefined ? {} : { headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) }),
  });
  if (!response.ok) throw new ApiError(response.status, path);
  return response;
}

/** `null` es «esta campaña no tiene mapa»: el 404 no es un error. */
export const campaignMapQuery = (campaignId: string) =>
  queryOptions({
    queryKey: ['dm', 'campaigns', campaignId, 'map'] as const,
    queryFn: async ({ signal }): Promise<StoredCampaignMap | null> => {
      const path = pathFor(campaignId);
      const response = await fetch(path, { signal });
      if (response.status === 404) return null;
      if (!response.ok) throw new ApiError(response.status, path);
      return (await response.json()) as StoredCampaignMap;
    },
  });

/** Sube la imagen (la primera crea el mapa). La proporción se mide acá porque el
 *  servidor no decodifica imágenes y de ella sale la grilla de niebla. */
export async function uploadCampaignMap(campaignId: string, file: File): Promise<StoredCampaignMap> {
  const bitmap = await createImageBitmap(file);
  const aspect = bitmap.width / bitmap.height;
  bitmap.close();
  const image = toBase64(new Uint8Array(await file.arrayBuffer()));
  return (await send('PUT', `${pathFor(campaignId)}/image`, { image, aspect })).json() as Promise<StoredCampaignMap>;
}

/** Devuelve la versión nueva. */
export async function saveCampaignMap(campaignId: string, map: CampaignMapDoc, version: number): Promise<number> {
  const response = await send('PUT', pathFor(campaignId), { map, version });
  return ((await response.json()) as { version: number }).version;
}

export async function deleteCampaignMap(campaignId: string): Promise<void> {
  await send('DELETE', pathFor(campaignId));
}

export const campaignMapImageHref = (campaignId: string, imageVersion: number): string =>
  `${pathFor(campaignId)}/image?v=${imageVersion}`;

export interface PlayerCampaignMap {
  /** Ya podado por el servidor: lo oculto y lo tapado por la niebla no viaja. */
  map: CampaignMapDoc;
  imageVersion: number;
  members: { id: string; name: string; classId: string }[];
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

export const playerCampaignMapImageHref = (characterId: string, memberId: string, imageVersion: number): string =>
  `${playerPathFor(characterId, memberId)}/image?v=${imageVersion}`;

/** Sin `?v=`: el servidor la revalida con `ETag`, porque el DM puede cambiar la
 *  portada del escenario sin tocar el mapa. */
export const playerPlaceCoverHref = (characterId: string, memberId: string, placeId: string): string =>
  `${playerPathFor(characterId, memberId)}/places/${encodeURIComponent(placeId)}/cover`;
