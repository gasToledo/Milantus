// Quiénes pueden tener ficha en el mapa, para el editor del DM y para la
// pantalla de la mesa.
import { useMemo } from 'react';
import { useCampaignMembers, useCampaignNpcs, useSheetCatalog, useTableCatalog } from '../../api/queries';
import type { CharacterFields } from '../../engine';
import { useLang, useTexts } from '../../i18n/context';
import { classAccent } from '../../sheet/sheetStyle';
import { memberPortrait } from '../../ui/portrait';
import { npcPortrait } from '../npcs/npc';
import type { MapMember } from './MapCanvas';

export function useMapPeople(campaignId: string, npcOrder?: readonly string[]) {
  const t = useTexts();
  const lang = useLang();
  const members = useCampaignMembers(campaignId);
  const catalog = useSheetCatalog(lang);
  const tableCatalog = useTableCatalog(catalog.data, members.data);
  const npcs = useCampaignNpcs(campaignId);
  const players = useMemo<MapMember[]>(
    () =>
      (members.data ?? []).map((m) => {
        const character = m.character as unknown as CharacterFields;
        return {
          id: m.memberId,
          name: character.name,
          color: tableCatalog ? classAccent(tableCatalog, character.classId) : 'var(--gold)',
          portrait: memberPortrait(campaignId, m.memberId, m.character),
        };
      }),
    [members.data, tableCatalog, campaignId],
  );
  // En el orden de la sección PNJ: lo que no figura va al final.
  const cast = useMemo<MapMember[]>(() => {
    const rank = (id: string) => {
      const i = npcOrder?.indexOf(id) ?? -1;
      return i < 0 ? Number.MAX_SAFE_INTEGER : i;
    };
    return (npcs.data ?? [])
      .map((entry) => ({ id: entry.npc.id, name: entry.npc.name ?? '', color: 'var(--gold)', portrait: npcPortrait(entry) }))
      .sort((a, b) => rank(a.id) - rank(b.id));
  }, [npcs.data, npcOrder]);
  // Los jugadores al final: se dibujan encima.
  const people = useMemo(() => [...cast, ...players], [cast, players]);
  // La mesa no lee el nombre de un PNJ, tampoco en sus iniciales: puede no
  // conocerlo. Es lo mismo que le llega al jugador.
  const tablePeople = useMemo(() => [...cast.map((npc) => ({ ...npc, name: t.mapNpc })), ...players], [cast, players, t]);
  return { members, npcs, players, cast, people, tablePeople };
}
