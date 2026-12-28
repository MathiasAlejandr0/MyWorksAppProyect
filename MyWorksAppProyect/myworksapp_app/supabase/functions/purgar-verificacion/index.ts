import { corsHeadersFor, jsonResponse } from "../_shared/cors.ts";
import { reconcileAuthorized } from "../_shared/reconcile_auth.ts";
import { publicErrorMessage } from "../_shared/safe_error.ts";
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
    const body = await req.json().catch(() => ({})) as { diasGracia?: number };
    const diasGracia = typeof body.diasGracia === "number" && body.diasGracia >= 0 ? Math.floor(body.diasGracia) : 30;
    const admin = serviceClient();

    const { data: candidates, error } = await admin.rpc("listar_documentos_verificacion_a_purgar", {
      p_dias_gracia: diasGracia,
    });
    if (error) {
      return jsonResponse(req, { error: publicErrorMessage(error, "No se pudo listar purgas pendientes") }, 500);
    }

    const rows = Array.isArray(candidates) ? candidates : [];
    const purged: string[] = [];

    for (const row of rows) {
      const userId = String(row.id_usuario || "");
      if (!userId) continue;
      const { data: files } = await admin.storage.from("verificacion-profesional").list(userId);
      const paths = (files ?? []).map((f: { name: string }) => `${userId}/${f.name}`);
      if (paths.length > 0) {
        await admin.storage.from("verificacion-profesional").remove(paths);
      }
      await admin
        .from("trabajadores")
        .update({ documento_purgado_en: new Date().toISOString() })
        .eq("id_usuario", userId);
      await admin.from("auditoria_acceso_verificacion").insert({
        id_trabajador: userId,
        id_operador: userId,
        accion: "purgar_documento",
        detalle: `Purga automática Ley 21.719 (${paths.length} archivos eliminados, gracia ${diasGracia}d)`,
      });
      purged.push(userId);
    }

    return jsonResponse(req, { ok: true, purgedCount: purged.length, purged });
  } catch (err) {
    return jsonResponse(req, { error: publicErrorMessage(err) }, 500);
  }
});
