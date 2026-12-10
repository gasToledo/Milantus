import { Ban, Bed, BookOpen, Check, ChevronRight, Coffee, Crosshair, Dices, Heart, Info, Minus, Music, Plus, RefreshCw, Shield, ShieldHalf, Star, TriangleAlert, Zap } from 'lucide-react';
import { useEffect, useState, type ReactNode } from 'react';
import { nameOf } from '../api/catalog';
import { catalogLabel, type Advantage, type CharacterResource, type InnateSpell, type SpellcastingBlock } from '../engine';
import { useLang, useTexts } from '../i18n/context';
import { innateUseLabel, labelOf, type Lang, type Texts } from '../i18n/texts';
import { AppDialog } from '../ui/AppDialog';
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger, Select, Tooltip } from '../ui/primitives';
import { useRosterSettings } from '../api/queries';
import { ActionIcon } from '../ui/ActionIcon';
import { Button, ButtonLink } from '../ui/Button';
import { Card } from '../ui/Card';
import { Eyebrow, hpTone, Pill, Pips, ShieldBadge, SpendRecoverButtons, StatPlaque, ThinBar } from '../ui/data';
import { cx } from '../ui/cx';
import { useHpPulse } from '../ui/hpPulse';
import { useListMotion } from '../ui/listMotion';
import { prefersReducedMotion } from '../ui/motion';
import { ArrangeableColumns } from './ArrangeableColumns';
import { AttackDialog } from './AttackDialog';
import { COMBAT_DEFAULT } from './cardLayout';
import { resourceKey, signed } from './format';
import { CompanionsCard, useCompanionsShown } from './Companions';
import { InfoName } from './InfoName';
import { InnateCantripDialog } from './InnateCantripDialog';
import { SpellList, Tag } from './SpellList';
import { SpellSlotAction, SpellSlotGrid, spellSlotCells } from './SpellSlots';
import { resourceLeft, type SheetModel } from './model';
import { activeForm } from './WildShape';
import type { SheetWriter } from './writer';
import { advantageSources, ProficiencyRow } from './rows';
import { ABILITIES, isReactionSpell } from './vocabulary';

/**
 * Pestaña Combate: lo que se consulta en el turno y, en la ficha propia
 * (`model.write`), lo que se anota en él: daño, curación, PG temporales,
 * salvaciones de muerte, dados de golpe, espacios de conjuro, usos de
 * recursos, los descansos, la Inspiración Heroica y la concentración. Cada acción la hace el motor (`actOn`); acá no se
 * suma ni se resta nada. Preparar conjuros y cambiar el truco innato llevan a
 * su editor. Desde 5e6 muestra también maestrías, ventajas, dados de rasgos y
 * el texto de recursos (solo lectura). Los números son del motor; de la mesa (lo crudo) solo los PG
 * actuales, lo gastado y las condiciones. Transformado (Forma Salvaje), el
 * motor ya trae la ficha de la bestia: Ataques muestra los suyos con sus
 * rasgos debajo, y Conjuros avisa que no se lanza. La franja para
 * transformarse vive en la banda, no acá.
 */
export function CombatTab({ model }: { model: SheetModel }) {
  const t = useTexts();
  const companions = useCompanionsShown(model);
  return (
    <ArrangeableColumns
      model={model}
      tab="combate"
      defaults={COMBAT_DEFAULT}
      cards={{
        'hit-points': { title: t.hitPoints, node: <HitPointsCard model={model} /> },
        defense: { title: t.defenseHeading, node: <DefenseCard model={model} /> },
        ...(companions && { companions: { title: t.compTitle, node: <CompanionsCard model={model} /> } }),
        attacks: { title: t.attacksHeading, node: <AttacksCard model={model} /> },
        ...(hasSpellsCard(model.sheet) && { spells: { title: t.spellsHeading, node: <SpellsCard model={model} /> } }),
        saves: { title: t.savesHeading, node: <SavesCard model={model} /> },
        conditions: { title: t.conditionsHeading, node: <ConditionsCard model={model} /> },
        resources: { title: t.resourcesAndRests, node: <ResourcesCard model={model} /> },
      }}
    />
  );
}

/** `maxExhaustionLevel` del motor: el nivel en que el personaje muere. Es el
 *  tope de los pips; el que se guarda lo pone `setExhaustion`. */
const MAX_EXHAUSTION = 6;

function HitPointsCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, sheet } = model;
  const current = character.combat?.currentHp ?? 0;
  const temp = character.combat?.tempHp ?? 0;
  const ratio = sheet.maxHp <= 0 ? 0 : Math.min(1, Math.max(0, current / sheet.maxHp));
  const tone = hpTone(ratio);
  const used = character.combat?.hitDiceUsed ?? {};
  // Daño o curación: la cifra late, como en el Combate del DM.
  const pulse = useHpPulse(current);
  return (
    <Card id="hit-points" title={t.hitPoints} icon={Heart}>
      <p className="flex items-baseline gap-1.5">
        <span key={pulse.key} className={cx('num inline-block text-[34px] leading-none', tone.text, pulse.className)}>
          {current}
        </span>
        <span className="text-[15px] text-text-muted">{t.hpMaxSuffix(sheet.maxHp)}</span>
        {/* Los temporales, en oro junto a la cifra, como en el Combate del DM. */}
        {temp > 0 && (
          // `key`: cada valor nuevo entra con su fundido.
          <span key={temp} className="num step-in ml-1 inline-block text-[22px] leading-none text-gold" data-field="hp-temp">
            <span aria-hidden="true">+{temp}</span>
            <span className="sr-only">{t.encTempAria(temp)}</span>
          </span>
        )}
      </p>
      <div className="mt-3">
        <ThinBar
          value={current}
          max={sheet.maxHp}
          label={t.hitPoints}
          valueText={t.hpValueText(current, sheet.maxHp)}
          colorClassName={tone.bar}
          height={6}
          temp={temp}
        />
      </div>
      {model.write && <HitPointControls model={model} />}
      {model.write && <ConcentrationSavePanel model={model} />}
      {current <= 0 && <DeathSaves model={model} />}
      <dl className="mt-3 divide-y divide-hairline border-t border-hairline text-[13px]">
        {Object.entries(sheet.hitDiceBySize).map(([size, total]) => (
          <Line key={size} label={t.hitDice}>
            {t.hitDiceValue(Math.max(0, total - (used[size] ?? 0)), total, size)}
          </Line>
        ))}
        {!model.write && character.combat?.heroicInspiration && (
          <Line label={t.heroicInspiration}>
            <Check size={16} aria-hidden="true" className="inline text-gold" />
            <span className="sr-only">{t.yes}</span>
          </Line>
        )}
        {!model.write && character.combat?.bardicInspirationDie && (
          <Line label={t.bardicInspiration}>d{character.combat.bardicInspirationDie}</Line>
        )}
      </dl>
      {model.write && <HitDieButton model={model} />}
      {model.write && <InspirationToggle model={model} />}
      {model.write && <BardicInspirationToggle model={model} />}
    </Card>
  );
}

/** El casillero de la Inspiración Heroica: se toca para marcarla o gastarla.
 *  Con ella se pinta del dorado suave de lo activo y la estrella se llena; sin
 *  ella se hunde a la placa. Solo la estrella y el nombre: el estado ya lo
 *  dicen el color, la estrella y `aria-pressed`. */
function InspirationToggle({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, write } = model;
  const has = Boolean(character.combat?.heroicInspiration);
  return (
    <button
      type="button"
      aria-pressed={has}
      title={has ? t.inspirationSpend : t.inspirationMark}
      onClick={() => write!.act({ type: 'heroicInspiration', value: !has })}
      className={`pick mt-3 flex w-full items-center gap-2.5 rounded-[var(--radius-card)] border px-3 py-2 text-left ${
        has ? 'border-gold bg-gold-soft text-gold' : 'border-hairline bg-plaque text-text-muted'
      }`}
    >
      <Star size={20} aria-hidden="true" fill={has ? 'currentColor' : 'none'} className="shrink-0" />
      <span className="min-w-0 flex-1 font-medium">{t.heroicInspiration}</span>
    </button>
  );
}

/** La Inspiración Bárdica que le dio un bardo: un solo dado a la vez. Sin
 *  dado, la fila abre los cuatro de la tabla; con dado se dora como la
 *  Heroica y tocarla lo gasta. Qué dado vale lo decide el motor. */
function BardicInspirationToggle({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, write } = model;
  const die = character.combat?.bardicInspirationDie ?? null;
  const row = 'pick mt-3 flex w-full items-center gap-2.5 rounded-[var(--radius-card)] border px-3 py-2 text-left';
  if (die) {
    return (
      <button
        type="button"
        aria-pressed
        title={t.bardicSpend}
        onClick={() => write!.act({ type: 'bardicInspiration', die: null })}
        className={`${row} border-gold bg-gold-soft text-gold`}
      >
        <Music size={20} aria-hidden="true" className="shrink-0" />
        <span className="min-w-0 flex-1 font-medium">{t.bardicWithDie(die)}</span>
      </button>
    );
  }
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <button type="button" aria-pressed={false} className={`${row} border-hairline bg-plaque text-text-muted`}>
          <Music size={20} aria-hidden="true" className="shrink-0" />
          <span className="min-w-0 flex-1 font-medium">{t.bardicInspiration}</span>
        </button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="start">
        {([6, 8, 10, 12] as const).map((n) => (
          <DropdownMenuItem key={n} onSelect={() => write!.act({ type: 'bardicInspiration', die: n })}>
            {t.bardicDieOption(n)}
          </DropdownMenuItem>
        ))}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

/** Gastar un dado de golpe para curarse: la tirada y el mod. de CON los pone
 *  el motor, que dice cuánto curó. Sin dados, deshabilitado. */
function HitDieButton({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, sheet, write } = model;
  const total = Object.values(sheet.hitDiceBySize).reduce((a, b) => a + b, 0);
  const spent = Object.values(character.combat?.hitDiceUsed ?? {}).reduce((a, b) => a + b, 0);
  const left = Math.max(0, total - spent);
  return (
    <Button
      tone="secondary"
      icon={Dices}
      className="mt-3"
      disabled={left <= 0}
      onClick={() => {
        const r = write!.act({ type: 'spendHitDie' });
        if (r) write!.notify(t.hitDieHealed(r.outcome.healed ?? 0), { tone: 'success' });
      }}
    >
      {t.hitDieButton(left, total)}
    </Button>
  );
}

/** Cantidad, Daño, Curar y PG temp: un campo y tres verbos. Un campo vacío
 *  o inválido cuenta 0. */
function HitPointControls({ model }: { model: SheetModel }) {
  return (
    <AmountControls
      id="hp-amount"
      dataControls="hit-points"
      onRun={(type, amount) => model.write!.act({ type, amount })}
    />
  );
}

/**
 * La salvación de CON que pide el daño estando concentrado (lámina «Ficha: el
 * daño pide la salvación de concentración»): debajo de lo que la provocó, y
 * no se va sola. La CD y la cola son del motor; el bono, de `computeSheet`.
 * Una tirada por cada daño: con más de una dice «1 de N» y, al superar una, la
 * CD late y pasa a la siguiente. Fallarla termina la concentración.
 */
function ConcentrationSavePanel({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, sheet, write } = model;
  const saves = character.combat?.concentrationSaves ?? [];
  const motion = useListMotion(saves.length > 0 ? ['save'] : [], (k) => k, 0, undefined, 200);
  // La última cola que hubo, para salir con ella; y el latido de la CD.
  const sig = saves.join(',');
  const [view, setView] = useState({ sig, saves, bump: 0 });
  if (view.sig !== sig) {
    setView({
      sig,
      saves: saves.length > 0 ? saves : view.saves,
      bump: saves.length > 0 && saves.length < view.saves.length ? view.bump + 1 : view.bump,
    });
  }
  if (saves.length === 0 && motion.gone.length === 0) return null;
  const shown = saves.length > 0 ? saves : view.saves;
  const resolve = (success: boolean) => write!.act({ type: 'concentrationSave', success });
  return (
    <section
      aria-live="polite"
      aria-label={t.concSaveRegion}
      data-field="concentration-save"
      className={cx(
        'conc-save mt-2.5 grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-3.5 gap-y-2.5 rounded-[var(--radius-card)] border border-gold bg-gold-soft p-3',
        saves.length === 0 && 'leaving',
      )}
    >
      <div className="min-w-0">
        <p className="text-[14px] font-medium text-on-surface">
          {t.concSaveTitle}
          {shown.length > 1 && t.concSaveQueue(shown.length)}
        </p>
        <p className="mt-[3px] text-[12.5px] text-on-surface-variant">
          {t.concSaveBonus} <b className="text-on-surface tabular-nums">{signed(sheet.savingThrows.constitution ?? 0)}</b>
        </p>
      </div>
      <div className="row-span-2 min-w-16 rounded-[var(--radius-card)] bg-plaque px-2.5 py-1.5 text-center">
        <span className="block text-[10px] tracking-[1.2px] text-text-muted uppercase">{t.concSaveDc}</span>
        {/* `key`: cada CD nueva vuelve a disparar el latido. */}
        <span key={view.bump} className={cx('font-display mt-0.5 block text-[26px] leading-none text-gold', view.bump > 0 && 'dc-bump')}>
          {shown[0]}
        </span>
      </div>
      <div className="flex flex-wrap gap-2">
        <Button tone="success" onClick={() => resolve(true)}>
          {t.concSavePassed}
        </Button>
        <Button tone="danger" onClick={() => resolve(false)}>
          {t.concSaveFailed}
        </Button>
      </div>
    </section>
  );
}

/** La línea de la concentración en la tarjeta de conjuros, con «Terminar».
 *  Al superar una salvación el rayo se pone verde 400 ms; al terminar (a mano,
 *  por una salvación fallida o por caer) se rompe con el gesto de la Mesa. */
function ConcentrationLine({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, write } = model;
  const current = character.combat?.concentratingOn ?? null;
  const pending = character.combat?.concentrationSaves?.length ?? 0;
  const motion = useListMotion(current ? [current] : [], (c) => c, 300);
  // Una salvación superada: la misma concentración, una tirada menos.
  const [seen, setSeen] = useState({ current, pending, kept: false });
  if (seen.current !== current || seen.pending !== pending) {
    const passed = current !== null && current === seen.current && pending < seen.pending && !prefersReducedMotion();
    setSeen({ current, pending, kept: passed || (seen.kept && current === seen.current) });
  }
  useEffect(() => {
    if (!seen.kept) return;
    const id = setTimeout(() => setSeen((s) => ({ ...s, kept: false })), 400);
    return () => clearTimeout(id);
  }, [seen.kept, seen.pending]);
  const lines = [...motion.gone, ...(current ? [current] : [])];
  if (lines.length === 0) return null;
  return (
    <>
      {lines.map((spell) => (
        <div
          key={spell}
          className={cx(
            'conc-line flex items-center gap-2 rounded-[var(--radius-nav)] border border-gold px-3 py-2 text-[13px]',
            motion.phase(spell),
            spell === current && seen.kept && 'kept',
          )}
        >
          <Zap size={18} aria-hidden="true" className="shrink-0 text-gold" />
          <span className="conc-text min-w-0 flex-1">{t.spellsConcentratingOn(spell)}</span>
          {spell === current && (
            <Button tone="secondary" onClick={() => write!.act({ type: 'endConcentration' })}>
              {t.spellsEndConcentration}
            </Button>
          )}
        </div>
      ))}
    </>
  );
}

/** El campo de cantidad con Daño, Curar y PG temp: lo comparten los PG del
 *  personaje y los de cada compañero. [id] ata el rótulo al campo y tiene que
 *  ser único en la pantalla; [onRun] recibe la cantidad ya leída. */
export function AmountControls({
  id,
  dataControls,
  onRun,
  className = 'mt-3',
}: {
  id: string;
  dataControls: string;
  onRun: (type: 'damage' | 'heal' | 'tempHp', amount: number) => void;
  className?: string;
}) {
  const t = useTexts();
  const [amount, setAmount] = useState('');
  const run = (type: 'damage' | 'heal' | 'tempHp') => {
    onRun(type, Number.parseInt(amount, 10) || 0);
    setAmount('');
  };
  return (
    <div className={`${className} flex flex-wrap items-center gap-2`} data-controls={dataControls}>
      <label htmlFor={id} className="sr-only">
        {t.hpAmount}
      </label>
      <input
        id={id}
        type="number"
        inputMode="numeric"
        min={0}
        value={amount}
        onChange={(e) => setAmount(e.target.value)}
        placeholder={t.hpAmount}
        className="num h-9 w-[110px] rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3 text-[14px] text-on-surface transition-colors duration-[120ms] ease-out placeholder:font-normal placeholder:text-text-muted hover:border-on-surface-variant"
      />
      <Button tone="danger" icon={Minus} onClick={() => run('damage')}>
        {t.hpDamage}
      </Button>
      <Button tone="secondary" icon={Plus} onClick={() => run('heal')}>
        {t.hpHeal}
      </Button>
      <Button tone="secondary" onClick={() => run('tempHp')}>
        {t.hpTemp}
      </Button>
    </div>
  );
}

/** A 0 PG, los éxitos y fallos. Se leen en
 *  cualquier ficha; marcarlos, solo en la propia. Que tres éxitos estabilicen
 *  y tres fallos maten lo dice el motor. */
function DeathSaves({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, write } = model;
  const successes = character.combat?.deathSuccesses ?? 0;
  const failures = character.combat?.deathFailures ?? 0;
  // `natural`: el 20 del dado lo levanta con 1 PG y el 1 cuenta dos fallos.
  // La regla es del motor; acá solo se dice qué salió.
  const mark = (success: boolean, natural = false) => {
    const r = write!.act({ type: 'deathSave', success, natural });
    if (r?.outcome.deathSave === 'stable') write!.notify(t.stabilized, { tone: 'success' });
    if (r?.outcome.deathSave === 'revived') write!.notify(t.revivedWithOne, { tone: 'success' });
    if (r?.outcome.deathSave === 'dead') write!.notify(t.characterDied, { tone: 'error' });
  };
  return (
    <div className="step-in mt-4" data-death-saves>
      <Eyebrow>{t.deathSaves}</Eyebrow>
      {/* Estable ya no tira: en lugar de los puntos y los botones, el tilde.
          Se apaga al curarse o al recibir daño (`CombatOps`). */}
      {character.combat?.stable ? (
        <DeathStable className="mt-2" />
      ) : (
        <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-2">
          <span className="flex items-center gap-2" data-field="death-successes">
            <Pips max={3} left={successes} label={t.deathSuccesses(successes)} />
            {write && (
              <>
                <Button tone="secondary" onClick={() => mark(true)}>
                  {t.deathSuccessPlus}
                </Button>
                <Button tone="secondary" onClick={() => mark(true, true)}>
                  {t.deathNat20Plus}
                </Button>
              </>
            )}
          </span>
          <span className="flex items-center gap-2" data-field="death-failures">
            <Pips max={3} left={failures} label={t.deathFailures(failures)} tone="crimson" />
            {write && (
              <>
                <Button tone="secondary" onClick={() => mark(false)}>
                  {t.deathFailurePlus}
                </Button>
                <Button tone="secondary" onClick={() => mark(false, true)}>
                  {t.deathNat1Plus}
                </Button>
              </>
            )}
          </span>
        </div>
      )}
    </div>
  );
}

/** «Estable» con su tilde: lo usan la ficha y la Mesa. */
export function DeathStable({ className }: { className?: string }) {
  const t = useTexts();
  return (
    <span className={cx('flex items-center gap-2 text-[13px] font-medium text-verdant', className)}>
      <Check size={16} aria-hidden="true" />
      {t.deathStable}
    </span>
  );
}

function DefenseCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, sheet, catalog } = model;
  const armor = character.equippedArmorId
    ? nameOf(catalog.armor, character.equippedArmorId)
    : t.noArmor;
  const line = [armor, character.shieldEquipped ? t.shield : null].filter(Boolean).join(' + ');
  const damage = (ids: string[]) => ids.map((id) => labelOf(t.damageTypes, id)).sort().join(', ');
  return (
    <Card id="defense" title={t.defenseHeading} icon={Shield}>
      <div className="flex items-center gap-3.5">
        <span data-stat="defense-ac">
          <ShieldBadge value={sheet.armorClass} label={t.acLabel(sheet.armorClass)} height={60} />
        </span>
        <div className="min-w-0">
          <Eyebrow className="!text-[10px] !tracking-[1.2px]">{t.armor}</Eyebrow>
          <p className="mt-0.5 break-words">{line}</p>
          {sheet.resistances.length > 0 && (
            <p className="mt-1.5 text-[12.5px] text-text-muted">{t.resistances(damage(sheet.resistances))}</p>
          )}
          {sheet.immunities.length > 0 && (
            <p className="mt-1 text-[12.5px] text-text-muted">{t.immunities(damage(sheet.immunities))}</p>
          )}
          {sheet.conditionImmunities.length > 0 && (
            <p className="mt-1 text-[12.5px] text-text-muted">
              {t.conditionImmunities(
                [...sheet.conditionImmunities].map((id) => labelOf(t.conditions, id)).sort().join(', '),
              )}
            </p>
          )}
        </div>
      </div>
      {/* Con dos clases que dan Defensa sin armadura (Monje + Bárbaro) la
          fórmula se elige; el motor cuenta cuál rige y qué opciones hay. Solo
          en la ficha propia: la ajena no tiene controles. */}
      {model.write && sheet.unarmoredDefenseOptions.length > 1 && (
        <div className="mt-3">
          <Select
            label={t.unarmoredFormula}
            value={sheet.selectedUnarmoredDefenseClassId ?? sheet.unarmoredDefenseOptions[0]?.classId ?? ''}
            onValueChange={(classId) => model.write?.act({ type: 'setUnarmoredDefense', classId })}
            options={sheet.unarmoredDefenseOptions.map((o) => ({
              value: o.classId ?? '',
              label: [nameOf(catalog.classes, o.classId ?? '') ?? o.classId, t.abilities[o.ability], o.allowShield ? t.shield : null]
                .filter(Boolean)
                .join(' · '),
            }))}
          />
        </div>
      )}
    </Card>
  );
}

function AttacksCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { sheet } = model;
  const form = activeForm(model);
  const notes = [...(form?.traits ?? []), ...(form?.actions ?? [])].filter(
    (n): n is { name: string; description: string } => Boolean(n.description),
  );
  // El ataque con el detalle abierto, por su clave: la ficha se recalcula y el
  // diálogo tiene que mostrar lo nuevo.
  const [openKey, setOpenKey] = useState<string | null>(null);
  // El nombre: la Garra y el Mordisco del oso comparten `weaponId`.
  const keyOf = (a: (typeof sheet.attacks)[number]) => `${a.weaponId}-${a.name}-${a.sourceEntryId ?? ''}-${a.offHand}`;
  const open = sheet.attacks.find((a) => keyOf(a) === openKey);
  const dice = sheet.scalingDice;
  return (
    <Card id="attacks" title={t.attacksHeading} icon={Crosshair}>
      {sheet.attacks.length === 0 && dice.length === 0 ? (
        <p className="text-[13px] text-text-muted">{t.noAttacks}</p>
      ) : (
        <ul className="divide-y divide-hairline border-t border-hairline">
          {sheet.attacks.map((a) => {
            const note = [
              // Un ataque de bestia sin daño (el agarre) no lleva el tramo. El
              // «o» de un daño extra de dos tipos ya viene resuelto por el motor.
              a.damage || a.extraDamage?.length ? a.damageText : null,
              a.range ? t.attackRange(a.range[0], a.range[1]) : null,
            ]
              .filter(Boolean)
              .join(' · ');
            const marks = [
              a.mastery && <Pill key="mastery">{t.combatMastery(catalogLabel('mastery', a.mastery))}</Pill>,
              ...a.modeBonuses.map((b) => <Tag key={`mode-${b.modeId}`}>{`${b.name.toUpperCase()} ${signed(b.amount)}`}</Tag>),
              a.critRange < 20 && <Pill key="crit">{t.combatCritRange(a.critRange)}</Pill>,
              a.offHand && <Pill key="off">{t.combatOffHand}</Pill>,
            ].filter(Boolean);
            return (
              <li key={keyOf(a)} data-attack={a.weaponId}>
                {/* Toda la fila abre el detalle; sangra 8 px a cada lado para
                    que el hundido no toque el texto. */}
                <button
                  type="button"
                  data-action="attack-detail"
                  aria-label={t.attackDetailOpen(a.name, signed(a.attackBonus))}
                  onClick={() => setOpenKey(keyOf(a))}
                  className="group -mx-2 flex w-[calc(100%+16px)] cursor-pointer items-center gap-2.5 rounded-[var(--radius-nav)] px-2 py-2.5 text-left hover:bg-plaque"
                >
                  <ActionIcon
                    kind={a.action === 'bonusAction' ? 'bonus' : 'action'}
                    label={a.action === 'bonusAction' ? t.combatBonusAction : t.combatAction}
                  />
                  <span className="min-w-0 flex-1">
                    <span className="block font-medium break-words">{a.name}</span>
                    {a.catalogName && <span className="mt-0.5 block text-[12px] text-text-muted">{a.catalogName}</span>}
                    <span className="mt-0.5 block text-[12px] text-text-muted">{note}</span>
                    {marks.length > 0 && <span className="mt-1 flex flex-wrap items-center gap-1.5">{marks}</span>}
                  </span>
                  <span className="num shrink-0 text-[18px] text-gold" data-field="attack-bonus">
                    <span aria-hidden="true">{signed(a.attackBonus)}</span>
                    <span className="sr-only">{t.attackBonusLabel(signed(a.attackBonus))}</span>
                  </span>
                  <ChevronRight size={16} aria-hidden="true" className="shrink-0 text-text-muted group-hover:text-on-surface" />
                </button>
              </li>
            );
          })}
          {/* Los dados de un rasgo que no es un arma (Ataque Furtivo): van con
              los ataques porque es ahí donde se buscan en el turno. */}
          {dice.map((d) => (
            <li key={d.name} data-scaling-dice={d.name} className="flex items-center gap-3 py-2.5">
              <p className="min-w-0 flex-1 font-medium break-words">{d.name}</p>
              <span className="num shrink-0 text-[18px] text-gold">{d.dice}</span>
            </li>
          ))}
        </ul>
      )}
      {open && <AttackDialog model={model} attack={open} onClose={() => setOpenKey(null)} />}
      {/* Lo que el perfil de la bestia dice de sí misma (Pies Ligeros, el
          empujón del lobo): en el turno es lo que se consulta junto a los
          ataques, y se ve también sin escritura. */}
      {form && notes.length > 0 && (
        <div data-field="wild-shape-traits" className="mt-3 flex flex-col gap-2 border-t border-hairline pt-3">
          {notes.map((n, i) => (
            <p key={`${n.name}-${i}`} className="text-[13px] text-on-surface-variant">
              <span className="font-medium text-on-surface">{n.name}</span> {n.description}
            </p>
          ))}
        </div>
      )}
    </Card>
  );
}

/**
 * Conjuros: por cada fuente de lanzamiento (una por clase lanzadora) la CD,
 * el ataque y la aptitud, cuántos hay preparados y los trucos; después los
 * espacios con lo que queda, y las reacciones. Si el personaje no lanza nada,
 * la tarjeta no aparece.
 */
/** Si Conjuros se dibuja: hay lanzamiento, conjuros innatos o rasgos con usos.
 *  Lo pregunta también `CombatTab`, para acomodar solo las tarjetas que hay. */
function hasSpellsCard(sheet: SheetModel['sheet']): boolean {
  const blocks = sheet.spellcastingBlocks.length > 0 || !!sheet.spellcasting;
  const abilities = sheet.passives.some((p) => p.resourceKey && sheet.resources.some((r) => resourceKey(r) === p.resourceKey));
  return blocks || sheet.innateSpells.length > 0 || abilities;
}

function SpellsCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, sheet, catalog, write } = model;
  // El conjuro que se quiere empezar mientras hay compañeros que dependen de
  // la concentración actual: se pregunta antes de despedirlos.
  const [cutFor, setCutFor] = useState<string | null>(null);
  const [swapping, setSwapping] = useState<InnateSpell | null>(null);
  // Preferencia de la cuenta: la lista deja de seguir a la celda, que sigue
  // sirviendo para lanzar.
  const fullList = useRosterSettings().data?.spellListFull === true;
  const form = activeForm(model);
  const blocks: SpellcastingBlock[] =
    sheet.spellcastingBlocks.length > 0
      ? sheet.spellcastingBlocks
      : sheet.spellcasting
        ? [{ classId: character.classId, classLevel: sheet.level, spellcasting: sheet.spellcasting }]
        : [];

  // Lo elegido se junta así: la lista vieja y las de
  // cada clase, sin repetir. Contar lo elegido no es una regla; el tope sí, y
  // ese es del motor (`preparedCount`, `cantripsKnown`).
  const spellIdsFor = (classId: string) =>
    new Set([...(character.classSpellIds?.[classId] ?? (blocks.length === 1 ? (character.spellIds ?? []) : []))]);
  const cantripIdsFor = (classId: string) =>
    new Set([...(character.classCantripIds?.[classId] ?? (blocks.length === 1 ? (character.cantripIds ?? []) : []))]);

  // Reacciones: los conjuros de rasgo (con su uso, CD y ataque ya calculados)
  // y los elegidos de clase cuyo tiempo de lanzamiento es una reacción.
  const spell = (id: string) => catalog.spells.find((s) => s.id === id);
  const chosen = new Set([
    ...blocks.flatMap((b) => [...spellIdsFor(b.classId)]),
    ...sheet.alwaysPreparedSpellIds,
  ]);

  // La grilla tiene una celda por nivel con espacios o con algún conjuro
  // elegido; los espacios y lo gastado son del motor y de la mesa.
  const cells = spellSlotCells({
    normal: sheet.normalSpellSlotsByLevel,
    pact: sheet.pactSlotsByLevel,
    normalUsed: character.combat?.spellSlotsUsed,
    pactUsed: character.combat?.pactSlotsUsed,
    spellLevels: [...chosen].map((id) => Number(spell(id)?.level ?? 0)),
  });
  // Solo se calcula al montar: gastar el último espacio o descansar no debe
  // mover la elección de quien está mirando otro nivel.
  const [selected, setSelected] = useState<string | null>(
    () => (cells.find((c) => c.max > c.used) ?? cells[0])?.key ?? null,
  );
  const abilities = sheet.passives.flatMap((p) => {
    const resource = sheet.resources.find((r) => resourceKey(r) === p.resourceKey);
    return resource && p.resourceKey ? [{ ...p, resourceKey: p.resourceKey, resourceName: resource.name, left: resourceLeft(model, resource), max: resource.max }] : [];
  });
  if (!hasSpellsCard(sheet)) return null;
  const cell = cells.find((c) => c.key === selected) ?? cells[0];

  const innateReactions = sheet.innateSpells.filter((s) => isReactionSpell(spell(s.spellId)));
  const innateIds = new Set(sheet.innateSpells.map((s) => s.spellId));
  const classReactionIds = [...chosen].filter((id) => !innateIds.has(id) && isReactionSpell(spell(id)));

  const previous = character.combat?.concentratingOn ?? null;
  const dependents = (character.combat?.companions ?? [])
    .filter((c) => c.concentration)
    .map((c) => nameOf(catalog.creatures, c.creatureId) ?? c.creatureId);
  const concentrate = (spell: string) => {
    const r = write!.act({ type: 'concentrate', spell });
    // Cambiar de conjuro se avisa después; empezar de cero no hace falta.
    if (r && previous) {
      const gone = r.outcome.dismissed ?? [];
      write!.notify(t.spellsSwitched(spell, previous, gone.length, gone.join(', ')));
    }
  };
  const onConcentrate = (spell: string) => {
    if (spell === previous) return;
    if (dependents.length > 0) setCutFor(spell);
    else concentrate(spell);
  };

  const editButton = (b: SpellcastingBlock) =>
    write && (
      <ButtonLink tone="primary" internal data-action="edit-spells" href={write.routes.spells(b.classId)}>
        {b.spellcasting.preparation === 'prepared' ? t.seActionPrepare : t.seActionEdit}
      </ButtonLink>
    );
  const single = blocks.length === 1 ? blocks[0]! : null;

  return (
    <Card id="spells" title={t.spellsHeading} icon={BookOpen} trailing={single && editButton(single)}>
      <div className="flex flex-col gap-4">
        {form && !sheet.wildShape?.canCast && (
          <div
            data-field="wild-shape-block"
            className="flex items-center gap-2 rounded-[var(--radius-nav)] border border-gold px-3 py-2 text-[13px]"
          >
            <Ban size={18} aria-hidden="true" className="shrink-0 text-gold" />
            <span className="min-w-0 flex-1">{t.wsNoCast(form.name)}</span>
          </div>
        )}
        {write && <ConcentrationLine model={model} />}
        {blocks.map((b) => {
          const sc = b.spellcasting;
          const prepared = spellIdsFor(b.classId).size;
          const cantrips = cantripIdsFor(b.classId).size;
          return (
            <div key={b.classId} data-spellcasting={b.classId}>
              {blocks.length > 1 && (
                <Eyebrow className="mb-2">{t.classLevel(nameOf(catalog.classes, b.classId) ?? b.classId, b.classLevel)}</Eyebrow>
              )}
              <dl className="grid grid-cols-3 gap-2">
                <StatPlaque id="spell-dc" label={t.spellDcCard} value={sc.saveDc} />
                <StatPlaque id="spell-attack" label={t.spellAttack} value={signed(sc.attackBonus)} />
                <StatPlaque
                  id="spell-ability"
                  label={t.spellAbility}
                  value={
                    <>
                      <span aria-hidden="true">{t.abilityAbbr[sc.ability]}</span>
                      <span className="sr-only">{t.abilities[sc.ability]}</span>
                    </>
                  }
                />
              </dl>
              {/* Con una sola clase el botón vive en la cabecera y los cupos en
                  las pestañas; con varias, cada bloque conserva los suyos. */}
              {!single && (
                <div className="mt-2.5 flex flex-wrap items-center justify-between gap-x-3 gap-y-2">
                  <p className="text-[13px] text-on-surface-variant tabular-nums">
                    {[
                      sc.preparation === 'prepared' ? t.spellsPrepared(prepared, sc.preparedCount) : t.spellsKnown(prepared),
                      sc.cantripsKnown > 0 ? t.spellsCantrips(cantrips, sc.cantripsKnown) : null,
                    ]
                      .filter(Boolean)
                      .join(' · ')}
                  </p>
                  {editButton(b)}
                </div>
              )}
            </div>
          );
        })}

        <SpellSlotGrid cells={cells} selected={cell?.key ?? null} onSelect={setSelected} />
        <SpellSlotAction cell={cell} write={write} />

        <div className="border-t border-hairline pt-3">
          <SpellList
            levelFilter={cell && !fullList ? { upTo: cell.pact, level: cell.level } : null}
            caps={
              single
                ? {
                    cantrips: single.spellcasting.cantripsKnown,
                    spells: single.spellcasting.preparation === 'prepared' ? single.spellcasting.preparedCount : null,
                  }
                : null
            }
            cantripIds={[...(character.cantripIds ?? []), ...Object.values(character.classCantripIds ?? {}).flat()]}
            spellIds={[...(character.spellIds ?? []), ...Object.values(character.classSpellIds ?? {}).flat()]}
            damageBonuses={sheet.spellDamageBonuses}
            casting={sheet.spellcasting}
            abilityModifiers={sheet.abilityModifiers}
            alwaysPreparedIds={sheet.alwaysPreparedSpellIds}
            innate={sheet.innateSpells}
            abilities={abilities}
            onUseAbility={write ? (key) => write.act({ type: 'spendResource', resource: key }) : undefined}
            preparation={sheet.spellcasting?.preparation ?? null}
            preparedSwap={single?.spellcasting.preparedSwap ?? null}
            innateReactions={innateReactions}
            classReactionIds={classReactionIds}
            catalog={catalog.spells}
            innateNote={(s) => innateNote(s, t)}
            onConcentrate={write ? onConcentrate : undefined}
            onSwapInnate={write ? setSwapping : undefined}
          />
        </div>
      </div>
      {swapping && write && (
        <InnateCantripDialog model={model} write={write} innate={swapping} onClose={() => setSwapping(null)} />
      )}
      {cutFor && (
        <AppDialog
          open
          onOpenChange={(open) => !open && setCutFor(null)}
          title={t.spellsCutTitle}
          actions={[
            { label: t.cancel },
            { label: t.spellsConcentrateAnyway, primary: true, onSelect: () => concentrate(cutFor) },
          ]}
        >
          <p className="text-[14px]">
            {t.spellsCutBody(cutFor, previous ?? t.spellsCurrentConcentration, dependents.length, dependents.join(', '))}
          </p>
        </AppDialog>
      )}
    </Card>
  );
}

function innateNote(s: InnateSpell, t: ReturnType<typeof useTexts>): string {
  return [
    innateUseLabel(t, s),
    t.abilityAbbr[s.ability],
    t.dcValue(s.saveDc),
    t.attackValue(signed(s.attackBonus)),
  ].join(' · ');
}

/** Una ventaja que no cabe en una fila, dicha en una frase. Los estados salen
 *  del glosario del motor; en español van en minúscula dentro de la frase («contra
 *  envenenado») y en inglés 2024 se escriben con mayúscula. */
function conditionalAdvantageText(v: Advantage, t: Texts, lang: Lang): string {
  const conditions = v.conditions
    .map((c) => catalogLabel('damageType', c))
    .map((label) => (lang === 'es' ? label.toLowerCase() : label))
    .join(', ');
  const text =
    v.roll === 'deathSave'
      ? t.advantageDeathSaves
      : v.vsSpells
        ? t.advantageSavesVsSpells
        : v.roll === 'check'
          ? t.advantageChecksToEnd(conditions)
          : t.advantageSavesAgainst(conditions);
  return `${text} · ${advantageSources([v], t)}`;
}

function SavesCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const lang = useLang();
  const { sheet } = model;
  return (
    <Card id="saves" title={t.savesHeading} icon={ShieldHalf}>
      <ul className="flex flex-col gap-0.5">
        {ABILITIES.map((ability) => (
          <ProficiencyRow
            key={ability}
            id={ability}
            kind="save"
            label={t.abilities[ability]}
            modifier={sheet.savingThrows[ability] ?? 0}
            floor={sheet.savingThrowFloors[ability]}
            proficient={sheet.savingThrowProficiencies.includes(ability)}
            advantage={sheet.saveAdvantages[ability]}
          />
        ))}
      </ul>
      {/* Las ventajas contra un estado o contra conjuros van al pie y no en la
          fila de su característica: marcarlas ahí diría que valen en toda
          salvación de Constitución, y la del enano vale solo contra veneno. */}
      {sheet.conditionalAdvantages.length > 0 && (
        <div className="mt-2.5 flex flex-col gap-0.5">
          {sheet.conditionalAdvantages.map((v, i) => (
            <p key={i} className="text-[12.5px] text-text-muted">
              {conditionalAdvantageText(v, t, lang)}
            </p>
          ))}
        </div>
      )}
    </Card>
  );
}

function ConditionsCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, catalog, write } = model;
  const conditions = character.combat?.conditions ?? [];
  const exhaustion = character.combat?.exhaustion ?? 0;
  const concentrating = character.combat?.concentratingOn;
  const any = conditions.length > 0 || exhaustion > 0 || Boolean(concentrating);
  const concentratingPill = concentrating && (
    <Pill as="li" highlighted={false}>
      {t.concentrating(nameOf(catalog.spells, concentrating) ?? concentrating)}
    </Pill>
  );
  // En la ficha propia los estados son chips que se marcan y el cansancio un
  // contador; sin escritura, solo lo que está puesto.
  if (write) {
    return (
      <Card id="conditions" title={t.conditionsHeading} icon={Zap}>
        <ConditionChips model={model} />
        <ExhaustionRow model={model} />
        {concentratingPill && <ul className="mt-3 flex flex-wrap gap-1.5">{concentratingPill}</ul>}
      </Card>
    );
  }
  return (
    <Card id="conditions" title={t.conditionsHeading} icon={Zap}>
      {any ? (
        <ul className="flex flex-wrap gap-1.5">
          {conditions.map((c) => (
            <Pill as="li" key={c}>
              {labelOf(t.conditions, c)}
            </Pill>
          ))}
          {exhaustion > 0 && <Pill as="li">{t.exhaustion(exhaustion)}</Pill>}
          {concentratingPill}
        </ul>
      ) : (
        <p className="text-[13px] text-text-muted">{t.noConditions}</p>
      )}
    </Card>
  );
}

/** Los 13 estados como chips que se marcan, con
 *  la regla de cada uno al pasar el mouse. Marcar uno que incapacita termina
 *  la concentración y los modos activos: lo hace el motor, y avisa quién se
 *  fue con la concentración. */
function ConditionChips({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, write } = model;
  return (
    <ConditionToggleList
      controls="conditions"
      attr="data-condition"
      active={character.combat?.conditions ?? []}
      onToggle={(id, value) => {
        const r = write!.act({ type: 'setCondition', condition: id, value });
        const gone = r?.outcome.dismissed ?? [];
        if (gone.length > 0) write!.notify(t.conditionsDismissed(gone.join(', ')));
      }}
    />
  );
}

/** Los estados como chips que se marcan: los de la ficha y los de cada
 *  compañero. [attr] es el atributo con que se encuentra cada chip y
 *  [controls] el que marca la lista como control de escritura. */
export function ConditionToggleList({
  active,
  onToggle,
  attr,
  controls,
}: {
  active: string[];
  onToggle: (id: string, value: boolean) => void;
  attr: 'data-condition' | 'data-companion-condition';
  controls: string;
}) {
  const t = useTexts();
  return (
    <ul className="flex flex-wrap gap-1.5" data-controls={controls}>
      {Object.keys(t.conditions).map((id) => {
        const on = active.includes(id);
        return (
          <li key={id}>
            <Tooltip content={(t.conditionRules as Record<string, { rule: string }>)[id]?.rule ?? labelOf(t.conditions, id)}>
              <button
                type="button"
                aria-pressed={on}
                {...{ [attr]: id }}
                onClick={() => onToggle(id, !on)}
                className={`pick inline-flex items-center rounded-[var(--radius-pill)] border px-3 py-1 font-[family-name:var(--font-body)] text-[13px] ${
                  on ? 'border-gold bg-gold-soft text-gold' : 'border-hairline bg-plaque text-on-surface-variant'
                }`}
              >
                {labelOf(t.conditions, id)}
              </button>
            </Tooltip>
          </li>
        );
      })}
    </ul>
  );
}

/** El Cansancio (`_exhaustionRow`): una fila con el nombre (abre la regla), el
 *  nivel y el par −/+, que acá es al revés: bajar es lo bueno; debajo, una
 *  barra de seis tramos que se lee de un vistazo, y la penalización. La barra
 *  va arriba de la penalización: que esta aparezca no corre nada. Los números penalizados ya los trae el motor; el «−4 a las
 *  tiradas» es solo el aviso de cuánto. Al nivel 6 la ficha no hace nada (esa
 *  decisión es de la mesa), pero lo dice. */
function ExhaustionRow({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { character, write } = model;
  const [rule, setRule] = useState(false);
  const n = character.combat?.exhaustion ?? 0;
  const set = (value: number) => {
    const r = write!.act({ type: 'setExhaustion', value });
    if (r?.outcome.died) write!.notify(t.exhaustionDeath(MAX_EXHAUSTION), { tone: 'error' });
  };
  return (
    <div className="mt-4 border-t border-hairline pt-3.5" data-field="exhaustion">
      <div className="flex items-center justify-between gap-3">
        <button
          type="button"
          onClick={() => setRule(true)}
          aria-label={t.exhaustionRuleOpen}
          className="inline-flex min-w-0 items-center gap-1.5 font-[family-name:var(--font-body)] text-[14px] font-medium text-on-surface transition-colors duration-[120ms] ease-out hover:text-gold"
        >
          {t.exhaustionTitle}
          <Info size={15} aria-hidden="true" className="text-text-muted" />
        </button>
        <span className="flex shrink-0 items-center gap-2">
          {/* El nivel en cifras; el lector lo tiene en la barra. */}
          <span aria-hidden="true" className="num text-[15px]">
            <span className={n > 0 ? 'text-crimson' : 'text-text-muted'}>{n}</span>
            <span className="text-text-muted"> / {MAX_EXHAUSTION}</span>
          </span>
          <SpendRecoverButtons
            spendLabel={t.exhaustionLower}
            recoverLabel={t.exhaustionRaise}
            onSpend={n > 0 ? () => set(n - 1) : undefined}
            onRecover={n < MAX_EXHAUSTION ? () => set(n + 1) : undefined}
          />
        </span>
      </div>
      <span role="img" aria-label={t.exhaustionLevelOf(n, MAX_EXHAUSTION)} className="mt-2 grid grid-cols-6 gap-1">
        {Array.from({ length: MAX_EXHAUSTION }, (_, i) => (
          <span
            key={i}
            aria-hidden="true"
            className={cx('h-1.5 rounded-full transition-colors duration-[160ms] ease-out', i < n ? 'bg-crimson' : 'bg-hairline')}
          />
        ))}
      </span>
      {n >= 1 && (
        <p key={n} className="step-in mt-2 text-[13px] text-crimson">
          {t.exhaustionPenalty(2 * n, 5 * n)}
        </p>
      )}
      {n >= MAX_EXHAUSTION - 1 && (
        <p className="mt-2.5 flex items-start gap-2 text-[12.5px] text-crimson">
          <TriangleAlert size={18} aria-hidden="true" className="shrink-0" />
          {n >= MAX_EXHAUSTION ? t.exhaustionDead : t.exhaustionWarn}
        </p>
      )}
      {rule && (
        <AppDialog
          open
          onOpenChange={(open) => !open && setRule(false)}
          title={t.exhaustionTitle}
          actions={[{ label: t.close, primary: true }]}
        >
          <p className="whitespace-pre-line text-on-surface-variant">{t.exhaustionRules(MAX_EXHAUSTION)}</p>
        </AppDialog>
      )}
    </div>
  );
}

/** El recurso de reserva (Imposición de Manos, Puntos de Concentración) cuyo
 *  diálogo de puntos está abierto, y si es para gastar o recuperar. */
interface PointsAsk {
  resource: CharacterResource;
  spend: boolean;
  limit: number;
}

function ResourcesCard({ model }: { model: SheetModel }) {
  const t = useTexts();
  const { sheet, write, character } = model;
  const [ask, setAsk] = useState<PointsAsk | null>(null);
  // Una reserva pide cuántos puntos; lo demás
  // gasta de a uno. Pasarse de lo que queda no es un error: el motor lo
  // deja entre cero y el máximo.
  const controls = (r: CharacterResource, left: number) => {
    const used = character.combat?.resourceUsage?.[resourceKey(r)] ?? 0;
    const go = (spend: boolean, limit: number) => () =>
      r.pool
        ? setAsk({ resource: r, spend, limit })
        : write!.act({ type: spend ? 'spendResource' : 'recoverResource', resource: resourceKey(r) });
    return (
      <SpendRecoverButtons
        spendLabel={t.spendResource(r.name)}
        recoverLabel={t.recoverResource(r.name)}
        onSpend={left > 0 ? go(true, left) : undefined}
        onRecover={used > 0 ? go(false, used) : undefined}
      />
    );
  };
  return (
    <Card id="resources" title={t.resourcesAndRests} icon={RefreshCw}>
      {write && <RestButtons write={write} />}
      {sheet.resources.length === 0 ? (
        <p className="text-[13px] text-text-muted">{t.noResources}</p>
      ) : (
        <ul className="divide-y divide-hairline border-t border-hairline">
          {sheet.resources.map((r) => {
            const left = resourceLeft(model, r);
            const label = t.pipsLabel(r.name, left, r.max);
            return (
              <li key={`${r.classId ?? ''}:${r.id}`} className="flex items-center justify-between gap-3 py-2.5" data-resource={r.id}>
                <div className="min-w-0">
                  <p className="break-words">
                    <InfoName title={r.name} description={r.description}>
                      {r.name}
                    </InfoName>
                  </p>
                  {t.recharge[r.recharge] && <p className="text-[11.5px] text-text-muted">{t.recharge[r.recharge]}</p>}
                </div>
                {/* Una reserva grande (Imposición de Manos: 25) en puntos no
                    se lee: va como cifra. */}
                <span className="flex shrink-0 items-center gap-2">
                  {r.pool || r.max > 8 ? (
                    <span className="num text-[15px]" role="img" aria-label={label}>
                      {t.poolValue(left, r.max)}
                    </span>
                  ) : (
                    <Pips max={r.max} left={left} label={label} />
                  )}
                  {write && controls(r, left)}
                </span>
              </li>
            );
          })}
        </ul>
      )}
      {ask && <PointsDialog ask={ask} onClose={() => setAsk(null)} model={model} />}
    </Card>
  );
}

/**
 * Los descansos, con el aviso y su «Deshacer»: un toque de más en
 * plena sesión devuelve PG, espacios y recursos ya gastados, y volver a
 * marcarlos a mano es justo lo que nadie recuerda bien. Deshacer vuelve a
 * guardar la ficha entera de antes, con la mochila de antes del amanecer.
 * Qué recupera cada uno y qué cuenta el aviso lo dice el motor.
 */
function RestButtons({ write }: { write: SheetWriter }) {
  const t = useTexts();
  const short = () => {
    const r = write.act({ type: 'shortRest' });
    if (!r) return;
    const restored = r.outcome.restored ?? [];
    write.notify(restored.length === 0 ? t.shortRestNoRestore : t.shortRestRestored(restored.join(', ')), {
      undo: () => write.restore(r.before),
    });
  };
  const long = () => {
    const r = write.act({ type: 'longRest' });
    if (!r) return;
    const { exhaustion, inspirationGained, itemsRecharged = 0, companionsGone = [] } = r.outcome;
    const parts = [
      t.longRestBase,
      exhaustion != null ? t.longRestExhaustion(exhaustion) : null,
      inspirationGained ? t.longRestInspiration : null,
      itemsRecharged > 0 ? t.longRestItemsRecharged(itemsRecharged) : null,
      companionsGone.length > 0 ? t.longRestCompanionsGone(companionsGone.join(', ')) : null,
    ].filter(Boolean);
    write.notify(t.longRestSummary(parts.join('; ')), { undo: () => write.restore(r.before) });
  };
  return (
    <div className="mb-3 flex flex-wrap gap-2" data-controls="rests">
      <Button tone="secondary" icon={Coffee} onClick={short}>
        {t.restShort}
      </Button>
      <Button tone="primary" icon={Bed} onClick={long}>
        {t.restLong}
      </Button>
    </div>
  );
}

/** Cuántos puntos de una reserva gastar o recuperar. Un número vacío o que no
 *  es positivo no hace nada. */
function PointsDialog({ ask, onClose, model }: { ask: PointsAsk; onClose: () => void; model: SheetModel }) {
  const t = useTexts();
  const [value, setValue] = useState('');
  const confirm = () => {
    const n = Number.parseInt(value, 10);
    if (n > 0) {
      model.write!.act({
        type: ask.spend ? 'spendResource' : 'recoverResource',
        resource: resourceKey(ask.resource),
        amount: n,
      });
    }
    onClose();
  };
  return (
    <AppDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={ask.resource.name}
      actions={[
        { label: t.cancel },
        { label: ask.spend ? t.spendPoints : t.recoverPoints, primary: true, onSelect: confirm },
      ]}
    >
      <form
        onSubmit={(e) => {
          e.preventDefault();
          confirm();
        }}
      >
        <label htmlFor="points-amount" className="text-[13px] text-on-surface-variant">
          {t.pointsPrompt(ask.spend, ask.limit)}
        </label>
        <input
          id="points-amount"
          type="number"
          inputMode="numeric"
          min={1}
          max={ask.limit}
          autoFocus
          value={value}
          onChange={(e) => setValue(e.target.value)}
          className="num mt-2 h-9 w-full rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3 text-[14px] text-on-surface"
        />
      </form>
    </AppDialog>
  );
}

function Line({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex items-baseline justify-between gap-3 py-2">
      <dt className="text-on-surface-variant">{label}</dt>
      <dd className="num tabular-nums">{children}</dd>
    </div>
  );
}
