/**
 * Fuente de verdad de dominio alineada a Flutter (códigos BD en español):
 * - AppConstants (lib/core/utils/constants.dart)
 * - PricingConstants (lib/core/domain/pricing_constants.dart)
 * - WorkerJobStatus (lib/core/utils/worker_job_status.dart)
 * - DisputeModel status literals
 */

// —— Roles (AppConstants) ——
export const UserRoles = {
  user: 'usuario',
  worker: 'trabajador',
  admin: 'administrador',
  support: 'soporte',
  qa: 'qa',
} as const;

export type UserRole = (typeof UserRoles)[keyof typeof UserRoles];

export const USER_ROLES = [
  UserRoles.user,
  UserRoles.worker,
  UserRoles.admin,
  UserRoles.support,
  UserRoles.qa,
] as const;

// —— Job statuses (AppConstants + PricingConstants) ——
export const JobStatuses = {
  pending: 'pendiente',
  accepted: 'aceptado',
  enRoute: 'en_camino',
  inProgress: 'en_curso',
  completed: 'completado',
  cancelled: 'cancelado',
  expired: 'expirado',
  noShow: 'no_asistio',
  awaitingPayment: 'esperando_pago',
  awaitingQuotes: 'esperando_cotizaciones',
  quoteSelected: 'cotizacion_seleccionada',
  pausedChangeOrder: 'pausado_orden_cambio',
  awaitingClientApproval: 'esperando_aprobacion_cliente',
} as const;

export type JobStatus = (typeof JobStatuses)[keyof typeof JobStatuses];

export const JOB_STATUSES = Object.values(JobStatuses);

/**
 * Espejo de WorkerJobStatus.activeStatuses:
 * estados que mantienen al profesional "ocupado".
 */
export const WORKER_ACTIVE_JOB_STATUSES: readonly JobStatus[] = [
  JobStatuses.accepted,
  JobStatuses.enRoute,
  JobStatuses.inProgress,
  JobStatuses.awaitingClientApproval,
  JobStatuses.awaitingPayment,
  JobStatuses.pausedChangeOrder,
  JobStatuses.quoteSelected,
];

export function isWorkerActiveJobStatus(status: string): boolean {
  return (WORKER_ACTIVE_JOB_STATUSES as readonly string[]).includes(status);
}

// —— Payment statuses (PricingConstants / PaymentModel) ——
export const PaymentStatuses = {
  none: 'ninguno',
  pending: 'pendiente',
  authorized: 'autorizado',
  held: 'retenido',
  released: 'liberado',
  refunded: 'reembolsado',
  voided: 'anulado',
  failed: 'fallido',
} as const;

export type PaymentStatus = (typeof PaymentStatuses)[keyof typeof PaymentStatuses];

export const PAYMENT_STATUSES = Object.values(PaymentStatuses);

// —— Pricing modes (PricingConstants) ——
export const PricingModes = {
  legacy: 'legado',
  fixedPrice: 'precio_fijo',
  hourlyBlock: 'bloque_horas',
  openQuote: 'cotizacion_abierta',
} as const;

export type PricingMode = (typeof PricingModes)[keyof typeof PricingModes];

export const PRICING_MODES = Object.values(PricingModes);

// —— Dispute statuses (DisputeModel) ——
export const DisputeStatuses = {
  open: 'abierta',
  underReview: 'en_revision',
  needsHuman: 'requiere_humano',
  refundPending: 'reembolso_pendiente',
  resolved: 'resuelta',
} as const;

export type DisputeStatus =
  (typeof DisputeStatuses)[keyof typeof DisputeStatuses];

export const DISPUTE_STATUSES = Object.values(DisputeStatuses);

// —— Service categories (12 rubros canónicos — fuente única de verdad) ——
export const ServiceCategories = {
  ensamblaje: 'ensamblaje',
  electricidad: 'electricidad',
  plomeria: 'plomeria',
  gasfiteria: 'gasfiteria',
  limpieza: 'limpieza',
  pintura: 'pintura',
  jardineria: 'jardineria',
  cerrajeria: 'cerrajeria',
  construccion: 'construccion',
  soporteTecnico: 'soporte_tecnico',
  mudanza: 'mudanza',
  climatizacion: 'climatizacion',
} as const;

export type ServiceCategoryId =
  (typeof ServiceCategories)[keyof typeof ServiceCategories];

export const SERVICE_CATEGORIES: readonly ServiceCategoryId[] = [
  ServiceCategories.ensamblaje,
  ServiceCategories.electricidad,
  ServiceCategories.plomeria,
  ServiceCategories.gasfiteria,
  ServiceCategories.limpieza,
  ServiceCategories.pintura,
  ServiceCategories.jardineria,
  ServiceCategories.cerrajeria,
  ServiceCategories.construccion,
  ServiceCategories.soporteTecnico,
  ServiceCategories.mudanza,
  ServiceCategories.climatizacion,
] as const;

export const SERVICE_CATEGORY_LABELS: Record<ServiceCategoryId, string> = {
  ensamblaje: 'Armado',
  electricidad: 'Electricidad',
  plomeria: 'Plomería',
  gasfiteria: 'Gasfitería',
  limpieza: 'Limpieza',
  pintura: 'Pintura',
  jardineria: 'Jardinería',
  cerrajeria: 'Cerrajería',
  construccion: 'Construcción',
  soporte_tecnico: 'Soporte técnico',
  mudanza: 'Mudanza',
  climatizacion: 'Climatización',
};

export const SERVICE_CATEGORY_PROFESSIONS: Record<ServiceCategoryId, string> = {
  ensamblaje: 'Armador',
  electricidad: 'Electricista',
  plomeria: 'Plomero',
  gasfiteria: 'Gasfíter SEC',
  limpieza: 'Limpieza',
  pintura: 'Pintor',
  jardineria: 'Jardinero',
  cerrajeria: 'Cerrajero',
  construccion: 'Constructor',
  soporte_tecnico: 'Técnico TI',
  mudanza: 'Mudanza',
  climatizacion: 'Técnico Climatización',
};

export function isServiceCategoryId(value: string): value is ServiceCategoryId {
  return (SERVICE_CATEGORIES as readonly string[]).includes(value);
}
