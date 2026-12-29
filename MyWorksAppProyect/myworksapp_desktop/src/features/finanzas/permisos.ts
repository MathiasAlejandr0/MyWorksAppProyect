/**
 * Permisos de los módulos financieros de la consola — Fase A (Gate).
 * El servidor (RLS + is_admin con AAL2) vuelve a validar cada lectura y mutación.
 */
import { consolePermissions } from '../../authAccess';

export interface AccesoFinanzas {
  /** Puede abrir comisiones, política comercial, lotes y conciliación. */
  ver: boolean;
  /** Puede editar reglas, política y ejecutar lotes (solo administración). */
  editar: boolean;
}

export function accesoFinanzas(role: string): AccesoFinanzas {
  const p = consolePermissions(role);
  const admin = role === 'administrador';
  return { ver: p.viewMoney && admin, editar: p.viewMoney && admin };
}

/** /informes: solo roles con KPI ejecutivos. */
export function puedeVerInformes(role: string): boolean {
  return consolePermissions(role).executive;
}

/** /conciliacion: solo quien ve dinero (administración). */
export function puedeVerConciliacion(role: string): boolean {
  return consolePermissions(role).viewMoney;
}
