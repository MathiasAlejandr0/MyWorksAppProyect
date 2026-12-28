-- Baseline reproducible de prerrequisitos para BD vacía (P0 Arquitectura).
-- Idempotente: seguro tanto en BD nueva (supabase db reset) como en entornos ya migrados.
-- Crea las tablas históricas referenciadas antes del baseline 20250907120000 y las tablas
-- sin CREATE TABLE previo (tickets / tickets_soporte, password_reset_codes / codigos_restablecimiento),
-- además del stub inicial de is_admin() requerido por 20250607000002.

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY,
  name text NOT NULL DEFAULT '',
  email text,
  role text NOT NULL DEFAULT 'user',
  "accountStatus" text NOT NULL DEFAULT 'active',
  "createdAt" text
);

CREATE TABLE IF NOT EXISTS public.app_error_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid,
  level text NOT NULL DEFAULT 'error',
  message text NOT NULL DEFAULT '',
  context jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.tickets (
  id text PRIMARY KEY,
  user_id uuid,
  subject text NOT NULL DEFAULT '',
  description text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.password_reset_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email text NOT NULL,
  code text NOT NULL,
  expires_at timestamptz NOT NULL,
  used boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.tickets_soporte (
  id text PRIMARY KEY,
  id_usuario uuid,
  asunto text NOT NULL DEFAULT '',
  descripcion text NOT NULL DEFAULT '',
  estado text NOT NULL DEFAULT 'abierto',
  creado_en timestamptz NOT NULL DEFAULT now(),
  actualizado_en timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.codigos_restablecimiento (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  correo text NOT NULL,
  codigo text NOT NULL,
  expira_en timestamptz NOT NULL,
  usado boolean NOT NULL DEFAULT false,
  creado_en timestamptz NOT NULL DEFAULT now()
);

-- Stub inicial de is_admin() para que 20250607000002 no falle en BD vacía;
-- es reemplazado por las migraciones posteriores (y endurecido con AAL2 en 20261228130000).
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT false;
$$;
