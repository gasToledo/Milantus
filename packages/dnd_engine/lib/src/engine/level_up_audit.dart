import '../data/content_repository.dart';
import '../domain/ability.dart';
import '../domain/character.dart';
import '../domain/computed_sheet.dart';
import '../domain/content_language.dart';
import '../domain/effects.dart';
import '../domain/language.dart';
import '../domain/proficiency_labels.dart';
import '../domain/skill.dart';
import '../domain/spell_slots.dart';
import 'character_compiler.dart';
import 'dice.dart';
import 'level_up.dart';
import 'sheet_diff.dart';

/// Lo que se guarda de una ficha para poder comparar una subida de nivel más
/// adelante: la ficha entera menos lo que no influye en ningún número y es del
/// jugador (diario, trasfondo, personalidad, retratos, monedas, aspecto) y
/// menos el estado del combate, que no es parte de la subida.
///
/// El inventario **sí** queda, sin sus notas: un objeto mágico cambia
/// características, PG y CA, y sin él los números no serían los que el jugador
/// vio.
Map<String, dynamic> levelUpSnapshot(Character c) => {
      for (final e in c.toJson().entries)
        if (!const {
          'diary',
          'background',
          'personalityTrait',
          'portraitPaths',
          'portraitPrompts',
          'portraitFrames',
          'coins',
          'sheetStyle',
          'combat',
        }.contains(e.key))
          e.key: e.value,
      'inventory': [for (final e in c.inventory) e.toJson()..remove('note')],
    };

/// Qué cambió entre dos fichas del mismo personaje, para el DM: las elecciones
/// (`chosen`), los rasgos ganados (`features`) y los números que se movieron
/// (`numbers`). Solo lleva lo que cambió.
///
/// Los nombres salen del catálogo en el idioma activo. Los rótulos fijos
/// viajan como clave (`key`) y los escribe el cliente; una fila con nombre
/// propio (un cupo, una característica) trae `name`.
Map<String, dynamic> levelUpAudit(
  Character before,
  Character after,
  ContentRepository repo,
) {
  final compiler = CharacterCompiler(repo);
  final was = compiler.compile(before);
  final now = compiler.compile(after);
  final several = after.totalLevel - before.totalLevel > 1;
  final severalClasses = after.hasMultipleClasses;

  Map<String, dynamic> spellLine(String kind, String id) {
    final spell = repo.spell(id);
    return {
      'kind': kind,
      'text': spell?.name ?? id,
      if (spell != null && spell.level > 0) 'spellLevel': spell.level,
    };
  }

  String featName(String id) => repo.feat(id)?.name ?? id;
  // Un nombre de clase solo aclara algo cuando hay más de una.
  String? classNote(String id) =>
      severalClasses ? repo.characterClass(id)?.name ?? id : null;

  final chosen = <Map<String, dynamic>>[];
  void row(String key, List<Map<String, dynamic>> lines, {String? name}) {
    if (lines.isEmpty) return;
    chosen.add({
      'key': key,
      if (name != null) 'name': name,
      'lines': lines,
    });
  }

  row('hp', [
    for (var i = before.hpPerLevel.length; i < after.hpPerLevel.length; i++)
      if (i < after.classHistory.length)
        if (repo.characterClass(after.classHistory[i])?.hitDie case final die?)
          {
            'kind': 'roll',
            'roll': after.hpPerLevel[i],
            'die': die,
            'average': averageHitDie(die),
            if (several) 'level': i + 1,
          },
  ]);

  row('subclass', [
    for (final e in after.subclassIds.entries)
      if (before.subclassIds[e.key] != e.value)
        {'kind': 'value', 'text': repo.subclass(e.value)?.name ?? e.value},
  ]);

  // Los grupos que abre una dote van dentro de la dote, no en fila propia.
  final featGroups = <String>{};
  final oldGroups = {for (final s in _proficiencySlots(was)) s.groupId};
  void feat(String id, {Map<Ability, int> increases = const {}, int? level}) {
    final f = repo.feat(id);
    final abilities = <Ability, int>{...increases};
    final extra = <Map<String, dynamic>>[];
    final spells = <String>{};
    for (final e in f?.effects ?? const <Effect>[]) {
      switch (e) {
        case AbilityScoreBonusEffect():
          abilities[e.ability] = (abilities[e.ability] ?? 0) + e.amount;
        case GrantSpellEffect():
          spells.add(e.spellId);
        case AlwaysPreparedSpellEffect():
          spells.add(e.spellId);
        case SavingThrowProficiencyEffect():
          extra.add({
            'kind': 'add',
            'text': localized(
              'Salvación de ${e.ability.label}',
              '${e.ability.label} saving throw',
            ),
          });
        case SpellChoiceEffect():
          featGroups.add(e.groupId);
          spells.addAll(_chosenSpells(now, e.groupId));
        case ProficiencyChoiceEffect():
          // El compilador arma este nombre para el cupo que no declara uno, y
          // una dote repetible (Habilidoso) le suma cuál de las veces es: la
          // de esta subida es la que antes no estaba.
          final kind = e.expertise && !e.allowNewProficiency
              ? 'expertise'
              : 'proficiency';
          final own = RegExp('^feat:${RegExp.escape(id)}(:[0-9]+)?:$kind\$');
          final slot = _proficiencySlots(now)
              .where((s) =>
                  !oldGroups.contains(s.groupId) &&
                  !featGroups.contains(s.groupId) &&
                  (e.groupId == null
                      ? own.hasMatch(s.groupId)
                      : s.groupId == e.groupId))
              .firstOrNull;
          if (slot != null) {
            featGroups.add(slot.groupId);
            extra.addAll([
              for (final p in slot.chosen)
                {'kind': 'add', 'text': _proficiencyLabel(p)},
            ]);
          }
        default:
          break;
      }
    }
    // Un aumento que se perdió contra el tope de 20 no se anuncia.
    final raised = {
      for (final e in abilities.entries)
        if ((now.abilityScores[e.key] ?? 0) > (was.abilityScores[e.key] ?? 0))
          e.key: e.value,
    };
    final name = featName(id);
    row('feat', [
      {
        'kind': 'value',
        // «Influencia Feérica (Sabiduría)» diría la característica dos veces
        // si debajo ya está «+1 a Sabiduría».
        'text': f?.exclusiveGroup != null && raised.isNotEmpty
            ? name.replaceFirst(RegExp(r' \([^)]*\)$'), '')
            : name,
        if (several && level != null) 'level': level,
      },
      for (final e in raised.entries) _increase(e.key, e.value),
      ...extra,
      for (final s in spells) spellLine('add', s),
    ]);
  }

  // La clase inicial de una ficha vieja va sin nombrar en la mejora.
  String asiKey(AsiChoice a) => '${a.classId ?? after.classId}:${a.level}';
  final oldAsi = {for (final a in before.asiChoices) asiKey(a)};
  final asiFeats = <String>[];
  for (final a in after.asiChoices) {
    if (oldAsi.contains(asiKey(a))) continue;
    final id = a.featId;
    if (id != null) {
      asiFeats.add(id);
      feat(id, increases: a.abilityIncreases, level: a.level);
    } else {
      row('asi', [
        for (final e in a.abilityIncreases.entries)
          {..._increase(e.key, e.value), if (several) 'level': a.level},
      ]);
    }
  }
  // Una dote puede estar anotada en la mejora y también en la lista suelta.
  for (final id in _minus(after.featIds, before.featIds)) {
    if (!asiFeats.remove(id)) feat(id);
  }

  List<Map<String, dynamic>> changes(
    List<String> from,
    List<String> to,
    Map<String, dynamic> Function(String kind, String id) line,
  ) =>
      [
        for (final id in _minus(to, from)) line('add', id),
        for (final id in _minus(from, to)) line('remove', id),
      ];
  Map<String, dynamic> Function(String, String) named(
    String Function(String id) name,
  ) =>
      (kind, id) => {'kind': kind, 'text': name(id)};

  for (final slot in now.featureChoiceSlots) {
    final options = {
      for (final f in repo.featureChoiceOptions(slot)) f.id: f.name,
    };
    row(
      'choice',
      changes(
        LevelUp.chosenFeatures(before, slot.groupId),
        LevelUp.chosenFeatures(after, slot.groupId),
        named((id) => options[id] ?? featName(id)),
      ),
      name: slot.name,
    );
  }
  for (final slot in now.spellChoiceSlots) {
    if (featGroups.contains(slot.groupId)) continue;
    row(
      'choice',
      changes(_chosenSpells(was, slot.groupId), slot.chosen, spellLine),
      name: slot.name,
    );
  }
  for (final id in after.classHistory.toSet()) {
    row(
      'cantrips',
      changes(before.cantripIdsFor(id), after.cantripIdsFor(id), spellLine),
      name: classNote(id),
    );
    row(
      _castingOf(now, id)?.preparation == SpellPreparation.known
          ? 'known'
          : 'prepared',
      changes(before.spellIdsFor(id), after.spellIdsFor(id), spellLine),
      name: classNote(id),
    );
  }
  for (final slot in _proficiencySlots(now)) {
    if (featGroups.contains(slot.groupId)) continue;
    row(
      'choice',
      changes(
        [
          for (final s in _proficiencySlots(was))
            if (s.groupId == slot.groupId) ...s.chosen,
        ],
        slot.chosen,
        named(_proficiencyLabel),
      ),
      name: slot.name,
    );
  }
  for (final slot in now.languageChoiceSlots) {
    row(
      'choice',
      changes(
        [
          for (final s in was.languageChoiceSlots)
            if (s.groupId == slot.groupId) ...s.chosen,
        ],
        slot.chosen,
        named(Language.labelFor),
      ),
      name: slot.name,
    );
  }
  row(
    'mastery',
    changes(before.weaponMasteryChoices, after.weaponMasteryChoices,
        named((id) => repo.weapon(id)?.name ?? id)),
  );
  row(
    'forms',
    changes(before.wildShapeForms, after.wildShapeForms,
        named((id) => repo.creature(id)?.name ?? id)),
  );
  row(
    'plans',
    changes(before.magicItemChoices, after.magicItemChoices,
        named((id) => repo.item(id)?.name ?? id)),
  );

  // Los rasgos de cada nivel ganado, con la subclase que tiene al final: es la
  // que los concede aunque la haya elegido en esta misma subida.
  final features = <String>{};
  for (var i = before.totalLevel; i < after.totalLevel; i++) {
    final id = after.classHistory[i];
    final level = after.classHistory.take(i + 1).where((c) => c == id).length;
    final sub = repo.subclass(after.subclassForClass(id) ?? '');
    features.addAll([
      ...?repo.characterClass(id)?.featuresAt(level).map((f) => f.name),
      if (sub?.classId == id) ...sub!.featuresAt(level).map((f) => f.name),
    ]);
  }

  final numbers = <Map<String, dynamic>>[];
  void number(String key, Object from, Object to, {String? name, int? level}) {
    if ('$from' == '$to') return;
    numbers.add({
      'key': key,
      if (name != null) 'name': name,
      if (level != null) 'level': level,
      'from': '$from',
      'to': '$to',
    });
  }

  final diff = diffSheets(was, now);
  number('maxHp', was.maxHp, now.maxHp);
  for (final die in {...was.hitDiceBySize.keys, ...now.hitDiceBySize.keys}) {
    number('hitDice', '${was.hitDiceBySize[die] ?? 0}d$die',
        '${now.hitDiceBySize[die] ?? 0}d$die');
  }
  for (final a in diff.abilityChanges.keys) {
    number('ability', was.abilityScores[a] ?? 0, now.abilityScores[a] ?? 0,
        name: a.label);
  }
  number('proficiency', _signed(was.proficiencyBonus),
      _signed(now.proficiencyBonus));
  for (final b in now.spellcastingBlocks) {
    final old = _castingOf(was, b.classId);
    final name = classNote(b.classId);
    // Sin magia antes no hay «de»: la CD nueva no reemplaza a ninguna.
    number('spellDc', old?.saveDc ?? '—', b.spellcasting.saveDc, name: name);
    number('spellAttack', old == null ? '—' : _signed(old.attackBonus),
        _signed(b.spellcasting.attackBonus),
        name: name);
  }
  for (var level = 1; level <= 9; level++) {
    number('slots', was.normalSpellSlotsByLevel[level] ?? 0,
        now.normalSpellSlotsByLevel[level] ?? 0,
        level: level);
  }
  for (var level = 1; level <= 9; level++) {
    number('pactSlots', was.pactSlotsByLevel[level] ?? 0,
        now.pactSlotsByLevel[level] ?? 0,
        level: level);
  }
  for (final b in now.spellcastingBlocks) {
    number('preparedCount', _castingOf(was, b.classId)?.preparedCount ?? 0,
        b.spellcasting.preparedCount,
        name: classNote(b.classId));
  }
  number('armorClass', was.armorClass, now.armorClass);
  number('speed', was.speed, now.speed);
  number('attacks', was.attacksPerAction, now.attacksPerAction);
  number('masterySlots', was.weaponMasterySlots, now.weaponMasterySlots);
  number('formCount', was.wildShape?.count ?? 0, now.wildShape?.count ?? 0);
  // Un recurso nuevo ya se anuncia con su rasgo: acá van los que crecieron.
  final oldResources = {for (final r in was.resources) r.id: r.max};
  for (final r in now.resources) {
    if (oldResources[r.id] case final max?) {
      number('resource', max, r.max, name: r.name);
    }
  }

  return {
    'fromLevel': before.totalLevel,
    'toLevel': after.totalLevel,
    'chosen': chosen,
    'features': features.toList(),
    'numbers': numbers,
  };
}

/// Lo que está en [a] y no en [b], contando repeticiones: una opción que se
/// puede tomar dos veces cuenta como nueva la segunda.
List<String> _minus(List<String> a, List<String> b) {
  final left = [...b];
  return [
    for (final id in a)
      if (!left.remove(id)) id,
  ];
}

List<String> _chosenSpells(ComputedSheet sheet, String groupId) => [
      for (final s in sheet.spellChoiceSlots)
        if (s.groupId == groupId) ...s.chosen,
    ];

List<ProficiencyChoiceSlot> _proficiencySlots(ComputedSheet sheet) =>
    [...sheet.proficiencyChoiceSlots, ...sheet.expertiseChoiceSlots];

Spellcasting? _castingOf(ComputedSheet sheet, String classId) =>
    sheet.spellcastingBlocks
        .where((b) => b.classId == classId)
        .firstOrNull
        ?.spellcasting;

Map<String, dynamic> _increase(Ability a, int amount) => {
      'kind': 'increase',
      'text': a.label,
      'amount': amount,
    };

String _signed(int n) => n < 0 ? '−${-n}' : '+$n';

String _proficiencyLabel(String id) =>
    Skill.fromId(id) != null ? Skill.labelFor(id) : toolProficiencyLabel(id);
