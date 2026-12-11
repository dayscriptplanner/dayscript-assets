-- DayScript — migration 0006: clear Supabase Security Advisor warnings
--
--   * "Function Search Path Mutable" on planners_touch / subscriptions_touch:
--     pin an empty search_path so the functions can never be pointed at look-alike objects.
--   * "Public / Signed-In Users Can Execute SECURITY DEFINER" on rls_auto_enable():
--     a Supabase helper that switches row level security on for every new table. It runs by
--     itself as an event trigger; nobody needs to call it, so browsers lose the right to.
-- Safe to re-run.

alter function public.planners_touch() set search_path = '';
alter function public.subscriptions_touch() set search_path = '';

do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;
