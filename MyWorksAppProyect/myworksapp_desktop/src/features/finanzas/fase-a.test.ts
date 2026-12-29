import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  armarLote,
  corteAnterior,
  partesEnSantiago,
  proximoCorte,
  santiagoLocalAUtc,
  totalesSeleccion,
  type PagoLiquidable,
} from './lotes.ts';
import {
  parseRecordatorios,
  simularOrdenCambio,
  simularServicio,
  validarPoliticaComercial,
  validarReglaComision,
} from './reglas.ts';
import { conciliar, csvConciliacion, filtrarConciliacion, resumirConciliacion, type LiquidacionConciliable, type PagoConciliable } from './conciliacion.ts';
import { accesoFinanzas, puedeVerConciliacion, puedeVerInformes } from './permisos.ts';

describe('lotes martes/viernes 16:00 America/Santiago', () => {
  it('convierte hora local de Chile a UTC en verano (UTC-3) e invierno (UTC-4)', () => {
    assert.equal(santiagoLocalAUtc(2026, 12, 29, 16).toISOString(), '2026-12-29T19:00:00.000Z');
    assert.equal(santiagoLocalAUtc(2026, 7, 7, 16).toISOString(), '2026-07-07T20:00:00.000Z');
  });

  it('martes antes de las 16:00 -> corte del mismo martes', () => {
    const ahora = santiagoLocalAUtc(2026, 12, 29, 10); // martes
    assert.equal(partesEnSantiago(ahora).weekday, 2);
    const corte = proximoCorte(ahora);
    assert.equal(corte.dia, 'martes');
    assert.equal(corte.instante.toISOString(), '2026-12-29T19:00:00.000Z');
  });

  it('martes después de las 16:00 -> viernes; viernes después de las 16:00 -> martes siguiente', () => {
    const martesTarde = proximoCorte(santiagoLocalAUtc(2026, 12, 29, 16, 1));
    assert.equal(martesTarde.dia, 'viernes');
    assert.equal(martesTarde.instante.toISOString(), '2027-01-01T19:00:00.000Z');
    const viernesTarde = proximoCorte(santiagoLocalAUtc(2027, 1, 1, 18));
    assert.equal(viernesTarde.dia, 'martes');
    assert.equal(viernesTarde.instante.toISOString(), '2027-01-05T19:00:00.000Z');
  });

  it('exactamente a las 16:00 el corte es ese instante; el anterior es el corte previo', () => {
    const corte = santiagoLocalAUtc(2026, 12, 29, 16);
    assert.equal(proximoCorte(corte).instante.getTime(), corte.getTime());
    assert.equal(corteAnterior(corte).instante.toISOString(), santiagoLocalAUtc(2026, 12, 25, 16).toISOString());
  });

  it('domingo -> martes siguiente', () => {
    const corte = proximoCorte(santiagoLocalAUtc(2026, 12, 27, 12));
    assert.equal(corte.dia, 'martes');
    assert.equal(corte.instante.toISOString(), '2026-12-29T19:00:00.000Z');
  });

  const base = (over: Partial<PagoLiquidable>): PagoLiquidable => ({
    idPago: 'p', idTrabajador: 'w', estadoPago: 'retenido', brutoClp: 50000, comisionClp: 2000, netoClp: 48000,
    disponibleDesde: '2026-12-28T12:00:00Z', tieneCuenta: true, estadoRut: 'coincide', ...over,
  });

  it('agrupa elegibles, bloquea RUT no coincidente o nulo y suma bruto/comisión/neto', () => {
    const lote = armarLote([
      base({ idPago: 'ok1' }),
      base({ idPago: 'ok2', brutoClp: 20000, comisionClp: 1000, netoClp: 19000, disponibleDesde: '2026-12-20T12:00:00Z' }),
      base({ idPago: 'dif', estadoRut: 'rut_no_coincide' }),
      base({ idPago: 'nulo', estadoRut: 'rut_profesional_nulo' }),
      base({ idPago: 'sincuenta', tieneCuenta: false }),
      base({ idPago: 'liberado', estadoPago: 'liberado' }),
    ], santiagoLocalAUtc(2026, 12, 29, 10));
    assert.deepEqual(lote.elegibles.map((i) => i.idPago).sort(), ['ok1', 'ok2']);
    assert.equal(lote.bloqueados.length, 3);
    assert.deepEqual(lote.totales, { brutoClp: 70000, comisionClp: 3000, netoClp: 67000 });
    assert.equal(lote.items.find((i) => i.idPago === 'ok2')?.arrastrado, true);
    assert.match(lote.items.find((i) => i.idPago === 'nulo')?.motivoBloqueo ?? '', /sin RUT/);
    const sel = totalesSeleccion(lote.items, new Set(['ok1', 'dif']));
    assert.deepEqual(sel, { cantidad: 1, brutoClp: 50000, comisionClp: 2000, netoClp: 48000 });
  });
});

describe('reglas de comisión y política comercial', () => {
  const limpieza = {
    id_categoria: 'limpieza', tipo_cobro: 'servicio' as const, tasa_profesional_bps: 400, minimo_profesional_clp: 1000,
    tope_profesional_clp: 6000, tasa_cliente_bps: 300, minimo_cliente_clp: 500, tope_cliente_clp: 4500, traslado_comision_bps: 0,
  };

  it('acepta la regla v1 de limpieza y rechaza topes menores al mínimo, traslado con comisión y tasas fuera de rango', () => {
    assert.deepEqual(validarReglaComision(limpieza), []);
    assert.ok(validarReglaComision({ ...limpieza, tope_cliente_clp: 100 }).some((e) => /tope cliente/.test(e)));
    assert.ok(validarReglaComision({ ...limpieza, traslado_comision_bps: 100 }).some((e) => /traslado/i.test(e)));
    assert.ok(validarReglaComision({ ...limpieza, tasa_profesional_bps: 3500 }).length > 0);
    assert.ok(validarReglaComision({ ...limpieza, tipo_cobro: 'orden_cambio', minimo_cliente_clp: 300 }).some((e) => /\$500/.test(e)));
  });

  it('simula servicio con traslado 0 % y orden de cambio con mínimo $500 y tope combinado', () => {
    const s = simularServicio(limpieza, 45000, 5000);
    assert.equal(s.comisionProfesionalClp, 1800);
    assert.equal(s.tarifaClienteClp, 1500);
    assert.equal(s.comisionTrasladoClp, 0);
    assert.equal(s.netoProfesionalClp, 45000 - 1800 + 5000);
    const oc = simularOrdenCambio(limpieza, { tasa_cliente_bps: 350, minimo_cliente_clp: 0 }, 1000);
    assert.equal(oc.tarifaClienteClp, 500);
    const ocTope = simularOrdenCambio(limpieza, { tasa_cliente_bps: 350, minimo_cliente_clp: 500 }, 20000, 4300, 0);
    assert.equal(ocTope.tarifaClienteClp, 200);
    const construccion = { tasa_profesional_bps: 700, tope_profesional_clp: 35000, tope_cliente_clp: 18000 };
    assert.equal(simularOrdenCambio(construccion, null, 100000).comisionProfesionalClp, 7000);
  });

  const politica = {
    orden_cambio_cliente_pct: 3.5, orden_cambio_cliente_minimo_clp: 500, traslado_comision_profesional_pct: 0,
    cancel_cliente_libre_horas: 24, cancel_cliente_tardia_horas: 2, escrow_conformidad_auto_horas: 120,
    escrow_recordatorios_horas: [24, 72, 96], garantia_legal_dias_habiles: 30, payout_exige_rut_titular_igual_verificado: true,
  };

  it('valida política comercial v1 y rechaza cambios que rompen mínimos legales u operativos', () => {
    assert.deepEqual(validarPoliticaComercial(politica), []);
    assert.ok(validarPoliticaComercial({ ...politica, escrow_conformidad_auto_horas: 72 }).some((e) => /120/.test(e)));
    assert.ok(validarPoliticaComercial({ ...politica, escrow_recordatorios_horas: [24, 96, 72] }).length > 0);
    assert.ok(validarPoliticaComercial({ ...politica, garantia_legal_dias_habiles: 15 }).length > 0);
    assert.ok(validarPoliticaComercial({ ...politica, orden_cambio_cliente_minimo_clp: 400 }).length > 0);
    assert.ok(validarPoliticaComercial({ ...politica, payout_exige_rut_titular_igual_verificado: false }).length > 0);
    assert.deepEqual(parseRecordatorios('24, 72; 96'), [24, 72, 96]);
  });
});

describe('conciliación Transbank', () => {
  const pago = (over: Partial<PagoConciliable>): PagoConciliable => ({
    id: 'p1', id_trabajo: 'j1', tipo_pago: 'principal', estado: 'liberado', monto: 50000, buy_order: 'OC1', token_tbk: 'tok',
    creado_en: '2026-12-20T10:00:00Z', comision_clp: 2000, neto_profesional_clp: 48000, monto_reembolsado_clp: null, ...over,
  });
  const liq = (over: Partial<LiquidacionConciliable>): LiquidacionConciliable => ({
    id: 'l1', id_pago: 'p1', monto_clp: 50000, bruto_clp: 50000, comision_clp: 2000, neto_clp: 48000,
    estado_transferencia: 'transferido', referencia_transferencia: 'REF', creado_en: '2026-12-22T19:00:00Z', ...over,
  });

  it('marca conciliado y detecta descuadres', () => {
    const filas = conciliar(
      [
        pago({}),
        pago({ id: 'p2', buy_order: 'OC2' }),
        pago({ id: 'p3', buy_order: 'OC3' }),
        pago({ id: 'p4', buy_order: 'OC4', estado: 'retenido' }),
        pago({ id: 'p5', buy_order: null, token_tbk: null, estado: 'retenido' }),
        pago({ id: 'p6', buy_order: 'DUP' }),
        pago({ id: 'p7', buy_order: 'DUP' }),
      ],
      [
        liq({}),
        liq({ id: 'l3', id_pago: 'p3', bruto_clp: null, comision_clp: null, neto_clp: null }),
        liq({ id: 'l4', id_pago: 'p4' }),
        liq({ id: 'l9', id_pago: 'p9' }),
      ],
    );
    const res = Object.fromEntries(filas.map((f) => [f.idPago, f.resultado]));
    assert.equal(res.p1, 'conciliado');
    assert.equal(res.p2, 'liberado_sin_liquidacion');
    assert.equal(res.p3, 'liquidacion_sin_snapshot');
    assert.equal(res.p4, 'liquidacion_sin_liberar');
    assert.equal(res.p5, 'sin_orden_compra');
    assert.equal(res.p6, 'orden_duplicada');
    assert.equal(res.p9, 'liquidacion_huerfana');
    const resumen = resumirConciliacion(filas);
    assert.equal(resumen.conciliados, 1);
    assert.equal(resumen.descuadres, 7);
  });

  it('detecta descuadre cuando bruto − comisión ≠ neto', () => {
    const filas = conciliar([pago({})], [liq({ neto_clp: 47000 })]);
    assert.equal(filas[0]?.resultado, 'descuadre_monto');
  });

  it('filtra por estado, resultado y fecha', () => {
    const filas = conciliar([pago({}), pago({ id: 'p2', buy_order: 'OC2', estado: 'retenido', creado_en: '2026-12-01T10:00:00Z' }), pago({ id: 'p3', buy_order: 'OC3' })], [liq({})]);
    assert.equal(filtrarConciliacion(filas, { estadoPago: 'retenido' }).length, 1);
    assert.equal(filtrarConciliacion(filas, { estadoPago: 'liberado' }).length, 2);
    assert.equal(filtrarConciliacion(filas, { resultado: 'descuadres' }).length, 1);
    assert.equal(filtrarConciliacion(filas, { desde: '2026-12-10' }).length, 2);
    assert.equal(filtrarConciliacion(filas, { hasta: '2026-12-10' }).length, 1);
  });

  it('exporta CSV neutralizando fórmulas', () => {
    const csv = csvConciliacion(conciliar([pago({ buy_order: '=HYPERLINK("x")' })], [liq({ referencia_transferencia: '@cmd' })]));
    assert.equal(csv.charCodeAt(0), 0xfeff);
    assert.ok(csv.includes('"\'=HYPERLINK(""x"")"'));
    assert.ok(csv.includes('"\'@cmd"'));
  });
});

describe('permisos y Gate', () => {
  it('solo administración ve y edita comisiones, lotes y conciliación', () => {
    assert.deepEqual(accesoFinanzas('administrador'), { ver: true, editar: true });
    assert.deepEqual(accesoFinanzas('soporte'), { ver: false, editar: false });
    assert.deepEqual(accesoFinanzas('qa'), { ver: false, editar: false });
    assert.deepEqual(accesoFinanzas('usuario'), { ver: false, editar: false });
    assert.equal(puedeVerConciliacion('soporte'), false);
    assert.equal(puedeVerConciliacion('administrador'), true);
    assert.equal(puedeVerInformes('administrador'), true);
    assert.equal(puedeVerInformes('soporte'), false);
    assert.equal(puedeVerInformes('qa'), false);
  });
});
