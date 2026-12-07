import {
  ArrowUpCircle,
  Backpack,
  BookOpen,
  FileDown,
  Eye,
  Flag,
  Image,
  Printer,
  ScrollText,
  Share2,
  Swords,
  User,
  type LucideIcon,
} from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { canLevelUp, type CharacterJson } from '../engine';
import { useItemGrants } from '../api/queries';
import { useLang, useTexts } from '../i18n/context';
import { characterHref, levelUpHref, portraitHref, rosterHref, SHEET_TABS, type SheetTab } from '../router';
import type { Texts } from '../i18n/texts';
import { Medallion } from '../ui/Medallion';
import { PrintSheet, usePrintSheet } from './PrintSheet';
import { downloadSheetMarkdown } from './aiExport';
import { ownPortrait } from '../ui/portrait';
import { NavGroup, NavItem, SidebarBack, ThemeMenu, VersionLabel } from '../ui/Shell';
import { accentFor, classesOf, type SheetModel } from './model';
import { ShareDialog } from './ShareDialog';

export const TAB_ICONS: Record<SheetTab, LucideIcon> = {
  personaje: User,
  combate: Swords,
  inventario: Backpack,
  campana: Flag,
  diario: BookOpen,
  // El mismo ícono que la tarjeta del trasfondo en el Diario.
  trasfondo: ScrollText,
};

/**
 * El panel de una pantalla de adentro (`SidebarBackButton` + navegación de la
 * ficha): «volver», la tarjeta del personaje, las secciones y las acciones.
 * Las cinco secciones son pestañas. Imprimir es de acá (`PrintSheet`);
 * subir de nivel y el retrato son pantallas propias (`LevelUpWizard`,
 * `PortraitPage`); compartir abre `ShareDialog`, que emite el código.
 */
/** Lo que el panel marca como activo: una pestaña, o el retrato o la subida
 *  de nivel, que son pantallas propias con su ítem. */
export type SheetPanelActive = SheetTab | 'portrait' | 'levelUp';

export function SheetPanel({ model, tab }: { model: SheetModel; tab: SheetPanelActive }) {
  const t = useTexts();
  const lang = useLang();
  const { character, sheet } = model;
  const classes = classesOf(model)
    .map((c) => t.classLevel(c.name, c.level))
    .join(' / ');
  const id = character.id;
  const printing = usePrintSheet();
  // Los regalos del DM esperando en Inventario: solo en la ficha propia.
  const waiting = useItemGrants(id, model.write !== undefined).data?.length ?? 0;
  const [sharing, setSharing] = useState(false);

  return (
    <>
      <SidebarBack href={rosterHref()} back={false} />

      {/* La tarjeta no es un enlace: ya se está en la ficha. */}
      <div className="plaque flex items-center gap-2.5 px-2.5 py-2">
        <Medallion name={character.name} accent={accentFor(model)} size={38} portrait={ownPortrait(character)} viewable />
        <div className="min-w-0">
          <p className="truncate text-[13.5px] font-medium text-on-surface">{character.name}</p>
          <p className="mt-0.5 truncate text-[11px] text-text-muted">{t.miniClassLine(classes, sheet.level)}</p>
        </div>
      </div>

      <NavGroup label={t.sheetNavLabel}>
        {SHEET_TABS.map((tabId) => (
          <li key={tabId}>
            <NavItem
              href={characterHref(id, tabId)}
              icon={TAB_ICONS[tabId]}
              label={tabLabel(t, tabId)}
              active={tab === tabId}
              badge={tabId === 'inventario' && waiting > 0 ? waiting : undefined}
              internal
            />
          </li>
        ))}
      </NavGroup>

      <NavGroup label={t.sheetActionsLabel}>
        <li>
          <NavItem href={portraitHref(id)} icon={Image} label={t.actionPortrait} active={tab === 'portrait'} internal />
        </li>
        <li>
          {/* En el nivel máximo no hay a dónde ir: el tope lo dice el motor. */}
          {canLevelUp(character as unknown as CharacterJson) ? (
            <NavItem href={levelUpHref(id)} icon={ArrowUpCircle} label={t.actionLevelUp} active={tab === 'levelUp'} internal />
          ) : (
            <NavItem icon={ArrowUpCircle} label={t.levelMaxReached} disabled />
          )}
        </li>
        <li>
          <NavItem onSelect={() => setSharing(true)} icon={Share2} label={t.actionShare} />
        </li>
        <li>
          <NavItem onSelect={printing.print} icon={Printer} label={t.actionPrint} />
        </li>
        <li>
          <NavItem onSelect={() => downloadSheetMarkdown(model, t, lang, { withDiary: true })} icon={FileDown} label={t.actionExportAi} />
        </li>
      </NavGroup>
      {sharing && <ShareDialog characterId={id} characterName={character.name} onClose={() => setSharing(false)} />}
      {printing.printing && <PrintSheet model={model} onDone={printing.done} />}
    </>
  );
}

/** El pie liviano (`SidebarLightFooter`): «Solo lectura» —o, en la ficha
 *  propia, el estado del guardado ([status])—, el tema y la versión. Ajustes y
 *  la cuenta quedan a un «volver» de distancia. */
export function SheetFooter({ version, status }: { version: string | null | undefined; status?: ReactNode }) {
  const t = useTexts();
  return (
    <div className="flex items-center justify-between gap-2">
      {status ?? (
        <span className="inline-flex items-center gap-1.5 rounded-[var(--radius-pill)] border border-hairline px-2.5 py-1 text-[11.5px] text-on-surface-variant">
          <Eye size={13} aria-hidden="true" />
          {t.readOnly}
        </span>
      )}
      <div className="flex items-center gap-2">
        <VersionLabel version={version} />
        <ThemeMenu />
      </div>
    </div>
  );
}

export function tabLabel(t: Texts, tab: SheetTab): string {
  switch (tab) {
    case 'personaje':
      return t.tabCharacter;
    case 'combate':
      return t.tabCombat;
    case 'inventario':
      return t.navInventory;
    case 'campana':
      return t.navCampaign;
    case 'diario':
      return t.navDiary;
    case 'trasfondo':
      return t.diaryBackground;
  }
}
