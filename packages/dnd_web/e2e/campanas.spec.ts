import { expect, test } from '@playwright/test';
import { api, TOKEN, TOKEN_DM, TOKEN_SOLO_API } from './helpers';

test.use({ locale: 'es-AR' });

const ELSBETH = 'elsbeth-de-humo';
// Lo que el jugador ve de sus campañas: la pestaña Campaña de su ficha.
const FICHA = `/personajes/${ELSBETH}/campana`;

// Lo que el DM sembró y el jugador no tiene que ver (ver `e2e_server.dart`).
const SOLO_DEL_DM = [
  'Tema secreto del DM',
  'escena-secreta',
  'Nota reservada del DM',
  'Nota privada',
  'Garrick el Tabernero',
  'El Concilio de Brasas',
  'subió a nivel',
  'levelUps',
  'encounterLogs',
];

test('nada del DM llega al jugador: ni en lo que manda la API ni en la pestaña Campaña', async ({
  context,
  page,
  request,
  baseURL,
}) => {
  await context.addCookies([{ name: 'dnd_session', value: TOKEN, url: baseURL! }]);
  const { campaigns } = await api<{ campaigns: { campaign: { name: string } }[] }>(
    request,
    `/api/characters/${ELSBETH}/campaigns`,
  );

  await page.goto(FICHA);
  await expect(page.getByRole('heading', { level: 2, name: campaigns[0]!.campaign.name })).toBeVisible();

  const crudo = JSON.stringify(campaigns);
  const texto = await page.locator('body').innerText();
  for (const secreto of SOLO_DEL_DM) {
    expect(crudo, `la API manda «${secreto}»`).not.toContain(secreto);
    expect(texto, `la pantalla muestra «${secreto}»`).not.toContain(secreto);
  }
});

test('el jugador ve el capítulo en curso y la nota que el DM compartió, y nada de lo privado', async ({
  context,
  page,
  request,
  baseURL,
}) => {
  await context.addCookies([{ name: 'dnd_session', value: TOKEN, url: baseURL! }]);
  const { campaigns } = await api<{
    campaigns: { currentChapter: { name: string } | null; sharedNotes: { id: string }[] }[];
  }>(request, `/api/characters/${ELSBETH}/campaigns`);

  // La API: el capítulo en marcha y solo la nota marcada, no la privada.
  expect(campaigns[0]!.currentChapter?.name).toBe('El Valle Hueco');
  expect(campaigns[0]!.sharedNotes.map((n) => n.id)).toEqual(['nota-de-la-mesa']);
  expect(JSON.stringify(campaigns)).not.toContain('Nota reservada del DM');

  // La pantalla: lo compartido se lee, lo privado no.
  await page.goto(FICHA);
  await expect(page.getByText('El Valle Hueco', { exact: true })).toBeVisible();
  await expect(page.getByText('Pista para la mesa', { exact: true })).toBeVisible();
  const texto = await page.locator('body').innerText();
  expect(texto).not.toContain('Nota reservada del DM');
});

test('lo ajeno y lo inexistente responden igual: 404', async ({ page }) => {
  // Ni otra cuenta ni el propio DM de la mesa leen la ficha de Elsbeth por su
  // id; un id que no existe responde lo mismo.
  for (const token of [TOKEN_SOLO_API, TOKEN_DM]) {
    const ajeno = await page.request.get(`/api/characters/${ELSBETH}/campaigns`, {
      headers: { cookie: `dnd_session=${token}` },
    });
    expect(ajeno.status()).toBe(404);
    const inexistente = await page.request.get('/api/characters/no-existe/campaigns', {
      headers: { cookie: `dnd_session=${token}` },
    });
    expect(inexistente.status()).toBe(404);
    expect(await ajeno.text()).toBe(await inexistente.text());
  }
});

test('el mapa: oculto no le llega al jugador, y visible le llega sin el lugar oculto', async ({ request }) => {
  const dm = { cookie: `dnd_session=${TOKEN_DM}` };
  const { campaigns } = await api<{ campaigns: { memberId: string; campaign: { name: string } }[] }>(
    request,
    `/api/characters/${ELSBETH}/campaigns`,
  );
  const { memberId } = campaigns[0]!;
  // Al jugador no le llega el id de la campaña: se busca en la lista de su DM.
  const { campaigns: mesas } = await api<{ campaigns: { id: string; name: string }[] }>(request, '/api/campaigns', TOKEN_DM);
  const campaign = mesas.find((c) => c.name === campaigns[0]!.campaign.name)!;
  const mapas = `/api/campaigns/${campaign.id}/maps`;
  const delJugador = () =>
    request.get(`/api/characters/${ELSBETH}/campaigns/${memberId}/map`, { headers: { cookie: `dnd_session=${TOKEN}` } });

  // La imagen más chica que el servidor acepta: un PNG de 1 × 1.
  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
  const crear = async (name: string) => {
    const creado = await request.post(mapas, { headers: dm, data: { name, image: png, aspect: 1 } });
    expect(creado.ok()).toBe(true);
    return (await creado.json()) as { id: string; map: { fog: { bits: string } }; version: number };
  };
  const { id, map, version } = await crear('Costa');
  const delDm = `${mapas}/${id}`;

  const lugar = (id: string, name: string, hidden: boolean) => ({ id, name, x: 0.5, y: 0.5, hidden, tableText: '' });
  const documento = {
    ...map,
    shared: false,
    places: [lugar('visible', 'Faro a la vista', false), lugar('oculto', 'Cripta escondida', true)],
    // Todo destapado: una grilla de 128 × 128 en cero.
    fog: { ...map.fog, bits: Buffer.alloc(2048).toString('base64') },
  };
  const guardado = await request.put(delDm, { headers: dm, data: { map: documento, version } });
  expect(guardado.ok()).toBe(true);
  expect((await delJugador()).status()).toBe(404);

  const siguiente = ((await guardado.json()) as { version: number }).version;
  await request.put(delDm, { headers: dm, data: { map: { ...documento, shared: true }, version: siguiente } });
  const visto = await delJugador();
  expect(visto.status()).toBe(200);
  const texto = await visto.text();
  expect(texto).toContain('Faro a la vista');
  expect(texto).not.toContain('Cripta escondida');

  // Un segundo mapa en la mesa apaga al primero, y el jugador recibe ese.
  const otro = await crear('Ciudad');
  const enLaMesa = { ...otro.map, shared: true, places: [lugar('puerto', 'Puerto nuevo', false)], fog: documento.fog };
  expect((await request.put(`${mapas}/${otro.id}`, { headers: dm, data: { map: enLaMesa, version: otro.version } })).ok()).toBe(true);
  const { maps } = await api<{ maps: { id: string; shared: boolean }[] }>(request, mapas, TOKEN_DM);
  expect(maps.filter((m) => m.shared).map((m) => m.id)).toEqual([otro.id]);
  const ahora = await (await delJugador()).text();
  expect(ahora).toContain('Puerto nuevo');
  expect(ahora).not.toContain('Faro a la vista');

  for (const mapId of [id, otro.id]) await request.delete(`${mapas}/${mapId}`, { headers: dm });
});
