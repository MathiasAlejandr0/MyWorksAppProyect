import type { ReactNode } from 'react';
import { markTotpVerified, totpFresh } from '../lib/totp';
import { supabase } from '../supabaseClient';
import { EmptyState } from './kit';

/** Gate visual de permisos de consola. El servidor vuelve a validar cada consulta. */
export function Gate({ allow, children }: { allow: boolean; children: ReactNode }) {
  if (!allow) return <EmptyState title="Sin permiso" detail="Tu rol no incluye este módulo." />;
  return children;
}

/** Re-verificación TOTP para acciones sensibles (válida 5 minutos). */
export async function reverify(code: string): Promise<boolean> {
  if (totpFresh()) return true;
  const listed = await supabase.auth.mfa.listFactors();
  const factor = listed.data?.totp.find((item) => item.status === 'verified');
  if (!factor) return false;
  const challenge = await supabase.auth.mfa.challenge({ factorId: factor.id });
  if (challenge.error || !challenge.data) return false;
  const verified = await supabase.auth.mfa.verify({
    factorId: factor.id,
    challengeId: challenge.data.id,
    code,
  });
  if (verified.error) return false;
  markTotpVerified();
  return true;
}
