-- ============================================================
-- Misqal Nova : essai gratuit + abonnement (mois / an / à vie)
-- À coller UNE FOIS dans Supabase > SQL Editor > Run.
-- Ne touche pas aux abonnements Smart ZTR / ZTIPTV ni aux revendeurs.
-- Prix en dollars (PayPal), modifiables dans smartztr.com/tarjman/admin.html
-- ============================================================

alter table public.panel_settings add column if not exists misqal_trial_days int not null default 30;
alter table public.panel_settings add column if not exists price_misqal_month numeric not null default 5;
alter table public.panel_settings add column if not exists price_misqal_year numeric not null default 40;

-- Statut : l'essai de Misqal Nova a sa propre durée (30 jours par défaut).
create or replace function public._sub_json(s subscriptions) returns jsonb
language sql stable set search_path = public as $$
  with t as (
    select make_interval(days => case when s.app = 'misqal' then misqal_trial_days else trial_days end) as d
    from panel_settings where id = 1
  )
  select jsonb_build_object(
    'app', s.app, 'mac', s.mac,
    'lifetime', s.lifetime,
    'expires_at', s.expires_at,
    'trial_ends', s.first_seen + t.d,
    'status', case
      when s.lifetime then 'active'
      when s.expires_at is not null and s.expires_at > now() then 'active'
      when s.expires_at is null and s.first_seen + t.d > now() then 'trial'
      else 'expired' end)
  from t
$$;

-- Activation Misqal : p_months = 1, 3, 6 ou 12 ; 0 = à vie.
-- Les jours d'essai restants ne sont pas perdus.
create or replace function public._misqal_activate(p_mac text, p_months int) returns subscriptions
language plpgsql security definer set search_path = public as $$
declare m text := _norm_mac(p_mac); s subscriptions; td int;
begin
  if length(m) <> 17 then raise exception 'Code appareil invalide'; end if;
  if p_months not in (0, 1, 3, 6, 12) then raise exception 'Durée invalide'; end if;
  insert into subscriptions (app, mac) values ('misqal', m) on conflict do nothing;
  select * into s from subscriptions where app = 'misqal' and mac = m for update;
  if p_months = 0 then
    update subscriptions set lifetime = true, expires_at = null
     where app = 'misqal' and mac = m returning * into s;
  else
    select misqal_trial_days into td from panel_settings where id = 1;
    update subscriptions
       set lifetime = false,
           expires_at = greatest(coalesce(expires_at, first_seen + make_interval(days => td)), now())
                        + make_interval(months => p_months)
     where app = 'misqal' and mac = m returning * into s;
  end if;
  return s;
end $$;

-- ---------- admin ----------
create or replace function public.admin_misqal_list(p_pass text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return coalesce((select jsonb_agg(_sub_json(s) || jsonb_build_object('first_seen', s.first_seen, 'last_seen', s.last_seen)
                                    order by s.last_seen desc)
                   from subscriptions s where s.app = 'misqal'), '[]'::jsonb);
end $$;

create or replace function public.admin_misqal_activate(p_pass text, p_mac text, p_months int) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return _sub_json(_misqal_activate(p_mac, p_months));
end $$;

create or replace function public.admin_misqal_block(p_pass text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare m text := _norm_mac(p_mac); s subscriptions;
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  update subscriptions set lifetime = false, expires_at = now() - interval '1 second'
   where app = 'misqal' and mac = m returning * into s;
  if s.mac is null then raise exception 'Appareil introuvable'; end if;
  return _sub_json(s);
end $$;

create or replace function public.admin_misqal_settings(p_pass text, p_trial int, p_month numeric, p_year numeric)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  if p_trial < 0 or p_trial > 365 or p_month < 1 or p_year < 1 then raise exception 'Valeur invalide'; end if;
  update panel_settings set misqal_trial_days = p_trial, price_misqal_month = p_month, price_misqal_year = p_year
   where id = 1;
  return true;
end $$;

create or replace function public.public_misqal_prices() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('month', price_misqal_month, 'year', price_misqal_year, 'trial_days', misqal_trial_days)
  from panel_settings where id = 1
$$;

-- ---------- PayPal : même fonction qu'avant + Misqal Nova ----------
create or replace function public.paypal_activate(p_order text, p_app text, p_mac text, p_plan text, p_amount numeric)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare st panel_settings; need numeric; s subscriptions; m text := _norm_mac(p_mac);
begin
  if length(m) <> 17 then raise exception 'MAC invalide'; end if;
  if exists (select 1 from paypal_orders where order_id = p_order) then
    select * into s from subscriptions where app = lower(p_app) and mac = m;
    return _sub_json(s);
  end if;
  select * into st from panel_settings where id = 1;

  if lower(p_app) = 'misqal' then
    need := case p_plan when 'month' then st.price_misqal_month when 'year' then st.price_misqal_year end;
    if need is null then raise exception 'Formule inconnue'; end if;
    if p_amount < need then raise exception 'Montant insuffisant'; end if;
    insert into paypal_orders (order_id, app, mac, plan, amount) values (p_order, 'misqal', m, p_plan, p_amount);
    s := _misqal_activate(m, case p_plan when 'year' then 12 else 1 end);
    return _sub_json(s);
  end if;

  need := case p_plan when 'year' then st.price_year when 'life' then st.price_life end;
  if need is null then raise exception 'Formule inconnue'; end if;
  if p_amount < need then raise exception 'Montant insuffisant'; end if;
  insert into paypal_orders (order_id, app, mac, plan, amount) values (p_order, lower(p_app), m, p_plan, p_amount);
  insert into subscriptions (app, mac) values (lower(p_app), m) on conflict do nothing;
  select * into s from subscriptions where app = lower(p_app) and mac = m;
  if not s.lifetime then
    s := _activate(p_app, m, case p_plan when 'life' then 2 else 1 end, null);
  end if;
  return _sub_json(s);
end $$;

revoke all on function public._misqal_activate(text, int) from public, anon, authenticated;
revoke all on function public.paypal_activate(text, text, text, text, numeric) from public, anon, authenticated;
grant execute on function public.paypal_activate(text, text, text, text, numeric) to service_role;
grant execute on function public.admin_misqal_list(text), public.admin_misqal_activate(text, text, int),
  public.admin_misqal_block(text, text), public.admin_misqal_settings(text, int, numeric, numeric),
  public.public_misqal_prices() to anon, authenticated;
