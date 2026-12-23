/**
 * La ficha calculada, tal como la serializa `ComputedSheet.toJson()` en
 * `packages/dnd_engine/lib/src/domain/computed_sheet.dart`.
 *
 * Está escrita **a mano** a partir de ese `toJson`, y por eso el tipo es una
 * promesa y no una garantía: si el motor agrega o cambia un campo, esto no se
 * entera solo. La red es la prueba de paridad de CI (`npm run test:parity`):
 * compara el JSON completo de JS contra el de Dart, así que un campo nuevo
 * aparece ahí aunque este archivo no lo mencione. Al sumarlo, se suma acá.
 *
 * Lo que ninguna pantalla leyó todavía queda como `JsonObject`: tipar a ojo
 * estructuras que nadie usa es inventar un contrato. Se tipan al migrar la
 * primera pantalla que las necesite, mirando el `toJson` de la clase.
 */

/** Cualquier valor JSON: lo que todavía no tiene tipo propio. */
export type JsonObject = { [key: string]: unknown };

/** Nombres de característica, los de `Ability.name` en Dart. */
export type AbilityId =
  | 'strength'
  | 'dexterity'
  | 'constitution'
  | 'intelligence'
  | 'wisdom'
  | 'charisma';

/** Solo aparecen las claves que la ficha tiene (`Map<Ability, int>` en Dart). */
export type ByAbility = Partial<Record<AbilityId, number>>;

/** Nivel (como texto, claves de objeto JSON) → cantidad. */
export type ByLevel = Record<string, number>;

/** Un aporte con su fuente: el total solo no se puede explicar en la mesa. */
export interface SourcedBonus {
  amount: number;
  source: string;
}

export interface AbilityBonus extends SourcedBonus {
  ability: AbilityId;
}

export interface WeaponExtraDamage {
  dice: string;
  type: string;
}

export interface ModeDamageBonus {
  modeId: string;
  name: string;
  amount: number;
}

/** Un renglón de la cuenta de un ataque (`AttackPart` en Dart). */
export interface AttackPart {
  kind: 'ability' | 'proficiency' | 'magic' | 'feature' | 'exhaustion' | 'creature' | 'dice' | 'extra';
  /** 0 en `dice` y `extra`. */
  amount: number;
  /** Nombre de la fuente, o el id de la característica en `ability`. */
  source: string;
  reason?: 'finesse' | 'ranged' | 'melee' | 'feature' | 'offHand' | 'simple' | 'martial' | 'weapon' | 'unarmed';
  /** Solo en `dice` y `extra`. */
  dice?: string;
  /** Solo en `extra`: id de tipo de daño, o varios separados por `|`. */
  type?: string;
}

export interface Attack {
  weaponId: string;
  baseWeaponId: string;
  /** Ausente en los ataques que no vienen de un objeto del inventario. */
  sourceEntryId?: string;
  name: string;
  /** Qué arma es, solo si `name` es un nombre propio. */
  catalogName?: string;
  attackBonus: number;
  proficient: boolean;
  abilityUsed: AbilityId;
  damage: string;
  damageType: string;
  damageTypeOptions: string[];
  /** El daño ya armado por el motor («1d6 + 3 Perforante + 1d6 Fuego o Frío»). */
  damageText: string;
  /** Ausente cuando no hay daño extra. */
  extraDamage?: WeaponExtraDamage[];
  spellcastingFocus: boolean;
  attacksPerAction: number;
  mastery: string | null;
  offHand: boolean;
  /** `AttackAction.name` en Dart (`action`, `bonusAction`…). */
  action: string;
  critRange: number;
  modeBonuses: ModeDamageBonus[];
  /** Alcance normal y largo, en pies. Ausente en los cuerpo a cuerpo. */
  range?: [number, number];
  /** Suman exactamente `attackBonus`. */
  attackParts: AttackPart[];
  /** El dado primero, después lo que se suma y los `extraDamage`. Vacía en las bestias. */
  damageParts: AttackPart[];
  /** Vacío en las bestias y sin daño. */
  critDamageText: string;
  /** Alcance cuerpo a cuerpo, en pies. Ausente a distancia y en las bestias. */
  reach?: number;
}

/** Cuándo se cambian los conjuros preparados; el motor lo carga por clase. */
export type PreparedSwap = 'longRestAll' | 'longRestOne' | 'levelUpOne';

/** Una fila de «De dónde sale» del Renombre de una casa (`RenownSource` del motor). */
export interface RenownSource {
  kind: 'background' | 'feat';
  id: string;
  name: string;
  amount: number;
  /** Nivel de la Mejora que dio la dote; ausente en un trasfondo. */
  level?: number;
}

/** Lo que da un rango ya alcanzado: lo general y lo propio de la casa. */
export interface RenownBenefit {
  rankId: string;
  name: string;
  minScore: number;
  general: string[];
  house: string | null;
}

/** El Renombre con una casa dragonmarcada, ya calculado (`HouseRenown` del motor). */
export interface HouseRenown {
  houseId: string;
  /** Sin «Casa»: la interfaz lo compone. */
  name: string;
  sources: RenownSource[];
  earned: number;
  canBeAberrant: boolean;
  aberrantKnown: boolean;
  total: number;
  rankId: string | null;
  rankName: string | null;
  nextRankId: string | null;
  nextRankName: string | null;
  nextAt: number | null;
  prevAt: number;
  favorsUsed: number;
  favorsMax: number;
  overdrawn: boolean;
  gpPerDay: number | null;
  lifestyle: string | null;
  benefits: RenownBenefit[];
}

export interface Spellcasting {
  ability: AbilityId;
  progression: string;
  /** `prepared` (se preparan cada día) o `known` (se aprenden). */
  preparation: 'prepared' | 'known';
  /** Cuándo se cambian los preparados: lo dice la clase (`PreparedSwap` del motor). */
  preparedSwap: PreparedSwap;
  spellList: string;
  saveDc: number;
  attackBonus: number;
  cantripsKnown: number;
  preparedCount: number;
  slotsByLevel: ByLevel;
}

export interface SpellcastingBlock {
  classId: string;
  classLevel: number;
  spellcasting: Spellcasting;
}

export interface ArmorClassFormula {
  classId: string | null;
  ability: AbilityId;
  allowShield: boolean;
}

export interface Advantage {
  roll: string;
  abilities: AbilityId[];
  skill: string | null;
  conditions: string[];
  vsSpells: boolean;
  source: string;
  conditional: boolean;
}

/** Una variante de un modo activo (Oso, Águila, Lobo): `ActiveModeVariant`
 *  sin sus efectos, que el motor ya aplicó a la ficha. */
export interface ActiveModeVariant {
  id: string;
  name: string;
  /** Falta si la variante no tiene texto. */
  description?: string;
}

export interface ActiveMode {
  id: string;
  name: string;
  resourceKey: string | null;
  variants: ActiveModeVariant[];
  tempHpOnActivate: number;
  endsConditions: string[];
  endsWhenIncapacitated: boolean;
  blockedBy: 'heavyArmor' | 'incapacitated' | 'needsMode' | null;
  available: boolean;
  active: boolean;
  activeVariant: string | null;
  requiresMode: string | null;
  multiSelect: boolean;
  resistances: string[];
  conditionImmunities: string[];
  advantages: Advantage[];
  damageBonus: number;
  damageAbility: AbilityId | null;
  noSpellcasting: boolean;
}

export interface CharacterResource {
  classId?: string;
  id: string;
  name: string;
  max: number;
  /** `RechargeOn` en Dart: `short`, `long` o `none`. */
  recharge: 'short' | 'long' | 'none';
  shortRestRecovery: number;
  description: string;
  saveDc?: number;
  saveAbility?: AbilityId;
  damage?: string;
  pool?: true;
}

/** `InnateSpell.use` en Dart: cuántas veces se lanza sin espacio. */
export type InnateSpellUse =
  | 'atWill'
  | 'oncePerLongRest'
  | 'oncePerShortRest'
  | 'proficiencyBonusPerLongRest'
  | 'abilityModifierPerLongRest'
  | 'ritualOnly';

/** Conjuro que concede un rasgo (especie, dote, invocación), con su CD y su
 *  ataque ya calculados. */
export interface InnateSpell {
  spellId: string;
  name: string;
  level: number;
  ability: AbilityId;
  use: InnateSpellUse;
  saveDc: number;
  attackBonus: number;
  source: string;
  grantedSpellId: string;
  replaceableFrom: string[];
  freeUses: number;
}

export interface ComputedSheet {
  level: number;
  proficiencyBonus: number;
  /** Id de clase → niveles en ella. */
  classLevels: Record<string, number>;
  /** Tamaño del dado de golpe → cantidad. */
  hitDiceBySize: ByLevel;
  abilityScores: ByAbility;
  abilityModifiers: ByAbility;
  abilityBonuses: AbilityBonus[];
  d20Modifier: number;
  heroicInspirationOnLongRest: boolean;
  ignoresArmorStrength: boolean;
  halfProficiencyUnskilled: boolean;
  savingThrowProficiencies: AbilityId[];
  savingThrowBonus: number;
  savingThrowBonusByAbility: ByAbility;
  skillProficiencies: string[];
  expertiseSkills: string[];
  skillBonuses: Record<string, SourcedBonus[]>;
  abilityCheckBonuses: Partial<Record<AbilityId, SourcedBonus[]>>;
  armorProficiencies: string[];
  weaponProficiencies: string[];
  toolProficiencies: string[];
  maxHp: number;
  hitDie: number;
  armorClass: number;
  unarmoredDefenseOptions: ArmorClassFormula[];
  selectedUnarmoredDefenseClassId: string | null;
  carriedWeight: number;
  /** Rótulo ya traducido («Mediano»), no un id. */
  size: string;
  speed: number;
  initiative: number;
  initiativeBonuses: SourcedBonus[];
  advantages: Advantage[];
  scalingDice: { name: string; dice: string }[];
  activeModes: ActiveMode[];
  darkvision: number | null;
  /** Modo de movimiento → pies. Solo los que la ficha tiene. */
  speeds: Record<string, number>;
  senses: Record<string, number>;
  resistances: string[];
  immunities: string[];
  conditionImmunities: string[];
  weaponMasterySlots: number;
  attunementSlots: number;
  attacksPerAction: number;
  attacks: Attack[];
  passives: { name: string; description: string; resourceKey?: string; castingTimes?: string[] }[];
  resources: CharacterResource[];
  companions: JsonObject[];
  innateSpells: InnateSpell[];
  alwaysPreparedSpellIds: string[];
  alwaysPreparedSpellIdsByClass: Record<string, string[]>;
  spellListAdditionIds: string[];
  featureChoiceSlots: JsonObject[];
  itemChoiceSlots: JsonObject[];
  targetChoiceSlots: TargetChoiceSlot[];
  proficiencyChoiceSlots: JsonObject[];
  expertiseChoiceSlots: JsonObject[];
  languages: string[];
  languageChoiceSlots: JsonObject[];
  spellChoiceSlots: JsonObject[];
  spellDamageBonuses: Record<string, { bonus: number; source: string }[]>;
  wildShape: WildShapeSlot | null;
  /** Renombre con las casas; vacío con la regla opcional apagada. */
  renown: HouseRenown[];
  spellcasting: Spellcasting | null;
  spellcastingBlocks: SpellcastingBlock[];
  normalSpellSlotsByLevel: ByLevel;
  pactSlotsByLevel: ByLevel;
  /** Puntaje antes de cualquier bonus: el asignado en la creación. */
  baseAbilityScores: ByAbility;
  abilityChecks: ByAbility;
  savingThrows: ByAbility;
  /** Total mínimo de la prueba, la salvación o la habilidad (Talento Fiable,
   *  Poderío Indómito); solo las que tienen uno. */
  abilityCheckFloors: Partial<ByAbility>;
  savingThrowFloors: Partial<ByAbility>;
  skillFloors: Record<string, number>;
  /** Id de habilidad → modificador total. */
  skillModifiers: Record<string, number>;
  /** Ventajas que valen en toda salvación de cada característica. */
  saveAdvantages: Record<string, Advantage[]>;
  /** Id de habilidad → ventajas; solo las que tienen alguna. */
  skillAdvantages: Record<string, Advantage[]>;
  initiativeAdvantages: Advantage[];
  /** Contra estados o conjuros y salvaciones contra muerte: se listan aparte. */
  conditionalAdvantages: Advantage[];
  passivePerception: number;
  carryingCapacity: number;
  isEncumbered: boolean;
}

/**
 * El catálogo que consume el motor: una lista de JSON por tipo, con las claves
 * de `ContentRepository.fromJsonPacks`. `items` ya trae los objetos mágicos
 * mezclados, como los arma el cargador de directorio.
 */
export interface Catalog {
  races: JsonObject[];
  classes: JsonObject[];
  subclasses: JsonObject[];
  lineages: JsonObject[];
  backgrounds: JsonObject[];
  feats: JsonObject[];
  weapons: JsonObject[];
  armor: JsonObject[];
  items: JsonObject[];
  spells: JsonObject[];
  creatures: JsonObject[];
  trinkets: JsonObject[];
  renown_ranks: JsonObject[];
  dragonmarked_houses: JsonObject[];
  dm_toolbox: JsonObject[];
  services: JsonObject[];
}

/** Un cupo de elección de arma (`TargetChoiceSlot` del motor): el arma de pacto. */
export interface TargetChoiceSlot {
  groupId: string;
  name: string;
  count: number;
  /** Si lo elegido se puede cambiar o soltar. */
  replaceable: boolean;
  eligibleEntryIds: string[];
  creatableWeaponIds: string[];
  chosenEntryIds: string[];
}

/** Una entrada de la mochila resuelta por el motor (`inventory` en
 *  `js/entrypoint.dart`). */
export interface InventoryLine {
  entryId: string;
  itemId: string;
  name: string;
  /** El nombre propio (vacío si no tiene); con él, `name` es ese y
   *  `catalogName` dice qué objeto es. */
  customName: string;
  catalogName: string;
  /** Si admite nombre propio: armas, armaduras y escudos. */
  nameable: boolean;
  /** Una plantilla que pide objeto base y no lo tiene (ver `setItemBase`). */
  needsBase: boolean;
  /** `null`: el id no está en el catálogo (homebrew que no se cargó). */
  kind: 'weapon' | 'armor' | 'item' | null;
  /** Categoría del objeto (`tool`, `pack`…) o `magic`; `null` en armas y
   *  armaduras sin objeto mágico encima. */
  family: string | null;
  /** Libras por unidad. */
  weight: number;
  quantity: number;
  equipped: boolean;
  /** Si lleva casilla de equipar (`InventoryOps.isEquippable`). */
  equippable: boolean;
  /** Unidades por paquete (la munición se cuenta de a 20). */
  bundleSize: number;
  /** La marca de mano secundaria (solo armas ligeras) y de a dos manos (solo
   *  versátiles); `null` donde no aplica. */
  offHand: boolean | null;
  twoHanded: boolean | null;
  attuned: boolean;
  requiresAttunement: boolean;
  magic: boolean;
  /** Precio de catálogo por unidad de `quantity` y el sugerido al vender (la
   *  mitad), en cobre. */
  costCp: number;
  salePriceCp: number;
  charges: number | null;
  maxCharges: number | null;
  note: string;
  /** El texto del objeto; vacío si no tiene (equipo común). */
  description: string;
  homebrew: boolean;
  /** La creó un rasgo (el arma de pacto): al cambiarla sale de la mochila. */
  createdByFeature: boolean;
  /** La creó el Artífice al replicar un plano. */
  replica: boolean;
  /** El contenedor donde va guardada, o `null` si va suelta (también si el
   *  id quedó apuntando a nada: lo resuelve el motor). */
  containerEntryId: string | null;
  /** Si se le pueden guardar objetos adentro. */
  isContainer: boolean;
  /** Un paquete sin abrir (fichas de antes de que se abrieran solos). */
  isPack: boolean;
  /** Lo que trae el paquete; vacío si no es paquete. */
  packContents: { name: string; quantity: number }[];
  /** Solo en contenedores: cuánto lleva. */
  load?: ContainerLoad;
  /** Solo en contenedores: los nombres de lo único que entra (la aljaba,
   *  flechas); vacío si entra cualquier cosa. */
  fits?: string[];
  /** Solo en contenedores: lo de adentro no suma a la carga. */
  contentsWeightless?: boolean;
  /** Solo en contenedores: el paquete del que vino, o `null`. */
  fromPack?: string | null;
  /** Adónde se puede mover (cada contenedor menos el actual); vacío en un
   *  contenedor o en algo equipado, que no se mueven. */
  moveTargets: MoveTarget[];
}

/** Lo que lleva un contenedor (`InventoryOps.containerLoad`): libras o
 *  piezas (`units`). `max` es `null` si no tiene capacidad (un barril). */
export interface ContainerLoad {
  used: number;
  max: number | null;
  units: boolean;
  over: boolean;
}

/** Un destino de «Mover a». */
export interface MoveTarget {
  entryId: string;
  name: string;
  load: ContainerLoad;
  /** Si el objeto entra; si no, `only` dice qué entra («Solo flechas»). */
  allowed: boolean;
  only: string[];
  /** Cuánto le suma al destino cada unidad de `quantity` (libras o piezas). */
  perUnit: number;
}

/** Los planos del Artífice y sus réplicas (`magicItemPlans` en
 *  `js/entrypoint.dart`). */
export interface MagicPlansView {
  groupId: string;
  name: string;
  /** Cuántos planos se eligen y cuántas réplicas pueden estar activas. */
  count: number;
  maxActive: number;
  options: {
    id: string;
    name: string;
    rarity: string;
    requiresAttunement: boolean;
    /** `weapon`, `armor`, `shield` o `null`: si pide objeto base al replicar. */
    baseItemKind: 'weapon' | 'armor' | 'shield' | null;
  }[];
  /** Lo guardado, incluido lo que ya no está entre las opciones. */
  chosen: { id: string; name: string }[];
  replicas: { itemId: string; entryId: string; name: string; baseName: string | null }[];
}

/** El JSON de `Character` (ver `Character.toJson` en el motor). */
export type CharacterJson = JsonObject;

/** `WildShapeSlot.toJson`: el cupo de formas de Forma Salvaje. Las bestias son
 *  `Creature.toJson`; la pantalla solo lee el `id` y el `name`, y el perfil
 *  completo sale del catálogo. */
export interface WildShapeSlot {
  /** Cuántas formas puede tener anotadas. */
  count: number;
  /** Bestias elegibles, ordenadas por nombre. */
  options: WildShapeBeast[];
  /** Las anotadas que todavía califican. */
  chosen: WildShapeBeast[];
  canCast: boolean;
  /** PG temporales al transformarse, o null para los de la regla base. */
  tempHpOnEnter: number | null;
  armorClassFloor: number | null;
  damageTypeOptions: string[];
  savingThrowBonuses: ByAbility;
}

export type WildShapeBeast = JsonObject & { id: string; name: string };

/** El estilo de una ficha (`Character.sheetStyle`), que elige su dueño. Lo
 *  que falta vale lo de fábrica. */
export interface SheetStyle {
  ornaments?: boolean;
  tl?: SheetStyleCorner;
  br?: SheetStyleCorner;
}
export interface SheetStyleCorner {
  classId?: string | null;
  color?: string | null;
}

/**
 * Los campos del personaje que una pantalla lee **tal cual**, sin pasar por el
 * motor: identidad, lo que eligió el jugador y el estado de la mesa (PG
 * actuales, usos y espacios gastados, condiciones), que no son un resultado de
 * reglas. Todo número derivado sale de [ComputedSheet]. Se lee del personaje
 * **ya migrado** (`migrateCharacter`), así los campos tienen la forma actual
 * aunque la ficha venga de un esquema viejo.
 */
export interface CharacterFields {
  id: string;
  name: string;
  raceId: string;
  classId: string;
  backgroundId: string;
  subclassId?: string | null;
  /** Clase → subclase elegida en ella. */
  subclassIds?: Record<string, string>;
  /** `CharacterAlignment.name` (`lawfulGood`…), o ausente. */
  alignment?: string | null;
  personalityTrait?: string;
  /** Id del catálogo de armaduras, no de una entrada del inventario. */
  equippedArmorId?: string | null;
  shieldEquipped?: boolean;
  /** Los puntajes base que eligió el jugador, sin bonos: los edita
   *  «Ajustar características». El total sale de [ComputedSheet]. */
  assignedScores?: Partial<Record<AbilityId, number>>;
  /** Claves del almacén de retratos; el primero es el que se muestra. */
  portraitPaths?: string[];
  /** Prompt con que se generó cada retrato: clave → texto. */
  portraitPrompts?: Record<string, string>;
  /** Encuadre circular de cada retrato en el medallón: clave → `[x, y, s]`
   *  (centro como fracción del ancho y el alto, diámetro como fracción del lado
   *  más corto). Sin entrada, el medallón centra la imagen. */
  portraitFrames?: Record<string, number[]>;
  /** El estilo de la ficha (adornos y, por esquina, clase y color). Lo que
   *  falta vale lo de fábrica; `color` es una clave de la paleta. */
  sheetStyle?: SheetStyle;
  cantripIds?: string[];
  spellIds?: string[];
  /** Clase → trucos y conjuros elegidos con ella. */
  classCantripIds?: Record<string, string[]>;
  classSpellIds?: Record<string, string[]>;
  combat?: {
    currentHp?: number;
    tempHp?: number;
    deathSuccesses?: number;
    deathFailures?: number;
    /** Estable a 0 PG tras tres éxitos: ya no tira. */
    stable?: boolean;
    /** Clave del recurso (`CharacterResource.key`) → usos gastados. */
    resourceUsage?: Record<string, number>;
    /** Nivel (como texto) → espacios gastados. */
    spellSlotsUsed?: Record<string, number>;
    pactSlotsUsed?: Record<string, number>;
    /** Tamaño del dado (como texto) → dados gastados. */
    hitDiceUsed?: Record<string, number>;
    conditions?: string[];
    exhaustion?: number;
    heroicInspiration?: boolean;
    /** El dado de Inspiración Bárdica que recibió (6, 8, 10 o 12). */
    bardicInspirationDie?: number | null;
    /** Las CD de las salvaciones de CON por concentración que debe, en orden. */
    concentrationSaves?: number[];
    concentratingOn?: string | null;
    /** `CompanionInstance.toJson`: lo que se va con la concentración. */
    companions?: { creatureId: string; concentration?: boolean }[];
    /** La bestia en que está transformado, o null. */
    wildShapeCreatureId?: string | null;
  };
  /** Ids de las bestias anotadas para Forma Salvaje, también las que dejaron
   *  de calificar (el motor las conserva hasta que se sacan). */
  wildShapeForms?: string[];
  /** Denominación (`cp`, `sp`, `ep`, `gp`, `pp`) → cantidad. */
  coins?: Record<string, number>;
  /** El trasfondo, en el Markdown chico que usa la mesa. */
  background?: string;
  diary?: DiaryEntry[];
}

/** Una entrada del Diario (`DiaryEntry.toJson`). */
export interface DiaryEntry {
  entryId: string;
  title: string;
  /** Solo la prosa (Markdown). Una entrada combina texto, imagen y enlace. */
  body?: string;
  /** Clave del almacén de retratos (`<personaje>/<archivo>`). */
  imageKey?: string | null;
  /** El enlace y el nombre con que se muestra; ambos opcionales. */
  url?: string | null;
  linkLabel?: string | null;
  createdAt?: string | null;
  updatedAt?: string | null;
}

/** Una criatura del Bestiario tal como la deriva el motor (`bestiary` en
 *  `js/entrypoint.dart`): lo que no se puede leer del catálogo sin repetir una
 *  regla. El resto del perfil se lee del catálogo, por `id`. */
export interface BestiaryRow {
  id: string;
  /** La línea de tipo, tamaño y alineamiento, en el idioma activo. */
  kind: string;
  /** Id del tipo (`beast`), o `null` si no se deduce. */
  type: string | null;
  typeLabel: string | null;
  /** El desafío como número (para ordenar y filtrar) y como se imprime. */
  cr: number | null;
  crText: string | null;
  /** Modificador de iniciativa, con la competencia del perfil si la trae. */
  initiative: number;
  passivePerception: number | null;
  /** Por cada acción, en orden: si su alcance es cuerpo a cuerpo. */
  meleeReach: boolean[];
}

/** Un compañero que la ficha puede invocar (`companionsView` del motor). */
export interface CompanionOptionView {
  id: string;
  name: string;
  source: string;
  maxActive: number;
  spellId: string | null;
  minSpellLevel: number;
  /** Invocarlo se paga con un espacio o con `free` (el Corcel, que escala, o el
   *  Compañero Salvaje, que cobra sin escalar). */
  paid: boolean;
  /** El conjuro que lo invoca pide concentración. */
  concentrates: boolean;
  forms: { id: string; name: string; kind: string }[];
  /** Lo que paga sin espacio: el uso gratis del conjuro o la Forma Salvaje. */
  free: { name: string; left: number; max: number } | null;
  /** Los espacios libres que alcanzan; vacío si no cobra. */
  slots: { level: number; pact: boolean; max: number; used: number }[];
  /** La forma que se va si se invoca otro más, o `null` si hay lugar. */
  going: string | null;
}

/** Un compañero en juego. `profile` y `row` son `null` si `gone`. Se pasan por
 *  `asProfile` para pintarlos con `CreatureProfile`. */
export interface CompanionInstanceView {
  /** Su lugar en `combat.companions`: lo que piden las acciones. */
  index: number;
  optionId: string;
  optionName: string;
  creatureId: string;
  name: string;
  spellLevel: number;
  concentration: boolean;
  currentHp: number;
  tempHp: number;
  conditions: string[];
  /** La forma ya no está en el catálogo. */
  gone: boolean;
  maxHp: number | null;
  armorClass: number | null;
  profile: JsonObject | null;
  row: BestiaryRow | null;
}

/** Lo que el motor lee de los compañeros de una ficha (`companionsView`). */
export interface CompanionsView {
  options: CompanionOptionView[];
  instances: CompanionInstanceView[];
  /** Sin opción que los sostenga (se sacó el conjuro). */
  orphans: { index: number; name: string }[];
}

/** Lo que el motor deriva de un PNJ (`npcs` de `js/entrypoint.dart`): el
 *  documento migrado y sus números de combate, para que la pantalla no repita
 *  ninguna regla (resolver la fórmula de PG, compilar su ficha). */
export interface NpcView {
  /** El `Npc` migrado al esquema actual. */
  npc: NpcJson;
  /** El estado en la campaña (`alive` si no se pidió desde una). */
  status: 'alive' | 'dead' | 'unknown';
  maxHp: number;
  armorClass: string | null;
  /** Los PG guardados en la campaña, solo si sigue vivo y herido. */
  hurt: { current: number; max: number } | null;
  /** La criatura de la que salió el bloque, en el idioma activo. */
  baseName: string | null;
  /** Especie y clases de su ficha de personaje, si la tiene. */
  species: string | null;
  classes: { name: string; level: number }[];
  block: {
    ac: string;
    hp: string;
    crText: string | null;
    actions: { name: string; attackBonus: string | null; damage: string | null }[];
  } | null;
  sheet: { armorClass: number; maxHp: number; initiative: number; passivePerception: number } | null;
}

/** El documento `Npc.toJson`. Solo se tipa lo que se lee. */
export interface NpcJson extends JsonObject {
  id: string;
  name: string;
  /** `none`, `block` o `character`. */
  sheetKind: string;
  characterId?: string;
  block?: JsonObject;
  speech?: string;
  background?: string;
  tags?: string[];
  notes?: DiaryEntry[];
  appearance?: string;
  portraitPaths?: string[];
  portraitPrompts?: Record<string, string>;
  portraitFrames?: Record<string, number[]>;
}

/** Un combatiente tal como lo guarda el encuentro (`Combatant.toJson`). Los
 *  PG de un jugador **no** están: viven en su ficha. */
export interface CombatantJson extends JsonObject {
  id: string;
  /** `player`, `monster` o `npc`. */
  kind: string;
  name: string;
  initiative: number;
  /** `ally`, `enemy` o `neutral`. */
  side: string;
  memberId?: string;
  creatureId?: string;
  npcId?: string;
  currentHp?: number;
  maxHp?: number;
  tags?: string[];
  /** `advantage` o `disadvantage`; ausente es sin marca. */
  advantage?: string;
  /** PG temporales (no los de un jugador: esos viven en su ficha). */
  tempHp?: number;
  /** Bono temporal a la CA. */
  acBonus?: number;
  legendaryActionsSpent?: number;
  legendaryResistancesSpent?: number;
}

/** Lo que el motor deriva del combate abierto (`encounter` de
 *  `js/entrypoint.dart`). */
export interface EncounterView {
  /** El `Encounter` migrado al esquema actual. */
  encounter: { id: string; round: number; turnIndex: number; stage: string; combatants: CombatantJson[]; scenarioId?: string | null };
  /** Mientras se arma no hay ronda ni turno. */
  preparing: boolean;
  /** De quién es el turno (salta a los caídos), o `null`. */
  currentId: string | null;
  currentIndex: number;
  standing: { allies: number; alliesUp: number; enemies: number; enemiesUp: number; neutrals: number };
  /** Una por combatiente, en el mismo orden. */
  rows: { id: string; down: boolean; bloodied: boolean; hp: { current: number; max: number } | null; temp: number }[];
}

/** Lo que la planilla del combate y la banda de dificultad muestran, ya
 *  resuelto (`encounterDetails`). */
export interface EncounterDetails {
  /** Una por combatiente, en el mismo orden. */
  rows: {
    id: string;
    legendaryActions: number;
    legendaryResistances: number;
    /** Con qué pega un monstruo (o su tipo); `null` si no es un monstruo. */
    monsterLine: string | null;
    /** PX que suma a la cuenta; `null` para neutrales y quien no tiene VD. */
    xp: number | null;
    /** La CA tal como la imprime el perfil. */
    ac: string | null;
    /** La CA con el bono temporal, solo si `ac` empieza con un número. */
    acTotal: number | null;
    /** Un jugador y un PNJ sin estadísticas tienen el bando fijo. */
    canChangeSide: boolean;
  }[];
  difficulty: {
    lowBudget: number;
    moderateBudget: number;
    highBudget: number;
    enemyXp: number;
    allyXp: number;
    netXp: number;
    remainingXp: number;
    /** `low`, `moderate`, `high`, `extreme` o `null` sin con qué calcular. */
    tier: string | null;
    characters: number;
    lowestLevel: number;
    highestLevel: number;
    enemies: number;
    enemyCharacters: number;
    uncountedEnemies: number;
    powerfulCr: number | null;
    manyCreatures: boolean;
  };
}

/** Una fila de rasgo de `CreatureForm`. `uid` lo suma el cliente para dar clave
 *  estable a la fila; el motor lo ignora. */
export interface CreatureFormTrait {
  uid?: string;
  name: string;
  description: string;
}

export interface CreatureFormAction {
  uid?: string;
  /** Índice de la acción en la criatura original, o `null` si es nueva. */
  from: number | null;
  name: string;
  description: string;
  attackBonus: string;
  reach: string;
  damage: string;
  damageType: string;
  kind: string;
}

/** El bloque de una criatura como texto de formulario (`CreatureDraft.formOf`). */
export interface CreatureForm {
  name: string;
  type: string;
  size: string;
  speed: string;
  ac: string;
  hp: string;
  hitDice: string;
  cr: string;
  initiative: string;
  passive: string;
  legendary: string;
  senses: string;
  languages: string;
  defenses: string;
  abilities: Record<AbilityKey, string>;
  traits: CreatureFormTrait[];
  actions: CreatureFormAction[];
}

export type AbilityKey = 'str' | 'dex' | 'con' | 'int' | 'wis' | 'cha';

/** Los desplegables del editor de bloques (`creatureFormOptions`). */
export interface CreatureFormOptions {
  types: { id: string; label: string }[];
  sizes: { id: string; label: string }[];
  kinds: { id: string; label: string }[];
  damageTypes: { id: string; label: string }[];
}

/** Lo que el editor de efectos sabe de un campo de un tipo de efecto
 *  (`EffectDraft.kinds`). `options` sale del catálogo fusionado; en `spellUse`
 *  y en la opción `any` de `feat` el rótulo es el id y lo pone el cliente. */
export interface EffectFieldInfo {
  id:
    | 'ability'
    | 'castAbility'
    | 'amount'
    | 'addProficiency'
    | 'skill'
    | 'weapon'
    | 'armor'
    | 'tool'
    | 'language'
    | 'damageType'
    | 'condition'
    | 'spell'
    | 'spellUse'
    | 'feat'
    | 'traitName'
    | 'traitDescription';
  default: string | number | boolean;
  options?: { id: string; label: string }[];
}

/** Un tipo de efecto que el editor ofrece, en el orden del motor. */
export interface EffectKindInfo {
  id: string;
  start: number;
  /** Qué es el número; el rótulo lo pone el cliente. */
  unit: 'feet' | 'rangeFeet' | 'value';
  fields: EffectFieldInfo[];
}

/** El resultado de armar un efecto: el efecto, o el campo que falta. */
export type EffectBuild = { ok: true; effect: JsonObject } | { ok: false; field: string; error: string };

/** Las partes de un efecto con lo que nombra ya resuelto (`effectParts`). La
 *  frase la arma cada cliente. `type` es el del JSON del efecto. */
export interface EffectParts {
  type: string;
  name?: string;
  ability?: string;
  fromAbility?: string | null;
  amount?: number;
  score?: number;
  feet?: number;
  range?: number;
  count?: number;
  extra?: number;
  addProficiency?: boolean;
  use?: string;
  choice?: boolean;
}

/** Una dote como texto de formulario (`FeatDraft.formOf`). Los efectos viajan
 *  como su JSON: el editor los arma y los quita, pero no los abre. */
export interface FeatForm {
  name: string;
  category: string;
  description: string;
  repeatable: boolean;
  effects: JsonObject[];
  hasPrerequisite: boolean;
}

/** Una especie como texto de formulario (`RaceDraft.formOf`): los números van
 *  como texto para poder escribirlos a medias. */
export interface RaceForm {
  name: string;
  creatureType: string;
  size: string;
  speed: string;
  tagline: string;
  description: string;
  skillChoiceCount: string;
  skillChoiceFrom: string[];
  sizeOptions: string[];
  effects: JsonObject[];
}

/** Un trasfondo como texto de formulario (`BackgroundDraft.formOf`).
 *  `hasStartingEquipment` no se edita: solo avisa que se conserva. */
export interface BackgroundForm {
  name: string;
  abilityOptions: string[];
  originFeatId: string;
  skillProficiencies: string[];
  toolProficiencies: string[];
  tagline: string;
  description: string;
  effects: JsonObject[];
  hasStartingEquipment: boolean;
}

/** Los textos de regla del glosario del motor que explican los formularios del
 *  Homebrew (`homebrewRules`), en el idioma activo. Los `Record` van por id. */
export interface HomebrewRules {
  damageTypeRule: string;
  damageTypes: Record<string, { label: string; description: string }>;
  weaponCategory: Record<string, string>;
  weaponRange: string;
  weaponMasteryRule: string;
  weaponMasteries: Record<string, { name: string; description: string }>;
  weaponProperties: Record<string, { name: string; description: string }>;
  armorCategory: Record<string, string>;
  armorTraining: string;
  armorBaseAc: string;
  shieldBaseAc: string;
  armorAddDex: string;
  armorMaxDex: string;
  armorStrength: string;
  armorStealth: string;
  spellCantrip: string;
  /** El texto de los niveles 1 a 9, en ese orden. */
  spellLevel: string[];
  spellSchool: Record<string, string>;
  spellSchoolNote: string;
  spellCastingTime: Record<string, string>;
  spellLongCasting: string;
  spellComponent: Record<string, string>;
  spellConcentration: string;
  spellRitual: string;
  spellClasses: string;
  featCategory: Record<string, string>;
  featRepeatable: string;
  raceCreatureType: string;
  raceSize: Record<string, string>;
  size: string;
  raceSpeed: string;
  raceSkillCount: string;
  raceSkillFrom: string;
  raceSizeOptions: string;
  skillProficiency: string;
  toolProficiency: string;
  backgroundAbilities: string;
  backgroundOriginFeat: string;
  itemCategory: Record<string, string>;
  itemCategoryNote: string;
  itemMundane: string;
  itemRarity: string;
  itemAttunement: string;
  itemAcBonus: string;
  itemResistance: string;
  itemBase: string;
  itemMagicBonus: string;
  creatureType: string;
  creatureBeastNote: string;
  creatureSize: Record<string, string>;
  creatureCr: string;
  creatureAttackBonus: string;
  creatureActionKind: Record<string, string>;
}

/** Las opciones cerradas de los formularios de especie y trasfondo
 *  (`homebrewFormOptions`), con su rótulo en el idioma activo. */
export interface HomebrewFormOptions {
  sizes: { id: string; label: string }[];
  skills: { id: string; label: string }[];
  tools: { id: string; label: string }[];
  abilities: { id: string; label: string }[];
  originFeats: { id: string; name: string }[];
  weaponCategories: { id: string; label: string }[];
  armorCategories: { id: string; label: string }[];
  weaponProperties: { id: string; label: string }[];
  masteries: { id: string; label: string }[];
  damageTypes: { id: string; label: string }[];
  /** Las familias de objeto que se ofrecen (sin `magic`: eso lo hace la rareza). */
  itemCategories: { id: string; label: string }[];
  /** De la más común a la más rara; «Mundano» no está, lo antepone el cliente. */
  rarities: { id: string; label: string }[];
  /** Arma, armadura y escudo; «Ninguno» lo pone el cliente. */
  baseItemKinds: { id: string; label: string }[];
  /** Truco y Nivel 1…9; el id es el nivel como texto. */
  spellLevels: { id: string; label: string }[];
  /** Las escuelas, por su nombre guardado (en español); «Sin escuela» lo antepone el cliente. */
  spellSchools: { id: string; label: string }[];
  /** Los tiempos de lanzamiento del catálogo, sin reacciones con disparador. */
  castingTimes: { id: string; label: string }[];
  /** Las nueve clases lanzadoras, con su nombre del catálogo. */
  spellClasses: { id: string; label: string }[];
  /** V, S y M, con su nombre. */
  spellComponents: { id: string; label: string }[];
}

/** Un conjuro como texto de formulario (`SpellDraft.formOf`). Los componentes
 *  se guardan como una línea («V, S, M (ceniza)»): acá van separados en letras
 *  (en el orden V, S, M) y material, y el motor los vuelve a armar. */
export interface SpellForm {
  name: string;
  /** `'0'` a `'9'`. */
  level: string;
  /** `''` es «sin escuela». */
  school: string;
  castingTime: string;
  range: string;
  duration: string;
  components: string[];
  material: string;
  concentration: boolean;
  ritual: boolean;
  classes: string[];
  description: string;
  /** `''` es «sin mejora»: no se guarda. */
  higherLevel: string;
}

/** Un objeto como texto de formulario (`ItemDraft.formOf`). Los efectos van en
 *  tres partes —bonificador a la CA, resistencias y el resto— y el motor los
 *  junta al armar el objeto. `hasCharges` no se edita: solo avisa que se
 *  conservan. */
export interface ItemForm {
  name: string;
  category: string;
  weight: string;
  costCp: string;
  description: string;
  /** `''` es «mundano». */
  rarity: string;
  requiresAttunement: boolean;
  acBonus: string;
  resistances: string[];
  otherEffects: JsonObject[];
  /** `'none'` es «sin objeto base». */
  baseItemKind: string;
  magicBonus: string;
  eligibleBaseItemIds: string[];
  hasCharges: boolean;
}

/** Un arma como texto de formulario (`WeaponDraft.formOf`): los números van
 *  como texto para poder escribirlos a medias. */
export interface WeaponForm {
  name: string;
  category: string;
  damageDice: string;
  damageType: string;
  properties: string[];
  versatileDice: string;
  rangeNormal: string;
  rangeLong: string;
  /** `''` es «sin maestría». */
  mastery: string;
  magicBonus: string;
  weight: string;
  costCp: string;
  description: string;
}

/** Una armadura como texto de formulario (`ArmorDraft.formOf`). */
export interface ArmorForm {
  name: string;
  category: string;
  baseAc: string;
  addDexMod: boolean;
  /** `''` es «sin tope». */
  maxDexBonus: string;
  strengthRequirement: string;
  stealthDisadvantage: boolean;
  weight: string;
  costCp: string;
  description: string;
}

/** La CA que la ficha da con una Destreza de ejemplo (`ArmorDraft.acExamples`). */
export interface ArmorAcExample {
  dex: number;
  ac: number;
}

/** Una pregunta del Quiz (`QuizQuestion.toJson` del motor). La UI arma el
 *  enunciado según `kind`; las opciones y la correcta vienen del catálogo. */
export type QuizKind =
  | 'classFeatureByText'
  | 'classFeatureLevel'
  | 'hitDie'
  | 'savingThrows'
  | 'armorTraining'
  | 'classSkillChoice'
  | 'speciesTraitByText'
  | 'backgroundSkills'
  | 'backgroundFeat'
  | 'backgroundAbilities'
  | 'backgroundTool'
  | 'spellCastingTime'
  | 'spellRange'
  | 'spellMoveDistance'
  | 'spellSchool'
  | 'spellLevel'
  | 'spellDuration'
  | 'spellFlag'
  | 'classSpellList'
  | 'condition'
  | 'skillAbility'
  | 'masteryByText'
  | 'weaponMastery'
  | 'propertyByText'
  | 'weaponDamage'
  | 'armorAc'
  | 'armorCategory';

export interface QuizQuestion {
  kind: QuizKind;
  /** Identidad estable entre idiomas: la misma semilla elige las mismas claves. */
  key: string;
  topic: 'class' | 'species' | 'background' | 'spells' | 'equipment' | 'rules';
  subject: string | null;
  subjectId: string | null;
  level: number | null;
  quote: string | null;
  /** Rótulos distintos, ya en el idioma del catálogo. Cuatro, o tres si no hay un cuarto honesto. */
  options: string[];
  /** Identidad de cada opción, en el mismo orden. No cambia con el idioma. */
  optionIds: string[];
  /** Índice de la correcta en `options`. */
  answer: number;
  /** Fila de progresión: el `subject` es el rasgo sin el paréntesis y la UI
   *  elige la plantilla según `kind`. Ausente la primera vez que se obtiene. */
  progress?: QuizProgress | null;
}

/** Contador que el motor saca del paréntesis de una progresión. `dice` solo
 *  viene en `dice` («2d10»). */
export interface QuizProgress {
  kind: 'known' | 'uses' | 'forms' | 'feet' | 'weapons' | 'spellLevel' | 'dice' | 'extraSkills';
  n: number;
  dice?: string | null;
}

/** Una tarjeta del repaso (`QuizCardState` del motor). La caja no se muestra. */
export interface QuizCardState {
  box: number;
  lastRound: number;
  correct: number;
  wrong: number;
}

/** Lo que queda en el dispositivo entre rondas (`QuizHistory` del motor). */
export interface QuizHistory {
  version: number;
  round: number;
  cards: Record<string, QuizCardState>;
}

/** Una respuesta ya cerrada (`QuizAnswer` del motor). `cardId` es `key`. */
export interface QuizAnswer {
  cardId: string;
  correct: boolean;
}
