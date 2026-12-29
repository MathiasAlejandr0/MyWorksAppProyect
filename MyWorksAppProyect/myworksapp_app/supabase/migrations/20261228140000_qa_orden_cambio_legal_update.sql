-- QA pre-PR: D3/D4 (orden de cambio: mínimo $500, tope combinado y snapshot sobre el monto base)
-- y D5 (validación legal en service_role/guest-checkout y revalidación SEC al asignar profesional).

BEGIN;

-- D3: el cobro real usa la tarifa cliente de la política v1 (3,5 %, mínimo $500, tope combinado por rubro).
CREATE OR REPLACE FUNCTION public.crear_intencion_pago_orden_cambio(
  p_id_trabajo text,
  p_id_orden_cambio text,
  p_monto numeric,
  p_buy_order text DEFAULT NULL
)
RETURNS public.pagos
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid text := auth.uid()::text;
  v_job public.trabajos;
  v_order public.ordenes_cambio;
  v_cat text;
  v_prev_cliente integer := 0;
  v_fee integer;
  v_base integer;
  v_expected integer;
  v_row public.pagos;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'no autenticado';
  END IF;

  SELECT * INTO v_job
  FROM public.trabajos
  WHERE id::text = p_id_trabajo
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Trabajo no encontrado';
  END IF;

  IF v_job.id_usuario::text <> v_uid AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Solo el cliente del trabajo puede pagar la orden de cambio';
  END IF;

  IF v_job.estado IS DISTINCT FROM 'pausado_orden_cambio' THEN
    RAISE EXCEPTION 'El trabajo no está pausado por orden de cambio';
  END IF;

  SELECT * INTO v_order
  FROM public.ordenes_cambio
  WHERE id::text = p_id_orden_cambio
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Orden de cambio no encontrada';
  END IF;

  IF v_order.id_trabajo::text <> v_job.id::text THEN
    RAISE EXCEPTION 'La orden de cambio no pertenece a este trabajo';
  END IF;

  IF v_order.estado IS DISTINCT FROM 'pendiente_cliente' THEN
    RAISE EXCEPTION 'La orden de cambio ya fue respondida';
  END IF;

  SELECT s.categoria INTO v_cat
  FROM public.servicios s
  WHERE s.id = v_job.id_servicio;

  SELECT COALESCE(SUM(COALESCE(p.comision_cliente_clp, 0)), 0)::integer
    INTO v_prev_cliente
  FROM public.pagos p
  WHERE p.id_trabajo = v_job.id
    AND p.estado IN ('retenido', 'autorizado', 'liberado')
    AND p.id_orden_cambio::text IS DISTINCT FROM v_order.id::text;

  v_base := round(COALESCE(v_order.monto_clp, 0))::integer;
  v_fee := public.tarifa_cliente_orden_cambio_clp(v_cat, v_base, v_prev_cliente);
  v_expected := v_base + v_fee;

  IF p_monto IS NULL OR p_monto <> v_expected THEN
    RAISE EXCEPTION 'Monto % no coincide con la orden de cambio %', p_monto, v_expected;
  END IF;

  SELECT * INTO v_row
  FROM public.pagos
  WHERE id_orden_cambio::text = v_order.id::text
    AND tipo_pago = 'orden_cambio'
    AND estado IN ('retenido', 'autorizado', 'liberado')
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'esta orden de cambio ya tiene un pago en garantia';
  END IF;

  SELECT * INTO v_row
  FROM public.pagos
  WHERE id_orden_cambio::text = v_order.id::text
    AND tipo_pago = 'orden_cambio'
    AND estado = 'pendiente'
  ORDER BY creado_en DESC
  LIMIT 1;
  IF FOUND THEN
    IF v_row.token_tbk IS NOT NULL AND length(trim(v_row.token_tbk)) > 0 THEN
      RAISE EXCEPTION 'ya hay un cobro en curso para esta orden de cambio';
    END IF;
    UPDATE public.pagos
      SET monto = v_expected,
          comision_cliente_clp = v_fee,
          comision_clp = NULL,
          neto_profesional_clp = NULL,
          actualizado_en = now()
      WHERE id = v_row.id
      RETURNING * INTO v_row;
    RETURN v_row;
  END IF;

  INSERT INTO public.pagos (
    id, id_trabajo, monto, moneda, estado, tipo_pago, metodo_pago,
    id_orden_cambio, comision_cliente_clp, creado_en, actualizado_en, buy_order, ambiente
  ) VALUES (
    gen_random_uuid()::text,
    v_job.id,
    v_expected,
    'CLP',
    'pendiente',
    'orden_cambio',
    'webpay',
    v_order.id,
    v_fee,
    now(),
    now(),
    p_buy_order,
    'integration'
  )
  RETURNING * INTO v_row;

  RETURN v_row;
END;
$$;

CREATE OR REPLACE FUNCTION public.monto_a_cobrar_orden_cambio(p_id text)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_order public.ordenes_cambio;
  v_job public.trabajos;
  v_cat text;
  v_prev_cliente integer := 0;
  v_base integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'no autenticado';
  END IF;

  SELECT * INTO v_order FROM public.ordenes_cambio WHERE id = p_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Orden de cambio no encontrada';
  END IF;

  SELECT * INTO v_job FROM public.trabajos WHERE id = v_order.id_trabajo;
  IF NOT FOUND OR v_job.id_usuario IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Solo el cliente del trabajo puede ver este cobro';
  END IF;

  SELECT s.categoria INTO v_cat
  FROM public.servicios s
  WHERE s.id = v_job.id_servicio;

  SELECT COALESCE(SUM(COALESCE(p.comision_cliente_clp, 0)), 0)::integer
    INTO v_prev_cliente
  FROM public.pagos p
  WHERE p.id_trabajo = v_job.id
    AND p.estado IN ('retenido', 'autorizado', 'liberado')
    AND p.id_orden_cambio::text IS DISTINCT FROM v_order.id::text;

  v_base := round(COALESCE(v_order.monto_clp, 0))::integer;
  RETURN v_base + public.tarifa_cliente_orden_cambio_clp(v_cat, v_base, v_prev_cliente);
END;
$$;

-- D4: snapshot de orden de cambio sobre el monto base de la orden.
CREATE OR REPLACE FUNCTION public.poblar_y_congelar_snapshot_pago()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cat text;
  v_regla public.reglas_comision;
  v_bruto integer := round(COALESCE(NEW.monto, 0))::integer;
  v_traslado integer := GREATEST(COALESCE(NEW.monto_traslado_clp, 0), 0);
  v_base_servicio integer;
  v_base_orden integer;
  v_prev_cliente integer := 0;
  v_prev_pro integer := 0;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.estado IN ('retenido', 'liberado', 'reembolsado', 'reembolsado_auto') THEN
    IF NEW.id_categoria IS DISTINCT FROM OLD.id_categoria
       OR NEW.tasa_comision_bps IS DISTINCT FROM OLD.tasa_comision_bps
       OR NEW.comision_clp IS DISTINCT FROM OLD.comision_clp
       OR NEW.comision_cliente_clp IS DISTINCT FROM OLD.comision_cliente_clp
       OR NEW.neto_profesional_clp IS DISTINCT FROM OLD.neto_profesional_clp
       OR NEW.id_regla_comision IS DISTINCT FROM OLD.id_regla_comision
       OR NEW.version_regla IS DISTINCT FROM OLD.version_regla THEN
      RAISE EXCEPTION 'El snapshot de comisión del pago es inmutable una vez retenido';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.comision_clp IS NULL OR NEW.neto_profesional_clp IS NULL THEN
    SELECT s.categoria INTO v_cat
    FROM public.trabajos t
    LEFT JOIN public.servicios s ON s.id = t.id_servicio
    WHERE t.id = NEW.id_trabajo;

    NEW.id_categoria := COALESCE(NEW.id_categoria, v_cat);

    IF NEW.tipo_pago = 'orden_cambio' THEN
      SELECT round(COALESCE(oc.monto_clp, 0))::integer
        INTO v_base_orden
      FROM public.ordenes_cambio oc
      WHERE oc.id::text = NEW.id_orden_cambio::text;

      IF v_base_orden IS NULL THEN
        v_base_orden := GREATEST(0, v_bruto - COALESCE(NEW.comision_cliente_clp, 0));
      END IF;

      SELECT COALESCE(SUM(COALESCE(p.comision_cliente_clp, 0)), 0)::integer,
             COALESCE(SUM(COALESCE(p.comision_clp, 0)), 0)::integer
        INTO v_prev_cliente, v_prev_pro
      FROM public.pagos p
      WHERE p.id_trabajo = NEW.id_trabajo
        AND p.id IS DISTINCT FROM NEW.id
        AND p.estado IN ('retenido', 'autorizado', 'liberado');

      v_regla := public.regla_comision_vigente(NEW.id_categoria, 'orden_cambio', now());
      NEW.tasa_comision_bps := COALESCE(NEW.tasa_comision_bps, COALESCE(v_regla.tasa_cliente_bps, 350));
      NEW.comision_cliente_clp := COALESCE(
        NEW.comision_cliente_clp,
        public.tarifa_cliente_orden_cambio_clp(NEW.id_categoria, v_base_orden, v_prev_cliente)
      );
      NEW.comision_clp := COALESCE(
        NEW.comision_clp,
        public.comision_profesional_orden_cambio_clp(NEW.id_categoria, v_base_orden, v_prev_pro)
      );
      NEW.neto_profesional_clp := COALESCE(
        NEW.neto_profesional_clp,
        GREATEST(0, v_base_orden - NEW.comision_clp)
      );
    ELSE
      v_regla := public.regla_comision_vigente(NEW.id_categoria, 'servicio', now());
      v_base_servicio := GREATEST(0, v_bruto - v_traslado - COALESCE(NEW.comision_cliente_clp, 0));
      NEW.tasa_comision_bps := COALESCE(NEW.tasa_comision_bps, COALESCE(v_regla.tasa_profesional_bps, 500));
      NEW.comision_clp := COALESCE(
        NEW.comision_clp,
        public.calcular_comision_clp(
          v_base_servicio,
          COALESCE(v_regla.tasa_profesional_bps, 500),
          COALESCE(v_regla.minimo_profesional_clp, 1000),
          v_regla.tope_profesional_clp
        )
      );
      NEW.comision_cliente_clp := COALESCE(
        NEW.comision_cliente_clp,
        public.calcular_comision_clp(
          v_base_servicio + v_traslado,
          COALESCE(v_regla.tasa_cliente_bps, 300),
          COALESCE(v_regla.minimo_cliente_clp, 500),
          v_regla.tope_cliente_clp
        )
      );
      NEW.neto_profesional_clp := COALESCE(NEW.neto_profesional_clp, GREATEST(0, v_base_servicio - NEW.comision_clp + v_traslado));
    END IF;

    NEW.id_regla_comision := COALESCE(NEW.id_regla_comision, v_regla.id);
    NEW.version_regla := COALESCE(NEW.version_regla, COALESCE(v_regla.version, 1));
  END IF;

  RETURN NEW;
END;
$$;

-- D5: no omitir la validación legal para service_role (guest-checkout) y revalidar SEC en UPDATE.
CREATE OR REPLACE FUNCTION public.trabajos_validar_legal_before_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_meta jsonb := '{}'::jsonb;
BEGIN
  BEGIN
    IF NEW.metadatos_servicio IS NOT NULL AND btrim(NEW.metadatos_servicio::text) <> '' THEN
      v_meta := NEW.metadatos_servicio::jsonb;
    END IF;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'Metadatos de servicio inválidos (fail-closed)';
  END;

  PERFORM public.validar_reglas_legales_trabajo(NEW.id_servicio, NEW.id_trabajador, v_meta);
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.trabajos_validar_legal_before_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_meta jsonb := '{}'::jsonb;
BEGIN
  IF NEW.id_trabajador IS NOT DISTINCT FROM OLD.id_trabajador THEN
    RETURN NEW;
  END IF;

  BEGIN
    IF NEW.metadatos_servicio IS NOT NULL AND btrim(NEW.metadatos_servicio::text) <> '' THEN
      v_meta := NEW.metadatos_servicio::jsonb;
    END IF;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'Metadatos de servicio inválidos (fail-closed)';
  END;

  PERFORM public.validar_reglas_legales_trabajo(NEW.id_servicio, NEW.id_trabajador, v_meta);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trabajos_validar_legal_update_trg ON public.trabajos;
CREATE TRIGGER trabajos_validar_legal_update_trg
  BEFORE UPDATE OF id_trabajador ON public.trabajos
  FOR EACH ROW
  EXECUTE FUNCTION public.trabajos_validar_legal_before_update();

COMMIT;
