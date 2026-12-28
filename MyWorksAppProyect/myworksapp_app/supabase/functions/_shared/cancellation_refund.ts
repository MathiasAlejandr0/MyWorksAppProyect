export type CancellationPayment = {
  id: string;
  monto: number;
  comision_cliente_clp?: number | null;
  monto_traslado_clp?: number | null;
  tipo_pago: string;
};

export type CancellationRefundItem = {
  id: string;
  monto: number;
  reembolso: number;
  retenido: number;
  compensacion: number;
};

/** Interpreta fechas ISO y la representación textual de timestamptz de PostgreSQL. */
export function parseScheduledDate(value: unknown): number | null {
  if (typeof value !== "string") return null;
  const s = value.trim();
  const match = s.match(
    /^(\d{4}-\d{2}-\d{2})(?:[ T](\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?)\s*(Z|[+-]\d{2}(?::?\d{2})?)?)?$/i,
  );
  if (!match) return null;
  let zone = (match[3] || "Z").toUpperCase();
  if (/^[+-]\d{2}$/.test(zone)) zone += ":00";
  else if (/^[+-]\d{4}$/.test(zone)) zone = zone.slice(0, 3) + ":" + zone.slice(3);
  const parsed = Date.parse(`${match[1]}T${match[2] || "00:00:00"}${zone}`);
  return Number.isFinite(parsed) ? parsed : null;
}

export function cancellationHours(value: unknown, nowMs = Date.now()): number | null {
  const scheduled = parseScheduledDate(value);
  return scheduled === null ? null : (scheduled - nowMs) / 3_600_000;
}

/** Distribuye el reembolso neto entre los cobros, sin generar devoluciones de monto cero. */
export function planCancellationRefunds(
  payments: CancellationPayment[],
  netRefund: number,
  compensation: number,
): CancellationRefundItem[] | null {
  const total = payments.reduce((sum, p) => sum + Number(p.monto), 0);
  if (
    !Number.isSafeInteger(netRefund) || netRefund <= 0 ||
    !Number.isSafeInteger(total) || netRefund > total ||
    !Number.isSafeInteger(compensation) || compensation < 0 ||
    compensation > total - netRefund ||
    payments.some((p) => !Number.isSafeInteger(Number(p.monto)) || Number(p.monto) <= 0)
  ) return null;

  const ordered = [...payments].sort((a, b) =>
    Number(b.tipo_pago === "principal") - Number(a.tipo_pago === "principal")
  );
  const deduction = total - netRefund;
  let refunds = ordered.map((p) => Number(p.monto));

  if (deduction > 0) {
    const single = ordered.findIndex((p) => Number(p.monto) > deduction);
    if (single >= 0) {
      refunds[single] -= deduction;
    } else {
      if (netRefund < ordered.length) return null;
      const fractions = ordered.map((p, index) => {
        const exact = (netRefund * Number(p.monto)) / total;
        return { index, fraction: exact - Math.floor(exact), base: Math.floor(exact) };
      });
      refunds = fractions.map((f) => f.base);
      let remainder = netRefund - refunds.reduce((a, b) => a + b, 0);
      for (const f of [...fractions].sort((a, b) => b.fraction - a.fraction || a.index - b.index)) {
        if (remainder <= 0) break;
        refunds[f.index] += 1;
        remainder -= 1;
      }
      for (let i = 0; i < refunds.length; i++) {
        if (refunds[i] > 0) continue;
        const donor = refunds.findIndex((amount) => amount > 1);
        if (donor < 0) return null;
        refunds[donor] -= 1;
        refunds[i] += 1;
      }
    }
  }

  let remainingCompensation = compensation;
  return ordered.map((p, index) => {
    const monto = Number(p.monto);
    const retenido = monto - refunds[index];
    const compensacion = Math.min(retenido, remainingCompensation);
    remainingCompensation -= compensacion;
    return { id: String(p.id), monto, reembolso: refunds[index], retenido, compensacion };
  });
}
