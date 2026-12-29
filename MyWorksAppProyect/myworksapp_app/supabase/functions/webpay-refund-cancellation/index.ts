import { corsHeadersFor, jsonResponse } from "../_shared/cors.ts";
import { isKillSwitchOn, killSwitchResponse } from "../_shared/kill_switch.ts";
import { publicErrorMessage } from "../_shared/safe_error.ts";
import { scheduleRefundEmail } from "../_shared/payment_mail.ts";
import { refundHeldPaymentOnce } from "../_shared/refund_once.ts";
import {
  cancellationHours,
  planCancellationRefunds,
  type CancellationPayment,
  type CancellationRefundItem,
} from "../_shared/cancellation_refund.ts";
import { requireAdmin } from "../_shared/require_admin.ts";
import { serviceClient, userClient } from "../_shared/supabase.ts";
import { ipBloqueada, pagosPausados } from "../_shared/defensa.ts";
import { clientIp } from "../_shared/rate_limit.ts";

const OPEN_DISPUTE = [
  "abierta",
  "en_revision",
  "requiere_humano",
  "reembolso_pendiente",
];

const REFUNDABLE_TYPES = ["principal", "orden_cambio", "horas_extra"];

/**
 * Devuelve principal, orden de cambio y horas extra antes de cancelar.
 * No cierra el trabajo: eso lo hace la transición.
 * Con disputa abierta solo el cliente que la abrió (o un admin) puede devolver.
 * En una entrega en revisión, sin disputa, solo el cliente o un admin.
 */
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeadersFor(req) });
  }
  if (req.method !== "POST") {
    return jsonResponse(req, { error: "Method not allowed" }, 405);
  }
  if (isKillSwitchOn("MWA_READ_ONLY") || isKillSwitchOn("MWA_KILL_WEBPAY")) {
    return jsonResponse(req, killSwitchResponse(), 503);
  }

  try {
    const userSb = userClient(req);
    const {
      data: { user },
    } = await userSb.auth.getUser();
    if (!user) return jsonResponse(req, { error: "No autenticado" }, 401);

    const body = await req.json();
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return jsonResponse(req, { error: "Solicitud inválida" }, 400);
    }
    const jobId = String(body.jobId || "").trim();
    if (!jobId) return jsonResponse(req, { error: "jobId requerido" }, 400);
    const serverFields = [
      "hoursNotice", "totalClp", "clientFeeClp", "travelFeeClp",
      "amount", "refundAmount", "monto", "montoClp",
      "p_horas_anticipacion", "p_monto_total_clp", "p_tarifa_cliente_clp",
      "p_traslado_clp", "reembolso_cliente_clp",
    ];
    if (serverFields.some((field) => Object.prototype.hasOwnProperty.call(body, field))) {
      return jsonResponse(
        req,
        { error: "Las horas de aviso y los montos de cancelación los calcula el servidor." },
        400,
      );
    }

    const admin = serviceClient();
    if (await pagosPausados(admin) || await ipBloqueada(admin, clientIp(req))) {
      return jsonResponse(req, killSwitchResponse(), 503);
    }
    const adminGate = await requireAdmin(userSb);
    const isAdmin = adminGate.ok;

    const { data: job, error: jobErr } = await admin
      .from("trabajos")
      .select("id, estado, id_usuario, id_trabajador, fecha_programada")
      .eq("id", jobId)
      .maybeSingle();
    if (jobErr || !job) return jsonResponse(req, { error: "Trabajo no encontrado" }, 404);
    const isClient = job.id_usuario === user.id;
    const party = isClient || job.id_trabajador === user.id;
    if (!isAdmin && !party) {
      return jsonResponse(req, { error: "No puedes devolver este pago" }, 403);
    }

    const { data: disputes, error: disputeErr } = await admin
      .from("disputas")
      .select("abierta_por")
      .eq("id_trabajo", jobId)
      .in("estado", OPEN_DISPUTE);
    if (disputeErr) {
      return jsonResponse(req, { error: "No se pudo revisar la disputa" }, 500);
    }
    const openDisputes = disputes ?? [];
    if (openDisputes.length > 0 && !isAdmin) {
      const openedByClient = openDisputes.every((row) => row.abierta_por === job.id_usuario);
      if (!isClient || !openedByClient) {
        return jsonResponse(
          req,
          { error: "Hay una disputa abierta. Solo el cliente que la abrió puede cancelar la solicitud." },
          409,
        );
      }
    }

    // P1-04: Bloquear cancelación/reembolso automático cuando el trabajo ya está en curso (solo procede por disputa)
    if (["en_curso", "pausado_orden_cambio"].includes(job.estado) && !isAdmin) {
      return jsonResponse(
        req,
        {
          error: "El trabajo ya está en curso. No procede reembolso automático; abre una disputa para revisión.",
          code: "in_progress_requires_dispute",
        },
        409,
      );
    }

    if (job.estado === "esperando_aprobacion_cliente" && !isClient && !isAdmin) {
      return jsonResponse(
        req,
        { error: "Si no estás conforme, abre una disputa. El pago sigue retenido." },
        409,
      );
    }
    if (["completado", "cancelado", "expirado", "no_asistio"].includes(job.estado)) {
      return jsonResponse(req, { error: "El trabajo ya está cerrado" }, 409);
    }

    // N-02: horas y montos se obtienen exclusivamente de trabajos y pagos.
    const actor = isAdmin ? "admin" : isClient ? "cliente" : "profesional";
    const { data: payments, error: payErr } = await admin
      .from("pagos")
      .select("id, estado, tipo_pago, monto, comision_cliente_clp, monto_traslado_clp, reembolso_solicitado_en, monto_reembolsado_clp, monto_retenido_cancelacion_clp, compensacion_cancelacion_clp")
      .eq("id_trabajo", jobId)
      .in("tipo_pago", REFUNDABLE_TYPES)
      .in("estado", ["autorizado", "retenido", "reembolsado"])
      .order("creado_en", { ascending: true });
    if (payErr) {
      return jsonResponse(req, { error: "No se pudieron leer los cobros" }, 500);
    }
    const rows = payments ?? [];
    if (rows.length === 0) return jsonResponse(req, { skipped: true });

    const pending = rows.filter((row) => row.estado === "autorizado" || row.estado === "retenido");
    if (pending.length === 0) return jsonResponse(req, { status: "already" });

    const policyPayments: CancellationPayment[] = pending.map((row) => ({
      id: String(row.id),
      tipo_pago: String(row.tipo_pago),
      monto: Number(row.monto),
      comision_cliente_clp: row.comision_cliente_clp == null ? 0 : Number(row.comision_cliente_clp),
      monto_traslado_clp: row.monto_traslado_clp == null ? 0 : Number(row.monto_traslado_clp),
    }));
    const values = policyPayments.flatMap((p) => [
      p.monto, Number(p.comision_cliente_clp), Number(p.monto_traslado_clp),
    ]);
    const sum = (field: "monto" | "comision_cliente_clp" | "monto_traslado_clp") =>
      policyPayments.reduce((acc, p) => acc + Number(p[field] ?? 0), 0);
    const total = sum("monto");
    const clientFee = sum("comision_cliente_clp");
    const travel = sum("monto_traslado_clp");
    if (
      values.some((v) => !Number.isSafeInteger(v) || v < 0) ||
      [total, clientFee, travel].some((v) => !Number.isSafeInteger(v) || v > 2147483647)
    ) {
      return jsonResponse(req, { error: "Los montos registrados del pago no son válidos." }, 409);
    }

    const hoursNotice = cancellationHours(job.fecha_programada);
    let plan: CancellationRefundItem[];
    let policyData: Record<string, unknown> | null = null;

    const saved = pending.filter((row) => row.monto_retenido_cancelacion_clp != null);
    if (saved.length > 0) {
      if (saved.length !== pending.length || pending.some((row) => row.monto_reembolsado_clp == null)) {
        return jsonResponse(
          req,
          { error: "El plan de reembolso requiere revisión.", code: "refund_requires_review" },
          409,
        );
      }
      // Conservar el cálculo original si una cancelación quedó parcialmente registrada.
      plan = pending.map((row) => ({
        id: String(row.id),
        monto: Number(row.monto),
        reembolso: Number(row.monto_reembolsado_clp),
        retenido: Number(row.monto_retenido_cancelacion_clp),
        compensacion: Number(row.compensacion_cancelacion_clp ?? 0),
      }));
    } else {
      if (actor === "cliente" && hoursNotice === null && job.estado !== "en_camino") {
        return jsonResponse(
          req,
          {
            error: "No se pudo determinar la fecha programada del trabajo. Solicita una revisión.",
            code: "cancellation_schedule_unavailable",
          },
          409,
        );
      }
      const { data, error: policyErr } = await admin.rpc("calcular_politica_cancelacion", {
        p_estado_trabajo: job.estado,
        p_actor: actor,
        p_horas_anticipacion: hoursNotice,
        p_monto_total_clp: total,
        p_tarifa_cliente_clp: clientFee,
        p_traslado_clp: travel,
      });
      if (policyErr || !data || typeof data !== "object" || Array.isArray(data)) {
        return jsonResponse(req, { error: "No se pudo calcular la política de cancelación" }, 500);
      }
      policyData = data as Record<string, unknown>;
      if (policyData.permitido_auto === false && !isAdmin) {
        return jsonResponse(
          req,
          {
            error: String(policyData.motivo || "La cancelación automática no está permitida en este estado."),
            code: "cancellation_requires_dispute",
            policy: policyData,
          },
          409,
        );
      }
      if (policyData.permitido_auto !== true) {
        return jsonResponse(
          req,
          { error: "La cancelación automática no está permitida en este estado." },
          409,
        );
      }

      const netRefund = policyData.reembolso_cliente_clp;
      const compensation = policyData.compensacion_profesional_clp;
      const retention = policyData.retencion_plataforma_clp;
      if (typeof netRefund !== "number" || !Number.isSafeInteger(netRefund)) {
        return jsonResponse(req, { error: "La política de cancelación devolvió un monto inválido" }, 500);
      }
      if (netRefund <= 0) {
        return jsonResponse(
          req,
          {
            error: "No corresponde un reembolso automático según la política de cancelación.",
            code: "no_refundable_amount",
            policy: policyData,
          },
          409,
        );
      }
      if (
        typeof compensation !== "number" || typeof retention !== "number" ||
        !Number.isSafeInteger(compensation) || !Number.isSafeInteger(retention) ||
        compensation < 0 || retention < 0 ||
        netRefund + compensation + retention !== total
      ) {
        return jsonResponse(req, { error: "La política de cancelación devolvió montos inconsistentes" }, 500);
      }
      const calculated = planCancellationRefunds(policyPayments, netRefund, compensation);
      if (!calculated) {
        return jsonResponse(
          req,
          {
            error: "No es posible distribuir el reembolso entre los cobros. Solicita una revisión.",
            code: "refund_requires_review",
          },
          409,
        );
      }
      plan = calculated;
    }

    if (plan.some((item) =>
      !Number.isSafeInteger(item.reembolso) || item.reembolso <= 0 ||
      item.reembolso > item.monto ||
      item.reembolso + item.retenido !== item.monto
    )) {
      return jsonResponse(
        req,
        {
          error: "No corresponde un reembolso automático según la política de cancelación.",
          code: "no_refundable_amount",
        },
        409,
      );
    }

    const { data: fixed, error: fixedErr } = await admin.rpc("fijar_plan_reembolso_cancelacion", {
      p_id_trabajo: jobId,
      p_plan: plan,
    });
    if (fixedErr || !Array.isArray(fixed)) {
      return jsonResponse(req, { error: "No se pudo registrar el plan de reembolso" }, 409);
    }
    const fixedPlan = fixed as { id: string; reembolso: number; retenido: number; compensacion: number }[];
    if (
      fixedPlan.length === 0 ||
      fixedPlan.some((item) => {
        const payment = pending.find((row) => String(row.id) === String(item.id));
        return !payment || !Number.isSafeInteger(item.reembolso) ||
          item.reembolso <= 0 || item.reembolso > Number(payment.monto);
      })
    ) {
      return jsonResponse(req, { error: "Los cobros cambiaron. Reintenta la cancelación." }, 409);
    }

    if (
      fixedPlan.length !== plan.length ||
      fixedPlan.some((item) => !plan.some((p) => p.id === String(item.id) && p.reembolso === item.reembolso))
    ) {
      return jsonResponse(req, { error: "El plan de reembolso cambió. Reintenta la cancelación." }, 409);
    }

    let refunded = 0;
    let refundedAmount = 0;
    for (const item of fixedPlan) {
      const payment = pending.find((row) => String(row.id) === String(item.id))!;
      const result = await refundHeldPaymentOnce(admin, String(payment.id), item.reembolso);
      if (result.status === "refunded") {
        refunded += 1;
        refundedAmount += item.reembolso;
        scheduleRefundEmail(admin, String(payment.id));
      }
    }
    return jsonResponse(req, {
      status: refunded > 0 ? "refunded" : "already",
      reembolso_cliente_clp: refundedAmount,
      monto_retenido_clp: fixedPlan.reduce((acc, item) => acc + Number(item.retenido), 0),
      compensacion_profesional_clp: fixedPlan.reduce((acc, item) => acc + Number(item.compensacion), 0),
      ...(policyData ? { policy: policyData } : {}),
    });
  } catch (e) {
    return jsonResponse(req, { error: publicErrorMessage(e) }, 500);
  }
});
