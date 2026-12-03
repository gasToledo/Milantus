import { useMemo } from 'react';
import { ChevronsUp, Minus, Plus } from 'lucide-react';
import { withTableHomebrew } from '../api/homebrew';
import { useLevelUpSheets, useSheetCatalog } from '../api/queries';
import { levelUpAudit, type LevelUpAudit, type LevelUpAuditLine, type LevelUpAuditNumber, type LevelUpAuditRow } from '../engine';
import { useLang, useTexts } from '../i18n/context';
import type { Texts } from '../i18n/texts';
import { AppDialog } from '../ui/AppDialog';
import { cx } from '../ui/cx';
import { AppBusyLabel, AppErrorView } from '../ui/status';
import type { Entry } from './notebook';

/**
 * Los cambios de una subida de nivel, para el DM: qué eligió el jugador, qué
 * rasgos ganó y qué números se movieron. Todo sale de `levelUpAudit` del motor
 * sobre las dos fichas que el servidor guardó al subir; una sección sin cambios
 * no se dibuja.
 */
export function LevelUpDetailDialog({
  campaignId,
  entry,
  when,
  onClose,
}: {
  campaignId: string;
  entry: Entry;
  when: string;
  onClose: () => void;
}) {
  const t = useTexts();
  const lang = useLang();
  const sheets = useLevelUpSheets(campaignId, entry.entryId);
  // El catálogo del DM (SRD más **su** homebrew), que el del jugador completa.
  const catalog = useSheetCatalog(lang);
  const audit = useMemo<LevelUpAudit | 'unreadable' | null>(() => {
    if (!sheets.data || !catalog.data) return null;
    try {
      return levelUpAudit(sheets.data.before, sheets.data.after, withTableHomebrew(catalog.data, sheets.data.homebrew ?? []));
    } catch {
      // Una ficha de una versión que este cliente no entiende.
      return 'unreadable';
    }
  }, [sheets.data, catalog.data]);
  const failed = [sheets, ...catalog.queries].filter((q) => q.isError);

  return (
    <AppDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={entry.title}
      icon={ChevronsUp}
      iconClassName="text-verdant"
      width={560}
      description={
        audit !== null && audit !== 'unreadable' && audit.toLevel - audit.fromLevel > 1
          ? `${t.dmLevelUpWhen(entry.body, when)}. ${t.dmLevelUpSpan(audit.fromLevel, audit.toLevel)}`
          : t.dmLevelUpWhen(entry.body, when)
      }
      actions={[{ label: t.close, primary: true }]}
    >
      {failed.length > 0 || audit === 'unreadable' ? (
        <AppErrorView
          title={t.dmLevelUpFail}
          message={audit === 'unreadable' ? undefined : t.errorBody}
          onRetry={failed.length > 0 ? () => failed.forEach((q) => void q.refetch()) : undefined}
        />
      ) : audit === null ? (
        <div className="flex min-h-10 items-center justify-center">
          <AppBusyLabel label={t.dmLevelUpLoading} />
        </div>
      ) : (
        <Detail audit={audit} t={t} />
      )}
    </AppDialog>
  );
}

function Detail({ audit, t }: { audit: LevelUpAudit; t: Texts }) {
  return (
    <div data-field="level-up-detail" className="flex flex-col gap-5">
      {audit.chosen.length > 0 && (
        <section className="flex flex-col gap-2.5">
          <h3 className="eyebrow">{t.dmLevelUpChosen}</h3>
          <dl className="divide-y divide-hairline">
            {audit.chosen.map((r, i) => (
              <div key={i} className="grid gap-x-4 gap-y-1 py-2.5 sm:grid-cols-[150px_minmax(0,1fr)]">
                <dt className="text-on-surface-variant">{rowLabel(r, t)}</dt>
                <dd className="flex flex-col gap-1.5">
                  {r.lines.map((l, j) => (
                    <Line key={j} line={l} t={t} />
                  ))}
                </dd>
              </div>
            ))}
          </dl>
        </section>
      )}
      {audit.features.length > 0 && (
        <section className="flex flex-col gap-2.5">
          <h3 className="eyebrow">{t.luNewFeatures}</h3>
          <ul className="flex flex-wrap gap-2">
            {audit.features.map((f) => (
              <li key={f} className="rounded-[var(--radius-pill)] border border-hairline bg-plaque px-3 py-1 text-[13px]">
                {f}
              </li>
            ))}
          </ul>
        </section>
      )}
      {audit.numbers.length > 0 && (
        <section className="flex flex-col gap-2.5">
          <h3 className="eyebrow">{t.dmLevelUpNumbers}</h3>
          <dl className="plaque divide-y divide-hairline px-3.5 py-0.5 text-[13.5px]">
            {audit.numbers.map((n, i) => (
              <div key={i} className="flex justify-between gap-3 py-[9px]">
                <dt>{numberLabel(n, t)}</dt>
                <dd className="shrink-0 text-on-surface-variant tabular-nums">
                  {n.from} →{' '}
                  {/* En claro el oro sobre la placa no llega al contraste de un
                      número chico (3.85:1): ahí va en el color del texto. */}
                  <span className="font-bold text-gold [[data-theme=light]_&]:text-on-surface">{n.to}</span>
                  {n.key === 'speed' && ` ${t.feet}`}
                </dd>
              </div>
            ))}
          </dl>
        </section>
      )}
    </div>
  );
}

function Line({ line: l, t }: { line: LevelUpAuditLine; t: Texts }) {
  const removed = l.kind === 'remove';
  const added = l.kind === 'add' || l.kind === 'increase';
  const text =
    l.kind === 'roll'
      ? t.dmLevelUpRoll(l.roll ?? 0, l.die ?? 0)
      : l.kind === 'increase'
        ? t.dmLevelUpIncrease(l.amount ?? 0, l.text ?? '')
        : l.text;
  const note = [
    l.level !== undefined && t.dmLevelUpLevel(l.level),
    l.average !== undefined && t.dmLevelUpAverage(l.average),
    l.spellLevel !== undefined && t.dmLevelUpLevel(l.spellLevel),
  ]
    .filter(Boolean)
    .join(', ');
  return (
    <div className="flex items-baseline gap-2">
      {added && <Plus size={13} strokeWidth={2.5} role="img" aria-label={t.dmLevelUpAdded} className="shrink-0 self-center text-verdant" />}
      {removed && <Minus size={13} strokeWidth={2.5} role="img" aria-label={t.dmLevelUpRemoved} className="shrink-0 self-center text-text-muted" />}
      <span
        className={cx(
          'min-w-0 flex-1 break-words',
          removed ? 'text-on-surface-variant line-through' : 'text-on-surface',
          !added && !removed && 'font-medium',
        )}
      >
        {text}
      </span>
      {note && <span className="text-[12.5px] text-text-muted tabular-nums">{note}</span>}
    </div>
  );
}

const named = (label: string, name?: string) => (name === undefined ? label : `${label} (${name})`);

function rowLabel(r: LevelUpAuditRow, t: Texts): string {
  switch (r.key) {
    case 'hp':
      return t.luRowHp;
    case 'subclass':
      return t.luRowSubclass;
    case 'feat':
      return t.dmLevelUpFeat;
    case 'asi':
      return t.dmLevelUpAsi;
    case 'choice':
      return r.name ?? '';
    case 'cantrips':
      return named(t.luCantripsTitle, r.name);
    case 'prepared':
      return named(t.luPreparedTitle, r.name);
    case 'known':
      return named(t.luKnownTitle, r.name);
    case 'mastery':
      return t.dmLevelUpMastery;
    case 'forms':
      return t.wsFormsRow;
    case 'plans':
      return t.mpTitle;
  }
}

function numberLabel(n: LevelUpAuditNumber, t: Texts): string {
  switch (n.key) {
    case 'maxHp':
      return t.luRowMaxHp;
    case 'hitDice':
      return t.dmLevelUpHitDice;
    case 'ability':
    case 'resource':
      return n.name ?? '';
    case 'proficiency':
      return t.luRowProf;
    case 'spellDc':
      return named(t.luRowSpellDc, n.name);
    case 'spellAttack':
      return named(t.dmLevelUpSpellAttack, n.name);
    case 'slots':
      return t.dmLevelUpSlots(n.level ?? 0);
    case 'pactSlots':
      return t.dmLevelUpPactSlots(n.level ?? 0);
    case 'preparedCount':
      return named(t.luRowPrepared, n.name);
    case 'armorClass':
      return t.acFull;
    case 'speed':
      return t.speed;
    case 'attacks':
      return t.dmLevelUpAttacks;
    case 'masterySlots':
      return t.dmLevelUpMastery;
    case 'formCount':
      return t.wsFormsRow;
  }
}
