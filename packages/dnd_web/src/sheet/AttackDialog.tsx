import type { ReactNode } from 'react';
import { Crosshair } from 'lucide-react';
import { catalogLabel, inventoryOf, type Attack, type AttackPart, type CharacterJson } from '../engine';
import { useTexts } from '../i18n/context';
import type { Texts } from '../i18n/texts';
import { ActionIcon } from '../ui/ActionIcon';
import { AppDialog } from '../ui/AppDialog';
import { cx } from '../ui/cx';
import { Eyebrow } from '../ui/data';
import { Line, Rule } from './BreakdownDialog';
import { signed } from './format';
import type { SheetModel } from './model';

/**
 * El detalle de un ataque: qué es el número en oro y de dónde sale cada parte
 * del daño. Las partes, el crítico y el alcance son del motor; acá no se suma
 * nada, y las propiedades y descripciones salen del catálogo. Es de lectura,
 * así que se abre también en la ficha ajena.
 */
export function AttackDialog({ model, attack: a, onClose }: { model: SheetModel; attack: Attack; onClose: () => void }) {
  const t = useTexts();
  const { character, sheet, catalog } = model;
  const weapon = catalog.weapons.find((w) => w.id === a.baseWeaponId);
  const entry = a.sourceEntryId
    ? inventoryOf(character as unknown as CharacterJson, catalog).find((l) => l.entryId === a.sourceEntryId)
    : undefined;
  const item = entry?.magic ? catalog.items.find((i) => i.id === entry.itemId) : undefined;
  const origin = entry
    ? [item?.name, weapon?.name].filter((n): n is string => typeof n === 'string' && n !== a.name).join(' · ')
    : '';
  const action = a.action === 'bonusAction' ? t.combatBonusAction : t.combatAction;
  // «Ataque a distancia» y «Alcance» ya los dice el bloque de Alcance.
  const properties = ((weapon?.properties as string[] | undefined) ?? []).filter((p) => p !== 'ranged' && p !== 'reach');
  const damageType = a.damageType ? catalogLabel('damageType', a.damageType) : '';
  const description = typeof item?.description === 'string' ? item.description : '';

  return (
    <AppDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={a.name}
      icon={Crosshair}
      actions={[{ label: t.close, primary: true }]}
      description={
        // La sangría deja las líneas bajo el texto del título, no bajo el ícono.
        <div className="pl-[30px] text-[12.5px]">
          {origin && <p className="-mt-0.5 mb-2">{origin}</p>}
          <p className="flex items-center gap-1.5">
            <span aria-hidden="true" className="inline-flex">
              <ActionIcon kind={a.action === 'bonusAction' ? 'bonus' : 'action'} label={action} />
            </span>
            {action}
          </p>
        </div>
      }
    >
      <div className={cx('grid gap-2', a.damage ? 'grid-cols-2' : 'grid-cols-1')}>
        <Plaque label={t.attackHit} value={signed(a.attackBonus)} gold caption={`1d20 ${a.attackBonus < 0 ? '−' : '+'} ${Math.abs(a.attackBonus)}`} />
        {a.damage && <Plaque label={t.attackDamage} value={a.damage} caption={damageType} />}
      </div>
      <p className="mt-3.5 text-[14px] leading-[1.55] text-on-surface">{t.attackExplain(a.attackBonus, a.damage)}</p>

      {a.attackParts.length > 0 && (
        <Block title={t.attackWhereBonus(signed(a.attackBonus))}>
          {a.attackParts.map((p, i) => (
            <div key={i}>
              <Line label={partLabel(p, t, character.combat?.exhaustion ?? 0)} value={signed(p.amount)} />
              {p.kind === 'ability' && p.reason === 'finesse' && (
                <Sub>{t.attackFinesse(signed(sheet.abilityModifiers.strength ?? 0), signed(sheet.abilityModifiers.dexterity ?? 0))}</Sub>
              )}
              {p.kind === 'ability' && p.reason === 'ranged' && <Sub>{t.attackRangedUsesDex}</Sub>}
              {p.kind === 'proficiency' && <Sub>{proficiencyReason(p, t)}</Sub>}
            </div>
          ))}
          <Rule />
          <Line strong label={t.attackToHitTotal} value={signed(a.attackBonus)} />
        </Block>
      )}

      {a.damageParts.length > 0 && (
        <Block title={t.attackWhereDamage}>
          {a.damageParts.map((p, i) => (
            <div key={i}>
              <Line
                label={partLabel(p, t, character.combat?.exhaustion ?? 0)}
                value={
                  p.kind === 'dice'
                    ? p.dice
                    : p.kind === 'extra'
                      ? `${p.dice} ${(p.type ?? '').split('|').map((id) => catalogLabel('damageType', id)).join(t.attackOr)}`
                      : signed(p.amount)
                }
              />
              {p.reason === 'offHand' && <Sub>{t.attackOffHandNoMod}</Sub>}
            </div>
          ))}
          <Rule />
          <Line strong label={t.attackDamageTotal} value={a.damageText} />
          {a.critDamageText && (
            <>
              <Line label={t.attackCrit(a.critRange)} value={a.critDamageText} />
              <Sub>{t.attackCritNote}</Sub>
            </>
          )}
        </Block>
      )}

      {(a.reach || a.range) && (
        <Block title={t.attackReach}>
          {a.reach && <Line label={t.attackMelee} value={`${a.reach} ${t.feet}`} />}
          {/* Con alcance cuerpo a cuerpo, el otro es el de lanzarla. */}
          {a.range && (
            <>
              <Line label={a.reach ? t.attackThrownUpTo(a.range[0]) : t.attackUpTo(a.range[0])} value={t.attackNormal} />
              <Line
                label={a.reach ? t.attackThrownFar(a.range[0], a.range[1]) : t.attackFar(a.range[0], a.range[1])}
                value={t.attackDisadvantage}
              />
            </>
          )}
        </Block>
      )}

      {a.mastery && (
        <Block title={t.attackMastery}>
          <Prop name={catalogLabel('mastery', a.mastery)} text={catalogLabel('masteryRule', a.mastery)} />
        </Block>
      )}

      {properties.length > 0 && (
        <Block title={t.attackProperties}>
          {properties.map((p) => (
            <Prop key={p} name={catalogLabel('weaponProperty', p)} text={catalogLabel('weaponPropertyRule', p)} />
          ))}
        </Block>
      )}

      {description && (
        <Block title={String(item?.name ?? '')}>
          <p className="text-[13.5px] leading-[1.55] whitespace-pre-line text-on-surface-variant">{description}</p>
        </Block>
      )}
    </AppDialog>
  );
}

/** El rótulo de un renglón; magia, rasgos y criatura se nombran solos. */
function partLabel(p: AttackPart, t: Texts, exhaustion: number): string {
  switch (p.kind) {
    case 'ability':
      return t.attackAbilityMod(t.abilities[p.source as keyof Texts['abilities']]);
    case 'proficiency':
      return t.attackProficiency;
    case 'exhaustion':
      return t.exhaustionLevelName(exhaustion);
    case 'dice':
      return p.source ? t.attackDieFrom(p.source) : t.attackWeaponDie;
    default:
      return p.source;
  }
}

function proficiencyReason(p: AttackPart, t: Texts): string {
  switch (p.reason) {
    case 'simple':
      return t.attackProfSimple;
    case 'martial':
      return t.attackProfMartial;
    case 'unarmed':
      return t.attackProfUnarmed;
    case 'feature':
      return t.attackProfFrom(p.source);
    default:
      return t.attackProfWeapon;
  }
}

function Plaque({ label, value, caption, gold = false }: { label: string; value: string; caption: string; gold?: boolean }) {
  return (
    <div className="plaque px-3.5 py-3">
      <p className="plaque-label">{label}</p>
      <p className={cx('num mt-1.5 text-[28px] leading-[1.05]', gold ? 'text-gold' : 'text-on-surface')}>{value}</p>
      <p className="mt-1 text-[12.5px] text-on-surface-variant">{caption}</p>
    </div>
  );
}

function Block({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="mt-[18px]">
      <Eyebrow className="mb-1">{title}</Eyebrow>
      {children}
    </section>
  );
}

/** La explicación colgada de la cifra de arriba. */
const Sub = ({ children }: { children: ReactNode }) => <p className="pt-0.5 pb-1 pl-3.5 text-[12.5px] text-text-muted">{children}</p>;

/** «**Nombre.** regla», a todo el ancho: maestría y propiedades. */
function Prop({ name, text }: { name: string; text: string }) {
  return (
    <p className="py-1.5 text-[13.5px] leading-normal text-on-surface-variant">
      <strong className="font-medium text-on-surface">{name}.</strong> {text}
    </p>
  );
}
