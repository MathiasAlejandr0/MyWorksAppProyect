import { tbkOneclickRefund, tbkRefund } from "./tbk.ts";

type RefundAdmin = {
  from: (table: string) => any;
};

/**
 * Pide el reembolso una sola vez.
 * Si Transbank ya devolvió y la base no alcanzó a guardarlo, el reintento
 * solo escribe `reembolsado` y no vuelve a llamar a la tarjeta.
 */
export async function refundHeldPaymentOnce(
  admin: RefundAdmin,
  paymentId: string,
  refundAmount?: number,
): Promise<{ status: "already" | "refunded"; payment: Record<string, unknown> }> {
  const { data: payment, error } = await admin
    .from("pagos")
    .select("*")
    .eq("id", paymentId)
    .maybeSingle();
  if (error || !payment) throw new Error("Pago no encontrado");
  if (payment.estado === "reembolsado") {
    return { status: "already", payment };
  }
  if (payment.estado === "liberado") {
    throw new Error("El pago ya fue liberado al profesional");
  }
  if (!["autorizado", "retenido", "pendiente"].includes(payment.estado)) {
    throw new Error("Estado no reembolsable");
  }

  const originalAmount = Number(payment.monto);
  const savedAmount = payment.monto_reembolsado_clp == null
    ? null
    : Number(payment.monto_reembolsado_clp);
  let amount = originalAmount;
  let tracked = savedAmount !== null;

  if (payment.reembolso_solicitado_en) {
    // El monto enviado a Transbank quedó fijado al reclamar el pago.
    amount = savedAmount ?? originalAmount;
  } else if (refundAmount !== undefined) {
    if (
      typeof refundAmount !== "number" || !Number.isSafeInteger(refundAmount) ||
      refundAmount <= 0 || !Number.isFinite(originalAmount) ||
      refundAmount > originalAmount
    ) {
      throw new Error("Monto de reembolso inválido");
    }
    if (savedAmount !== null && savedAmount !== refundAmount) {
      throw new Error("El monto no coincide con el reembolso registrado");
    }
    amount = refundAmount;
    tracked = true;
  } else if (savedAmount !== null) {
    amount = savedAmount;
  }

  if (tracked && (!Number.isSafeInteger(amount) || amount <= 0 || amount > originalAmount)) {
    throw new Error("Monto de reembolso inválido");
  }

  if (!payment.reembolso_solicitado_en) {
    const claimedAt = new Date().toISOString();
    let claimQuery = admin
      .from("pagos")
      .update(
        tracked
          ? { reembolso_solicitado_en: claimedAt, monto_reembolsado_clp: amount }
          : { reembolso_solicitado_en: claimedAt },
      )
      .eq("id", paymentId)
      .is("reembolso_solicitado_en", null);
    if (savedAmount !== null) {
      claimQuery = claimQuery.eq("monto_reembolsado_clp", amount);
    } else if (tracked || Object.prototype.hasOwnProperty.call(payment, "monto_reembolsado_clp")) {
      claimQuery = claimQuery.is("monto_reembolsado_clp", null);
    }
    const { data: claimed } = await claimQuery
      .in("estado", ["autorizado", "retenido", "pendiente"])
      .select("id")
      .maybeSingle();
    if (!claimed) {
      const { data: again } = await admin
        .from("pagos")
        .select("estado")
        .eq("id", paymentId)
        .maybeSingle();
      if (again?.estado === "reembolsado") {
        return { status: "already", payment: again };
      }
      throw new Error("Reembolso en curso. Reintenta en unos segundos.");
    }
    const oneclickDetail = String(
      payment.orden_detalle_oneclick || payment.token_tbk || "",
    );
    const canRefund = payment.metodo_pago === "oneclick"
      ? Boolean(payment.buy_order) && Boolean(oneclickDetail)
      : Boolean(payment.token_tbk);
    if (!canRefund) {
      const tbkEnv = (globalThis as { Deno?: { env: { get(name: string): string | undefined } } })
        .Deno?.env.get("TBK_ENV") || "integration";
      if (tbkEnv.toLowerCase() === "production") {
        await admin
          .from("pagos")
          .update({ reembolso_solicitado_en: null })
          .eq("id", paymentId);
        throw new Error("El cobro no tiene token de Transbank para devolverlo a la tarjeta");
      }
    } else {
      try {
        if (payment.metodo_pago === "oneclick") {
          const buyOrder = String(payment.buy_order || "");
          const detail = oneclickDetail;
          if (!buyOrder || !detail) {
            throw new Error("El cobro Oneclick no tiene orden para devolverlo a la tarjeta");
          }
          await tbkOneclickRefund({
            buyOrder,
            detailBuyOrder: detail,
            amount,
          });
        } else {
          await tbkRefund(String(payment.token_tbk), amount);
        }
      } catch (e) {
        await admin
          .from("pagos")
          .update({ reembolso_solicitado_en: null })
          .eq("id", paymentId)
          .is("reembolsado_en", null);
        throw e;
      }
    }
  }

  const now = new Date().toISOString();
  const { data: updated, error: upErr } = await admin
    .from("pagos")
    .update({
      estado: "reembolsado",
      reembolsado_en: now,
      actualizado_en: now,
      ...(tracked ? { monto_reembolsado_clp: amount } : {}),
    })
    .eq("id", paymentId)
    .select(
      "id, id_trabajo, monto, moneda, estado, metodo_pago, id_transaccion, autorizado_en, liberado_en, reembolsado_en, creado_en, actualizado_en" + (tracked ? ", monto_reembolsado_clp" : ""),
    )
    .single();
  if (upErr || !updated) {
    throw new Error("No se pudo registrar el reembolso");
  }
  if (updated.id_trabajo) {
    const { count, error: leftErr } = await admin
      .from("pagos")
      .select("id", { count: "exact", head: true })
      .eq("id_trabajo", updated.id_trabajo)
      .in("tipo_pago", ["principal", "orden_cambio", "horas_extra"])
      .in("estado", ["autorizado", "retenido"]);
    if (!leftErr && count === 0) {
      await admin
        .from("trabajos")
        .update({
          estado_pago: "reembolsado",
          actualizado_en: now,
        })
        .eq("id", updated.id_trabajo);
    }
  }
  return { status: "refunded", payment: updated };
}
