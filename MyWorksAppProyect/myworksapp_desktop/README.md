# MyWorksApp Desktop Hub (Consola de Administración)

Consola de escritorio (Tauri v2 + React + TypeScript) para gobernar el ecosistema **MyWorksApp v1/v4 Nacional**.

## Roles y seguridad (RBAC + AAL2 incondicional)

El ecosistema cuenta con **5 roles** (`usuario`, `trabajador`, `administrador`, `soporte`, `qa`). Solo los **3 roles de consola** (`administrador`, `soporte`, `qa`) tienen acceso:

- **`administrador`**: gobierno financiero, comisiones, política comercial, liquidaciones, conciliación, KYC/SEC, reglas legales, catálogo, equipo y auditoría.
- **`soporte`**: cola de disputas, evidencia, tickets y reportes con datos sensibles enmascarados.
- **`qa`**: lectura de colas, errores de la app y salud del servicio.

Todas las sesiones de consola exigen **MFA/AAL2 de forma incondicional** en el servidor (`is_admin()` y `rol_consola()`). Las mutaciones sensibles y movimientos de dinero exigen además re-verificación TOTP (ventana de 5 min), frase de confirmación y motivo registrado en `auditoria_consola` (inmutable).

## Motor de comisiones v1 y Finanzas

- **Reglas por rubro (`reglas_comision`):** tasas diferenciadas por los **12 rubros oficiales** (`categorias_servicio`), con mínimos, topes CLP y edición versionada (cierra la versión anterior sin sobrescribir snapshots históricos).
- **Política comercial (`politica_comercial`):**
  - Traslado: **0 %** de comisión profesional (100 % íntegro al profesional).
  - Órdenes de cambio: tarifa cliente **3,5 %** con **mínimo $500 CLP** y tope combinado del trabajo por rubro.
  - Plazo legal de liberación del pago protegido con PIN: **120 horas (5 días corridos)** con recordatorios a las **24 / 72 / 96 h** y garantía legal de **30 días hábiles**.
- **Liquidaciones (F-1 / F-2 / F-5):**
  - Contraste fail-closed obligatorio en servidor: `cuentas_bancarias.rut_titular` debe coincidir con `trabajadores.rut_profesional` verificado (bloquea `NULL`, inválidos o distintos).
  - Snapshot inmutable `bruto_clp`, `comision_clp` y `neto_clp` guardado en `liquidaciones`.
  - Lotes programados **martes y viernes 16:00 (America/Santiago)**.
- **Conciliación Transbank y Exportación SII:** cruce de `pagos` (`buy_order`, `token_tbk`, monto, estado) vs. `liquidaciones`, detección de descuadres y exportación del libro contable SII (IVA 19 %) con neutralización contra CSV injection.

## Cumplimiento legal Chile, KYC y Disputas

- **12 rubros canónicos (`categorias_servicio`):** gestión de nombre, profesión, orden y estado; filtro de profesionales por `categoria_servicio`.
- **KYC / SEC:** validación de RUT profesional (módulo 11), verificación/aprobación de **licencia SEC** (`electricidad` y `gasfiteria`), reglas fail-closed por rubro (`mudanza` Ley 20.227, `cerrajeria` propiedad, `construccion` obra menor) y registro de accesos en `auditoria_acceso_verificacion`.
- **Purga KYC a 30 días (Ley 21.719):** monitoreo en consola (`consola_purga_kyc_resumen`) y workflow programado diario `.github/workflows/purga_kyc_30d.yml`.
- **Disputas y evidencia (O-1):** SLA legal de 120 h + recordatorios 24/72/96 h, e insignias de `hash_verificado_servidor`, `gps_mocked` y `gps_indiciario`.

## Diseño v4 Nacional

Importa `shared/design-tokens.css` (paleta OKLCH 60-30-10, tipografía Plus Jakarta Sans + DM Sans con `tabular-nums`, radios 12px/8px) y utiliza el isotipo oficial de MyWorksApp (`shared/brand/mark.svg`, monograma MW sobre bloques `#00205B` y `#FF5E03`).

## Comandos

```bash
npm run lint
npm test
npm run build
```
