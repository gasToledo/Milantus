// La capa de datos: un `useQuery` por recurso de la API, y nada más. TanStack
// Query da lo que antes cada pantalla hacía a mano (cargando / error /
// reintentar, abortar al desmontar) y además caché entre pantallas: el
// catálogo y la lista de personajes que bajó el dashboard sirven tal cual
// para la ficha. El contrato de la API no cambia: las funciones de
// `client.ts` siguen siendo las que piden.
import { useMemo } from 'react';
import { QueryClient, useQuery, useQueryClient, type UseQueryResult } from '@tanstack/react-query';
import type { Catalog } from '../engine';
import type { Lang } from '../i18n/texts';
import { playerCampaignMapQuery } from './campaignMap';
import { loadCatalog } from './catalog';
import { fetchHomebrew, mergeHomebrew, withTableHomebrew, type HomebrewContent } from './homebrew';
import {
  ApiError,
  fetchAccount,
  fetchMcpConnection,
  fetchCampaignChapters,
  fetchCharacterShares,
  fetchItemGrants,
  fetchRenownGrants,
  fetchCampaignEncounter,
  fetchCampaignMembers,
  type CampaignMember,
  fetchCampaignNotebook,
  fetchLevelUpSheets,
  fetchChapterScript,
  fetchCampaignNpcs,
  fetchDmCampaigns,
  fetchNpc,
  fetchNpcs,
  fetchPlayerCampaigns,
  fetchRoster,
  fetchRosterSettings,
  fetchScript,
  fetchScripts,
  fetchTurn,
  type TurnStatus,
} from './client';

export function createQueryClient(): QueryClient {
  return new QueryClient({
    defaultOptions: {
      queries: {
        // Un 4xx no se arregla reintentando (sin sesión, no es tuyo): se
        // muestra enseguida. Un 5xx o la red caída, dos intentos más con la
        // espera creciente de fábrica: el túnel a veces corta un pedido.
        retry: (failures, error) =>
          !(error instanceof ApiError && error.status < 500) && failures < 2,
        // Solo lectura y una sola pestaña: volver a la ventana no tiene por
        // qué disparar pedidos. Lo que cambie en el servidor se ve al recargar
        // o al pasar el minuto de `staleTime`.
        refetchOnWindowFocus: false,
        staleTime: 60_000,
      },
    },
  });
}

export const queryKeys = {
  account: ['account'] as const,
  rosterSettings: ['settings', 'roster'] as const,
  mcpConnection: ['mcp'] as const,
  roster: ['characters'] as const,
  catalog: (lang: Lang) => ['catalog', lang] as const,
  homebrew: ['homebrew'] as const,
  playerCampaigns: (characterId: string) => ['characters', characterId, 'campaigns'] as const,
  // Sin el prefijo 'characters': `roster` lo es, `writer.ts` lo cancela en cada
  // acción y otras pantallas lo invalidan; estas no tienen que moverse con él.
  characterShares: (characterId: string) => ['shares', characterId] as const,
  // No empieza con 'characters': `roster` es ese prefijo y lo invalida todo.
  itemGrants: (characterId: string) => ['itemGrants', characterId] as const,
  renownGrants: (characterId: string) => ['renownGrants', characterId] as const,
  turn: (characterId: string) => ['turn', characterId] as const,
  dmCampaigns: ['dm', 'campaigns'] as const,
  campaignMembers: (campaignId: string) => ['dm', 'campaigns', campaignId, 'members'] as const,
  campaignNotebook: (campaignId: string) => ['dm', 'campaigns', campaignId, 'notebook'] as const,
  levelUpSheets: (campaignId: string, entryId: string) => ['dm', 'campaigns', campaignId, 'levelUp', entryId] as const,
  campaignChapters: (campaignId: string) => ['dm', 'campaigns', campaignId, 'chapters'] as const,
  chapterScript: (campaignId: string, chapterId: string) => ['dm', 'campaigns', campaignId, 'script', chapterId] as const,
  scripts: ['dm', 'scripts'] as const,
  script: (id: string) => ['dm', 'scripts', id] as const,
  campaignEncounter: (campaignId: string) => ['dm', 'campaigns', campaignId, 'encounter'] as const,
  campaignNpcs: (campaignId: string) => ['dm', 'campaigns', campaignId, 'npcs'] as const,
  npcs: ['dm', 'npcs'] as const,
  npc: (id: string) => ['dm', 'npcs', id] as const,
};

/** `null` = sin sesión (un 401 no es un error, ver `fetchAccount`). */
export const useAccount = () =>
  useQuery({ queryKey: queryKeys.account, queryFn: ({ signal }) => fetchAccount(signal) });

export const useRoster = () =>
  useQuery({ queryKey: queryKeys.roster, queryFn: ({ signal }) => fetchRoster(signal) });

/** No cambia mientras el servidor no se reinicie. */
export const useMcpConnection = () =>
  useQuery({
    queryKey: queryKeys.mcpConnection,
    queryFn: ({ signal }) => fetchMcpConnection(signal),
    staleTime: Infinity,
  });

export const useRosterSettings = () =>
  useQuery({
    queryKey: queryKeys.rosterSettings,
    queryFn: ({ signal }) => fetchRosterSettings(signal),
  });

/** El SRD no cambia mientras la página está abierta (cambia con un
 *  despliegue, que recarga): no vence nunca. */
export const useCatalog = (lang: Lang) =>
  useQuery({
    queryKey: queryKeys.catalog(lang),
    queryFn: ({ signal }) => loadCatalog(lang, signal),
    staleTime: Infinity,
  });

/** Solo se pide al abrir la pestaña Campaña: es lo único que la usa. */
export const usePlayerCampaigns = (characterId: string) =>
  useQuery({
    queryKey: queryKeys.playerCampaigns(characterId),
    queryFn: ({ signal }) => fetchPlayerCampaigns(characterId, signal),
  });

/**
 * El mapa de una mesa, visto por el jugador. Cada 5 s: el DM destapa niebla o lo
 * hace visible en plena sesión y tiene que aparecer a los pocos segundos; un
 * mapa sin cambios cuesta un 304. Sigue consultando con 404, así aparece solo
 * cuando el DM lo enciende. Con la pestaña oculta pausa, como `useTurnStatus`
 * fuera de combate.
 */
export const usePlayerCampaignMap = (characterId: string, memberId: string) =>
  useQuery({
    ...playerCampaignMapQuery(characterId, memberId),
    refetchInterval: 5_000,
    refetchIntervalInBackground: false,
    staleTime: 0,
  });

/** Con qué campañas está compartido el personaje (el diálogo de Compartir). */
export const useCharacterShares = (characterId: string) =>
  useQuery({
    queryKey: queryKeys.characterShares(characterId),
    queryFn: ({ signal }) => fetchCharacterShares(characterId, signal),
  });

/**
 * El turno del personaje en el combate abierto de alguna mesa, para el cartel
 * de la ficha. Se consulta con `refetchInterval` y **nunca** por la cola de
 * avisos (`events/PendingEvents.tsx`): el turno es estado efímero («esto es
 * verdad ahora»), no un hecho pasado que haya que entregar una sola vez. Si
 * viajara por esa cola, una ronda vieja dejaría avisos de «es tu turno»
 * acumulados para siempre.
 *
 * Cada 20 s fuera de combate y cada 5 s con uno abierto. Fuera de combate,
 * con la pestaña oculta pausa: un teléfono con la ficha en segundo plano no
 * tiene por qué gastar batería ni datos, y al volver `refetchOnWindowFocus` lo
 * pone al día. En combate sigue aunque la pestaña esté oculta: el título de la
 * pestaña y la vibración (`TurnBanner`) son justamente para quien no está
 * mirando.
 */
export function useTurnStatus(characterId: string, enabled: boolean) {
  // Lo último que se supo: la consulta misma redibuja al cambiar, así que leer
  // la caché alcanza para decidir si seguir en segundo plano.
  const last = useQueryClient().getQueryData<TurnStatus>(queryKeys.turn(characterId)) ?? 'none';
  return useQuery({
    queryKey: queryKeys.turn(characterId),
    queryFn: ({ signal }) => fetchTurn(characterId, signal),
    enabled,
    refetchInterval: (q) => ((q.state.data ?? 'none') === 'none' ? 20_000 : 5_000),
    refetchIntervalInBackground: last !== 'none',
    refetchOnWindowFocus: true,
    staleTime: 0,
    // No poder leerlo no interrumpe la ficha: se reintenta en el próximo ciclo.
    retry: false,
  });
}

/** Las campañas que dirige la cuenta: el panel del Modo DM y su contenido. Solo
 *  se piden dentro del Modo DM: el Modo Jugador no las necesita. */
export const useDmCampaigns = ({ enabled = true }: { enabled?: boolean } = {}) =>
  useQuery({ queryKey: queryKeys.dmCampaigns, queryFn: ({ signal }) => fetchDmCampaigns(signal), enabled });

/** La Mesa: las fichas vinculadas a [campaignId], leídas en vivo del jugador.
 *  Con [every] se vuelven a leer cada tantos ms: el jugador anota daño,
 *  condiciones y estados en su ficha y el DM lo tiene que ver sin recargar
 *  (5 s en combate, más espaciado fuera de él; lo elige quien muestra).
 *  `refetchIntervalInBackground` queda apagado: con la pestaña oculta no se
 *  pide nada, y al volver a ella `refetchOnWindowFocus` la pone al día. */
export const useCampaignMembers = (campaignId: string, { every }: { every?: number } = {}) =>
  useQuery({
    queryKey: queryKeys.campaignMembers(campaignId),
    queryFn: ({ signal }) => fetchCampaignMembers(campaignId, signal),
    refetchInterval: every ?? false,
    refetchIntervalInBackground: false,
    refetchOnWindowFocus: every !== undefined,
  });

/** Cada cuánto se releen las fichas de la Mesa: en combate el DM sigue los PG
 *  golpe a golpe; fuera de él alcanza con ver una condición o un estado sin
 *  tocar F5. */
export const membersPollMs = (inCombat: boolean) => (inCombat ? 5_000 : 10_000);

/** Los capítulos de la campaña, con el objetivo que solo ve su DM. */
export const useCampaignChapters = (campaignId: string) =>
  useQuery({
    queryKey: queryKeys.campaignChapters(campaignId),
    queryFn: ({ signal }) => fetchCampaignChapters(campaignId, signal),
  });

/** El registro del DM: notas, combates cerrados y subidas de nivel. */
export const useCampaignNotebook = (campaignId: string) =>
  useQuery({
    queryKey: queryKeys.campaignNotebook(campaignId),
    queryFn: ({ signal }) => fetchCampaignNotebook(campaignId, signal),
  });

/** Las dos fichas de una subida de nivel. Son una foto: no cambian nunca. */
export const useLevelUpSheets = (campaignId: string, entryId: string) =>
  useQuery({
    queryKey: queryKeys.levelUpSheets(campaignId, entryId),
    queryFn: ({ signal }) => fetchLevelUpSheets(campaignId, entryId, signal),
    staleTime: Infinity,
  });

/** El guion de un capítulo. Con `chapterId: null` («Sin capítulo») no pide nada. */
export const useChapterScript = (campaignId: string, chapterId: string | null) =>
  useQuery({
    queryKey: queryKeys.chapterScript(campaignId, chapterId ?? ''),
    queryFn: ({ signal }) => fetchChapterScript(campaignId, chapterId!, signal),
    enabled: chapterId !== null,
  });

/** Los guiones de la Biblioteca de la cuenta. */
export const useScripts = () => useQuery({ queryKey: queryKeys.scripts, queryFn: ({ signal }) => fetchScripts(signal) });

/** Un guion de la Biblioteca. Un 404 es la pantalla «No se encontró». */
export const useScript = (id: string) =>
  useQuery({ queryKey: queryKeys.script(id), queryFn: ({ signal }) => fetchScript(id, signal) });

/**
 * El combate abierto de la campaña (`null` si no hay). No se sondea: lo escribe
 * solo el DM, y sondearlo pisaría lo que está tecleando; lo que cambia solo son
 * los PG de los jugadores (`useCampaignMembers` con `membersPollMs`).
 */
export const useCampaignEncounter = (campaignId: string) =>
  useQuery({
    queryKey: queryKeys.campaignEncounter(campaignId),
    queryFn: ({ signal }) => fetchCampaignEncounter(campaignId, signal),
  });

/** Los PNJ de la campaña, con su estado y sus PG en ella. */
export const useCampaignNpcs = (campaignId: string) =>
  useQuery({
    queryKey: queryKeys.campaignNpcs(campaignId),
    queryFn: ({ signal }) => fetchCampaignNpcs(campaignId, signal),
  });

/** La biblioteca de PNJ de la cuenta: una herramienta del DM, no de una
 *  campaña. */
export const useNpcs = () => useQuery({ queryKey: queryKeys.npcs, queryFn: ({ signal }) => fetchNpcs(signal) });

/** Un PNJ de la cuenta, con sus campañas y su ficha. Un 404 (ajeno o
 *  inexistente) no se reintenta: es la pantalla «No se encontró». */
export const useNpc = (id: string) =>
  useQuery({ queryKey: queryKeys.npc(id), queryFn: ({ signal }) => fetchNpc(id, signal) });

export const useHomebrew = () =>
  useQuery({ queryKey: queryKeys.homebrew, queryFn: ({ signal }) => fetchHomebrew(signal) });

/**
 * El catálogo con el que se calcula una ficha: el SRD en [lang] con el
 * homebrew de la cuenta encima. Toda pantalla que llame a
 * `computeSheet` usa este y no `useCatalog`: con el oficial solo, un
 * personaje con un arma propia pierde ese ataque. La fusión se hace una vez
 * por par de datos (ver `merged`).
 */
// La última fusión, compartida entre pantallas: el motor reconoce el catálogo
// por identidad del objeto (`catalogJson` en `engine/index.ts`), y fusionar de
// nuevo al pasar del dashboard a la ficha le haría serializar 1,5 MB otra vez.
let lastMerge: { catalog: Catalog; homebrew: HomebrewContent; merged: Catalog } | null = null;
function merged(catalog: Catalog, homebrew: HomebrewContent): Catalog {
  if (lastMerge?.catalog !== catalog || lastMerge.homebrew !== homebrew) {
    lastMerge = { catalog, homebrew, merged: mergeHomebrew(catalog, homebrew) };
  }
  return lastMerge.merged;
}

export function useSheetCatalog(lang: Lang): {
  data: Catalog | undefined;
  queries: UseQueryResult<unknown>[];
} {
  const catalog = useCatalog(lang);
  const homebrew = useHomebrew();
  const data = catalog.data && homebrew.data ? merged(catalog.data, homebrew.data) : undefined;
  return { data, queries: [catalog, homebrew] };
}

// Compartida entre la Mesa, el Combate y la ficha de un miembro, por lo mismo
// que `lastMerge`. El sondeo conserva la identidad de lo que no cambió.
let lastTable: { base: Catalog; shared: HomebrewContent[]; merged: Catalog } | null = null;
function tableCatalog(base: Catalog, members: CampaignMember[]): Catalog {
  const shared = members.flatMap((m) => (m.homebrew ? [m.homebrew] : []));
  const last = lastTable;
  if (last?.base === base && last.shared.length === shared.length && shared.every((h, i) => h === last.shared[i])) return last.merged;
  const merged = withTableHomebrew(base, shared);
  lastTable = { base, shared, merged };
  return merged;
}

/**
 * El catálogo con el que el DM calcula las fichas de su mesa: el suyo
 * ([base]) con el homebrew que ellas usan. Es para leer fichas: lo que
 * el DM elige o edita sigue saliendo de `useSheetCatalog`.
 */
export const useTableCatalog = (base: Catalog | undefined, members: CampaignMember[] | undefined): Catalog | undefined =>
  useMemo(() => (base && members ? tableCatalog(base, members) : undefined), [base, members]);

/** La bandeja de renombre que el DM le avisó al personaje: del dueño, como la de
 *  objetos. */
export const useRenownGrants = (characterId: string, enabled: boolean) =>
  useQuery({
    queryKey: queryKeys.renownGrants(characterId),
    queryFn: ({ signal }) => fetchRenownGrants(characterId, signal),
    enabled,
  });

/** La bandeja de objetos que el DM le dio al personaje. Solo la ficha propia la
 *  pide ([enabled]): es del dueño y nadie más la lee. */
export const useItemGrants = (characterId: string, enabled: boolean) =>
  useQuery({
    queryKey: queryKeys.itemGrants(characterId),
    queryFn: ({ signal }) => fetchItemGrants(characterId, signal),
    enabled,
  });
