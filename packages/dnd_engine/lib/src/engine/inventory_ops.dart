import 'dart:math';

import '../data/content_repository.dart';
import 'dice.dart';
import '../domain/character.dart';
import 'coin_ops.dart';
import '../domain/content.dart';
import '../domain/computed_sheet.dart' show ItemChoiceSlot;
import '../domain/content_language.dart';

/// Operaciones sobre la mochila. Puras: no mutan, devuelven una ficha nueva.
///
/// Existen porque "¿este objeto está equipado?" tiene dos respuestas posibles
/// según de qué catálogo salga el id, y esa decisión no puede estar repetida en
/// la ficha, el compilador y la validación: en cuanto una de las tres se
/// desincronice, el jugador ve una casilla tildada que no le está sumando la CA.
const shieldItemId = 'shield';

/// Valor de `Item.rechargeAmount` para los objetos que recuperan todas sus
/// cargas de una vez en vez de tirar una fórmula (los Anteojos de
/// encantamiento). Es palabra y no un booleano aparte porque el campo ya es
/// texto y así el JSON del catálogo se lee como el manual.
const todasLasCargas = 'todas';

int artificerReplicasAtLevel(int level) => switch (level) {
      < 2 => 0,
      < 6 => 2,
      < 10 => 3,
      < 14 => 4,
      < 18 => 5,
      _ => 6,
    };

class ResolvedInventoryEntry {
  final InventoryEntry entry;
  final Item? item;
  final Weapon? weapon;
  final Armor? armor;

  const ResolvedInventoryEntry({
    required this.entry,
    this.item,
    this.weapon,
    this.armor,
  });

  int get magicBonus => item?.magicBonus ?? 0;
  double get weight => weapon?.weight ?? armor?.weight ?? item?.weight ?? 0;
  int get costCp =>
      (item?.costCp ?? 0) + (weapon?.costCp ?? armor?.costCp ?? 0);

  /// Como se muestra: el nombre propio si lo tiene.
  String get name => entry.customName.isEmpty ? catalogName : entry.customName;

  /// Qué es, según el catálogo, tenga o no nombre propio.
  String get catalogName {
    if (item == null) return weapon?.name ?? armor?.name ?? entry.itemId;
    final base = weapon?.name ?? armor?.name;
    return base == null ? item!.name : '${item!.name} ($base)';
  }
}

/// Una unidad de arma en la mano. Ver [InventoryOps.wielded].
typedef WieldedWeapon = ({
  ResolvedInventoryEntry resolved,
  Weapon weapon,
  bool offHand,
});

class InventoryOps {
  static String _effectTargetOrigin(String groupId) => 'effect-target:$groupId';

  static String _uniqueEntryId(Character c, String itemId) =>
      _freeEntryId(c.inventory, itemId);

  static String _freeEntryId(List<InventoryEntry> inventory, String itemId) {
    var suffix = inventory.length;
    var candidate = 'entry-$suffix-$itemId';
    final used = inventory.map((e) => e.entryId).toSet();
    while (used.contains(candidate)) {
      suffix++;
      candidate = 'entry-$suffix-$itemId';
    }
    return candidate;
  }

  /// Si la entrada cuenta como equipada.
  ///
  static bool isEquipped(
    Character c,
    InventoryEntry entry,
    ContentRepository repo,
  ) {
    return entry.equipped;
  }

  /// Las armas en la mano, una por unidad empuñada y en el orden del
  /// inventario. Un montón equipado es un arma en la mano y el resto a mano;
  /// la excepción son las Ligeras, que se llevan de a dos (dos dagas), y más de
  /// dos no entran en las manos.
  ///
  /// [Character.weaponOffHand] marca un **arma** y no una unidad, así que acá
  /// se resuelve a cuál: solo la última unidad de esa arma va a la secundaria.
  /// Si marcara todas, dos dagas eran dos dagas en la secundaria y ninguna en
  /// la principal — el combate con dos armas más común no se podía armar.
  static List<WieldedWeapon> wielded(Character c, ContentRepository repo) {
    final units = <(ResolvedInventoryEntry, Weapon)>[];
    for (final entry in c.inventory.where((e) => e.equipped)) {
      final resolved = resolve(entry, repo);
      final w = resolved.weapon;
      if (w == null) continue;
      final inHand = w.isLight ? min(entry.quantity, 2) : 1;
      for (var i = 0; i < inHand; i++) {
        units.add((resolved, w));
      }
    }
    return [
      for (final (i, (resolved, weapon)) in units.indexed)
        (
          resolved: resolved,
          weapon: weapon,
          offHand: (c.weaponOffHand[weapon.id] ?? false) &&
              !units.skip(i + 1).any((later) => later.$2.id == weapon.id),
        ),
    ];
  }

  static ResolvedInventoryEntry resolve(
    InventoryEntry entry,
    ContentRepository repo,
  ) {
    final item = repo.item(entry.itemId);
    final baseId = entry.baseItemId;
    return ResolvedInventoryEntry(
      entry: entry,
      item: item,
      weapon: repo.weapon(baseId ?? (item == null ? entry.itemId : '')),
      armor: repo.armorPiece(baseId ?? (item == null ? entry.itemId : '')),
    );
  }

  /// Equipa o desequipa [itemId], escribiendo en el campo que corresponda.
  ///
  /// Una armadura desplaza a la anterior porque solo se puede llevar una
  /// puesta; las armas se acumulan porque la ficha lista todas las que tenés a
  /// mano, no solo la que estás blandiendo.
  static Character setEquipped(
    Character c,
    String itemId,
    bool value,
    ContentRepository repo,
  ) {
    final targetIndex = c.inventory.indexWhere(
      (e) => e.entryId == itemId || e.itemId == itemId,
    );
    if (targetIndex < 0) return c;
    final target = resolve(c.inventory[targetIndex], repo);
    final inventory = [
      for (final (index, e) in c.inventory.indexed)
        if (index == targetIndex)
          // Lo que se lleva puesto no está guardado en ningún lado.
          e.copyWith(
            equipped: value,
            containerEntryId: value ? null : e.containerEntryId,
          )
        else if (value &&
            target.armor != null &&
            resolve(e, repo).armor != null &&
            resolve(e, repo).armor!.isShield == target.armor!.isShield)
          e.copyWith(equipped: false)
        else
          e,
    ];
    if (target.armor?.isShield == true) {
      return c.copyWith(inventory: inventory, shieldEquipped: value);
    }
    if (target.armor != null) {
      return c.copyWith(
        inventory: inventory,
        equippedArmorId:
            value && target.item == null ? target.entry.itemId : null,
      );
    }
    if (target.weapon != null) {
      final legacy = [...c.equippedWeaponIds]..remove(target.entry.itemId);
      if (value && target.item == null) legacy.add(target.entry.itemId);
      return c.copyWith(inventory: inventory, equippedWeaponIds: legacy);
    }
    return c.copyWith(inventory: inventory);
  }

  /// Si [e] tiene sentido equiparse: un arma, una armadura, o un objeto que
  /// hace algo puesto (efectos o magia). El resto —una cuerda, raciones— no
  /// lleva casilla.
  static bool isEquippable(InventoryEntry e, ContentRepository repo) {
    if (repo.catalogEntry(e.itemId) == null) return false;
    final resolved = resolve(e, repo);
    final item = resolved.item;
    return resolved.weapon != null ||
        resolved.armor != null ||
        (item != null && (item.effects.isNotEmpty || item.isMagic));
  }

  /// Cambia una línea por lo que devuelva [change]. Lo comparten la ficha de
  /// Flutter y `SheetActions`, así las dos editan la misma lista.
  static Character updateEntry(
    Character c,
    String entryId,
    InventoryEntry Function(InventoryEntry) change,
  ) =>
      c.copyWith(
        inventory: [
          for (final e in c.inventory) e.entryId == entryId ? change(e) : e,
        ],
      );

  /// Si [e] puede llevar nombre propio: armas, armaduras y escudos, también
  /// la plantilla mágica a la que le falta la base.
  static bool isNameable(InventoryEntry e, ContentRepository repo) {
    final resolved = resolve(e, repo);
    return resolved.weapon != null ||
        resolved.armor != null ||
        resolved.item?.baseItemKind != null;
  }

  /// Le pone nombre propio a la línea, o se lo quita con un texto vacío.
  ///
  /// De un montón se nombra un solo ejemplar: conserva el `entryId`, que es el
  /// que miran los vínculos (arma de pacto), y el resto pasa a otra línea. Ese
  /// resto queda sin sintonizar —la sintonía era una— y equipado solo si ya
  /// estaba en la otra mano: dos armas ligeras. Con cualquier otro montón,
  /// dejarlo equipado sumaría un arma en la mano o una segunda armadura.
  ///
  /// ponytail: de tres ligeras o más, las que sobran se desequipan todas y el
  /// jugador vuelve a equipar; la salida es partir el montón en tres líneas.
  static Character rename(
    Character c,
    String entryId,
    String raw,
    ContentRepository repo,
  ) {
    final index = c.inventory.indexWhere((e) => e.entryId == entryId);
    if (index < 0 || !isNameable(c.inventory[index], repo)) return c;
    final entry = c.inventory[index];
    final name = InventoryEntry.cleanCustomName(raw);
    if (name == entry.customName) return c;
    final split = name.isNotEmpty && entry.quantity > 1;
    return c.copyWith(
      inventory: [
        for (final (i, e) in c.inventory.indexed)
          if (i != index)
            e
          else ...[
            e.copyWith(customName: name, quantity: split ? 1 : null),
            if (split)
              e.copyWith(
                entryId: _uniqueEntryId(c, e.itemId),
                quantity: e.quantity - 1,
                attuned: false,
                equipped: e.equipped &&
                    e.quantity == 2 &&
                    resolve(e, repo).weapon?.isLight == true,
              ),
          ],
      ],
    );
  }

  /// Anota las cargas de una línea, entre 0 y el máximo del catálogo. Con
  /// máximo 0 el objeto se tiró al aparecer («1d8 + 1 cargas») y no hay techo
  /// que imponer: quien sabe cuántas tiene es la mesa.
  static Character setCharges(
    Character c,
    String entryId,
    int value,
    ContentRepository repo,
  ) =>
      updateEntry(c, entryId, (e) {
        final max = repo.item(e.itemId)?.maxCharges;
        if (max == null) return e;
        final floor = value < 0 ? 0 : value;
        return e.copyWith(charges: max > 0 && floor > max ? max : floor);
      });

  /// Marca o desmarca el arma de [entryId] para la mano secundaria. Solo se
  /// empuña un arma ahí: marcar una desmarca la otra. La marca va por el arma
  /// de base y no por el objeto, que es lo que lee el motor: con el id del
  /// objeto, una daga +1 se marcaba sin efecto.
  static Character toggleOffHand(
    Character c,
    String entryId,
    ContentRepository repo,
  ) {
    final id = _weaponIdOf(c, entryId, repo);
    if (id == null) return c;
    final on = c.weaponOffHand[id] ?? false;
    return c.copyWith(weaponOffHand: on ? const {} : {id: true});
  }

  /// Alterna empuñar a dos manos el arma versátil de [entryId] (por el arma
  /// de base, como [toggleOffHand]).
  static Character toggleTwoHanded(
    Character c,
    String entryId,
    ContentRepository repo,
  ) {
    final id = _weaponIdOf(c, entryId, repo);
    if (id == null) return c;
    final on = c.weaponTwoHanded[id] ?? false;
    return c.copyWith(weaponTwoHanded: {...c.weaponTwoHanded, id: !on});
  }

  static String? _weaponIdOf(
    Character c,
    String entryId,
    ContentRepository repo,
  ) {
    final entry = c.inventory.where((e) => e.entryId == entryId).firstOrNull;
    return entry == null ? null : resolve(entry, repo).weapon?.id;
  }

  /// Suma [quantity] unidades de [itemId], juntándolas con la línea que ya
  /// exista. Una segunda línea del mismo objeto haría que la ficha mostrara
  /// "Antorcha 3" y "Antorcha 5" sin que ninguna de las dos sea el total.
  ///
  /// Solo apila con una línea suelta: lo que entra llega a la mano, no adentro
  /// de la mochila de nadie (ver [moveTo]).
  static Character add(
    Character c,
    String itemId, {
    int quantity = 1,
    String? baseItemId,
    String? origin,
  }) =>
      c.copyWith(
        inventory: _added(
          c.inventory,
          itemId,
          quantity: quantity,
          baseItemId: baseItemId,
          origin: origin,
        ),
      );

  static List<InventoryEntry> _added(
    List<InventoryEntry> inventory,
    String itemId, {
    int quantity = 1,
    String? baseItemId,
    String? origin,
    String? containerEntryId,
  }) {
    final canStack = baseItemId == null && origin == null;
    final index = canStack
        ? inventory.indexWhere((e) =>
            e.itemId == itemId &&
            e.containerEntryId == containerEntryId &&
            _plain(e))
        : -1;
    if (index < 0) {
      return [
        ...inventory,
        InventoryEntry(
          // Con el largo solo, borrar una línea deja libre un id que puede
          // seguir usando una pila igual guardada en otro contenedor, y dos
          // líneas con el mismo id se mueven y se borran juntas.
          entryId: _freeEntryId(inventory, itemId),
          itemId: itemId,
          baseItemId: baseItemId,
          origin: origin,
          quantity: quantity,
          containerEntryId: containerEntryId,
        ),
      ];
    }
    final existing = inventory[index];
    return [
      for (var i = 0; i < inventory.length; i++)
        i == index
            ? existing.copyWith(quantity: existing.quantity + quantity)
            : inventory[i],
    ];
  }

  /// Si una línea no tiene nada propio que se perdería al juntarla con otra
  /// del mismo objeto.
  static bool _plain(InventoryEntry e) =>
      e.baseItemId == null &&
      e.origin == null &&
      !e.equipped &&
      !e.attuned &&
      e.note.isEmpty &&
      e.customName.isEmpty;

  /// Como [add], pero un paquete llega abierto: [quantity] paquetes son
  /// [quantity] aperturas (ver [openPack]). Lo usan la compra y «Agregar».
  static Character receive(
    Character c,
    String itemId,
    ContentRepository repo, {
    int quantity = 1,
    String? baseItemId,
  }) {
    final pack = repo.item(itemId);
    if (pack == null || !pack.isPack || baseItemId != null) {
      return add(c, itemId, quantity: quantity, baseItemId: baseItemId);
    }
    var inventory = c.inventory;
    for (var i = 0; i < quantity; i++) {
      inventory = _unpacked(inventory, pack, repo);
    }
    return c.copyWith(inventory: inventory);
  }

  /// Abre el paquete de [entryId]: le resta uno (o lo borra) y agrega lo que
  /// trae. Es para las fichas de antes de que los paquetes se abrieran solos.
  static Character openPack(
    Character c,
    String entryId,
    ContentRepository repo,
  ) {
    final entry = c.inventory.where((e) => e.entryId == entryId).firstOrNull;
    final pack = entry == null ? null : repo.item(entry.itemId);
    if (pack == null || !pack.isPack) return c;
    final without = remove(c, entryId, repo);
    return without.copyWith(
      inventory: _unpacked(without.inventory, pack, repo),
    );
  }

  /// Abre los paquetes de una lista recién armada (el equipo de la creación).
  static List<InventoryEntry> openPacks(
    List<InventoryEntry> inventory,
    ContentRepository repo,
  ) {
    var out = <InventoryEntry>[];
    for (final e in inventory) {
      final pack = repo.item(e.itemId);
      if (pack == null || !pack.isPack) {
        out = [...out, e];
        continue;
      }
      for (var i = 0; i < e.quantity; i++) {
        out = _unpacked(out, pack, repo);
      }
    }
    return out;
  }

  /// Lo que trae un paquete, puesto en la lista. El primer contenedor del
  /// contenido (la mochila) entra como línea propia, marcada con el paquete
  /// del que vino, y el resto va adentro; si trae otros contenedores (los
  /// estuches del diplomático) quedan sueltos, porque un contenedor no entra
  /// en otro. Sin contenedor, todo queda suelto.
  static List<InventoryEntry> _unpacked(
    List<InventoryEntry> inventory,
    Item pack,
    ContentRepository repo,
  ) {
    bool isContainerId(String id) => repo.item(id)?.isContainer == true;
    final holderId = pack.contents.keys.where(isContainerId).firstOrNull;
    final fits = holderId == null
        ? const <String, int>{}
        : repo.item(holderId)!.capacity?.fits ?? const <String, int>{};
    var out = inventory;
    String? holder;
    if (holderId != null) {
      holder = _freeEntryId(out, holderId);
      out = [
        ...out,
        InventoryEntry(
          entryId: holder,
          itemId: holderId,
          origin: '$packOriginPrefix${pack.id}',
        ),
      ];
    }
    for (final MapEntry(key: id, value: quantity) in pack.contents.entries) {
      final left = id == holderId ? quantity - 1 : quantity;
      if (left < 1) continue;
      final inside = holder != null &&
          !isContainerId(id) &&
          (fits.isEmpty || fits.containsKey(id));
      out = _added(
        out,
        id,
        quantity: left,
        containerEntryId: inside ? holder : null,
      );
    }
    return out;
  }

  /// Prefijo de `origin` del contenedor que vino en un paquete
  /// (`pack:priests-pack`): la mochila dice «Del Paquete de sacerdote».
  static const packOriginPrefix = 'pack:';

  /// Si [e] es un contenedor (mochila, aljaba, Bolsa de contención).
  static bool isContainer(InventoryEntry e, ContentRepository repo) =>
      repo.item(e.itemId)?.isContainer == true;

  /// El contenedor donde está [e], o null si va suelta. Un id que no apunta a
  /// un contenedor de la ficha se lee como suelta, y también lo equipado.
  static InventoryEntry? containerOf(
    Character c,
    InventoryEntry e,
    ContentRepository repo,
  ) {
    final id = e.containerEntryId;
    if (id == null || e.equipped) return null;
    final holder = c.inventory.where((h) => h.entryId == id).firstOrNull;
    return holder != null &&
            holder.containerEntryId == null &&
            isContainer(holder, repo)
        ? holder
        : null;
  }

  /// Por qué [e] no entra en [holder], o null si entra: el contenedor tiene
  /// `fits` y el objeto no está ahí («Solo flechas»). Devuelve los ids de lo
  /// que sí entra, para que la pantalla lo nombre.
  static List<String>? fitsRejection(
    InventoryEntry e,
    InventoryEntry holder,
    ContentRepository repo,
  ) {
    final fits = repo.item(holder.itemId)?.capacity?.fits ?? const {};
    return fits.isEmpty || fits.containsKey(e.itemId)
        ? null
        : fits.keys.toList();
  }

  /// Mueve [entryId] al contenedor [containerEntryId] (null: suelto). Todo, o
  /// [quantity] unidades partiendo la pila. Al llegar se junta con una línea
  /// igual del mismo contenedor. La ficha queda igual si el destino no es un
  /// contenedor, si es la misma línea, si lo que se mueve es un contenedor
  /// (un solo nivel) o está equipado, o si el destino no admite el objeto.
  static Character moveTo(
    Character c,
    String entryId,
    String? containerEntryId,
    ContentRepository repo, {
    int? quantity,
  }) {
    final entry = c.inventory.where((e) => e.entryId == entryId).firstOrNull;
    if (entry == null ||
        entry.equipped ||
        isContainer(entry, repo) ||
        entryId == containerEntryId) {
      return c;
    }
    if (containerEntryId != null) {
      final holder =
          c.inventory.where((e) => e.entryId == containerEntryId).firstOrNull;
      if (holder == null ||
          !isContainer(holder, repo) ||
          fitsRejection(entry, holder, repo) != null) {
        return c;
      }
    }
    if (containerOf(c, entry, repo)?.entryId == containerEntryId) return c;
    final moved = quantity == null || quantity >= entry.quantity
        ? entry.quantity
        : quantity;
    if (moved < 1) return c;
    final whole = moved == entry.quantity;
    // Una línea que un vínculo mira (el arma de pacto) no se funde con otra:
    // perdería su id.
    final targeted = c.effectTargets.values.any((ids) => ids.contains(entryId));
    final into = _plain(entry) && entry.charges == null && !targeted
        ? c.inventory.indexWhere((e) =>
            e.entryId != entryId &&
            e.itemId == entry.itemId &&
            e.charges == null &&
            _plain(e) &&
            containerOf(c, e, repo)?.entryId == containerEntryId)
        : -1;
    return c.copyWith(
      inventory: [
        for (final (i, e) in c.inventory.indexed)
          if (e.entryId == entryId) ...[
            if (!whole)
              e.copyWith(quantity: e.quantity - moved)
            else if (into < 0)
              e.copyWith(containerEntryId: containerEntryId),
            if (!whole && into < 0)
              e.copyWith(
                entryId: _uniqueEntryId(c, e.itemId),
                quantity: moved,
                attuned: false,
                containerEntryId: containerEntryId,
              ),
          ] else if (i == into)
            e.copyWith(quantity: e.quantity + moved)
          else
            e,
      ],
    );
  }

  /// Cuánto le suma a un contenedor de [capacity] cada unidad de `quantity`
  /// de [e]: su peso, o sus piezas (`bundleSize` por lo que ocupa cada una
  /// en `fits`: un pergamino ocupa dos lugares en el estuche).
  static double loadPerUnit(
    InventoryEntry e,
    ItemCapacity? capacity,
    ContentRepository repo,
  ) =>
      capacity?.units != null
          ? ((repo.item(e.itemId)?.bundleSize ?? 1) *
                  (capacity!.fits[e.itemId] ?? 1))
              .toDouble()
          : resolve(e, repo).weight;

  /// Cuánto lleva el contenedor [containerEntryId] y cuánto le entra. Libras
  /// o piezas según su capacidad (las de una entrada son `quantity ×
  /// bundleSize`, por lo que ocupa cada una en `fits`). `max` es null si el
  /// contenedor no tiene capacidad (un barril): no hay barra. Pasarse no
  /// bloquea: `over` avisa.
  static ({double used, double? max, bool units, bool over}) containerLoad(
    Character c,
    String containerEntryId,
    ContentRepository repo,
  ) {
    final holder =
        c.inventory.where((e) => e.entryId == containerEntryId).firstOrNull;
    final capacity = holder == null ? null : repo.item(holder.itemId)?.capacity;
    final units = capacity?.units != null;
    var used = 0.0;
    for (final e in c.inventory) {
      if (containerOf(c, e, repo)?.entryId != containerEntryId) continue;
      used += e.quantity * loadPerUnit(e, capacity, repo);
    }
    final max = units ? capacity!.units!.toDouble() : capacity?.pounds;
    return (
      used: used,
      max: max,
      units: units,
      over: max != null && used > max
    );
  }

  /// Vincula un ejemplar existente a un grupo contextual. Si el cupo está
  /// lleno reemplaza la última elección; solo borra inventario cuando el
  /// ejemplar desplazado había sido creado por este mismo grupo.
  static Character setEffectTarget(
    Character c,
    String groupId,
    String entryId, {
    int count = 1,
  }) {
    if (count < 1) return clearEffectTargets(c, groupId);
    if (!c.inventory.any((e) => e.entryId == entryId)) return c;

    final inventoryIds = c.inventory.map((e) => e.entryId).toSet();
    final current = <String>[];
    for (final id in c.effectTargets[groupId] ?? const <String>[]) {
      if (inventoryIds.contains(id) && !current.contains(id)) current.add(id);
    }
    final alreadyWithinLimit = current.take(count).contains(entryId);
    final next = alreadyWithinLimit
        ? current.take(count).toList()
        : count == 1
            ? <String>[entryId]
            : <String>[...current.take(count - 1), entryId];
    final displaced = current.where((id) => !next.contains(id)).toSet();
    final origin = _effectTargetOrigin(groupId);

    return c.copyWith(
      inventory: [
        for (final entry in c.inventory)
          if (!(displaced.contains(entry.entryId) && entry.origin == origin))
            entry,
      ],
      effectTargets: {...c.effectTargets, groupId: next},
    );
  }

  /// Crea un arma contextual desde el catálogo y la vincula al grupo. La
  /// procedencia permite reemplazarla o limpiarla sin tocar objetos del PJ.
  static Character createEffectTarget(
    Character c,
    String groupId,
    String weaponId,
    ContentRepository repo, {
    int count = 1,
    bool equipped = true,
  }) {
    if (repo.weapon(weaponId) == null || count < 1) return c;
    final entryId = _uniqueEntryId(c, weaponId);
    final withEntry = c.copyWith(inventory: [
      ...c.inventory,
      InventoryEntry(
        entryId: entryId,
        itemId: weaponId,
        origin: _effectTargetOrigin(groupId),
        equipped: equipped,
      ),
    ]);
    return setEffectTarget(withEntry, groupId, entryId, count: count);
  }

  /// Limpia el vínculo y únicamente los ejemplares generados por ese grupo.
  /// Las armas que ya pertenecían al personaje se conservan intactas.
  static Character clearEffectTargets(Character c, String groupId) {
    final origin = _effectTargetOrigin(groupId);
    return c.copyWith(
      inventory: [
        for (final e in c.inventory)
          if (e.origin != origin) e
      ],
      effectTargets: {
        for (final entry in c.effectTargets.entries)
          if (entry.key != groupId) entry.key: entry.value,
      },
    );
  }

  /// Saca [quantity] unidades, y la línea entera si no queda ninguna. Al llegar
  /// a cero también desequipa: un objeto que ya no llevás no puede seguir
  /// sumando a la CA.
  static Character remove(
    Character c,
    String itemId,
    ContentRepository repo, {
    int quantity = 1,
  }) {
    final index = c.inventory.indexWhere(
      (e) => e.entryId == itemId || e.itemId == itemId,
    );
    if (index < 0) return c;
    final left = c.inventory[index].quantity - quantity;
    if (left > 0) {
      return c.copyWith(
        inventory: [
          for (var i = 0; i < c.inventory.length; i++)
            i == index
                ? c.inventory[i].copyWith(quantity: left)
                : c.inventory[i],
        ],
      );
    }
    final removed = resolve(c.inventory[index], repo);
    final gone = removed.entry.entryId;
    // Lo que estaba adentro de un contenedor que se va queda suelto (vender
    // la mochila no vende lo que llevaba).
    final without = [
      for (final (i, e) in c.inventory.indexed)
        if (i != index)
          e.containerEntryId == gone && gone.isNotEmpty
              ? e.copyWith(containerEntryId: null)
              : e,
    ];
    return c.copyWith(
      inventory: without,
      effectTargets: {
        for (final target in c.effectTargets.entries)
          if (target.value.any((id) => id != removed.entry.entryId))
            target.key: [
              for (final id in target.value)
                if (id != removed.entry.entryId) id,
            ],
      },
      equippedArmorId:
          c.equippedArmorId == removed.entry.itemId ? null : c.equippedArmorId,
      shieldEquipped:
          removed.armor?.isShield == true ? false : c.shieldEquipped,
      equippedWeaponIds: [
        for (final id in c.equippedWeaponIds)
          if (id != removed.entry.itemId) id,
      ],
    );
  }

  /// Id fijo de la entrada del Diario donde se anotan compras y ventas. Fijo
  /// para encontrarla sin buscar por título, que el jugador puede cambiar.
  static const ledgerEntryId = 'diary-cuentas';

  /// Precio de catálogo de [itemId] por unidad de `quantity` (un paquete, en
  /// la munición). Un objeto mágico sobre una base suma los dos precios.
  static int catalogPriceCp(
    String itemId,
    ContentRepository repo, {
    String? baseItemId,
  }) =>
      resolve(
        InventoryEntry(itemId: itemId, baseItemId: baseItemId),
        repo,
      ).costCp;

  /// Lo que se ofrece al vender: la mitad del precio de catálogo (PHB 2024,
  /// capítulo 6), redondeada hacia abajo a la pieza de cobre.
  static int suggestedSalePriceCp(
          InventoryEntry entry, ContentRepository repo) =>
      resolve(entry, repo).costCp ~/ 2;

  /// Compra [quantity] de [itemId] pagando con las monedas de la ficha, o null
  /// si no alcanzan. Monedas, inventario y la línea en «Cuentas» cambian en
  /// un solo paso, así que la ficha anterior sirve entera para deshacer.
  ///
  /// [unitPriceCp] reemplaza al precio de catálogo: regateo, un descuento del
  /// DM o el precio de otra ciudad. [at] lo pasa quien llama para que la
  /// función siga siendo pura.
  static Character? buy(
    Character c,
    String itemId,
    ContentRepository repo, {
    int quantity = 1,
    int? unitPriceCp,
    String? baseItemId,
    required DateTime at,
  }) {
    if (quantity <= 0) return null;
    final total = (unitPriceCp ?? catalogPriceCp(itemId, repo)) * quantity;
    final coins = CoinOps.pay(c.coins, total);
    if (coins == null) return null;
    final bought = receive(
      c.copyWith(coins: coins),
      itemId,
      repo,
      quantity: quantity,
      baseItemId: baseItemId,
    );
    final item = resolve(InventoryEntry(itemId: itemId), repo);
    return _ledger(
      bought,
      at,
      '${localized('Compra', 'Purchase')}: ${_units(quantity, item)} · '
      '${_amount(total)}',
    );
  }

  /// Vende [quantity] de la entrada [entryId] y cobra en oro, plata y cobre.
  /// Vender más de lo que hay vende lo que hay. Una entrada inexistente deja
  /// la ficha como estaba.
  static Character sell(
    Character c,
    String entryId,
    ContentRepository repo, {
    int quantity = 1,
    required int unitPriceCp,
    required DateTime at,
  }) {
    final entry = c.inventory.where((e) => e.entryId == entryId).firstOrNull;
    if (entry == null || quantity <= 0) return c;
    final sold = quantity > entry.quantity ? entry.quantity : quantity;
    final total = unitPriceCp * sold;
    final without = remove(c, entryId, repo, quantity: sold);
    return _ledger(
      without.copyWith(coins: CoinOps.receive(without.coins, total)),
      at,
      '${localized('Venta', 'Sale')}: ${_units(sold, resolve(entry, repo))} · '
      '${_amount(total)}',
    );
  }

  /// «2 × Flechas (paquete de 20)».
  static String _units(int quantity, ResolvedInventoryEntry item) {
    final bundle = item.item?.bundleSize ?? 1;
    return '$quantity × ${item.name}'
        '${bundle > 1 ? localized(' (paquete de $bundle)', ' (pack of $bundle)') : ''}';
  }

  /// La línea del diario queda escrita en el idioma del momento, como una
  /// nota: las monedas también, porque «2 pp» en inglés es platino.
  static String _amount(int cp) =>
      CoinOps.formatAmount(cp, labels: localized(coinLabels, coinLabelsEn));

  /// Suma una línea con fecha a «Cuentas», creándola al final del Diario si
  /// no está. Una entrada sola y no una por operación: una tarde de compras
  /// llenaba la grilla de tarjetas iguales.
  static Character _ledger(Character c, DateTime at, String text) {
    final line = '${_date(at)} · $text';
    final existing =
        c.diary.where((e) => e.entryId == ledgerEntryId).firstOrNull;
    if (existing == null) {
      return c.copyWith(
        diary: [
          ...c.diary,
          DiaryEntry(
            entryId: ledgerEntryId,
            title: localized('Cuentas', 'Accounts'),
            body: line,
            createdAt: at,
          ),
        ],
      );
    }
    final updated = existing.copyWith(
      body: existing.body.isEmpty ? line : '${existing.body}\n$line',
      updatedAt: at,
    );
    return c.copyWith(
      diary: [
        for (final e in c.diary) e.entryId == ledgerEntryId ? updated : e,
      ],
    );
  }

  static String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// Lo que el personaje lleva encima, incluyendo lo que está equipado aunque
  /// nadie le haya agregado su línea.
  ///
  /// Los cinco campos de equipado se pueden escribir sin tocar el inventario
  /// —lo hacen el asistente de creación, las fichas de demostración y cualquier
  /// importación vieja—, y una mochila que no muestra la armadura que tenés
  /// puesta es una mochila que miente. Derivarlo acá lo arregla de una vez, en
  /// lugar de exigirle a cada lugar que construye un personaje que se acuerde.
  static List<InventoryEntry> entries(Character c, ContentRepository repo) {
    return c.inventory;
  }

  /// Cuántos objetos que realmente exigen sintonización tiene sintonizados la
  /// ficha. Un flag viejo sobre un objeto mundano u huérfano no ocupa espacio.
  static int attunedCount(Character c, ContentRepository repo) => c.inventory
      .where(
          (e) => e.attuned && repo.item(e.itemId)?.requiresAttunement == true)
      .length;

  /// Peso total en libras de la mochila, monedas incluidas.
  ///
  /// Un id que no está en ningún catálogo pesa cero en vez de hacer fallar el
  /// cálculo: puede ser un objeto homebrew que todavía no se cargó, y una ficha
  /// que no abre es peor que una carga incompleta.
  static double carriedWeight(Character c, ContentRepository repo) {
    var total = 0.0;
    for (final e in entries(c, repo)) {
      // Lo que va en una Bolsa de contención no pesa; la bolsa sí.
      final holder = containerOf(c, e, repo);
      if (holder != null && repo.item(holder.itemId)!.contentsWeightless) {
        continue;
      }
      total += resolve(e, repo).weight * e.quantity;
    }
    final coins = c.coins.values.fold(0, (a, b) => a + b);
    return total + coins / coinsPerPound;
  }

  /// Cargas que le quedan a [e]: las anotadas, o el máximo del catálogo si
  /// nunca se tocaron. null cuando el objeto no funciona con cargas.
  ///
  /// La lee la ficha y la recarga, y las dos tienen que resolver "sin anotar"
  /// igual o el primer gasto haría saltar el contador de 0 a 9.
  static int? chargesLeft(InventoryEntry e, ContentRepository repo) {
    final max = repo.item(e.itemId)?.maxCharges;
    if (max == null) return null;
    return e.charges ?? max;
  }

  /// Recupera las cargas de todo lo que se recarga al amanecer, tirando la
  /// fórmula de cada objeto. Devuelve la ficha nueva y cuántos objetos tocó.
  ///
  /// Nunca pasa del máximo y nunca baja: una tirada de 1d6 + 4 sobre un bastón
  /// al que solo le falta una carga le devuelve esa y nada más.
  ///
  /// ponytail: se dispara con el descanso largo y no con el amanecer, que es lo
  /// que dice la regla. Coinciden casi siempre —el descanso dura 8 horas— pero
  /// no cuando la mesa descansa de día. Modelar la hora del día es lo que hace
  /// falta para separarlos, y hoy el proyecto no tiene reloj.
  static (Character, int) rechargeAtDawn(
    Character c,
    ContentRepository repo, {
    Dice? dice,
  }) {
    final roller = dice ?? Dice();
    var tocados = 0;
    final inventory = <InventoryEntry>[];
    for (final e in c.inventory) {
      final item = repo.item(e.itemId);
      final max = item?.maxCharges;
      final amount = item?.rechargeAmount;
      final actual = chargesLeft(e, repo);
      // Sin máximo no hay cargas; sin fórmula el objeto no se recarga solo; con
      // máximo 0 la mesa lleva la cuenta y el motor no tiene qué techo aplicar.
      if (max == null ||
          max == 0 ||
          amount == null ||
          actual == null ||
          actual >= max) {
        inventory.add(e);
        continue;
      }
      // Un número fijo («recupera 1 carga», la Vara de la resurrección) va sin
      // dado.
      final recuperadas = amount == todasLasCargas
          ? max
          : int.tryParse(amount) ?? DiceFormula.tryParse(amount)?.roll(roller);
      // Una fórmula que no se entiende no inventa un resultado: el objeto queda
      // como estaba y el jugador lo sube a mano.
      if (recuperadas == null) {
        inventory.add(e);
        continue;
      }
      inventory.add(e.copyWith(charges: (actual + recuperadas).clamp(0, max)));
      tocados++;
    }
    return (c.copyWith(inventory: inventory), tocados);
  }

  /// Marca o desmarca un plano del [slot]. Marcar exige que el plano esté entre
  /// las opciones, que no esté ya elegido y que quede cupo; si no, la ficha
  /// vuelve igual. Desmarcarlo se lleva su réplica: una réplica de un plano
  /// que ya no conocés no puede seguir en la mochila.
  static Character setMagicItemPlan(
    Character c,
    ItemChoiceSlot slot,
    String id,
    bool on,
  ) {
    final choices = [...c.magicItemChoices];
    if (on) {
      if (!slot.optionItemIds.contains(id) ||
          choices.contains(id) ||
          slot.chosenItemIds.length >= slot.count) return c;
      choices.add(id);
    } else {
      if (!choices.remove(id)) return c;
    }
    return c.copyWith(
      magicItemChoices: choices,
      inventory: [
        for (final e in c.inventory)
          if (e.origin?.startsWith('artificer:replicate-magic-item:') != true ||
              choices.contains(e.itemId))
            e,
      ],
    );
  }

  /// Los ids entre los que se elige la base de una réplica de [item]: los que
  /// la plantilla declara o, si no declara, todas las armas (con la propiedad
  /// que pida), armaduras (sin escudos) o escudos del catálogo, en su orden.
  static List<String> magicBaseOptions(Item item, ContentRepository repo) =>
      item.eligibleBaseItemIds.isNotEmpty
          ? item.eligibleBaseItemIds
          : switch (item.baseItemKind) {
              'weapon' => repo.weaponsSorted
                  .where((e) => _hasBaseProperty(item, e))
                  .map((e) => e.id)
                  .toList(),
              'armor' => repo.armorSorted
                  .where((e) => !e.isShield)
                  .map((e) => e.id)
                  .toList(),
              'shield' => repo.armorSorted
                  .where((e) => e.isShield)
                  .map((e) => e.id)
                  .toList(),
              _ => <String>[],
            };

  /// Si [itemId] puede entrar a la mochila con esa base. Un id que no es una
  /// plantilla (un arma común) no lleva base, y una plantilla que la pide no
  /// entra sin ella: sin base, «Arma de advertencia» se equipa pero no ataca.
  static bool acceptsBase(
    String itemId,
    String? baseItemId,
    ContentRepository repo,
  ) {
    final item = repo.item(itemId);
    return item == null
        ? baseItemId == null
        : _validBase(item, baseItemId, repo);
  }

  /// Le pone la base a una línea que quedó sin ella: se agregó o se compró
  /// cuando el catálogo no la pedía. Una línea que ya la tiene no se toca, y
  /// tampoco una que no la admite. Si estaba equipada se vuelve a equipar,
  /// porque recién ahora es armadura y tiene que desplazar a la puesta.
  static Character setBase(
    Character c,
    String entryId,
    String baseItemId,
    ContentRepository repo,
  ) {
    final entry = c.inventory.where((e) => e.entryId == entryId).firstOrNull;
    final item = entry == null ? null : repo.item(entry.itemId);
    if (entry == null ||
        item?.baseItemKind == null ||
        entry.baseItemId != null ||
        !_validBase(item!, baseItemId, repo)) {
      return c;
    }
    final next = c.copyWith(inventory: [
      for (final e in c.inventory)
        if (e.entryId == entryId) e.copyWith(baseItemId: baseItemId) else e,
    ]);
    return entry.equipped ? setEquipped(next, entryId, true, repo) : next;
  }

  /// Crea una réplica solo para un Artífice que conoce el plano y respeta el
  /// cupo simultáneo. La base se valida contra la plantilla.
  static Character replicateMagicItem(
    Character c,
    String itemId,
    ContentRepository repo, {
    String? baseItemId,
  }) {
    final artificerLevel = c.classLevel('artificer');
    if (artificerLevel < 2 || !c.magicItemChoices.contains(itemId)) return c;
    final item = repo.item(itemId);
    if (item == null) return c;
    final replicas = c.inventory.where(
      (e) => e.origin?.startsWith('artificer:replicate-magic-item:') == true,
    );
    if (replicas.length >= artificerReplicasAtLevel(artificerLevel) ||
        replicas.any((e) => e.itemId == itemId)) return c;
    if (!_validBase(item, baseItemId, repo)) return c;
    return add(
      c,
      itemId,
      baseItemId: baseItemId,
      origin: 'artificer:replicate-magic-item:$itemId',
    );
  }

  /// Transmutar conserva identidad y estado del ejemplar, cambiando plantilla
  /// y base. El control de uso por descanso sigue descrito en el rasgo.
  static Character transmuteReplica(
    Character c,
    String entryId,
    String newItemId,
    ContentRepository repo, {
    String? baseItemId,
  }) {
    if (c.classLevel('artificer') == 0 ||
        !c.magicItemChoices.contains(newItemId)) return c;
    final item = repo.item(newItemId);
    if (item == null || !_validBase(item, baseItemId, repo)) return c;
    return c.copyWith(inventory: [
      for (final e in c.inventory)
        e.entryId == entryId &&
                e.origin?.startsWith('artificer:replicate-magic-item:') == true
            ? InventoryEntry(
                entryId: e.entryId,
                itemId: newItemId,
                baseItemId: baseItemId,
                origin: 'artificer:replicate-magic-item:$newItemId',
                quantity: 1,
                equipped: e.equipped,
                attuned: e.attuned,
                note: e.note,
                // Transmutar cambia el objeto, no dónde está guardado.
                containerEntryId: e.containerEntryId,
              )
            : e,
    ]);
  }

  static bool _hasBaseProperty(Item item, Weapon weapon) =>
      item.eligibleBaseProperty == null ||
      weapon.properties.contains(item.eligibleBaseProperty);

  static bool _validBase(
    Item item,
    String? baseItemId,
    ContentRepository repo,
  ) {
    if (item.baseItemKind == null) return baseItemId == null;
    if (baseItemId == null ||
        item.eligibleBaseItemIds.isNotEmpty &&
            !item.eligibleBaseItemIds.contains(baseItemId)) return false;
    return switch (item.baseItemKind) {
      'weapon' => switch (repo.weapon(baseItemId)) {
          final Weapon w => _hasBaseProperty(item, w),
          null => false,
        },
      'armor' => repo.armorPiece(baseItemId)?.isShield == false,
      'shield' => repo.armorPiece(baseItemId)?.isShield == true,
      _ => false,
    };
  }
}
