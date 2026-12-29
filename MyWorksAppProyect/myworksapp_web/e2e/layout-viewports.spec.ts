import { expect, test } from '@playwright/test';
import { loadEnv } from 'vite';

// El preview sirve el build con la URL de Supabase que haya en .env/.env.local o en CI.
// La sesión simulada debe quedar bajo la misma llave que usa supabase-js
// (sb-<ref>-auth-token) y los mocks deben capturar ese host, sea cual sea.
const supabaseUrl =
  loadEnv('production', process.cwd(), 'VITE_').VITE_SUPABASE_URL || 'https://example.supabase.co';
const authStorageKey = `sb-${new URL(supabaseUrl).hostname.split('.')[0]}-auth-token`;
const isSupabaseApi = (url: URL) => /^\/(rest|auth|realtime|storage|functions)\/v1\//.test(url.pathname);

const pedro = {
  id_usuario: '11111111-1111-4111-8111-000000000101',
  profesion: 'Gasfíter',
  descripcion: 'Fugas y llaves en Providencia.',
  calificacion: 4.8,
  tarifa_visita: 35000,
  categoria_servicio: 'plomeria',
  zona_trabajo: 'Providencia',
  nombre: 'Pedro Rojas',
  ruta_foto_perfil: null,
  latitud_base: -33.4314,
  longitud_base: -70.6093,
  radio_servicio_km: 12,
  origen_base: 'mapa',
  trabajos_completados: 5,
};

async function mockCatalog(page: import('@playwright/test').Page) {
  await page.route('**/*', async (route) => {
    const url = route.request().url();
    if (url.includes('/functions/v1/guest-checkout')) {
      const cors = {
        'access-control-allow-origin': '*',
        'access-control-allow-headers': '*',
        'access-control-allow-methods': 'POST,OPTIONS',
      };
      if (route.request().method() === 'OPTIONS') {
        await route.fulfill({ status: 204, headers: cors });
        return;
      }
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        headers: cors,
        body: JSON.stringify({
          preview: true,
          totalClp: pedro.tarifa_visita,
          tarifaClp: pedro.tarifa_visita,
          trasladoClp: 0,
        }),
      });
      return;
    }
    const supabase = url.includes('/rest/v1/') || url.includes('/auth/v1/');
    if (!supabase) {
      await route.continue();
      return;
    }
    if (url.includes('/rpc/categorias_con_disponibles')) {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify(['plomeria']),
      });
      return;
    }
    if (url.includes('/rpc/horarios_libres_profesional')) {
      const inicio = new Date(Date.now() + 24 * 60 * 60 * 1000);
      inicio.setMinutes(0, 0, 0);
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify([{ inicio: inicio.toISOString() }]),
      });
      return;
    }
    if (url.includes('/rpc/listar_profesionales_catalogo')) {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify([pedro]),
      });
      return;
    }
    if (url.includes('/rest/v1/servicios')) {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          id: 'svc-plomeria',
          nombre: 'Gasfitería y plomería',
          descripcion: 'Reparaciones de agua.',
          categoria: 'plomeria',
          activo: 1,
          modelo_precio: 'por_hora',
        }),
      });
      return;
    }
    if (url.includes('/auth/v1/')) {
      await route.fulfill({
        status: 400,
        contentType: 'application/json',
        body: JSON.stringify({ error: 'sin sesion de demo' }),
      });
      return;
    }
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: '[]',
    });
  });
}

test('a 1280 la barra de reserva queda dentro de la ventana', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  await mockCatalog(page);
  await page.goto('/');
  await expect(page.getByRole('button', { name: 'Ingresar' })).toHaveCount(1);
  const agua = page.getByRole('tab', { name: 'Agua y grifería', exact: true });
  await agua.click();
  await expect(agua).toHaveAttribute('aria-selected', 'true');
  await page.getByRole('search').getByRole('button', { name: 'Buscar', exact: true }).click();
  await page.locator('.pro-card', { hasText: 'Pedro Rojas' }).click();
  const bar = page.getByRole('region', { name: 'Reserva rápida' });
  await expect(bar).toBeVisible();
  await expect(bar).toBeInViewport();
  const box = await bar.boundingBox();
  expect(box).not.toBeNull();
  expect(box!.x).toBeGreaterThanOrEqual(0);
  expect(box!.x + box!.width).toBeLessThanOrEqual(1280);
});

test('Ingresar queda dentro de la ventana a 1280 y a 390', async ({ page }) => {
  for (const viewport of [
    { width: 1280, height: 800 },
    { width: 390, height: 844 },
  ]) {
    await page.setViewportSize(viewport);
    await page.goto('/');
    await page.getByRole('button', { name: 'Ingresar' }).click();
    const dialog = page.getByRole('dialog', { name: /iniciar sesión/i });
    await expect(dialog).toBeVisible();
    const box = await dialog.boundingBox();
    expect(box).not.toBeNull();
    expect(box!.x).toBeGreaterThanOrEqual(-1);
    expect(box!.y).toBeGreaterThanOrEqual(-1);
    expect(box!.x + box!.width).toBeLessThanOrEqual(viewport.width + 1);
    expect(box!.y + box!.height).toBeLessThanOrEqual(viewport.height + 1);
    const title = dialog.getByRole('heading', { name: 'Iniciar sesión' });
    await expect(title).toBeInViewport();
    const titleBox = await title.boundingBox();
    expect(titleBox).not.toBeNull();
    expect(titleBox!.y).toBeGreaterThanOrEqual(0);
    expect(titleBox!.y + titleBox!.height).toBeLessThanOrEqual(viewport.height);
  }
});

test('a 390 la portada permite ingresar y abrir el registro', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/');
  const ingresar = page.getByRole('button', { name: 'Ingresar', exact: true });
  await expect(ingresar).toBeVisible();
  await expect(ingresar).toBeInViewport();
  await ingresar.click();
  const registro = page.getByRole('dialog').getByRole('button', { name: '¿No tienes cuenta? Regístrate' });
  await expect(registro).toBeVisible();
  await registro.click();
  await expect(page.getByRole('heading', { name: 'Crear cuenta' })).toBeVisible();
});

test('Ver mi pedido rellena el correo del invitado', async ({ page }) => {
  await page.addInitScript(() => {
    sessionStorage.setItem('mwa-guest-email', 'invitada@correo.cl');
  });
  await page.goto('/?pago=ok&invitado=1&alta=token-demo');
  await page.getByRole('button', { name: 'Ver mi pedido' }).click();
  const email = page.getByRole('dialog').locator('input[type="email"]');
  await expect(email).toHaveValue('invitada@correo.cl');
  await page.getByRole('button', { name: 'Cerrar' }).click();
  await page.getByRole('button', { name: 'Ingresar' }).click();
  await expect(page.getByRole('dialog').locator('input[type="email"]')).toHaveValue('');
});

const trackingUserId = '22222222-2222-4222-8222-222222222222';
const trackingWorkerId = '11111111-1111-4111-8111-000000000101';
const trackingJobId = '33333333-3333-4333-8333-333333333333';

async function mockSignedInTracking(
  page: import('@playwright/test').Page,
  job: { estado?: string; estado_pago?: string } = {},
) {
  await page.addInitScript(
    ({ userId, jobId, storageKey }) => {
      const session = JSON.stringify({
        access_token: 'demo-access-token',
        token_type: 'bearer',
        expires_in: 3600,
        expires_at: Math.floor(Date.now() / 1000) + 3600,
        refresh_token: 'demo-refresh-token',
        user: {
          id: userId,
          aud: 'authenticated',
          role: 'authenticated',
          email: 'camila.soto@demo.myworksapp.cl',
          app_metadata: { provider: 'email', providers: ['email'] },
          user_metadata: {},
          created_at: '2026-01-01T00:00:00.000Z',
        },
      });
      localStorage.setItem(storageKey, session);
      sessionStorage.setItem('mwa-active-job', jobId);
    },
    { userId: trackingUserId, jobId: trackingJobId, storageKey: authStorageKey },
  );

  const cors = {
    'access-control-allow-origin': '*',
    'access-control-allow-headers': '*',
    'access-control-allow-methods': 'GET,POST,PATCH,DELETE,OPTIONS',
  };

  await page.route(isSupabaseApi, async (route) => {
    const request = route.request();
    if (request.method() === 'OPTIONS') {
      await route.fulfill({ status: 204, headers: cors });
      return;
    }
    const url = request.url();
    const asObject = (request.headers().accept ?? '').includes('application/vnd.pgrst.object+json');
    const json = (body: unknown) =>
      route.fulfill({
        status: 200,
        contentType: 'application/json',
        headers: cors,
        body: JSON.stringify(body),
      });

    if (url.includes('/rest/v1/perfiles')) {
      await json({
        id: trackingUserId,
        nombre: 'Camila Soto',
        correo: 'camila.soto@demo.myworksapp.cl',
        rol: 'usuario',
        estado_cuenta: 'activo',
        ruta_foto_perfil: null,
        creado_en: '2026-01-01T00:00:00.000Z',
      });
      return;
    }
    if (url.includes('/rest/v1/trabajos')) {
      await json({
        id: trackingJobId,
        estado: job.estado ?? 'en_camino',
        estado_pago: job.estado_pago ?? 'retenido',
        direccion: 'Av. Providencia 123',
        descripcion: 'Fuga en la llave',
        latitud: -33.4314,
        longitud: -70.6093,
        id_trabajador: trackingWorkerId,
        id_usuario: trackingUserId,
      });
      return;
    }
    if (url.includes('/rest/v1/trabajadores')) {
      await json({
        id_usuario: trackingWorkerId,
        profesion: 'Gasfíter',
        calificacion: 4.8,
        tarifa_visita: 35000,
        categoria_servicio: 'plomeria',
        perfiles: { nombre: 'Pedro Rojas', ruta_foto_perfil: null },
      });
      return;
    }
    await json(asObject ? null : []);
  });
}

async function expectChatAboveMap(page: import('@playwright/test').Page, viewport: { width: number; height: number }) {
  await page.setViewportSize(viewport);
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Fuga en la llave' })).toBeVisible();
  await page.getByRole('button', { name: 'Abrir chat' }).click();
  const chat = page.locator('.chat-widget');
  const map = page.locator('.leaflet-container');
  await expect(chat).toBeVisible();
  await expect(map).toBeVisible();
  // El chat es fixed; el clic en «Abrir chat» puede dejar el mapa fuera de pantalla
  // según el scroll. Se trae el mapa a la vista para medir siempre el mismo caso.
  await map.scrollIntoViewIfNeeded();
  const covered = await page.evaluate(() => {
    const chatEl = document.querySelector('.chat-widget');
    const mapEl = document.querySelector('.leaflet-container');
    if (!chatEl || !mapEl) return { overlap: false, ok: false, hits: [] };
    const chatBox = chatEl.getBoundingClientRect();
    const mapBox = mapEl.getBoundingClientRect();
    const left = Math.max(chatBox.left, mapBox.left);
    const right = Math.min(chatBox.right, mapBox.right);
    const top = Math.max(chatBox.top, mapBox.top);
    const bottom = Math.min(chatBox.bottom, mapBox.bottom);
    if (right - left < 64 || bottom - top < 64) return { overlap: false, ok: false, hits: [] };
    const inset = 28;
    const samples = [
      [left + inset, top + inset],
      [(left + right) / 2, (top + bottom) / 2],
      [right - inset, bottom - inset],
    ];
    const hits = samples.map(([x, y]) => {
      const el = document.elementFromPoint(x, y);
      const onChat = Boolean(el && (el === chatEl || chatEl.contains(el)));
      const onMap = Boolean(el && (el === mapEl || mapEl.contains(el)));
      return {
        x,
        y,
        onChat,
        onMap,
        cls: el instanceof Element ? String(el.className) : '',
      };
    });
    return { overlap: true, ok: hits.every((hit) => hit.onChat && !hit.onMap), hits };
  });
  expect(covered.overlap, `el chat y el mapa se solapan a ${viewport.width}`).toBe(true);
  expect(covered.ok, JSON.stringify(covered.hits)).toBe(true);
}

test('el chat del seguimiento no queda bajo el mapa a 1280', async ({ page }) => {
  await mockSignedInTracking(page);
  await expectChatAboveMap(page, { width: 1280, height: 800 });
});

test('el chat del seguimiento no queda bajo el mapa a 390', async ({ page }) => {
  await mockSignedInTracking(page);
  await expectChatAboveMap(page, { width: 390, height: 844 });
});

test('a 390 el formulario de invitado no corta el monto', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.context().grantPermissions(['geolocation']);
  await page.context().setGeolocation({
    latitude: pedro.latitud_base,
    longitude: pedro.longitud_base,
  });
  await mockCatalog(page);
  await page.goto('/');
  const agua = page.getByRole('tab', { name: 'Agua y grifería', exact: true });
  await agua.click();
  await expect(agua).toHaveAttribute('aria-selected', 'true');
  await page.getByRole('search').getByRole('button', { name: 'Buscar', exact: true }).click();
  await page.getByRole('button', { name: 'Usar GPS' }).click();
  await expect(page.getByRole('button', { name: 'Ubicación lista' })).toBeVisible();
  await page.locator('.pro-card', { hasText: 'Pedro Rojas' }).click();
  const preview = page.waitForRequest(
    (request) =>
      request.method() === 'POST' && request.url().includes('/functions/v1/guest-checkout'),
  );
  await page.getByRole('button', { name: /continuar con la reserva/i }).dispatchEvent('click');
  const previewBody = (await preview).postDataJSON() as { previewOnly?: boolean };
  expect(previewBody.previewOnly).toBe(true);
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible();
  await expect(dialog.getByText('Pedido sin sesión')).toBeVisible();
  await expect(dialog.getByTestId('academic-demo-note')).toHaveText(
    'Pago protegido con PIN: tu pago se procesa con Transbank (débito, crédito o CuentaRUT) y solo se libera cuando confirmes que el trabajo quedó bien. No es un seguro de daños.',
  );
  const amount = dialog.getByText('35.000 CLP');
  await expect(amount).toBeVisible();
  const box = await amount.boundingBox();
  expect(box).not.toBeNull();
  expect(box!.x).toBeGreaterThanOrEqual(0);
  expect(box!.x + box!.width).toBeLessThanOrEqual(390);
});

test('con el trabajo cerrado se puede volver al inicio desde el seguimiento', async ({
  page,
}) => {
  await mockSignedInTracking(page, {
    estado: 'completado',
    estado_pago: 'liberado',
  });
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Fuga en la llave' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Inicio', exact: true })).toBeVisible();
  await expect(
    page.locator('.tracking-complete-card').getByRole('button', { name: 'Volver al inicio' }),
  ).toBeVisible();
  await page.getByRole('button', { name: 'Inicio', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Buscar', exact: true })).toBeVisible();
});

test('en móvil el inicio del seguimiento cerrado sigue visible', async ({ page }) => {
  await mockSignedInTracking(page, {
    estado: 'completado',
    estado_pago: 'liberado',
  });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/');
  await expect(page.getByRole('button', { name: 'Inicio', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Inicio', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Buscar', exact: true })).toBeVisible();
});
