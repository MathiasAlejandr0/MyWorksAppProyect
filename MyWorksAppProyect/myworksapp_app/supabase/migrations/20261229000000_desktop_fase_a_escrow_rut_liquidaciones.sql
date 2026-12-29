-- Desktop Fase A (F-1 / F-2): endurecer la liquidación desde la consola.
--
-- F-1 (P0): liberar_escrow_manual (usado por webpay-release desde myworksapp_desktop)
--   no contrastaba el RUT del titular de la cuenta bancaria con el RUT verificado
--   del profesional. registrar_transferencia_profesional sí lo hacía, pero dejaba
--   pasar el caso rut_profesional IS NULL, la falta de cuenta bancaria y un RUT
--   profesional no verificado.
-- F-2 (P1): liberar_escrow_manual insertaba la liquidación sin el snapshot
--   bruto_clp / comision_clp / neto_clp y guardaba el bruto en monto_clp.
--
-- Migración incremental e idempotente (CREATE OR REPLACE). No toca datos.

BEGIN;

-- 1) Normalización canónica de RUT para comparar (sin puntos, guion ni espacios; K en mayúscula).
CREATE OR REPLACE FUNCTION public.normalizar_rut_comparacion(p_rut text)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SET search_path = ''
AS $$
  SELECT NULLIF(upper(regexp_replace(COALESCE(p_rut, ''), '[^0-9kK]', '', 'g')), '');
$$;

REVOKE ALL ON FUNCTION public.normalizar_rut_comparacion(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.normalizar_rut_comparacion(text) TO authenticated, service_role;

-- 2) Estado del contraste RUT titular = RUT profesional verificado (solo lectura).
--    Devuelve un código estable para que la consola muestre el motivo del bloqueo.
CREATE OR REPLACE FUNCTION public.estado_rut_liquidacion(p_id_trabajador uuid)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rut_prof text;
  v_verificado boolean;
  v_rut_titular text;
  v_tiene_cuenta boolean := false;
BEGIN
  IF p_id_trabajador IS NULL THEN
    RETURN 'sin_profesional';
  END IF;

  SELECT tr.rut_profesional, COALESCE(tr.rut_verificado, false)
    INTO v_rut_prof, v_verificado
  FROM public.trabajadores tr
  WHERE tr.id_usuario = p_id_trabajador;
  IF NOT FOUND THEN
    RETURN 'sin_profesional';
  END IF;

  IF v_rut_prof IS NULL OR public.normalizar_rut_comparacion(v_rut_prof) IS NULL THEN
    RETURN 'rut_profesional_nulo';
  END IF;
  IF NOT public.rut_chileno_valido(v_rut_prof) THEN
    RETURN 'rut_profesional_invalido';
  END IF;
  IF NOT v_verificado THEN
    RETURN 'rut_profesional_no_verificado';
  END IF;

  SELECT cb.rut_titular, true
    INTO v_rut_titular, v_tiene_cuenta
  FROM public.cuentas_bancarias cb
  WHERE cb.id_usuario = p_id_trabajador;
  IF NOT COALESCE(v_tiene_cuenta, false) THEN
    RETURN 'sin_cuenta_bancaria';
  END IF;
  IF v_rut_titular IS NULL OR public.normalizar_rut_comparacion(v_rut_titular) IS NULL THEN
    RETURN 'rut_titular_nulo';
  END IF;
  IF NOT public.rut_chileno_valido(v_rut_titular) THEN
    RETURN 'rut_titular_invalido';
  END IF;

  IF public.normalizar_rut_comparacion(v_rut_prof) IS DISTINCT FROM public.normalizar_rut_comparacion(v_rut_titular) THEN
    RETURN 'rut_no_coincide';
  END IF;

  RETURN 'coincide';
END;
$$;

REVOKE ALL ON FUNCTION public.estado_rut_liquidacion(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.estado_rut_liquidacion(uuid) TO service_role;

-- 3) Guardia fail-closed: lanza excepción salvo que el contraste sea 'coincide'.
CREATE OR REPLACE FUNCTION public.exigir_rut_titular_liquidacion(p_id_trabajador uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_estado text := public.estado_rut_liquidacion(p_id_trabajador);
BEGIN
  CASE v_estado
    WHEN 'coincide' THEN
      RETURN;
    WHEN 'sin_profesional' THEN
      RAISE EXCEPTION 'Liquidación bloqueada: el pago no tiene un profesional asignado';
    WHEN 'rut_profesional_nulo' THEN
      RAISE EXCEPTION 'Liquidación bloqueada: el profesional no tiene RUT profesional registrado';
    WHEN 'rut_profesional_invalido' THEN
      RAISE EXCEPTION 'Liquidación bloqueada: el RUT profesional registrado no es válido';
    WHEN 'rut_profesional_no_verificado' THEN
      RAISE EXCEPTION 'Liquidación bloqueada: el RUT profesional aún no está verificado';
    WHEN 'sin_cuenta_bancaria' THEN
      RAISE EXCEPTION 'Liquidación bloqueada: el profesional no ha registrado su cuenta bancaria';
    WHEN 'rut_titular_nulo' THEN
      RAISE EXCEPTION 'Liquidación bloqueada: la cuenta bancaria no tiene RUT del titular';
    WHEN 'rut_titular_invalido' THEN
      RAISE EXCEPTION 'Liquidación bloqueada: el RUT del titular de la cuenta bancaria no es válido';
    WHEN 'rut_no_coincide' THEN
      RAISE EXCEPTION 'El RUT del titular de la cuenta bancaria no coincide con el RUT verificado del profesional';
    ELSE
      RAISE EXCEPTION 'Liquidación bloqueada: no se pudo verificar el RUT del titular';
  END CASE;
END;
$$;

REVOKE ALL ON FUNCTION public.exigir_rut_titular_liquidacion(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exigir_rut_titular_liquidacion(uuid) TO service_role;

-- 4) Snapshot bruto / comisión / neto de un pago (snapshot inmutable de pagos o regla por rubro).
CREATE OR REPLACE FUNCTION public.snapshot_liquidacion_pago(p_id_pago text)
RETURNS TABLE (bruto_clp integer, comision_clp integer, neto_clp integer)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pago public.pagos%ROWTYPE;
  v_bruto integer;
  v_comision integer;
  v_neto integer;
  v_base_oc integer;
BEGIN
  SELECT * INTO v_pago FROM public.pagos WHERE id = p_id_pago;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pago no encontrado';
  END IF;

  v_bruto := round(COALESCE(v_pago.monto, 0))::integer;

  IF v_pago.comision_clp IS NOT NULL THEN
    v_comision := v_pago.comision_clp;
  ELSIF v_pago.tipo_pago = 'orden_cambio' AND v_pago.id_orden_cambio IS NOT NULL THEN
    -- Sin snapshot: la comisión de una orden de cambio es la tarifa cobrada al cliente
    -- (pagos.monto - monto base de la orden), igual que la vista cobros_profesional.
    SELECT round(oc.monto_clp)::integer INTO v_base_oc
    FROM public.ordenes_cambio oc
    WHERE oc.id::text = v_pago.id_orden_cambio::text;
    IF v_base_oc IS NOT NULL THEN
      v_comision := GREATEST(0, v_bruto - v_base_oc);
    ELSE
      v_comision := public.comision_servicio_clp(v_bruto, v_pago.id_categoria);
    END IF;
  ELSE
    v_comision := public.comision_servicio_clp(v_bruto, v_pago.id_categoria);
  END IF;
  v_comision := COALESCE(v_comision, 0);

  v_neto := COALESCE(v_pago.neto_profesional_clp, GREATEST(0, v_bruto - v_comision));

  RETURN QUERY SELECT v_bruto, v_comision, v_neto;
END;
$$;

REVOKE ALL ON FUNCTION public.snapshot_liquidacion_pago(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.snapshot_liquidacion_pago(text) TO service_role;

-- 5) F-1 + F-2: liberar_escrow_manual con contraste de RUT y snapshot completo.
CREATE OR REPLACE FUNCTION public.liberar_escrow_manual(p_id_pago text, p_id_operador text, p_referencia text, p_notas text DEFAULT NULL::text, p_proveedor text DEFAULT 'manual'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_pago public.pagos%ROWTYPE;
  v_job public.trabajos%ROWTYPE;
  v_liq_id text;
  v_bruto integer;
  v_comision integer;
  v_neto integer;
  v_exige_rut boolean := true;
BEGIN
  -- auth.role() lee request.jwt.claims (PostgREST actual) y el GUC legado.
  IF NOT (
    COALESCE(auth.role(), '') = 'service_role'
    OR public.is_admin()
    OR (auth.role() IS NULL AND auth.uid() IS NULL)
  ) THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  IF p_id_pago IS NULL OR length(trim(p_referencia)) < 4 THEN
    RAISE EXCEPTION 'paymentId y referencia (>=4) requeridos';
  END IF;

  IF p_proveedor IS NULL OR p_proveedor NOT IN ('manual', 'khipu', 'fintoc') THEN
    RAISE EXCEPTION 'proveedor inválido';
  END IF;

  SELECT * INTO v_pago FROM public.pagos WHERE id = p_id_pago FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pago no encontrado';
  END IF;

  IF v_pago.estado NOT IN ('autorizado', 'retenido') THEN
    RAISE EXCEPTION 'Pago no liberable (estado %)', v_pago.estado;
  END IF;

  IF EXISTS (SELECT 1 FROM public.liquidaciones WHERE id_pago = p_id_pago) THEN
    RAISE EXCEPTION 'Pago ya liquidado';
  END IF;

  SELECT * INTO v_job FROM public.trabajos WHERE id = v_pago.id_trabajo;

  -- F-1: contraste RUT titular = RUT profesional verificado (fail-closed).
  -- Respeta el interruptor de política comercial; si la fila no existe, se exige.
  SELECT COALESCE(pc.payout_exige_rut_titular_igual_verificado, true) INTO v_exige_rut
  FROM public.politica_comercial pc WHERE pc.id = 1;
  IF COALESCE(v_exige_rut, true) THEN
    PERFORM public.exigir_rut_titular_liquidacion(NULLIF(v_job.id_trabajador::text, '')::uuid);
  END IF;

  -- F-2: snapshot bruto / comisión / neto.
  SELECT s.bruto_clp, s.comision_clp, s.neto_clp
    INTO v_bruto, v_comision, v_neto
  FROM public.snapshot_liquidacion_pago(p_id_pago) s;

  UPDATE public.pagos SET
    estado = 'liberado',
    liberado_en = now(),
    actualizado_en = now()
  WHERE id = p_id_pago;

  UPDATE public.trabajos SET
    estado_pago = 'liberado',
    actualizado_en = now()
  WHERE id = v_pago.id_trabajo;

  v_liq_id := gen_random_uuid()::text;
  INSERT INTO public.liquidaciones (
    id, id_pago, id_trabajo, id_trabajador, monto_clp,
    bruto_clp, comision_clp, neto_clp,
    proveedor, referencia_transferencia, notas, id_operador, liberada_por_sistema, creado_en
  ) VALUES (
    v_liq_id,
    p_id_pago,
    v_pago.id_trabajo,
    v_job.id_trabajador::uuid,
    v_pago.monto,
    v_bruto,
    v_comision,
    v_neto,
    p_proveedor,
    trim(p_referencia),
    NULLIF(trim(p_notas), ''),
    CASE WHEN lower(btrim(COALESCE(p_id_operador, ''))) IN ('', 'sistema') THEN NULL ELSE btrim(p_id_operador)::uuid END,
    lower(btrim(COALESCE(p_id_operador, ''))) IN ('', 'sistema'),
    now()
  );

  RETURN jsonb_build_object(
    'payment_id', p_id_pago,
    'liquidacion_id', v_liq_id,
    'bruto_clp', v_bruto,
    'comision_clp', v_comision,
    'neto_clp', v_neto,
    'estado', 'liberado'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.liberar_escrow_manual(text, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.liberar_escrow_manual(text, text, text, text, text) TO service_role;

-- 6) registrar_transferencia_profesional: cerrar el borde rut_profesional IS NULL
--    (y cuenta ausente / RUT no verificado) reutilizando la misma guardia.
CREATE OR REPLACE FUNCTION public.registrar_transferencia_profesional(p_id_pago text, p_referencia text, p_notas text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_pago public.pagos%ROWTYPE;
  v_job public.trabajos%ROWTYPE;
  v_liq_id text;
  v_bruto integer;
  v_comision integer;
  v_neto integer;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  IF p_id_pago IS NULL OR length(trim(COALESCE(p_referencia, ''))) < 4 THEN
    RAISE EXCEPTION 'paymentId y referencia (>=4) requeridos';
  END IF;

  SELECT * INTO v_pago FROM public.pagos WHERE id = p_id_pago FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pago no encontrado';
  END IF;

  IF v_pago.estado IN ('reembolsado', 'reembolsado_auto', 'anulado', 'fallido') THEN
    RAISE EXCEPTION 'Pago no liberable (estado %)', v_pago.estado;
  END IF;

  SELECT * INTO v_job FROM public.trabajos WHERE id = v_pago.id_trabajo;

  IF EXISTS (
    SELECT 1 FROM public.liquidaciones
    WHERE id_pago = p_id_pago AND estado_transferencia = 'transferido'
  ) THEN
    RETURN jsonb_build_object(
      'payment_id', p_id_pago,
      'estado', 'transferido',
      'already', true
    );
  END IF;

  v_bruto := round(COALESCE(v_pago.monto, 0))::integer;
  v_comision := COALESCE(v_pago.comision_clp, public.comision_servicio_clp(v_bruto, v_pago.id_categoria));

  v_neto := COALESCE(v_pago.neto_profesional_clp, GREATEST(0, v_bruto - v_comision));

  -- Verificar coincidencia RUT titular cuenta bancaria vs RUT verificado del profesional (Operaciones)
  IF EXISTS (
    SELECT 1 FROM public.politica_comercial pc
    WHERE pc.id = 1 AND pc.payout_exige_rut_titular_igual_verificado = true
  ) THEN
    PERFORM public.exigir_rut_titular_liquidacion(NULLIF(v_job.id_trabajador::text, '')::uuid);
  END IF;

  IF v_pago.estado IN ('autorizado', 'retenido', 'pagado_por_confirmar') THEN
    UPDATE public.pagos SET
      estado = 'liberado',
      liberado_en = COALESCE(liberado_en, now()),
      actualizado_en = now()
    WHERE id = p_id_pago;

    UPDATE public.trabajos SET
      estado_pago = 'liberado',
      actualizado_en = now()
    WHERE id = v_pago.id_trabajo;
  END IF;

  UPDATE public.liquidaciones SET
    estado_transferencia = 'transferido',
    referencia_transferencia = trim(p_referencia),
    bruto_clp = COALESCE(bruto_clp, v_bruto),
    comision_clp = COALESCE(comision_clp, v_comision),
    neto_clp = COALESCE(neto_clp, v_neto),
    notas = COALESCE(NULLIF(trim(COALESCE(p_notas, '')), ''), notas)
  WHERE id_pago = p_id_pago
  RETURNING id INTO v_liq_id;

  IF v_liq_id IS NULL THEN
    v_liq_id := gen_random_uuid()::text;
    INSERT INTO public.liquidaciones (
      id, id_pago, id_trabajo, id_trabajador, monto_clp,
      bruto_clp, comision_clp, neto_clp,
      proveedor, referencia_transferencia, notas, id_operador,
      creado_en, estado_transferencia
    ) VALUES (
      v_liq_id,
      p_id_pago,
      v_pago.id_trabajo,
      v_job.id_trabajador::uuid,
      v_neto,
      v_bruto,
      v_comision,
      v_neto,
      'manual',
      trim(p_referencia),
      NULLIF(trim(COALESCE(p_notas, '')), ''),
      auth.uid(),
      now(),
      'transferido'
    );
  END IF;

  RETURN jsonb_build_object(
    'payment_id', p_id_pago,
    'liquidacion_id', v_liq_id,
    'bruto_clp', v_bruto,
    'comision_clp', v_comision,
    'neto_clp', v_neto,
    'estado', 'transferido'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.registrar_transferencia_profesional(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.registrar_transferencia_profesional(text, text, text) TO authenticated, service_role;

-- 7) Edición versionada de reglas_comision desde la consola (solo administración con AAL2).
--    Cierra la vigencia de la regla actual e inserta una versión nueva; nunca sobrescribe.
CREATE OR REPLACE FUNCTION public.consola_versionar_regla_comision(
  p_id_categoria text,
  p_tipo_cobro text,
  p_tasa_profesional_bps integer,
  p_minimo_profesional_clp integer,
  p_tope_profesional_clp integer,
  p_tasa_cliente_bps integer,
  p_minimo_cliente_clp integer,
  p_tope_cliente_clp integer,
  p_motivo text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actual public.reglas_comision%ROWTYPE;
  v_nueva public.reglas_comision%ROWTYPE;
  v_categoria text := NULLIF(btrim(COALESCE(p_id_categoria, '')), '');
  v_ahora timestamptz := now();
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  IF p_motivo IS NULL OR char_length(btrim(p_motivo)) < 10 THEN
    RAISE EXCEPTION 'motivo demasiado corto';
  END IF;
  IF p_tipo_cobro IS NULL OR p_tipo_cobro NOT IN ('servicio', 'orden_cambio') THEN
    RAISE EXCEPTION 'tipo de cobro inválido';
  END IF;
  IF v_categoria IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.categorias_servicio c WHERE c.id = v_categoria) THEN
    RAISE EXCEPTION 'rubro desconocido';
  END IF;
  IF p_tasa_profesional_bps IS NULL OR p_tasa_profesional_bps < 0 OR p_tasa_profesional_bps > 3000
     OR p_tasa_cliente_bps IS NULL OR p_tasa_cliente_bps < 0 OR p_tasa_cliente_bps > 1500 THEN
    RAISE EXCEPTION 'tasa fuera de rango';
  END IF;
  IF COALESCE(p_minimo_profesional_clp, -1) < 0 OR COALESCE(p_minimo_cliente_clp, -1) < 0 THEN
    RAISE EXCEPTION 'mínimo inválido';
  END IF;
  IF p_tipo_cobro = 'orden_cambio' AND p_minimo_cliente_clp < 500 THEN
    RAISE EXCEPTION 'la tarifa mínima de orden de cambio no puede ser menor a $500';
  END IF;
  IF (p_tope_profesional_clp IS NOT NULL AND p_tope_profesional_clp < p_minimo_profesional_clp)
     OR (p_tope_cliente_clp IS NOT NULL AND p_tope_cliente_clp < p_minimo_cliente_clp) THEN
    RAISE EXCEPTION 'el tope no puede ser menor que el mínimo';
  END IF;

  SELECT * INTO v_actual
  FROM public.reglas_comision r
  WHERE r.id_categoria IS NOT DISTINCT FROM v_categoria
    AND r.tipo_cobro = p_tipo_cobro
    AND r.vigente_desde <= v_ahora
    AND (r.vigente_hasta IS NULL OR r.vigente_hasta > v_ahora)
  ORDER BY r.vigente_desde DESC, r.version DESC
  LIMIT 1
  FOR UPDATE;

  IF FOUND THEN
    UPDATE public.reglas_comision SET vigente_hasta = v_ahora WHERE id = v_actual.id;
  END IF;

  INSERT INTO public.reglas_comision (
    id_categoria, tipo_cobro,
    tasa_profesional_bps, minimo_profesional_clp, tope_profesional_clp,
    tasa_cliente_bps, minimo_cliente_clp, tope_cliente_clp,
    traslado_comision_bps, vigente_desde, version, creado_por
  ) VALUES (
    v_categoria, p_tipo_cobro,
    p_tasa_profesional_bps, p_minimo_profesional_clp, p_tope_profesional_clp,
    p_tasa_cliente_bps, p_minimo_cliente_clp, p_tope_cliente_clp,
    0, v_ahora, COALESCE(v_actual.version, 0) + 1, auth.uid()
  )
  RETURNING * INTO v_nueva;

  PERFORM set_config('mwa.auditoria', '1', true);
  INSERT INTO public.auditoria_consola (id_actor, rol_actor, accion, entidad, id_entidad, antes, despues, motivo)
  VALUES (
    auth.uid(), 'administrador', 'editar_ajuste', 'reglas_comision', v_nueva.id::text,
    CASE WHEN v_actual.id IS NULL THEN NULL ELSE to_jsonb(v_actual) END,
    to_jsonb(v_nueva),
    left(btrim(p_motivo), 2000)
  );

  RETURN to_jsonb(v_nueva);
END;
$$;

REVOKE ALL ON FUNCTION public.consola_versionar_regla_comision(text, text, integer, integer, integer, integer, integer, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_versionar_regla_comision(text, text, integer, integer, integer, integer, integer, integer, text) TO authenticated, service_role;

-- 8) Edición de politica_comercial desde la consola (solo administración con AAL2, con bitácora).
CREATE OR REPLACE FUNCTION public.consola_actualizar_politica_comercial(
  p_cambios jsonb,
  p_motivo text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_antes public.politica_comercial%ROWTYPE;
  v_despues public.politica_comercial%ROWTYPE;
  v_clave text;
  v_permitidas text[] := ARRAY[
    'orden_cambio_cliente_pct', 'orden_cambio_cliente_minimo_clp', 'orden_cambio_profesional_aplica_pct_rubro',
    'traslado_tarifa_km_clp', 'traslado_minimo_clp', 'traslado_maximo_clp', 'traslado_tope_km',
    'cancel_cliente_libre_horas', 'cancel_cliente_tardia_horas', 'cancel_cliente_retencion_minima_clp',
    'compensacion_tardia_extra_traslado_clp', 'compensacion_tardia_pct_sin_traslado', 'compensacion_tardia_tope_sin_traslado_clp',
    'cancel_profesional_tardia_horas', 'escrow_conformidad_auto_horas', 'escrow_recordatorios_horas',
    'garantia_legal_dias_habiles', 'payout_horas_habiles_post_liberacion_min', 'payout_exige_rut_titular_igual_verificado'
  ];
  v_recordatorios integer[];
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  IF p_motivo IS NULL OR char_length(btrim(p_motivo)) < 10 THEN
    RAISE EXCEPTION 'motivo demasiado corto';
  END IF;
  IF p_cambios IS NULL OR jsonb_typeof(p_cambios) <> 'object' OR p_cambios = '{}'::jsonb THEN
    RAISE EXCEPTION 'sin cambios';
  END IF;
  FOR v_clave IN SELECT jsonb_object_keys(p_cambios) LOOP
    IF NOT (v_clave = ANY (v_permitidas)) THEN
      RAISE EXCEPTION 'campo no editable: %', v_clave;
    END IF;
  END LOOP;
  IF p_cambios ? 'orden_cambio_cliente_minimo_clp'
     AND (p_cambios ->> 'orden_cambio_cliente_minimo_clp')::integer < 500 THEN
    RAISE EXCEPTION 'la tarifa mínima de orden de cambio no puede ser menor a $500';
  END IF;
  IF p_cambios ? 'escrow_recordatorios_horas' THEN
    SELECT array_agg(x::integer ORDER BY ord) INTO v_recordatorios
    FROM jsonb_array_elements_text(p_cambios -> 'escrow_recordatorios_horas') WITH ORDINALITY AS t(x, ord);
    IF v_recordatorios IS NULL OR array_length(v_recordatorios, 1) = 0
       OR EXISTS (SELECT 1 FROM unnest(v_recordatorios) h WHERE h <= 0) THEN
      RAISE EXCEPTION 'recordatorios inválidos';
    END IF;
  END IF;

  SELECT * INTO v_antes FROM public.politica_comercial WHERE id = 1 FOR UPDATE;
  IF NOT FOUND THEN
    INSERT INTO public.politica_comercial (id) VALUES (1);
    SELECT * INTO v_antes FROM public.politica_comercial WHERE id = 1 FOR UPDATE;
  END IF;

  UPDATE public.politica_comercial pc SET
    orden_cambio_cliente_pct = COALESCE((p_cambios ->> 'orden_cambio_cliente_pct')::numeric, pc.orden_cambio_cliente_pct),
    orden_cambio_cliente_minimo_clp = COALESCE((p_cambios ->> 'orden_cambio_cliente_minimo_clp')::integer, pc.orden_cambio_cliente_minimo_clp),
    orden_cambio_profesional_aplica_pct_rubro = COALESCE((p_cambios ->> 'orden_cambio_profesional_aplica_pct_rubro')::boolean, pc.orden_cambio_profesional_aplica_pct_rubro),
    traslado_tarifa_km_clp = COALESCE((p_cambios ->> 'traslado_tarifa_km_clp')::integer, pc.traslado_tarifa_km_clp),
    traslado_minimo_clp = COALESCE((p_cambios ->> 'traslado_minimo_clp')::integer, pc.traslado_minimo_clp),
    traslado_maximo_clp = COALESCE((p_cambios ->> 'traslado_maximo_clp')::integer, pc.traslado_maximo_clp),
    traslado_tope_km = COALESCE((p_cambios ->> 'traslado_tope_km')::integer, pc.traslado_tope_km),
    cancel_cliente_libre_horas = COALESCE((p_cambios ->> 'cancel_cliente_libre_horas')::integer, pc.cancel_cliente_libre_horas),
    cancel_cliente_tardia_horas = COALESCE((p_cambios ->> 'cancel_cliente_tardia_horas')::integer, pc.cancel_cliente_tardia_horas),
    cancel_cliente_retencion_minima_clp = COALESCE((p_cambios ->> 'cancel_cliente_retencion_minima_clp')::integer, pc.cancel_cliente_retencion_minima_clp),
    compensacion_tardia_extra_traslado_clp = COALESCE((p_cambios ->> 'compensacion_tardia_extra_traslado_clp')::integer, pc.compensacion_tardia_extra_traslado_clp),
    compensacion_tardia_pct_sin_traslado = COALESCE((p_cambios ->> 'compensacion_tardia_pct_sin_traslado')::numeric, pc.compensacion_tardia_pct_sin_traslado),
    compensacion_tardia_tope_sin_traslado_clp = COALESCE((p_cambios ->> 'compensacion_tardia_tope_sin_traslado_clp')::integer, pc.compensacion_tardia_tope_sin_traslado_clp),
    cancel_profesional_tardia_horas = COALESCE((p_cambios ->> 'cancel_profesional_tardia_horas')::integer, pc.cancel_profesional_tardia_horas),
    escrow_conformidad_auto_horas = COALESCE((p_cambios ->> 'escrow_conformidad_auto_horas')::integer, pc.escrow_conformidad_auto_horas),
    escrow_recordatorios_horas = COALESCE(v_recordatorios, pc.escrow_recordatorios_horas),
    garantia_legal_dias_habiles = COALESCE((p_cambios ->> 'garantia_legal_dias_habiles')::integer, pc.garantia_legal_dias_habiles),
    payout_horas_habiles_post_liberacion_min = COALESCE((p_cambios ->> 'payout_horas_habiles_post_liberacion_min')::integer, pc.payout_horas_habiles_post_liberacion_min),
    payout_exige_rut_titular_igual_verificado = COALESCE((p_cambios ->> 'payout_exige_rut_titular_igual_verificado')::boolean, pc.payout_exige_rut_titular_igual_verificado),
    actualizado_en = now()
  WHERE pc.id = 1
  RETURNING * INTO v_despues;

  PERFORM set_config('mwa.auditoria', '1', true);
  INSERT INTO public.auditoria_consola (id_actor, rol_actor, accion, entidad, id_entidad, antes, despues, motivo)
  VALUES (auth.uid(), 'administrador', 'editar_ajuste', 'politica_comercial', '1', to_jsonb(v_antes), to_jsonb(v_despues), left(btrim(p_motivo), 2000));

  RETURN to_jsonb(v_despues);
END;
$$;

REVOKE ALL ON FUNCTION public.consola_actualizar_politica_comercial(jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_actualizar_politica_comercial(jsonb, text) TO authenticated, service_role;

-- 9) Lectura del estado de RUT por profesional para la consola (solo administración con AAL2).
CREATE OR REPLACE FUNCTION public.consola_estado_rut_liquidacion(p_ids uuid[])
RETURNS TABLE (id_trabajador uuid, estado_rut text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  RETURN QUERY
  SELECT x.id, public.estado_rut_liquidacion(x.id)
  FROM unnest(COALESCE(p_ids, ARRAY[]::uuid[])) AS x(id);
END;
$$;

REVOKE ALL ON FUNCTION public.consola_estado_rut_liquidacion(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consola_estado_rut_liquidacion(uuid[]) TO authenticated, service_role;

COMMIT;
