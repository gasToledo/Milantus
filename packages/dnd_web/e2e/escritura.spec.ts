import { expect, test, type APIRequestContext, type Page } from '@playwright/test';
import {
  actOn,
  computeSheet,
  innateCantripOptions,
  inventoryOf,
  levelUpView,
  magicPlansView,
  migrateCharacter,
  spellEditView,
  type CharacterJson,
  type LevelUpDraft,
  type SheetAction,
} from '../src/engine';
import { resourceKey, signed } from '../src/sheet/format';
import { api, catalogo, TOKEN_ESCRITURA, TOKEN_SOLO_API, vigilarEscrituras, type PersonajeApi } from './helpers';

// La ficha que escriben estas pruebas es de una cuenta propia (`e2e_server.dart`):
// lo que guardan no cambia los números que leen las otras pruebas.
const ILSE = 'ilse-de-humo';
const COMBATE = `/personajes/${ILSE}/combate`;
const PUT_ILSE = `PUT /api/characters/${ILSE}`;

test.use({ locale: 'es-AR' });
// Escriben la misma ficha: una después de otra, cada una partiendo de lo que
// dejó la anterior (que lee de la API, no de una constante).
test.describe.configure({ mode: 'serial' });

async function ilse(request: APIRequestContext, id = ILSE): Promise<PersonajeApi> {
  const { characters } = await api<{ characters: { character: PersonajeApi }[] }>(
    request,
    '/api/characters',
    TOKEN_ESCRITURA,
  );
  return characters.map((c) => c.character).find((c) => c.id === id)!;
}

/** Lo que el motor da para [acciones] en fila sobre [ficha]: lo que la página
 *  tiene que haber guardado. */
function segunMotor(ficha: CharacterJson, ...acciones: SheetAction[]): CharacterJson {
  return acciones.reduce((c, a) => actOn(c, catalogo(), a).character, ficha);
}

/** Espera a que la cola de guardado mande y devuelve lo que mandó. */
async function proximoGuardado(page: Page, accion: () => Promise<void>, id = ILSE): Promise<CharacterJson> {
  const put = page.waitForRequest((r) => r.method() === 'PUT' && r.url().endsWith(`/api/characters/${id}`));
  await accion();
  const enviado = (await put).postDataJSON() as { character: CharacterJson };
  await expect(page.locator('[data-save-state="saved"]')).toBeVisible();
  return enviado.character;
}

test.beforeEach(async ({ context, baseURL }) => {
  await context.addCookies([{ name: 'dnd_session', value: TOKEN_ESCRITURA, url: baseURL! }]);
});

test('Canalizar Divinidad aparece en De rasgos y sus opciones gastan la misma reserva', async ({ page, request }) => {
  const base = await ilse(request);
  const created = await request.post('/api/characters', {
    headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` },
    data: { character: {
      ...base, id: 'clerigo-luz-canalizar', name: 'Clérigo de Luz', level: 5,
      classHistory: Array(5).fill('cleric'),
      subclassId: 'light-domain', subclassIds: { cleric: 'light-domain' },
      hpPerLevel: [8, 5, 5, 5, 5], combat: { ...base.combat, resourceUsage: {} },
    } },
  });
  expect(created.ok()).toBe(true);
  const id = ((await created.json()) as { character: { id: string } }).character.id;
  await page.goto(`/personajes/${id}/combate`);
  const magic = page.locator('[data-card="spells"]');
  await magic.locator('[data-tab="innate"]').click();
  const panel = magic.locator('[data-spell-group="innate"]');
  for (const name of ['Chispa Divina', 'Expulsar Muertos Vivientes', 'Resplandor del Alba']) {
    await panel.getByRole('button', { name: new RegExp(`^Acción ?${name}`) }).click();
    await expect(panel.getByRole('button', { name: `Usar ${name}`, exact: true })).toBeEnabled();
  }
  for (const name of ['Chispa Divina', 'Expulsar Muertos Vivientes']) {
    await proximoGuardado(page, () => panel.getByRole('button', { name: `Usar ${name}`, exact: true }).click(), id);
  }
  await expect(panel.getByText('Canalizar Divinidad · 0 / 2', { exact: true })).toHaveCount(3);
  await expect(panel.getByRole('button', { name: 'Usar Resplandor del Alba', exact: true })).toBeDisabled();
  await expect(page.locator('[data-resource="channel_divinity"]').getByRole('img')).toHaveAttribute('aria-label', /0.*2/);
  expect((await ilse(request, id)).combat).toMatchObject({ resourceUsage: { channel_divinity: 2 } });
  await page.reload();
  await magic.locator('[data-tab="innate"]').click();
  await panel.getByRole('button', { name: /^Acción ?Chispa Divina/ }).click();
  await expect(panel.getByRole('button', { name: 'Usar Chispa Divina', exact: true })).toBeDisabled();
  const deleted = await request.delete(`/api/characters/${id}`, { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } });
  expect(deleted.ok()).toBe(true);
});

test('daño, curación y PG temporales guardan la ficha que da el motor, y se relee igual', async ({ page, request }) => {
  const escrituras = vigilarEscrituras(page);
  await page.goto(COMBATE);
  const tarjeta = page.locator('[data-card="hit-points"]');
  await expect(page.locator('[data-save-state="saved"]')).toHaveText(/Guardado/);

  for (const [boton, accion] of [
    ['Daño', { type: 'damage', amount: 5 }],
    ['Curar', { type: 'heal', amount: 2 }],
    ['PG temp', { type: 'tempHp', amount: 4 }],
  ] as const) {
    const esperado = segunMotor(await ilse(request), accion);
    const enviado = await proximoGuardado(page, async () => {
      await page.getByLabel('Cantidad').fill(String(accion.amount));
      await tarjeta.getByRole('button', { name: boton }).click();
    });
    // Lo que viaja es la ficha del motor, entera y en el esquema actual, y es
    // lo que el servidor guardó.
    expect(enviado).toEqual(esperado);
    expect(await ilse(request)).toEqual(esperado);
  }

  // Legible: el motor la vuelve a leer sin migrar nada, y al recargar la
  // pantalla muestra lo guardado.
  const guardada = await ilse(request);
  expect(migrateCharacter(guardada)).toEqual(guardada);
  computeSheet(guardada, catalogo());
  await page.reload();
  await expect(tarjeta.locator('.num').first()).toHaveText(String(guardada.combat.currentHp));
  expect([...new Set(escrituras)]).toEqual([PUT_ILSE]);
});

test('a 0 PG se marcan las salvaciones de muerte y tres éxitos estabilizan', async ({ page, request }) => {
  const caida = segunMotor(await ilse(request), { type: 'damage', amount: 999 });
  await page.goto(COMBATE);
  const tarjeta = page.locator('[data-card="hit-points"]');
  await proximoGuardado(page, async () => {
    await page.getByLabel('Cantidad').fill('999');
    await tarjeta.getByRole('button', { name: 'Daño' }).click();
  });
  expect(await ilse(request)).toEqual(caida);

  const exito = { type: 'deathSave', success: true } as const;
  const estable = segunMotor(caida, exito, exito, exito);
  // Tres toques seguidos: la cola los junta y manda la última copia.
  for (let i = 0; i < 3; i++) await tarjeta.getByRole('button', { name: '+Éxito' }).click();
  await expect(page.getByText('¡Estabilizado!', { exact: true })).toBeVisible();
  await expect.poll(async () => (await ilse(request)).combat).toEqual((estable as PersonajeApi).combat);
});

test('gastar y recuperar espacios y usos guarda lo que da el motor', async ({ page, request }) => {
  const ficha = computeSheet(await ilse(request), catalogo());
  const canalizar = ficha.resources.find((r) => r.id === 'channel_divinity')!;
  await page.goto(COMBATE);
  // Los botones de espacio son los del nivel elegido en la grilla.
  await page.locator('[data-slot="normal-1"]').click();

  for (const [boton, accion] of [
    ['Gastar espacio de nivel 1', { type: 'spendSlot', level: 1, pact: false }],
    [`Usar ${canalizar.name}`, { type: 'spendResource', resource: resourceKey(canalizar) }],
    ['Recuperar espacio de nivel 1', { type: 'recoverSlot', level: 1, pact: false }],
  ] as const) {
    const esperado = segunMotor(await ilse(request), accion);
    const enviado = await proximoGuardado(page, () => page.getByRole('button', { name: boton }).click());
    expect(enviado).toEqual(esperado);
    expect(await ilse(request)).toEqual(esperado);
  }
});

test('el dado de golpe y los descansos guardan lo del motor, y «Deshacer» vuelve a guardar la ficha de antes', async ({
  page,
  request,
}) => {
  // Cada paso entra de nuevo: el aviso del anterior, con su «Deshacer», no
  // tiene que seguir a la vista.
  await page.goto(COMBATE);
  const antesDelDado = await ilse(request);
  const gastados = (c: PersonajeApi) =>
    Object.values((c.combat as { hitDiceUsed?: Record<string, number> }).hitDiceUsed ?? {}).reduce((a, b) => a + b, 0);
  const conDado = (await proximoGuardado(page, () =>
    page.getByRole('button', { name: /^Dado de golpe/ }).click(),
  )) as PersonajeApi;
  expect(gastados(conDado)).toBe(gastados(antesDelDado) + 1);
  expect(await ilse(request)).toEqual(conDado);

  await page.goto(COMBATE);
  const antesDelCorto = await ilse(request);
  expect(await proximoGuardado(page, () => page.getByRole('button', { name: 'Descanso corto' }).click())).toEqual(
    segunMotor(antesDelCorto, { type: 'shortRest' }),
  );
  const cortoDeshecho = await proximoGuardado(page, () => page.getByRole('button', { name: 'Deshacer' }).click());
  expect(cortoDeshecho).toEqual(migrateCharacter(antesDelCorto));
  expect(await ilse(request)).toEqual(migrateCharacter(antesDelCorto));

  await page.goto(COMBATE);
  const antes = await ilse(request);
  const ficha = computeSheet(antes, catalogo());
  const cargas = (c: CharacterJson) =>
    (c as { inventory: { itemId: string; charges?: number }[] }).inventory.find((e) => e.itemId === 'baston-de-curacion')!
      .charges;
  const enviado = (await proximoGuardado(page, () =>
    page.getByRole('button', { name: 'Descanso largo' }).click(),
  )) as PersonajeApi;
  // Lo que no tira dados es exactamente lo del motor; el bastón se recarga con
  // una tirada, así que se compara aparte.
  const sinTirada = (c: CharacterJson) => ({ ...c, inventory: undefined });
  expect(sinTirada(enviado)).toEqual(sinTirada(segunMotor(antes, { type: 'longRest' })));
  expect(enviado.combat.currentHp).toBe(ficha.maxHp);
  expect(cargas(enviado)!).toBeGreaterThan(cargas(antes)!);
  const deshecho = await proximoGuardado(page, () => page.getByRole('button', { name: 'Deshacer' }).click());
  expect(deshecho).toEqual(migrateCharacter(antes));
});

test('la Inspiración Heroica y la concentración se marcan a mano y guardan lo del motor', async ({
  page,
  request,
}) => {
  const tiene = Boolean((await ilse(request)).combat.heroicInspiration);
  const bendecir = String(catalogo().spells.find((s) => s.id === 'bless')!.name);
  await page.goto(COMBATE);

  const pasos: [() => Promise<void>, SheetAction][] = [
    [
      () => page.getByRole('button', { name: /^Inspiración Heroica/ }).click(),
      { type: 'heroicInspiration', value: !tiene },
    ],
    [
      async () => {
        // Bendición es de nivel 1 y, en Dominio de la Vida, siempre preparada:
        // vive en esa pestaña, que también sigue a la celda elegida.
        await page.locator('[data-slot="normal-1"]').click();
        await page.locator('[data-tab="always"]').click();
        // La fila empieza con el tipo de acción (el ícono): sin ancla.
        await page.locator('[data-spell-group="always"]').getByRole('button', { name: bendecir }).click();
        await page.getByRole('button', { name: 'Concentrar', exact: true }).click();
      },
      { type: 'concentrate', spell: bendecir },
    ],
    [() => page.getByRole('button', { name: 'Terminar', exact: true }).click(), { type: 'endConcentration' }],
  ];
  for (const [tocar, accion] of pasos) {
    const esperado = segunMotor(await ilse(request), accion);
    expect(await proximoGuardado(page, tocar)).toEqual(esperado);
    expect(await ilse(request)).toEqual(esperado);
  }
});

test('la mochila se edita desde la fila y quitar se deshace', async ({ page, request }) => {
  await page.goto(`/personajes/${ILSE}/inventario`);
  // Fila de la mochila o placa de «En uso»: equiparlo lo pasa de una a otra.
  const fila = page.locator('[data-entry="e-baston"]');
  const baston = String(catalogo().items.find((i) => i.id === 'baston-de-curacion')!.name);
  const entry = 'e-baston';

  const pasos: [() => Promise<void>, SheetAction][] = [
    [
      () => fila.getByRole('button', { name: `Agregar una unidad de ${baston}` }).click(),
      { type: 'setQuantity', entry, value: 2 },
    ],
    [
      async () => {
        await fila.getByRole('button', { name: `Acciones de ${baston}` }).click();
        await page.getByRole('menuitem', { name: 'Nota…' }).click();
        await page.getByLabel('Qué dice, de dónde salió, para qué sirve').fill('Del templo');
        await page.getByRole('button', { name: 'Guardar', exact: true }).click();
      },
      { type: 'note', entry, text: 'Del templo' },
    ],
    [() => fila.getByRole('button', { name: `Equipar ${baston}` }).click(), { type: 'equip', entry, value: true }],
  ];
  for (const [tocar, accion] of pasos) {
    const esperado = segunMotor(await ilse(request), accion);
    expect(await proximoGuardado(page, tocar)).toEqual(esperado);
    expect(await ilse(request)).toEqual(esperado);
  }

  const bolsa = (await ilse(request)) as PersonajeApi & { coins?: Record<string, number> };
  const oro = segunMotor(bolsa, { type: 'setCoins', coins: { ...bolsa.coins, gp: 99 } });
  expect(
    await proximoGuardado(page, async () => {
      await page.getByLabel('Monedas de Oro').fill('99');
      await page.getByLabel('Monedas de Oro').press('Enter');
    }),
  ).toEqual(oro);

  const antes = await ilse(request);
  await proximoGuardado(page, async () => {
    await fila.getByRole('button', { name: `Acciones de ${baston}` }).click();
    await page.getByRole('menuitem', { name: 'Quitar', exact: true }).click();
  });
  await expect(fila).toHaveCount(0);
  expect(await proximoGuardado(page, () => page.getByRole('button', { name: 'Deshacer' }).click())).toEqual(
    migrateCharacter(antes),
  );
});

test('comprar del catálogo y vender pagan con la cuenta del motor, y vender se deshace', async ({
  page,
  request,
}) => {
  const daga = catalogo().weapons.find((w) => w.id === 'dagger')!;
  const nombre = String(daga.name);
  const d = new Date();
  const hoy = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  await page.goto(`/personajes/${ILSE}/inventario`);

  const compra: SheetAction = { type: 'buy', item: 'dagger', quantity: 1, unitPriceCp: Number(daga.costCp), at: hoy };
  const comprada = segunMotor(await ilse(request), compra);
  expect(
    await proximoGuardado(page, async () => {
      await page.getByRole('button', { name: 'Agregar objeto' }).click();
      await page.getByRole('searchbox', { name: 'Buscar objeto…' }).fill(nombre);
      await page.getByRole('button', { name: `Comprar ${nombre}`, exact: true }).click();
      await page.getByRole('button', { name: 'Comprar', exact: true }).click();
    }),
  ).toEqual(comprada);
  // El catálogo se cierra para dejar a mano «Deshacer».
  await expect(page.getByRole('dialog')).toHaveCount(0);

  const linea = inventoryOf(comprada, catalogo()).find((l) => l.itemId === 'dagger')!;
  const venta: SheetAction = {
    type: 'sell',
    entry: linea.entryId,
    quantity: 1,
    unitPriceCp: linea.salePriceCp,
    at: hoy,
  };
  expect(
    await proximoGuardado(page, async () => {
      await page.locator(`[data-entry="${linea.entryId}"]`).getByRole('button', { name: `Acciones de ${nombre}` }).click();
      await page.getByRole('menuitem', { name: 'Vender…' }).click();
      await page.getByRole('button', { name: 'Vender', exact: true }).click();
    }),
  ).toEqual(segunMotor(comprada, venta));
  // El aviso de la compra puede seguir a la vista: «Deshacer» es el último.
  expect(await proximoGuardado(page, () => page.getByRole('button', { name: 'Deshacer' }).last().click())).toEqual(
    migrateCharacter(comprada),
  );
});

test('la subida de nivel pasa por PG, subclase y mejora, guarda lo del motor y se deshace', async ({
  page,
  request,
}) => {
  const BRUNA = 'bruna-de-humo';
  const antes = await ilse(request, BRUNA);
  const senda = levelUpView(antes, catalogo(), { classId: 'barbarian' }).subclassOptions[0]!;
  const esperado = segunMotor(antes, {
    type: 'levelUp',
    draft: { classId: 'barbarian', subclassId: senda.id, abilityA: 'strength' },
  });
  await page.goto(`/personajes/${BRUNA}/subir-nivel`);

  await page.getByRole('button', { name: 'Empezar' }).click();
  await page.getByRole('button', { name: 'Continuar' }).click();
  await page.getByRole('radio', { name: new RegExp(`^${senda.name}`) }).click();
  await page.getByRole('button', { name: 'Continuar' }).click();
  await page.getByRole('radio', { name: /^Fuerza/ }).click();
  await page.getByRole('button', { name: 'Continuar' }).click();
  const enviado = await proximoGuardado(
    page,
    // «Subir a nivel 4» abre la celebración; la subida se aplica con «Confirmar».
    async () => {
      await page.getByRole('button', { name: 'Subir a nivel 4' }).click();
      await page.getByRole('dialog').getByRole('button', { name: 'Confirmar', exact: true }).click();
    },
    BRUNA,
  );
  expect(enviado).toEqual(esperado);
  // Vuelve a la ficha con el aviso, y «Deshacer» guarda la de antes.
  await expect(page).toHaveURL(new RegExp(`/personajes/${BRUNA}/personaje$`));
  await expect(page.getByText('Bruna de Humo subió a nivel 4.', { exact: true })).toBeVisible();
  const deshecho = await proximoGuardado(page, () => page.getByRole('button', { name: 'Deshacer' }).click(), BRUNA);
  expect(deshecho).toEqual(migrateCharacter(antes));
});

test('la clériga sube eligiendo Orden Divina, los conjuros de su dote y los de clase', async ({ page, request }) => {
  const antes = await ilse(request);
  // El borrador se arma paso a paso con el motor, como lo arma la pantalla:
  // lo elegido en un cupo cambia las opciones del siguiente.
  const ver = (d: LevelUpDraft) => levelUpView(antes, catalogo(), d);
  let d: LevelUpDraft = { classId: 'cleric', abilityA: 'wisdom' };
  const orden = ver(d).featureSlots.find((s) => s.chosen.length < s.count)!;
  const ordenId = orden.options.find((o) => o.unmet === null)!.id;
  d = { ...d, featurePicks: { [orden.groupId]: [ordenId] } };
  const dote: string[] = [];
  const spellPicks: Record<string, string[]> = {};
  for (const slot of ver(d).spellSlots) {
    const ids = slot.options.map((o) => o.id).filter((id) => !dote.includes(id)).slice(0, slot.count);
    spellPicks[slot.groupId] = ids;
    dote.push(...ids);
  }
  d = { ...d, spellPicks };
  const cs = ver(d).classSpells!;
  const llenar = (chosen: string[], pool: { id: string }[], n: number) =>
    pool.map((o) => o.id).filter((id) => !chosen.includes(id)).slice(0, n - chosen.length);
  const trucos = llenar(cs.chosenCantrips, cs.cantrips, cs.cantripsKnown);
  const conjuros = llenar(cs.chosenSpells, cs.spells, cs.preparedCount);
  d = {
    ...d,
    classCantripPicks: [...cs.chosenCantrips, ...trucos],
    classSpellPicks: [...cs.chosenSpells, ...conjuros],
  };
  const esperado = segunMotor(antes, { type: 'levelUp', draft: d });
  const tocar = (id: string) => page.locator(`[data-option="${id}"]`).first().click();
  const continuar = () => page.getByRole('button', { name: 'Continuar' }).click();
  await page.goto(`/personajes/${ILSE}/subir-nivel`);

  await page.getByRole('button', { name: 'Empezar' }).click();
  await continuar();
  await page.getByRole('radio', { name: /^Sabiduría/ }).click();
  await continuar();
  await tocar(ordenId);
  await continuar();
  for (const id of dote) await tocar(id);
  await continuar();
  for (const id of [...trucos, ...conjuros]) await tocar(id);
  await continuar();
  expect(
    await proximoGuardado(page, async () => {
      await page.getByRole('button', { name: 'Subir a nivel 4' }).click();
      await page.getByRole('dialog').getByRole('button', { name: 'Confirmar', exact: true }).click();
    }),
  ).toEqual(esperado);
});

test('la Furia, los estados y el cansancio guardan lo del motor y se releen al recargar', async ({ page, request }) => {
  const BRUNA = 'bruna-de-humo';
  await page.goto(`/personajes/${BRUNA}/combate`);
  const furia = page.locator('[data-stat="mode-rage"]');
  const pasos: [() => Promise<void>, SheetAction][] = [
    [() => furia.getByRole('button', { name: 'Activar' }).click(), { type: 'activateMode', mode: 'rage' }],
    [
      () => page.locator('[data-condition="poisoned"]').click(),
      { type: 'setCondition', condition: 'poisoned', value: true },
    ],
    // Aturdido incluye Incapacitado: el motor termina la Furia.
    [
      () => page.locator('[data-condition="stunned"]').click(),
      { type: 'setCondition', condition: 'stunned', value: true },
    ],
    [
      () => page.getByRole('button', { name: 'Subir un nivel de cansancio' }).click(),
      { type: 'setExhaustion', value: 1 },
    ],
    [
      () => page.getByRole('button', { name: 'Subir un nivel de cansancio' }).click(),
      { type: 'setExhaustion', value: 2 },
    ],
    [
      () => page.getByRole('button', { name: 'Bajar un nivel de cansancio' }).click(),
      { type: 'setExhaustion', value: 1 },
    ],
  ];
  for (const [i, [tocar, accion]] of pasos.entries()) {
    const esperado = segunMotor(await ilse(request, BRUNA), accion);
    expect(await proximoGuardado(page, tocar, BRUNA)).toEqual(esperado);
    expect(await ilse(request, BRUNA)).toEqual(esperado);
    // Con la Furia en curso su franja lo dice, y al quedar aturdida se apaga.
    if (i === 0) await expect(furia).toContainText('En curso');
  }
  await expect(furia).not.toContainText('En curso');

  // Al recargar la pantalla lee lo guardado: los estados siguen marcados, el
  // cansancio en 1 y los números de la ficha ya lo traen aplicado.
  await page.reload();
  await expect(page.locator('[data-condition="stunned"]')).toHaveAttribute('aria-pressed', 'true');
  await expect(page.locator('[data-condition="poisoned"]')).toHaveAttribute('aria-pressed', 'true');
  const ficha = computeSheet(migrateCharacter(await ilse(request, BRUNA)), catalogo());
  await expect(page.locator('[data-stat="speed"] [data-field="value"]')).toHaveText(String(ficha.speed));
  await expect(page.locator('[data-stat="initiative"] [data-field="value"]')).toHaveText(
    signed(ficha.initiative),
  );

  // Limpia la ficha para el resto de la corrida.
  for (const id of ['poisoned', 'stunned']) await page.locator(`[data-condition="${id}"]`).click();
  await page.getByRole('button', { name: 'Bajar un nivel de cansancio' }).click();
  await expect(page.locator('[data-save-state="saved"]')).toBeVisible();
});

const EDITOR = `/personajes/${ILSE}/conjuros/cleric`;

test('preparar conjuros desde la ficha guarda lo del motor y «Deshacer» vuelve a guardar la de antes', async ({
  page,
  request,
}) => {
  const antes = await ilse(request);
  const vista = spellEditView(antes, catalogo(), 'cleric')!;
  const quitar = vista.chosenSpells[0]!;
  const poner = vista.spells.find((o) => !vista.chosenSpells.includes(o.id))!.id;
  const esperado = segunMotor(antes, {
    type: 'setClassSpells',
    classId: 'cleric',
    cantrips: vista.chosenCantrips,
    spells: [...vista.chosenSpells.slice(1), poner],
  });

  await page.goto(COMBATE);
  await page.locator('[data-action="edit-spells"]').click();
  await expect(page).toHaveURL(EDITOR);
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Preparar conjuros · Clérigo');
  const guardar = page.getByRole('button', { name: 'Guardar', exact: true });
  await expect(guardar).toBeDisabled();
  await page.locator(`[data-chip="${quitar}"]`).click();
  await page.locator(`[data-option="${poner}"]`).click();
  const enviado = await proximoGuardado(page, () => guardar.click());
  expect(enviado).toEqual(esperado);
  expect(await ilse(request)).toEqual(esperado);
  await expect(page).toHaveURL(COMBATE);
  await expect(page.getByText('Conjuros guardados.', { exact: true })).toBeVisible();

  const vuelta = await proximoGuardado(page, () => page.getByRole('button', { name: 'Deshacer' }).click());
  expect(vuelta).toEqual(migrateCharacter(antes));

  // Al recargar el editor lee lo guardado: lo que se sacó vuelve a estar.
  await page.goto(EDITOR);
  await expect(page.locator(`[data-chip="${quitar}"]`)).toBeVisible();
  await expect(page.locator(`[data-chip="${poner}"]`)).toHaveCount(0);
});

test('cambiar el truco innato se confirma con «Cambiar» y guarda lo del motor', async ({ page, request }) => {
  const ELFO = 'elfo-de-humo';
  const antes = await ilse(request, ELFO);
  const innato = computeSheet(antes, catalogo()).innateSpells.find((s) => s.replaceableFrom.length > 0)!;
  const otro = innateCantripOptions(antes, catalogo(), innato.grantedSpellId).find(
    (o) => o.id !== innato.grantedSpellId,
  )!;
  const esperado = segunMotor(antes, { type: 'setInnateCantrip', granted: innato.grantedSpellId, spell: otro.id });
  const escrituras = vigilarEscrituras(page);

  await page.goto(`/personajes/${ELFO}/combate`);
  await page.locator('[data-tab="innate"]').click();
  await page.locator('[data-spell-group="innate"]').getByRole('button', { name: innato.name }).click();
  await page.locator('[data-action="swap-innate"]').click();
  const dialogo = page.getByRole('dialog');
  const cambiar = dialogo.getByRole('button', { name: 'Cambiar', exact: true });
  await expect(cambiar).toBeDisabled();
  await dialogo.locator(`[data-option="${otro.id}"]`).click();
  // Elegir no guarda ni cierra: lo hace «Cambiar».
  await expect(cambiar).toBeEnabled();
  expect(escrituras).toEqual([]);
  const enviado = await proximoGuardado(page, () => cambiar.click(), ELFO);
  expect(enviado).toEqual(esperado);
  expect(await ilse(request, ELFO)).toEqual(esperado);
  await expect(page.getByText(`Truco cambiado a ${otro.name}.`, { exact: true })).toBeVisible();
});

test('vincular el arma de pacto la crea con lo del motor y se relee al recargar', async ({ page, request }) => {
  const BRUJO = 'brujo-de-humo';
  const antes = await ilse(request, BRUJO);
  const cupo = computeSheet(antes, catalogo()).targetChoiceSlots[0]!;
  const arma = cupo.creatableWeaponIds[0]!;
  const esperado = segunMotor(antes, { type: 'createEffectTarget', group: cupo.groupId, weapon: arma });
  const escrituras = vigilarEscrituras(page);

  await page.goto(`/personajes/${BRUJO}/inventario`);
  const boton = page.locator(`[data-action="target-${cupo.groupId}"]`);
  await expect(boton).toContainText('(0/1)');
  await boton.click();
  const dialogo = page.getByRole('dialog');
  const vincular = dialogo.getByRole('button', { name: 'Vincular', exact: true });
  await expect(vincular).toBeDisabled();
  await dialogo.locator(`[data-option="weapon:${arma}"]`).click();
  // Elegir no guarda ni cierra: lo hace «Vincular».
  await expect(vincular).toBeEnabled();
  expect(escrituras).toEqual([]);
  const enviado = await proximoGuardado(page, () => vincular.click(), BRUJO);
  expect(enviado).toEqual(esperado);
  expect(await ilse(request, BRUJO)).toEqual(esperado);

  await page.reload();
  await expect(page.locator(`[data-action="target-${cupo.groupId}"]`)).toContainText('(1/1)');
});

test('elegir un plano, replicarlo y quitar la réplica guardan lo del motor, y «Deshacer» guarda la de antes', async ({
  page,
  request,
}) => {
  const ARTIFICE = 'artifice-de-humo';
  const antes = await ilse(request, ARTIFICE);
  // Un plano que no pide objeto base: la réplica se crea sin diálogo.
  const plan = magicPlansView(antes, catalogo())!.options.find((o) => o.baseItemKind === null)!;
  const elegido = segunMotor(antes, { type: 'setMagicItemPlan', item: plan.id, value: true });
  const replicado = segunMotor(elegido, { type: 'replicateItem', item: plan.id });
  const entrada = (replicado.inventory as { entryId: string }[])[0]!.entryId;
  const sinReplica = segunMotor(replicado, { type: 'removeItem', entry: entrada });

  await page.goto(`/personajes/${ARTIFICE}/planos`);
  expect(await proximoGuardado(page, () => page.locator(`[data-option="${plan.id}"]`).click(), ARTIFICE)).toEqual(elegido);
  expect(await ilse(request, ARTIFICE)).toEqual(elegido);

  await page.locator('[data-tab="replicas"]').click();
  const accion = page.locator(`[data-replica="${plan.id}"]`);
  await expect(accion).toHaveText('Crear réplica');
  expect(await proximoGuardado(page, () => accion.click(), ARTIFICE)).toEqual(replicado);
  expect(await ilse(request, ARTIFICE)).toEqual(replicado);

  await expect(accion).toHaveText('Quitar réplica');
  expect(await proximoGuardado(page, () => accion.click(), ARTIFICE)).toEqual(sinReplica);
  const vuelta = await proximoGuardado(page, () => page.getByRole('button', { name: 'Deshacer' }).click(), ARTIFICE);
  expect(vuelta).toEqual(replicado);
  expect(await ilse(request, ARTIFICE)).toEqual(replicado);
});

test('transformarse en lobo y volver guardan lo que da el motor', async ({ page, request }) => {
  const DRUIDA = 'druida-de-humo';
  const antes = await ilse(request, DRUIDA);
  const transformado = segunMotor(antes, { type: 'enterWildShape', creature: 'wolf' });
  const vuelta = segunMotor(transformado, { type: 'leaveWildShape' });

  await page.goto(`/personajes/${DRUIDA}/combate`);
  await page.locator('[data-stat="wild-shape"] button').click();
  const enviado = await proximoGuardado(
    page,
    () => page.getByRole('dialog').getByRole('button', { name: 'Transformarse' }).click(),
    DRUIDA,
  );
  expect(enviado).toEqual(transformado);
  // Transformado, los ataques son los de la bestia.
  await expect(page.locator('[data-attack="wolf"]').first()).toBeVisible();

  const fin = await proximoGuardado(page, () => page.locator('[data-stat="wild-shape"] button').click(), DRUIDA);
  expect(fin).toEqual(vuelta);
});

test('invocar un familiar y despedirlo guardan lo que da el motor', async ({ page, request }) => {
  const DRUIDA = 'druida-de-humo';
  const antes = await ilse(request, DRUIDA);
  // Su única opción es el familiar del Compañero Salvaje, la primera forma es el
  // murciélago, y se paga con un uso de Forma Salvaje (le quedan después del lobo).
  const invocado = segunMotor(antes, { type: 'summonCompanion', option: 'familiar', creature: 'bat', free: true });
  const despedido = segunMotor(invocado, { type: 'dismissCompanion', index: 0 });

  await page.goto(`/personajes/${DRUIDA}/combate`);
  await page.locator('[data-action="summon"]').click();
  await page.locator('[data-free] button').click();
  const enviado = await proximoGuardado(
    page,
    () => page.getByRole('dialog').getByRole('button', { name: 'Invocar', exact: true }).click(),
    DRUIDA,
  );
  expect(enviado).toEqual(invocado);

  await page.locator('[data-companion="0"] button').first().click();
  const fin = await proximoGuardado(
    page,
    () => page.locator('[data-companion="0"]').getByRole('button', { name: 'Despedir', exact: true }).click(),
    DRUIDA,
  );
  expect(fin).toEqual(despedido);
});

test('un aviso del motor lleva a la pantalla de elecciones, y elegir guarda lo que da el motor', async ({ page, request }) => {
  const ELFA = 'elfa-de-humo';
  const antes = await ilse(request, ELFA);

  await page.goto(`/personajes/${ELFA}/personaje`);
  await page.locator('[data-action="review-warnings"]').click();
  await page.locator('[data-resolve="lineage_pending"]').click();

  const enviado = await proximoGuardado(page, () => page.locator('[data-option="elf-high"]').click(), ELFA);
  expect(enviado).toEqual(segunMotor(antes, { type: 'setLineage', lineage: 'elf-high' }));
});

test('escribir el trasfondo guarda lo que da el motor', async ({ page, request }) => {
  const antes = await ilse(request);
  const text = '## Antes del pacto\n\nCopiaba manuscritos en la biblioteca de Lenn.';

  await page.goto(`/personajes/${ILSE}/diario`);
  await page.locator('[data-action="edit-background"]').click();
  const enviado = await proximoGuardado(page, async () => {
    await page.locator('[data-field="background-input"]').fill(text);
    await page.locator('[data-action="edit-background"]').click();
  });
  expect(enviado).toEqual(segunMotor(antes, { type: 'setBackground', text }));
});

test('subir un retrato guarda lo que da el motor', async ({ page, request }) => {
  const antes = await ilse(request);
  // Un PNG de 1×1: al servidor le alcanza la cabecera (`sniffPortraitImageType`).
  const png = Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAwS2OUAAAAABJRU5ErkJggg==',
    'base64',
  );

  await page.goto(`/personajes/${ILSE}/retrato`);
  // Con proveedores la pantalla abre en Generar: se pasa a Subir.
  await page.locator('[data-tab="upload"]').click();
  const enviado = await proximoGuardado(page, () =>
    page.locator('[data-field="portrait-file"]').setInputFiles({ name: 'retrato.png', mimeType: 'image/png', buffer: png }),
  );
  expect(enviado).toEqual(segunMotor(antes, { type: 'addPortrait', key: enviado.portraitPaths![0] }));
});

test('renombrar desde la lista guarda lo que da el motor', async ({ page, request }) => {
  const antes = await ilse(request);
  const nuevo = 'Ilse de las Cenizas';

  // Por el menú ⋮ de la tarjeta; devuelve lo que viajó en el PUT.
  async function renombrar(actual: string, nombre: string): Promise<CharacterJson> {
    await page.locator(`[data-character="${ILSE}"]`).getByRole('button', { name: `Acciones de ${actual}` }).click();
    await page.getByRole('menuitem', { name: 'Renombrar' }).click();
    await page.locator('[data-field="rename"]').fill(nombre);
    const put = page.waitForRequest((r) => r.method() === 'PUT' && r.url().endsWith(`/api/characters/${ILSE}`));
    await page.getByRole('button', { name: 'Guardar', exact: true }).click();
    const enviado = ((await put).postDataJSON() as { character: CharacterJson }).character;
    await expect(page.getByRole('dialog')).toBeHidden();
    return enviado;
  }

  await page.goto('/');
  const enviado = await renombrar(antes.name, nuevo);
  expect(enviado).toEqual(segunMotor(antes, { type: 'rename', name: nuevo }));
  expect((await ilse(request)).name).toBe(nuevo);

  // Se deja el nombre original: las otras pruebas de esta cuenta lo leen.
  await renombrar(nuevo, antes.name);
  expect((await ilse(request)).name).toBe(antes.name);
});

test('compartir: el código se canjea, el aviso llega y dejar de compartir avisa al DM', async ({ page, request }) => {
  const { name } = await ilse(request);

  await page.goto(`/personajes/${ILSE}/personaje`);
  await page.getByRole('button', { name: 'Compartir' }).click();
  await page.getByRole('button', { name: 'Generar código' }).click();
  const code = (await page.locator('[data-field="share-code"]').textContent())!;

  // El DM es la cuenta que solo se usa por API: sus avisos no aparecen en
  // ninguna pantalla ni chocan con las pruebas que corren en paralelo.
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_SOLO_API}` } };
  await request.post('/api/campaigns', { ...comoDm, data: { campaign: { id: 'mesa-de-compartir', name: 'Mesa de Compartir' } } });
  await request.post('/api/campaigns/mesa-de-compartir/members', { ...comoDm, data: { code } });

  await page.reload();
  await expect(page.getByText(`«${name}» se sumó a la campaña «Mesa de Compartir».`, { exact: true })).toBeVisible();
  // Marcado visto: no vuelve a la próxima entrada.
  await expect
    .poll(async () => (await api<{ events: unknown[] }>(request, '/api/events', TOKEN_ESCRITURA)).events)
    .toEqual([]);

  await page.getByRole('button', { name: 'Compartir' }).click();
  await page.getByRole('button', { name: 'Dejar de compartir con Mesa de Compartir' }).click();
  await page.getByRole('button', { name: 'Dejar de compartir', exact: true }).click();
  await expect(page.getByText('Ya no se comparte con Mesa de Compartir.', { exact: true })).toBeVisible();

  const { events } = await api<{ events: { kind: string }[] }>(request, '/api/events', TOKEN_SOLO_API);
  expect(events.map((e) => e.kind)).toContain('character_unlinked_by_owner');
});

test('Mesa: crear campaña, sumar con un código, conceder, echar y borrar sin tocar la ficha del jugador', async ({ page, request }) => {
  // El jugador es la cuenta que solo se usa por API: sus avisos no aparecen en
  // ninguna pantalla ni chocan con las pruebas que corren en paralelo.
  const comoJugador = { headers: { cookie: `dnd_session=${TOKEN_SOLO_API}` } };
  // Sin Inspiración Heroica: con ella, «Conceder» queda apagado en el menú, y
  // la de Ilse depende de lo que dejaron las pruebas anteriores.
  const base = await ilse(request);
  const creado = await request.post('/api/characters', {
    ...comoJugador,
    data: {
      character: { ...base, combat: { ...base.combat, heroicInspiration: false }, id: 'pj-de-la-mesa', name: 'Pj de la Mesa' },
    },
  });
  const pjId = ((await creado.json()) as { character: { id: string } }).character.id;
  const { code } = (await (await request.post(`/api/characters/${pjId}/share`, comoJugador)).json()) as { code: string };
  const fichaDelJugador = async () =>
    JSON.stringify(
      (await api<{ characters: { character: PersonajeApi }[] }>(request, '/api/characters', TOKEN_SOLO_API)).characters.find(
        (c) => c.character.id === pjId,
      ),
    );
  const antes = await fichaDelJugador();
  const eventos = async () =>
    (await api<{ events: { kind: string }[] }>(request, '/api/events', TOKEN_SOLO_API)).events.map((e) => e.kind);

  await page.goto('/dm');
  await page.getByRole('button', { name: 'Crear campaña', exact: true }).click();
  await page.locator('[data-field="campaign-name"]').fill('Mesa de la Prueba');
  await page.getByRole('button', { name: 'Guardar', exact: true }).click();
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Mesa de la Prueba');

  await page.locator('[data-action="add-member"]').click();
  await page.locator('[data-field="member-code"]').fill(code);
  await page.getByRole('button', { name: 'Sumar', exact: true }).click();
  const tarjeta = page.locator(`[data-member="${pjId}"]`);
  await expect(tarjeta).toBeVisible();

  await tarjeta.locator('[data-action="member-actions"]').click();
  await page.getByRole('menuitem', { name: 'Conceder Inspiración Heroica' }).click();
  await expect.poll(eventos).toContain('heroic_inspiration_granted');

  await tarjeta.locator('[data-action="member-actions"]').click();
  await page.getByRole('menuitem', { name: 'Echar de la mesa' }).click();
  await page.getByRole('button', { name: 'Echar personaje', exact: true }).click();
  await expect(tarjeta).toHaveCount(0);
  await expect.poll(eventos).toContain('character_unlinked_by_dm');

  // La frontera: el DM avisa y corta el vínculo, pero no escribe la ficha ajena.
  expect(await fichaDelJugador()).toBe(antes);

  await page.locator('[data-action="campaign-actions"]').click();
  await page.getByRole('menuitem', { name: 'Borrar campaña' }).click();
  await page.getByRole('button', { name: 'Borrar campaña', exact: true }).click();
  await expect(page.getByText('Prepará tu primera mesa', { exact: true })).toBeVisible();
});

test('Capítulos: crear, empezar, escribir una nota y cerrar con un objeto llega al jugador sin tocar su ficha', async ({ page, request }) => {
  // El jugador es la cuenta que solo se usa por API. Esa cuenta no puede abrir
  // la pantalla de la bandeja, así que acepta por las mismas rutas que usa la
  // pantalla (`claim` y `DELETE`); la tarjeta «El DM te dio» no se prueba acá.
  const comoJugador = { headers: { cookie: `dnd_session=${TOKEN_SOLO_API}` } };
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  const fichasDelJugador = () =>
    api<{ characters: { character: PersonajeApi }[] }>(request, '/api/characters', TOKEN_SOLO_API);
  // La ficha que dejó la prueba de la Mesa, o una nueva si corre sola.
  let pjId = 'pj-de-la-mesa';
  if (!(await fichasDelJugador()).characters.some((c) => c.character.id === pjId)) {
    const creado = await request.post('/api/characters', {
      ...comoJugador,
      data: { character: { ...(await ilse(request)), id: pjId, name: 'Pj de la Mesa' } },
    });
    pjId = ((await creado.json()) as { character: { id: string } }).character.id;
  }
  const { code } = (await (await request.post(`/api/characters/${pjId}/share`, comoJugador)).json()) as { code: string };
  await request.post('/api/campaigns', { ...comoDm, data: { campaign: { id: 'mesa-de-capitulos', name: 'Mesa de Capítulos' } } });
  await request.post('/api/campaigns/mesa-de-capitulos/members', { ...comoDm, data: { code } });
  const fichaDelJugador = async () =>
    JSON.stringify((await fichasDelJugador()).characters.find((c) => c.character.id === pjId));
  const antes = await fichaDelJugador();

  // Un objeto cualquiera del catálogo que no sea plantilla ni mágico.
  const objeto = catalogo().items.find(
    (i) => i.category === 'gear' && typeof i.baseItemKind !== 'string' && typeof i.rarity !== 'string',
  )!;
  const nombre = objeto.name as string;

  await page.goto('/dm/campanas/mesa-de-capitulos/capitulos');
  await page.locator('[data-action="new-chapter"]').click();
  await page.locator('[data-field="chapter-name"]').fill('La Puerta de Ceniza');
  await page.getByRole('button', { name: 'Guardar', exact: true }).click();
  const capitulo = page.locator('[data-chapter]');
  await expect(capitulo).toHaveAttribute('data-status', 'pending');

  await page.locator('[data-action="start-chapter"]').click();
  await expect(capitulo).toHaveAttribute('data-status', 'open');

  await page.locator('[data-action="open-chapter"]').click();
  await page.locator('[data-action="write-note"]').click();
  await page.locator('[data-field="note-title"]').fill('Lo que Garrick no dijo');
  await page.getByRole('button', { name: 'Guardar', exact: true }).click();
  await expect(page.locator('[data-entry="note"]')).toContainText('Lo que Garrick no dijo');

  await page.goto('/dm/campanas/mesa-de-capitulos/capitulos');
  await page.locator('[data-action="close-chapter"]').click();
  // El oro y los objetos se deciden al cerrar, no al editar el capítulo.
  await page.locator('[data-field="chapter-gold"]').fill('50');
  await page.locator('[data-action="add-close-item"]').click();
  await page.locator('[data-field="item-picker-search"]').fill(nombre);
  await page.getByRole('button', { name: `Agregar: ${nombre}`, exact: true }).click();
  await page.getByRole('button', { name: 'Listo', exact: true }).click();
  const cierre = page.getByRole('dialog');
  await cierre.getByRole('button', { name: 'Pj de la Mesa', exact: true }).click();
  await cierre.getByRole('button', { name: 'Cerrar capítulo', exact: true }).click();
  await expect(capitulo).toHaveAttribute('data-status', 'closed');

  // El aviso lleva el oro y dice que hay objetos esperando.
  await expect
    .poll(async () => {
      const { events } = await api<{ events: { kind: string; payload: { grantsGold?: number; hasGrants?: boolean } }[] }>(
        request,
        '/api/events',
        TOKEN_SOLO_API,
      );
      return events.some((e) => e.kind === 'chapter_completed' && e.payload.grantsGold === 50 && e.payload.hasGrants === true);
    })
    .toBe(true);

  // La frontera: el reparto no escribe la ficha ajena.
  expect(await fichaDelJugador()).toBe(antes);

  // El jugador acepta por las rutas de la pantalla: el objeto está en su
  // bandeja, `claim` lo devuelve y `DELETE` lo saca.
  const { grants } = await api<{ grants: { id: string; name: string }[] }>(
    request,
    `/api/characters/${pjId}/item-grants`,
    TOKEN_SOLO_API,
  );
  expect(grants.map((g) => g.name)).toEqual([nombre]);
  const aceptado = await request.post(`/api/item-grants/${grants[0]!.id}/claim`, comoJugador);
  expect(((await aceptado.json()) as { itemId: string }).itemId).toBe(objeto.id);
  expect((await request.delete(`/api/item-grants/${grants[0]!.id}`, comoJugador)).ok()).toBe(true);
  expect((await api<{ grants: unknown[] }>(request, `/api/characters/${pjId}/item-grants`, TOKEN_SOLO_API)).grants).toEqual([]);

  // La prueba de la Mesa espera que esta cuenta no tenga campañas.
  await request.delete('/api/campaigns/mesa-de-capitulos', comoDm);
});

test('Guion: empezarlo en un capítulo, sumar un hito y una nota guarda lo que arma el motor', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  await request.post('/api/campaigns', { ...comoDm, data: { campaign: { id: 'mesa-de-guion', name: 'Mesa del Guion' } } });
  await request.post('/api/campaigns/mesa-de-guion/chapters', { ...comoDm, data: { chapter: { id: 'capitulo-con-guion', name: 'La mina' } } });

  await page.goto('/dm/campanas/mesa-de-guion/capitulos/capitulo-con-guion/guion');
  await page.locator('[data-action="start-script"]').click();
  await page.locator('[data-action="add-milestone"]').click();
  await page.locator('[data-field="milestone-title"]').fill('La entrada');
  await page.getByRole('button', { name: 'Guardar', exact: true }).click();
  // El hito nuevo llega plegado: se despliega a pedido.
  await page.locator('[data-milestone] button[aria-expanded="false"]').click();
  await page.locator('[data-action="add-to-milestone"]').click();
  await page.getByRole('menuitem', { name: 'Lore', exact: true }).click();
  await page.locator('[data-field="note-title"]').fill('La expedición');
  await page.locator('[data-field="note-body"]').fill('Partió hace un año.');
  await page.getByRole('button', { name: 'Guardar', exact: true }).click();

  await expect
    .poll(async () => {
      const { script } = await api<{ script: { steps: { title: string; notes: { kind: string; title: string; body: string }[] }[] } | null }>(
        request,
        '/api/campaigns/mesa-de-guion/chapters/capitulo-con-guion/script',
        TOKEN_ESCRITURA,
      );
      return script?.steps.map((s) => [s.title, s.notes.map((n) => [n.kind, n.title, n.body])]);
    })
    .toEqual([['La entrada', [['lore', 'La expedición', 'Partió hace un año.']]]]);

  // En juego, marcar el primer hito deja el segundo como actual.
  await page.locator('[data-action="add-milestone"]').click();
  await page.locator('[data-field="milestone-title"]').fill('El derrumbe');
  await page.getByRole('button', { name: 'Guardar', exact: true }).click();
  await page.locator('[data-action="script-mode"][data-mode="play"]').click();
  await page.locator('[data-action="reach-milestone"]').click();

  await expect
    .poll(async () => {
      const { script, progress, view } = await api<{
        script: { steps: { id: string; title: string }[] };
        progress: { reached: string[] };
        view: { currentId: string | null };
      }>(request, '/api/campaigns/mesa-de-guion/chapters/capitulo-con-guion/script', TOKEN_ESCRITURA);
      const titulo = (id: string | null) => script.steps.find((s) => s.id === id)?.title;
      return [progress.reached.map(titulo), titulo(view.currentId)];
    })
    .toEqual([['La entrada'], 'El derrumbe']);

  await request.delete('/api/campaigns/mesa-de-guion', comoDm);
});

test('escenas de música: el enlace ajeno no se guarda, y crear, borrar y deshacer escriben la campaña', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  await request.post('/api/campaigns', { ...comoDm, data: { campaign: { id: 'mesa-de-musica', name: 'Mesa de Música' } } });
  const escenas = async () =>
    (await api<{ campaigns: { id: string; musicScenes?: { name: string; offerOnCombat?: boolean }[] }[] }>(request, '/api/campaigns', TOKEN_ESCRITURA))
      .campaigns.find((c) => c.id === 'mesa-de-musica')?.musicScenes ?? [];

  await page.goto('/dm/campanas/mesa-de-musica/mesa');
  await page.getByRole('button', { name: 'Música', exact: true }).click();
  await page.locator('[data-action="new-scene"]').click();
  const dialogo = page.getByRole('dialog');
  await dialogo.locator('[data-field="scene-name"]').fill('Cripta');

  // Lo que fallaría en la mesa no se guarda, y el diálogo sigue abierto.
  await dialogo.locator('[data-field="scene-url"]').fill('https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC');
  await dialogo.getByRole('button', { name: 'Guardar', exact: true }).click();
  await expect(dialogo.getByText('El enlace tiene que ser de YouTube o YouTube Music.', { exact: true })).toBeVisible();

  await dialogo.locator('[data-field="scene-url"]').fill('https://www.youtube.com/watch?v=dQw4w9WgXcQ');
  await dialogo.getByRole('switch').click();
  await dialogo.getByRole('button', { name: 'Guardar', exact: true }).click();
  await expect.poll(async () => (await escenas()).map((e) => [e.name, e.offerOnCombat])).toEqual([['Cripta', true]]);

  await page.locator('[data-action="scene-actions"]').click();
  await page.getByRole('menuitem', { name: 'Borrar', exact: true }).click();
  await expect.poll(escenas).toEqual([]);
  await page.getByRole('button', { name: 'Deshacer', exact: true }).click();
  await expect.poll(async () => (await escenas()).map((e) => e.name)).toEqual(['Cripta']);

  // La prueba de la Mesa espera que esta cuenta no tenga campañas.
  await request.delete('/api/campaigns/mesa-de-musica', comoDm);
});

test('PNJ de la mesa: traer de la biblioteca, cambiar el estado y quitar', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  await request.post('/api/campaigns', { ...comoDm, data: { campaign: { id: 'mesa-de-pnj', name: 'Mesa de PNJ' } } });
  const creado = await request.post('/api/npcs', { ...comoDm, data: { npc: { id: 'nuevo', name: 'Bruna la Barquera', sheetKind: 'none' } } });
  expect(creado.ok()).toBe(true);
  const { npc } = (await creado.json()) as { npc: { id: string } };
  const vinculo = async () =>
    (await api<{ npcs: { npc: { id: string }; status: string }[] }>(request, '/api/campaigns/mesa-de-pnj/npcs', TOKEN_ESCRITURA)).npcs.find(
      (e) => e.npc.id === npc.id,
    );

  await page.goto('/dm/campanas/mesa-de-pnj/pnj');
  await page.locator('[data-action="bring-npcs"]').click();
  const dialogo = page.getByRole('dialog');
  await dialogo.locator(`[data-option="${npc.id}"]`).click();
  await dialogo.getByRole('button', { name: 'Sumar', exact: true }).click();
  const tarjeta = page.locator(`[data-npc="${npc.id}"]`);
  await expect(tarjeta).toBeVisible();
  expect((await vinculo())?.status).toBe('alive');

  await tarjeta.locator('[data-status-option="dead"]').click();
  await expect.poll(async () => (await vinculo())?.status).toBe('dead');

  await tarjeta.locator('[data-action="npc-actions"]').click();
  await page.getByRole('menuitem', { name: 'Quitar de esta campaña', exact: true }).click();
  await page.getByRole('dialog').getByRole('button', { name: 'Quitar', exact: true }).click();
  await expect(tarjeta).toHaveCount(0);
  expect(await vinculo()).toBeUndefined();

  await request.delete('/api/campaigns/mesa-de-pnj', comoDm);
  await request.delete(`/api/npcs/${npc.id}`, comoDm);
});

test('Nuevo PNJ: guarda el bloque que da el motor, abre la ficha y se puede borrar', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  const criatura = catalogo().creatures.find((c) => /^\d+$/.test(String(c.ac)) && /^\d+$/.test(String(c.hp)))!;

  await page.goto('/dm/pnj');
  await page.locator('[data-action="new-npc"]').click();
  const dialogo = page.getByRole('dialog');
  await dialogo.locator('[data-field="npc-name"]').fill('Bruna la Barquera');
  await dialogo.locator('[data-option="kind-block"]').click();
  await dialogo.getByRole('searchbox').fill(criatura.name as string);
  await dialogo.locator(`[data-option="${criatura.id as string}"]`).click();
  await dialogo.getByRole('button', { name: 'Crear', exact: true }).click();

  await page.waitForURL(/\/dm\/pnj\/npc-/);
  const id = new URL(page.url()).pathname.split('/').pop()!;
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Bruna la Barquera');

  const { npc } = await api<{ npc: { sheetKind: string; baseCreatureId: string; block: { ac: string; hp: string } } }>(request, `/api/npcs/${id}`, TOKEN_ESCRITURA);
  expect(npc.sheetKind).toBe('block');
  expect(npc.baseCreatureId).toBe(criatura.id);
  expect(npc.block.ac).toBe(String(criatura.ac));
  expect(npc.block.hp).toBe(String(criatura.hp));

  await page.locator('[data-action="npc-menu"]').click();
  await page.getByRole('menuitem', { name: 'Borrar PNJ', exact: true }).click();
  await page.getByRole('dialog').getByRole('button', { name: 'Borrar PNJ', exact: true }).click();
  await page.waitForURL(/\/dm\/pnj$/);
  expect((await request.get(`/api/npcs/${id}`, comoDm)).status()).toBe(404);
});

test('Ficha de un PNJ: nombre, voz, tag, trasfondo y nota se guardan en su documento', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  const creado = await request.post('/api/npcs', { ...comoDm, data: { npc: { id: 'nuevo', name: 'Bruna', sheetKind: 'none' } } });
  const { npc } = (await creado.json()) as { npc: { id: string } };
  const guardado = async () =>
    (await api<{ npc: { name: string; speech?: string; tags?: string[]; background?: string; notes?: { title: string }[] } }>(request, `/api/npcs/${npc.id}`, TOKEN_ESCRITURA)).npc;

  await page.goto(`/dm/pnj/${npc.id}`);

  await page.locator('[data-action="npc-rename"]').click();
  await page.locator('[data-field="rename"]').fill('Bruna la Barquera');
  await page.getByRole('dialog').getByRole('button', { name: 'Guardar', exact: true }).click();
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Bruna la Barquera');
  await expect.poll(async () => (await guardado()).name).toBe('Bruna la Barquera');

  await page.locator('[data-action="npc-speech"]').click();
  await page.locator('[data-field="npc-speech"]').fill('Cobra por adelantado.');
  await page.getByRole('dialog').getByRole('button', { name: 'Guardar', exact: true }).click();
  await expect.poll(async () => (await guardado()).speech).toBe('Cobra por adelantado.');

  await page.locator('[data-action="add-tag"]').click();
  await page.locator('[data-field="npc-tag"]').fill('Río');
  await page.getByRole('dialog').getByRole('button', { name: 'Sumar', exact: true }).click();
  await expect.poll(async () => (await guardado()).tags).toEqual(['Río']);

  await page.locator('[data-action="edit-background"]').click();
  await page.locator('[data-field="background-input"]').fill('Cruzó el río mil veces.');
  await page.locator('[data-action="edit-background"]').click();
  await expect.poll(async () => (await guardado()).background).toBe('Cruzó el río mil veces.');

  await page.locator('[data-action="add-entry"]').first().click();
  await page.locator('[data-field="entry-title"]').fill('Le debe al gremio');
  await page.getByRole('dialog').getByRole('button', { name: 'Guardar', exact: true }).click();
  await expect.poll(async () => (await guardado()).notes?.map((n) => n.title)).toEqual(['Le debe al gremio']);

  await request.delete(`/api/npcs/${npc.id}`, comoDm);
});

test('subir el retrato de un PNJ lo guarda en su documento', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  const creado = await request.post('/api/npcs', { ...comoDm, data: { npc: { id: 'nuevo', name: 'Bruna', sheetKind: 'none' } } });
  const { npc } = (await creado.json()) as { npc: { id: string } };
  // Un PNG de 1×1: al servidor le alcanza la cabecera.
  const png = Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAwS2OUAAAAABJRU5ErkJggg==',
    'base64',
  );

  await page.goto(`/dm/pnj/${npc.id}/retrato`);
  // Con proveedores la pantalla abre en Generar: se pasa a Subir.
  await page.locator('[data-tab="upload"]').click();
  await page.locator('[data-field="portrait-file"]').setInputFiles({ name: 'retrato.png', mimeType: 'image/png', buffer: png });
  await expect
    .poll(async () => (await api<{ npc: { portraitPaths?: string[] } }>(request, `/api/npcs/${npc.id}`, TOKEN_ESCRITURA)).npc.portraitPaths?.length)
    .toBe(1);

  await request.delete(`/api/npcs/${npc.id}`, comoDm);
});

test('Bloque de un PNJ: guarda lo que da el motor y conserva lo que no se edita', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  const criatura = catalogo().creatures.find(
    (c) => (c.actions as { spellcasting?: unknown }[]).some((a) => a.spellcasting) && /^\d+$/.test(String(c.ac)) && /^\d+$/.test(String(c.hp)),
  )!;
  const creado = await request.post('/api/npcs', { ...comoDm, data: { npc: { id: 'nuevo', name: 'Oriel', sheetKind: 'block', block: criatura } } });
  const { npc } = (await creado.json()) as { npc: { id: string } };

  await page.goto(`/dm/pnj/${npc.id}`);
  await page.locator('[data-action="edit-block"]').click();
  await page.locator('[data-field="block-hp"]').fill('99');
  await page.locator('[data-action="block-save"]').click();
  await page.waitForURL(new RegExp(`/dm/pnj/${npc.id}$`));

  const { npc: guardado } = await api<{ npc: { block: { hp: string; kind: string; actions: { spellcasting?: unknown }[] } } }>(request, `/api/npcs/${npc.id}`, TOKEN_ESCRITURA);
  expect(guardado.block.hp).toBe('99');
  expect(guardado.block.kind).toBe(criatura.kind);
  expect(guardado.block.actions.some((a) => a.spellcasting !== undefined)).toBe(true);

  await request.delete(`/api/npcs/${npc.id}`, comoDm);
});

test('Ficha de un PNJ: los PG guardan lo que da el motor en su ficha', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  const creado = await request.post('/api/npcs', {
    ...comoDm,
    data: { npc: { id: 'nuevo', name: 'Bruna con ficha', sheetKind: 'character' }, character: { ...(await ilse(request)), name: 'Bruna con ficha' } },
  });
  const { npc, character } = (await creado.json()) as { npc: { id: string; characterId: string }; character: CharacterJson };

  await page.goto(`/dm/pnj/${npc.id}/ficha/combate`);
  const accion = { type: 'damage', amount: 5 } as const;
  const enviado = await proximoGuardado(
    page,
    async () => {
      await page.getByLabel('Cantidad').fill(String(accion.amount));
      await page.locator('[data-card="hit-points"]').getByRole('button', { name: 'Daño' }).click();
    },
    npc.characterId,
  );
  expect(enviado).toEqual(segunMotor(character, accion));

  // La frontera: el nombre de un PNJ se cambia en su pantalla, no con el lápiz de la ficha.
  await expect(page.getByRole('button', { name: 'Editar nombre' })).toHaveCount(0);

  await request.delete(`/api/npcs/${npc.id}`, comoDm);
});

test('Ficha de un PNJ: subir de nivel guarda lo que da el motor y vuelve a la ruta del PNJ', async ({ page, request }) => {
  const comoDm = { headers: { cookie: `dnd_session=${TOKEN_ESCRITURA}` } };
  // Bruna (bárbara de nivel 3): la subida más corta, sin elecciones de conjuros.
  const creado = await request.post('/api/npcs', {
    ...comoDm,
    data: {
      npc: { id: 'nuevo', name: 'Bruna sube', sheetKind: 'character' },
      character: { ...(await ilse(request, 'bruna-de-humo')), name: 'Bruna sube' },
    },
  });
  const { npc, character } = (await creado.json()) as { npc: { id: string; characterId: string }; character: CharacterJson };
  const senda = levelUpView(character, catalogo(), { classId: 'barbarian' }).subclassOptions[0]!;
  const esperado = segunMotor(character, {
    type: 'levelUp',
    draft: { classId: 'barbarian', subclassId: senda.id, abilityA: 'strength' },
  });

  await page.goto(`/dm/pnj/${npc.id}/ficha`);
  await page.locator('[data-action="npc-level-up"]').click();
  await page.getByRole('button', { name: 'Empezar' }).click();
  await page.getByRole('button', { name: 'Continuar' }).click();
  await page.getByRole('radio', { name: new RegExp(`^${senda.name}`) }).click();
  await page.getByRole('button', { name: 'Continuar' }).click();
  await page.getByRole('radio', { name: /^Fuerza/ }).click();
  await page.getByRole('button', { name: 'Continuar' }).click();
  const enviado = await proximoGuardado(
    page,
    async () => {
      await page.getByRole('button', { name: 'Subir a nivel 4' }).click();
      await page.getByRole('dialog').getByRole('button', { name: 'Confirmar', exact: true }).click();
    },
    npc.characterId,
  );
  expect(enviado).toEqual(esperado);
  await expect(page).toHaveURL(new RegExp(`/dm/pnj/${npc.id}/ficha/personaje$`));

  await request.delete(`/api/npcs/${npc.id}`, comoDm);
});
