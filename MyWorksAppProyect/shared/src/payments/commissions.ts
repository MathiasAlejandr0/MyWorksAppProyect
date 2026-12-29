import { isServiceCategoryId, type ServiceCategoryId } from '../domain';

export interface RubroCommissionRule {
  slug: ServiceCategoryId;
  clientBps: number;
  clientMinClp: number;
  clientCapClp: number;
  workerBps: number;
  workerMinClp: number;
  workerCapClp: number;
}

export const COMMERCIAL_POLICY_V1 = {
  version: '1.0.0',
  changeOrderClientBps: 350, // 3.5%
  changeOrderClientMinClp: 500,
  travelWorkerCommissionBps: 0, // 0% comisión profesional sobre traslado
  escrowAutoReleaseHours: 120, // 5 días corridos (prevalece Legal art. 3° letra a Ley 19.496)
  escrowReminderHours: [24, 72, 96] as const,
  legalGuaranteeBusinessDays: 30,
  idDocumentPurgeDays: 30, // Ley 21.719
} as const;

export const COMMISSION_RULES_V1: Record<ServiceCategoryId, RubroCommissionRule> = {
  limpieza:        { slug: 'limpieza',        clientBps: 300, clientMinClp: 500, clientCapClp:  4500, workerBps: 400, workerMinClp: 1000, workerCapClp:  6000 },
  jardineria:      { slug: 'jardineria',      clientBps: 300, clientMinClp: 500, clientCapClp:  5000, workerBps: 400, workerMinClp: 1000, workerCapClp:  7000 },
  ensamblaje:      { slug: 'ensamblaje',      clientBps: 300, clientMinClp: 500, clientCapClp:  5000, workerBps: 450, workerMinClp: 1000, workerCapClp:  7000 },
  soporte_tecnico: { slug: 'soporte_tecnico', clientBps: 300, clientMinClp: 500, clientCapClp:  6000, workerBps: 500, workerMinClp: 1000, workerCapClp:  9000 },
  pintura:         { slug: 'pintura',         clientBps: 300, clientMinClp: 500, clientCapClp: 10000, workerBps: 500, workerMinClp: 1000, workerCapClp: 15000 },
  plomeria:        { slug: 'plomeria',        clientBps: 300, clientMinClp: 500, clientCapClp:  8000, workerBps: 550, workerMinClp: 1000, workerCapClp: 12000 },
  electricidad:    { slug: 'electricidad',    clientBps: 300, clientMinClp: 500, clientCapClp: 10000, workerBps: 550, workerMinClp: 1000, workerCapClp: 15000 },
  cerrajeria:      { slug: 'cerrajeria',      clientBps: 300, clientMinClp: 500, clientCapClp:  6000, workerBps: 600, workerMinClp: 1500, workerCapClp: 10000 },
  gasfiteria:      { slug: 'gasfiteria',      clientBps: 300, clientMinClp: 500, clientCapClp: 10000, workerBps: 600, workerMinClp: 1500, workerCapClp: 15000 },
  mudanza:         { slug: 'mudanza',         clientBps: 300, clientMinClp: 500, clientCapClp: 12000, workerBps: 650, workerMinClp: 1500, workerCapClp: 22000 },
  climatizacion:   { slug: 'climatizacion',   clientBps: 300, clientMinClp: 500, clientCapClp: 15000, workerBps: 650, workerMinClp: 1500, workerCapClp: 25000 },
  construccion:    { slug: 'construccion',    clientBps: 300, clientMinClp: 500, clientCapClp: 18000, workerBps: 700, workerMinClp: 1500, workerCapClp: 35000 },
};

const DEFAULT_FALLBACK_RULE: Omit<RubroCommissionRule, 'slug'> = {
  clientBps: 300,
  clientMinClp: 500,
  clientCapClp: 10000,
  workerBps: 500,
  workerMinClp: 1000,
  workerCapClp: 15000,
};

export function getCommissionRule(category?: string | null): Omit<RubroCommissionRule, 'slug'> {
  if (category && isServiceCategoryId(category)) {
    return COMMISSION_RULES_V1[category];
  }
  return DEFAULT_FALLBACK_RULE;
}

/** Aritmética entera half-up en basis points (paridad exacta con SQL calcular_comision_clp). */
export function calculateCommissionClp(
  amountClp: number,
  rateBps: number,
  minClp = 0,
  capClp?: number | null,
): number {
  const amount = Math.trunc(amountClp);
  if (!Number.isFinite(amount) || amount <= 0 || rateBps < 0) return 0;
  const raw = Math.floor((amount * rateBps + 5000) / 10000);
  const withMin = Math.max(minClp, raw);
  const withCap = capClp != null && capClp >= 0 ? Math.min(capClp, withMin) : withMin;
  return Math.min(amount, withCap);
}

export interface OrderCommissionBreakdown {
  serviceClp: number;
  travelClp: number;
  clientFeeClp: number;
  workerCommissionClp: number;
  clientTotalClp: number;
  workerNetClp: number;
  workerBps: number;
  clientBps: number;
}

/** Calcula desglose principal: traslado tiene 0% comisión profesional. */
export function calculateOrderBreakdown(
  category: string | null | undefined,
  serviceClp: number,
  travelClp = 0,
): OrderCommissionBreakdown {
  const safeService = Math.max(0, Math.trunc(serviceClp));
  const safeTravel = Math.max(0, Math.trunc(travelClp));
  const rule = getCommissionRule(category);

  const workerCommissionClp = calculateCommissionClp(
    safeService,
    rule.workerBps,
    rule.workerMinClp,
    rule.workerCapClp,
  );
  const clientFeeClp = calculateCommissionClp(
    safeService + safeTravel,
    rule.clientBps,
    rule.clientMinClp,
    rule.clientCapClp,
  );

  return {
    serviceClp: safeService,
    travelClp: safeTravel,
    clientFeeClp,
    workerCommissionClp,
    clientTotalClp: safeService + safeTravel + clientFeeClp,
    workerNetClp: (safeService - workerCommissionClp) + safeTravel,
    workerBps: rule.workerBps,
    clientBps: rule.clientBps,
  };
}

/** Orden de cambio: 3.5% cliente (mín $500) + % rubro profesional, respetando tope combinado del trabajo. */
export function calculateChangeOrderBreakdown(
  category: string | null | undefined,
  changeOrderAmountClp: number,
  previousClientFeesClp = 0,
  previousWorkerCommissionsClp = 0,
): {
  amountClp: number;
  clientFeeClp: number;
  workerCommissionClp: number;
  clientTotalClp: number;
  workerNetClp: number;
} {
  const amount = Math.max(0, Math.trunc(changeOrderAmountClp));
  if (amount <= 0) {
    return { amountClp: 0, clientFeeClp: 0, workerCommissionClp: 0, clientTotalClp: 0, workerNetClp: 0 };
  }
  const rule = getCommissionRule(category);
  const rawClientFee = calculateCommissionClp(
    amount,
    COMMERCIAL_POLICY_V1.changeOrderClientBps,
    COMMERCIAL_POLICY_V1.changeOrderClientMinClp,
    null,
  );
  const clientCapRoom = Math.max(0, rule.clientCapClp - Math.max(0, Math.trunc(previousClientFeesClp)));
  const clientFeeClp = Math.min(rawClientFee, clientCapRoom);

  const rawWorkerFee = calculateCommissionClp(amount, rule.workerBps, 0, null);
  const workerCapRoom = Math.max(0, rule.workerCapClp - Math.max(0, Math.trunc(previousWorkerCommissionsClp)));
  const workerCommissionClp = Math.min(amount, rawWorkerFee, workerCapRoom);

  return {
    amountClp: amount,
    clientFeeClp,
    workerCommissionClp,
    clientTotalClp: amount + clientFeeClp,
    workerNetClp: amount - workerCommissionClp,
  };
}

export interface CancellationPolicyResult {
  allowedAuto: boolean;
  requiresDispute: boolean;
  clientRefundClp: number;
  workerCompensationClp: number;
  platformRetentionClp: number;
  penalizeWorker: boolean;
  reason: string;
}

/** Espejo exacto de public.calcular_politica_cancelacion en SQL. */
export function evaluateCancellationPolicy(params: {
  jobStatus: string;
  actor: 'cliente' | 'profesional' | 'trabajador' | 'admin';
  hoursNotice?: number | null;
  totalPaidClp: number;
  clientFeeClp?: number;
  travelClp?: number;
}): CancellationPolicyResult {
  const status = params.jobStatus.trim().toLowerCase();
  const actor = params.actor;
  const total = Math.max(0, Math.trunc(params.totalPaidClp));
  const clientFee = Math.max(0, Math.trunc(params.clientFeeClp ?? 0));
  const travel = Math.max(0, Math.trunc(params.travelClp ?? 0));
  const hours = params.hoursNotice ?? null;

  if (['en_curso', 'pausado_orden_cambio', 'esperando_aprobacion_cliente'].includes(status) && actor !== 'admin') {
    return {
      allowedAuto: false,
      requiresDispute: true,
      clientRefundClp: 0,
      workerCompensationClp: 0,
      platformRetentionClp: 0,
      penalizeWorker: false,
      reason: 'Trabajo en curso: el reembolso solo procede mediante disputa revisada.',
    };
  }

  if (actor === 'profesional' || actor === 'trabajador' || actor === 'admin') {
    return {
      allowedAuto: true,
      requiresDispute: false,
      clientRefundClp: total,
      workerCompensationClp: 0,
      platformRetentionClp: 0,
      penalizeWorker: (actor === 'profesional' || actor === 'trabajador') && (hours ?? 0) < 12,
      reason: 'Cancelación iniciada por el profesional o administración: reembolso 100% al cliente.',
    };
  }

  if (status === 'en_camino' || (hours !== null && hours < 2)) {
    const comp = Math.min(
      total,
      Math.max(travel + 5000, Math.min(15000, Math.floor((total * 25 + 50) / 100))),
    );
    return {
      allowedAuto: true,
      requiresDispute: false,
      clientRefundClp: Math.max(0, total - comp),
      workerCompensationClp: comp,
      platformRetentionClp: 0,
      penalizeWorker: false,
      reason: 'Cancelación tardía (< 2 h o profesional en camino): compensación al profesional.',
    };
  }

  if (hours !== null && hours <= 24 && status === 'aceptado') {
    const retention = Math.min(total, Math.max(clientFee, 2000));
    return {
      allowedAuto: true,
      requiresDispute: false,
      clientRefundClp: Math.max(0, total - retention),
      workerCompensationClp: 0,
      platformRetentionClp: retention,
      penalizeWorker: false,
      reason: 'Cancelación entre 2 h y 24 h con agenda confirmada: retención de gestión/pasarela.',
    };
  }

  return {
    allowedAuto: true,
    requiresDispute: false,
    clientRefundClp: total,
    workerCompensationClp: 0,
    platformRetentionClp: 0,
    penalizeWorker: false,
    reason: 'Cancelación con anticipación suficiente: reembolso 100%.',
  };
}
