import { corsHeadersFor, jsonResponse } from "../_shared/cors.ts";
import { publicErrorMessage } from "../_shared/safe_error.ts";
import { serviceClient, userClient } from "../_shared/supabase.ts";

/**
 * P1-03: Recalcula en servidor el hash SHA-256 real del objeto subido al bucket 'evidencias'
 * y actualiza fotos_trabajo vía RPC confirmar_hash_evidencia_servidor.
 * Nunca confía en el hash ni en el GPS enviados por el cliente.
 */
async function sha256Hex(bytes: ArrayBuffer): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeadersFor(req) });
  }
  if (req.method !== "POST") {
    return jsonResponse(req, { error: "Method not allowed" }, 405);
  }

  try {
    const userSb = userClient(req);
    const { data: { user } } = await userSb.auth.getUser();
    if (!user) return jsonResponse(req, { error: "No autenticado" }, 401);

    const body = await req.json() as { photoId?: string };
    const photoId = String(body.photoId || "").trim();
    if (!photoId) return jsonResponse(req, { error: "photoId requerido" }, 400);

    const admin = serviceClient();
    const { data: foto, error: fotoErr } = await admin
      .from("fotos_trabajo")
      .select("id, id_trabajo, ruta_foto")
      .eq("id", photoId)
      .maybeSingle();

    if (fotoErr || !foto || !foto.ruta_foto) {
      return jsonResponse(req, { error: "Evidencia no encontrada" }, 404);
    }

    const { data: job } = await admin
      .from("trabajos")
      .select("id_usuario, id_trabajador")
      .eq("id", foto.id_trabajo)
      .maybeSingle();
    if (!job || (job.id_usuario !== user.id && job.id_trabajador !== user.id)) {
      return jsonResponse(req, { error: "No autorizado" }, 403);
    }

    const { data: blob, error: dlErr } = await admin.storage
      .from("evidencias")
      .download(String(foto.ruta_foto));
    if (dlErr || !blob) {
      return jsonResponse(req, { error: "No se pudo descargar el objeto de evidencia" }, 404);
    }

    const serverHash = await sha256Hex(await blob.arrayBuffer());
    const { data: result, error: rpcErr } = await admin.rpc("confirmar_hash_evidencia_servidor", {
      p_id_foto: photoId,
      p_hash_sha256_servidor: serverHash,
    });
    if (rpcErr) {
      return jsonResponse(req, { error: publicErrorMessage(rpcErr, "No se pudo confirmar el hash") }, 409);
    }

    return jsonResponse(req, { ok: true, result });
  } catch (err) {
    return jsonResponse(req, { error: publicErrorMessage(err) }, 500);
  }
});
