-- ============================================================
-- ZT apps : abonnements par MAC + panel revendeurs (crédits)
-- À coller UNE FOIS dans Supabase > SQL Editor > Run.
-- 1 crédit = 1 an, 2 crédits = à vie. Essai gratuit : 7 jours.
-- ============================================================

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.panel_settings (
  id int primary key default 1 check (id = 1),
  admin_hash text,
  trial_days int not null default 7
);
insert into public.panel_settings (id) values (1) on conflict do nothing;

create table if not exists public.resellers (
  id uuid primary key default gen_random_uuid(),
  username text unique not null,
  pass_hash text not null,
  credits int not null default 0 check (credits >= 0),
  active boolean not null default true,
  note text default '',
  created_at timestamptz not null default now()
);

create table if not exists public.subscriptions (
  app text not null,
  mac text not null,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  expires_at timestamptz,          -- null = pas encore activé
  lifetime boolean not null default false,
  reseller_id uuid references public.resellers(id) on delete set null,
  primary key (app, mac)
);

create table if not exists public.credit_log (
  id bigserial primary key,
  reseller_id uuid references public.resellers(id) on delete cascade,
  delta int not null,
  app text,
  mac text,
  note text default '',
  created_at timestamptz not null default now()
);

alter table public.panel_settings enable row level security;
alter table public.resellers      enable row level security;
alter table public.subscriptions  enable row level security;
alter table public.credit_log     enable row level security;
-- Pas de policy : les tables ne sont accessibles que par les fonctions ci-dessous.

-- ---------- helpers ----------
create or replace function public._norm_mac(p text) returns text
language sql immutable as $$
  select upper(regexp_replace(regexp_replace(coalesce(p, ''), '[^0-9A-Fa-f]', '', 'g'),
         '(..)(?!$)', '\1:', 'g'))
$$;

create or replace function public._is_admin(p_pass text) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select exists (select 1 from panel_settings
                 where admin_hash is not null and admin_hash = crypt(p_pass, admin_hash))
$$;

create or replace function public._reseller(p_user text, p_pass text) returns resellers
language plpgsql stable security definer set search_path = public, extensions as $$
declare r resellers;
begin
  select * into r from resellers where lower(username) = lower(trim(p_user));
  if r.id is null or r.pass_hash <> crypt(p_pass, r.pass_hash) then
    raise exception 'Identifiant ou mot de passe incorrect';
  end if;
  if not r.active then raise exception 'Compte revendeur désactivé'; end if;
  return r;
end $$;

create or replace function public._sub_json(s subscriptions) returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object(
    'app', s.app, 'mac', s.mac,
    'lifetime', s.lifetime,
    'expires_at', s.expires_at,
    'trial_ends', s.first_seen + make_interval(days => (select trial_days from panel_settings where id = 1)),
    'status', case
      when s.lifetime then 'active'
      when s.expires_at is not null and s.expires_at > now() then 'active'
      when s.expires_at is null and s.first_seen
           + make_interval(days => (select trial_days from panel_settings where id = 1)) > now() then 'trial'
      else 'expired' end)
$$;

-- ---------- appli ----------
create or replace function public.app_status(p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _norm_mac(p_mac); s subscriptions;
begin
  if length(m) <> 17 then raise exception 'MAC invalide'; end if;
  insert into subscriptions (app, mac) values (lower(p_app), m)
  on conflict (app, mac) do update set last_seen = now()
  returning * into s;
  return _sub_json(s);
end $$;

-- ---------- activation (commune) ----------
create or replace function public._activate(p_app text, p_mac text, p_credits int, p_reseller uuid)
returns subscriptions
language plpgsql security definer set search_path = public as $$
declare m text := _norm_mac(p_mac); s subscriptions;
begin
  if length(m) <> 17 then raise exception 'MAC invalide'; end if;
  if lower(p_app) not in ('smartztr', 'ztiptv') then raise exception 'Application inconnue'; end if;
  if p_credits not in (1, 2) then raise exception '1 crédit = 1 an, 2 crédits = à vie'; end if;
  insert into subscriptions (app, mac) values (lower(p_app), m) on conflict do nothing;
  select * into s from subscriptions where app = lower(p_app) and mac = m for update;
  if s.lifetime then raise exception 'Cette MAC est déjà activée à vie'; end if;
  if p_credits = 2 then
    update subscriptions set lifetime = true, expires_at = null, reseller_id = coalesce(p_reseller, reseller_id)
    where app = s.app and mac = s.mac returning * into s;
  else
    update subscriptions
       set expires_at = greatest(coalesce(expires_at, now()), now()) + interval '1 year',
           reseller_id = coalesce(p_reseller, reseller_id)
     where app = s.app and mac = s.mac returning * into s;
  end if;
  return s;
end $$;

-- ---------- revendeur ----------
create or replace function public.reseller_login(p_user text, p_pass text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass);
begin
  return jsonb_build_object('username', r.username, 'credits', r.credits);
end $$;

create or replace function public.reseller_activate(p_user text, p_pass text, p_app text, p_mac text, p_credits int)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass); s subscriptions;
begin
  select * into r from resellers where id = r.id for update;
  if r.credits < p_credits then raise exception 'Crédits insuffisants (% restant)', r.credits; end if;
  s := _activate(p_app, p_mac, p_credits, r.id);
  update resellers set credits = credits - p_credits where id = r.id returning * into r;
  insert into credit_log (reseller_id, delta, app, mac, note)
  values (r.id, -p_credits, s.app, s.mac, case when p_credits = 2 then 'À vie' else '1 an' end);
  return jsonb_build_object('credits', r.credits, 'sub', _sub_json(s));
end $$;

create or replace function public.reseller_check(p_user text, p_pass text, p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass); s subscriptions;
begin
  select * into s from subscriptions where app = lower(p_app) and mac = _norm_mac(p_mac);
  if s.mac is null then return jsonb_build_object('status', 'unknown'); end if;
  return _sub_json(s);
end $$;

create or replace function public.reseller_history(p_user text, p_pass text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass);
begin
  return coalesce((select jsonb_agg(to_jsonb(l) order by l.created_at desc)
                   from (select delta, app, mac, note, created_at from credit_log
                         where reseller_id = r.id order by created_at desc limit 200) l), '[]'::jsonb);
end $$;

-- ---------- admin ----------
create or replace function public.admin_setup(p_pass text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if length(coalesce(p_pass, '')) < 6 then raise exception 'Mot de passe trop court (6 minimum)'; end if;
  update panel_settings set admin_hash = crypt(p_pass, gen_salt('bf')) where id = 1 and admin_hash is null;
  if not found then raise exception 'Le mot de passe admin existe déjà'; end if;
  return true;
end $$;

create or replace function public.admin_is_setup() returns boolean
language sql security definer set search_path = public as $$
  select admin_hash is not null from panel_settings where id = 1
$$;

create or replace function public.admin_overview(p_pass text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return jsonb_build_object(
    'trial_days', (select trial_days from panel_settings where id = 1),
    'resellers', coalesce((select jsonb_agg(jsonb_build_object(
        'username', username, 'credits', credits, 'active', active, 'note', note,
        'activations', (select count(*) from credit_log l where l.reseller_id = r.id and l.delta < 0))
        order by created_at) from resellers r), '[]'::jsonb),
    'stats', jsonb_build_object(
        'devices', (select count(*) from subscriptions),
        'active', (select count(*) from subscriptions where lifetime or expires_at > now())));
end $$;

create or replace function public.admin_save_reseller(p_pass text, p_user text, p_new_pass text, p_note text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  if length(trim(coalesce(p_user, ''))) < 3 then raise exception 'Nom trop court'; end if;
  if exists (select 1 from resellers where lower(username) = lower(trim(p_user))) then
    update resellers
       set note = coalesce(p_note, note),
           pass_hash = case when coalesce(p_new_pass, '') <> '' then crypt(p_new_pass, gen_salt('bf')) else pass_hash end
     where lower(username) = lower(trim(p_user));
  else
    if length(coalesce(p_new_pass, '')) < 4 then raise exception 'Mot de passe trop court (4 minimum)'; end if;
    insert into resellers (username, pass_hash, note)
    values (trim(p_user), crypt(p_new_pass, gen_salt('bf')), coalesce(p_note, ''));
  end if;
  return true;
end $$;

create or replace function public.admin_add_credits(p_pass text, p_user text, p_amount int) returns int
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers;
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  update resellers set credits = credits + p_amount
   where lower(username) = lower(trim(p_user)) returning * into r;
  if r.id is null then raise exception 'Revendeur introuvable'; end if;
  insert into credit_log (reseller_id, delta, note) values (r.id, p_amount, 'Crédits ajoutés par l''admin');
  return r.credits;
end $$;

create or replace function public.admin_set_active(p_pass text, p_user text, p_active boolean) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  update resellers set active = p_active where lower(username) = lower(trim(p_user));
  return found;
end $$;

create or replace function public.admin_activate(p_pass text, p_app text, p_mac text, p_credits int) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return _sub_json(_activate(p_app, p_mac, p_credits, null));
end $$;

create or replace function public.admin_check(p_pass text, p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare s subscriptions;
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  select * into s from subscriptions where app = lower(p_app) and mac = _norm_mac(p_mac);
  if s.mac is null then return jsonb_build_object('status', 'unknown'); end if;
  return _sub_json(s);
end $$;

create or replace function public.admin_set_trial(p_pass text, p_days int) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  update panel_settings set trial_days = greatest(0, p_days) where id = 1;
  return true;
end $$;

-- Seules ces fonctions sont appelables depuis l'appli et les sites.
revoke all on function public._is_admin(text), public._reseller(text, text),
  public._activate(text, text, int, uuid), public._sub_json(subscriptions) from public, anon, authenticated;
grant execute on function
  public.app_status(text, text),
  public.reseller_login(text, text), public.reseller_activate(text, text, text, text, int),
  public.reseller_check(text, text, text, text), public.reseller_history(text, text),
  public.admin_setup(text), public.admin_is_setup(), public.admin_overview(text),
  public.admin_save_reseller(text, text, text, text), public.admin_add_credits(text, text, int),
  public.admin_set_active(text, text, boolean), public.admin_activate(text, text, text, int),
  public.admin_check(text, text, text), public.admin_set_trial(text, int)
to anon, authenticated;

-- ============================================================
-- Portails à distance (Smart ZTR) : l'admin ou le revendeur
-- ajoute le lien du portail avec la MAC du client.
-- ============================================================
create table if not exists public.device_portals (
  id bigserial primary key,
  app text not null default 'smartztr',
  mac text not null,
  name text not null default 'Portail',
  url text not null,
  reseller_id uuid references public.resellers(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists device_portals_mac on public.device_portals (app, mac);
alter table public.device_portals enable row level security;

create or replace function public.app_portals(p_app text, p_mac text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('name', name, 'url', url) order by created_at), '[]'::jsonb)
  from device_portals where app = lower(p_app) and mac = _norm_mac(p_mac)
$$;

create or replace function public._portal_list(p_app text, p_mac text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'url', url,
           'created_at', created_at) order by created_at), '[]'::jsonb)
  from device_portals where app = lower(p_app) and mac = _norm_mac(p_mac)
$$;

create or replace function public._portal_add(p_app text, p_mac text, p_name text, p_url text, p_reseller uuid)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _norm_mac(p_mac); u text := trim(coalesce(p_url, ''));
begin
  if length(m) <> 17 then raise exception 'MAC invalide'; end if;
  if u !~* '^https?://' then u := 'http://' || u; end if;
  if length(u) < 12 then raise exception 'Lien du portail invalide'; end if;
  if exists (select 1 from device_portals where app = lower(p_app) and mac = m and url = u) then
    raise exception 'Ce portail est déjà ajouté pour cette MAC';
  end if;
  insert into device_portals (app, mac, name, url, reseller_id)
  values (lower(p_app), m, coalesce(nullif(trim(p_name), ''), 'Portail'), u, p_reseller);
  return _portal_list(p_app, m);
end $$;

create or replace function public.admin_portals(p_pass text, p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return _portal_list(p_app, p_mac);
end $$;

create or replace function public.admin_add_portal(p_pass text, p_app text, p_mac text, p_name text, p_url text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return _portal_add(p_app, p_mac, p_name, p_url, null);
end $$;

create or replace function public.admin_del_portal(p_pass text, p_id bigint) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  delete from device_portals where id = p_id;
  return found;
end $$;

create or replace function public.reseller_portals(p_user text, p_pass text, p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass);
begin
  return _portal_list(p_app, p_mac);
end $$;

create or replace function public.reseller_add_portal(p_user text, p_pass text, p_app text, p_mac text, p_name text, p_url text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass);
begin
  return _portal_add(p_app, p_mac, p_name, p_url, r.id);
end $$;

create or replace function public.reseller_del_portal(p_user text, p_pass text, p_id bigint) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass);
begin
  delete from device_portals where id = p_id and (reseller_id = r.id or reseller_id is null);
  return found;
end $$;

revoke all on function public._portal_list(text, text), public._portal_add(text, text, text, text, uuid)
  from public, anon, authenticated;
grant execute on function
  public.app_portals(text, text),
  public.admin_portals(text, text, text), public.admin_add_portal(text, text, text, text, text),
  public.admin_del_portal(text, bigint),
  public.reseller_portals(text, text, text, text),
  public.reseller_add_portal(text, text, text, text, text, text),
  public.reseller_del_portal(text, text, bigint)
to anon, authenticated;
