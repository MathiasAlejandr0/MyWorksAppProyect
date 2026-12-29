/**
 * Reglas de validación KYC, licencia SEC y monitoreo de purga 30 días (Ley 21.719) — Fase B.
 */
import { isValidChileanRut } from '@myworksapp/shared';

export const RUBROS_EXIGEN_SEC: readonly string[] = ['electricidad', 'gasfiteria'];
export const DIAS_PURGA_KYC_LEY_21719 = 30;

export function requiereLicenciaSec(categoriaServicio: string | null | undefined): boolean {
  return Boolean(categoriaServicio && RUBROS_EXIGEN_SEC.includes(categoriaServicio));
}

export interface KycEditable {
  categoriaServicio: string | null;
  rutProfesional: string;
  rutVerificado: boolean;
  licenciaSecNumero: string;
  licenciaSecVerificada: boolean;
}

export function validarKycProfesional(kyc: KycEditable): string[] {
  const errores: string[] = [];
  const rut = kyc.rutProfesional.trim();
  const sec = kyc.licenciaSecNumero.trim();
  if (rut && !isValidChileanRut(rut)) {
    errores.push('El RUT profesional no es válido (falla verificación módulo 11).');
  }
  if (kyc.rutVerificado && !rut) {
    errores.push('Ingresa un RUT profesional válido antes de marcarlo como verificado.');
  }
  if (kyc.licenciaSecVerificada && !sec) {
    errores.push('Ingresa el número de licencia SEC antes de aprobarla.');
  }
  return errores;
}

export interface AlertaKyc {
  nivel: 'bad' | 'warn';
  texto: string;
}

export function alertasKycProfesional(worker: {
  categoria_servicio?: string | null;
  estado_verificacion?: string | null;
  rut_profesional?: string | null;
  rut_verificado?: boolean | null;
  licencia_sec_numero?: string | null;
  licencia_sec_verificada?: boolean | null;
  verificacion_resuelta_en?: string | null;
  documento_purgado_en?: string | null;
}, ahoraMs: number = Date.now()): AlertaKyc[] {
  const alertas: AlertaKyc[] = [];
  if (!worker.rut_profesional) {
    alertas.push({ nivel: 'bad', texto: 'Sin RUT profesional registrado: las liquidaciones quedarán bloqueadas.' });
  } else if (!worker.rut_verificado) {
    alertas.push({ nivel: 'warn', texto: 'RUT profesional pendiente de verificación.' });
  }
  if (requiereLicenciaSec(worker.categoria_servicio) && !worker.licencia_sec_verificada) {
    alertas.push({
      nivel: 'bad',
      texto: worker.licencia_sec_numero
        ? `Licencia SEC (${worker.licencia_sec_numero}) pendiente de aprobación para ${worker.categoria_servicio}.`
        : `Falta licencia SEC verificada para operar en ${worker.categoria_servicio}.`,
    });
  }
  if (
    (worker.estado_verificacion === 'verificado' || worker.estado_verificacion === 'rechazado')
    && worker.verificacion_resuelta_en
    && !worker.documento_purgado_en
  ) {
    const resueltaMs = Date.parse(worker.verificacion_resuelta_en);
    if (Number.isFinite(resueltaMs)) {
      const dias = Math.floor((ahoraMs - resueltaMs) / 86_400_000);
      if (dias >= DIAS_PURGA_KYC_LEY_21719) {
        alertas.push({
          nivel: 'bad',
          texto: `Documento vencido para purga Ley 21.719 (${dias} días desde resolución, límite 30 días).`,
        });
      } else if (dias >= 25) {
        alertas.push({
          nivel: 'warn',
          texto: `Próximo a purga KYC Ley 21.719 (faltan ${DIAS_PURGA_KYC_LEY_21719 - dias} días).`,
        });
      }
    }
  }
  return alertas;
}
