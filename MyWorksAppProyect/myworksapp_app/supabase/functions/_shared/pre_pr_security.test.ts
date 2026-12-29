
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { describe, it } from "node:test";
import vm from "node:vm";
import { cancellationHours, planCancellationRefunds } from "./cancellation_refund.ts";

type Row = Record<string, any>;


const sharedRequire = createRequire(new URL("../../../../shared/package.json", import.meta.url));
const esbuild = sharedRequire("esbuild");

function load(relative: string, mocks: Record<string, any>, globals: Record<string, any> = {}) {
  const path = new URL("../" + relative, import.meta.url);
  const body = esbuild.transformSync(readFileSync(path, "utf8"), {
    loader: "ts", format: "cjs", target: "es2022",
  }).code;
  let handler: ((req: Request) => Promise<Response>) | undefined;
  const module = { exports: {} as Row };
  const context: Row = {
    module, exports: module.exports, Request, Response, Date, console,
    Deno: {
      serve: (fn: typeof handler) => { handler = fn; },
      env: { get: () => "integration" },
    },
    require: (name: string) => {
      if (!(name in mocks)) throw new Error("Mock missing: " + name);
      return mocks[name];
    },
    ...globals,
  };
  context.globalThis = context;
  vm.runInNewContext(body, context);
  return { exports: module.exports, handler: handler! };
}

function fixture() {
  const db: Record<string, Row[]> = {
    trabajos: [{
      id: "job-1", estado: "aceptado", id_usuario: "client", id_trabajador: "worker",
      fecha_programada: new Date(Date.now() + 10 * 3600_000).toISOString(),
    }],
    pagos: [{
      id: "pay-1", id_trabajo: "job-1", tipo_pago: "principal", estado: "retenido",
      monto: 40000, comision_cliente_clp: 1200, monto_traslado_clp: 3000,
      metodo_pago: "webpay", token_tbk: "test-token", reembolso_solicitado_en: null,
      reembolsado_en: null, monto_reembolsado_clp: null, monto_retenido_cancelacion_clp: null,
      compensacion_cancelacion_clp: null,
    }],
    disputas: [],
    trabajadores: [],
    auditoria_acceso_verificacion: [],
  };
  const state = {
    user: "client", admin: false, policyError: false,
    calls: [] as Row[], rpc: [] as Row[], failDb: false,
    files: new Set<string>(), listError: false, removeError: false, silentRemove: false,
    purgeDays: 0,
  };

  const admin = {
    from(table: string) {
      let action = "select";
      let patch: Row = {};
      const filters: ((r: Row) => boolean)[] = [];
      const run = () => {
        const rows = db[table] ?? (db[table] = []);
        let selected = rows.filter((r) => filters.every((f) => f(r)));
        if (action === "update") {
          if (state.failDb && table === "pagos" && patch.estado === "reembolsado") {
            state.failDb = false;
            return { data: null, error: { message: "db failure" } };
          }
          selected.forEach((r) => Object.assign(r, patch));
        } else if (action === "insert") {
          rows.push({ ...patch });
          selected = [patch];
        }
        return { data: selected.map((r) => ({ ...r })), error: null, count: selected.length };
      };
      const q: Row = {
        select() { return q; },
        update(p: Row) { action = "update"; patch = p; return q; },
        insert(p: Row) { action = "insert"; patch = p; return q; },
        eq(k: string, v: any) { filters.push((r) => r[k] === v); return q; },
        is(k: string, v: any) { filters.push((r) => (r[k] ?? null) === v); return q; },
        in(k: string, vs: any[]) { filters.push((r) => vs.includes(r[k])); return q; },
        order() { return q; },
        async maybeSingle() { const r = run(); return { ...r, data: r.data?.[0] ?? null }; },
        async single() { const r = run(); return { ...r, data: r.data?.[0] ?? null }; },
        then(resolve: any, reject: any) { return Promise.resolve(run()).then(resolve, reject); },
      };
      return q;
    },
    async rpc(name: string, args: Row) {
      state.rpc.push({ name, args });
      if (name === "calcular_politica_cancelacion") {
        if (state.policyError) return { data: null, error: { message: "rpc failed" } };
        const total = args.p_monto_total_clp;
        let comp = 0, retention = 0;
        if (args.p_actor === "cliente") {
          if (args.p_estado_trabajo === "en_camino" || (args.p_horas_anticipacion !== null && args.p_horas_anticipacion < 2)) {
            comp = Math.min(total, Math.max(args.p_traslado_clp + 5000, Math.min(15000, Math.round(total * .25))));
          } else if (args.p_horas_anticipacion !== null && args.p_horas_anticipacion <= 24 && args.p_estado_trabajo === "aceptado") {
            retention = Math.min(total, Math.max(args.p_tarifa_cliente_clp, 2000));
          }
        }
        return { data: {
          permitido_auto: true, requiere_disputa: false, reembolso_cliente_clp: total - comp - retention,
          compensacion_profesional_clp: comp, retencion_plataforma_clp: retention, motivo: "test",
        }, error: null };
      }
      if (name === "fijar_plan_reembolso_cancelacion") {
        for (const item of args.p_plan) {
          Object.assign(db.pagos.find((p) => p.id === item.id)!, {
            monto_reembolsado_clp: item.reembolso,
            monto_retenido_cancelacion_clp: item.retenido,
            compensacion_cancelacion_clp: item.compensacion,
          });
        }
        return { data: args.p_plan, error: null };
      }
      if (name === "listar_documentos_verificacion_a_purgar") {
        state.purgeDays = args.p_dias_gracia;
        return { data: db.trabajadores.filter((t) => !t.documento_purgado_en).map((t) => ({ ...t })), error: null };
      }
      throw new Error("unknown rpc " + name);
    },
    storage: {
      from() {
        return {
          async list(prefix: string, opts: Row = {}) {
            if (state.listError) return { data: null, error: { message: "list failed" } };
            const list = [...state.files].filter((f) => f.startsWith(prefix + "/"))
              .map((f, i) => ({ name: f.slice(prefix.length + 1), id: String(i) }));
            const offset = opts.offset ?? 0;
            return { data: list.slice(offset, offset + (opts.limit ?? 100)), error: null };
          },
          async remove(paths: string[]) {
            if (state.removeError) return { data: null, error: { message: "remove failed" } };
            if (!state.silentRemove) paths.forEach((p) => state.files.delete(p));
            return { data: paths.map((name) => ({ name })), error: null };
          },
        };
      },
    },
  };
  return { db, state, admin };
}

function cancellation() {
  const f = fixture();
  const tbk = {
    tbkRefund: async (_token: string, amount: number) => { f.state.calls.push({ amount, type: "webpay" }); },
    tbkOneclickRefund: async (input: Row) => { f.state.calls.push({ amount: input.amount, type: "oneclick" }); },
  };
  const refunds = load("_shared/refund_once.ts", { "./tbk.ts": tbk }).exports;
  const h = load("webpay-refund-cancellation/index.ts", {
    "../_shared/cors.ts": {
      corsHeadersFor: () => ({}),
      jsonResponse: (_req: Request, body: unknown, status = 200) => new Response(JSON.stringify(body), { status }),
    },
    "../_shared/kill_switch.ts": { isKillSwitchOn: () => false, killSwitchResponse: () => ({}) },
    "../_shared/safe_error.ts": { publicErrorMessage: (e: Error) => e.message },
    "../_shared/payment_mail.ts": { scheduleRefundEmail: () => {} },
    "../_shared/refund_once.ts": refunds,
    "../_shared/cancellation_refund.ts": { cancellationHours, planCancellationRefunds },
    "../_shared/require_admin.ts": { requireAdmin: async () => ({ ok: f.state.admin }) },
    "../_shared/supabase.ts": {
      serviceClient: () => f.admin,
      userClient: () => ({ auth: { getUser: async () => ({ data: { user: { id: f.state.user } } }) } }),
    },
    "../_shared/defensa.ts": { pagosPausados: async () => false, ipBloqueada: async () => false },
    "../_shared/rate_limit.ts": { clientIp: () => "" },
  });
  const request = async (body: Row = { jobId: "job-1" }) => {
    const res = await h.handler(new Request("https://local.test", { method: "POST", body: JSON.stringify(body) }));
    return { status: res.status, body: await res.json() as Row };
  };
  const hours = (n: number) => { f.db.trabajos[0].fecha_programada = new Date(Date.now() + n * 3600_000).toISOString(); };
  return { ...f, request, hours, refunds };
}



describe("N-02 cancelación calculada en servidor", () => {
  it("rechaza horas y montos enviados por el cliente", async () => {
    const f = cancellation();
    for (const extra of [{ hoursNotice: 100 }, { totalClp: 1 }, { refundAmount: 40000 }]) {
      const r = await f.request({ jobId: "job-1", ...extra });
      assert.equal(r.status, 400);
    }
    assert.equal(f.state.calls.length, 0);
  });

  it("aplica la retención de 2 a 24 horas y registra el neto", async () => {
    const f = cancellation();
    const r = await f.request();
    assert.equal(r.status, 200);
    const args = f.state.rpc.find((x) => x.name === "calcular_politica_cancelacion")!.args;
    assert.ok(args.p_horas_anticipacion > 9.9 && args.p_horas_anticipacion <= 10);
    assert.equal(args.p_monto_total_clp, 40000);
    assert.equal(args.p_tarifa_cliente_clp, 1200);
    assert.equal(args.p_traslado_clp, 3000);
    assert.deepEqual(f.state.calls, [{ amount: 38000, type: "webpay" }]);
    assert.equal(f.db.pagos[0].estado, "reembolsado");
    assert.equal(f.db.pagos[0].monto, 40000);
    assert.equal(f.db.pagos[0].monto_reembolsado_clp, 38000);
    assert.equal(f.db.pagos[0].monto_retenido_cancelacion_clp, 2000);
    assert.equal((await f.request()).body.status, "already");
    assert.equal(f.state.calls.length, 1);
  });

  it("devuelve el total con más de 24 horas y cuando cancela el profesional", async () => {
    const early = cancellation();
    early.hours(48);
    assert.equal((await early.request()).status, 200);
    assert.equal(early.state.calls[0].amount, 40000);

    const worker = cancellation();
    worker.hours(1);
    worker.state.user = "worker";
    assert.equal((await worker.request()).status, 200);
    assert.equal(worker.state.calls[0].amount, 40000);
  });

  it("envía la devolución parcial por Oneclick cuando el profesional va en camino", async () => {
    const f = cancellation();
    f.db.trabajos[0].estado = "en_camino";
    Object.assign(f.db.pagos[0], { metodo_pago: "oneclick", buy_order: "order", orden_detalle_oneclick: "detail" });
    f.db.pagos.push({
      ...f.db.pagos[0], id: "pay-2", tipo_pago: "orden_cambio", monto: 5000,
      comision_cliente_clp: 0, monto_traslado_clp: 0,
    });
    const r = await f.request();
    assert.equal(r.status, 200);
    assert.equal(f.state.calls.reduce((a, c) => a + c.amount, 0), 45000 - 11250);
    assert.ok(f.state.calls.every((c) => c.type === "oneclick"));
    assert.equal(f.db.pagos.reduce((a, p) => a + p.compensacion_cancelacion_clp, 0), 11250);
  });

  it("bloquea sin llamar a Transbank si no hay monto devolvible", async () => {
    const f = cancellation();
    f.db.pagos[0].monto = 1500;
    const r = await f.request();
    assert.equal(r.status, 409);
    assert.equal(f.state.calls.length, 0);
    assert.equal(f.db.pagos[0].estado, "retenido");
    for (const amount of [0, -1, 1501, 1.5, NaN]) {
      await assert.rejects(f.refunds.refundHeldPaymentOnce(f.admin, "pay-1", amount));
    }
    assert.equal(f.state.calls.length, 0);
  });

  it("falla de forma segura si falta la fecha o falla la política", async () => {
    const f = cancellation();
    f.db.trabajos[0].fecha_programada = null;
    assert.equal((await f.request()).status, 409);
    f.hours(10);
    f.state.policyError = true;
    assert.equal((await f.request()).status, 500);
    assert.equal(f.state.calls.length, 0);
  });

  it("un reintento conserva el monto y no repite el reembolso", async () => {
    const f = cancellation();
    f.state.failDb = true;
    assert.equal((await f.request()).status, 500);
    f.hours(1);
    assert.equal((await f.request()).status, 200);
    assert.deepEqual(f.state.calls, [{ amount: 38000, type: "webpay" }]);
    assert.equal(f.db.pagos[0].monto_reembolsado_clp, 38000);
  });

  it("mantiene el reembolso completo de los otros flujos", async () => {
    const f = cancellation();
    await f.refunds.refundHeldPaymentOnce(f.admin, "pay-1");
    assert.deepEqual(f.state.calls, [{ amount: 40000, type: "webpay" }]);
  });

  it("interpreta fechas PostgreSQL con zona", () => {
    const now = Date.parse("2026-12-28T12:00:00Z");
    assert.equal(cancellationHours("2026-12-28 22:00:00+00", now), 10);
    assert.equal(cancellationHours("2026-12-28 19:00:00-03", now), 10);
    assert.equal(cancellationHours("2026-12-28T22:00:00.000Z", now), 10);
    assert.equal(cancellationHours("inválida", now), null);
  });
});

function purge() {
  const f = fixture();
  const user = "11111111-1111-4111-8111-111111111111";
  f.db.trabajadores.push({
    id_usuario: user, estado_verificacion: "verificado",
    verificacion_resuelta_en: "2026-01-01T00:00:00Z", documento_purgado_en: null,
  });
  f.state.files.add(user + "/documento.jpg");
  const h = load("purgar-verificacion/index.ts", {
    "../_shared/cors.ts": {
      corsHeadersFor: () => ({}),
      jsonResponse: (_req: Request, body: unknown, status = 200) => new Response(JSON.stringify(body), { status }),
    },
    "../_shared/reconcile_auth.ts": { reconcileAuthorized: async () => true },
    "../_shared/supabase.ts": { serviceClient: () => f.admin },
  });
  const request = async (body: unknown = {}) => {
    const res = await h.handler(new Request("https://local.test", { method: "POST", body: JSON.stringify(body) }));
    const text = await res.text();
    assert.equal(text.includes(user), false);
    return JSON.parse(text) as Row;
  };
  return { ...f, user, request };
}

describe("N-05 purga de verificación", () => {
  it("impone un mínimo de 30 días y devuelve solo conteos", async () => {
    const f = purge();
    for (let i = 0; i < 105; i++) f.state.files.add(f.user + "/extra-" + i);
    const r = await f.request({ diasGracia: 0 });
    assert.equal(f.state.purgeDays, 30);
    assert.equal(r.purgados, 1);
    assert.equal(r.fallidos, 0);
    assert.equal(r.dias_gracia, 30);
    assert.equal(f.state.files.size, 0);
    assert.ok(f.db.trabajadores[0].documento_purgado_en);
  });

  it("no marca como purgado si falla listar o borrar en Storage", async () => {
    for (const failure of ["listError", "removeError", "silentRemove"] as const) {
      const f = purge();
      f.state[failure] = true;
      const r = await f.request({ diasGracia: 45 });
      assert.equal(r.purgados, 0);
      assert.equal(r.fallidos, 1);
      assert.equal(r.dias_gracia, 45);
      assert.equal(f.db.trabajadores[0].documento_purgado_en, null);
      assert.equal(f.db.auditoria_acceso_verificacion.length, 0);
    }
  });
});
