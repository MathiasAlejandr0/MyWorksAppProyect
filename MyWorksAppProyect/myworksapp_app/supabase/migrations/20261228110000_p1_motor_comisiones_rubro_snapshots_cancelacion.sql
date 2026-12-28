-- Sprint P1 Motor de Comisiones por Rubro, Snapshots Inmutables y Cancelación Escalonada.
-- Fuente de tasas y topes: auditoria-operaciones-2026-12-28.md (aprobado por Operaciones).
--   Cliente: 3% (300 bps), mín $500 CLP, con tope CLP por rubro.
--   Profesional: 4.0% - 7.0% diferenciada por rubro, mín $1.000/$1.500 CLP, con tope CLP por rubro.
--   Traslado: 0% comisión profesional (100% íntegro para el profesional).
--   Orden de cambio: 3.5% (350 bps) tarifa al cliente (baja desde 8%), sin recargo extra si tope alcanzado.

BEGIN;

CREATE EXTENSION IF NOT EXISTS btree_gist;

-- 1) Tabla reglas_comision
CREATE TABLE IF NOT EXISTS public.reglas_comision (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_categoria text NULL REFERENCES public.categorias_servicio(id) ON UPDATE CASCADE,
  tipo_cobro text NOT NULL CHECK (tipo_cobro IN ('servicio', 'orden_cambio')),
  tasa_profesional_bps integer NOT NULL CHECK (tasa_profesional_bps >= 0 AND tasa_profesional_bps <= 3000),
  minimo_profesional_clp integer NOT NULL DEFAULT 0 CHECK (minimo_profesional_clp >= 0),
  tope_profesional_clp integer NULL CHECK (tope_profesional_clp IS NULL OR tope_profesional_clp >= minimo_profesional_clp),
  tasa_cliente_bps integer NOT NULL DEFAULT 300 CHECK (tasa_cliente_bps >= 0 AND tasa_cliente_bps <= 1500),
  minimo_cliente_clp integer NOT NULL DEFAULT 500 CHECK (minimo_cliente_clp >= 0),
  tope_cliente_clp integer NULL CHECK (tope_cliente_clp IS NULL OR tope_cliente_clp >= minimo_cliente_clp),
  traslado_comision_bps integer NOT NULL DEFAULT 0 CHECK (traslado_comision_bps = 0),
  vigente_desde timestamptz NOT NULL DEFAULT now(),
  vigente_hasta timestamptz NULL,
  version integer NOT NULL DEFAULT 1,
  creado_por uuid NULL,
  creado_en timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT reglas_comision_vigencia_chk CHECK (vigente_hasta IS NULL OR vigente_hasta > vigente_desde)
);

CREATE INDEX IF NOT EXISTS reglas_comision_lookup_idx
  ON public.reglas_comision (id_categoria, tipo_cobro, vigente_desde DESC);

ALTER TABLE public.reglas_comision ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS reglas_comision_select ON public.reglas_comision;
CREATE POLICY reglas_comision_select ON public.reglas_comision
  FOR SELECT TO anon, authenticated
  USING (vigente_hasta IS NULL OR vigente_hasta > now());

DROP POLICY IF EXISTS reglas_comision_admin_all ON public.reglas_comision;
CREATE POLICY reglas_comision_admin_all ON public.reglas_comision
  FOR ALL TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

REVOKE ALL ON public.reglas_comision FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.reglas_comision TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.reglas_comision TO authenticated;
GRANT ALL ON public.reglas_comision TO service_role;

-- Semilla v1: 12 rubros + regla global por defecto + orden de cambio (3.5% cliente)
INSERT INTO public.reglas_comision (
  id_categoria, tipo_cobro,
  tasa_profesional_bps, minimo_profesional_clp, tope_profesional_clp,
  tasa_cliente_bps, minimo_cliente_clp, tope_cliente_clp,
  traslado_comision_bps, version
)
SELECT v.id_categoria, v.tipo_cobro,
       v.tasa_pro, v.min_pro, v.tope_pro,
       v.tasa_cli, v.min_cli, v.tope_cli,
       0, 1
FROM (VALUES
  (NULL::text,        'servicio',     500, 1000, 15000, 300, 500, 10000),
  (NULL::text,        'orden_cambio', 0,   0,    NULL::integer, 350, 0, NULL::integer),
  ('limpieza',        'servicio',     400, 1000,  6000, 300, 500,  4500),
  ('jardineria',      'servicio',     400, 1000,  7000, 300, 500,  5000),
  ('ensamblaje',      'servicio',     450, 1000,  7000, 300, 500,  5000),
  ('soporte_tecnico', 'servicio',     500, 1000,  9000, 300, 500,  6000),
  ('pintura',         'servicio',     500, 1000, 15000, 300, 500, 10000),
  ('plomeria',        'servicio',     550, 1000, 12000, 300, 500,  8000),
  ('electricidad',    'servicio',     550, 1000, 15000, 300, 500, 10000),
  ('cerrajeria',      'servicio',     600, 1500, 10000, 300, 500,  6000),
  ('gasfiteria',      'servicio',     600, 1500, 15000, 300, 500, 10000),
  ('mudanza',         'servicio',     650, 1500, 22000, 300, 500, 12000),
  ('climatizacion',   'servicio',     650, 1500, 25000, 300, 500, 15000),
  ('construccion',    'servicio',     700, 1500, 35000, 300, 500, 18000)
) AS v(id_categoria, tipo_cobro, tasa_pro, min_pro, tope_pro, tasa_cli, min_cli, tope_cli)
WHERE NOT EXISTS (
  SELECT 1 FROM public.reglas_comision r
  WHERE r.id_categoria IS NOT DISTINCT FROM v.id_categoria
    AND r.tipo_cobro = v.tipo_cobro
    AND r.version = 1
);

-- 2) Funciones SQL canónicas con aritmética entera (redondeo half-up exacto en bps)
CREATE OR REPLACE FUNCTION public.calcular_comision_clp(
  p_monto integer,
  p_tasa_bps integer,
  p_minimo integer DEFAULT 0,
  p_tope integer DEFAULT NULL
)
RETURNS integer
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN COALESCE(p_monto, 0) <= 0 OR COALESCE(p_tasa_bps, 0) < 0 THEN 0
    ELSE LEAST(
      p_monto,
      CASE
        WHEN p_tope IS NOT NULL AND p_tope >= 0 THEN
          LEAST(
            p_tope,
            GREATEST(
              COALESCE(p_minimo, 0),
              ((p_monto::bigint * p_tasa_bps::bigint + 5000) / 10000)::integer
            )
          )
        ELSE
          GREATEST(
            COALESCE(p_minimo, 0),
            ((p_monto::bigint * p_tasa_bps::bigint + 5000) / 10000)::integer
          )
      END
    )
  END
$$;

CREATE OR REPLACE FUNCTION public.regla_comision_vigente(
  p_categoria text,
  p_tipo text DEFAULT 'servicio',
  p_momento timestamptz DEFAULT now()
)
RETURNS public.reglas_comision
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT r.*
  FROM public.reglas_comision r
  WHERE r.tipo_cobro = COALESCE(NULLIF(btrim(p_tipo), ''), 'servicio')
    AND (r.id_categoria = NULLIF(btrim(p_categoria), '') OR r.id_categoria IS NULL)
    AND r.vigente_desde <= COALESCE(p_momento, now())
    AND (r.vigente_hasta IS NULL OR r.vigente_hasta > COALESCE(p_momento, now()))
  ORDER BY (r.id_categoria IS NOT NULL) DESC, r.vigente_desde DESC, r.version DESC
  LIMIT 1;
$$;

-- Desglose completo: traslado tiene 0% de comisión profesional (100% para el profesional)
CREATE OR REPLACE FUNCTION public.calcular_desglose_cobro_clp(
  p_categoria text,
  p_tarifa_servicio_clp integer,
  p_traslado_clp integer DEFAULT 0,
  p_momento timestamptz DEFAULT now()
)
RETURNS TABLE (
  id_regla uuid,
  version_regla integer,
  tasa_profesional_bps integer,
  tasa_cliente_bps integer,
  tarifa_servicio_clp integer,
  traslado_clp integer,
  comision_profesional_clp integer,
  comision_cliente_clp integer,
  total_cliente_clp integer,
  neto_profesional_clp integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_regla public.reglas_comision;
  v_tarifa integer := GREATEST(COALESCE(p_tarifa_servicio_clp, 0), 0);
  v_traslado integer := GREATEST(COALESCE(p_traslado_clp, 0), 0);
  v_com_pro integer;
  v_com_cli integer;
BEGIN
  v_regla := public.regla_comision_vigente(p_categoria, 'servicio', p_momento);
  IF v_regla.id IS NULL THEN
    RAISE EXCEPTION 'No existe regla de comisión vigente para servicio';
  END IF;

  -- Comisión profesional SOLO sobre tarifa de servicio (traslado = 0% comisión)
  v_com_pro := public.calcular_comision_clp(
    v_tarifa,
    v_regla.tasa_profesional_bps,
    v_regla.minimo_profesional_clp,
    v_regla.tope_profesional_clp
  );

  -- Tarifa cliente (3%, mín $500, tope por rubro) sobre el servicio + traslado
  v_com_cli := public.calcular_comision_clp(
    v_tarifa + v_traslado,
    v_regla.tasa_cliente_bps,
    v_regla.minimo_cliente_clp,
    v_regla.tope_cliente_clp
  );

  RETURN QUERY SELECT
    v_regla.id,
    v_regla.version,
    v_regla.tasa_profesional_bps,
    v_regla.tasa_cliente_bps,
    v_tarifa,
    v_traslado,
    v_com_pro,
    v_com_cli,
    v_tarifa + v_traslado + v_com_cli,
    (v_tarifa - v_com_pro) + v_traslado;
END;
$$;

-- Mantener comision_servicio_clp con soporte opcional por categoría y wrapper retrocompatible
CREATE OR REPLACE FUNCTION public.comision_servicio_clp(p_bruto numeric, p_categoria text)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_regla public.reglas_comision;
  v_monto integer := round(COALESCE(p_bruto, 0))::integer;
BEGIN
  IF v_monto <= 0 THEN
    RETURN 0;
  END IF;
  v_regla := public.regla_comision_vigente(p_categoria, 'servicio', now());
  IF v_regla.id IS NULL THEN
    RETURN public.calcular_comision_clp(v_monto, 500, 1000, 15000);
  END IF;
  RETURN public.calcular_comision_clp(
    v_monto,
    v_regla.tasa_profesional_bps,
    v_regla.minimo_profesional_clp,
    v_regla.tope_profesional_clp
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.comision_orden_cambio_clp(p_monto integer)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN COALESCE(p_monto, 0) <= 0 THEN 0
    ELSE public.calcular_comision_clp(
      p_monto,
      COALESCE((SELECT r.tasa_cliente_bps FROM public.reglas_comision r
                WHERE r.tipo_cobro = 'orden_cambio' AND r.id_categoria IS NULL
                  AND (r.vigente_hasta IS NULL OR r.vigente_hasta > now())
                ORDER BY r.vigente_desde DESC LIMIT 1), 350),
      0,
      NULL
    )
  END
$$;

REVOKE ALL ON FUNCTION public.calcular_comision_clp(integer, integer, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.calcular_comision_clp(integer, integer, integer, integer) TO anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.regla_comision_vigente(text, text, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.regla_comision_vigente(text, text, timestamptz) TO anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.calcular_desglose_cobro_clp(text, integer, integer, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.calcular_desglose_cobro_clp(text, integer, integer, timestamptz) TO anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.comision_servicio_clp(numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.comision_servicio_clp(numeric, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.comision_orden_cambio_clp(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.comision_orden_cambio_clp(integer) TO authenticated, service_role;

-- 3) Snapshots inmutables en pagos y liquidaciones
ALTER TABLE public.pagos
  ADD COLUMN IF NOT EXISTS id_categoria text NULL REFERENCES public.categorias_servicio(id) ON UPDATE CASCADE,
  ADD COLUMN IF NOT EXISTS tasa_comision_bps integer NULL,
  ADD COLUMN IF NOT EXISTS comision_clp integer NULL,
  ADD COLUMN IF NOT EXISTS comision_cliente_clp integer NULL,
  ADD COLUMN IF NOT EXISTS monto_traslado_clp integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS neto_profesional_clp integer NULL,
  ADD COLUMN IF NOT EXISTS id_regla_comision uuid NULL REFERENCES public.reglas_comision(id),
  ADD COLUMN IF NOT EXISTS version_regla integer NULL;

ALTER TABLE public.liquidaciones
  ADD COLUMN IF NOT EXISTS bruto_clp integer NULL,
  ADD COLUMN IF NOT EXISTS comision_clp integer NULL,
  ADD COLUMN IF NOT EXISTS neto_clp integer NULL;

-- Backfill históricos en pagos (preservando la tasa histórica vigente al momento del pago: 5% mín $1.000 / 8% orden cambio)
UPDATE public.pagos p
SET
  id_categoria = COALESCE(p.id_categoria, s.categoria),
  tasa_comision_bps = COALESCE(p.tasa_comision_bps, CASE WHEN p.tipo_pago = 'orden_cambio' THEN 800 ELSE 500 END),
  comision_clp = COALESCE(
    p.comision_clp,
    CASE
      WHEN p.tipo_pago = 'orden_cambio' AND oc.monto_clp IS NOT NULL
        THEN GREATEST(0, round(COALESCE(p.monto, 0))::integer - round(oc.monto_clp)::integer)
      ELSE public.comision_servicio_clp(p.monto)
    END
  ),
  comision_cliente_clp = COALESCE(p.comision_cliente_clp, 0),
  neto_profesional_clp = COALESCE(
    p.neto_profesional_clp,
    round(COALESCE(p.monto, 0))::integer - CASE
      WHEN p.tipo_pago = 'orden_cambio' AND oc.monto_clp IS NOT NULL
        THEN GREATEST(0, round(COALESCE(p.monto, 0))::integer - round(oc.monto_clp)::integer)
      ELSE public.comision_servicio_clp(p.monto)
    END
  ),
  version_regla = COALESCE(p.version_regla, 0)
FROM public.trabajos t
LEFT JOIN public.servicios s ON s.id = t.id_servicio
LEFT JOIN public.ordenes_cambio oc ON oc.id_trabajo = t.id
WHERE t.id = p.id_trabajo
  AND (p.comision_clp IS NULL OR p.neto_profesional_clp IS NULL);

-- Backfill históricos en liquidaciones
UPDATE public.liquidaciones l
SET
  bruto_clp = COALESCE(l.bruto_clp, round(COALESCE(p.monto, l.monto_clp, 0))::integer),
  comision_clp = COALESCE(l.comision_clp, p.comision_clp, public.comision_servicio_clp(COALESCE(p.monto, l.monto_clp))),
  neto_clp = COALESCE(
    l.neto_clp,
    p.neto_profesional_clp,
    round(COALESCE(p.monto, l.monto_clp, 0))::integer - COALESCE(p.comision_clp, public.comision_servicio_clp(COALESCE(p.monto, l.monto_clp)))
  )
FROM public.pagos p
WHERE p.id = l.id_pago
  AND (l.bruto_clp IS NULL OR l.comision_clp IS NULL OR l.neto_clp IS NULL);

-- Trigger: poblar snapshot al insertar pago y congelarlo una vez retenido/liberado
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
      v_regla := public.regla_comision_vigente(NEW.id_categoria, 'orden_cambio', now());
      NEW.tasa_comision_bps := COALESCE(NEW.tasa_comision_bps, COALESCE(v_regla.tasa_cliente_bps, 350));
      NEW.comision_cliente_clp := COALESCE(NEW.comision_cliente_clp, public.comision_orden_cambio_clp(v_bruto));
      NEW.comision_clp := COALESCE(NEW.comision_clp, 0);
      NEW.neto_profesional_clp := COALESCE(NEW.neto_profesional_clp, GREATEST(0, v_bruto - NEW.comision_cliente_clp));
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

DROP TRIGGER IF EXISTS pagos_snapshot_comision_trg ON public.pagos;
CREATE TRIGGER pagos_snapshot_comision_trg
  BEFORE INSERT OR UPDATE ON public.pagos
  FOR EACH ROW
  EXECUTE FUNCTION public.poblar_y_congelar_snapshot_pago();

-- Actualizar vista cobros_profesional para leer snapshot primero
CREATE OR REPLACE VIEW public.cobros_profesional
WITH (security_invoker = true)
AS
SELECT
  p.id AS id_pago,
  p.id_trabajo,
  t.id_trabajador,
  p.tipo_pago,
  p.estado AS estado_pago,
  COALESCE(l.bruto_clp, round(COALESCE(p.monto, 0))::integer) AS bruto_clp,
  COALESCE(
    l.comision_clp,
    p.comision_clp,
    CASE
      WHEN p.tipo_pago = 'orden_cambio' AND oc.monto_clp IS NOT NULL
        THEN GREATEST(0, round(COALESCE(p.monto, 0))::integer - round(oc.monto_clp)::integer)
      ELSE public.comision_servicio_clp(p.monto, COALESCE(p.id_categoria, s.categoria))
    END
  ) AS comision_clp,
  COALESCE(
    l.neto_clp,
    p.neto_profesional_clp,
    round(COALESCE(p.monto, 0))::integer - COALESCE(
      p.comision_clp,
      CASE
        WHEN p.tipo_pago = 'orden_cambio' AND oc.monto_clp IS NOT NULL
          THEN GREATEST(0, round(COALESCE(p.monto, 0))::integer - round(oc.monto_clp)::integer)
        ELSE public.comision_servicio_clp(p.monto, COALESCE(p.id_categoria, s.categoria))
      END
    )
  ) AS neto_clp,
  l.estado_transferencia,
  l.referencia_transferencia,
  l.creado_en AS liquidado_en,
  p.liberado_en,
  p.creado_en
FROM public.pagos p
JOIN public.trabajos t ON t.id = p.id_trabajo
LEFT JOIN public.servicios s ON s.id = t.id_servicio
LEFT JOIN public.ordenes_cambio oc
  ON p.tipo_pago = 'orden_cambio' AND oc.id::text = p.id_orden_cambio::text
LEFT JOIN LATERAL (
  SELECT x.estado_transferencia, x.referencia_transferencia, x.creado_en,
         x.bruto_clp, x.comision_clp, x.neto_clp
  FROM public.liquidaciones x
  WHERE x.id_pago = p.id
  ORDER BY x.creado_en DESC
  LIMIT 1
) l ON true;

REVOKE ALL ON public.cobros_profesional FROM anon, public;
GRANT SELECT ON public.cobros_profesional TO authenticated, service_role;

-- Actualizar resumen_cobro_trabajo para usar snapshot / regla por rubro con traslado 0% comisión
CREATE OR REPLACE FUNCTION public.resumen_cobro_trabajo(p_id_trabajo text)
RETURNS TABLE (
  total_clp integer,
  tarifa_clp integer,
  traslado_clp integer,
  comision_clp integer,
  neto_clp integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_job public.trabajos;
  v_worker public.trabajadores%ROWTYPE;
  v_cat text;
  v_pago public.pagos%ROWTYPE;
  v_total integer;
  v_traslado integer := 0;
  v_tarifa integer;
  v_fee integer;
  v_neto integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'no autenticado';
  END IF;

  SELECT * INTO v_job
  FROM public.trabajos
  WHERE id::text = p_id_trabajo;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Trabajo no encontrado';
  END IF;

  IF v_job.id_usuario::text <> auth.uid()::text
     AND v_job.id_trabajador::text IS DISTINCT FROM auth.uid()::text
     AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'No puedes ver el cobro de este trabajo';
  END IF;

  SELECT * INTO v_pago
  FROM public.pagos p
  WHERE p.id_trabajo = v_job.id
    AND p.tipo_pago = 'principal'
    AND p.estado IN ('autorizado', 'retenido', 'liberado')
  ORDER BY p.creado_en DESC
  LIMIT 1;

  IF FOUND AND v_pago.comision_clp IS NOT NULL AND v_pago.neto_profesional_clp IS NOT NULL THEN
    v_total := round(COALESCE(v_pago.monto, 0))::integer;
    v_traslado := COALESCE(v_pago.monto_traslado_clp, 0);
    v_tarifa := GREATEST(v_total - v_traslado - COALESCE(v_pago.comision_cliente_clp, 0), 0);
    RETURN QUERY SELECT v_total, v_tarifa, v_traslado, v_pago.comision_clp, v_pago.neto_profesional_clp;
    RETURN;
  END IF;

  SELECT s.categoria INTO v_cat FROM public.servicios s WHERE s.id = v_job.id_servicio;
  v_total := round(public.monto_esperado_trabajo(v_job))::integer;

  IF v_job.id_cotizacion_seleccionada IS NULL
     AND COALESCE(v_job.modalidad_cobro, '') NOT IN ('cotizacion_abierta', 'cotizacion')
     AND v_job.id_trabajador IS NOT NULL THEN
    SELECT * INTO v_worker
    FROM public.trabajadores
    WHERE id_usuario::text = v_job.id_trabajador::text;
    IF FOUND THEN
      v_traslado := COALESCE(public.recargo_traslado_clp(
        v_worker.latitud_base,
        v_worker.longitud_base,
        v_job.latitud,
        v_job.longitud,
        v_worker.radio_servicio_km
      ), 0);
    END IF;
  END IF;

  v_tarifa := GREATEST(v_total - v_traslado, 0);
  -- Traslado tiene 0% comisión profesional: solo se calcula comisión sobre v_tarifa
  v_fee := public.comision_servicio_clp(v_tarifa, v_cat);
  v_neto := (v_tarifa - v_fee) + v_traslado;

  RETURN QUERY
  SELECT v_total, v_tarifa, v_traslado, v_fee, v_neto;
END;
$$;

REVOKE ALL ON FUNCTION public.resumen_cobro_trabajo(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resumen_cobro_trabajo(text) TO authenticated, service_role;

-- Actualizar registrar_transferencia_profesional para copiar snapshot a liquidaciones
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
    IF EXISTS (
      SELECT 1
      FROM public.trabajadores tr
      JOIN public.cuentas_bancarias cb ON cb.id_usuario = tr.id_usuario
      WHERE tr.id_usuario = v_job.id_trabajador::uuid
        AND tr.rut_profesional IS NOT NULL
        AND upper(regexp_replace(tr.rut_profesional, '[^0-9kK]', '', 'g'))
            IS DISTINCT FROM upper(regexp_replace(cb.rut_titular, '[^0-9kK]', '', 'g'))
    ) THEN
      RAISE EXCEPTION 'El RUT del titular de la cuenta bancaria no coincide con el RUT verificado del profesional';
    END IF;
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

-- 4) Política de cancelación escalonada server-side (Operaciones + P1-04 Seguridad)
CREATE OR REPLACE FUNCTION public.calcular_politica_cancelacion(
  p_estado_trabajo text,
  p_actor text,
  p_horas_anticipacion numeric,
  p_monto_total_clp integer,
  p_tarifa_cliente_clp integer DEFAULT 0,
  p_traslado_clp integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
PARALLEL SAFE
SET search_path = ''
AS $$
DECLARE
  v_estado text := lower(btrim(COALESCE(p_estado_trabajo, '')));
  v_actor text := lower(btrim(COALESCE(p_actor, 'cliente')));
  v_total integer := GREATEST(COALESCE(p_monto_total_clp, 0), 0);
  v_tarifa_cli integer := GREATEST(COALESCE(p_tarifa_cliente_clp, 0), 0);
  v_traslado integer := GREATEST(COALESCE(p_traslado_clp, 0), 0);
  v_retencion integer := 0;
  v_comp_pro integer := 0;
  v_reembolso integer := v_total;
BEGIN
  IF v_estado IN ('en_curso', 'pausado_orden_cambio', 'esperando_aprobacion_cliente') AND v_actor <> 'admin' THEN
    RETURN jsonb_build_object(
      'permitido_auto', false,
      'requiere_disputa', true,
      'reembolso_cliente_clp', 0,
      'compensacion_profesional_clp', 0,
      'retencion_plataforma_clp', 0,
      'motivo', 'Trabajo en curso: el reembolso solo procede mediante disputa revisada.'
    );
  END IF;

  IF v_actor IN ('trabajador', 'profesional', 'admin') THEN
    RETURN jsonb_build_object(
      'permitido_auto', true,
      'requiere_disputa', false,
      'reembolso_cliente_clp', v_total,
      'compensacion_profesional_clp', 0,
      'retencion_plataforma_clp', 0,
      'penalizar_profesional', (v_actor IN ('trabajador', 'profesional') AND COALESCE(p_horas_anticipacion, 0) < 12),
      'motivo', 'Cancelación iniciada por el profesional o administración: reembolso 100% al cliente.'
    );
  END IF;

  IF v_estado = 'en_camino' OR (p_horas_anticipacion IS NOT NULL AND p_horas_anticipacion < 2) THEN
    v_comp_pro := LEAST(
      v_total,
      GREATEST(v_traslado + 5000, LEAST(15000, ((v_total::bigint * 25 + 50) / 100)::integer))
    );
    v_reembolso := GREATEST(0, v_total - v_comp_pro);
    RETURN jsonb_build_object(
      'permitido_auto', true,
      'requiere_disputa', false,
      'reembolso_cliente_clp', v_reembolso,
      'compensacion_profesional_clp', v_comp_pro,
      'retencion_plataforma_clp', 0,
      'motivo', 'Cancelación tardía (< 2 h o profesional en camino): compensación al profesional.'
    );
  END IF;

  IF p_horas_anticipacion IS NOT NULL AND p_horas_anticipacion <= 24 AND v_estado = 'aceptado' THEN
    v_retencion := LEAST(v_total, GREATEST(v_tarifa_cli, 2000));
    v_reembolso := GREATEST(0, v_total - v_retencion);
    RETURN jsonb_build_object(
      'permitido_auto', true,
      'requiere_disputa', false,
      'reembolso_cliente_clp', v_reembolso,
      'compensacion_profesional_clp', 0,
      'retencion_plataforma_clp', v_retencion,
      'motivo', 'Cancelación entre 2 h y 24 h con agenda confirmada: retención de gestión/pasarela.'
    );
  END IF;

  RETURN jsonb_build_object(
    'permitido_auto', true,
    'requiere_disputa', false,
    'reembolso_cliente_clp', v_total,
    'compensacion_profesional_clp', 0,
    'retencion_plataforma_clp', 0,
    'motivo', 'Cancelación con anticipación suficiente: reembolso 100%.'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.calcular_politica_cancelacion(text, text, numeric, integer, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.calcular_politica_cancelacion(text, text, numeric, integer, integer, integer) TO authenticated, service_role;

-- 5) Tabla politica_comercial (Operaciones + plazos Legal: 120 h / 5 días corridos, recordatorios 24/72/96 h, garantía 30 días hábiles)
CREATE TABLE IF NOT EXISTS public.politica_comercial (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  version text NOT NULL DEFAULT '1.0.0',
  orden_cambio_cliente_pct numeric(5, 2) NOT NULL DEFAULT 3.50 CHECK (orden_cambio_cliente_pct >= 0 AND orden_cambio_cliente_pct <= 15),
  orden_cambio_cliente_minimo_clp integer NOT NULL DEFAULT 500 CHECK (orden_cambio_cliente_minimo_clp >= 0),
  orden_cambio_profesional_aplica_pct_rubro boolean NOT NULL DEFAULT true,
  traslado_comision_profesional_pct numeric(5, 2) NOT NULL DEFAULT 0 CHECK (traslado_comision_profesional_pct = 0),
  traslado_tarifa_km_clp integer NOT NULL DEFAULT 1200 CHECK (traslado_tarifa_km_clp >= 0),
  traslado_minimo_clp integer NOT NULL DEFAULT 3000 CHECK (traslado_minimo_clp >= 0),
  traslado_maximo_clp integer NOT NULL DEFAULT 18000 CHECK (traslado_maximo_clp >= traslado_minimo_clp),
  traslado_tope_km integer NOT NULL DEFAULT 30 CHECK (traslado_tope_km > 0),
  cancel_cliente_libre_horas integer NOT NULL DEFAULT 24 CHECK (cancel_cliente_libre_horas > 0),
  cancel_cliente_tardia_horas integer NOT NULL DEFAULT 2 CHECK (cancel_cliente_tardia_horas >= 0),
  cancel_cliente_retencion_minima_clp integer NOT NULL DEFAULT 2000 CHECK (cancel_cliente_retencion_minima_clp >= 0),
  compensacion_tardia_extra_traslado_clp integer NOT NULL DEFAULT 5000 CHECK (compensacion_tardia_extra_traslado_clp >= 0),
  compensacion_tardia_pct_sin_traslado numeric(5, 2) NOT NULL DEFAULT 25.00 CHECK (compensacion_tardia_pct_sin_traslado >= 0 AND compensacion_tardia_pct_sin_traslado <= 100),
  compensacion_tardia_tope_sin_traslado_clp integer NOT NULL DEFAULT 15000 CHECK (compensacion_tardia_tope_sin_traslado_clp >= 0),
  cancel_profesional_tardia_horas integer NOT NULL DEFAULT 12 CHECK (cancel_profesional_tardia_horas >= 0),
  -- PREVALECE Legal (art. 3° letra a Ley 19.496): liberación administrativa a los 5 días corridos (120 h) con recordatorios 24/72/96 h
  escrow_conformidad_auto_horas integer NOT NULL DEFAULT 120 CHECK (escrow_conformidad_auto_horas BETWEEN 24 AND 168),
  escrow_recordatorios_horas integer[] NOT NULL DEFAULT ARRAY[24, 72, 96],
  garantia_legal_dias_habiles integer NOT NULL DEFAULT 30 CHECK (garantia_legal_dias_habiles >= 30),
  payout_horas_habiles_post_liberacion_min integer NOT NULL DEFAULT 48 CHECK (payout_horas_habiles_post_liberacion_min >= 0),
  payout_exige_rut_titular_igual_verificado boolean NOT NULL DEFAULT true,
  actualizado_en timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT politica_comercial_ventanas_chk CHECK (cancel_cliente_libre_horas > cancel_cliente_tardia_horas)
);

ALTER TABLE public.politica_comercial ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS politica_comercial_select ON public.politica_comercial;
CREATE POLICY politica_comercial_select ON public.politica_comercial FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS politica_comercial_admin_all ON public.politica_comercial;
CREATE POLICY politica_comercial_admin_all ON public.politica_comercial FOR ALL TO authenticated
  USING ((SELECT public.is_admin())) WITH CHECK ((SELECT public.is_admin()));
REVOKE ALL ON public.politica_comercial FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.politica_comercial TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.politica_comercial TO authenticated;
GRANT ALL ON public.politica_comercial TO service_role;

INSERT INTO public.politica_comercial (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- 6) Tarifa cliente + comisión profesional en orden de cambio respetando tope combinado del trabajo
CREATE OR REPLACE FUNCTION public.tarifa_cliente_orden_cambio_clp(
  p_categoria text,
  p_monto_orden integer,
  p_tarifas_cliente_previas_clp integer DEFAULT 0
) RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_regla public.reglas_comision;
  v_raw integer;
  v_restante integer;
BEGIN
  IF COALESCE(p_monto_orden, 0) <= 0 THEN
    RETURN 0;
  END IF;
  v_regla := public.regla_comision_vigente(p_categoria, 'servicio', now());
  v_raw := public.calcular_comision_clp(p_monto_orden, 350, 500, NULL);
  IF v_regla.tope_cliente_clp IS NULL THEN
    RETURN v_raw;
  END IF;
  v_restante := GREATEST(0, v_regla.tope_cliente_clp - GREATEST(COALESCE(p_tarifas_cliente_previas_clp, 0), 0));
  RETURN LEAST(v_raw, v_restante);
END;
$$;

CREATE OR REPLACE FUNCTION public.comision_profesional_orden_cambio_clp(
  p_categoria text,
  p_monto_orden integer,
  p_comisiones_pro_previas_clp integer DEFAULT 0
) RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_regla public.reglas_comision;
  v_raw integer;
  v_restante integer;
BEGIN
  IF COALESCE(p_monto_orden, 0) <= 0 THEN
    RETURN 0;
  END IF;
  v_regla := public.regla_comision_vigente(p_categoria, 'servicio', now());
  v_raw := public.calcular_comision_clp(p_monto_orden, COALESCE(v_regla.tasa_profesional_bps, 500), 0, NULL);
  IF v_regla.tope_profesional_clp IS NULL THEN
    RETURN LEAST(p_monto_orden, v_raw);
  END IF;
  v_restante := GREATEST(0, v_regla.tope_profesional_clp - GREATEST(COALESCE(p_comisiones_pro_previas_clp, 0), 0));
  RETURN LEAST(p_monto_orden, v_raw, v_restante);
END;
$$;

REVOKE ALL ON FUNCTION public.tarifa_cliente_orden_cambio_clp(text, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.tarifa_cliente_orden_cambio_clp(text, integer, integer) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.comision_profesional_orden_cambio_clp(text, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.comision_profesional_orden_cambio_clp(text, integer, integer) TO authenticated, service_role;

-- N-02: registrar el monto neto devuelto y la retención por cancelación.
-- pagos.monto conserva el importe original cobrado.
ALTER TABLE public.pagos
  ADD COLUMN IF NOT EXISTS monto_reembolsado_clp integer NULL,
  ADD COLUMN IF NOT EXISTS monto_retenido_cancelacion_clp integer NULL,
  ADD COLUMN IF NOT EXISTS compensacion_cancelacion_clp integer NULL;

ALTER TABLE public.pagos
  DROP CONSTRAINT IF EXISTS pagos_montos_reembolso_chk;
ALTER TABLE public.pagos
  ADD CONSTRAINT pagos_montos_reembolso_chk CHECK (
    (monto_reembolsado_clp IS NULL OR (monto_reembolsado_clp > 0 AND monto_reembolsado_clp <= monto))
    AND (monto_retenido_cancelacion_clp IS NULL OR monto_retenido_cancelacion_clp >= 0)
    AND (compensacion_cancelacion_clp IS NULL OR compensacion_cancelacion_clp >= 0)
  );

-- Fija de forma atómica el plan de reembolso de todos los cobros antes de llamar a Transbank.
-- Un reintento reutiliza el plan guardado.
CREATE OR REPLACE FUNCTION public.fijar_plan_reembolso_cancelacion(
  p_id_trabajo text,
  p_plan jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pago public.pagos;
  v_item jsonb;
  v_count integer;
  v_saved integer;
  v_refund integer;
  v_retained integer;
  v_comp integer;
BEGIN
  IF COALESCE(auth.role(), '') <> 'service_role' THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  PERFORM 1 FROM public.trabajos WHERE id::text = p_id_trabajo FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Trabajo no encontrado';
  END IF;

  PERFORM 1 FROM public.pagos
  WHERE id_trabajo::text = p_id_trabajo
    AND tipo_pago IN ('principal', 'orden_cambio', 'horas_extra')
    AND estado IN ('autorizado', 'retenido')
  FOR UPDATE;

  SELECT count(*), count(*) FILTER (WHERE monto_retenido_cancelacion_clp IS NOT NULL)
    INTO v_count, v_saved
  FROM public.pagos
  WHERE id_trabajo::text = p_id_trabajo
    AND tipo_pago IN ('principal', 'orden_cambio', 'horas_extra')
    AND estado IN ('autorizado', 'retenido');

  IF v_saved > 0 THEN
    IF v_saved <> v_count THEN
      RAISE EXCEPTION 'El plan de reembolso no coincide con los cobros pendientes';
    END IF;
  ELSE
    IF p_plan IS NULL OR jsonb_typeof(p_plan) <> 'array' OR jsonb_array_length(p_plan) <> v_count OR v_count = 0 THEN
      RAISE EXCEPTION 'El plan de reembolso no coincide con los cobros pendientes';
    END IF;

    FOR v_item IN SELECT value FROM jsonb_array_elements(p_plan)
    LOOP
      SELECT * INTO v_pago
      FROM public.pagos
      WHERE id::text = v_item ->> 'id'
        AND id_trabajo::text = p_id_trabajo
        AND tipo_pago IN ('principal', 'orden_cambio', 'horas_extra')
        AND estado IN ('autorizado', 'retenido');
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Cobro no encontrado en el plan de reembolso';
      END IF;
      IF v_pago.monto_retenido_cancelacion_clp IS NOT NULL THEN
        RAISE EXCEPTION 'Cobro duplicado en el plan de reembolso';
      END IF;

      v_refund := (v_item ->> 'reembolso')::integer;
      v_retained := (v_item ->> 'retenido')::integer;
      v_comp := (v_item ->> 'compensacion')::integer;
      IF v_refund IS NULL OR v_retained IS NULL OR v_comp IS NULL
         OR v_refund <= 0 OR v_retained < 0 OR v_comp < 0 OR v_comp > v_retained
         OR (v_item ->> 'monto')::numeric IS DISTINCT FROM v_pago.monto::numeric
         OR v_refund + v_retained <> round(v_pago.monto::numeric) THEN
        RAISE EXCEPTION 'Monto de reembolso inválido';
      END IF;

      -- Compatibilidad: un reembolso anterior ya solicitado sin detalle fue por el total.
      IF v_pago.reembolso_solicitado_en IS NOT NULL AND v_pago.monto_reembolsado_clp IS NULL THEN
        RAISE EXCEPTION 'Existe un reembolso anterior pendiente de registrar; requiere revisión';
      END IF;

      UPDATE public.pagos
      SET monto_reembolsado_clp = v_refund,
          monto_retenido_cancelacion_clp = v_retained,
          compensacion_cancelacion_clp = v_comp
      WHERE id = v_pago.id;
    END LOOP;
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id', p.id,
      'reembolso', p.monto_reembolsado_clp,
      'retenido', p.monto_retenido_cancelacion_clp,
      'compensacion', p.compensacion_cancelacion_clp
    ) ORDER BY p.creado_en, p.id), '[]'::jsonb)
    FROM public.pagos p
    WHERE p.id_trabajo::text = p_id_trabajo
      AND p.tipo_pago IN ('principal', 'orden_cambio', 'horas_extra')
      AND p.estado IN ('autorizado', 'retenido')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.fijar_plan_reembolso_cancelacion(text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fijar_plan_reembolso_cancelacion(text, jsonb) TO service_role;

COMMIT;
