-- The onboarding RPC is created by 20261229000004_private_auth_onboarding.sql.
-- Fail this forward migration if the function is missing, then refresh PostgREST
-- after the migration chain has created it so /rpc/onboarding_snapshot is visible.
DO $$
BEGIN
  IF to_regprocedure('public.onboarding_snapshot()') IS NULL THEN
    RAISE EXCEPTION 'public.onboarding_snapshot() is missing; apply the private auth onboarding migration first';
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
