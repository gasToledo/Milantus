import { Fragment, useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { House, Minus, Plus } from 'lucide-react';
import { nameOf } from '../api/catalog';
import { resolveRenownGrant, type RenownGrant } from '../api/client';
import { queryKeys, useRenownGrants } from '../api/queries';
import type { HouseRenown } from '../engine/types';
import { useTexts } from '../i18n/context';
import type { Texts } from '../i18n/texts';
import { Button } from '../ui/Button';
import { Card } from '../ui/Card';
import { Eyebrow, Pill } from '../ui/data';
import { Switch } from '../ui/primitives';
import { TutorialGate } from '../ui/tutorials';
import type { SheetModel } from './model';
import type { SheetWriter } from './writer';

/** `+5`, `−2`, `0`: el signo siempre, y el menos tipográfico. */
const signedAmount = (n: number) => (n > 0 ? `+${n}` : n < 0 ? `−${Math.abs(n)}` : '0');

/** El catálogo nombra «Celebrado en la Casa»; la barra, «Desde…» y las pastillas
 *  piden solo «Celebrado». */
export const shortRank = (t: Texts, name: string) =>
  name.endsWith(t.renownRankSuffix) ? name.slice(0, -t.renownRankSuffix.length) : name;

/** Los −/+ de la lámina: 32 px, con el aria-label que dice qué hacen. */
export function StepButton({ label, icon: Icon, onClick, disabled }: { label: string; icon: typeof Plus; onClick: () => void; disabled?: boolean }) {
  return (
    <Button tone="secondary" aria-label={label} onClick={onClick} disabled={disabled} className="!h-8 !min-h-8 !w-8 !px-0 !py-0">
      <Icon size={16} aria-hidden="true" />
    </Button>
  );
}

/**
 * El Renombre con cada casa dragonmarcada (regla opcional de Eberron). Una
 * ficha propia suma y resta favores y renombre ganado; la ajena lo lee. Todo
 * número, rango y texto sale de `sheet.renown`: acá no hay regla, solo el
 * dibujo de la lámina aprobada.
 */
export function RenownCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { sheet, catalog } = model;
  const write = model.write;
  const ranks = catalog.renown_ranks;
  // El catálogo nombra «Celebrado en la Casa»; la barra y «Desde…» piden solo
  // «Celebrado».
  const short = (name: string) => shortRank(t, name);
  const firstRank = short(nameOf(ranks, ranks[0]?.id as string | undefined) ?? '');
  const client = useQueryClient();
  // Los avisos del DM son de la ficha propia, y solo los de casas que figuran
  // acá. ponytail: un aviso de una casa que ya no figura (la regla se apagó
  // después) queda en la base sin verse; reaparece si se vuelve a encender.
  const own = write?.kind === 'own';
  const grants = useRenownGrants(model.character.id, own);
  const known = new Set(sheet.renown.map((h) => h.houseId));
  const pending = own ? (grants.data ?? []).filter((g) => known.has(g.houseId)) : [];
  const [busy, setBusy] = useState<string | null>(null);

  // Primero la ficha y después la fila, como `ItemGrants`: si algo falla el
  // aviso queda a la vista para reintentar.
  const resolve = async (g: RenownGrant, apply: boolean) => {
    if (!write) return;
    setBusy(g.id);
    try {
      if (apply && !write.act({ type: 'adjustRenownEarned', houseId: g.houseId, delta: g.amount })) throw new Error('act');
      await resolveRenownGrant(g.id);
      await client.invalidateQueries({ queryKey: queryKeys.renownGrants(model.character.id) });
    } catch {
      write.notify(apply ? t.evtRenownError : t.renownGrantDiscardError, { tone: 'error' });
    } finally {
      setBusy(null);
    }
  };

  return (
    <Card id="renown" title={t.renownHeading} icon={House}>
      {/* Solo en la ficha propia: la de un miembro la mira el DM. */}
      {own && <TutorialGate tutorial="renown" />}
      <div className="flex flex-col gap-4">
        {pending.map((g) => (
          <div
            key={g.id}
            data-renown-grant={g.id}
            className="flex flex-wrap items-center gap-x-3 gap-y-2 rounded-[var(--radius-card)] border border-gold px-3 py-2.5"
          >
            <span className="min-w-0 flex-[1_1_220px]">
              <b className="block font-semibold">
                {t.renownGrantFrom}{' '}
                <span className="text-gold tabular-nums">{signedAmount(g.amount)}</span>
              </b>
              <small className="block text-[12px] text-text-muted">{g.reason === '' ? g.campaignName : `${g.campaignName} · ${g.reason}`}</small>
            </span>
            <Button data-action="take-renown-grant" disabled={busy !== null} onClick={() => void resolve(g, true)}>
              {t.renownGrantTake}
            </Button>
            <Button tone="secondary" data-action="discard-renown-grant" disabled={busy !== null} onClick={() => void resolve(g, false)}>
              {t.grantsDiscard}
            </Button>
          </div>
        ))}
        {sheet.renown.map((h, i) => (
          <Fragment key={h.houseId}>
            {i > 0 && <div className="h-px bg-hairline" />}
            <HouseBlock h={h} write={write} short={short} firstRank={firstRank} />
          </Fragment>
        ))}
      </div>
    </Card>
  );
}

function HouseBlock({
  h,
  write,
  short,
  firstRank,
}: {
  h: HouseRenown;
  write: SheetWriter | undefined;
  short: (name: string) => string;
  firstRank: string;
}) {
  const t = useTexts();
  const act = write?.act;
  const barId = `renown-bar-${h.houseId}`;
  const aberrantId = `renown-aberrant-${h.houseId}`;
  const plaque = 'plaque flex flex-col gap-1.5 px-3 py-2.5';
  const hasRank = h.rankId !== null;
  const earnedLabel = (h.earned > 0 ? '+' : '') + h.earned;

  return (
    // `@container`: las tres placas van en fila desde 400 px de la tarjeta, no
    // de la ventana, porque la columna de la ficha es angosta.
    <div className="@container flex min-w-0 flex-col gap-3" data-house={h.houseId}>
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="min-w-0 flex-1 text-[15px] font-semibold">{t.renownHouse(h.name)}</h3>
        <Pill highlighted={hasRank}>{h.rankName ?? t.renownNoRank}</Pill>
      </div>

      <div className="grid grid-cols-2 gap-2 @[400px]:grid-cols-3">
        <div className={plaque} data-stat="renown-score">
          <span className="plaque-label">{t.renownScore}</span>
          <span className="font-display text-[24px] leading-none text-gold tabular-nums">{h.total}</span>
        </div>
        <div className={`${plaque} order-last col-span-2 @[400px]:order-none @[400px]:col-span-1`} data-stat="renown-favors">
          <span className="plaque-label">{t.renownFavors}</span>
          {hasRank ? (
            <div className="flex items-center gap-1.5">
              {act && (
                <StepButton
                  label={t.renownReturnFavor}
                  icon={Minus}
                  disabled={h.favorsUsed <= 0}
                  onClick={() => act({ type: 'adjustRenownFavors', houseId: h.houseId, delta: -1 })}
                />
              )}
              <span className="num flex-1 text-center text-[16px]">
                {h.favorsUsed}
                <span className="font-normal text-text-muted"> / {h.favorsMax}</span>
              </span>
              {act && (
                <StepButton
                  label={t.renownAskFavor}
                  icon={Plus}
                  disabled={h.favorsUsed >= h.favorsMax}
                  onClick={() => act({ type: 'adjustRenownFavors', houseId: h.houseId, delta: 1 })}
                />
              )}
            </div>
          ) : (
            <>
              <span className="num text-[16px] text-text-muted">—</span>
              <span className="-mt-1 text-[12.5px] text-on-surface-variant">{t.renownFromRank(firstRank)}</span>
            </>
          )}
        </div>
        <div className={plaque} data-stat="renown-stipend">
          <span className="plaque-label">{t.renownStipend}</span>
          {hasRank && h.gpPerDay !== null ? (
            <>
              <span className="num text-[16px]">{t.renownGpPerDay(h.gpPerDay)}</span>
              <span className="-mt-1 text-[12.5px] text-on-surface-variant">{h.lifestyle}</span>
            </>
          ) : (
            <span className="num text-[16px] text-text-muted">—</span>
          )}
        </div>
      </div>

      <div className="flex flex-col gap-1.5">
        <div className="flex justify-between gap-2 text-[12.5px] text-on-surface-variant">
          <label htmlFor={barId}>
            {h.nextAt !== null && h.nextRankName ? t.renownNextRank(short(h.nextRankName), h.nextAt) : t.renownMaxRank}
          </label>
          {h.nextAt !== null && <span className="tabular-nums">{t.renownMissing(h.nextAt - h.total)}</span>}
        </div>
        <progress
          id={barId}
          className="renown-bar"
          max={h.nextAt !== null ? h.nextAt - h.prevAt : 1}
          value={h.nextAt !== null ? h.total - h.prevAt : 1}
        />
      </div>

      <div className="flex flex-col">
        <Eyebrow className="mb-1">{t.renownSources}</Eyebrow>
        {h.sources.map((s) => (
          <div key={`${s.kind}:${s.id}`} className="flex items-center gap-2 border-b border-hairline py-2">
            <span className="flex-1">
              {s.name}
              {s.level !== undefined && <span className="text-[12.5px] text-text-muted"> · {t.renownSourceLevel(s.level)}</span>}
            </span>
            <span className="num">{signedAmount(s.amount)}</span>
          </div>
        ))}
        {/* Sin escritura solo se muestra si la casa ya sabe: la ficha ajena no
            tiene interruptores, pero el −2 cuenta en el total. */}
        {h.canBeAberrant && (act || h.aberrantKnown) && (
          <div className="flex items-center gap-3 border-b border-hairline py-2">
            <span id={aberrantId} className="flex-1">
              {t.renownAberrantKnown}
            </span>
            <span className={`num ${h.aberrantKnown ? 'text-crimson' : 'text-text-muted'}`}>{signedAmount(h.aberrantKnown ? -2 : 0)}</span>
            {act && (
              <Switch
                id={`${aberrantId}-switch`}
                label={t.renownAberrantKnown}
                labelledBy={aberrantId}
                checked={h.aberrantKnown}
                onCheckedChange={(value) => act({ type: 'setAberrantKnown', houseId: h.houseId, value })}
              />
            )}
          </div>
        )}
        <div className="flex items-center gap-2 py-1.5">
          <span className="flex-1">{t.renownEarned}</span>
          {act && (
            <StepButton
              label={t.renownSubEarned}
              icon={Minus}
              disabled={h.earned <= 0}
              onClick={() => act({ type: 'adjustRenownEarned', houseId: h.houseId, delta: -1 })}
            />
          )}
          <span className="num min-w-7 text-center">{earnedLabel}</span>
          {act && <StepButton label={t.renownAddEarned} icon={Plus} onClick={() => act({ type: 'adjustRenownEarned', houseId: h.houseId, delta: 1 })} />}
        </div>
      </div>

      {h.overdrawn && (
        <p className="rounded-[var(--radius-card)] border border-crimson px-3 py-2.5 text-[13px] text-crimson">{t.renownOverdrawn}</p>
      )}

      <div className="flex flex-col gap-3">
        <Eyebrow>{t.renownBenefits}</Eyebrow>
        {h.benefits.length === 0 ? (
          <p className="text-on-surface-variant">{t.renownNone}</p>
        ) : (
          h.benefits.map((b) => (
            <div key={b.rankId} className="plaque flex flex-col gap-1.5 p-3" data-benefit={b.rankId}>
              <div className="flex items-baseline gap-2">
                <strong className="flex-1 font-semibold">{b.name}</strong>
                <span className="text-[12.5px] text-text-muted">{b.minScore}+</span>
              </div>
              <ul className="flex list-disc flex-col gap-1 pl-[18px] text-on-surface-variant">
                {b.general.map((line) => (
                  <li key={line}>{line}</li>
                ))}
                {b.house && (
                  <li>
                    <span className="text-on-surface">{h.name}:</span> {b.house}
                  </li>
                )}
              </ul>
            </div>
          ))
        )}
      </div>
    </div>
  );
}
