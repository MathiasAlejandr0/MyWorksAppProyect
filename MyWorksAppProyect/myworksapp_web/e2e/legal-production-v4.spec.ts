import { expect, test, type Page } from '@playwright/test';

const FORBIDDEN = /Duoc|acad[eé]mic|proyecto de t[ií]tulo|prototipo educativo|escrow|no es un servicio comercial/i;

async function expectCommercialContent(page: Page) {
  await expect(page.locator('[aria-label="Aviso de proyecto académico"], .academic-notice, .academic-notice-banner')).toHaveCount(0);
  await expect(page.locator('body')).not.toHaveText(FORBIDDEN);
  const visible = await page.locator('body').innerText();
  expect(visible).not.toMatch(FORBIDDEN);
}

test.describe('contenido comercial y legal v4 nacional', () => {
  test('la portada muestra copy nacional y el sello de pago protegido, sin aviso académico', async ({ page }) => {
    await page.goto('/');
    await expect(page.getByRole('banner').getByRole('link', { name: 'MyWorksApp Inicio' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Todo Chile', exact: true })).toBeVisible();
    await expect(page.getByRole('heading', { level: 1, name: 'Profesionales de confianza para tu hogar' })).toBeVisible();
    await expect(page.getByText('Oficios verificados con precio claro y pago protegido con PIN al llegar.', { exact: true })).toBeVisible();
    await expect(page.locator('.web-pin-note')).toBeVisible();
    await expect(page.locator('.web-pin-note')).toHaveText('Pago protegido con PIN al llegar');
    await expect(page.getByRole('tablist', { name: 'Oficios disponibles' }).getByRole('tab')).toHaveCount(12);
    await expectCommercialContent(page);
    expect(await page.locator('body').innerText()).not.toMatch(/Puerto Montt|Puerto Varas/i);

    await page.reload();
    await expect(page.getByRole('heading', { level: 1, name: 'Profesionales de confianza para tu hogar' })).toBeVisible();
    await expectCommercialContent(page);
  });

  test('el footer enlaza al aviso legal comercial y los metadatos son nacionales', async ({ page }) => {
    await page.goto('/');
    for (const selector of ['meta[name="description"]', 'meta[property="og:description"]']) {
      const meta = page.locator(selector);
      await expect(meta).toHaveAttribute('content', /todo Chile/);
      await expect(meta).toHaveAttribute('content', /pago protegido con PIN al llegar/i);
      await expect(meta).not.toHaveAttribute('content', FORBIDDEN);
    }
    await expect(page.locator('meta[name="robots"][content*="noindex"]')).toHaveCount(0);

    const footer = page.getByRole('contentinfo');
    await expect(footer).toContainText('Profesionales de confianza para tu hogar en todo Chile.');
    await footer.getByRole('link', { name: 'Pago protegido y aviso legal' }).first().click();
    await expect(page).toHaveURL(/\/aviso-legal$/);
    await expect(page.getByRole('heading', { level: 1, name: 'Pago protegido y aviso legal' })).toBeVisible();
    await expect(page.getByRole('heading', { name: '¿Cómo funciona el Pago protegido con PIN?' })).toBeVisible();
    await expect(page.getByRole('main')).toContainText('Transbank');
    await expectCommercialContent(page);
    await expect(page.locator('meta[name="robots"][content*="noindex"]')).toHaveCount(0);
  });

  test('términos y privacidad muestran los textos legales de producción', async ({ page }) => {
    await page.goto('/terminos');
    await expect(page.getByRole('heading', { level: 1, name: 'Términos y condiciones' })).toBeVisible();
    await expect(page.getByRole('heading', { name: '2. Precio claro y Pago protegido con PIN' })).toBeVisible();
    await expect(page.getByRole('heading', { name: /Ley 19\.496/ })).toBeVisible();
    await expect(page.getByRole('main')).toContainText('5 días corridos (120 horas)');
    await expectCommercialContent(page);

    await page.goto('/privacidad');
    await expect(page.getByRole('heading', { level: 1, name: 'Política de privacidad' })).toBeVisible();
    await expect(page.getByRole('heading', { name: /Ley 19\.628 y Ley 21\.719/ })).toBeVisible();
    await expect(page.getByRole('heading', { name: '3. Purga automática de documentos de identidad' })).toBeVisible();
    await expect(page.getByRole('main')).toContainText('30 días');
    await expectCommercialContent(page);
  });

  test('el registro desde Ingresar muestra la nota de pago protegido junto al botón', async ({ page }) => {
    await page.goto('/');
    await page.getByRole('button', { name: 'Ingresar', exact: true }).click();
    const dialog = page.getByRole('dialog');
    await dialog.getByRole('button', { name: '¿No tienes cuenta? Regístrate' }).click();
    await expect(page.getByRole('heading', { name: 'Crear cuenta' })).toBeVisible();
    const note = dialog.getByTestId('academic-demo-note');
    const submit = dialog.getByRole('button', { name: 'Registrarme' });
    await expect(note).toHaveText(
      'Pago protegido con PIN: tu pago se procesa con Transbank (débito, crédito o CuentaRUT) y solo se libera cuando confirmes que el trabajo quedó bien. No es un seguro de daños.',
    );
    await expect(note).toBeVisible();
    await expectCommercialContent(page);
    const noteBox = await note.boundingBox();
    const submitBox = await submit.boundingBox();
    expect(noteBox).not.toBeNull();
    expect(submitBox).not.toBeNull();
    expect(noteBox!.y).toBeLessThan(submitBox!.y);
  });
});
