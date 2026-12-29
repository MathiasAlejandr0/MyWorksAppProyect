/**
 * Validación de reglas_comision y politica_comercial + simulación en vivo — Fase A, F-3 / F-4.
 * Lógica pura para node:test.
 */
import { calculateCommissionClp } from '@myworksapp/shared';

export const MINIMO_ORDEN_CAMBIO_CLP = 500;

export interface ReglaComisionEditable {
  id_categoria: string | null;
  tipo_cobro: 'servicio' | 'orden_cambio';
  tasa_profesional_bps: number;
  minimo_profesional_clp: number;
  tope_profesional_clp: number | null;
  tasa_cliente_bps: number;
  minimo_cliente_clp: number;
  tope_cliente_clp: number | null;
  traslado_comision_bps: number;
}

function entero(n: unknown): n is number {
  return typeof n === 'number' && Number.isInteger(n);
}

export function validarReglaComision(regla: ReglaComisionEditable): string[] {
  const errores: string[] = [];
  if (regla.tipo_cobro !== 'servicio' && regla.tipo_cobro !== 'orden_cambio') errores.push('Tipo de cobro inválido.');
  if (!entero(regla.tasa_profesional_bps) || regla.tasa_profesional_bps < 0 || regla.tasa_profesional_bps > 3000) {
    errores.push('La tasa profesional debe estar entre 0 y 3000 bps (30 %).');
  }
  if (!entero(regla.tasa_cliente_bps) || regla.tasa_cliente_bps < 0 || regla.tasa_cliente_bps > 1500) {
    errores.push('La tasa cliente debe estar entre 0 y 1500 bps (15 %).');
  }
  for (const [campo, valor] of [
    ['mínimo profesional', regla.minimo_profesional_clp],
    ['mínimo cliente', regla.minimo_cliente_clp],
  ] as const) {
    if (!entero(valor) || valor < 0) errores.push(`El ${campo} debe ser un entero mayor o igual a 0.`);
  }
  for (const [campo, tope, minimo] of [
    ['tope profesional', regla.tope_profesional_clp, regla.minimo_profesional_clp],
    ['tope cliente', regla.tope_cliente_clp, regla.minimo_cliente_clp],
  ] as const) {
    if (tope == null) continue;
    if (!entero(tope) || tope < 0) errores.push(`El ${campo} debe ser un entero mayor o igual a 0.`);
    else if (tope < minimo) errores.push(`El ${campo} no puede ser menor que su mínimo.`);
  }
  if (regla.tipo_cobro === 'orden_cambio' && regla.minimo_cliente_clp < MINIMO_ORDEN_CAMBIO_CLP) {
    errores.push('La tarifa mínima de una orden de cambio es $500.');
  }
  if (regla.traslado_comision_bps !== 0) errores.push('El traslado tiene 0 % de comisión.');
  return errores;
}

export interface PoliticaComercialEditable {
  orden_cambio_cliente_pct: number;
  orden_cambio_cliente_minimo_clp: number;
  traslado_comision_profesional_pct: number;
  cancel_cliente_libre_horas: number;
  cancel_cliente_tardia_horas: number;
  escrow_conformidad_auto_horas: number;
  escrow_recordatorios_horas: number[];
  garantia_legal_dias_habiles: number;
  payout_exige_rut_titular_igual_verificado: boolean;
}

export function validarPoliticaComercial(p: PoliticaComercialEditable): string[] {
  const errores: string[] = [];
  if (!(p.orden_cambio_cliente_pct >= 0 && p.orden_cambio_cliente_pct <= 15)) errores.push('La tarifa de orden de cambio debe estar entre 0 % y 15 %.');
  if (!entero(p.orden_cambio_cliente_minimo_clp) || p.orden_cambio_cliente_minimo_clp < MINIMO_ORDEN_CAMBIO_CLP) {
    errores.push('El mínimo de la tarifa de orden de cambio no puede ser menor a $500.');
  }
  if (Number(p.traslado_comision_profesional_pct) !== 0) errores.push('La comisión profesional sobre el traslado debe ser 0 %.');
  if (!entero(p.cancel_cliente_libre_horas) || !entero(p.cancel_cliente_tardia_horas) || p.cancel_cliente_libre_horas <= p.cancel_cliente_tardia_horas) {
    errores.push('La ventana de cancelación libre debe ser mayor que la tardía.');
  }
  if (!entero(p.escrow_conformidad_auto_horas) || p.escrow_conformidad_auto_horas < 24 || p.escrow_conformidad_auto_horas > 168) {
    errores.push('El plazo de liberación debe estar entre 24 y 168 horas.');
  } else if (p.escrow_conformidad_auto_horas !== 120) {
    errores.push('Legal fija la liberación en 120 horas (5 días corridos).');
  }
  const rec = p.escrow_recordatorios_horas;
  if (!Array.isArray(rec) || rec.length === 0 || rec.some((h) => !entero(h) || h <= 0)) {
    errores.push('Los recordatorios deben ser horas enteras positivas.');
  } else {
    if (rec.some((h, i) => i > 0 && h <= (rec[i - 1] ?? 0))) errores.push('Los recordatorios deben ir en orden creciente.');
    if (rec.some((h) => h >= p.escrow_conformidad_auto_horas)) errores.push('Cada recordatorio debe ser anterior al plazo de liberación.');
  }
  if (!entero(p.garantia_legal_dias_habiles) || p.garantia_legal_dias_habiles < 30) {
    errores.push('La garantía legal no puede ser menor a 30 días hábiles.');
  }
  if (p.payout_exige_rut_titular_igual_verificado !== true) {
    errores.push('La liquidación debe exigir que el RUT del titular coincida con el RUT verificado.');
  }
  return errores;
}

export function parseRecordatorios(texto: string): number[] {
  return texto
    .split(/[,;\s]+/)
    .map((s) => s.trim())
    .filter(Boolean)
    .map((s) => Number(s));
}

export interface SimulacionServicio {
  tarifaClp: number;
  trasladoClp: number;
  tarifaClienteClp: number;
  comisionProfesionalClp: number;
  comisionTrasladoClp: number;
  totalClienteClp: number;
  netoProfesionalClp: number;
}

export function simularServicio(
  regla: Pick<ReglaComisionEditable, 'tasa_profesional_bps' | 'minimo_profesional_clp' | 'tope_profesional_clp' | 'tasa_cliente_bps' | 'minimo_cliente_clp' | 'tope_cliente_clp'>,
  tarifaClp: number,
  trasladoClp = 0,
): SimulacionServicio {
  const tarifa = Math.max(0, Math.trunc(tarifaClp || 0));
  const traslado = Math.max(0, Math.trunc(trasladoClp || 0));
  const tarifaClienteClp = calculateCommissionClp(tarifa + traslado, regla.tasa_cliente_bps, regla.minimo_cliente_clp, regla.tope_cliente_clp);
  const comisionProfesionalClp = calculateCommissionClp(tarifa, regla.tasa_profesional_bps, regla.minimo_profesional_clp, regla.tope_profesional_clp);
  return {
    tarifaClp: tarifa,
    trasladoClp: traslado,
    tarifaClienteClp,
    comisionProfesionalClp,
    comisionTrasladoClp: 0,
    totalClienteClp: tarifa + traslado + tarifaClienteClp,
    netoProfesionalClp: tarifa - comisionProfesionalClp + traslado,
  };
}

export interface SimulacionOrdenCambio {
  montoBaseClp: number;
  tarifaClienteClp: number;
  comisionProfesionalClp: number;
  totalClienteClp: number;
  netoProfesionalClp: number;
}

/**
 * Orden de cambio: tarifa cliente = % de la regla orden_cambio con mínimo $500,
 * limitada por el tope cliente del rubro menos las tarifas previas del trabajo;
 * comisión profesional = % del rubro limitada por el tope profesional restante.
 */
export function simularOrdenCambio(
  reglaRubro: Pick<ReglaComisionEditable, 'tasa_profesional_bps' | 'tope_profesional_clp' | 'tope_cliente_clp'>,
  reglaOrdenCambio: Pick<ReglaComisionEditable, 'tasa_cliente_bps' | 'minimo_cliente_clp'> | null,
  montoBaseClp: number,
  tarifasClientePreviasClp = 0,
  comisionesProfesionalesPreviasClp = 0,
): SimulacionOrdenCambio {
  const monto = Math.max(0, Math.trunc(montoBaseClp || 0));
  if (monto <= 0) return { montoBaseClp: 0, tarifaClienteClp: 0, comisionProfesionalClp: 0, totalClienteClp: 0, netoProfesionalClp: 0 };
  const bps = reglaOrdenCambio?.tasa_cliente_bps ?? 350;
  const minimo = Math.max(MINIMO_ORDEN_CAMBIO_CLP, reglaOrdenCambio?.minimo_cliente_clp ?? MINIMO_ORDEN_CAMBIO_CLP);
  const bruta = calculateCommissionClp(monto, bps, minimo, null);
  const tarifaClienteClp = reglaRubro.tope_cliente_clp == null
    ? bruta
    : Math.min(bruta, Math.max(0, reglaRubro.tope_cliente_clp - Math.max(0, Math.trunc(tarifasClientePreviasClp))));
  const brutaPro = calculateCommissionClp(monto, reglaRubro.tasa_profesional_bps, 0, null);
  const comisionProfesionalClp = reglaRubro.tope_profesional_clp == null
    ? Math.min(monto, brutaPro)
    : Math.min(monto, brutaPro, Math.max(0, reglaRubro.tope_profesional_clp - Math.max(0, Math.trunc(comisionesProfesionalesPreviasClp))));
  return {
    montoBaseClp: monto,
    tarifaClienteClp,
    comisionProfesionalClp,
    totalClienteClp: monto + tarifaClienteClp,
    netoProfesionalClp: monto - comisionProfesionalClp,
  };
}

export function bpsAPorcentaje(bps: number): string {
  return `${(bps / 100).toLocaleString('es-CL', { maximumFractionDigits: 2 })} %`;
}
