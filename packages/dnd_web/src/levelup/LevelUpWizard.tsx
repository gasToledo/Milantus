import { TriangleAlert } from 'lucide-react';
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import {
  computeSheet,
  levelUpView,
  rollDie,
  type AbilityId,
  type Catalog,
  type CharacterJson,
  type ComputedSheet,
  type LevelUpDraft,
  type LevelUpView,
} from '../engine';
import { codexEntries, type CodexDetail } from '../codex/entries';
import { useLang, useTexts } from '../i18n/context';
import type { Lang, Texts } from '../i18n/texts';
import { navigate } from '../router';
import { withoutForm } from '../sheet/compute';
import type { SheetModel } from '../sheet/model';
import { ABILITIES } from '../sheet/vocabulary';
import type { SheetWriter } from '../sheet/writer';
import { Button, ButtonLink } from '../ui/Button';
import { cx } from '../ui/cx';
import { MarkdownText } from '../ui/MarkdownText';
import { CelebrationHeading, CelebrationPills, CelebrationShell, celebrationDelay } from '../ui/celebration';
import { useUnloadWarning } from '../ui/unloadWarning';
import { AfterCard, Block, DetailBody, matchesQuery, Option, ReviewRow, SpellPickBlock, Status, StepRail, Tag, WIZARD_ASIDE, WizardFooter } from '../ui/wizard';

type StepId =
  | 'resumen'
  | 'pg'
  | 'subclase'
  | 'mejora'
  | 'elecciones'
  | 'competencias'
  | 'conjurosRasgo'
  | 'conjuros'
  | 'revision';

/** Lo que muestra el panel de la derecha: la explicación de lo último que se
 *  tocó (clase, subclase, dote o rasgo ganado). */
type Focus = { kind: 'class' | 'subclass' | 'feat' | 'feature' | 'option' | 'spell'; id: string } | null;


/**
 * El asistente de subida de nivel de la ficha propia: una sola forma de
 * elegir, un contador por bloque y a la derecha qué es lo elegido y cómo queda
 * la ficha.
 *
 * Toda regla es del motor (`levelUpView`, sobre `LevelUp`): acá solo se juntan
 * las decisiones en un borrador. Confirmar es la acción `levelUp`, que el
 * motor rechaza si la subida está incompleta. Los conjuros de la clase, si esta
 * subida los pide, se eligen en su paso.
 */
export function LevelUpWizard({ model, write }: { model: SheetModel; write: SheetWriter }) {
  const t = useTexts();
  const lang = useLang();
  const { character, catalog } = model;
  const raw = character as unknown as CharacterJson;
  // El "antes" es el personaje y no la bestia: transformado, `model.sheet`
  // traería los PG y la CA de la forma, y el "después" (sin forma) no se
  // podría comparar contra eso.
  const sheet = useMemo(() => computeSheet(withoutForm(raw), catalog), [raw, catalog]);

  const [draft, setDraft] = useState<LevelUpDraft>({ classId: character.classId });
  const [hpMode, setHpMode] = useState<'average' | 'roll'>('average');
  const [rolled, setRolled] = useState<number | null>(null);
  // Cuántas veces se tiró: cada tirada hace latir la cifra, aunque salga el
  // mismo número.
  const [rolls, setRolls] = useState(0);
  const roll = () => {
    setRolled(rollDie(view.hitDie));
    setRolls((n) => n + 1);
  };
  const [stepId, setStepId] = useState<StepId>('resumen');
  const [focus, setFocus] = useState<Focus>(null);
  const [featQuery, setFeatQuery] = useState('');
  // Recién abierta no hay nada que perder; pasado el resumen, otra clase o
  // una tirada de PG, recargar borraría lo elegido sin avisar.
  useUnloadWarning(stepId !== 'resumen' || draft.classId !== character.classId || rolled !== null);

  const fullDraft = useMemo<LevelUpDraft>(
    () => ({ ...draft, hpRoll: hpMode === 'roll' ? rolled : null }),
    [draft, hpMode, rolled],
  );
  const view = useMemo(() => levelUpView(raw, catalog, fullDraft), [raw, catalog, fullDraft]);
  // Qué cupos pone delante esta subida se decide sin lo elegido en ella: si
  // no, un cupo resuelto desaparecería (y su paso con él) a mitad de camino.
  const base = useMemo(
    () =>
      levelUpView(raw, catalog, {
        ...fullDraft,
        featurePicks: {},
        proficiencyPicks: {},
        spellPicks: {},
        classCantripPicks: null,
        classSpellPicks: null,
      }),
    [raw, catalog, fullDraft],
  );
  // Un cupo se muestra si sin las elecciones de esta subida ya estaba abierto
  // (o se puede cambiar), **o si no existía**: lo creó algo elegido ahora, como
  // el truco de Descarga Agónica. Mirar solo `base` lo dejaba sin paso aunque el
  // motor lo contara pendiente, y «Subir» no se habilitaba nunca.
  const shown = <S extends { groupId: string }>(baseSlots: S[], viewSlots: S[], open: (s: S) => boolean) => {
    const known = new Set(baseSlots.map((s) => s.groupId));
    const groups = new Set(baseSlots.filter(open).map((s) => s.groupId));
    return viewSlots.filter((s) => !known.has(s.groupId) || groups.has(s.groupId));
  };
  const featureSlots = shown(base.featureSlots, view.featureSlots, (s) => s.replaceable || s.chosen.length < s.count);
  const proficiencySlots = shown(base.proficiencySlots, view.proficiencySlots, (s) => s.chosen.length < s.count);
  const spellSlots = shown(base.spellSlots, view.spellSlots, (s) => s.replaceable || s.chosen.length < s.count);
  const after = useMemo(() => computeSheet(withoutForm(view.character), catalog), [view, catalog]);

  const steps: StepId[] = [
    'resumen',
    'pg',
    ...(view.needsSubclass ? (['subclase'] as const) : []),
    ...(view.isAsi ? (['mejora'] as const) : []),
    // Después de la mejora: una dote recién elegida puede
    // sumar cupos, y la Pericia mira competencias que esa dote puede dar.
    ...(featureSlots.length > 0 ? (['elecciones'] as const) : []),
    ...(proficiencySlots.length > 0 ? (['competencias'] as const) : []),
    // Los conjuros al final: el editor esconde lo que ya está
    // siempre preparado, y lo elegido en un rasgo entra en esa lista.
    ...(spellSlots.length > 0 ? (['conjurosRasgo'] as const) : []),
    ...(view.classSpells ? (['conjuros'] as const) : []),
    'revision',
  ];
  const index = Math.max(0, steps.indexOf(stepId));
  const current = steps[index]!;

  const pendingOf = (s: StepId): string | null => {
    switch (s) {
      case 'resumen':
        return view.unmetMulticlass ? t.luRequires(view.unmetMulticlass) : null;
      case 'pg':
        return hpMode === 'roll' && rolled === null ? t.luPendingHp : null;
      case 'subclase':
        return draft.subclassId ? null : t.luPendingSubclass;
      case 'mejora':
        if (view.asiComplete) return null;
        if (!draft.asiFeat) return t.luPendingImprove;
        return draft.featId ? t.luPendingFeatAbility : t.luPendingFeat;
      case 'elecciones':
        return view.open.features > 0 ? t.luPendingChoices(view.open.features) : null;
      case 'competencias':
        return view.open.proficiencies > 0 ? t.luPendingChoices(view.open.proficiencies) : null;
      case 'conjurosRasgo':
        return view.open.spellChoices > 0 ? t.luPendingChoices(view.open.spellChoices) : null;
      case 'conjuros':
        return view.open.classSpells > 0 ? t.luPendingChoices(view.open.classSpells) : null;
      case 'revision':
        return null;
    }
  };
  // Se llega a un paso si los de antes están completos.
  const reachable = (i: number) => steps.slice(0, i).every((s) => pendingOf(s) === null);
  const pending = pendingOf(current);

  const className = (id: string) => view.classOptions.find((c) => c.id === id)?.name ?? id;
  const chooseClass = (id: string) => {
    setFocus({ kind: 'class', id });
    if (id === draft.classId) return;
    // Otra clase cambia qué niveles piden subclase o mejora: se empieza de nuevo.
    setDraft({ classId: id });
    setHpMode('average');
    setRolled(null);
  };

  const pick = (kind: 'featurePicks' | 'proficiencyPicks' | 'spellPicks', groupId: string, ids: string[]) =>
    setDraft((d) => ({ ...d, [kind]: { ...d[kind], [groupId]: ids } }));

  // «Subir a nivel n» abre la celebración; la subida se aplica recién con su
  // «Confirmar». «Deshacer» la cierra sin aplicar nada y deja la revisión.
  const [celebrating, setCelebrating] = useState(false);
  const confirm = () => {
    setCelebrating(false);
    const r = write.act({ type: 'levelUp', draft: fullDraft });
    if (!r) return;
    navigate(write.routes.sheet());
    write.notify(t.luDone(character.name, view.newLevel), { tone: 'success', undo: () => write.restore(r.before) });
  };

  // Al cambiar de paso el foco va al título del primer bloque: si se quedaba en
  // «Continuar», quien usa teclado o lector no se enteraba de qué paso abrió.
  // No al entrar: ahí manda el título de la pantalla.
  const stepRef = useRef<HTMLDivElement>(null);
  const firstStep = useRef(true);
  useEffect(() => {
    if (firstStep.current) {
      firstStep.current = false;
      return;
    }
    const heading = stepRef.current?.querySelector<HTMLElement>('h2');
    if (!heading) return;
    heading.tabIndex = -1;
    heading.focus();
  }, [current]);

  let main: ReactNode;
  switch (current) {
    case 'resumen':
      main = (
        <SummaryStep
          {...{ t, view, sheet, draft, chooseClass }}
          choices={[...featureSlots.map((s) => s.name), ...proficiencySlots.map((s) => s.name)]}
          setFocus={setFocus}
        />
      );
      break;
    case 'pg':
      main = (
        <Block title={t.luHpTitle(view.newLevel)} status={<Status ready={pendingOf('pg') === null} t={t} />}>
          <div className="grid gap-2 sm:grid-cols-2" role="radiogroup" aria-label={t.luHpTitle(view.newLevel)}>
            <BigOption
              selected={hpMode === 'average'}
              title={t.luAverage}
              value={`+${view.hpIfAverage}`}
              detail={t.luAverageDetail(view.averageHp, view.hitDie)}
              onSelect={() => setHpMode('average')}
            />
            <BigOption
              selected={hpMode === 'roll'}
              title={t.luRoll}
              value={
                view.hpIfRoll === null ? (
                  t.luRange(...view.hpRange)
                ) : (
                  <span key={rolls} className={cx('inline-block', rolls > 0 && 'hp-pulse-up')}>
                    +{view.hpIfRoll}
                  </span>
                )
              }
              muted={view.hpIfRoll === null}
              detail={rolled === null ? t.luRollPending(view.hitDie) : t.luRollDetail(rolled)}
              onSelect={() => {
                setHpMode('roll');
                if (rolled === null) roll();
              }}
            >
              {hpMode === 'roll' && (
                <div className="flex flex-wrap items-center gap-2.5 border-t border-hairline pt-3">
                  <Button tone="secondary" onClick={roll}>
                    {t.luReroll}
                  </Button>
                  <label className="flex items-center gap-2 text-[12.5px] text-on-surface-variant">
                    {t.luRollManual(view.hitDie)}
                    <input
                      type="text"
                      inputMode="numeric"
                      value={rolled ?? ''}
                      onChange={(e) => {
                        const n = Number.parseInt(e.target.value, 10);
                        if (n >= 1 && n <= view.hitDie) setRolled(n);
                      }}
                      className="num h-9 w-16 rounded-[var(--radius-input)] border border-hairline bg-plaque px-2 text-center text-on-surface"
                    />
                  </label>
                </div>
              )}
            </BigOption>
          </div>
        </Block>
      );
      break;
    case 'subclase':
      main = (
        <Block title={t.luSubclassTitle} status={<Status ready={!!draft.subclassId} t={t} />}>
          {/* Sin scroll propio: crece con la página y el pie sigue fijo. */}
          <div className="flex flex-col gap-2" role="radiogroup" aria-label={t.luSubclassTitle}>
            {view.subclassOptions.map((s) => (
              <Option
                key={s.id}
                selected={draft.subclassId === s.id}
                title={s.name}
                trailing={s.homebrew ? <Tag>{t.homebrewTag}</Tag> : undefined}
                onClick={() => {
                  setDraft((d) => ({ ...d, subclassId: s.id }));
                  setFocus({ kind: 'subclass', id: s.id });
                }}
              />
            ))}
          </div>
        </Block>
      );
      break;
    case 'mejora':
      main = <AsiStep {...{ t, view, draft, setDraft, sheet, after, featQuery, setFeatQuery, setFocus }} />;
      break;
    case 'elecciones':
      main = (
        <>
          {featureSlots.map((slot) => (
            <FeatureSlotBlock
              key={slot.groupId}
              slot={slot}
              t={t}
              onChange={(ids) => pick('featurePicks', slot.groupId, ids)}
              onFocus={(id) => setFocus({ kind: 'option', id })}
            />
          ))}
        </>
      );
      break;
    case 'competencias':
      main = (
        <>
          {proficiencySlots.map((slot) => {
            const single = slot.count === 1;
            return (
              <Block
                key={slot.groupId}
                title={slot.name}
                status={<Status ready={slot.chosen.length >= slot.count} count={[slot.chosen.length, slot.count]} t={t} />}
              >
                <div className="grid gap-2 sm:grid-cols-3" role={single ? 'radiogroup' : 'group'} aria-label={slot.name}>
                  {slot.options.map((o) => {
                    const on = slot.chosen.includes(o.id);
                    const full = slot.chosen.length >= slot.count;
                    return (
                      <Option
                        key={o.id}
                        multi={!single}
                        selected={on}
                        disabled={!on && (o.locked || (full && !single))}
                        title={o.label}
                        detail={!on && o.locked ? t.luAlreadyHave : undefined}
                        onClick={() =>
                          pick(
                            'proficiencyPicks',
                            slot.groupId,
                            on ? slot.chosen.filter((x) => x !== o.id) : single ? [o.id] : [...slot.chosen, o.id],
                          )
                        }
                      />
                    );
                  })}
                </div>
              </Block>
            );
          })}
        </>
      );
      break;
    case 'conjurosRasgo':
      main = (
        <>
          {spellSlots.map((slot) => (
            <SpellPickBlock
              key={slot.groupId}
              title={slot.name}
              options={slot.options}
              chosen={slot.chosen}
              cap={slot.count}
              ready={slot.chosen.length >= slot.count}
              t={t}
              onChange={(ids) => pick('spellPicks', slot.groupId, ids)}
              onFocus={(id) => setFocus({ kind: 'spell', id })}
            />
          ))}
        </>
      );
      break;
    case 'conjuros': {
      const cs = view.classSpells!;
      main = (
        <>
          {cs.cantripsKnown > 0 && (
            <SpellPickBlock
              title={t.luCantripsTitle}
              note={cs.grantedCantrips.length > 0 ? t.luGrantedNote(cs.grantedCantrips.join(', ')) : undefined}
              options={cs.cantrips.map((c) => ({ ...c, level: 0 }))}
              chosen={cs.chosenCantrips}
              cap={cs.cantripsKnown}
              ready={cs.chosenCantrips.length >= cs.cantripsKnown}
              t={t}
              onChange={(ids) => setDraft((d) => ({ ...d, classCantripPicks: ids }))}
              onFocus={(id) => setFocus({ kind: 'spell', id })}
            />
          )}
          <SpellPickBlock
            title={cs.prepared ? t.luPreparedTitle : t.luKnownTitle}
            note={cs.grantedSpells.length > 0 ? t.luGrantedNote(cs.grantedSpells.join(', ')) : undefined}
            options={cs.spells}
            chosen={cs.chosenSpells}
            // Un lanzador que prepara tiene tope; el que conoce, no: lo que
            // falta lo cuenta el motor.
            cap={cs.prepared ? cs.preparedCount : null}
            ready={view.open.classSpells === 0}
            t={t}
            onChange={(ids) => setDraft((d) => ({ ...d, classSpellPicks: ids }))}
            onFocus={(id) => setFocus({ kind: 'spell', id })}
          />
        </>
      );
      break;
    }
    case 'revision':
      main = (
        <>
          <Block title={t.luReviewChosen}>
            <ReviewRow
              label={t.luReviewClass}
              value={t.luClassHint(className(draft.classId), view.newClassLevel, view.hitDie)}
              onChange={() => setStepId('resumen')}
              t={t}
            />
            <ReviewRow
              label={t.luRowHp}
              value={t.luReviewHp(hpMode === 'roll' && view.hpIfRoll !== null ? view.hpIfRoll : view.hpIfAverage, hpMode === 'average')}
              onChange={() => setStepId('pg')}
              t={t}
            />
            {view.needsSubclass && (
              <ReviewRow
                label={t.luRowSubclass}
                value={view.subclassOptions.find((s) => s.id === draft.subclassId)?.name ?? ''}
                onChange={() => setStepId('subclase')}
                t={t}
              />
            )}
            {view.isAsi && (
              <ReviewRow
                label={t.luRowAsi}
                value={[
                  draft.asiFeat ? view.featOptions.find((f) => f.id === draft.featId)?.name : null,
                  ...[draft.abilityA, draft.abilityB].filter((a): a is AbilityId => !!a).map((a) => t.abilities[a]),
                ]
                  .filter(Boolean)
                  .join(' · ')}
                onChange={() => setStepId('mejora')}
                t={t}
              />
            )}
            {featureSlots.map((slot) => (
              <ReviewRow
                key={slot.groupId}
                label={slot.name}
                value={slot.chosen.map((id) => slot.options.find((o) => o.id === id)?.name ?? id).join(' · ')}
                onChange={() => setStepId('elecciones')}
                t={t}
              />
            ))}
            {proficiencySlots.map((slot) => (
              <ReviewRow
                key={slot.groupId}
                label={slot.name}
                value={slot.chosen.map((id) => slot.options.find((o) => o.id === id)?.label ?? id).join(' · ')}
                onChange={() => setStepId('competencias')}
                t={t}
              />
            ))}
          </Block>
          {view.gainedFeatures.length > 0 && (
            <Block title={t.luReviewAuto}>
              {view.gainedFeatures.map((f) => (
                <div key={f.name} className="flex items-center justify-between gap-3 border-t border-hairline py-2.5 first:border-t-0">
                  <span className="font-medium">{f.name}</span>
                  <Status auto t={t} />
                </div>
              ))}
            </Block>
          )}
        </>
      );
      break;
  }

  return (
    <div className="flex min-h-full flex-col gap-4" data-page="level-up">
      <header className="flex flex-col gap-3">
        <div className="flex flex-wrap items-baseline gap-x-4 gap-y-1">
          <h1 className="font-display text-[24px] text-on-surface">{t.luTitle(view.newLevel)}</h1>
          <span className="text-[13px] text-on-surface-variant">
            {t.luProgress(className(draft.classId), view.newClassLevel - 1, view.newClassLevel)}
          </span>
        </div>
        <StepRail
          steps={steps.map((id) => ({ id, label: t.luSteps[id] }))}
          index={index}
          reachable={reachable}
          onSelect={(id) => setStepId(id as StepId)}
          label={t.luStepsLabel}
        />
      </header>

      <div className="grid items-start gap-4 lg:grid-cols-[minmax(0,1fr)_360px]">
        <div key={current} ref={stepRef} className="flex min-w-0 flex-col gap-4">{main}</div>
        <aside className={WIZARD_ASIDE}>
          <DetailPanel focus={focus} view={view} catalog={catalog} lang={lang} t={t} />
          <AfterPanel before={sheet} after={after} t={t} />
        </aside>
      </div>

      {celebrating && (
        <Celebration
          level={view.newLevel}
          subtitle={`${character.name} · ${t.classLevel(className(draft.classId), view.newClassLevel)}`}
          rows={afterRows(sheet, after, t).filter((r) => r.from !== r.to && r.label !== t.luRowLevel)}
          features={view.gainedFeatures.map((f) => f.name)}
          t={t}
          onUndo={() => setCelebrating(false)}
          onConfirm={confirm}
        />
      )}

      <WizardFooter message={pending ?? (current === 'revision' ? t.luConfirmHint : null)}>
        {index === 0 ? (
          <ButtonLink tone="secondary" href={write.routes.sheet()} internal back className="flex-1 sm:flex-none">
            {t.cancel}
          </ButtonLink>
        ) : (
          <Button tone="secondary" className="flex-1 sm:flex-none" onClick={() => setStepId(steps[index - 1]!)}>
            {t.luBack}
          </Button>
        )}
        {current === 'revision' ? (
          // `aria-disabled` y no `disabled`: sigue en el orden de tabulación y el
          // pie dice qué falta.
          <Button
            className="flex-[2] aria-disabled:opacity-40 sm:flex-none"
            aria-disabled={!view.complete || undefined}
            onClick={view.complete ? () => setCelebrating(true) : undefined}
          >
            {t.luConfirm(view.newLevel)}
          </Button>
        ) : (
          <Button
            className="flex-[2] aria-disabled:opacity-40 sm:flex-none"
            aria-disabled={pending !== null || undefined}
            onClick={pending === null ? () => setStepId(steps[index + 1]!) : undefined}
          >
            {index === 0 ? t.luStart : t.luContinue}
          </Button>
        )}
      </WizardFooter>
    </div>
  );
}

/** El primer paso: en qué clase se sube y qué trae el nivel. */
function SummaryStep({
  t,
  view,
  sheet,
  draft,
  chooseClass,
  choices,
  setFocus,
}: {
  t: Texts;
  view: LevelUpView;
  sheet: ComputedSheet;
  draft: LevelUpDraft;
  chooseClass: (id: string) => void;
  /** Los cupos de rasgo y de competencia que esta subida pone delante. */
  choices: string[];
  setFocus: (f: Focus) => void;
}) {
  // La actual primero, después las que se pueden tomar y al final las que no.
  const classes = [...view.classOptions].sort(
    (a, b) =>
      Number(b.id === draft.classId) - Number(a.id === draft.classId) || Number(a.unmet !== null) - Number(b.unmet !== null),
  );
  return (
    <>
      <Block title={t.luWhichClass} status={<Status ready={view.unmetMulticlass === null} t={t} />}>
        <div
          role="radiogroup"
          aria-label={t.luWhichClass}
          className="scroll-fade grid auto-cols-[200px] grid-flow-col gap-2 overflow-x-auto pb-2"
        >
          {classes.map((c) => {
            const level = sheet.classLevels[c.id];
            return (
              <Option
                key={c.id}
                selected={draft.classId === c.id}
                disabled={c.unmet !== null}
                title={c.name}
                detail={
                  c.unmet !== null
                    ? t.luRequires(c.unmet)
                    : level
                      ? t.luClassHint(c.name, level + 1, c.hitDie)
                      : t.luMulticlassHint(c.hitDie)
                }
                onClick={() => chooseClass(c.id)}
              />
            );
          })}
        </div>
      </Block>


      <Block title={t.luWhatComes(view.newLevel)}>
        <SummaryRow label={t.luRowHp} status={<Status ready={false} t={t} />} />
        {view.needsSubclass && <SummaryRow label={t.luRowSubclass} status={<Status ready={false} t={t} />} />}
        {view.isAsi && <SummaryRow label={t.luRowAsi} status={<Status ready={false} t={t} />} />}
        {choices.map((name) => (
          <SummaryRow key={name} label={name} status={<Status ready={false} t={t} />} />
        ))}
        {view.gainedFeatures.map((f) => (
          <SummaryRow
            key={f.name}
            label={f.name}
            status={<Status auto t={t} />}
            onClick={() => setFocus({ kind: 'feature', id: f.name })}
          />
        ))}
      </Block>
    </>
  );
}

/** Mejora de característica o dote, con el +1 de los dones épicos. */
function AsiStep({
  t,
  view,
  draft,
  setDraft,
  sheet,
  after,
  featQuery,
  setFeatQuery,
  setFocus,
}: {
  t: Texts;
  view: LevelUpView;
  draft: LevelUpDraft;
  setDraft: (f: (d: LevelUpDraft) => LevelUpDraft) => void;
  sheet: ComputedSheet;
  after: ComputedSheet;
  featQuery: string;
  setFeatQuery: (q: string) => void;
  setFocus: (f: Focus) => void;
}) {
  const plusTwo = draft.asiPlusTwo !== false;
  const choice = view.featAbilityChoice;
  // Cuántas características se eligen: una con +2 o con la dote, dos con +1.
  const single = draft.asiFeat || plusTwo;
  const chosen = [draft.abilityA, draft.abilityB].filter((a): a is AbilityId => !!a);
  const pick = (a: AbilityId) =>
    setDraft((d) => {
      if (single) return { ...d, abilityA: a, abilityB: null };
      if (d.abilityA === a) return { ...d, abilityA: d.abilityB ?? null, abilityB: null };
      if (d.abilityB === a) return { ...d, abilityB: null };
      return d.abilityA ? { ...d, abilityB: a } : { ...d, abilityA: a };
    });
  // Lo que suma cada elección: el motor dice cuánto admite cada característica
  // antes del techo (20, o el del don épico), y la que no llega se apaga en vez
  // de dejar que el jugador pase de 20 y lo arregle a mano después.
  const needed = draft.asiFeat ? (choice?.amount ?? 1) : plusTwo ? 2 : 1;
  const abilityOptions = (allowed: readonly AbilityId[]) => (
    <div className="grid gap-2 sm:grid-cols-3">
      {allowed.map((a) => {
        const on = chosen.includes(a);
        const full = !on && (view.abilityRoom[a] ?? 0) < needed;
        return (
          <Option
            key={a}
            multi={!single}
            selected={on}
            disabled={full}
            title={t.abilities[a]}
            detail={
              on
                ? `${sheet.abilityScores[a] ?? 0} → ${after.abilityScores[a] ?? 0}`
                : full
                  ? t.luAbilityCapped(sheet.abilityScores[a] ?? 0, view.abilityCeiling)
                  : String(sheet.abilityScores[a] ?? 0)
            }
            onClick={() => pick(a)}
          />
        );
      })}
    </div>
  );

  // El aviso del tope va escrito y a la vista, no solo en la opción apagada:
  // pasar de 20 era un error frecuente en la mesa y un botón gris no dice por
  // qué no se puede.
  const capped = (allowed: readonly AbilityId[]) =>
    allowed.filter((a) => !chosen.includes(a) && (view.abilityRoom[a] ?? 0) < needed);
  const capWarning = (text: string) => (
    <p role="note" className="mt-3 flex items-start gap-2 text-[13px] text-on-surface-variant">
      <TriangleAlert size={16} aria-hidden="true" className="mt-px shrink-0 text-gold" />
      {text}
    </p>
  );
  const capNote = (allowed: readonly AbilityId[]) => {
    const out = capped(allowed);
    // Con 19, el +2 no entra pero el +1 de «+1 a dos» sí: se dice, porque es
    // la salida que el jugador suele no ver.
    const oneFits = !draft.asiFeat && plusTwo && out.every((a) => (view.abilityRoom[a] ?? 0) >= 1);
    return (
      out.length > 0 &&
      capWarning(t.luAbilityCapNote(out.map((a) => t.abilities[a]).join(', '), needed, view.abilityCeiling, oneFits))
    );
  };
  const selectedFeat = view.featOptions.find((f) => f.id === draft.featId);

  // Sin tildes ni mayúsculas, como el Códice, y por palabras sueltas: «dos
  // armas» encuentra «Combatiente con Dos Armas» y «combatiente fuerza», su
  // variante de Fuerza.
  const feats = view.featOptions.filter((f) => matchesQuery(featQuery, f.name));

  return (
    <>
      <Block title={t.luAsiTitle} status={<Status ready t={t} />}>
        <div className="grid gap-2 sm:grid-cols-2" role="radiogroup" aria-label={t.luAsiTitle}>
          <Option
            selected={!draft.asiFeat}
            title={t.luAsiImprove}
            detail={t.luAsiImproveHint}
            onClick={() => setDraft((d) => ({ ...d, asiFeat: false, featId: null, abilityA: null, abilityB: null }))}
          />
          <Option
            selected={!!draft.asiFeat}
            title={t.luAsiFeat}
            detail={t.luAsiFeatHint}
            onClick={() => setDraft((d) => ({ ...d, asiFeat: true, abilityA: null, abilityB: null }))}
          />
        </div>
      </Block>

      {!draft.asiFeat ? (
        <>
          <Block title={t.luSplitTitle} status={<Status ready t={t} />}>
            <div className="grid gap-2 sm:grid-cols-2" role="radiogroup" aria-label={t.luSplitTitle}>
              <Option
                selected={plusTwo}
                title={t.luPlusTwo}
                onClick={() => setDraft((d) => ({ ...d, asiPlusTwo: true, abilityA: null, abilityB: null }))}
              />
              <Option
                selected={!plusTwo}
                title={t.luPlusOneOne}
                onClick={() => setDraft((d) => ({ ...d, asiPlusTwo: false, abilityA: null, abilityB: null }))}
              />
            </div>
          </Block>
          <Block
            title={single ? t.luWhichAbility : t.luWhichAbilities}
            status={<Status ready={view.asiComplete} count={[chosen.length, single ? 1 : 2]} t={t} />}
          >
            {abilityOptions(ABILITIES)}
            {capNote(ABILITIES)}
          </Block>
        </>
      ) : (
        <>
          <Block title={t.luFeatTitle} status={<Status ready={!!draft.featId} t={t} />}>
            <div className="flex items-center gap-3">
              <input
                type="search"
                autoComplete="off"
                aria-label={t.luFeatSearch}
                placeholder={t.luFeatSearch}
                value={featQuery}
                onChange={(e) => setFeatQuery(e.target.value)}
                className="h-9 min-w-0 flex-1 rounded-[var(--radius-pill)] border border-hairline bg-plaque px-4 text-[13px] text-on-surface placeholder:text-text-muted"
              />
              <span className="text-[12.5px] whitespace-nowrap text-on-surface-variant">{t.luFeatCount(feats.length)}</span>
            </div>
            {feats.length === 0 ? (
              <p className="py-4 text-[13px] text-text-muted">{t.luNoFeatMatch(featQuery.trim())}</p>
            ) : (
              <div className="flex flex-col gap-2" role="radiogroup" aria-label={t.luFeatTitle}>
                {feats.map((f) => (
                  <Option
                    key={f.id}
                    selected={draft.featId === f.id}
                    disabled={f.unmet !== null}
                    title={f.name}
                    detail={
                      f.unmet !== null
                        ? t.luRequires(f.unmet)
                        : f.lostIncreases.length > 0
                          ? t.luFeatLostIncrease(f.lostIncreases.map((a) => t.abilities[a]).join(', '))
                          : undefined
                    }
                    trailing={f.homebrew ? <Tag>{t.homebrewTag}</Tag> : undefined}
                    onClick={() => {
                      setDraft((d) => ({ ...d, featId: f.id, abilityA: null, abilityB: null }));
                      setFocus({ kind: 'feat', id: f.id });
                    }}
                  />
                ))}
              </div>
            )}
            {selectedFeat &&
              selectedFeat.lostIncreases.length > 0 &&
              capWarning(t.luFeatLostIncrease(selectedFeat.lostIncreases.map((a) => t.abilities[a]).join(', ')))}
          </Block>
          {choice && (
            <Block title={t.luFeatAbilityTitle(choice.amount)} status={<Status ready={view.asiComplete} t={t} />}>
              {abilityOptions(choice.allowed)}
              {capNote(choice.allowed)}
            </Block>
          )}
        </>
      )}
    </>
  );
}

/** A la derecha, arriba: qué es lo último que se tocó. Una dote o una
 *  subclase se describen con la misma ficha que el Códice (`codexEntries`):
 *  las dotes del catálogo no traen `description`, su texto vive en los
 *  rasgos de sus efectos, y armarlo dos veces dejaría dos versiones. */
function DetailPanel({
  focus,
  view,
  catalog,
  lang,
  t,
}: {
  focus: Focus;
  view: LevelUpView;
  catalog: Catalog;
  lang: Lang;
  t: Texts;
}) {
  let title: string | null = null;
  let meta: string | null = null;
  let body: string | null = null;
  let detail: CodexDetail | null = null;
  let homebrew = false;
  if (focus?.kind === 'class') {
    const c = view.classOptions.find((o) => o.id === focus.id);
    title = c?.name ?? null;
    meta = c ? (c.unmet !== null ? t.luRequires(c.unmet) : `d${c.hitDie}`) : null;
  } else if (focus?.kind === 'subclass' || focus?.kind === 'feat' || focus?.kind === 'spell') {
    const category = focus.kind === 'feat' ? 'feats' : focus.kind === 'spell' ? 'spells' : 'subclasses';
    const entry = codexEntries(category, catalog, t, lang).find((e) => e.id === focus.id);
    title = entry?.name ?? null;
    meta = focus.kind === 'spell' ? (entry?.subtitle ?? null) : null;
    detail = entry?.detail() ?? null;
    if (focus.kind === 'feat') {
      const f = view.featOptions.find((o) => o.id === focus.id);
      meta = f && f.unmet !== null ? t.luRequires(f.unmet) : null;
      homebrew = !!f?.homebrew;
    } else {
      homebrew = !!view.subclassOptions.find((o) => o.id === focus.id)?.homebrew;
    }
  } else if (focus?.kind === 'option') {
    const o = view.featureSlots.flatMap((s) => s.options).find((x) => x.id === focus.id);
    title = o?.name ?? null;
    meta = o?.unmet ? t.luRequires(o.unmet) : null;
    body = o?.description || null;
    homebrew = !!o?.homebrew;
  } else if (focus?.kind === 'feature') {
    const f = view.gainedFeatures.find((o) => o.name === focus.id);
    title = f?.name ?? null;
    body = f?.description ?? null;
  }
  return (
    <section className="card flex flex-col gap-2.5 p-4" aria-live="polite" data-field="level-up-detail">
      {title === null ? (
        <p className="text-[13px] text-text-muted">{t.luDetailEmpty}</p>
      ) : (
        <>
          <div className="flex items-center justify-between gap-2.5">
            <h2 className="font-display text-[18px] text-on-surface">{title}</h2>
            {homebrew && <Tag>{t.homebrewTag}</Tag>}
          </div>
          {meta && <p className="text-[12.5px] text-crimson">{meta}</p>}
          {detail && <DetailBody detail={detail} />}
          {body && (
            <div className="border-t border-hairline pt-3 text-[13.5px]">
              <MarkdownText text={body} />
            </div>
          )}
        </>
      )}
    </section>
  );
}

/** A la derecha, abajo: lo que cambia en la ficha, de las dos fichas del
 *  motor. Solo se comparan números; ninguno se calcula acá. */
/** Lo que cambia de la ficha con la subida: lo usan «Cómo queda» y la
 *  celebración. Las cifras son del motor (`before` y `after`). */
function afterRows(before: ComputedSheet, after: ComputedSheet, t: Texts): { label: string; from: number; to: number }[] {
  return [
    { label: t.luRowLevel, from: before.level, to: after.level },
    { label: t.luRowMaxHp, from: before.maxHp, to: after.maxHp },
    ...ABILITIES.filter((a) => before.abilityScores[a] !== after.abilityScores[a]).map((a) => ({
      label: t.abilities[a],
      from: before.abilityScores[a] ?? 0,
      to: after.abilityScores[a] ?? 0,
    })),
    ...(before.proficiencyBonus !== after.proficiencyBonus
      ? [{ label: t.luRowProf, from: before.proficiencyBonus, to: after.proficiencyBonus }]
      : []),
    ...((before.wildShape?.count ?? 0) !== (after.wildShape?.count ?? 0)
      ? [{ label: t.wsFormsRow, from: before.wildShape?.count ?? 0, to: after.wildShape?.count ?? 0 }]
      : []),
    ...(after.spellcasting
      ? [
          { label: t.luRowSpellDc, from: before.spellcasting?.saveDc ?? 0, to: after.spellcasting.saveDc },
          { label: t.luRowPrepared, from: before.spellcasting?.preparedCount ?? 0, to: after.spellcasting.preparedCount },
        ]
      : []),
  ];
}

function AfterPanel({ before, after, t }: { before: ComputedSheet; after: ComputedSheet; t: Texts }) {
  return <AfterCard rows={afterRows(before, after, t)} heading={t.luAfterHeading} field="level-up-after" />;
}

/**
 * La celebración del final (el lienzo «Subida de nivel completada», opción A):
 * la ficha se oscurece, el rombo de la marca cae girando con el nivel nuevo, el
 * número late, un anillo dorado se abre y lo que cambia entra de a uno. Es el
 * último paso: «Confirmar» aplica la subida y «Deshacer» cierra sin aplicar.
 * Un `Dialog` de Radix: el foco queda adentro y `Escape` es «Deshacer».
 */
function Celebration({
  level,
  subtitle,
  rows,
  features,
  t,
  onUndo,
  onConfirm,
}: {
  level: number;
  subtitle: string;
  rows: { label: string; from: number; to: number }[];
  features: string[];
  t: Texts;
  onUndo: () => void;
  onConfirm: () => void;
}) {
  return (
    <CelebrationShell
      kind="level-up"
      onDismiss={onUndo}
      title={t.luCelebrateTitle(level)}
      subtitle={subtitle}
      hero={
        <>
          <span className="lv-ring absolute size-6 rounded-full border-2 border-gold" />
          <span className="lv-rombo absolute size-[62px] rounded-[var(--radius-mark)] border-2 border-gold bg-gold-soft" />
          <span className="lv-num font-display relative text-[40px] leading-none text-gold">{level}</span>
        </>
      }
      actions={
        <div className="mt-[26px] flex w-full gap-2.5">
          <Button tone="secondary" className="min-h-11 flex-1" onClick={onUndo} data-action="level-up-undo">
            {t.undo}
          </Button>
          <Button className="min-h-11 flex-[2]" onClick={onConfirm} data-action="level-up-confirm">
            {t.luConfirmShort}
          </Button>
        </div>
      }
    >
      {/* El escalonado sigue después del anillo: filas y rasgos en una sola cuenta. */}
      {rows.length > 0 && (
        <>
          <CelebrationHeading label={t.luChanged} />
          <dl className="plaque mt-2.5 divide-y divide-hairline px-3.5 py-0.5 text-[13.5px]">
            {rows.map((r, i) => (
              <div key={r.label} className="lv-up flex justify-between gap-3 py-[9px]" style={celebrationDelay(i)}>
                <dt>{r.label}</dt>
                <dd className="num font-bold tabular-nums">
                  {r.from} → <span className="text-gold">{r.to}</span>
                </dd>
              </div>
            ))}
          </dl>
        </>
      )}
      {features.length > 0 && (
        <>
          <CelebrationHeading label={t.luNewFeatures} spaced />
          <CelebrationPills items={features} start={rows.length} />
        </>
      )}
    </CelebrationShell>
  );
}

/** Un cupo de elección de rasgo. Lo que
 *  el personaje ya traía en un cupo que no se revisa queda fijo: lo elegido
 *  en esta subida, no. Con un solo lugar, tocar otra opción la cambia. */
function FeatureSlotBlock({
  slot,
  t,
  onChange,
  onFocus,
}: {
  slot: LevelUpView['featureSlots'][number];
  t: Texts;
  onChange: (ids: string[]) => void;
  onFocus: (id: string) => void;
}) {
  const { chosen, original, count } = slot;
  const full = chosen.length >= count;
  const copies = (ids: string[], id: string) => ids.filter((x) => x === id).length;
  const canDrop = (id: string) => slot.replaceable || !full || copies(chosen, id) > copies(original, id);
  const single = count === 1;
  const toggle = (id: string) => {
    if (chosen.includes(id)) {
      if (canDrop(id)) onChange(chosen.filter((x) => x !== id));
    } else if (!full) {
      onChange([...chosen, id]);
    } else if (single && chosen.every(canDrop)) {
      onChange([id]);
    }
  };
  return (
    <Block title={slot.name} status={<Status ready={full} count={[chosen.length, count]} t={t} />}>
      <div
        className="flex flex-col gap-2"
        role={single ? 'radiogroup' : 'group'}
        aria-label={slot.name}
      >
        {slot.options.map((o) => {
          const on = chosen.includes(o.id);
          return (
            <Option
              key={o.id}
              id={o.id}
              multi={!single}
              selected={on}
              disabled={on ? !canDrop(o.id) : o.unmet !== null || (full && !(single && chosen.every(canDrop)))}
              title={o.name}
              detail={!on && o.unmet !== null ? t.luRequires(o.unmet) : undefined}
              trailing={o.homebrew ? <Tag>{t.homebrewTag}</Tag> : undefined}
              onClick={() => {
                toggle(o.id);
                onFocus(o.id);
              }}
            />
          );
        })}
      </div>
    </Block>
  );
}

/** La opción de los PG: lo que suma, en grande, y lo que hace falta debajo. */
function BigOption({
  selected,
  title,
  value,
  detail,
  muted = false,
  onSelect,
  children,
}: {
  selected: boolean;
  title: string;
  value: ReactNode;
  detail: string;
  muted?: boolean;
  onSelect: () => void;
  children?: ReactNode;
}) {
  return (
    <div
      className={cx(
        'flex flex-col gap-3.5 rounded-[var(--radius-card)] border px-4 py-3.5',
        selected ? 'border-gold bg-gold-soft' : 'border-hairline bg-plaque',
      )}
    >
      <button type="button" role="radio" aria-checked={selected} onClick={onSelect} className="flex flex-col gap-3.5 text-left">
        <span className="flex items-center gap-3 font-medium text-on-surface">
          <span
            aria-hidden="true"
            className={cx(
              'flex h-[18px] w-[18px] items-center justify-center rounded-full border-[1.5px]',
              selected ? 'border-gold' : 'border-text-muted',
            )}
          >
            {selected && <span className="h-2 w-2 rounded-full bg-gold" />}
          </span>
          {title}
        </span>
        <span>
          <span
            className={cx(
              'block text-[28px] leading-[1.05] font-bold tabular-nums',
              muted ? 'text-text-muted' : selected ? 'text-gold' : 'text-on-surface',
            )}
            data-field="hp-value"
          >
            {value}
          </span>
          <span className="block text-[12.5px] text-on-surface-variant">{detail}</span>
        </span>
      </button>
      {children}
    </div>
  );
}

function SummaryRow({ label, status, onClick }: { label: string; status: ReactNode; onClick?: () => void }) {
  return (
    <div className="flex items-center justify-between gap-3 border-t border-hairline py-2.5 first:border-t-0">
      {onClick ? (
        <button type="button" onClick={onClick} className="text-left font-medium text-on-surface hover:text-gold">
          {label}
        </button>
      ) : (
        <span className="font-medium">{label}</span>
      )}
      {status}
    </div>
  );
}
