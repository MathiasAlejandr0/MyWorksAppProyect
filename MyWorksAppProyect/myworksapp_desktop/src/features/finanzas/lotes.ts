/**
 * Lotes de liquidación martes y viernes 16:00 (America/Santiago) — Fase A, F-5.
 * Lógica pura (sin React ni Supabase) para poder probarla con node:test.
 */

export const ZONA_LOTES = 'America/Santiago';
export const HORA_CORTE = 16;
/** 2 = martes, 5 = viernes (ISO: lunes = 1 … domingo = 7). */
export const DIAS_CORTE: readonly number[] = [2, 5];

export interface PartesZona {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
  /** ISO: lunes = 1 … domingo = 7. */
  weekday: number;
}

const FMT = new Intl.DateTimeFormat('en-US', {
  timeZone: ZONA_LOTES,
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  weekday: 'short',
  hourCycle: 'h23',
});

const WEEKDAYS: Record<string, number> = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };

export function partesEnSantiago(date: Date): PartesZona {
  const parts = Object.fromEntries(FMT.formatToParts(date).map((p) => [p.type, p.value]));
  return {
    year: Number(parts.year),
    month: Number(parts.month),
    day: Number(parts.day),
    hour: Number(parts.hour) % 24,
    minute: Number(parts.minute),
    second: Number(parts.second),
    weekday: WEEKDAYS[parts.weekday ?? ''] ?? 0,
  };
}

/** Convierte una hora local de Santiago a instante UTC (tolera cambios de horario de verano). */
export function santiagoLocalAUtc(year: number, month: number, day: number, hour: number, minute = 0): Date {
  const deseado = Date.UTC(year, month - 1, day, hour, minute, 0);
  let utc = deseado;
  for (let i = 0; i < 4; i += 1) {
    const p = partesEnSantiago(new Date(utc));
    const comoUtc = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
    const delta = deseado - comoUtc;
    if (delta === 0) break;
    utc += delta;
  }
  return new Date(utc);
}

function sumarDias(year: number, month: number, day: number, dias: number): { year: number; month: number; day: number; weekday: number } {
  const d = new Date(Date.UTC(year, month - 1, day + dias, 12));
  const wd = d.getUTCDay() === 0 ? 7 : d.getUTCDay();
  return { year: d.getUTCFullYear(), month: d.getUTCMonth() + 1, day: d.getUTCDate(), weekday: wd };
}

export interface Corte {
  instante: Date;
  /** martes | viernes */
  dia: 'martes' | 'viernes';
  etiqueta: string;
}

function corteDe(year: number, month: number, day: number, weekday: number): Corte {
  const instante = santiagoLocalAUtc(year, month, day, HORA_CORTE, 0);
  const dia = weekday === 2 ? 'martes' : 'viernes';
  const dd = String(day).padStart(2, '0');
  const mm = String(month).padStart(2, '0');
  return { instante, dia, etiqueta: `${dia} ${dd}-${mm}-${year} 16:00 (hora de Chile)` };
}

/** Próximo corte martes/viernes 16:00 hora de Chile en o después de `ahora`. */
export function proximoCorte(ahora: Date = new Date()): Corte {
  const p = partesEnSantiago(ahora);
  for (let offset = 0; offset <= 7; offset += 1) {
    const d = sumarDias(p.year, p.month, p.day, offset);
    if (!DIAS_CORTE.includes(d.weekday)) continue;
    const corte = corteDe(d.year, d.month, d.day, d.weekday);
    if (corte.instante.getTime() >= ahora.getTime()) return corte;
  }
  throw new Error('No se encontró el próximo corte');
}

/** Último corte martes/viernes 16:00 hora de Chile estrictamente anterior a `ahora`. */
export function corteAnterior(ahora: Date = new Date()): Corte {
  const p = partesEnSantiago(ahora);
  for (let offset = 0; offset >= -7; offset -= 1) {
    const d = sumarDias(p.year, p.month, p.day, offset);
    if (!DIAS_CORTE.includes(d.weekday)) continue;
    const corte = corteDe(d.year, d.month, d.day, d.weekday);
    if (corte.instante.getTime() < ahora.getTime()) return corte;
  }
  throw new Error('No se encontró el corte anterior');
}

/** true si `ahora` cae dentro de la hora posterior a un corte (lote en curso). */
export function corteEnCurso(ahora: Date = new Date()): Corte | null {
  const anterior = corteAnterior(ahora);
  return ahora.getTime() - anterior.instante.getTime() < 60 * 60 * 1000 ? anterior : null;
}

export type EstadoRut =
  | 'coincide'
  | 'sin_profesional'
  | 'rut_profesional_nulo'
  | 'rut_profesional_invalido'
  | 'rut_profesional_no_verificado'
  | 'sin_cuenta_bancaria'
  | 'rut_titular_nulo'
  | 'rut_titular_invalido'
  | 'rut_no_coincide'
  | 'desconocido';

export const ETIQUETA_RUT: Record<EstadoRut, string> = {
  coincide: 'RUT titular coincide con RUT verificado',
  sin_profesional: 'Sin profesional asignado',
  rut_profesional_nulo: 'Profesional sin RUT registrado',
  rut_profesional_invalido: 'RUT profesional inválido',
  rut_profesional_no_verificado: 'RUT profesional no verificado',
  sin_cuenta_bancaria: 'Sin cuenta bancaria registrada',
  rut_titular_nulo: 'Cuenta sin RUT del titular',
  rut_titular_invalido: 'RUT del titular inválido',
  rut_no_coincide: 'RUT del titular distinto al RUT verificado',
  desconocido: 'Estado de RUT no disponible',
};

export function normalizarEstadoRut(value: string | null | undefined): EstadoRut {
  return value && value in ETIQUETA_RUT ? (value as EstadoRut) : 'desconocido';
}

export interface PagoLiquidable {
  idPago: string;
  idTrabajador: string | null;
  estadoPago: string;
  brutoClp: number;
  comisionClp: number;
  netoClp: number;
  /** Momento en que el pago quedó liberable (liberado_en o creado_en). */
  disponibleDesde: string | null;
  tieneCuenta: boolean;
  estadoRut: EstadoRut;
}

export interface ItemLote extends PagoLiquidable {
  elegible: boolean;
  motivoBloqueo: string | null;
  /** true si quedó pendiente de un corte anterior. */
  arrastrado: boolean;
}

export interface Lote {
  corte: Corte;
  items: ItemLote[];
  elegibles: ItemLote[];
  bloqueados: ItemLote[];
  totales: { brutoClp: number; comisionClp: number; netoClp: number };
}

const ESTADOS_LIQUIDABLES = new Set(['retenido', 'autorizado']);

export function motivoBloqueo(pago: PagoLiquidable): string | null {
  if (!ESTADOS_LIQUIDABLES.has(pago.estadoPago)) return 'El pago no está retenido';
  if (!pago.idTrabajador) return ETIQUETA_RUT.sin_profesional;
  if (!pago.tieneCuenta) return ETIQUETA_RUT.sin_cuenta_bancaria;
  if (pago.estadoRut !== 'coincide') return ETIQUETA_RUT[pago.estadoRut];
  if (!(pago.netoClp > 0)) return 'Neto a transferir igual a 0';
  return null;
}

/**
 * Arma el lote del próximo corte: incluye los pagos liquidables disponibles antes del corte
 * (los disponibles antes del corte anterior quedan marcados como arrastrados).
 */
export function armarLote(pagos: PagoLiquidable[], ahora: Date = new Date()): Lote {
  const corte = proximoCorte(ahora);
  const anterior = corteAnterior(corte.instante);
  const items: ItemLote[] = pagos
    .filter((p) => ESTADOS_LIQUIDABLES.has(p.estadoPago))
    .filter((p) => {
      if (!p.disponibleDesde) return true;
      const t = Date.parse(p.disponibleDesde);
      return !Number.isFinite(t) || t < corte.instante.getTime();
    })
    .map((p) => {
      const motivo = motivoBloqueo(p);
      const t = p.disponibleDesde ? Date.parse(p.disponibleDesde) : Number.NaN;
      return {
        ...p,
        elegible: motivo === null,
        motivoBloqueo: motivo,
        arrastrado: Number.isFinite(t) && t < anterior.instante.getTime(),
      };
    })
    .sort((a, b) => Number(b.elegible) - Number(a.elegible) || b.netoClp - a.netoClp);
  const elegibles = items.filter((i) => i.elegible);
  return {
    corte,
    items,
    elegibles,
    bloqueados: items.filter((i) => !i.elegible),
    totales: elegibles.reduce(
      (acc, i) => ({
        brutoClp: acc.brutoClp + i.brutoClp,
        comisionClp: acc.comisionClp + i.comisionClp,
        netoClp: acc.netoClp + i.netoClp,
      }),
      { brutoClp: 0, comisionClp: 0, netoClp: 0 },
    ),
  };
}

export function totalesSeleccion(items: ItemLote[], seleccion: ReadonlySet<string>): { cantidad: number; brutoClp: number; comisionClp: number; netoClp: number } {
  return items
    .filter((i) => i.elegible && seleccion.has(i.idPago))
    .reduce(
      (acc, i) => ({
        cantidad: acc.cantidad + 1,
        brutoClp: acc.brutoClp + i.brutoClp,
        comisionClp: acc.comisionClp + i.comisionClp,
        netoClp: acc.netoClp + i.netoClp,
      }),
      { cantidad: 0, brutoClp: 0, comisionClp: 0, netoClp: 0 },
    );
}
