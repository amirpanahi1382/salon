#!/bin/sh
set -eu
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v app_password="$(cat /run/secrets/app_password)" \
  -v migrator_password="$(cat /run/secrets/migrator_password)" \
  -v db_comment="$DATABASE_COMMENT" <<'SQL'
CREATE ROLE salon_migrator LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD :'migrator_password';
CREATE ROLE salon_app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD :'app_password';
ALTER ROLE salon_app SET statement_timeout = '30s';
ALTER ROLE salon_app SET lock_timeout = '5s';
ALTER ROLE salon_app SET idle_in_transaction_session_timeout = '30s';
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE, CREATE ON SCHEMA public TO salon_migrator;
GRANT USAGE ON SCHEMA public TO salon_app;
SELECT format('COMMENT ON DATABASE %I IS %L',current_database(), :'db_comment') \gexec
CREATE FUNCTION public.canonical_database_identity()
RETURNS TABLE(database_name text, system_identifier text, database_comment text)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$ SELECT current_database()::text, (SELECT system_identifier::text FROM pg_control_system()), shobj_description((SELECT oid FROM pg_database WHERE datname=current_database()),'pg_database')::text $$;
REVOKE ALL ON FUNCTION public.canonical_database_identity() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.canonical_database_identity() TO salon_app, salon_migrator;
SQL
