-- ============================================================
-- Paiement PayPal automatique (à coller UNE FOIS dans Supabase > SQL Editor > Run)
-- 1 an = 10 $, à vie = 17 $ (modifiable dans la page admin).
-- ============================================================

alter table public.panel_settings add column if not exists price_year numeric not null default 10;
alter table public.panel_settings add column if not exists price_life numeric not null default 17;

create table if not exists public.paypal_orders (
  order_id text primary key,
  app text not null,
  mac text not null,
  plan text not null,
  amount numeric not null,
  created_at timestamptz not null default now()
);
alter table public.paypal_orders enable row level security;

-- Appelée uniquement par la fonction serveur "paypal-capture" (après vérification PayPal).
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

create or replace function public.public_prices() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('year', price_year, 'life', price_life) from panel_settings where id = 1
$$;

create or replace function public.admin_set_prices(p_pass text, p_year numeric, p_life numeric) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  if p_year < 1 or p_life < 1 then raise exception 'Prix invalide'; end if;
  update panel_settings set price_year = p_year, price_life = p_life where id = 1;
  return true;
end $$;

create or replace function public.admin_paypal_sales(p_pass text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return coalesce((select jsonb_agg(to_jsonb(o) order by o.created_at desc)
    from (select order_id, app, mac, plan, amount, created_at from paypal_orders
          order by created_at desc limit 200) o), '[]'::jsonb);
end $$;

revoke all on function public.paypal_activate(text, text, text, text, numeric) from public, anon, authenticated;
grant execute on function public.paypal_activate(text, text, text, text, numeric) to service_role;
grant execute on function public.public_prices(), public.admin_set_prices(text, numeric, numeric),
  public.admin_paypal_sales(text) to anon, authenticated;
