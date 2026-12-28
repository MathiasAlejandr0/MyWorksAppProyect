import { corsHeadersFor, jsonResponse } from "../_shared/cors.ts";
import { reconcileAuthorized } from "../_shared/reconcile_auth.ts";
import { serviceClient } from "../_shared/supabase.ts";

/**
 * P1-07 (Ley 21.719): Purga automática de imágenes de cédula y selfie en el bucket
 * 'verificacion-profesional' una vez transcurridos 30 días desde la aprobación o rechazo,
 * conservando únicamente estado, fecha, hash SHA-256 y metadatos en BD.
 */
async function authorized(req: Request): Promise<boolean> {
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  return await reconcileAuthorized({
    header: req.headers.get("x-purge-secret") || "",
    bearer: (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, ""),
    envSecret: Deno.env.get("PURGE_CRON_SECRET") || "",
    serviceKey,
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeadersFor(req) });
  }
  if (req.method !== "POST") {
    return jsonResponse(req, { error: "Method not allowed" }, 405);
  }
  if (!(await authorized(req))) {
    return jsonResponse(req, { error: "No autorizado" }, 401);
  }

  try {
    const rawBody = await req.json().catch(() => ({}));
    const body = rawBody && typeof rawBody === "object" && !Array.isArray(rawBody)
      ? rawBody as { diasGracia?: number }
      : {};
    const solicitado = body.diasGracia;
    const diasGracia = typeof solicitado === "number" && Number.isFinite(solicitado)
      ? Math.min(2147483647, Math.max(30, Math.floor(solicitado)))
      : 30;
    const admin = serviceClient();

    const { data: candidates, error } = await admin.rpc("listar_documentos_verificacion_a_purgar", {
      p_dias_gracia: diasGracia,
    });
    if (error) {
      return jsonResponse(req, { error: "No se pudo listar purgas pendientes" }, 500);
    }

    const rows = Array.isArray(candidates) ? candidates : [];
    let purgados = 0;
    let fallidos = 0;
    let erroresAuditoria = 0;
    const bucket = admin.storage.from("verificacion-profesional");

    async function listar(prefix: string): Promise<string[]> {
      const result: string[] = [];
      const limit = 100;
      for (let offset = 0; ; offset += limit) {
        const { data, error: listError } = await bucket.list(prefix, {
          limit,
          offset,
          sortBy: { column: "name", order: "asc" },
        });
        if (listError || !Array.isArray(data)) {
          throw new Error("No se pudo listar Storage");
        }
        for (const file of data as { name: string; id: string | null }[]) {
          if (!file.name) throw new Error("Archivo inválido en Storage");
          const path = prefix + "/" + file.name;
          if (file.id === null) result.push(...await listar(path));
          else result.push(path);
        }
        if (data.length < limit) break;
      }
      return result;
    }

    for (const row of rows) {
      const userId = String(row.id_usuario || "");
      if (!userId) {
        fallidos += 1;
        continue;
      }
      try {
        const paths = await listar(userId);
        for (let i = 0; i < paths.length; i += 100) {
          const { data: removed, error: removeError } = await bucket.remove(paths.slice(i, i + 100));
          if (removeError || !Array.isArray(removed)) {
            throw new Error("No se pudo borrar Storage");
          }
        }
        const remaining = await listar(userId);
        if (remaining.length > 0) throw new Error("Quedan archivos en Storage");

        const { data: updated, error: updateError } = await admin
          .from("trabajadores")
          .update({ documento_purgado_en: new Date().toISOString() })
          .eq("id_usuario", userId)
          .is("documento_purgado_en", null)
          .eq("estado_verificacion", row.estado_verificacion)
          .eq("verificacion_resuelta_en", row.verificacion_resuelta_en)
          .select("id_usuario");
        if (updateError || !updated || updated.length !== 1) {
          throw new Error("No se pudo registrar la purga");
        }
        purgados += 1;

        const { error: auditError } = await admin.from("auditoria_acceso_verificacion").insert({
          id_trabajador: userId,
          id_operador: userId,
          accion: "purgar_documento",
          detalle: "Purga automática Ley 21.719 (" + paths.length + " archivos eliminados, gracia " + diasGracia + "d)",
        });
        if (auditError) erroresAuditoria += 1;
      } catch {
        fallidos += 1;
      }
    }

    return jsonResponse(req, {
      ok: fallidos === 0 && erroresAuditoria === 0,
      purgados,
      fallidos,
      dias_gracia: diasGracia,
      errores_auditoria: erroresAuditoria,
    });
  } catch {
    return jsonResponse(req, { error: "No se pudo completar la purga" }, 500);
  }
});
