-- Sprint P1 Motor Legal Fail-Closed (12 rubros) + Validación RUT Chileno Módulo 11.
-- Normativa: D.S. 8/2019 & SEC (electricidad/gasfitería), Ley 20.227 (mudanza),
-- protocolo propiedad/posesión (cerrajería), límite obra menor no estructural (construcción).

BEGIN;

-- 1) Función SQL canónica de validación RUT chileno módulo 11
CREATE OR REPLACE FUNCTION public.rut_chileno_valido(p_rut text)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
PARALLEL SAFE
SET search_path = ''
AS $$
DECLARE
  v_clean text;
  v_body text;
  v_dv text;
  v_sum integer := 0;
  v_mul integer := 2;
  v_i integer;
  v_rem integer;
  v_expected text;
BEGIN
  IF p_rut IS NULL THEN
    RETURN false;
  END IF;

  v_clean := upper(regexp_replace(btrim(p_rut), '[^0-9kK]', '', 'g'));
  IF length(v_clean) < 2 OR length(v_clean) > 9 THEN
    RETURN false;
  END IF;

  v_body := substr(v_clean, 1, length(v_clean) - 1);
  v_dv := substr(v_clean, length(v_clean), 1);

  IF v_body !~ '^[0-9]+$' OR v_body::bigint < 100000 THEN
    RETURN false;
  END IF;

  FOR v_i IN REVERSE length(v_body)..1 LOOP
    v_sum := v_sum + (substr(v_body, v_i, 1)::integer * v_mul);
    v_mul := CASE WHEN v_mul = 7 THEN 2 ELSE v_mul + 1 END;
  END LOOP;

  v_rem := 11 - (v_sum % 11);
  v_expected := CASE
    WHEN v_rem = 11 THEN '0'
    WHEN v_rem = 10 THEN 'K'
    ELSE v_rem::text
  END;

  RETURN v_dv = v_expected;
END;
$$;

REVOKE ALL ON FUNCTION public.rut_chileno_valido(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rut_chileno_valido(text) TO anon, authenticated, service_role;

-- Agregar CHECK constraint NOT VALID para proteger toda alta/edición futura sin romper datos históricos
ALTER TABLE public.cuentas_bancarias
  DROP CONSTRAINT IF EXISTS cuentas_bancarias_rut_titular_valido_chk;

ALTER TABLE public.cuentas_bancarias
  ADD CONSTRAINT cuentas_bancarias_rut_titular_valido_chk
  CHECK (public.rut_chileno_valido(rut_titular)) NOT VALID;

-- 2) Tabla reglas_legales_rubro para los 12 rubros (fail-closed)
CREATE TABLE IF NOT EXISTS public.reglas_legales_rubro (
  id_categoria text PRIMARY KEY REFERENCES public.categorias_servicio(id) ON UPDATE CASCADE,
  permitido boolean NOT NULL DEFAULT true,
  requiere_certificacion_sec boolean NOT NULL DEFAULT false,
  requiere_salvoconducto_ley_20227 boolean NOT NULL DEFAULT false,
  requiere_protocolo_propiedad boolean NOT NULL DEFAULT false,
  limite_obra_menor_no_estructural boolean NOT NULL DEFAULT false,
  normativa_ref text NOT NULL,
  nota_legal text NOT NULL,
  restricciones jsonb NOT NULL DEFAULT '{}'::jsonb,
  actualizado_en timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.reglas_legales_rubro ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS reglas_legales_rubro_select ON public.reglas_legales_rubro;
CREATE POLICY reglas_legales_rubro_select ON public.reglas_legales_rubro
  FOR SELECT TO anon, authenticated
  USING (true);

DROP POLICY IF EXISTS reglas_legales_rubro_admin_all ON public.reglas_legales_rubro;
CREATE POLICY reglas_legales_rubro_admin_all ON public.reglas_legales_rubro
  FOR ALL TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

REVOKE ALL ON public.reglas_legales_rubro FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.reglas_legales_rubro TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.reglas_legales_rubro TO authenticated;
GRANT ALL ON public.reglas_legales_rubro TO service_role;

INSERT INTO public.reglas_legales_rubro (
  id_categoria, permitido, requiere_certificacion_sec, requiere_salvoconducto_ley_20227,
  requiere_protocolo_propiedad, limite_obra_menor_no_estructural, normativa_ref, nota_legal, restricciones
) VALUES
  ('ensamblaje', true, false, false, false, false, 'Ley 19.496', 'Armado y fijación no estructural. Excluye muros estructurales, gas y red eléctrica.', '{"max_riesgo":"bajo"}'::jsonb),
  ('electricidad', true, true, false, false, false, 'D.S. 8/2019 RIC / D.S. 92/1983 SEC', 'Exige licencia vigente de Instalador Eléctrico Autorizado SEC para instalaciones reguladas.', '{"licencia":"SEC_ELECTRICIDAD","clases":["A","B","C","D"]}'::jsonb),
  ('plomeria', true, false, false, false, false, 'Ley 19.496 / RIDAA', 'Solo agua potable y desagües domiciliarios. Prohibida intervención en redes de gas.', '{"excluye_gas":true}'::jsonb),
  ('gasfiteria', true, true, false, false, false, 'D.S. 66/2007 SEC', 'Exige licencia vigente de Instalador de Gas Autorizado SEC (Clase 1, 2 o 3).', '{"licencia":"SEC_GAS","clases":["1","2","3"]}'::jsonb),
  ('limpieza', true, false, false, false, false, 'Ley 19.496', 'Limpieza domiciliaria estándar. Excluye residuos peligrosos o biológicos.', '{"excluye_residuos_peligrosos":true}'::jsonb),
  ('pintura', true, false, false, false, false, 'Ley 19.496', 'Pintura interior y exterior de baja altura sin andamios regulados de gran altura.', '{"max_altura_m":3}'::jsonb),
  ('jardineria', true, false, false, false, false, 'Ley 19.496 / Ordenanzas municipales', 'Mantención de áreas verdes domiciliarias. Poda en vía pública requiere permiso municipal.', '{"excluye_tala_publica":true}'::jsonb),
  ('cerrajeria', true, false, false, true, false, 'Protocolo propiedad/posesión', 'Exige acreditación de identidad y titularidad/posesión del inmueble antes de apertura.', '{"verificar_propiedad":true}'::jsonb),
  ('construccion', true, false, false, false, true, 'LGUC / OGUC obra menor', 'Limitado estrictamente a obra menor no estructural y terminaciones. Excluye modificaciones estructurales que requieran permiso DOM.', '{"solo_obra_menor_no_estructural":true}'::jsonb),
  ('soporte_tecnico', true, false, false, false, false, 'Ley 19.496 / Ley 21.719', 'Soporte informático y redes domésticas respetando confidencialidad de datos personales.', '{"confidencialidad_datos":true}'::jsonb),
  ('mudanza', true, false, true, false, false, 'Ley 20.227 (Salvoconducto)', 'El cliente debe contar con declaración jurada / salvoconducto notarial vigente (Ley 20.227) cuando corresponda.', '{"requiere_salvoconducto":true}'::jsonb),
  ('climatizacion', true, false, false, false, false, 'Ley 19.496 / Normativa gases refrigerantes', 'Instalación y mantención de climatización domiciliaria con manejo responsable de refrigerantes.', '{"requiere_tecnico_calificado":true}'::jsonb)
ON CONFLICT (id_categoria) DO UPDATE SET
  permitido = EXCLUDED.permitido,
  requiere_certificacion_sec = EXCLUDED.requiere_certificacion_sec,
  requiere_salvoconducto_ley_20227 = EXCLUDED.requiere_salvoconducto_ley_20227,
  requiere_protocolo_propiedad = EXCLUDED.requiere_protocolo_propiedad,
  limite_obra_menor_no_estructural = EXCLUDED.limite_obra_menor_no_estructural,
  normativa_ref = EXCLUDED.normativa_ref,
  nota_legal = EXCLUDED.nota_legal,
  restricciones = EXCLUDED.restricciones,
  actualizado_en = now();

-- Columna de licencia SEC en trabajadores (si no existe)
ALTER TABLE public.trabajadores
  ADD COLUMN IF NOT EXISTS licencia_sec_numero text NULL,
  ADD COLUMN IF NOT EXISTS licencia_sec_verificada boolean NOT NULL DEFAULT false;

-- 3) Validador legal server-side fail-closed + trigger BEFORE INSERT ON trabajos
CREATE OR REPLACE FUNCTION public.validar_reglas_legales_trabajo(
  p_id_servicio text,
  p_id_trabajador uuid,
  p_metadatos jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cat text;
  v_regla public.reglas_legales_rubro;
  v_meta jsonb := COALESCE(p_metadatos, '{}'::jsonb);
  v_sec_ok boolean := false;
BEGIN
  SELECT s.categoria INTO v_cat
  FROM public.servicios s
  WHERE s.id = p_id_servicio;

  IF v_cat IS NULL THEN
    RAISE EXCEPTION 'Servicio o categoría desconocida: bloqueo fail-closed';
  END IF;

  SELECT * INTO v_regla
  FROM public.reglas_legales_rubro r
  WHERE r.id_categoria = v_cat;

  IF NOT FOUND OR NOT v_regla.permitido THEN
    RAISE EXCEPTION 'Rubro "%" no habilitado por reglas legales vigentes', v_cat;
  END IF;

  -- Licencia SEC obligatoria para electricidad y gasfitería cuando hay trabajador asignado
  IF v_regla.requiere_certificacion_sec AND p_id_trabajador IS NOT NULL THEN
    SELECT COALESCE(t.licencia_sec_verificada, false)
    INTO v_sec_ok
    FROM public.trabajadores t
    WHERE t.id_usuario = p_id_trabajador;

    IF NOT COALESCE(v_sec_ok, false) THEN
      RAISE EXCEPTION 'El rubro "%" requiere licencia SEC verificada del profesional', v_cat;
    END IF;
  END IF;

  -- Salvoconducto Ley 20.227 en mudanza
  IF v_regla.requiere_salvoconducto_ley_20227
     AND COALESCE((v_meta ->> 'salvoconducto_declarado')::boolean, false) IS NOT TRUE
     AND COALESCE((v_meta ->> 'legal_ack')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'Mudanza requiere confirmación de salvoconducto (Ley 20.227)';
  END IF;

  -- Protocolo de propiedad/posesión en cerrajería
  IF v_regla.requiere_protocolo_propiedad
     AND COALESCE((v_meta ->> 'protocolo_propiedad_aceptado')::boolean, false) IS NOT TRUE
     AND COALESCE((v_meta ->> 'legal_ack')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'Cerrajería requiere aceptar protocolo de acreditación de propiedad o posesión';
  END IF;

  -- Límite obra menor no estructural en construcción
  IF v_regla.limite_obra_menor_no_estructural
     AND COALESCE((v_meta ->> 'es_obra_estructural')::boolean, false) IS TRUE THEN
    RAISE EXCEPTION 'Construcción está limitada a obra menor no estructural';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.trabajos_validar_legal_before_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_meta jsonb := '{}'::jsonb;
BEGIN
  IF COALESCE(auth.role(), '') = 'service_role' OR public.is_admin() THEN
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

DROP TRIGGER IF EXISTS trabajos_validar_legal_insert_trg ON public.trabajos;
CREATE TRIGGER trabajos_validar_legal_insert_trg
  BEFORE INSERT ON public.trabajos
  FOR EACH ROW
  EXECUTE FUNCTION public.trabajos_validar_legal_before_insert();

-- RPC canónica crear_trabajo_reserva (SECURITY DEFINER, fail-closed)
CREATE OR REPLACE FUNCTION public.crear_trabajo_reserva(
  p_id text,
  p_id_servicio text,
  p_id_trabajador uuid DEFAULT NULL,
  p_direccion text DEFAULT '',
  p_descripcion text DEFAULT '',
  p_latitud double precision DEFAULT NULL,
  p_longitud double precision DEFAULT NULL,
  p_modalidad_cobro text DEFAULT 'precio_fijo',
  p_metadatos_servicio jsonb DEFAULT '{}'::jsonb,
  p_estado text DEFAULT 'esperando_pago'
)
RETURNS public.trabajos
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mode text := COALESCE(NULLIF(btrim(p_modalidad_cobro), ''), 'precio_fijo');
  v_estado text := COALESCE(NULLIF(btrim(p_estado), ''), 'esperando_pago');
  v_row public.trabajos;
  v_ahora text := to_char(now() AT TIME ZONE 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.US');
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'no autenticado';
  END IF;

  IF v_mode = 'legado' THEN
    RAISE EXCEPTION 'La modalidad legado está retirada para nuevas reservas';
  END IF;

  IF v_estado NOT IN ('esperando_pago', 'esperando_cotizaciones') THEN
    RAISE EXCEPTION 'Estado inicial de reserva no permitido: %', v_estado;
  END IF;

  PERFORM public.validar_reglas_legales_trabajo(p_id_servicio, p_id_trabajador, p_metadatos_servicio);

  INSERT INTO public.trabajos (
    id, id_usuario, id_trabajador, id_servicio, estado,
    direccion, descripcion, latitud, longitud,
    modalidad_cobro, metadatos_servicio, creado_en, actualizado_en
  ) VALUES (
    COALESCE(NULLIF(btrim(p_id), ''), gen_random_uuid()::text),
    v_uid,
    p_id_trabajador,
    p_id_servicio,
    v_estado,
    btrim(COALESCE(p_direccion, '')),
    NULLIF(btrim(COALESCE(p_descripcion, '')), ''),
    p_latitud,
    p_longitud,
    v_mode,
    COALESCE(p_metadatos_servicio, '{}'::jsonb)::text,
    v_ahora,
    v_ahora
  )
  RETURNING * INTO v_row;

  RETURN v_row;
END;
$$;

REVOKE ALL ON FUNCTION public.validar_reglas_legales_trabajo(text, uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validar_reglas_legales_trabajo(text, uuid, jsonb) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.crear_trabajo_reserva(text, text, uuid, text, text, double precision, double precision, text, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.crear_trabajo_reserva(text, text, uuid, text, text, double precision, double precision, text, jsonb, text) TO authenticated, service_role;

COMMIT;
