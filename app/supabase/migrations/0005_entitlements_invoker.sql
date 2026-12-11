-- DayScript — migration 0005: entitlements view no longer touches auth.users
--
-- Supabase Security Advisor flagged public.entitlements twice:
--   * "Exposed Auth Users"   — the view read from auth.users
--   * "Security Definer View" — it ran with its owner's rights, skipping row level security
-- It only ever returned the caller's own row, but a view like that is one careless edit away
-- from leaking the user list. This version:
--   * is built on public.subscriptions only (no auth.users),
--   * runs as the caller (security_invoker), so the "subscriptions: read own" policy decides
--     what each signed-in user can see; the service role (edge functions) still sees all.
-- Consequence: a user with no subscription row has NO entitlements row. No row = free plan.
-- Safe to re-run.

drop view if exists public.entitlements;

create view public.entitlements
with (security_invoker = true) as
select
  s.user_id,
  s.plan,
  s.status,
  (s.plan = 'pro' and s.status in ('trialing','active','past_due')) as is_pro,
  s.current_period_end,
  s.cancel_at_period_end,
  case when s.plan = 'pro' and s.status in ('trialing','active','past_due') then 200 else 15 end as ai_daily_calls,
  true as can_sync,
  (s.plan = 'pro' and s.status in ('trialing','active','past_due')) as can_calendar,
  (s.plan = 'pro' and s.status in ('trialing','active','past_due')) as can_share_cards
from public.subscriptions s;

comment on view public.entitlements is 'Feature flags derived from the subscription cache. Invoker view: RLS on subscriptions applies. No row = free plan (15 AI calls/day, sync on).';

revoke all on public.entitlements from public, anon;
grant select on public.entitlements to authenticated, service_role;

-- helper used by the AI function: a user with no row gets the free allowance (15)
create or replace function public.ai_calls_remaining(p_user uuid)
returns integer
language sql
security definer
set search_path = public
as $$
  select greatest(0,
    coalesce((select ai_daily_calls from public.entitlements where user_id = p_user), 15)
    - coalesce((select calls from public.ai_usage where user_id = p_user and day = (now() at time zone 'utc')::date), 0)
  );
$$;

revoke all on function public.ai_calls_remaining(uuid) from public, anon, authenticated;
grant execute on function public.ai_calls_remaining(uuid) to service_role;
