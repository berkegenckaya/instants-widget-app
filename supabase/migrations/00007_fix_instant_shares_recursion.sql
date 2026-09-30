-- Fixes "infinite recursion detected in policy for relation instants":
-- the instants SELECT policy (00006) subqueries instant_shares, and
-- instant_shares' "posters can read their own instant shares" policy
-- subqueried instants right back — each SELECT on instants re-triggered
-- instant_shares' RLS, which re-triggered instants' RLS, forever.
--
-- Fix: move the "do I own this instant?" check into a SECURITY DEFINER
-- function. Because it runs as the function owner (bypassing RLS on
-- instants), evaluating it does not re-trigger instants' own SELECT
-- policy, breaking the cycle. Applied to both the read and insert
-- policies on instant_shares that reference instants.

create or replace function public.owns_instant(target_instant_id uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
    select exists (
        select 1 from public.instants
        where id = target_instant_id and user_id = auth.uid()
    );
$$;

grant execute on function public.owns_instant(uuid) to authenticated;

drop policy "posters can read their own instant shares" on public.instant_shares;

create policy "posters can read their own instant shares"
    on public.instant_shares for select
    to authenticated
    using (public.owns_instant(instant_id));

drop policy "posters can share their own instants to their own groups" on public.instant_shares;

create policy "posters can share their own instants to their own groups"
    on public.instant_shares for insert
    to authenticated
    with check (
        public.owns_instant(instant_id)
        and exists (select 1 from public.groups g where g.id = group_id and g.owner_id = auth.uid())
    );
