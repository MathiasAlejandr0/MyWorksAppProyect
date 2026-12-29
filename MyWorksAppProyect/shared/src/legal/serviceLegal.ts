import { isServiceCategoryId, type ServiceCategoryId } from '../domain';

export interface LegalRubroRule {
  slug: ServiceCategoryId;
  requiresSecLicense: boolean;
  requiresLey20227Salvoconducto: boolean;
  requiresPropertyProtocol: boolean;
  minorNonStructuralOnly: boolean;
  normativeRef: string;
}

export const LEGAL_RULES_BY_CATEGORY: Record<ServiceCategoryId, LegalRubroRule> = {
  ensamblaje:      { slug: 'ensamblaje',      requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 19.496' },
  electricidad:    { slug: 'electricidad',    requiresSecLicense: true,  requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'D.S. 8/2019 RIC / D.S. 92/1983 SEC' },
  plomeria:        { slug: 'plomeria',        requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 19.496 / RIDAA' },
  gasfiteria:      { slug: 'gasfiteria',      requiresSecLicense: true,  requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'D.S. 66/2007 SEC' },
  limpieza:        { slug: 'limpieza',        requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 19.496' },
  pintura:         { slug: 'pintura',         requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 19.496' },
  jardineria:      { slug: 'jardineria',      requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 19.496' },
  cerrajeria:      { slug: 'cerrajeria',      requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: true,  minorNonStructuralOnly: false, normativeRef: 'Protocolo propiedad/posesión' },
  construccion:    { slug: 'construccion',    requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: true,  normativeRef: 'LGUC / OGUC obra menor' },
  soporte_tecnico: { slug: 'soporte_tecnico', requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 19.496 / Ley 21.719' },
  mudanza:         { slug: 'mudanza',         requiresSecLicense: false, requiresLey20227Salvoconducto: true,  requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 20.227' },
  climatizacion:   { slug: 'climatizacion',   requiresSecLicense: false, requiresLey20227Salvoconducto: false, requiresPropertyProtocol: false, minorNonStructuralOnly: false, normativeRef: 'Ley 19.496' },
};

export interface ServiceLegalValidationInput {
  category: string | null | undefined;
  workerSecVerified?: boolean;
  hasAssignedWorker?: boolean;
  salvoconductoDeclared?: boolean;
  propertyProtocolAccepted?: boolean;
  isStructuralWork?: boolean;
  legalAck?: boolean;
}

export interface ServiceLegalValidationResult {
  valid: boolean;
  reason?: string;
}

/** Validación legal estricta FAIL-CLOSED para los 12 rubros. */
export function validateServiceLegal(input: ServiceLegalValidationInput): ServiceLegalValidationResult {
  try {
    if (!input.category || !isServiceCategoryId(input.category)) {
      return { valid: false, reason: 'Categoría de servicio no reconocida (bloqueo fail-closed).' };
    }
    const rule = LEGAL_RULES_BY_CATEGORY[input.category];
    if (rule.requiresSecLicense && input.hasAssignedWorker && !input.workerSecVerified) {
      return { valid: false, reason: `El rubro ${input.category} requiere licencia SEC verificada.` };
    }
    if (rule.requiresLey20227Salvoconducto && !input.salvoconductoDeclared && !input.legalAck) {
      return { valid: false, reason: 'Mudanza requiere confirmación de salvoconducto (Ley 20.227).' };
    }
    if (rule.requiresPropertyProtocol && !input.propertyProtocolAccepted && !input.legalAck) {
      return { valid: false, reason: 'Cerrajería requiere aceptar protocolo de propiedad o posesión.' };
    }
    if (rule.minorNonStructuralOnly && input.isStructuralWork) {
      return { valid: false, reason: 'Construcción está limitada a obra menor no estructural.' };
    }
    return { valid: true };
  } catch {
    // Política obligatoria FAIL_CLOSED: ante cualquier error, bloquear
    return { valid: false, reason: 'Error al validar reglas legales del rubro (fail-closed).' };
  }
}
