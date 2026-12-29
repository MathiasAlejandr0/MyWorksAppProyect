/**
 * Conciliación Transbank / Webpay — Fase A, F-6.
 * Cruza pagos (buy_order / token_tbk / monto / estado) con liquidaciones y detecta descuadres.
 * Lógica pura para node:test.
 */
import { toCsv } from '../../lib/csv';

export interface PagoConciliable {
  id: string;
  id_trabajo: string;
  tipo_pago: string;
  estado: string;
  monto: number;
  buy_order: string | null;
  token_tbk: string | null;
  creado_en: string;
  comision_clp: number | null;
  neto_profesional_clp: number | null;
  monto_reembolsado_clp: number | null;
}

export interface LiquidacionConciliable {
  id: string;
  id_pago: string;
  monto_clp: number;
  bruto_clp: number | null;
  comision_clp: number | null;
  neto_clp: number | null;
  estado_transferencia: string | null;
  referencia_transferencia: string;
  creado_en: string;
}

export type ResultadoConciliacion =
  | 'conciliado'
  | 'pendiente_liquidacion'
  | 'sin_orden_compra'
  | 'orden_duplicada'
  | 'liberado_sin_liquidacion'
  | 'liquidacion_sin_liberar'
  | 'liquidacion_sin_snapshot'
  | 'descuadre_monto'
  | 'liquidacion_huerfana'
  | 'reembolsado'
  | 'no_capturado';

export const ETIQUETA_RESULTADO: Record<ResultadoConciliacion, string> = {
  conciliado: 'Conciliado',
  pendiente_liquidacion: 'Retenido, pendiente de liquidar',
  sin_orden_compra: 'Sin orden de compra Transbank',
  orden_duplicada: 'Orden de compra duplicada',
  liberado_sin_liquidacion: 'Liberado sin liquidación',
  liquidacion_sin_liberar: 'Liquidación de un pago no liberado',
  liquidacion_sin_snapshot: 'Liquidación sin snapshot bruto/comisión/neto',
  descuadre_monto: 'Descuadre de montos',
  liquidacion_huerfana: 'Liquidación sin pago',
  reembolsado: 'Reembolsado',
  no_capturado: 'No capturado',
};

export const RESULTADOS_DESCUADRE: readonly ResultadoConciliacion[] = [
  'sin_orden_compra',
  'orden_duplicada',
  'liberado_sin_liquidacion',
  'liquidacion_sin_liberar',
  'liquidacion_sin_snapshot',
  'descuadre_monto',
  'liquidacion_huerfana',
];

export interface FilaConciliacion {
  id: string;
  idPago: string | null;
  idTrabajo: string | null;
  tipoPago: string | null;
  estadoPago: string | null;
  buyOrder: string | null;
  tokenTbk: string | null;
  montoPagoClp: number | null;
  brutoLiquidacionClp: number | null;
  comisionClp: number | null;
  netoLiquidacionClp: number | null;
  estadoTransferencia: string | null;
  referencia: string | null;
  fecha: string;
  resultado: ResultadoConciliacion;
  detalle: string;
}

const RETENIDOS = new Set(['autorizado', 'retenido', 'pagado_por_confirmar']);
const REEMBOLSADOS = new Set(['reembolsado', 'reembolsado_auto', 'reembolso_parcial']);
const NO_CAPTURADOS = new Set(['pendiente', 'iniciado', 'fallido', 'anulado', 'expirado', 'cancelado']);

const r = (n: number | null | undefined) => Math.round(Number(n ?? 0));

export function conciliar(pagos: PagoConciliable[], liquidaciones: LiquidacionConciliable[]): FilaConciliacion[] {
  const liqPorPago = new Map<string, LiquidacionConciliable[]>();
  for (const l of liquidaciones) {
    const list = liqPorPago.get(l.id_pago) ?? [];
    list.push(l);
    liqPorPago.set(l.id_pago, list);
  }
  const ordenes = new Map<string, number>();
  for (const p of pagos) {
    if (p.buy_order) ordenes.set(p.buy_order, (ordenes.get(p.buy_order) ?? 0) + 1);
  }
  const pagosIds = new Set(pagos.map((p) => p.id));
  const filas: FilaConciliacion[] = [];

  for (const p of pagos) {
    const liqs = liqPorPago.get(p.id) ?? [];
    const l = liqs[0] ?? null;
    let resultado: ResultadoConciliacion;
    let detalle = '';
    const monto = r(p.monto);

    if (liqs.length > 1) {
      resultado = 'descuadre_monto';
      detalle = `${liqs.length} liquidaciones para el mismo pago`;
    } else if (p.buy_order && (ordenes.get(p.buy_order) ?? 0) > 1) {
      resultado = 'orden_duplicada';
      detalle = `La orden ${p.buy_order} aparece ${ordenes.get(p.buy_order)} veces`;
    } else if (REEMBOLSADOS.has(p.estado)) {
      resultado = l ? 'descuadre_monto' : 'reembolsado';
      detalle = l ? 'Pago reembolsado con liquidación registrada' : p.monto_reembolsado_clp != null ? `Devuelto ${r(p.monto_reembolsado_clp)}` : '';
    } else if (p.estado === 'liberado' && !l) {
      resultado = 'liberado_sin_liquidacion';
    } else if (l && p.estado !== 'liberado') {
      resultado = 'liquidacion_sin_liberar';
      detalle = `Pago en estado ${p.estado}`;
    } else if (l && (l.bruto_clp == null || l.comision_clp == null || l.neto_clp == null)) {
      resultado = 'liquidacion_sin_snapshot';
    } else if (l) {
      const bruto = r(l.bruto_clp);
      const comision = r(l.comision_clp);
      const neto = r(l.neto_clp);
      if (bruto !== monto) {
        resultado = 'descuadre_monto';
        detalle = `Bruto liquidado ${bruto} ≠ monto pagado ${monto}`;
      } else if (bruto - comision !== neto) {
        resultado = 'descuadre_monto';
        detalle = `Bruto ${bruto} − comisión ${comision} ≠ neto ${neto}`;
      } else if (p.neto_profesional_clp != null && r(p.neto_profesional_clp) !== neto) {
        resultado = 'descuadre_monto';
        detalle = `Neto liquidado ${neto} ≠ neto del snapshot del pago ${r(p.neto_profesional_clp)}`;
      } else if (!p.buy_order && !p.token_tbk) {
        resultado = 'sin_orden_compra';
      } else {
        resultado = 'conciliado';
      }
    } else if (RETENIDOS.has(p.estado)) {
      resultado = !p.buy_order && !p.token_tbk ? 'sin_orden_compra' : 'pendiente_liquidacion';
    } else if (NO_CAPTURADOS.has(p.estado)) {
      resultado = 'no_capturado';
    } else {
      resultado = !p.buy_order && !p.token_tbk ? 'sin_orden_compra' : 'pendiente_liquidacion';
      detalle = `Estado ${p.estado}`;
    }

    filas.push({
      id: p.id,
      idPago: p.id,
      idTrabajo: p.id_trabajo,
      tipoPago: p.tipo_pago,
      estadoPago: p.estado,
      buyOrder: p.buy_order,
      tokenTbk: p.token_tbk,
      montoPagoClp: monto,
      brutoLiquidacionClp: l?.bruto_clp ?? null,
      comisionClp: l?.comision_clp ?? p.comision_clp ?? null,
      netoLiquidacionClp: l?.neto_clp ?? null,
      estadoTransferencia: l?.estado_transferencia ?? null,
      referencia: l?.referencia_transferencia ?? null,
      fecha: l?.creado_en ?? p.creado_en,
      resultado,
      detalle,
    });
  }

  for (const l of liquidaciones) {
    if (pagosIds.has(l.id_pago)) continue;
    filas.push({
      id: `liq-${l.id}`,
      idPago: l.id_pago,
      idTrabajo: null,
      tipoPago: null,
      estadoPago: null,
      buyOrder: null,
      tokenTbk: null,
      montoPagoClp: null,
      brutoLiquidacionClp: l.bruto_clp,
      comisionClp: l.comision_clp,
      netoLiquidacionClp: l.neto_clp,
      estadoTransferencia: l.estado_transferencia,
      referencia: l.referencia_transferencia,
      fecha: l.creado_en,
      resultado: 'liquidacion_huerfana',
      detalle: 'La liquidación no tiene un pago visible',
    });
  }
  return filas.sort((a, b) => Date.parse(b.fecha) - Date.parse(a.fecha));
}

export interface FiltroConciliacion {
  desde?: string;
  hasta?: string;
  estadoPago?: string;
  resultado?: ResultadoConciliacion | 'descuadres' | '';
}

export function filtrarConciliacion(filas: FilaConciliacion[], filtro: FiltroConciliacion): FilaConciliacion[] {
  const desde = filtro.desde ? Date.parse(`${filtro.desde}T00:00:00-03:00`) : Number.NaN;
  const hasta = filtro.hasta ? Date.parse(`${filtro.hasta}T23:59:59-03:00`) : Number.NaN;
  return filas.filter((f) => {
    const t = Date.parse(f.fecha);
    if (Number.isFinite(desde) && t < desde) return false;
    if (Number.isFinite(hasta) && t > hasta) return false;
    if (filtro.estadoPago && f.estadoPago !== filtro.estadoPago) return false;
    if (filtro.resultado === 'descuadres') return RESULTADOS_DESCUADRE.includes(f.resultado);
    if (filtro.resultado && f.resultado !== filtro.resultado) return false;
    return true;
  });
}

export interface ResumenConciliacion {
  total: number;
  conciliados: number;
  descuadres: number;
  pendientes: number;
  montoPagosClp: number;
  netoLiquidadoClp: number;
  porResultado: Partial<Record<ResultadoConciliacion, number>>;
}

export function resumirConciliacion(filas: FilaConciliacion[]): ResumenConciliacion {
  const porResultado: Partial<Record<ResultadoConciliacion, number>> = {};
  let montoPagosClp = 0;
  let netoLiquidadoClp = 0;
  for (const f of filas) {
    porResultado[f.resultado] = (porResultado[f.resultado] ?? 0) + 1;
    montoPagosClp += f.montoPagoClp ?? 0;
    netoLiquidadoClp += f.netoLiquidacionClp ?? 0;
  }
  const descuadres = filas.filter((f) => RESULTADOS_DESCUADRE.includes(f.resultado)).length;
  return {
    total: filas.length,
    conciliados: porResultado.conciliado ?? 0,
    descuadres,
    pendientes: porResultado.pendiente_liquidacion ?? 0,
    montoPagosClp,
    netoLiquidadoClp,
    porResultado,
  };
}

/** CSV con BOM y neutralización de fórmulas (usa lib/csv). */
export function csvConciliacion(filas: FilaConciliacion[]): string {
  return toCsv(
    [
      'Fecha', 'Pago', 'Trabajo', 'Tipo', 'Estado pago', 'Orden de compra', 'Token Webpay',
      'Monto pago', 'Bruto liquidado', 'Comisión', 'Neto liquidado', 'Estado transferencia',
      'Referencia', 'Resultado', 'Detalle',
    ],
    filas.map((f) => [
      f.fecha, f.idPago, f.idTrabajo, f.tipoPago, f.estadoPago, f.buyOrder, f.tokenTbk,
      f.montoPagoClp, f.brutoLiquidacionClp, f.comisionClp, f.netoLiquidacionClp, f.estadoTransferencia,
      f.referencia, ETIQUETA_RESULTADO[f.resultado], f.detalle,
    ]),
  );
}
