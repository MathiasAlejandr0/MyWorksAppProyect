-- Sprint P0 Arquitectura:
-- 1. Cerrar bypass de escrow en invitaciones por tarifa (worker_tier_invitation) dentro de transicionar_trabajo.
-- 2. Revocar escritura directa por RLS sobre ordenes_cambio y crear RPC crear_orden_cambio (SECURITY DEFINER).
-- 3. Normalizar los 12 rubros en categorias_servicio, limpiar 'general' en trabajadores.categoria_servicio y agregar FK.
-- 4. Asegurar app_config.demo_modo = '0' fuera de entornos demo.

BEGIN;

-- 1) Endurecer transicionar_trabajo para exigir pago retenido también en worker_tier_invitation
CREATE OR REPLACE FUNCTION public.transicionar_trabajo(
  p_trabajo_id text,
  p_nuevo_estado text,
  p_pin text DEFAULT NULL::text
)
RETURNS public.trabajos
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_row public.trabajos;
  v_mode text;
  v_is_tier_invitation boolean := false;
  v_disputa boolean;
  v_admin boolean;
  v_es_cliente boolean;
  v_es_pro boolean;
  v_retenido boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'no autenticado';
  END IF;

  SELECT * INTO v_row
  FROM public.trabajos
  WHERE id::text = p_trabajo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'trabajo no encontrado';
  END IF;

  v_admin := public.is_admin();
  v_es_cliente := v_row.id_usuario::text = auth.uid()::text;
  v_es_pro := v_row.id_trabajador IS NOT NULL
    AND v_row.id_trabajador::text = auth.uid()::text;

  IF NOT (v_admin OR v_es_cliente OR v_es_pro) THEN
    RAISE EXCEPTION 'no autorizado';
  END IF;

  v_disputa := EXISTS (
    SELECT 1
    FROM public.disputas d
    WHERE d.id_trabajo::text = v_row.id::text
      AND public.disputa_esta_activa(d.estado)
  );

  IF v_disputa AND NOT v_admin AND NOT (p_nuevo_estado = 'cancelado' AND v_es_cliente) THEN
    RAISE EXCEPTION 'hay una disputa abierta; solo atencion al cliente puede continuar';
  END IF;

  IF NOT v_admin AND p_nuevo_estado = 'completado' THEN
    RAISE EXCEPTION 'recibe conforme el trabajo para liberar el pago';
  END IF;

  v_retenido := EXISTS (
    SELECT 1
    FROM public.pagos p
    WHERE p.id_trabajo::text = v_row.id::text
      AND p.tipo_pago = 'principal'
      AND p.estado IN ('retenido', 'autorizado')
  );

  IF p_nuevo_estado = 'cancelado' AND v_retenido THEN
    RAISE EXCEPTION 'devuelve el pago a la tarjeta antes de cancelar';
  END IF;

  v_mode := COALESCE(v_row.modalidad_cobro::text, 'legado');
  BEGIN
    v_is_tier_invitation := COALESCE(v_row.metadatos_servicio::jsonb ->> 'request_type', '') = 'worker_tier_invitation';
  EXCEPTION WHEN others THEN
    v_is_tier_invitation := false;
  END;

  IF NOT v_admin THEN
    IF NOT public.transicion_trabajo_permitida(
      v_row.estado::text,
      p_nuevo_estado::text,
      CASE WHEN v_is_tier_invitation AND v_mode = 'legado' THEN 'precio_fijo' ELSE v_mode END
    ) THEN
      RAISE EXCEPTION 'transicion no permitida: % -> %', v_row.estado, p_nuevo_estado;
    END IF;

    IF p_nuevo_estado IN (
         'aceptado', 'en_camino', 'esperando_aprobacion_cliente',
         'pausado_orden_cambio', 'no_asistio'
       ) AND NOT v_es_pro THEN
      RAISE EXCEPTION 'solo el profesional del trabajo puede pasar a %', p_nuevo_estado;
    END IF;

    IF p_nuevo_estado = 'en_curso'
       AND NOT v_es_pro
       AND NOT (v_es_cliente AND v_row.estado = 'pausado_orden_cambio') THEN
      RAISE EXCEPTION 'solo el profesional del trabajo puede pasar a en_curso';
    END IF;

    IF p_nuevo_estado IN ('cotizacion_seleccionada', 'esperando_pago')
       AND NOT v_es_cliente THEN
      RAISE EXCEPTION 'solo el cliente del trabajo puede pasar a %', p_nuevo_estado;
    END IF;

    IF p_nuevo_estado = 'no_asistio' AND v_retenido THEN
      RAISE EXCEPTION 'hay un pago retenido; abre una disputa para cerrar por inasistencia';
    END IF;

    IF (v_mode <> 'legado' OR v_is_tier_invitation)
       AND (
         p_nuevo_estado IN ('aceptado', 'en_curso', 'completado')
         OR (
           v_row.estado = 'esperando_pago'
           AND p_nuevo_estado = 'pendiente'
         )
       )
       AND NOT v_retenido THEN
      RAISE EXCEPTION 'se requiere un pago en garantia antes de %', p_nuevo_estado;
    END IF;
  END IF;

  IF p_nuevo_estado = 'en_curso'
     AND v_row.estado IN ('aceptado', 'en_camino')
     AND NOT v_admin THEN
    IF NOT v_es_pro THEN
      RAISE EXCEPTION 'solo el profesional del trabajo puede pasar a en_curso';
    END IF;
    IF NOT EXISTS (
      SELECT 1
      FROM public.bloqueos_pin_inicio b
      WHERE b.id_trabajo = v_row.id::text
        AND b.pin_ok_hasta IS NOT NULL
        AND b.pin_ok_hasta > now()
        AND b.pin_ok_usuario = auth.uid()
    ) THEN
      RAISE EXCEPTION 'Ingresa el PIN de 4 dígitos que te muestra el cliente.';
    END IF;
    UPDATE public.bloqueos_pin_inicio
    SET pin_ok_hasta = NULL, pin_ok_usuario = NULL, actualizado_en = now()
    WHERE id_trabajo = v_row.id::text;
  END IF;

  IF p_nuevo_estado = 'en_curso' THEN
    PERFORM set_config('mwa.pin_inicio_ok', '1', true);
  END IF;

  UPDATE public.trabajos
  SET
    estado = p_nuevo_estado,
    actualizado_en = to_char(now() AT TIME ZONE 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.US')
  WHERE id::text = p_trabajo_id
  RETURNING * INTO v_row;

  IF p_nuevo_estado = 'cancelado' AND v_disputa THEN
    UPDATE public.disputas
    SET estado = 'resuelta',
        resolucion = 'La solicitud se canceló',
        actualizado_en = now()
    WHERE id_trabajo::text = p_trabajo_id
      AND public.disputa_esta_activa(estado);
  END IF;

  RETURN v_row;
END;
$function$;

REVOKE ALL ON FUNCTION public.transicionar_trabajo(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transicionar_trabajo(text, text, text) TO authenticated, service_role;

-- 2) Revocar escritura directa sobre ordenes_cambio y crear RPC crear_orden_cambio
DROP POLICY IF EXISTS ordenes_cambio_all ON public.ordenes_cambio;
DROP POLICY IF EXISTS ordenes_cambio_select ON public.ordenes_cambio;

CREATE POLICY ordenes_cambio_select ON public.ordenes_cambio
  FOR SELECT TO authenticated
  USING ((SELECT public.is_admin()) OR public.es_parte_trabajo(id_trabajo));

REVOKE INSERT, UPDATE, DELETE ON public.ordenes_cambio FROM anon, authenticated;
GRANT SELECT ON public.ordenes_cambio TO authenticated;

CREATE OR REPLACE FUNCTION public.crear_orden_cambio(
  p_id text,
  p_id_trabajo text,
  p_tipo text,
  p_titulo text,
  p_descripcion text,
  p_monto_clp integer
)
RETURNS public.ordenes_cambio
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_job public.trabajos;
  v_order public.ordenes_cambio;
  v_ahora text := to_char(clock_timestamp() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"');
  v_id text := COALESCE(NULLIF(btrim(p_id), ''), gen_random_uuid()::text);
  v_tipo text := COALESCE(NULLIF(btrim(p_tipo), ''), 'extra_work');
  v_titulo text := btrim(COALESCE(p_titulo, ''));
  v_desc text := btrim(COALESCE(p_descripcion, ''));
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'no autenticado';
  END IF;

  -- Valores documentados en docs/ARQUITECTURA_MODALIDADES_COBRO.md.
  IF v_tipo NOT IN ('extra_work', 'materials', 'overtime', 'hidden_damage') THEN
    RAISE EXCEPTION 'Tipo de orden de cambio no permitido';
  END IF;

  IF length(v_titulo) < 3 THEN
    RAISE EXCEPTION 'El título del cobro adicional debe tener al menos 3 caracteres';
  END IF;

  IF p_monto_clp IS NULL OR p_monto_clp < 1000 OR p_monto_clp > 5000000 THEN
    RAISE EXCEPTION 'Monto de orden de cambio fuera de rango permitido ($1.000 - $5.000.000 CLP)';
  END IF;

  SELECT * INTO v_job
  FROM public.trabajos
  WHERE id::text = p_id_trabajo
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Trabajo no encontrado';
  END IF;

  IF v_job.id_trabajador IS DISTINCT FROM v_uid AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Solo el profesional asignado puede solicitar cobros adicionales';
  END IF;

  IF v_job.id_trabajador IS NULL THEN
    RAISE EXCEPTION 'El trabajo no tiene un profesional asignado';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.disputas d
    WHERE d.id_trabajo::text = v_job.id::text
      AND public.disputa_esta_activa(d.estado)
  ) THEN
    RAISE EXCEPTION 'Hay una disputa abierta; no se pueden solicitar cobros adicionales';
  END IF;

  IF v_job.estado IS DISTINCT FROM 'en_curso' THEN
    RAISE EXCEPTION 'Solo se pueden solicitar cobros adicionales con el trabajo en curso';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.ordenes_cambio oc
    WHERE oc.id_trabajo::text = v_job.id::text
      AND oc.estado = 'pendiente_cliente'
  ) THEN
    RAISE EXCEPTION 'Ya existe una orden de cambio pendiente de aprobación';
  END IF;

  INSERT INTO public.ordenes_cambio (
    id, id_trabajo, id_trabajador, tipo, titulo, descripcion, monto_clp, estado, creado_en
  ) VALUES (
    v_id, v_job.id, v_job.id_trabajador, v_tipo, v_titulo, v_desc, p_monto_clp, 'pendiente_cliente', v_ahora
  )
  RETURNING * INTO v_order;

  PERFORM set_config('mwa.rpc_trabajo', '1', true);
  UPDATE public.trabajos
  SET estado = 'pausado_orden_cambio', actualizado_en = v_ahora
  WHERE id = v_job.id;

  RETURN v_order;
END;
$$;

REVOKE ALL ON FUNCTION public.crear_orden_cambio(text, text, text, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.crear_orden_cambio(text, text, text, text, text, integer) TO authenticated, service_role;

-- 3) Asegurar los 12 rubros canónicos en categorias_servicio + FK en trabajadores.categoria_servicio
ALTER TABLE public.categorias_servicio
  ADD COLUMN IF NOT EXISTS orden integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS profesion text;

INSERT INTO public.categorias_servicio (id, nombre, orden, profesion, activa)
VALUES
  ('ensamblaje', 'Armado', 1, 'Armador', true),
  ('electricidad', 'Electricidad', 2, 'Electricista', true),
  ('plomeria', 'Plomería', 3, 'Plomero', true),
  ('gasfiteria', 'Gasfitería', 4, 'Gasfíter SEC', true),
  ('limpieza', 'Limpieza', 5, 'Limpieza', true),
  ('pintura', 'Pintura', 6, 'Pintor', true),
  ('jardineria', 'Jardinería', 7, 'Jardinero', true),
  ('cerrajeria', 'Cerrajería', 8, 'Cerrajero', true),
  ('construccion', 'Construcción', 9, 'Constructor', true),
  ('soporte_tecnico', 'Soporte técnico', 10, 'Técnico TI', true),
  ('mudanza', 'Mudanza', 11, 'Mudanza', true),
  ('climatizacion', 'Climatización', 12, 'Técnico Climatización', true)
ON CONFLICT (id) DO UPDATE SET
  nombre = EXCLUDED.nombre,
  orden = EXCLUDED.orden,
  profesion = EXCLUDED.profesion,
  activa = true;

-- Migrar cualquier valor legacy/inválido ('general', 'montaje', 'support_it') antes de agregar FK
UPDATE public.trabajadores
SET categoria_servicio = CASE lower(btrim(COALESCE(categoria_servicio, '')))
  WHEN 'montaje' THEN 'ensamblaje'
  WHEN 'support_it' THEN 'soporte_tecnico'
  WHEN 'general' THEN 'ensamblaje'
  WHEN '' THEN NULL
  ELSE lower(btrim(categoria_servicio))
END
WHERE categoria_servicio IS NOT NULL
  AND lower(btrim(categoria_servicio)) NOT IN (SELECT id FROM public.categorias_servicio);

UPDATE public.trabajadores
SET categoria_servicio = 'ensamblaje'
WHERE categoria_servicio IS NOT NULL
  AND categoria_servicio NOT IN (SELECT id FROM public.categorias_servicio);

ALTER TABLE public.trabajadores
  DROP CONSTRAINT IF EXISTS trabajadores_categoria_servicio_fkey;

ALTER TABLE public.trabajadores
  ADD CONSTRAINT trabajadores_categoria_servicio_fkey
  FOREIGN KEY (categoria_servicio) REFERENCES public.categorias_servicio (id) ON UPDATE CASCADE;

-- 4) Forzar demo_modo = '0' por defecto fuera de entornos demo explícitos
INSERT INTO public.app_config (clave, valor)
VALUES ('demo_modo', '0')
ON CONFLICT (clave) DO UPDATE SET valor = '0';

COMMIT;
