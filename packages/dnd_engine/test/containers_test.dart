import 'package:dnd_engine/dnd_engine.dart';
import 'package:test/test.dart';

/// Personaje mínimo sobre el catálogo real: lo que se prueba son los
/// contenedores de la mochila.
Character _con(List<InventoryEntry> inventory, {Map<String, int>? coins}) =>
    Character(
      id: 'contenedores',
      name: 'Exploradora',
      raceId: 'human',
      classId: 'fighter',
      backgroundId: 'soldier',
      assignedScores: {for (final a in Ability.values) a: 10},
      hpPerLevel: const [10],
      inventory: inventory,
      coins: coins ?? const {},
    );

InventoryEntry _entry(Character c, String entryId) =>
    c.inventory.firstWhere((e) => e.entryId == entryId);

void main() {
  late ContentRepository repo;

  setUpAll(() async {
    repo = await ContentRepository.loadFromDirectory('lib/assets/srd_2024');
  });

  const mochila = InventoryEntry(entryId: 'mochila', itemId: 'backpack');
  const aljaba = InventoryEntry(entryId: 'aljaba', itemId: 'quiver');

  test('mover entero, o una parte que parte la pila', () {
    final c = _con([
      mochila,
      const InventoryEntry(entryId: 'raciones', itemId: 'rations', quantity: 7),
    ]);

    final entero = InventoryOps.moveTo(c, 'raciones', 'mochila', repo);
    expect(_entry(entero, 'raciones').containerEntryId, 'mochila');
    expect(_entry(entero, 'raciones').quantity, 7);

    final parte =
        InventoryOps.moveTo(c, 'raciones', 'mochila', repo, quantity: 3);
    expect(_entry(parte, 'raciones').quantity, 4);
    expect(_entry(parte, 'raciones').containerEntryId, isNull);
    final movidas = parte.inventory.singleWhere(
      (e) => e.itemId == 'rations' && e.containerEntryId == 'mochila',
    );
    expect(movidas.quantity, 3);
  });

  test('al llegar se junta con la pila igual del mismo contenedor', () {
    final c = _con([
      mochila,
      const InventoryEntry(
        entryId: 'adentro',
        itemId: 'torch',
        quantity: 2,
        containerEntryId: 'mochila',
      ),
      const InventoryEntry(entryId: 'afuera', itemId: 'torch', quantity: 5),
    ]);

    final juntas = InventoryOps.moveTo(c, 'afuera', 'mochila', repo);
    expect(juntas.inventory.where((e) => e.itemId == 'torch'), hasLength(1));
    expect(_entry(juntas, 'adentro').quantity, 7);
    // Agregar del catálogo no se junta con lo guardado: llega suelto.
    final agregada = InventoryOps.add(juntas, 'torch');
    expect(
      agregada.inventory
          .where((e) => e.itemId == 'torch' && e.containerEntryId == null),
      hasLength(1),
    );
  });

  test('un solo nivel: un contenedor no entra en otro', () {
    final c =
        _con([mochila, const InventoryEntry(entryId: 's', itemId: 'sack')]);
    expect(InventoryOps.moveTo(c, 's', 'mochila', repo), same(c));
  });

  test('en una aljaba solo entran flechas, y cuenta piezas', () {
    final c = _con([
      aljaba,
      const InventoryEntry(entryId: 'flechas', itemId: 'arrows'),
      const InventoryEntry(entryId: 'virotes', itemId: 'bolts'),
    ]);
    expect(InventoryOps.moveTo(c, 'virotes', 'aljaba', repo), same(c));

    final llena = InventoryOps.moveTo(c, 'flechas', 'aljaba', repo);
    final carga = InventoryOps.containerLoad(llena, 'aljaba', repo);
    expect(carga.units, isTrue);
    expect(carga.used, repo.item('arrows')!.bundleSize);
    expect(carga.max, repo.item('quiver')!.capacity!.units);
    expect(carga.over, isFalse);
  });

  test('pasarse de la capacidad no bloquea: avisa', () {
    final c = _con([
      mochila,
      const InventoryEntry(entryId: 'cadena', itemId: 'chain', quantity: 4),
    ]);
    final pasada = InventoryOps.moveTo(c, 'cadena', 'mochila', repo);
    final carga = InventoryOps.containerLoad(pasada, 'mochila', repo);
    expect(carga.used, repo.item('chain')!.weight * 4);
    expect(carga.used, greaterThan(carga.max!));
    expect(carga.over, isTrue);
    expect(_entry(pasada, 'cadena').containerEntryId, 'mochila');
  });

  test('equipar saca el objeto del contenedor', () {
    final c = _con([
      mochila,
      const InventoryEntry(
        entryId: 'daga',
        itemId: 'dagger',
        containerEntryId: 'mochila',
      ),
    ]);
    final puesta = InventoryOps.setEquipped(c, 'daga', true, repo);
    expect(_entry(puesta, 'daga').containerEntryId, isNull);
    // Y lo equipado no se mueve.
    expect(InventoryOps.moveTo(puesta, 'daga', 'mochila', repo), same(puesta));
  });

  test('borrar un contenedor deja su contenido suelto', () {
    final c = _con([
      mochila,
      const InventoryEntry(
        entryId: 'cuerda',
        itemId: 'rope',
        containerEntryId: 'mochila',
      ),
    ]);
    final sin = InventoryOps.remove(c, 'mochila', repo);
    expect(sin.inventory.map((e) => e.entryId), ['cuerda']);
    expect(_entry(sin, 'cuerda').containerEntryId, isNull);
  });

  test('lo que va en la Bolsa de contención no suma a la carga', () {
    final c = _con([
      const InventoryEntry(entryId: 'bolsa', itemId: 'bolsa-de-contencion'),
      const InventoryEntry(
        entryId: 'cuerda',
        itemId: 'rope',
        containerEntryId: 'bolsa',
      ),
    ]);
    expect(
      InventoryOps.carriedWeight(c, repo),
      repo.item('bolsa-de-contencion')!.weight,
    );
  });

  test('abrir un paquete pone la mochila y su contenido adentro', () {
    final paquete = repo.item('priests-pack')!;
    final c = _con([
      const InventoryEntry(entryId: 'paquete', itemId: 'priests-pack'),
    ]);
    final abierto = InventoryOps.openPack(c, 'paquete', repo);

    expect(abierto.inventory.where((e) => e.itemId == 'priests-pack'), isEmpty);
    final holder = abierto.inventory.singleWhere((e) => e.itemId == 'backpack');
    expect(holder.origin, 'pack:priests-pack');
    expect(
      {
        for (final e in abierto.inventory)
          if (e.containerEntryId == holder.entryId) e.itemId: e.quantity,
      },
      {
        for (final e in paquete.contents.entries)
          if (e.key != 'backpack') e.key: e.value,
      },
    );
  });

  test('la creación y la compra abren los paquetes', () {
    final d = CreationDraft(repo)..buy('explorers-pack');
    final inicial = d.startingInventory;
    expect(inicial.where((e) => e.itemId == 'explorers-pack'), isEmpty);
    final mochilaInicial = inicial.singleWhere((e) => e.itemId == 'backpack');
    expect(
      inicial.where((e) => e.containerEntryId == mochilaInicial.entryId),
      hasLength(repo.item('explorers-pack')!.contents.length - 1),
    );

    final comprado = InventoryOps.buy(
      _con(const [], coins: {'gp': 100}),
      'explorers-pack',
      repo,
      quantity: 2,
      at: DateTime(2026, 12, 7),
    )!;
    expect(
        comprado.inventory.where((e) => e.itemId == 'backpack'), hasLength(2));
  });
}
