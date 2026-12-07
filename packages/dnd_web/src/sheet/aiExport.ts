import { nameOf } from '../api/catalog';
import { downloadText } from '../api/homebrew';
import { catalogLabel, computeSheet, inventoryOf, vocabularyLabel, type CharacterJson, type JsonObject } from '../engine';
import { innateUseLabel, labelOf, type Texts } from '../i18n/texts';
import { withoutForm } from './compute';
import { signed } from './format';
import { classesOf, resourceLeft, type SheetModel } from './model';
import { ABILITIES, SKILL_ABILITY } from './vocabulary';

type SpellJson = JsonObject & {
  id: string;
  name?: string;
  level?: number;
  castingTime?: string;
  range?: string;
  components?: string;
  duration?: string;
  concentration?: boolean;
  ritual?: boolean;
};

/**
 * La ficha en Markdown para pegarle a un asistente de IA (ChatGPT, Gemini, un
 * chat sin el conector MCP), para no explicarle el personaje desde cero.
 *
 * Es la hoja impresa (`PrintSheet`) pasada a texto, con tres diferencias:
 * el estado actual va con su valor (PG, espacios y usos que quedan) porque un
 * asistente no tiene lápiz; los rasgos llevan su descripción, porque uno de
 * homebrew no lo conoce nadie; y las marcas (●, ◉) van en palabras.
 *
 * Lo que sale es lo que la pantalla de quien exporta muestra, ni más ni menos:
 * el jugador baja su ficha con el Diario; el DM, la de un miembro con el
 * trasfondo (la pestaña que ve) y sin el Diario ni las notas de los objetos,
 * que `MemberSheetView` ya sacó del modelo ([withDiary] en `false`). Un PNJ con
 * ficha guarda su trasfondo en el PNJ y no en la ficha: llega por [background].
 */
export interface SheetMarkdownOptions {
  withDiary: boolean;
  /** El trasfondo, si no es el de la ficha. */
  background?: string;
}

export function sheetMarkdown(model: SheetModel, t: Texts, lang: string, { withDiary, background }: SheetMarkdownOptions): string {
  const { character, catalog } = model;
  const raw = character as unknown as CharacterJson;
  const s = computeSheet(withoutForm(raw), catalog);
  const p = t.print;
  const a = t.aiExport;
  const combat = character.combat ?? {};
  const sortByName = (x: string, y: string) => x.localeCompare(y, lang);
  const number = new Intl.NumberFormat(lang, { maximumFractionDigits: 2 });
  const out: string[] = [];
  const line = (...parts: (string | false | null | undefined)[]) => out.push(parts.filter(Boolean).join(''));
  const heading = (title: string) => out.push('', `## ${title}`, '');
  const list = (items: string[]) => items.forEach((i) => out.push(`- ${i}`));

  const classes = classesOf(model)
    .map((c) => (c.subclass ? `${t.classLevel(c.name, c.level)} (${c.subclass})` : t.classLevel(c.name, c.level)))
    .join(' / ');
  line('# ', character.name);
  line('');
  line('> ', a.intro);
  line('');
  line(
    [nameOf(catalog.races, character.raceId) ?? character.raceId, nameOf(catalog.backgrounds, character.backgroundId), t.miniClassLine(classes, s.level), s.size]
      .filter(Boolean)
      .join(' · '),
  );

  // --- Estado: lo que cambia en la mesa, con el valor de hoy.
  heading(p.state);
  const temp = combat.tempHp ?? 0;
  list(
    [
      `${t.hitPoints}: ${combat.currentHp ?? 0} / ${s.maxHp}${temp > 0 ? ` (+${temp} ${p.tempHp})` : ''}`,
      combat.heroicInspiration ? t.heroicInspiration : null,
      (combat.exhaustion ?? 0) > 0 ? t.exhaustion(combat.exhaustion!) : null,
      (combat.conditions ?? []).length > 0
        ? `${t.conditionsHeading}: ${combat.conditions!.map((id) => labelOf(t.conditions, id)).join(', ')}`
        : null,
      combat.concentratingOn ? a.concentrating(nameOf(catalog.spells, combat.concentratingOn) ?? combat.concentratingOn) : null,
    ].filter((x): x is string => x !== null),
  );

  // --- Estadísticas
  heading(a.stats);
  const damage = (ids: string[]) => ids.map((id) => labelOf(t.damageTypes, id)).sort(sortByName).join(', ');
  const hitDice = Object.entries(s.hitDiceBySize)
    .filter(([, n]) => n > 0)
    .sort(([x], [y]) => Number(y) - Number(x))
    .map(([size, n]) => `${n - (combat.hitDiceUsed?.[size] ?? 0)}/${n}d${size}`);
  list(
    [
      `${a.armorClass}: ${s.armorClass}`,
      `${t.initiative}: ${signed(s.initiative)}`,
      `${t.speed}: ${s.speed} ${t.feet}`,
      `${t.proficiency}: ${signed(s.proficiencyBonus)}`,
      `${t.passivePerception}: ${s.passivePerception}`,
      `${p.hitDice}: ${hitDice.join(', ')}`,
      s.darkvision !== null ? `${p.darkvision}: ${s.darkvision} ${t.feet}` : null,
      s.resistances.length > 0 ? t.resistances(damage(s.resistances)) : null,
      s.immunities.length > 0 ? t.immunities(damage(s.immunities)) : null,
      s.conditionImmunities.length > 0
        ? t.conditionImmunities(s.conditionImmunities.map((id) => labelOf(t.conditions, id)).sort(sortByName).join(', '))
        : null,
    ].filter((x): x is string => x !== null),
  );

  heading(p.abilities);
  line(`| | ${p.score} | ${p.modifier} | ${p.saves} |`);
  line('|---|---|---|---|');
  for (const ab of ABILITIES) {
    const proficient = s.savingThrowProficiencies.includes(ab) ? ` (${a.proficient})` : '';
    line(`| ${t.abilities[ab]} | ${s.abilityScores[ab]} | ${signed(s.abilityModifiers[ab] ?? 0)} | ${signed(s.savingThrows[ab] ?? 0)}${proficient} |`);
  }

  heading(t.skillsHeading);
  list(
    Object.entries(s.skillModifiers)
      .sort(([x], [y]) => sortByName(labelOf(t.skills, x), labelOf(t.skills, y)))
      .map(([skill, mod]) => {
        const ability = SKILL_ABILITY[skill];
        const mark = s.expertiseSkills.includes(skill) ? a.expertise : s.skillProficiencies.includes(skill) ? a.proficient : null;
        return `${labelOf(t.skills, skill)}${ability ? ` (${t.abilityAbbr[ability]})` : ''}: ${signed(mod)}${mark ? ` — ${mark}` : ''}`;
      }),
  );

  if (s.attacks.length > 0) {
    heading(t.attacksHeading);
    line(`| | ${p.bonus} | ${p.damage} | ${p.range} |`);
    line('|---|---|---|---|');
    for (const at of s.attacks) {
      const dmg = [`${at.damage} ${labelOf(t.damageTypes, at.damageType)}`, ...(at.extraDamage ?? []).map((x) => `${x.dice} ${labelOf(t.damageTypes, x.type)}`)].join(' + ');
      line(`| ${at.name} | ${signed(at.attackBonus)} | ${dmg} | ${at.range ? `${at.range[0]}/${at.range[1]} ${t.feet}` : ''} |`);
    }
  }

  heading(p.proficiencies);
  line(
    [
      ...s.armorProficiencies.map((id) => catalogLabel('armorTraining', id)),
      ...s.weaponProficiencies.map((id) =>
        catalog.weapons.some((w) => w.id === id) ? nameOf(catalog.weapons, id)! : catalogLabel('weaponProficiency', id),
      ),
      ...s.toolProficiencies.map((id) => catalogLabel('tool', id)),
    ]
      .sort(sortByName)
      .join(', '),
  );
  heading(t.creatureLanguages);
  line(s.languages.map((id) => catalogLabel('language', id)).sort(sortByName).join(', '));

  if (s.resources.length > 0) {
    heading(t.resourcesAndRests);
    list(
      s.resources.map((r) => {
        const extra = [
          r.recharge !== 'none' ? t.recharge[r.recharge] : null,
          r.saveDc !== undefined ? (r.saveAbility ? p.saveDcAbility(r.saveDc, t.abilityAbbr[r.saveAbility]) : t.dcValue(r.saveDc)) : null,
          r.damage ?? null,
        ].filter(Boolean);
        return `${r.name}: ${resourceLeft(model, r)}/${r.max}${extra.length > 0 ? ` (${extra.join(' · ')})` : ''}`;
      }),
    );
  }

  if (s.passives.length > 0) {
    heading(t.featuresAndFeats);
    for (const f of s.passives) {
      out.push(`### ${f.name}`, '');
      if (f.description.trim()) out.push(f.description.trim(), '');
    }
  }

  // --- Conjuros: los mismos conjuntos que la hoja impresa y la pestaña Combate.
  const sc = s.spellcasting;
  if (sc || s.innateSpells.length > 0) {
    heading(p.spells);
    const blocks = s.spellcastingBlocks.length > 1 ? s.spellcastingBlocks : sc ? [{ classId: character.classId, spellcasting: sc }] : [];
    for (const b of blocks) {
      line(
        blocks.length > 1 ? `${nameOf(catalog.classes, b.classId) ?? b.classId}: ` : '',
        p.casterLine(b.spellcasting.saveDc, signed(b.spellcasting.attackBonus), t.abilityAbbr[b.spellcasting.ability]),
      );
    }
    const slots = (title: string, byLevel: Record<string, number>, used: Record<string, number> | undefined) => {
      const rows = Object.entries(byLevel)
        .filter(([, n]) => n > 0)
        .sort(([x], [y]) => Number(x) - Number(y));
      if (rows.length === 0) return;
      out.push('', `### ${title}`, '');
      list(rows.map(([level, n]) => `${t.slotLevel(level)}: ${n - (used?.[level] ?? 0)}/${n}`));
    };
    slots(p.slots, s.normalSpellSlotsByLevel, combat.spellSlotsUsed);
    slots(p.pactSlots, s.pactSlotsByLevel, combat.pactSlotsUsed);

    const spellById = new Map(catalog.spells.map((sp) => [sp.id as string, sp as SpellJson]));
    const spellsOf = (ids: Iterable<string>) =>
      [...new Set(ids)]
        .map((id) => spellById.get(id))
        .filter((sp): sp is SpellJson => sp !== undefined)
        .sort((x, y) => (x.level ?? 0) - (y.level ?? 0) || (x.name ?? '').localeCompare(y.name ?? '', lang));
    const always = spellsOf(s.alwaysPreparedSpellIds);
    const alwaysIds = new Set(always.map((sp) => sp.id));
    const spellList = (title: string, spells: SpellJson[]) => {
      if (spells.length === 0) return;
      out.push('', `### ${title}`, '');
      list(
        spells.map((sp) =>
          [
            `${sp.name}${sp.concentration ? ' (C)' : ''}${sp.ritual ? ' (R)' : ''}`,
            (sp.level ?? 0) === 0 ? t.cantrip : t.spellLevelShort(sp.level ?? 0),
            sp.castingTime ? vocabularyLabel('castingTime', sp.castingTime) : null,
            sp.range ? vocabularyLabel('range', sp.range) : null,
            sp.components,
            sp.duration ? vocabularyLabel('duration', sp.duration) : null,
          ]
            .filter(Boolean)
            .join(' · '),
        ),
      );
    };
    spellList(p.cantrips, spellsOf([...(character.cantripIds ?? []), ...Object.values(character.classCantripIds ?? {}).flat()]));
    spellList(p.alwaysPrepared, always);
    spellList(
      sc?.preparation === 'prepared' ? p.prepared : p.known,
      spellsOf([...(character.spellIds ?? []), ...Object.values(character.classSpellIds ?? {}).flat()]).filter((sp) => !alwaysIds.has(sp.id)),
    );
    if (s.innateSpells.length > 0) {
      out.push('', `### ${p.fromFeatures}`, '');
      list(s.innateSpells.map((i) => `${i.name} · ${innateUseLabel(t, i)} · ${t.dcValue(i.saveDc)} · ${t.attackValue(signed(i.attackBonus))}`));
    }
  }

  // --- Inventario: lo guardado en un contenedor dice en cuál.
  const inventory = inventoryOf(raw, catalog);
  const coins = (['pp', 'gp', 'ep', 'sp', 'cp'] as const).filter((c) => (character.coins?.[c] ?? 0) > 0);
  if (inventory.length > 0 || coins.length > 0) heading(p.inventory);
  const nameById = new Map(inventory.map((l) => [l.entryId, l.name]));
  list(
    inventory.map((l) => {
      const marks = [
        l.equipped ? p.equipped : null,
        l.attuned ? t.attunedNote : null,
        l.maxCharges !== null ? a.charges(l.charges ?? 0, l.maxCharges) : null,
        l.containerEntryId && nameById.has(l.containerEntryId) ? a.inside(nameById.get(l.containerEntryId)!) : null,
      ].filter(Boolean);
      const weight = l.weight === 0 ? '' : ` — ${number.format(l.weight * l.quantity)} ${t.pounds}`;
      return `${l.quantity}× ${l.name}${marks.length > 0 ? ` (${marks.join(', ')})` : ''}${weight}${l.note.trim() ? `. ${l.note.trim()}` : ''}`;
    }),
  );
  if (coins.length > 0) {
    out.push('');
    line(coins.map((c) => `${character.coins![c]} ${t.coins[c].abbr}`).join(', '));
  }

  heading(t.diaryBackground);
  line((background ?? character.background)?.trim() || t.diaryUnknownOrigin);

  const entries = withDiary ? (character.diary ?? []) : [];
  if (entries.length > 0) {
    heading(t.navDiary);
    for (const e of entries) {
      out.push(`### ${e.title || t.diaryUntitled}`, '');
      if (e.body?.trim()) out.push(e.body.trim(), '');
      if (e.url) out.push(e.linkLabel ? `[${e.linkLabel}](${e.url})` : e.url, '');
    }
  }

  return `${out.join('\n').replace(/\n{3,}/g, '\n\n').trim()}\n`;
}

/** Baja la ficha como `<nombre>-ia.md`. */
export function downloadSheetMarkdown(model: SheetModel, t: Texts, lang: string, options: SheetMarkdownOptions): void {
  const slug =
    model.character.name
      .toLowerCase()
      .normalize('NFD')
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '') || t.diaryFileFallback;
  downloadText(`${slug}-${t.aiExport.fileSuffix}.md`, sheetMarkdown(model, t, lang, options), 'text/markdown');
}

