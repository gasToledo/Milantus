import {
  BookOpen,
  CircleArrowUp,
  Coins,
  House,
  Package,
  RotateCcw,
  Sparkles,
  Swords,
  UserMinus,
  UserPlus,
  UserX,
  type LucideIcon,
} from 'lucide-react';
import { chapterGrants } from '../engine';
import type { UserEvent } from '../api/client';
import type { Texts } from '../i18n/texts';
import type { IconTone, ToastTone } from '../ui/primitives';
import { signed } from '../sheet/format';

/**
 * Catálogo de los mensajes de aviso. El servidor
 * guarda **qué pasó** (`kind` y el `payload`) y esto decide **cómo se dice**:
 * corregir una redacción es cambiar una línea acá, no migrar lo guardado.
 *
 * Un `kind` desconocido devuelve `null` en vez de romper: si el servidor se
 * actualiza antes que la pestaña abierta, el aviso se ignora en silencio.
 */
/** El fin de capítulo se dibuja como diálogo y no como tostada: lleva su
 *  contenido estructurado además del `text` de siempre. */
export interface ChapterNotice {
  title: string;
  campaign: string;
  /** «{personaje} cerró el capítulo con la mesa.», ya armado: el nombre va sin comillas. */
  by: string;
  lines: { icon: LucideIcon; text: string }[];
  characterId?: string;
}

/** La Inspiración Heroica ocupa la pantalla: «es raro y es un regalo del DM». */
export interface InspirationNotice {
  campaign: string;
  character: string;
  characterId?: string;
}

/** Un objeto que mandó el DM: el cofre con lo que trae. */
export interface ItemNotice {
  campaign: string;
  character: string;
  items: string[];
  /** «Agregá el oro desde Inventario.»: qué hacer con lo que trae. */
  waiting: string;
  characterId?: string;
}

/** Renombre que mandó el DM: se anota desde el diálogo o desde la tarjeta. */
export interface RenownNotice {
  campaign: string;
  character: string;
  characterId?: string;
  grantId: string;
  houseId: string;
  houseName: string;
  amount: number;
  reason: string;
}

/** Cómo se muestra un aviso: los cuatro con pantalla propia van de a uno; las
 *  tostadas se juntan en una bandeja si son varias. */
export type EventDisplay = 'toast' | 'chapter' | 'inspiration' | 'item' | 'renown';

export interface EventMessage {
  text: string;
  tone: ToastTone;
  display: EventDisplay;
  /** El ícono de la tostada y de la fila de la bandeja. */
  icon: LucideIcon;
  iconTone: IconTone;
  chapter?: ChapterNotice;
  inspiration?: InspirationNotice;
  item?: ItemNotice;
  renown?: RenownNotice;
}

export function eventMessage(event: UserEvent, t: Texts): EventMessage | null {
  const character = quoted(event.payload.characterName, t);
  const campaign = quoted(event.payload.campaignName, t, t.evtSomeCampaign);
  const toast = (text: string, tone: ToastTone, icon: LucideIcon, iconTone: IconTone): EventMessage => ({
    text,
    tone,
    display: 'toast',
    icon,
    iconTone,
  });

  switch (event.kind) {
    case 'character_linked':
      return toast(t.evtLinked(character, campaign), 'success', UserPlus, 'verdant');
    case 'character_unlinked_by_dm':
      return toast(t.evtUnlinkedByDm(character, campaign), 'info', UserMinus, 'muted');
    case 'character_unlinked_by_owner':
      return toast(t.evtUnlinkedByOwner(character, campaign), 'info', UserMinus, 'muted');
    case 'character_deleted_by_owner':
      return toast(t.evtDeletedByOwner(character, campaign), 'info', UserX, 'muted');
    // Informativo y no de alerta: el personaje sigue en la mesa, solo que con
    // otra ficha.
    case 'character_rebuilt':
      return toast(t.evtRebuiltByOwner(character, campaign), 'info', RotateCcw, 'muted');
    // El DM no le marcó nada en la ficha: el mensaje tiene que decirlo, o el
    // jugador espera encontrar la estrella ya prendida.
    case 'heroic_inspiration_granted':
      return {
        text: t.evtInspiration(campaign, character),
        tone: 'success',
        display: 'inspiration',
        icon: Sparkles,
        iconTone: 'gold',
        inspiration: {
          campaign: plain(event.payload.campaignName, t.evtSomeCampaign),
          character: plain(event.payload.characterName, t.evtSomeCharacter),
          ...ownerSheet(event),
        },
      };
    case 'chapter_completed':
      return chapterCompleted(event, character, campaign, t);
    // Un objeto o el oro dado fuera de un capítulo: llega a la bandeja de Inventario.
    case 'item_granted': {
      const { grantsItems, grantsGold } = event.payload;
      const gold = typeof grantsGold === 'number' && grantsGold > 0;
      const items = gold
        ? [`${grantsGold} ${t.coinAbbrGold}`]
        : Array.isArray(grantsItems)
          ? grantsItems.filter((i): i is string => typeof i === 'string')
          : [];
      const waiting = gold ? t.evtGoldWaiting : t.evtItemsWaiting;
      const text = [
        items.length > 0 ? t.evtItemGranted(items.join(', '), character, campaign) : null,
        waiting,
      ]
        .filter(Boolean)
        .join(' ');
      return {
        text,
        tone: 'success',
        display: 'item',
        icon: gold ? Coins : Package,
        iconTone: gold ? 'gold' : 'verdant',
        item: {
          campaign: plain(event.payload.campaignName, t.evtSomeCampaign),
          character: plain(event.payload.characterName, t.evtSomeCharacter),
          items,
          waiting,
          ...ownerSheet(event),
        },
      };
    }
    case 'renown_granted':
      return renownGranted(event, character, campaign, t);
    // Solo quién y dónde: lo que pasó en el combate es del Registro del DM.
    case 'encounter_finished':
      return toast(t.evtCombatDone(character, campaign), 'info', Swords, 'muted');
    default:
      return null;
  }
}

/** Renombre del DM. Un aviso sin `grantId` o con un monto que no es un entero
 *  no se puede anotar ni descartar: se ignora, como un `kind` desconocido. */
function renownGranted(event: UserEvent, character: string, campaign: string, t: Texts): EventMessage | null {
  const { grantId, houseId, houseName, amount, reason } = event.payload;
  if (typeof grantId !== 'string' || typeof houseId !== 'string' || typeof amount !== 'number' || !Number.isInteger(amount)) return null;
  const house = plain(houseName, houseId);
  return {
    text: t.evtRenown(signed(amount), t.renownHouse(house), campaign, character),
    tone: 'success',
    display: 'renown',
    icon: House,
    iconTone: 'gold',
    renown: {
      campaign: plain(event.payload.campaignName, t.evtSomeCampaign),
      character: plain(event.payload.characterName, t.evtSomeCharacter),
      grantId,
      houseId,
      houseName: house,
      amount,
      reason: plain(reason, ''),
      ...ownerSheet(event),
    },
  };
}

/** Cierre de un capítulo. Con nivel o botín el aviso lo dice y sube de tono: es
 *  lo único accionable que trae. Y traerlo es todo lo que hace: la app no sube
 *  a nadie de nivel ni le suma nada a la bolsa, es la nota del DM para que el
 *  jugador use su propio asistente. */
function chapterCompleted(event: UserEvent, character: string, campaign: string, t: Texts): EventMessage {
  const chapter = quoted(event.payload.chapterName, t, t.evtSomeChapter);
  // Un aviso viejo no trae botín y uno de un servidor más nuevo podría traerlo
  // con otra forma: lo que no sea lo esperado se lee como que no hubo. El nivel
  // no se pasa al motor: es otra línea del aviso.
  const { grantsGold, grantsItems } = event.payload;
  const rewards = chapterGrants({
    id: 'aviso',
    grantsGold: typeof grantsGold === 'number' && grantsGold > 0 ? grantsGold : undefined,
    grantsItems: Array.isArray(grantsItems) ? grantsItems.filter((i) => typeof i === 'string') : undefined,
  });
  const details = [
    ...(rewards ? [{ icon: Coins, text: t.evtTakes(rewards) }] : []),
    ...(event.payload.grantsLevel === true ? [{ icon: CircleArrowUp, text: t.evtCanLevelUp }] : []),
    // Objetos esperando en la bandeja de Inventario: el aviso manda a agregarlos ahí.
    ...(event.payload.hasGrants === true ? [{ icon: Package, text: t.evtItemsWaiting }] : []),
  ];
  const text = [t.evtChapterDone(character, chapter, campaign), ...details.map((d) => d.text)].join(' ');
  return {
    text,
    tone: details.length > 0 ? 'success' : 'info',
    display: 'chapter',
    icon: BookOpen,
    iconTone: 'gold',
    chapter: {
      title: t.evtChapterDoneTitle(plain(event.payload.chapterName, t.evtSomeChapter)),
      campaign: plain(event.payload.campaignName, t.evtSomeCampaign),
      by: t.evtChapterDoneBy(plain(event.payload.characterName, t.evtSomeCharacter)),
      lines: details,
      // Un aviso viejo no lo trae: sin él no se ofrece «Ir a Inventario».
      ...ownerSheet(event),
    },
  };
}

/** Sin comillas: las pantallas las ponen en el título (es) o no las llevan (en). */
function plain(value: unknown, fallback: string): string {
  return typeof value === 'string' && value.trim() !== '' ? value.trim() : fallback;
}

/** La ficha **del dueño del aviso**, que mandó el servidor desde un vínculo ya
 *  autorizado. Un aviso viejo no la trae: sin ella no se ofrece ir a la ficha. */
function ownerSheet(event: UserEvent): { characterId?: string } {
  const { characterId } = event.payload;
  return typeof characterId === 'string' && characterId !== '' ? { characterId } : {};
}

/** Nombre entre comillas, o un genérico si vino vacío (lo borraron entre que
 *  pasó y que se leyó) o no es texto. */
function quoted(value: unknown, t: Texts, fallback = t.evtSomeCharacter): string {
  const text = typeof value === 'string' ? value.trim() : '';
  return text === '' ? fallback : t.evtQuoted(text);
}
