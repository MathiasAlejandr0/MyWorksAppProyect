/**
 * Exportación contable / SII (Chile) — Fase C.
 * Libro de comisiones de plataforma y liquidaciones a profesionales con IVA 19 %,
 * fecha en America/Santiago y protección contra CSV formula injection.
 */
import { toCsv } from '../../lib/csv';

export const IVA_CHILE_FACTOR = 1.19;

export interface RegistroContableSii {
  fechaIso: string;
  folioOrden: string;
  idPago: string;
  tipoPago: string;
  rutProfesional: string | null;
  brutoClp: number;
  comisionPlataformaClp: number;
  netoProfesionalClp: number;
  reembolsadoClp: number;
  estadoTransferencia: string;
  referencia: string;
}

export interface FilaLibroSii extends RegistroContableSii {
  fechaClt: string;
  comisionNetaClp: number;
  ivaComisionClp: number;
}

const FMT_CLT = new Intl.DateTimeFormat('es-CL', {
  timeZone: 'America/Santiago',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  hourCycle: 'h23',
});

export function formatearFechaClt(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return FMT_CLT.format(d);
}

/** Desglosa la comisión plataforma (IVA incluido en Chile: 19 %). */
export function desglosarIvaComision(comisionTotalClp: number): { neta: number; iva: number } {
  const total = Math.max(0, Math.round(comisionTotalClp));
  const neta = Math.round(total / IVA_CHILE_FACTOR);
  return { neta, iva: total - neta };
}

export function construirLibroSii(registros: RegistroContableSii[]): FilaLibroSii[] {
  return registros.map((r) => {
    const { neta, iva } = desglosarIvaComision(r.comisionPlataformaClp);
    return {
      ...r,
      fechaClt: formatearFechaClt(r.fechaIso),
      comisionNetaClp: neta,
      ivaComisionClp: iva,
    };
  });
}

export function resumirLibroSii(filas: FilaLibroSii[]): {
  cantidad: number;
  brutoClp: number;
  comisionClp: number;
  comisionNetaClp: number;
  ivaComisionClp: number;
  netoProfesionalClp: number;
  reembolsadoClp: number;
} {
  return filas.reduce(
    (acc, f) => ({
      cantidad: acc.cantidad + 1,
      brutoClp: acc.brutoClp + f.brutoClp,
      comisionClp: acc.comisionClp + f.comisionPlataformaClp,
      comisionNetaClp: acc.comisionNetaClp + f.comisionNetaClp,
      ivaComisionClp: acc.ivaComisionClp + f.ivaComisionClp,
      netoProfesionalClp: acc.netoProfesionalClp + f.netoProfesionalClp,
      reembolsadoClp: acc.reembolsadoClp + f.reembolsadoClp,
    }),
    { cantidad: 0, brutoClp: 0, comisionClp: 0, comisionNetaClp: 0, ivaComisionClp: 0, netoProfesionalClp: 0, reembolsadoClp: 0 },
  );
}

/** Genera CSV contable SII con BOM UTF-8 y neutralización de fórmulas. */
export function csvLibroSii(filas: FilaLibroSii[]): string {
  return toCsv(
    [
      'Fecha CLT',
      'Folio / Orden de compra',
      'ID Pago',
      'Tipo cobro',
      'RUT profesional',
      'Bruto CLP',
      'Comisión plataforma (IVA incl.)',
      'Comisión neta CLP',
      'IVA 19 % CLP',
      'Neto profesional CLP',
      'Reembolsado CLP',
      'Estado transferencia',
      'Referencia bancaria',
    ],
    filas.map((f) => [
      f.fechaClt,
      f.folioOrden,
      f.idPago,
      f.tipoPago,
      f.rutProfesional ?? 'SIN_RUT',
      f.brutoClp,
      f.comisionPlataformaClp,
      f.comisionNetaClp,
      f.ivaComisionClp,
      f.netoProfesionalClp,
      f.reembolsadoClp,
      f.estadoTransferencia,
      f.referencia,
    ]),
  );
}
