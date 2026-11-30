import '../data/content_repository.dart';
import '../domain/ability.dart';
import '../domain/character.dart';
import '../domain/computed_sheet.dart';
import '../domain/creature.dart';

/// La ficha [base] ya transformada en la bestia que el personaje tiene
/// marcada, o la misma [base] si no está transformado o la bestia ya no está
/// en el catálogo.
///
/// Es el único lugar que decide cuándo se aplica la forma: `compute` del
/// puente y los cálculos de partida (el dado de golpe, que cura con la CON de
/// la bestia) pasan por acá y no cada uno por su cuenta.
ComputedSheet withWildShape(
  ComputedSheet base,
  Character c,
  ContentRepository repo,
) {
  final id = c.combat.wildShapeCreatureId;
  final beast = id == null ? null : repo.creature(id);
  return beast == null ? base : applyWildShape(base, beast);
}

/// Características que la bestia reemplaza. Las otras tres —INT, SAB y CAR—
/// son las tuyas, y por eso una salvación de Sabiduría en forma de lobo sigue
/// siendo la del druida.
const _beastAbilities = {
  Ability.strength,
  Ability.dexterity,
  Ability.constitution,
};

// El tamaño sale de `Creature.creatureSize`, que ya concuerda el femenino del
// perfil ("Bestia Mediana") con el masculino que muestra la ficha ("Mediano").

/// Devuelve la ficha del druida transformado en [beast].
///
/// Reemplaza lo que el rasgo dice que se reemplaza —CA, velocidad, sentidos,
/// tamaño, FUE/DES/CON y ataques— y deja intacto todo lo demás: PG, dados de
/// golpe, INT/SAB/CAR, rasgos de clase, competencias, idiomas y recursos.
///
/// Es una función pura y vive en el motor y no en la pantalla a propósito. Si
/// cada tarjeta se acordara por su cuenta de que estás en forma de oso, la que
/// se olvide muestra un número de la ficha humana en medio del combate; así la
/// pantalla solo elige **qué ficha** pinta y ninguna tarjeta se entera.
///
/// Las habilidades salen solas: [ComputedSheet.skillModifier] las calcula desde
/// los modificadores, así que el Sigilo de la pantera aparece sin tocar nada.
///
/// ponytail: falta la regla de «si el modificador de habilidad de la bestia es
/// superior, usá el de la bestia». Casi toda la diferencia viene del cambio de
/// características, que sí está; aplicarla exacta pide capturar las habilidades
/// de las 64 bestias y una tabla de sobrescrituras por habilidad. Se suma si en
/// la mesa se extraña.
ComputedSheet applyWildShape(ComputedSheet base, Creature beast) {
  final resolved = beast.resolve(CreatureVars.from(
    level: base.level,
    proficiencyBonus: base.proficiencyBonus,
    abilityModifiers: base.abilityModifiers,
  ));

  final scores = {
    for (final a in Ability.values)
      a: _beastAbilities.contains(a)
          ? (beast.abilityScores[a] ?? 10)
          : base.abilityScores[a]!,
  };
  // Los modificadores mentales se copian en vez de recalcularse desde el
  // puntaje: el compilador es el único que sabe armarlos y no hay por qué
  // repetir esa cuenta acá.
  final mods = {
    for (final a in Ability.values)
      a: _beastAbilities.contains(a)
          ? beast.abilityModifierFor(a)
          : base.abilityModifiers[a]!,
  };

  // Se construye con `copyWith` y no campo por campo: enumerar los cuarenta y
  // pico campos a mano es como esta función perdió `skillBonuses` y
  // `carriedWeight` durante meses —el druida transformado se quedaba sin su
  // bono de Orden Primordial y con la mochila en cero—, y el compilador no
  // avisa porque son parámetros opcionales. Acá se nombra solo lo que la
  // bestia efectivamente reemplaza.
  // Lo que suma el Círculo de la Luna, ya resuelto con la SAB del druida.
  final circle = base.wildShape;
  final floor = circle?.armorClassFloor;
  final extraTypes = circle?.damageTypeOptions ?? const <String>[];
  return base.copyWith(
    abilityScores: scores,
    abilityModifiers: mods,
    armorClass: floor != null && floor > resolved.armorClass
        ? floor
        : resolved.armorClass,
    savingThrowBonusByAbility: circle?.savingThrowBonuses,
    // `labelEs` y no `label`: el tamaño de la ficha es el valor de vocabulario
    // que guarda la especie (`Race.size`), y se traduce al mostrarlo.
    size: beast.creatureSize?.labelEs ?? base.size,
    speed: beast.walkSpeed,
    // La bestia pone la Destreza; lo demás de la iniciativa (Alerta) es del
    // druida, que en 2024 conserva sus dotes transformado.
    initiative: mods[Ability.dexterity]! +
        base.initiative -
        base.abilityModifiers[Ability.dexterity]!,
    // Se pasa siempre, incluso null: una bestia sin visión en la oscuridad
    // tiene que **borrar** la del druida, no heredarla. Para eso está el
    // centinela de `copyWith`.
    darkvision: beast.darkvision,
    // Lo mismo con el resto: la bestia trae sus velocidades y sus sentidos, y
    // el trepar de Errante no sobrevive a convertirse en lobo.
    speeds: beast.otherSpeeds,
    senses: beast.otherSenses,
    attacks: [
      for (final a in resolved.actions)
        if (a.isAttack)
          Attack(
            // No hay arma detrás: el id apunta a la criatura, que es de donde
            // salió el ataque.
            weaponId: beast.id,
            name: a.name,
            attackBonus: a.attackBonus!,
            // El perfil trae el número cerrado: no hay partes que mostrar.
            attackParts: [
              AttackPart(
                  kind: 'creature', amount: a.attackBonus!, source: beast.name),
            ],
            damage: a.damage ?? '',
            damageType: a.damageType ?? '',
            damageTypeOptions: extraTypes.isEmpty
                ? null
                : [if (a.damageType != null) a.damageType!, ...extraTypes],
          ),
    ],
  );
}
