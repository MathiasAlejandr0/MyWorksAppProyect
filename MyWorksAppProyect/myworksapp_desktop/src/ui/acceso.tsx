import type { ReactNode } from 'react';
import { EmptyState } from './kit';

/** Gate visual de permisos de consola. El servidor vuelve a validar cada consulta. */
export function Gate({ allow, children }: { allow: boolean; children: ReactNode }) {
  if (!allow) return <EmptyState title="Sin permiso" detail="Tu rol no incluye este módulo." />;
  return children;
}
