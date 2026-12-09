import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

/// Verifica que el wizard (capa de estado `CreationDraft`) reproduce el caso
/// Sagan y produce una ficha compilada con los valores esperados.
void main() {
  late ContentRepository repo;

  setUpAll(() async {
    repo = await ContentRepository.loadFromDirectory(
      'lib/assets/srd_2024',
    );
  });

  /// Regresión: el Bardo es la única clase con `skillChoiceFrom` vacío (2024:
  /// elige libremente entre las 18). Antes eso se leía como "ninguna opción" y
  /// el picker salía vacío. La regla vive ahora en un solo lugar.
  group('skillOptions', () {
    test('lista vacía significa las 18 habilidades, no ninguna', () {
      expect(skillOptions(const []), hasLength(18));
      expect(skillOptions(const []), same(allSkills2024));
    });

    test('el Bardo puede elegir entre las 18', () {
      final bard = repo.characterClass('bard')!;
      expect(bard.skillChoiceFrom, isEmpty, reason: 'premisa del caso');
      expect(skillOptions(bard.skillChoiceFrom), hasLength(18));
    });

    test('una lista acotada se respeta tal cual', () {
      final fighter = repo.characterClass('fighter')!;
      expect(fighter.skillChoiceFrom, isNotEmpty);
      expect(skillOptions(fighter.skillChoiceFrom), fighter.skillChoiceFrom);
    });
  });

  test('un draft con las elecciones de Sagan compila correctamente', () {
    final d = CreationDraft(repo)
      ..classId = 'fighter'
      ..featureChoices['fighting-style'] = ['fs-defense']
      ..weaponMasteries.addAll(['longsword', 'greatsword', 'dagger'])
      ..raceId = 'human'
      ..raceFeatId = 'skilled'
      ..backgroundId = 'soldier'
      ..spreadMode = AbilitySpreadMode.twoOne
      ..spreadPlusTwo = Ability.strength
      ..spreadPlusOne = Ability.constitution
      ..equippedArmorId = 'leather'
      ..weaponIds.add('longsword')
      ..name = 'Sagan "The Red"';

    d.classSkills.addAll(['perception', 'survival']);
    d.raceSkills.add('insight');

    // Asignación de array estándar.
    d.applyScoreMethod(ScoreMethod.standardArray);
    d.assignedScores.addAll({
      Ability.strength: 15,
      Ability.dexterity: 13,
      Ability.constitution: 14,
      Ability.intelligence: 10,
      Ability.wisdom: 12,
      Ability.charisma: 8,
    });

    final character = d.build();
    final sheet = CharacterCompiler(repo).compile(character);

    expect(sheet.abilityScores[Ability.strength], 17);
    expect(sheet.abilityScores[Ability.constitution], 15);
    expect(sheet.maxHp, 12);
    expect(sheet.armorClass, 13); // cuero 11 + DEX 1 + Defensa 1
    expect(sheet.weaponMasterySlots, 3);
    expect(sheet.passivePerception, 13);
    final espada = sheet.attacks.firstWhere(
      (a) => a.baseWeaponId != unarmedStrikeId,
    );
    expect(espada.attackBonus, 5);
    expect(espada.mastery, 'sap');
    expect(character.name, 'Sagan "The Red"');
  });

  // `/v2` pasa el borrador por JSON tras cada acción: una opción que trae el
  // propio rasgo no está en el catálogo de dotes y tiene que sobrevivir igual,
  // o el Clérigo y el Druida no se pueden crear.
  group('opciones que trae el propio rasgo', () {
    for (final (classId, group) in [
      ('cleric', 'divine-order'),
      ('druid', 'primal-order'),
    ]) {
      test('$group se conserva en la ida y vuelta y llega a la ficha', () {
        final d = CreationDraft(repo)..classId = classId;
        final slot = d.featureChoiceSlots.singleWhere(
          (s) => s.groupId == group,
        );
        final option = slot.options.first;
        d.apply({
          'type': 'toggle',
          'pick': 'feature',
          'id': option.id,
          'group': group,
        });

        final back = CreationDraft.fromJson(repo, d.toJson());
        expect(back.featureChoices[group], [option.id]);
        expect(back.build().featureChoices[group], [option.id]);
      });
    }

    test('lo elegido que no existe se suelta al leer el borrador', () {
      final d = CreationDraft(repo)..classId = 'cleric';
      final valid = d.featureChoiceSlots
          .singleWhere((s) => s.groupId == 'divine-order')
          .options
          .first
          .id;
      final back = CreationDraft.fromJson(repo, {
        ...d.toJson(),
        'featureChoices': {
          'divine-order': [valid, 'no-existe'],
          'grupo-viejo': ['no-existe'],
        },
      });
      expect(back.featureChoices, {
        'divine-order': [valid],
      });
    });
  });

  // Rehacer cambia las reglas pero no el personaje: del id cuelgan las
  // campañas y los retratos, y lo escrito por el jugador no vuelve a pedirse.
  test('rehacer conserva la identidad y arranca de nivel 1', () {
    final old = Character(
      id: 'sagan',
      name: 'Sagan',
      raceId: 'human',
      classId: 'fighter',
      backgroundId: 'soldier',
      level: 5,
      assignedScores: {for (final a in Ability.values) a: 10},
      portraitPaths: ['retrato-1'],
      portraitPrompts: {'retrato-1': 'acuarela'},
      background: 'Nació en la frontera.',
      diary: [const DiaryEntry(entryId: 'e1', title: 'Manía')],
      coins: {'gp': 900},
    );
    final d = CreationDraft(repo)
      ..classId = 'wizard'
      ..raceId = 'elf'
      ..backgroundId = 'sage'
      ..name = old.name;

    final rebuilt = d.build(replacing: old);

    expect(rebuilt.id, old.id);
    expect(rebuilt.portraitPaths, old.portraitPaths);
    expect(rebuilt.portraitPrompts, old.portraitPrompts);
    expect(rebuilt.background, old.background);
    expect(rebuilt.diary.single.entryId, 'e1');
    expect(rebuilt.classId, 'wizard');
    expect(rebuilt.totalLevel, 1);
    expect(rebuilt.coins, isNot(old.coins));
  });

  group('Pericia en creación', () {
    /// Un Pícaro listo salvo la Pericia, que la clase concede a nivel 1.
    CreationDraft rogue() {
      final d = CreationDraft(repo)
        ..classId = 'rogue'
        ..raceId = 'human'
        ..raceFeatId = 'skilled'
        ..backgroundId = 'criminal'
        ..name = 'Ladrón';
      d.classSkills.addAll(['stealth', 'perception', 'acrobatics', 'insight']);
      d.applyScoreMethod(ScoreMethod.standardArray);
      d.assignedScores.addAll({
        Ability.strength: 8,
        Ability.dexterity: 15,
        Ability.constitution: 14,
        Ability.intelligence: 13,
        Ability.wisdom: 12,
        Ability.charisma: 10,
      });
      return d;
    }

    test('el Pícaro de nivel 1 tiene un cupo de Pericia por dos', () {
      final d = rogue();
      final slot = d.expertiseChoiceSlots.single;
      expect(slot.groupId, 'class:rogue:expertise-1');
      expect(slot.count, 2);
      // Solo sus competencias, no las 18 habilidades.
      expect(slot.skills, contains('stealth'));
      expect(slot.skills, isNot(contains('athletics')));
    });

    test('la Pericia pendiente bloquea el paso de aptitudes', () {
      final d = rogue();
      expect(
        faltan(d, [CreationSection.proficiencies]),
        contains(p(CreationPendingKind.expertise, need: 2)),
      );

      d.proficiencyChoices['class:rogue:expertise-1'] = [
        'stealth',
        'perception',
      ];
      expect(
        faltan(d, [CreationSection.proficiencies])
            .where((b) => b.contains('Pericia')),
        isEmpty,
      );
    });

    test('el podado no borra la Pericia elegida', () {
      // `pruneProficiencyChoices` recorre las dos listas de cupos: si mirara
      // solo las competencias, su removeWhere se llevaría estas elecciones.
      final d = rogue();
      d.proficiencyChoices['class:rogue:expertise-1'] = [
        'stealth',
        'perception',
      ];
      d.pruneProficiencyChoices();
      expect(d.proficiencyChoices['class:rogue:expertise-1'], [
        'stealth',
        'perception',
      ]);

      final sheet = CharacterCompiler(repo).compile(d.build());
      expect(sheet.expertiseSkills, {'stealth', 'perception'});
      expect(
        sheet.skillModifier('stealth'),
        sheet.abilityModifiers[Ability.dexterity]! + sheet.proficiencyBonus * 2,
      );
    });
  });

  group('Idiomas', () {
    CreationDraft picaro() {
      final d = CreationDraft(repo)
        ..classId = 'rogue'
        ..raceId = 'human'
        ..backgroundId = 'soldier';
      d.applyScoreMethod(ScoreMethod.standardArray);
      d.assignedScores.addAll({for (final a in Ability.values) a: 12});
      return d;
    }

    test('los dos del origen bloquean el paso de aptitudes', () {
      final d = picaro();
      expect(d.pendingLanguages, 2);
      expect(
        faltan(d, [CreationSection.proficiencies]),
        contains(p(CreationPendingKind.languages, need: 2)),
      );

      d.languages.addAll(['goblin', 'orc']);
      expect(d.pendingLanguages, 0);
      expect(
        faltan(d, [CreationSection.proficiencies])
            .where((b) => b == p(CreationPendingKind.languages, need: 2)),
        isEmpty,
      );
    });

    test('el Pícaro suma el cupo de la Jerga de Ladrones', () {
      final d = picaro()..languages.addAll(['goblin', 'orc']);
      final slot = d.languageChoiceSlots.single;
      expect(slot.groupId, 'class:rogue:cant-language');
      expect(d.pendingLanguageChoices, 1);
      expect(
        faltan(d, [CreationSection.proficiencies]),
        contains(p(CreationPendingKind.languageChoices, need: 1)),
      );
      // No ofrece lo que ya sabe por el origen ni la propia Jerga.
      expect(slot.options, isNot(contains('goblin')));
      expect(slot.options, isNot(contains('thieves-cant')));
    });

    test('la vista previa no queda una elección atrasada', () {
      // La firma de caché de `previewSheet` tiene que incluir los idiomas.
      final d = picaro();
      expect(d.previewSheet.languages, isNot(contains('orc')));
      d.languages.addAll(['goblin', 'orc']);
      expect(d.previewSheet.languages, contains('orc'));
    });

    test('lo elegido llega al personaje construido', () {
      final d = picaro()
        ..languages.addAll(['goblin', 'orc'])
        ..languageChoices['class:rogue:cant-language'] = ['infernal'];
      final c = d.build();
      expect(c.languages, ['goblin', 'orc']);
      expect(c.languageChoices, {
        'class:rogue:cant-language': ['infernal'],
      });

      final sheet = CharacterCompiler(repo).compile(c);
      expect(
        sheet.languages,
        containsAll(['common', 'goblin', 'orc', 'thieves-cant', 'infernal']),
      );
    });

    test('el podado suelta el cupo de una clase que ya no es', () {
      final d = picaro()
        ..languages.addAll(['goblin', 'orc'])
        ..languageChoices['class:rogue:cant-language'] = ['infernal'];
      d.classId = 'fighter';
      d.pruneLanguages();
      expect(d.languageChoices, isEmpty);
    });

    test('el round-trip conserva ambas listas', () {
      final d = picaro()
        ..languages.addAll(['goblin', 'orc'])
        ..languageChoices['class:rogue:cant-language'] = ['infernal'];
      final back = CreationDraft.fromJson(d.repo, d.toJson());
      expect(back.languages, ['goblin', 'orc']);
      expect(back.languageChoices, {
        'class:rogue:cant-language': ['infernal'],
      });
    });
  });

  group('Conjuros a elección', () {
    // Ninguna clase oficial declara un cupo a nivel 1, así que el mecanismo se
    // prueba con homebrew: el motor ya lo cubre y acá interesa la plomería del
    // borrador.
    CreationDraft casterConCupo() {
      final homebrew = ContentRepository.fromJsonPacks(
        races: [
          {'id': 'hr', 'name': 'Raza', 'source': 'homebrew'},
        ],
        classes: [
          {
            'id': 'hc',
            'name': 'Clase',
            'source': 'homebrew',
            'hitDie': 8,
            'features': [
              {
                'level': 1,
                'name': 'Magia',
                'effects': [
                  {
                    'type': 'spellcasting',
                    'ability': 'intelligence',
                    'progression': 'full',
                    'preparation': 'prepared',
                    'spellList': 'hc',
                    'cantripsKnown': 0,
                  },
                  {
                    'type': 'spellChoice',
                    'groupId': 'g',
                    'name': 'Conjuros del pacto',
                    'count': 1,
                    'minLevel': 1,
                  },
                ],
              },
            ],
          },
        ],
        backgrounds: [
          {'id': 'hb', 'name': 'Trasfondo', 'source': 'homebrew'},
        ],
        spells: [
          for (final id in ['uno', 'dos'])
            {
              'id': id,
              'name': id.toUpperCase(),
              'source': 'homebrew',
              'level': 1,
              'school': 'Evocación',
              'castingTime': 'Acción',
              'range': 'Toque',
              'components': 'V',
              'duration': 'Instantánea',
              'description': '',
              'classes': ['hc'],
            },
        ],
      );
      final d = CreationDraft(homebrew)
        ..classId = 'hc'
        ..raceId = 'hr'
        ..backgroundId = 'hb';
      d.applyScoreMethod(ScoreMethod.standardArray);
      d.assignedScores.addAll({for (final a in Ability.values) a: 14});
      return d;
    }

    // Un trasfondo homebrew no trae equipo y el paso exigía elegirlo igual,
    // con un desplegable vacío: la creación no se podía terminar.
    test('sin equipo inicial no se exige elegirlo', () {
      final pendientes = faltan(
          casterConCupo(), [CreationSection.equipment, CreationSection.spells]);
      expect(pendientes,
          isNot(contains(p(CreationPendingKind.backgroundEquipment))));
      expect(
          pendientes, isNot(contains(p(CreationPendingKind.classEquipment))));

      // Con opciones, se sigue exigiendo.
      final oficial = CreationDraft(repo)
        ..classId = 'wizard'
        ..raceId = 'human'
        ..backgroundId = 'soldier';
      expect(
        faltan(oficial, [CreationSection.equipment, CreationSection.spells]),
        containsAll([
          p(CreationPendingKind.classEquipment),
          p(CreationPendingKind.backgroundEquipment),
        ]),
      );
    });

    test('el cupo pendiente bloquea el paso de equipo', () {
      final d = casterConCupo();
      expect(
        faltan(d, [CreationSection.equipment, CreationSection.spells]),
        contains(p(CreationPendingKind.spellChoices, need: 1)),
      );

      d.spellChoices['g'] = ['uno'];
      expect(
        faltan(d, [CreationSection.equipment, CreationSection.spells])
            .where((b) => b.contains('elección')),
        isEmpty,
      );
    });

    test('la vista previa no queda una elección atrasada', () {
      // Regresión de la firma de caché de `previewSheet`: sin `spellChoices`
      // ahí, la ficha compilada seguía sin el conjuro recién elegido y el
      // selector de preparados lo ofrecía como si no lo tuviera.
      final d = casterConCupo();
      expect(d.previewSheet.alwaysPreparedSpellIds, isNot(contains('uno')));

      d.spellChoices['g'] = ['uno'];
      expect(d.previewSheet.alwaysPreparedSpellIds, contains('uno'));
      expect(d.grantedSpellIds, contains('uno'));
    });

    test('lo elegido llega al personaje construido', () {
      final d = casterConCupo();
      d.spellChoices['g'] = ['dos'];
      expect(d.build().spellChoices, {
        'g': ['dos'],
      });
    });

    test('el podado suelta lo que dejó de calificar', () {
      final d = casterConCupo();
      d.spellChoices['g'] = ['inventado'];
      d.pruneSpellChoices();
      expect(d.spellChoices['g'], isNull);
      expect(d.pendingSpellChoices, 1);
    });

    test('el round-trip conserva la elección', () {
      final d = casterConCupo();
      d.spellChoices['g'] = ['uno'];
      final back = CreationDraft.fromJson(d.repo, d.toJson());
      expect(back.spellChoices, {
        'g': ['uno'],
      });
    });
  });

  test('un linaje válido se conserva y aporta sus rasgos al personaje', () {
    final d = CreationDraft(repo)
      ..raceId = 'elf'
      ..lineageId = 'elf-high'
      ..speciesSpellcastingAbility = Ability.wisdom;

    final character = d.build();
    final sheet = CharacterCompiler(repo).compile(character);

    expect(character.lineageId, 'elf-high');
    expect(character.speciesSpellcastingAbility, Ability.wisdom);
    expect(
      sheet.innateSpells.map((spell) => spell.name),
      contains('Prestidigitación'),
    );
  });

  test('al restaurar descarta un linaje que pertenece a otra especie', () {
    final restored = CreationDraft.fromJson(repo, {
      'raceId': 'elf',
      'lineageId': 'tiefling-infernal',
    });

    expect(restored.raceId, 'elf');
    expect(restored.lineageId, isNull);
    expect(faltan(restored, [CreationSection.species]), isNotEmpty);
  });

  test(
    'el reparto +1/+1/+1 aplica a las tres características del trasfondo',
    () {
      final d = CreationDraft(repo)
        ..backgroundId = 'soldier'
        ..spreadMode = AbilitySpreadMode.oneOneOne;
      expect(d.abilitySpread, {
        Ability.strength: 1,
        Ability.dexterity: 1,
        Ability.constitution: 1,
      });
    },
  );

  // --- Reasignación de dados con intercambio -------------------------------
  CreationDraft newDraft() =>
      CreationDraft(repo)..applyScoreMethod(ScoreMethod.standardArray);

  group('assignScore', () {
    test('asignar un valor libre no intercambia', () {
      final d = newDraft();
      d.assignScore(Ability.strength, 15);
      d.assignScore(Ability.dexterity, 14);
      expect(d.assignedScores[Ability.strength], 15);
      expect(d.assignedScores[Ability.dexterity], 14);
    });

    test('elegir un valor ya tomado por otra las intercambia', () {
      final d = newDraft();
      d.assignScore(Ability.strength, 15);
      d.assignScore(Ability.dexterity, 14);
      d.assignScore(Ability.strength, 14); // FUE roba el 14 → DES recibe el 15
      expect(d.assignedScores[Ability.strength], 14);
      expect(d.assignedScores[Ability.dexterity], 15);
    });

    test('elegir un valor tomado con el destino vacío se lo roba', () {
      final d = newDraft();
      d.assignScore(Ability.strength, 15);
      d.assignScore(Ability.dexterity, 15); // 15 no libre → roba a FUE
      expect(d.assignedScores[Ability.dexterity], 15);
      expect(d.assignedScores.containsKey(Ability.strength), isFalse);
    });

    test('con las 6 asignadas se puede reordenar', () {
      final d = newDraft();
      const order = [15, 14, 13, 12, 10, 8];
      for (var i = 0; i < Ability.values.length; i++) {
        d.assignScore(Ability.values[i], order[i]);
      }
      expect(d.allScoresAssigned, isTrue);
      d.assignScore(Ability.strength, 8); // intercambia FUE(15) con CAR(8)
      expect(d.assignedScores[Ability.strength], 8);
      expect(d.assignedScores[Ability.charisma], 15);
      expect(d.allScoresAssigned, isTrue);
    });

    test('holdersExcept y freeCopiesOf distinguen valores repetidos', () {
      final d = CreationDraft(repo)
        ..applyScoreMethod(ScoreMethod.manual)
        ..scoreMethod = ScoreMethod.roll4d6
        ..pool = [15, 14, 14, 10, 9, 8];
      expect(d.freeCopiesOf(14, Ability.strength), 2);

      d.assignScore(Ability.dexterity, 14);
      // Desde FUE: el 14 sigue teniendo una copia libre, pero hay que poder
      // ver que la otra está en DES.
      expect(d.holdersExcept(Ability.strength)[14], [Ability.dexterity]);
      expect(d.freeCopiesOf(14, Ability.strength), 1);

      d.assignScore(Ability.constitution, 14);
      expect(d.freeCopiesOf(14, Ability.strength), 0);
      // La propia característica no se cuenta como ocupante de su valor.
      expect(d.holdersExcept(Ability.dexterity)[14], [Ability.constitution]);
    });

    test('clearScores vacía las asignaciones y conserva el pool', () {
      final d = newDraft();
      d.assignScore(Ability.strength, 15);
      final pool = List.of(d.pool);
      d.clearScores();
      expect(d.assignedScores, isEmpty);
      expect(d.pool, pool);
    });
  });

  // --- Armas equipadas -----------------------------------------------------
  group('armas equipadas', () {
    test('varias armas producen un ataque por cada una', () {
      final d = CreationDraft(repo)
        ..classId = 'rogue'
        ..raceId = 'human'
        ..backgroundId = 'soldier'
        ..classEquipmentOptionId = 'A'
        ..backgroundEquipmentOptionId = 'A'
        ..weaponIds.addAll(['dagger', 'dagger'])
        ..applyScoreMethod(ScoreMethod.standardArray);
      for (final a in Ability.values) {
        d.assignScore(a, d.availableFor(a).first);
      }
      // Dos dagas: el pícaro las lleva en ambas manos.
      final sheet = CharacterCompiler(repo).compile(d.build());
      final armas = sheet.attacks.where(
        (a) => a.baseWeaponId != unarmedStrikeId,
      );
      expect(armas, hasLength(2));
      expect(armas.every((a) => a.name.toLowerCase().contains('daga')), isTrue);
    });

    test('un borrador con el formato viejo de un arma se sigue leyendo', () {
      final d = CreationDraft(repo)..weaponIds.addAll(['dagger', 'shortsword']);
      final json = d.toJson()
        ..remove('weaponIds')
        ..['weaponId'] = 'longsword';
      expect(CreationDraft.fromJson(repo, json).weaponIds, ['longsword']);
    });

    test('el round-trip conserva el orden y descarta ids inexistentes', () {
      final d = CreationDraft(repo)..weaponIds.addAll(['shortsword', 'dagger']);
      final json = d.toJson()..['weaponIds'] = ['shortsword', 'nope', 'dagger'];
      expect(CreationDraft.fromJson(repo, json).weaponIds, [
        'shortsword',
        'dagger',
      ]);
    });
  });

  // --- Puntuaciones escritas a mano ----------------------------------------
  group('ScoreMethod.manual', () {
    test('acepta valores fuera del pool y respeta el rango', () {
      final d = CreationDraft(repo)..applyScoreMethod(ScoreMethod.manual);
      d.setManualScore(Ability.strength, 17);
      d.setManualScore(Ability.dexterity, 17); // repetir es legítimo
      expect(d.assignedScores[Ability.strength], 17);
      expect(d.assignedScores[Ability.dexterity], 17);

      d.setManualScore(Ability.constitution, manualScoreMin - 1);
      d.setManualScore(Ability.intelligence, manualScoreMax + 1);
      expect(d.assignedScores.containsKey(Ability.constitution), isFalse);
      expect(d.assignedScores.containsKey(Ability.intelligence), isFalse);

      d.setManualScore(Ability.strength, null);
      expect(d.assignedScores.containsKey(Ability.strength), isFalse);
    });

    test('un borrador manual sobrevive al guardado', () {
      final d = CreationDraft(repo)..applyScoreMethod(ScoreMethod.manual);
      // Valores que ningún pool podría producir: el round-trip los filtraría
      // si siguiera validando contra el array estándar.
      const written = [20, 3, 19, 11, 7, 16];
      for (var i = 0; i < Ability.values.length; i++) {
        d.setManualScore(Ability.values[i], written[i]);
      }
      expect(d.allScoresAssigned, isTrue);

      final restored = CreationDraft.fromJson(repo, d.toJson());
      expect(restored.scoreMethod, ScoreMethod.manual);
      expect(restored.allScoresAssigned, isTrue);
      for (var i = 0; i < Ability.values.length; i++) {
        expect(restored.assignedScores[Ability.values[i]], written[i]);
      }
    });

    test('cambiar de método limpia lo escrito a mano', () {
      final d = CreationDraft(repo)..applyScoreMethod(ScoreMethod.manual);
      d.setManualScore(Ability.strength, 20);
      d.applyScoreMethod(ScoreMethod.standardArray);
      expect(d.assignedScores, isEmpty);
      expect(d.pool, standardArray);
    });
  });

  // --- Compra de puntos ------------------------------------------------------

  group('compra de puntos', () {
    CreationDraft pointBuyDraft() =>
        CreationDraft(repo)..applyScoreMethod(ScoreMethod.pointBuy);

    test('arranca con las seis en el mínimo y el presupuesto entero', () {
      final d = pointBuyDraft();
      expect(d.assignedScores.values, everyElement(pointBuyMin));
      expect(d.allScoresAssigned, isTrue);
      expect(d.pointsSpent, 0);
      expect(d.pointsRemaining, pointBuyBudget);
    });

    test('subir descuenta según la tabla, no de a uno', () {
      final d = pointBuyDraft();
      for (var i = 0; i < 5; i++) {
        d.stepPointBuy(Ability.strength, 1);
      }
      expect(d.assignedScores[Ability.strength], 13);
      expect(d.pointsSpent, 5);

      // El sexto escalón (13 → 14) cuesta 2, no 1.
      d.stepPointBuy(Ability.strength, 1);
      expect(d.assignedScores[Ability.strength], 14);
      expect(d.pointsSpent, 7);
    });

    test('no se puede pasar de 15 ni bajar de 8', () {
      final d = pointBuyDraft();
      for (var i = 0; i < 10; i++) {
        d.stepPointBuy(Ability.strength, 1);
      }
      expect(d.assignedScores[Ability.strength], pointBuyMax);
      expect(d.canRaisePointBuy(Ability.strength), isFalse);

      for (var i = 0; i < 10; i++) {
        d.stepPointBuy(Ability.dexterity, -1);
      }
      expect(d.assignedScores[Ability.dexterity], pointBuyMin);
      expect(d.canLowerPointBuy(Ability.dexterity), isFalse);
    });

    test('una puntuación manual bajo 8 no rompe la vista del creador', () {
      // `viewJson` pregunta `canRaisePointBuy` con cualquier método: un 3
      // escrito a mano no tiene costo en la compra de puntos.
      final d = CreationDraft(repo)
        ..applyScoreMethod(ScoreMethod.manual)
        ..setManualScore(Ability.strength, 3);
      expect(d.canRaisePointBuy(Ability.strength), isFalse);
      expect(d.viewJson, returnsNormally);
    });

    test('el presupuesto frena la subida antes de pasarse', () {
      final d = pointBuyDraft();
      // 15/15/15 gasta los 27 justos: nada más puede subir.
      for (final a in [
        Ability.strength,
        Ability.dexterity,
        Ability.constitution,
      ]) {
        for (var i = 0; i < 7; i++) {
          d.stepPointBuy(a, 1);
        }
      }
      expect(d.pointsSpent, pointBuyBudget);
      expect(d.pointsRemaining, 0);
      expect(d.canRaisePointBuy(Ability.wisdom), isFalse);

      d.stepPointBuy(Ability.wisdom, 1);
      expect(d.assignedScores[Ability.wisdom], pointBuyMin);
      expect(d.pointsSpent, pointBuyBudget);
    });

    test('quedan 2 puntos y un escalón de 2 todavía entra', () {
      final d = pointBuyDraft();
      // 25 gastados exactos: 15 (9) + 14 (7) + 13 (5) + 12 (4).
      for (var i = 0; i < 7; i++) {
        d.stepPointBuy(Ability.strength, 1);
      }
      for (var i = 0; i < 6; i++) {
        d.stepPointBuy(Ability.dexterity, 1);
      }
      for (var i = 0; i < 5; i++) {
        d.stepPointBuy(Ability.constitution, 1);
      }
      for (var i = 0; i < 4; i++) {
        d.stepPointBuy(Ability.intelligence, 1);
      }
      expect(d.pointsSpent, 25);

      // Sabiduría está en 8: subir cuesta 1 y entra dos veces.
      expect(d.canRaisePointBuy(Ability.wisdom), isTrue);
      d.stepPointBuy(Ability.wisdom, 1);
      d.stepPointBuy(Ability.wisdom, 1);
      expect(d.assignedScores[Ability.wisdom], 10);
      expect(d.pointsRemaining, 0);
    });

    test('un reparto válido sobrevive al guardado', () {
      final d = pointBuyDraft();
      for (var i = 0; i < 7; i++) {
        d.stepPointBuy(Ability.strength, 1);
      }
      for (var i = 0; i < 4; i++) {
        d.stepPointBuy(Ability.constitution, 1);
      }
      final spent = d.pointsSpent;

      final restored = CreationDraft.fromJson(repo, d.toJson());
      expect(restored.scoreMethod, ScoreMethod.pointBuy);
      expect(restored.assignedScores[Ability.strength], pointBuyMax);
      expect(restored.assignedScores[Ability.constitution], 12);
      expect(restored.pointsSpent, spent);
    });

    test('un borrador que se pasa del presupuesto vuelve al mínimo', () {
      // No es alcanzable desde la UI: simula un archivo editado a mano.
      final d = pointBuyDraft();
      final json = d.toJson();
      json['assignedScores'] = {
        for (final a in Ability.values) a.name: pointBuyMax,
      };

      final restored = CreationDraft.fromJson(repo, json);
      expect(restored.assignedScores.values, everyElement(pointBuyMin));
      expect(restored.pointsSpent, 0);
    });

    test('un borrador con una puntuación fuera de rango vuelve al mínimo', () {
      final d = pointBuyDraft();
      final json = d.toJson();
      json['assignedScores'] = {
        for (final a in Ability.values) a.name: pointBuyMin,
        Ability.strength.name: 18,
      };

      final restored = CreationDraft.fromJson(repo, json);
      expect(restored.assignedScores.values, everyElement(pointBuyMin));
    });

    test('limpiar devuelve el presupuesto entero, no deja las seis vacías', () {
      final d = pointBuyDraft();
      for (var i = 0; i < 7; i++) {
        d.stepPointBuy(Ability.strength, 1);
      }
      d.clearScores();
      expect(d.assignedScores.values, everyElement(pointBuyMin));
      expect(d.allScoresAssigned, isTrue);
      expect(d.pointsRemaining, pointBuyBudget);
    });

    test('cambiar a compra de puntos descarta lo asignado por pool', () {
      final d = CreationDraft(repo)
        ..applyScoreMethod(ScoreMethod.standardArray);
      d.assignScore(Ability.strength, 15);
      d.applyScoreMethod(ScoreMethod.pointBuy);
      expect(d.assignedScores[Ability.strength], pointBuyMin);
      expect(d.pointsSpent, 0);
    });
  });

  // --- Gating por paso -----------------------------------------------------

  /// Completa el paso de Clase (Guerrero: estilo de combate + 3 maestrías).
  void completeClase(CreationDraft d) {
    d.featureChoices['fighting-style'] = ['fs-defense'];
    d.weaponMasteries.addAll(
      d.proficientWeapons.take(d.weaponMasterySlots).map((w) => w.id),
    );
  }

  // Las acciones del puente JS: lo que antes hacía el widget al tocar.
  test('las acciones respetan el tope y lo que cada elección arrastra', () {
    final d = newDraft()
      ..apply({'type': 'selectRace', 'id': 'elf'})
      ..apply({'type': 'selectLineage', 'id': 'elf-high'})
      ..apply({'type': 'setSpeciesAbility', 'ability': 'intelligence'})
      ..apply({'type': 'selectClass', 'id': 'wizard'});
    for (final skill in ['arcana', 'history', 'investigation']) {
      d.apply({'type': 'toggle', 'pick': 'classSkill', 'id': skill});
    }
    // El Mago elige 2: la tercera no entra.
    expect(d.classSkills, {'arcana', 'history'});
    d.apply({'type': 'toggle', 'pick': 'speciesSkill', 'id': 'insight'});
    d.apply({'type': 'toggle', 'pick': 'speciesSkill', 'id': 'perception'});
    // Con un solo lugar, la nueva reemplaza a la anterior.
    expect(d.raceSkills, {'perception'});

    // Otra especie suelta linaje, aptitud y habilidad de especie.
    d.apply({'type': 'selectRace', 'id': 'dwarf'});
    expect(d.lineageId, isNull);
    expect(d.speciesSpellcastingAbility, isNull);
    expect(d.raceSkills, isEmpty);
  });

  test('el +1 no puede ir a la misma característica que el +2', () {
    final d = newDraft()
      ..apply({'type': 'selectBackground', 'id': 'sage'})
      ..apply({
        'type': 'setSpread',
        'plusTwo': 'intelligence',
        'plusOne': 'intelligence',
      });
    expect(d.spreadPlusOne, isNull);
    expect(d.abilitySpread, {Ability.intelligence: 2});
    expect(faltan(d, [CreationSection.background]), isNotEmpty);

    // Mover el +2 adonde estaba el +1 también lo suelta, en vez de perderlo.
    d
      ..setSpread(Ability.intelligence, Ability.constitution)
      ..setSpread(Ability.constitution, d.spreadPlusOne);
    expect(d.spreadPlusOne, isNull);
    expect(faltan(d, [CreationSection.background]), isNotEmpty);
  });

  test('la vista bloquea entre orígenes lo que ya se tomó en otro', () {
    final d = newDraft()
      ..apply({'type': 'selectRace', 'id': 'elf'})
      ..apply({'type': 'selectClass', 'id': 'wizard'})
      ..apply({'type': 'selectBackground', 'id': 'sage'})
      ..apply({'type': 'toggle', 'pick': 'speciesSkill', 'id': 'insight'});
    final view = d.viewJson()['proficiencies'] as Map<String, dynamic>;
    final clase = (view['classSkills'] as Map)['options'] as List;
    Map<dynamic, dynamic> de(String id) =>
        clase.cast<Map<dynamic, dynamic>>().firstWhere((o) => o['id'] == id);
    // El Erudito ya da Arcanos: ni se ofrece.
    expect(clase.where((o) => (o as Map)['id'] == 'arcana'), isEmpty);
    expect(de('insight')['taken'], isTrue);
    expect(de('medicine')['taken'], isFalse);
    expect(
      de('medicine')['withProficiency'],
      (de('medicine')['base'] as int) + 2,
    );
  });

  test('el paso de conjuros solo existe si hay algo que elegir', () {
    final d = newDraft()..selectRace('elf');
    d.selectClass('fighter');
    expect(d.choosesSpells, isFalse);
    d.selectClass('wizard');
    expect(d.choosesSpells, isTrue);
    expect(d.classSpells!.cantrips, isNotEmpty);
    // Un rasgo concede y no ocupa cupo: no se ofrece.
    d
      ..selectLineage('elf-high')
      ..speciesSpellcastingAbility = Ability.intelligence;
    expect(d.classSpells!.cantrips.map((s) => s.id),
        isNot(contains('prestidigitation')));
  });

  test('la empuñadura se ofrece según las armas en la mano y el escudo', () {
    final d = newDraft();
    d.weaponIds.addAll(['dagger', 'longsword']);
    final daga = d.gripOptions.firstWhere((g) => g.weapon.id == 'dagger');
    final espada = d.gripOptions.firstWhere((g) => g.weapon.id == 'longsword');
    expect(daga.canOffHand, isTrue);
    expect(espada.canOffHand, isFalse);
    expect(espada.canTwoHanded, isTrue);
    d.shieldEquipped = true;
    expect(d.gripOptions.map((g) => g.weapon.id), ['dagger']);
  });

  test('dos valores iguales son dos columnas, cada una con su dueño', () {
    final d = newDraft()..pool = [14, 8, 14, 12, 10, 16];
    expect(d.scoreColumns.map((c) => c.value), [16, 14, 14, 12, 10, 8]);
    d
      ..assignScore(Ability.dexterity, 14)
      ..assignScore(Ability.strength, 14);
    final catorces = d.scoreColumns.where((c) => c.value == 14);
    expect(
        catorces.map((c) => c.holder), [Ability.strength, Ability.dexterity]);

    d.apply({'type': 'unassignScore', 'ability': 'strength'});
    expect(d.assignedScores[Ability.strength], isNull);
    expect(
      d.scoreColumns.where((c) => c.value == 14).map((c) => c.holder),
      [Ability.dexterity, null],
    );
  });

  test('no se confirma un personaje a medias, y completo sale con nombre y PG',
      () {
    final d = newDraft()..selectRace('dwarf');
    expect(() => d.confirm(), throwsStateError);

    d
      ..selectClass('barbarian')
      ..selectBackground('soldier')
      ..setSpread(Ability.strength, Ability.constitution)
      ..applySuggestedScores()
      ..classEquipmentOptionId = 'B'
      ..backgroundEquipmentOptionId = 'B'
      ..languages.addAll(['elvish', 'orc']);
    d.classSkills.addAll(d.classSkillChoices.take(d.klass!.skillChoiceCount));
    d.weaponMasteries.addAll(
      d.proficientWeapons.take(d.weaponMasterySlots).map((w) => w.id),
    );
    for (final slot in d.allProficiencyChoiceSlots) {
      d.proficiencyChoices[slot.groupId] =
          slot.options.take(slot.count).toList();
    }
    expect(d.pending, isEmpty);

    final c = d.confirm(unnamed: 'Sin nombre');
    expect(c.name, 'Sin nombre');
    expect(c.combat.currentHp, CharacterCompiler(repo).compile(c).maxHp);
  });

  test('el personaje creado arranca con los PG al máximo', () {
    final d = newDraft()
      ..selectRace('dwarf')
      ..selectClass('wizard');
    final c = d.create(id: 'nuevo');
    expect(c.id, 'nuevo');
    expect(c.combat.currentHp, CharacterCompiler(repo).compile(c).maxHp);
    expect(c.combat.currentHp, greaterThan(0));
  });

  group('pendingIn', () {
    test('Puntuaciones bloquea hasta asignar las 6', () {
      final d = newDraft();
      expect(faltan(d, [CreationSection.scores]), isNotEmpty);
      const order = [15, 14, 13, 12, 10, 8];
      for (var i = 0; i < Ability.values.length; i++) {
        d.assignScore(Ability.values[i], order[i]);
      }
      expect(faltan(d, [CreationSection.scores]), isEmpty);
    });

    test('Raza sin linajes ni elección de tamaño solo exige la especie', () {
      // El Enano no tiene linajes y es Mediano y punto. El Humano ya no sirve
      // de ejemplo: además de no tener linajes, elige tamaño.
      final d = newDraft();
      expect(faltan(d, [CreationSection.species]), isNotEmpty);
      d.raceId = 'dwarf';
      expect(d.lineageOptions, isEmpty);
      expect(d.sizeOptions, isEmpty);
      expect(faltan(d, [CreationSection.species]), isEmpty);
    });

    test('Elfo, Gnomo y Tiefling exigen elegir su linaje', () {
      const cases = {
        'elf': ('elf-high', 3),
        'gnome': ('gnome-forest', 2),
        'tiefling': ('tiefling-infernal', 3),
      };

      for (final entry in cases.entries) {
        final d = newDraft()..raceId = entry.key;
        expect(d.lineageOptions, hasLength(entry.value.$2));
        expect(
          faltan(d, [CreationSection.species]),
          contains(p(CreationPendingKind.pickLineage)),
        );

        d.lineageId = entry.value.$1;
        expect(
          faltan(d, [CreationSection.species]),
          contains(p(CreationPendingKind.pickLineageAbility)),
        );
        d.speciesSpellcastingAbility = Ability.charisma;
        // El Tiefling además elige tamaño; el Elfo y el Gnomo no.
        if (d.sizeOptions.isNotEmpty) {
          expect(
            faltan(d, [CreationSection.species]),
            contains(p(CreationPendingKind.pickSize)),
          );
          d.chosenSize = d.sizeOptions.first;
        }
        expect(faltan(d, [CreationSection.species]), isEmpty);
      }
    });

    test('Goliat y Dracónido exigen linaje, pero sin aptitud mágica', () {
      // Sus linajes no conceden conjuros, así que elegirlo alcanza: pedir una
      // aptitud mágica ahí sería inventar una elección que el PHB no tiene.
      const cases = {
        'goliath': ('goliath-stone', 6),
        'dragonborn': ('dragonborn-red', 10),
      };

      for (final entry in cases.entries) {
        final d = newDraft()..raceId = entry.key;
        expect(d.lineageOptions, hasLength(entry.value.$2));
        expect(
          faltan(d, [CreationSection.species]),
          contains(p(CreationPendingKind.pickLineage)),
        );

        d.lineageId = entry.value.$1;
        expect(d.lineageUsesSpellcastingAbility, isFalse);
        expect(faltan(d, [CreationSection.species]), isEmpty);
      }
    });

    test('Cambiante exige naturaleza bestial y tamaño', () {
      final d = newDraft()..raceId = 'shifter';
      expect(d.lineageOptions, hasLength(4));
      expect(
        faltan(d, [CreationSection.species]),
        contains(p(CreationPendingKind.pickLineage)),
      );

      d.lineageId = 'shifter-wildhunt';
      expect(
        faltan(d, [CreationSection.species]),
        contains(p(CreationPendingKind.pickSize)),
      );
      d.chosenSize = 'Pequeño';
      expect(d.lineageUsesSpellcastingAbility, isFalse);
      expect(faltan(d, [CreationSection.species]), isEmpty);
    });

    test('Clase arranca sin elegir y lo pide', () {
      // Con un valor por defecto el paso mostraba al Guerrero marcado sin que
      // nadie lo eligiera.
      final d = newDraft();
      expect(d.classId, isNull);
      expect(d.klass, isNull);
      expect(faltan(d, [CreationSection.characterClass]),
          [p(CreationPendingKind.pickClass)]);
    });

    test('Clase (Guerrero) exige estilo de combate y maestrías', () {
      final d = newDraft()..classId = 'fighter';
      expect(faltan(d, [CreationSection.characterClass]), isNotEmpty);
      completeClase(d);
      expect(faltan(d, [CreationSection.characterClass]), isEmpty);
    });

    test('Clase (Brujo) exige la invocación de nivel 1', () {
      // El mismo gating genérico, sin nombrar el grupo: el Brujo elige una
      // invocación a nivel 1 igual que el Guerrero elige estilo.
      final d = newDraft()..classId = 'warlock';

      final slot = d.featureChoiceSlots.single;
      expect(slot.groupId, 'warlock-invocation');
      expect(slot.count, 1);
      expect(faltan(d, [CreationSection.characterClass]), isNotEmpty);

      d.featureChoices['warlock-invocation'] = ['pact-of-the-tome'];
      expect(faltan(d, [CreationSection.characterClass]), isEmpty);

      // Y la elección llega al personaje construido.
      expect(d.build().featureChoices['warlock-invocation'], [
        'pact-of-the-tome',
      ]);
    });

    test('cambiar de clase suelta las elecciones de la anterior', () {
      final d = newDraft();
      completeClase(d);
      expect(d.featureChoices, isNotEmpty);

      // Un Brujo no arrastra el estilo de combate del Guerrero.
      d.selectClass('warlock');
      expect(d.featureChoices, isEmpty);
      expect(d.weaponMasteries, isEmpty);
      expect(d.featureChoiceSlots.single.groupId, 'warlock-invocation');
      expect(faltan(d, [CreationSection.characterClass]), isNotEmpty);
    });

    test('Aptitudes exige las habilidades y la dote de origen', () {
      final d = newDraft();
      final race = repo.races.values.first;
      d.raceId = race.id;
      // Guerrero elige 2 habilidades de clase: el paso arranca pendiente.
      expect(faltan(d, [CreationSection.proficiencies]), isNotEmpty);
      d.classSkills.addAll(['perception', 'survival']);
      // Algunas especies eligen "de cualquier lista" (skillChoiceFrom vacío).
      final pickable = race.skillChoiceFrom.isEmpty
          ? const ['acrobatics', 'arcana', 'athletics']
          : race.skillChoiceFrom;
      for (final s in pickable.take(race.skillChoiceCount)) {
        d.raceSkills.add(s);
      }
      if (race.effects.any((e) => e is GrantFeatEffect)) {
        expect(faltan(d, [CreationSection.proficiencies]), isNotEmpty);
        d.raceFeatId =
            repo.feats.values.firstWhere((f) => f.category == 'origin').id;
      }
      // Los dos idiomas del origen también son parte de este paso.
      expect(faltan(d, [CreationSection.proficiencies]), isNotEmpty);
      d.languages.addAll(['goblin', 'orc']);
      expect(faltan(d, [CreationSection.proficiencies]), isEmpty);
    });

    test('Equipo exige paquetes; Detalles y Resumen no bloquean', () {
      final d = newDraft()
        ..classId = 'fighter' // no lanza conjuros
        ..backgroundId = 'soldier';
      expect(faltan(d, [CreationSection.equipment, CreationSection.spells]),
          isNotEmpty);
      d
        ..classEquipmentOptionId = 'C'
        ..backgroundEquipmentOptionId = 'B';
      expect(faltan(d, [CreationSection.equipment, CreationSection.spells]),
          isEmpty);
      expect(faltan(d, []), isEmpty);
      expect(faltan(d, []), isEmpty);
    });

    test(
      'el cupo de habilidades no bloquea si quedan menos opciones elegibles',
      () {
        final d = newDraft()..classId = 'fighter'; // elige 2 de 9 opciones
        final fighter = repo.characterClass('fighter')!;
        final from = fighter.skillChoiceFrom;
        expect(fighter.skillChoiceCount, 2);
        // Otro origen ya tomó todas las opciones de clase menos una: queda 1 < 2.
        d.raceSkills.addAll(from.take(from.length - 1));
        // Con 0/2 elegidas pero solo 1 elegible, todavía debe pedir esa 1.
        expect(faltan(d, [CreationSection.proficiencies]), isNotEmpty);
        // Elegida la única disponible, el gate se satisface (no exige el 2.º).
        d.classSkills.add(from.last);
        d.languages.addAll(['goblin', 'orc']);
        expect(faltan(d, [CreationSection.proficiencies]), isEmpty);
      },
    );
  });

  // Quien llega por primera vez no sabe dónde poner el 15. El reparto sale de
  // la tabla del SRD por clase, y solo vale para el conjunto estándar: con
  // otro método los valores no son esos seis.
  test('el reparto sugerido de la clase llena las seis puntuaciones', () {
    final wizard = repo.characterClass('wizard')!;
    final d = CreationDraft(repo)..classId = wizard.id;

    expect(d.suggestedScores, wizard.suggestedScores);
    d.applySuggestedScores();
    expect(d.assignedScores, wizard.suggestedScores);

    d.applyScoreMethod(ScoreMethod.pointBuy);
    expect(d.suggestedScores, isEmpty);
  });

  group('Compras en la creación', () {
    /// Paladín con la opción de oro de clase (150 po) y la de trasfondo
    /// (50 po): el caso que motivó la sección, oro sin dónde gastarlo.
    CreationDraft paladinConOro() {
      final d = CreationDraft(repo)
        ..classId = 'paladin'
        ..raceId = 'human'
        ..backgroundId = 'noble';
      d.assignedScores.addAll({for (final a in Ability.values) a: 12});
      d.classEquipmentOptionId = d.klass!.startingEquipment
          .firstWhere((o) => o.grants.every((g) => g.itemId == null))
          .id;
      d.backgroundEquipmentOptionId = d.background!.startingEquipment
          .firstWhere((o) => o.grants.every((g) => g.itemId == null))
          .id;
      d.pruneEquipment();
      return d;
    }

    int precio(String id) => InventoryOps.catalogPriceCp(id, repo);

    test('lo comprado se descuenta y llega al personaje, y se lo pone', () {
      final d = paladinConOro();
      final oro = CoinOps.totalCp(d.grantedCoins);
      expect(oro, greaterThan(0));

      d
        ..buy('chain-mail')
        ..buy('shield')
        ..buy('longsword');
      d.pruneEquipment();
      final gastado =
          precio('chain-mail') + precio('shield') + precio('longsword');
      expect(d.goldLeftCp, oro - gastado);

      // Mientras el jugador no tocó «Equipo puesto», lo comprado que sabe
      // usar se pone solo, igual que lo que trae un paquete.
      expect(d.equippedArmorId, 'chain-mail');
      expect(d.shieldEquipped, isTrue);

      final c = d.build();
      expect(
        c.inventory.map((e) => e.itemId),
        containsAll(['chain-mail', 'shield', 'longsword']),
      );
      expect(CoinOps.totalCp(c.coins), oro - gastado);
    });

    test('si las compras superan el oro, el paso no se cierra', () {
      final d = paladinConOro();
      final oro = CoinOps.totalCp(d.grantedCoins);
      while (d.goldLeftCp >= 0) {
        d.buy('chain-mail');
      }
      expect(
        faltan(d, [CreationSection.equipment, CreationSection.spells]),
        contains(p(CreationPendingKind.overspent, need: -d.goldLeftCp)),
      );
      // La bolsa no se paga a medias: queda entera hasta que se ajuste.
      expect(CoinOps.totalCp(d.startingCoins), oro);

      d.setPurchase('chain-mail', 1);
      expect(
        faltan(d, [CreationSection.equipment, CreationSection.spells]),
        isNot(contains(startsWith('Las compras superan'))),
      );
    });

    test('el round-trip conserva las compras', () {
      final d = paladinConOro()
        ..buy('longsword')
        ..buy('longsword');
      final back = CreationDraft.fromJson(d.repo, d.toJson());
      expect(back.purchases, {'longsword': 2});
    });
  });

  group('Baratija en la creación', () {
    test('la elegida entra a la mochila con su texto y una inventada se suelta',
        () {
      final d = CreationDraft(repo)
        ..apply({'type': 'selectClass', 'id': 'fighter'});
      final fila = repo.trinkets.values.firstWhere((t) => t.roll == 47);
      d.apply({'type': 'setTrinket', 'id': fila.id});
      final entrada =
          d.startingInventory.singleWhere((e) => e.itemId == 'trinket');
      expect(entrada.note, fila.name);

      d.apply({'type': 'setTrinket', 'id': 'trinket-999'});
      expect(d.trinketId, isNull);
      expect(d.startingInventory.where((e) => e.itemId == 'trinket'), isEmpty);
    });
  });

  group('Armas puestas por defecto', () {
    CreationDraft conPaquete(String classId) {
      final d = CreationDraft(repo)
        ..classId = classId
        ..raceId = 'human'
        ..backgroundId = 'noble';
      d.assignedScores.addAll({for (final a in Ability.values) a: 12});
      d.classEquipmentOptionId = d.klass!.startingEquipment.first.id;
      d.pruneEquipment();
      return d;
    }

    List<String> armasDelPaquete(CreationDraft d) => [
          for (final id in d.receivedItemIds)
            if (repo.weapon(id) != null) id,
        ];

    test('un arma a dos manos ocupa las dos: el resto queda en la mochila', () {
      final d = conPaquete('fighter');
      final dosManos = armasDelPaquete(
        d,
      ).where((id) => repo.weapon(id)!.requiresTwoHands()).first;
      expect(armasDelPaquete(d).length, greaterThan(1));
      expect(d.weaponIds, [dosManos]);
    });

    test('con escudo queda una mano para un arma', () {
      final d = conPaquete('paladin');
      expect(d.shieldEquipped, isTrue);
      expect(d.weaponIds, hasLength(1));
      expect(armasDelPaquete(d).length, greaterThan(1));
    });
  });
}

/// Lo que falta en [sections], en una forma comparable: el texto lo pone cada
/// cliente, y acá alcanza con el qué y el cuánto.
List<String> faltan(CreationDraft d, List<CreationSection> sections) => [
      for (final s in sections)
        for (final x in d.pendingIn(s))
          p(x.kind, have: x.have, need: x.need, name: x.name),
    ];

String p(CreationPendingKind kind,
        {int have = 0, int need = 0, String name = ''}) =>
    '${kind.name} $have/$need $name';
