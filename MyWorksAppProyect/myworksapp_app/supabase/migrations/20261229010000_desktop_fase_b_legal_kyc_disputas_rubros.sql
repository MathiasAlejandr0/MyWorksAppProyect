-- Desktop Fase B: Legal, KYC/SEC, Disputas 120 h, Evidencia O-1, Purga 30 d y 12 Rubros.
--
-- O-1: evidencia_disputa expone hash_verificado_servidor, hash_sha256_servidor,
--      gps_mocked, gps_indiciario y gps_precision_m.
-- K-1 / K-2 / K-5: consola_actualizar_kyc_profesional (RUT módulo 11 + licencia SEC)
--      y consola_registrar_acceso_verificacion (auditoria_acceso_verificacion).
-- K-3: consola_actualizar_regla_legal_rubro.
-- K-4: consola_purga_kyc_resumen (monitoreo Ley 21.719 sin exponer service_role).
-- C-1: consola_gestionar_rubro (12 rubros oficiales en categorias_servicio).
-- D-4: consola_sla_disputas_politica (plazo legal 120 h y recordatorios 24/72/96 h).
--
-- Migración incremental e idempotente. No modifica datos históricos.

BEGIN;

-- 1) O-1: Ampliar evidencia_disputa con procedencia de servidor y banderas GPS.
DROP FUNCTION IF EXISTS public.evidencia_disputa(text);

CREATE FUNCTION public.evidencia_disputa(p_id_disputa text)
RETURNS TABLE (
  id text,
  imagen_base64 text,
  origen_captura text,
  tipo_evidencia text,
  confianza text,
  distancia_metros numeric,
  duplicado boolean,
  hash_perceptual text,
  luz_amarilla boolean,
  hash_verificado_servidor boolean,
  hash_sha256_servidor text,
  gps_mocked boolean,
  gps_indiciario boolean,
  gps_precision_m double precision
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() AND public.rol_consola() IS DISTINCT FROM 'soporte' THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  RETURN QUERY
  SELECT
    f.id::text,
    encode(f.imagen_webp, 'base64'),
    f.origen_captura,
    f.tipo_evidencia,
    f.confianza,
    f.distancia_metros::numeric,
    COALESCE(f.duplicado, false),
    f.hash_perceptual,
    (
      f.confianza IS DISTINCT FROM 'confiable'
      OR COALESCE(f.duplicado, false)
      OR NOT COALESCE(f.hash_verificado_servidor, false)
      OR COALESCE(f.gps_mocked, false)
    ),
    COALESCE(f.hash_verificado_servidor, false),
    f.hash_sha256_servidor,
    COALESCE(f.gps_mocked, false),
    COALESCE(f.gps_indiciario, true),
    f.gps_precision_m
  FROM public.fotos_trabajo f
  JOIN public.disputas d ON d.id_trabajo::text = f.id_trabajo::text
  WHERE d.id::text = btrim(p_id_disputa)
    AND f.imagen_webp IS NOT NULL
    AND octet_length(f.imagen_webp) >= 12
  ORDER BY f.creado_en
  LIMIT 8;
END;
$$;

REVOKE ALL ON FUNCTION public.evidencia_disputa(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.evidencia_disputa(text) TO authenticated, service_role;

-- 2) K-1 / K-2: Gestión de RUT profesional (módulo 11) y licencia SEC en trabajadores.
CREATE OR REPLACE FUNCTION public.consola_actualizar_kyc_profesional(
  p_id_usuario uuid,
  p_rut_profesional text DEFAULT NULL,
  p_rut_verificado boolean DEFAULT NULL,
  p_licencia_sec_numero text DEFAULT NULL,
  p_licencia_sec_verificada boolean DEFAULT NULL,
  p_motivo text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_antes public.trabajadores%ROWTYPE;
  v_despues public.trabajadores%ROWTYPE;
  v_rut text;
  v_rut_ver boolean;
  v_sec_num text;
  v_sec_ver boolean;
  v_accion_kyc text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  IF p_id_usuario IS NULL THEN
    RAISE EXCEPTION 'id_usuario requerido';
  END IF;
  IF p_motivo IS NULL OR char_length(btrim(p_motivo)) < 10 THEN
    RAISE EXCEPTION 'motivo demasiado corto';
  END IF;

  SELECT * INTO v_antes
  FROM public.trabajadores
  WHERE id_usuario = p_id_usuario
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Profesional no encontrado';
  END IF;

  v_rut := CASE
    WHEN p_rut_profesional IS NULL THEN v_antes.rut_profesional
    ELSE NULLIF(btrim(p_rut_profesional), '')
  END;
  IF v_rut IS NOT NULL AND NOT public.rut_chileno_valido(v_rut) THEN
    RAISE EXCEPTION 'RUT profesional inválido (falla módulo 11)';
  END IF;

  v_rut_ver := COALESCE(p_rut_verificado, v_antes.rut_verificado, false);
  IF v_rut_ver AND v_rut IS NULL THEN
    RAISE EXCEPTION 'No se puede verificar un RUT profesional vacío';
  END IF;

  v_sec_num := CASE
    WHEN p_licencia_sec_numero IS NULL THEN v_antes.licencia_sec_numero
    ELSE NULLIF(btrim(p_licencia_sec_numero), '')
  END;
  v_sec_ver := COALESCE(p_licencia_sec_verificada, v_antes.licencia_sec_verificada, false);
  IF v_sec_ver AND v_sec_num IS NULL THEN
    RAISE EXCEPTION 'No se puede aprobar una licencia SEC sin número';
  END IF;

  UPDATE public.trabajadores SET
    rut_profesional = v_rut,
    rut_verificado = v_rut_ver,
    licencia_sec_numero = v_sec_num,
    licencia_sec_verificada = v_sec_ver
  WHERE id_usuario = p_id_usuario
  RETURNING * INTO v_despues;

  v_accion_kyc := CASE
    WHEN p_rut_verificado IS TRUE OR p_licencia_sec_verificada IS TRUE THEN 'aprobar'
    WHEN p_rut_verificado IS FALSE OR p_licencia_sec_verificada IS FALSE THEN 'rechazar'
    ELSE 'ver_documento'
  END;

  INSERT INTO public.auditoria_acceso_verificacion (id_trabajador, id_operador, accion, detalle)
  VALUES (
    p_id_usuario,
    auth.uid(),
    v_accion_kyc,
    left(btrim(p_motivo), 500)
  );

  PERFORM set_config('mwa.auditoria', '1', true);
  INSERT INTO public.auditoria_consola (id_actor, rol_actor, accion, entidad, id_entidad, antes, despues, motivo)
  VALUES (
    auth.uid(),
    'administrador',
    'editar_ajuste',
    'trabajadores_kyc',
    p_id_usuario::text,
    jsonb_build_object(
      'rut_verificado', v_antes.rut_verificado,
      'licencia_sec_numero', v_antes.licencia_sec_numero,
      'licencia_sec_verificada', v_antes.licencia_sec_verificada
    ),
    jsonb_build_object(
      'rut_verificado', v_despues.rut_verificado,
      'licencia_sec_numero', v_despues.licencia_sec_numero,
      'licencia_sec_verificada', v_despues.licencia_sec_verificada
    ),
    left(btrim(p_motivo), 2000)
  );

  RETURN jsonb_build_object(
    'id_usuario', v_despues.id_usuario,
    'rut_profesional', v_despues.rut_profesional,
    'rut_verificado', v_despues.rut_verificado,
    'licencia_sec_numero', v_despues.licencia_sec_numero,
    'licencia_sec_verificada', v_despues.licencia_sec_verificada
  );
END;
$$;

REVOKE ALL ON FUNCTION public.consola_actualizar_kyc_profesional(uuid, text, boolean, text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_actualizar_kyc_profesional(uuid, text, boolean, text, boolean, text) TO authenticated, service_role;

-- 3) K-5: Registrar acceso a documentos de verificación en auditoria_acceso_verificacion.
CREATE OR REPLACE FUNCTION public.consola_registrar_acceso_verificacion(
  p_id_trabajador uuid,
  p_accion text DEFAULT 'ver_documento',
  p_detalle text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  IF p_id_trabajador IS NULL THEN
    RAISE EXCEPTION 'id_trabajador requerido';
  END IF;
  IF p_accion IS NULL OR p_accion NOT IN ('ver_documento', 'aprobar', 'rechazar', 'purgar_documento') THEN
    RAISE EXCEPTION 'accion inválida';
  END IF;

  INSERT INTO public.auditoria_acceso_verificacion (id_trabajador, id_operador, accion, detalle)
  VALUES (
    p_id_trabajador,
    auth.uid(),
    p_accion,
    NULLIF(left(btrim(COALESCE(p_detalle, '')), 500), '')
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.consola_registrar_acceso_verificacion(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_registrar_acceso_verificacion(uuid, text, text) TO authenticated, service_role;

-- 4) K-3: Gestión de reglas_legales_rubro con auditoría.
CREATE OR REPLACE FUNCTION public.consola_actualizar_regla_legal_rubro(
  p_id_categoria text,
  p_permitido boolean,
  p_requiere_certificacion_sec boolean,
  p_requiere_salvoconducto_ley_20227 boolean,
  p_requiere_protocolo_propiedad boolean,
  p_limite_obra_menor_no_estructural boolean,
  p_normativa_ref text,
  p_nota_legal text,
  p_motivo text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_antes public.reglas_legales_rubro%ROWTYPE;
  v_despues public.reglas_legales_rubro%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  IF p_motivo IS NULL OR char_length(btrim(p_motivo)) < 10 THEN
    RAISE EXCEPTION 'motivo demasiado corto';
  END IF;
  IF p_normativa_ref IS NULL OR char_length(btrim(p_normativa_ref)) < 3
     OR p_nota_legal IS NULL OR char_length(btrim(p_nota_legal)) < 5 THEN
    RAISE EXCEPTION 'normativa_ref y nota_legal son obligatorios';
  END IF;

  SELECT * INTO v_antes
  FROM public.reglas_legales_rubro
  WHERE id_categoria = p_id_categoria
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Regla legal no encontrada para el rubro %', p_id_categoria;
  END IF;

  UPDATE public.reglas_legales_rubro SET
    permitido = COALESCE(p_permitido, permitido),
    requiere_certificacion_sec = COALESCE(p_requiere_certificacion_sec, requiere_certificacion_sec),
    requiere_salvoconducto_ley_20227 = COALESCE(p_requiere_salvoconducto_ley_20227, requiere_salvoconducto_ley_20227),
    requiere_protocolo_propiedad = COALESCE(p_requiere_protocolo_propiedad, requiere_protocolo_propiedad),
    limite_obra_menor_no_estructural = COALESCE(p_limite_obra_menor_no_estructural, limite_obra_menor_no_estructural),
    normativa_ref = btrim(p_normativa_ref),
    nota_legal = btrim(p_nota_legal),
    actualizado_en = now()
  WHERE id_categoria = p_id_categoria
  RETURNING * INTO v_despues;

  PERFORM set_config('mwa.auditoria', '1', true);
  INSERT INTO public.auditoria_consola (id_actor, rol_actor, accion, entidad, id_entidad, antes, despues, motivo)
  VALUES (
    auth.uid(),
    'administrador',
    'editar_ajuste',
    'reglas_legales_rubro',
    p_id_categoria,
    to_jsonb(v_antes),
    to_jsonb(v_despues),
    left(btrim(p_motivo), 2000)
  );

  RETURN to_jsonb(v_despues);
END;
$$;

REVOKE ALL ON FUNCTION public.consola_actualizar_regla_legal_rubro(text, boolean, boolean, boolean, boolean, boolean, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_actualizar_regla_legal_rubro(text, boolean, boolean, boolean, boolean, boolean, text, text, text) TO authenticated, service_role;

-- 5) C-1: Gestión de los 12 rubros oficiales en categorias_servicio con auditoría.
CREATE OR REPLACE FUNCTION public.consola_gestionar_rubro(
  p_id text,
  p_nombre text,
  p_profesion text,
  p_orden integer,
  p_activa boolean,
  p_motivo text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_antes public.categorias_servicio%ROWTYPE;
  v_despues public.categorias_servicio%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  IF p_motivo IS NULL OR char_length(btrim(p_motivo)) < 10 THEN
    RAISE EXCEPTION 'motivo demasiado corto';
  END IF;
  IF p_nombre IS NULL OR char_length(btrim(p_nombre)) < 2 THEN
    RAISE EXCEPTION 'nombre de rubro inválido';
  END IF;
  IF COALESCE(p_orden, -1) < 0 THEN
    RAISE EXCEPTION 'orden inválido';
  END IF;

  SELECT * INTO v_antes
  FROM public.categorias_servicio
  WHERE id = p_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rubro no encontrado: %', p_id;
  END IF;

  UPDATE public.categorias_servicio SET
    nombre = btrim(p_nombre),
    profesion = NULLIF(btrim(COALESCE(p_profesion, '')), ''),
    orden = p_orden,
    activa = COALESCE(p_activa, activa)
  WHERE id = p_id
  RETURNING * INTO v_despues;

  PERFORM set_config('mwa.auditoria', '1', true);
  INSERT INTO public.auditoria_consola (id_actor, rol_actor, accion, entidad, id_entidad, antes, despues, motivo)
  VALUES (
    auth.uid(),
    'administrador',
    'editar_ajuste',
    'categorias_servicio',
    p_id,
    to_jsonb(v_antes),
    to_jsonb(v_despues),
    left(btrim(p_motivo), 2000)
  );

  RETURN to_jsonb(v_despues);
END;
$$;

REVOKE ALL ON FUNCTION public.consola_gestionar_rubro(text, text, text, integer, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_gestionar_rubro(text, text, text, integer, boolean, text) TO authenticated, service_role;

-- 6) D-4: SLA legal de disputas desde politica_comercial (120 h + recordatorios 24/72/96 h).
CREATE OR REPLACE FUNCTION public.consola_sla_disputas_politica()
RETURNS TABLE (
  conformidad_auto_horas integer,
  recordatorios_horas integer[],
  garantia_legal_dias_habiles integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF public.rol_consola() IS NULL THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  RETURN QUERY
  SELECT
    COALESCE(pc.escrow_conformidad_auto_horas, 120),
    COALESCE(pc.escrow_recordatorios_horas, ARRAY[24, 72, 96]),
    COALESCE(pc.garantia_legal_dias_habiles, 30)
  FROM public.politica_comercial pc
  WHERE pc.id = 1;
END;
$$;

REVOKE ALL ON FUNCTION public.consola_sla_disputas_politica() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_sla_disputas_politica() TO authenticated, service_role;

-- 7) K-4: Monitoreo de purga KYC a 30 días (Ley 21.719) para administración con AAL2.
CREATE OR REPLACE FUNCTION public.consola_purga_kyc_resumen(p_dias_gracia integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_dias integer := GREATEST(COALESCE(p_dias_gracia, 30), 30);
  v_pendientes jsonb;
  v_purgados_count integer;
  v_ultimos_purgados jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id_usuario', p.id_usuario,
    'estado_verificacion', p.estado_verificacion,
    'verificacion_resuelta_en', p.verificacion_resuelta_en
  ) ORDER BY p.verificacion_resuelta_en ASC), '[]'::jsonb)
  INTO v_pendientes
  FROM public.listar_documentos_verificacion_a_purgar(v_dias) p;

  SELECT count(*)::integer INTO v_purgados_count
  FROM public.trabajadores
  WHERE documento_purgado_en IS NOT NULL;

  SELECT COALESCE(jsonb_agg(x), '[]'::jsonb)
  INTO v_ultimos_purgados
  FROM (
    SELECT jsonb_build_object(
      'id_usuario', t.id_usuario,
      'estado_verificacion', t.estado_verificacion,
      'verificacion_resuelta_en', t.verificacion_resuelta_en,
      'documento_purgado_en', t.documento_purgado_en
    ) AS x
    FROM public.trabajadores t
    WHERE t.documento_purgado_en IS NOT NULL
    ORDER BY t.documento_purgado_en DESC
    LIMIT 20
  ) sub;

  RETURN jsonb_build_object(
    'dias_gracia', v_dias,
    'pendientes_count', jsonb_array_length(v_pendientes),
    'purgados_count', v_purgados_count,
    'pendientes', v_pendientes,
    'ultimos_purgados', v_ultimos_purgados
  );
END;
$$;

REVOKE ALL ON FUNCTION public.consola_purga_kyc_resumen(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_purga_kyc_resumen(integer) TO authenticated, service_role;

COMMIT;
