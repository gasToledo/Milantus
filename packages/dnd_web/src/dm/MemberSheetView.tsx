import { useEffect, useMemo } from 'react';
import { FileDown } from 'lucide-react';
import type { DmCampaign } from '../api/client';
import { membersPollMs, useCampaignMembers, useSheetCatalog, useTableCatalog } from '../api/queries';
import { useLang, useTexts } from '../i18n/context';
import { dmCampaignHref, dmMemberHref, MEMBER_SHEET_TABS, navigate, type SheetTab } from '../router';
import { downloadSheetMarkdown } from '../sheet/aiExport';
import { computeModel } from '../sheet/compute';
import { SheetTabs } from '../sheet/SheetTabs';
import { accentFor, type SheetModel } from '../sheet/model';
import { Tooltip } from '../ui/primitives';
import { BackButton, backLabelFor } from '../ui/BackButton';
import { Medallion } from '../ui/Medallion';
import { memberPortrait } from '../ui/portrait';
import { AppBusyLabel, AppEmptyState, AppErrorView } from '../ui/status';

/**
 * Las notas de los objetos son del jugador: las escribió sin que el DM las
 * leyera. Se sacan después de calcular, ya sobre la ficha migrada. Es qué se
 * muestra y no una barrera: la consulta de la Mesa trae la ficha entera.
 */
function withoutItemNotes(model: SheetModel): SheetModel {
  const { inventory } = model.character as unknown as { inventory?: { note?: string }[] };
  if (!inventory) return model;
  const character = { ...model.character, inventory: inventory.map((e) => ({ ...e, note: '' })) };
  return { ...model, character };
}

/**
 * La ficha completa de un jugador de la Mesa, de solo lectura: la misma ficha
 * que ve el jugador, con las pestañas que
 * sirven en combate, el inventario y el trasfondo (`MEMBER_SHEET_TABS`). El DM no escribe la ficha de otra cuenta: no hay ningún
 * control, y la ficha se lee de la misma consulta que la Mesa (`GET
 * /api/campaigns/:id/members`), sin otra puerta entre cuentas.
 *
 * Se lee al entrar y no se sondea: un espacio de conjuro que
 * cambia solo, sin que pase nada delante del DM, se lee como un error.
 */
export function MemberSheetView({
  campaign,
  memberId,
  tab,
}: {
  campaign: DmCampaign;
  memberId: string;
  tab: SheetTab | null;
}) {
  const t = useTexts();
  const lang = useLang();
  // La ficha del jugador se relee sola, como la Mesa: sin F5 para ver lo que anotó.
  const members = useCampaignMembers(campaign.id, { every: membersPollMs(false) });
  const catalog = useSheetCatalog(lang);
  const tableCatalog = useTableCatalog(catalog.data, members.data);

  useEffect(() => {
    if (tab === null) navigate(dmMemberHref(campaign.id, memberId), { replace: true });
  }, [campaign.id, memberId, tab]);

  const raw = members.data?.find((m) => m.memberId === memberId)?.character ?? null;
  // El catálogo del DM más el homebrew que la ficha usa, el mismo de la Mesa.
  const computed = useMemo(() => {
    if (!raw || !tableCatalog) return null;
    const c = computeModel(raw, tableCatalog);
    return c.ok ? { ...c, model: withoutItemNotes(c.model) } : c;
  }, [raw, tableCatalog]);

  const back = (
    <BackButton back href={dmCampaignHref(campaign.id)} label={backLabelFor(t, dmCampaignHref(campaign.id), t.backToTable)} />
  );

  const failed = [members, ...catalog.queries].filter((q) => q.isError);
  let body;
  if (failed.length > 0) {
    body = <AppErrorView as="h1" title={t.dmSheetReadFail} message={t.errorBody} onRetry={() => failed.forEach((q) => q.refetch())} />;
  } else if (members.data && !raw) {
    // Un vínculo cortado y uno que nunca existió son lo mismo: la fila de
    // `campaign_members` ya no está.
    body = (
      <>
        <h1 className="sr-only">{t.dmSectionTable}</h1>
        <AppEmptyState kind="empty" message={t.dmSheetGone} />
      </>
    );
  } else if (!computed) {
    body = <AppBusyLabel label={t.dmSheetLoading} />;
  } else if (!computed.ok) {
    body = <AppErrorView as="h1" title={t.computeErrorTitle} message={t.computeErrorBody} detail={computed.detail} />;
  } else {
    body = (
      <SheetTabs
        model={computed.model}
        tabs={MEMBER_SHEET_TABS}
        active={tab ?? 'personaje'}
        hrefOf={(tabId) => dmMemberHref(campaign.id, memberId, tabId)}
        leading={
          <>
            {back}
            <Medallion
              name={computed.model.character.name}
              accent={accentFor(computed.model)}
              size={64}
              portrait={memberPortrait(campaign.id, memberId, computed.model.character)}
              viewable
            />
          </>
        }
        tabsEnd={
          // Un ícono al final de la tira y no un botón con filete arriba a la
          // derecha, que desentonaba solo, lejos de la ficha que exporta.
          <Tooltip content={t.actionExportAi}>
            <button
              type="button"
              aria-label={t.actionExportAi}
              data-action="member-export-ai"
              onClick={() => downloadSheetMarkdown(computed.model, t, lang, { withDiary: false })}
              className="inline-flex size-10 shrink-0 items-center justify-center rounded-[var(--radius-nav)] text-on-surface-variant hover:text-gold"
            >
              <FileDown size={18} aria-hidden="true" />
            </button>
          </Tooltip>
        }
      />
    );
  }

  return (
    <div className="flex flex-col gap-4" data-member-sheet={memberId}>
      {/* La ficha que el DM ve, sin el Diario: lo mismo que la pantalla. El
          «Atrás» va junto al retrato; sin ficha (cargando, error), solo. */}
      {!computed?.ok && back}
      {body}
    </div>
  );
}
