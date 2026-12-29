-- Sprint P1 Seguridad (los 7 P1 de auditoria-seguridad-a43ce6f.md):
-- P1-01: AAL2 incondicional en is_admin() y rol_consola() + search_path = public, pg_temp.
-- P1-03: Hash SHA-256 verificado en servidor + GPS cliente marcado como indiciario en disputas.
-- P1-05 / P1-07: Auditoría de acceso a documentos KYC y política/RPC de purga de cédulas (Ley 21.719).

BEGIN;

-- P1-01: Exigir MFA (AAL2) de forma incondicional en is_admin() y rol_consola()
INSERT INTO public.app_config (clave, valor)
VALUES ('admin_requiere_aal2', '1')
ON CONFLICT (clave) DO UPDATE SET valor = '1';

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.perfiles p
    WHERE p.id = auth.uid()
      AND p.rol = 'administrador'
      AND p.estado_cuenta IN ('activo', 'active')
      AND COALESCE(auth.jwt()->>'aal', '') = 'aal2'
  );
$$;

REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.rol_consola()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT p.rol
  FROM public.perfiles p
  WHERE p.id = auth.uid()
    AND p.rol IN ('administrador', 'soporte', 'qa')
    AND p.estado_cuenta IN ('activo', 'active')
    AND COALESCE(auth.jwt()->>'aal', '') = 'aal2';
$$;

REVOKE ALL ON FUNCTION public.rol_consola() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rol_consola() TO authenticated, service_role;

-- P1-03: Evidencia con hash verificado en servidor y GPS marcado como indiciario
ALTER TABLE public.fotos_trabajo
  ADD COLUMN IF NOT EXISTS hash_sha256_servidor text NULL,
  ADD COLUMN IF NOT EXISTS hash_verificado_servidor boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS gps_indiciario boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS gps_mocked boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS gps_precision_m double precision NULL;

COMMENT ON COLUMN public.fotos_trabajo.gps_indiciario IS
  'P1-03: Las coordenadas GPS enviadas por el cliente son solo indiciarias y no prueba concluyente.';
COMMENT ON COLUMN public.fotos_trabajo.hash_verificado_servidor IS
  'P1-03: True únicamente cuando la Edge Function verificar-evidencia descargó el archivo de Storage y recalculó el SHA-256 en servidor.';

-- N-01: proteger la procedencia de la evidencia frente a escrituras del cliente.
CREATE OR REPLACE FUNCTION public.fotos_trabajo_bloquear_procedencia()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF current_setting('mwa.evidencia_servidor', true) = '1' THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    NEW.confianza := 'no_verificada';
    NEW.duplicado := false;
    NEW.duplicado_de := NULL;
    NEW.nonce := NULL;
    NEW.hash_sha256 := NULL;
    NEW.hash_perceptual := NULL;
    NEW.distancia_metros := NULL;
    NEW.recibida_en := now();
    -- N-01: los campos de verificación y GPS solo los fija el servidor.
    IF COALESCE(auth.role(), '') <> 'service_role' THEN
      NEW.hash_verificado_servidor := false;
      NEW.hash_sha256_servidor := NULL;
      NEW.gps_mocked := false;
      NEW.gps_indiciario := true;
    END IF;
    IF NEW.origen_captura IS DISTINCT FROM 'web_archivo'
       AND NEW.origen_captura IS DISTINCT FROM 'galeria' THEN
      NEW.origen_captura := 'desconocido';
    END IF;
    RETURN NEW;
  END IF;
  NEW.confianza := OLD.confianza;
  NEW.duplicado := OLD.duplicado;
  NEW.duplicado_de := OLD.duplicado_de;
  NEW.nonce := OLD.nonce;
  NEW.hash_sha256 := OLD.hash_sha256;
  NEW.hash_original := OLD.hash_original;
  NEW.hash_perceptual := OLD.hash_perceptual;
  NEW.distancia_metros := OLD.distancia_metros;
  NEW.origen_captura := OLD.origen_captura;
  NEW.latitud := OLD.latitud;
  NEW.longitud := OLD.longitud;
  NEW.capturada_en := OLD.capturada_en;
  NEW.recibida_en := OLD.recibida_en;
  NEW.metadata_original := OLD.metadata_original;
  NEW.imagen_webp := OLD.imagen_webp;
  NEW.tipo_evidencia := OLD.tipo_evidencia;
  IF COALESCE(auth.role(), '') <> 'service_role' THEN
    NEW.hash_verificado_servidor := OLD.hash_verificado_servidor;
    NEW.hash_sha256_servidor := OLD.hash_sha256_servidor;
    NEW.gps_mocked := OLD.gps_mocked;
    NEW.gps_indiciario := OLD.gps_indiciario;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS fotos_trabajo_bloquear_procedencia ON public.fotos_trabajo;
CREATE TRIGGER fotos_trabajo_bloquear_procedencia
  BEFORE INSERT OR UPDATE ON public.fotos_trabajo
  FOR EACH ROW
  EXECUTE FUNCTION public.fotos_trabajo_bloquear_procedencia();

REVOKE ALL ON FUNCTION public.fotos_trabajo_bloquear_procedencia() FROM PUBLIC, anon, authenticated;


-- RPC para que la Edge Function verificar-evidencia (service_role) persista el hash real recalculado en servidor
CREATE OR REPLACE FUNCTION public.confirmar_hash_evidencia_servidor(
  p_id_foto text,
  p_hash_sha256_servidor text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_foto public.fotos_trabajo;
  v_hash text := lower(btrim(COALESCE(p_hash_sha256_servidor, '')));
  v_coincide boolean;
  v_previo text;
BEGIN
  IF COALESCE(auth.role(), '') <> 'service_role' AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  IF v_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'hash sha256 servidor inválido';
  END IF;

  SELECT * INTO v_foto FROM public.fotos_trabajo WHERE id::text = p_id_foto FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'evidencia no encontrada';
  END IF;

  v_coincide := (v_foto.hash_sha256 IS NULL OR lower(v_foto.hash_sha256) = v_hash);

  v_previo := current_setting('mwa.evidencia_servidor', true);
  PERFORM set_config('mwa.evidencia_servidor', '1', true);
  UPDATE public.fotos_trabajo
  SET
    hash_sha256_servidor = v_hash,
    hash_verificado_servidor = v_coincide,
    gps_indiciario = true,
    confianza = CASE WHEN v_coincide THEN confianza ELSE 'sospechosa' END
  WHERE id = v_foto.id;

  PERFORM set_config('mwa.evidencia_servidor', COALESCE(v_previo, ''), true);

  RETURN jsonb_build_object(
    'id_foto', v_foto.id,
    'hash_verificado_servidor', v_coincide,
    'hash_sha256_servidor', v_hash
  );
END;
$$;

REVOKE ALL ON FUNCTION public.confirmar_hash_evidencia_servidor(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirmar_hash_evidencia_servidor(text, text) TO service_role;

-- Endurecer trabajo_tiene_evidencia_confiable: exigir hash_verificado_servidor = true y gps_mocked = false
CREATE OR REPLACE FUNCTION public.trabajo_tiene_evidencia_confiable(p_trabajo_id text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT
    EXISTS (
      SELECT 1
      FROM public.fotos_trabajo f
      WHERE f.id_trabajo::text = p_trabajo_id
        AND f.tipo_evidencia = 'antes'
        AND f.confianza = 'confiable'
        AND f.origen_captura = 'camara_app'
        AND COALESCE(f.duplicado, false) = false
        AND COALESCE(f.hash_verificado_servidor, false) = true
        AND COALESCE(f.gps_mocked, false) = false
    )
    AND EXISTS (
      SELECT 1
      FROM public.fotos_trabajo f
      WHERE f.id_trabajo::text = p_trabajo_id
        AND f.tipo_evidencia = 'despues'
        AND f.confianza = 'confiable'
        AND f.origen_captura = 'camara_app'
        AND COALESCE(f.duplicado, false) = false
        AND COALESCE(f.hash_verificado_servidor, false) = true
        AND COALESCE(f.gps_mocked, false) = false
    );
$$;

REVOKE ALL ON FUNCTION public.trabajo_tiene_evidencia_confiable(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.trabajo_tiene_evidencia_confiable(text) TO service_role;

-- P1-05 & P1-07: Retención y purga de cédulas en verificacion-profesional (Ley 21.719)
ALTER TABLE public.trabajadores
  ADD COLUMN IF NOT EXISTS rut_profesional text NULL,
  ADD COLUMN IF NOT EXISTS rut_verificado boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS documento_hash_sha256 text NULL,
  ADD COLUMN IF NOT EXISTS verificacion_resuelta_en timestamptz NULL,
  ADD COLUMN IF NOT EXISTS documento_purgado_en timestamptz NULL;

ALTER TABLE public.trabajadores
  DROP CONSTRAINT IF EXISTS trabajadores_rut_profesional_valido_chk;

ALTER TABLE public.trabajadores
  ADD CONSTRAINT trabajadores_rut_profesional_valido_chk
  CHECK (rut_profesional IS NULL OR public.rut_chileno_valido(rut_profesional)) NOT VALID;

CREATE TABLE IF NOT EXISTS public.auditoria_acceso_verificacion (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_trabajador uuid NOT NULL,
  id_operador uuid NOT NULL,
  accion text NOT NULL CHECK (accion IN ('ver_documento', 'aprobar', 'rechazar', 'purgar_documento')),
  detalle text NULL,
  creado_en timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.auditoria_acceso_verificacion ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS auditoria_verif_admin_select ON public.auditoria_acceso_verificacion;
CREATE POLICY auditoria_verif_admin_select ON public.auditoria_acceso_verificacion
  FOR SELECT TO authenticated
  USING ((SELECT public.is_admin()));

REVOKE ALL ON public.auditoria_acceso_verificacion FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.auditoria_acceso_verificacion TO authenticated;
GRANT ALL ON public.auditoria_acceso_verificacion TO service_role;

-- Marcar verificacion_resuelta_en automáticamente cuando pasa a verificado/rechazado
CREATE OR REPLACE FUNCTION public.marcar_resolucion_verificacion()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.estado_verificacion IN ('verificado', 'rechazado')
     AND OLD.estado_verificacion IS DISTINCT FROM NEW.estado_verificacion THEN
    NEW.verificacion_resuelta_en := now();
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trabajadores_resolucion_verificacion_trg ON public.trabajadores;
CREATE TRIGGER trabajadores_resolucion_verificacion_trg
  BEFORE UPDATE OF estado_verificacion ON public.trabajadores
  FOR EACH ROW
  EXECUTE FUNCTION public.marcar_resolucion_verificacion();

-- N-06: Backfill idempotente de verificaciones resueltas antes de esta migración.
-- La tabla base trabajadores no tiene updated_at/created_at: se usa el historial
-- de verificación y, si existen, las fechas heredadas de la propia fila.
UPDATE public.trabajadores t
SET verificacion_resuelta_en = COALESCE(
  (
    SELECT max(e.creado_en)
    FROM public.verificacion_eventos e
    WHERE e.id_usuario = t.id_usuario
      AND e.estado = t.estado_verificacion
  ),
  public.texto_a_timestamptz(to_jsonb(t) ->> 'updated_at'),
  public.texto_a_timestamptz(to_jsonb(t) ->> 'actualizado_en'),
  public.texto_a_timestamptz(to_jsonb(t) ->> 'created_at'),
  public.texto_a_timestamptz(to_jsonb(t) ->> 'creado_en'),
  now()
)
WHERE t.estado_verificacion IN ('verificado', 'rechazado')
  AND t.verificacion_resuelta_en IS NULL;

-- RPC que lista trabajadores elegibles para purga de cédulas (Ley 21.719: tras resolución + días de gracia)
CREATE OR REPLACE FUNCTION public.listar_documentos_verificacion_a_purgar(p_dias_gracia integer DEFAULT 30)
RETURNS TABLE (id_usuario uuid, ruta_prefijo text, estado_verificacion text, verificacion_resuelta_en timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT
    t.id_usuario,
    t.id_usuario::text AS ruta_prefijo,
    t.estado_verificacion,
    t.verificacion_resuelta_en
  FROM public.trabajadores t
  WHERE t.estado_verificacion IN ('verificado', 'rechazado')
    AND t.documento_purgado_en IS NULL
    AND t.verificacion_resuelta_en IS NOT NULL
    AND t.verificacion_resuelta_en <= now() - make_interval(days => GREATEST(COALESCE(p_dias_gracia, 30), 30));
$$;

REVOKE ALL ON FUNCTION public.listar_documentos_verificacion_a_purgar(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.listar_documentos_verificacion_a_purgar(integer) TO service_role;

COMMIT;
