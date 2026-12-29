/**
 * SLA legal de disputas (120 h / 5 días corridos) + recordatorios 24/72/96 h (D-4)
 * y evaluación de integridad de evidencia (O-1).
 */

export interface PoliticaSlaDisputa {
  conformidadAutoHoras: number;
  recordatoriosHoras: number[];
  garantiaLegalDiasHabiles: number;
}

export const POLITICA_SLA_DEFECTO: PoliticaSlaDisputa = {
  conformidadAutoHoras: 120,
  recordatoriosHoras: [24, 72, 96],
  garantiaLegalDiasHabiles: 30,
};

export interface HitoRecordatorio {
  hora: number;
  instante: string;
  cumplido: boolean;
}

export interface EstadoSlaDisputa {
  venceLegalEn: string | null;
  horasTranscurridas: number;
  horasRestantes: number;
  vencido: boolean;
  critico: boolean;
  hitos: HitoRecordatorio[];
}

export function calcularSlaDisputa(
  creadoEn: string | null | undefined,
  politica: PoliticaSlaDisputa = POLITICA_SLA_DEFECTO,
  ahoraMs: number = Date.now(),
): EstadoSlaDisputa {
  const inicio = creadoEn ? Date.parse(creadoEn) : Number.NaN;
  const totalHoras = politica.conformidadAutoHoras > 0 ? politica.conformidadAutoHoras : 120;
  if (!Number.isFinite(inicio)) {
    return {
      venceLegalEn: null,
      horasTranscurridas: 0,
      horasRestantes: totalHoras,
      vencido: false,
      critico: false,
      hitos: politica.recordatoriosHoras.map((hora) => ({ hora, instante: '', cumplido: false })),
    };
  }
  const limiteMs = inicio + totalHoras * 3_600_000;
  const transcurridas = Math.max(0, (ahoraMs - inicio) / 3_600_000);
  const restantes = (limiteMs - ahoraMs) / 3_600_000;
  const hitos: HitoRecordatorio[] = [...politica.recordatoriosHoras]
    .sort((a, b) => a - b)
    .map((hora) => {
      const hitoMs = inicio + hora * 3_600_000;
      return {
        hora,
        instante: new Date(hitoMs).toISOString(),
        cumplido: ahoraMs >= hitoMs,
      };
    });
  return {
    venceLegalEn: new Date(limiteMs).toISOString(),
    horasTranscurridas: Math.round(transcurridas * 10) / 10,
    horasRestantes: Math.round(restantes * 10) / 10,
    vencido: restantes <= 0,
    critico: restantes <= 24,
    hitos,
  };
}

export interface InsigniaEvidencia {
  id: string;
  etiqueta: string;
  tono: 'ok' | 'warn' | 'bad';
}

export function insigniasEvidencia(foto: {
  hash_verificado_servidor?: boolean | null;
  gps_mocked?: boolean | null;
  gps_indiciario?: boolean | null;
  duplicado?: boolean | null;
}): InsigniaEvidencia[] {
  const out: InsigniaEvidencia[] = [];
  if (foto.hash_verificado_servidor) {
    out.push({ id: 'hash', etiqueta: 'Hash verificado en servidor', tono: 'ok' });
  } else {
    out.push({ id: 'hash', etiqueta: 'Hash sin verificación de servidor', tono: 'warn' });
  }
  if (foto.gps_mocked) {
    out.push({ id: 'gps-mock', etiqueta: 'GPS simulado detectado', tono: 'bad' });
  } else if (foto.gps_indiciario !== false) {
    out.push({ id: 'gps-ind', etiqueta: 'GPS indiciario', tono: 'warn' });
  } else {
    out.push({ id: 'gps-ok', etiqueta: 'GPS confirmado', tono: 'ok' });
  }
  if (foto.duplicado) {
    out.push({ id: 'dup', etiqueta: 'Evidencia duplicada', tono: 'bad' });
  }
  return out;
}
