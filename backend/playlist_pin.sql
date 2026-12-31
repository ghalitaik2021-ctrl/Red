-- ============================================================
-- Mot de passe (4 à 20 caractères) sur un portail / une liste M3U :
-- sans le code, personne ne voit le lien, ne le modifie ni ne le supprime.
-- L'admin peut toujours supprimer ou changer le code (code oublié).
-- À coller UNE FOIS dans Supabase > SQL Editor > Run (relançable sans risque).
-- ============================================================
begin;

alter table public.device_portals add column if not exists pin_hash text;
alter table public.device_portals add column if not exists pin_fails int not null default 0;
alter table public.device_portals add column if not exists pin_wait timestamptz;

create or replace function public._pin_hash(p_pin text) returns text
language plpgsql volatile set search_path = public, extensions as $$
declare c text := trim(coalesce(p_pin, ''));
begin
  if c = '' then return null; end if;
  if length(c) < 4 or length(c) > 20 then raise exception 'Le mot de passe doit contenir 4 à 20 caractères'; end if;
  return crypt(c, gen_salt('bf'));
end $$;

-- null = bon code (ou pas de code), sinon le message d'erreur.
-- Renvoie le message au lieu d'une exception, pour garder le compteur d'essais.
create or replace function public._pin_error(p_id bigint, p_pin text) returns text
language plpgsql volatile security definer set search_path = public, extensions as $$
declare d device_portals; n int;
begin
  select * into d from device_portals where id = p_id for update;
  if d.id is null then return 'Lien introuvable'; end if;
  if d.pin_hash is null then return null; end if;
  if d.pin_wait > now() then return 'Trop d''essais : réessayez dans 15 minutes'; end if;
  if trim(coalesce(p_pin, '')) = '' then return 'Lien protégé : entrez le mot de passe'; end if;
  if d.pin_hash = crypt(trim(p_pin), d.pin_hash) then
    update device_portals set pin_fails = 0, pin_wait = null where id = p_id;
    return null;
  end if;
  n := d.pin_fails + 1;
  update device_portals
     set pin_fails = case when n >= 5 then 0 else n end,
         pin_wait  = case when n >= 5 then now() + interval '15 minutes' end
   where id = p_id;
  return 'Mot de passe incorrect';
end $$;

-- ---------- appli ----------
create or replace function public.app_portals(p_app text, p_mac text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('name', name, 'url', url,
           'locked', pin_hash is not null) order by created_at), '[]'::jsonb)
  from device_portals where app = lower(p_app) and mac = _norm_mac(p_mac)
$$;

-- ---------- panel : listes ----------
create or replace function public._portal_list(p_app text, p_mac text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name,
           'url', case when pin_hash is null then url else '••••••••' end,
           'locked', pin_hash is not null,
           'created_at', created_at) order by created_at), '[]'::jsonb)
  from device_portals where app = lower(p_app) and mac = _norm_mac(p_mac)
$$;

create or replace function public.admin_portals(p_pass text, p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'url', url,
           'locked', pin_hash is not null, 'created_at', created_at) order by created_at)
    from device_portals where app = lower(p_app) and mac = _norm_mac(p_mac)), '[]'::jsonb);
end $$;

-- ---------- panel : ajouter (code facultatif) ----------
drop function if exists public.admin_add_portal(text, text, text, text, text);
drop function if exists public.reseller_add_portal(text, text, text, text, text, text);
drop function if exists public._portal_add(text, text, text, text, uuid);

create or replace function public._portal_add(p_app text, p_mac text, p_name text, p_url text, p_reseller uuid, p_pin text)
returns void
language plpgsql security definer set search_path = public as $$
declare m text := _norm_mac(p_mac); u text := trim(coalesce(p_url, ''));
begin
  if length(m) <> 17 then raise exception 'MAC invalide'; end if;
  if u !~* '^https?://' then u := 'http://' || u; end if;
  if length(u) < 12 then raise exception 'Lien du portail invalide'; end if;
  if exists (select 1 from device_portals where app = lower(p_app) and mac = m and url = u) then
    raise exception 'Ce portail est déjà ajouté pour cette MAC';
  end if;
  insert into device_portals (app, mac, name, url, reseller_id, pin_hash)
  values (lower(p_app), m, coalesce(nullif(trim(p_name), ''), 'Portail'), u, p_reseller, _pin_hash(p_pin));
end $$;

create or replace function public.admin_add_portal(p_pass text, p_app text, p_mac text, p_name text, p_url text, p_pin text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  perform _portal_add(p_app, p_mac, p_name, p_url, null, p_pin);
  return admin_portals(p_pass, p_app, p_mac);
end $$;

create or replace function public.reseller_add_portal(p_user text, p_pass text, p_app text, p_mac text, p_name text, p_url text, p_pin text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass);
begin
  perform _portal_add(p_app, p_mac, p_name, p_url, r.id, p_pin);
  return _portal_list(p_app, p_mac);
end $$;

-- ---------- panel : supprimer / mettre un code ----------
drop function if exists public.reseller_del_portal(text, text, bigint);

create or replace function public.reseller_del_portal(p_user text, p_pass text, p_id bigint, p_pin text default null)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass); e text;
begin
  if not exists (select 1 from device_portals where id = p_id and (reseller_id = r.id or reseller_id is null)) then
    return jsonb_build_object('error', 'Ce lien a été ajouté par un autre revendeur');
  end if;
  e := _pin_error(p_id, p_pin);
  if e is not null then return jsonb_build_object('error', e); end if;
  delete from device_portals where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.reseller_set_pin(p_user text, p_pass text, p_id bigint, p_pin text, p_new_pin text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass); e text;
begin
  if not exists (select 1 from device_portals where id = p_id and reseller_id = r.id) then
    return jsonb_build_object('error', 'Vous pouvez protéger seulement les liens que vous avez ajoutés');
  end if;
  e := _pin_error(p_id, p_pin);
  if e is not null then return jsonb_build_object('error', e); end if;
  update device_portals set pin_hash = _pin_hash(p_new_pin), pin_fails = 0, pin_wait = null where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- p_pin est ignoré : l'admin n'a pas besoin de l'ancien code.
create or replace function public.admin_set_pin(p_pass text, p_id bigint, p_pin text, p_new_pin text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  update device_portals set pin_hash = _pin_hash(p_new_pin), pin_fails = 0, pin_wait = null where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- site client ----------
create or replace function public.customer_portals(p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _customer_check(p_app, p_mac);
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name,
            'url', case when pin_hash is null then url else '••••••••' end,
            'locked', pin_hash is not null,
            'mine', added_by = 'client') order by created_at)
    from device_portals where app = lower(p_app) and mac = m), '[]'::jsonb);
end $$;

drop function if exists public.customer_add_portal(text, text, text, text);
create or replace function public.customer_add_portal(p_app text, p_mac text, p_name text, p_url text, p_pin text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _customer_check(p_app, p_mac); u text := trim(coalesce(p_url, ''));
begin
  if u !~* '^https?://' then u := 'http://' || u; end if;
  if length(u) < 12 or length(u) > 1000 then raise exception 'Lien invalide'; end if;
  if (select count(*) from device_portals where app = lower(p_app) and mac = m and added_by = 'client') >= 10 then
    raise exception 'Maximum 10 liens par appareil';
  end if;
  if exists (select 1 from device_portals where app = lower(p_app) and mac = m and url = u) then
    raise exception 'Ce lien est déjà ajouté pour cette MAC';
  end if;
  insert into device_portals (app, mac, name, url, added_by, pin_hash)
  values (lower(p_app), m, left(coalesce(nullif(trim(p_name), ''),
          case lower(p_app) when 'smartztrm3u' then 'Ma liste' else 'Mon portail' end), 60), u, 'client', _pin_hash(p_pin));
  return customer_portals(p_app, m);
end $$;

-- Ouvre un lien protégé (pour le modifier) : renvoie le vrai lien.
create or replace function public.customer_open_portal(p_app text, p_mac text, p_id bigint, p_pin text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _customer_check(p_app, p_mac); e text;
begin
  if not exists (select 1 from device_portals where id = p_id and app = lower(p_app) and mac = m and added_by = 'client') then
    return jsonb_build_object('error', 'Lien introuvable');
  end if;
  e := _pin_error(p_id, p_pin);
  if e is not null then return jsonb_build_object('error', e); end if;
  return (select jsonb_build_object('url', url) from device_portals where id = p_id);
end $$;

-- Modifie un lien sur place, en une seule opération : jamais supprimé puis recréé.
create or replace function public.customer_edit_portal(p_app text, p_mac text, p_id bigint, p_pin text, p_name text, p_url text, p_new_pin text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _customer_check(p_app, p_mac); u text := trim(coalesce(p_url, '')); e text;
begin
  if not exists (select 1 from device_portals where id = p_id and app = lower(p_app) and mac = m and added_by = 'client') then
    return jsonb_build_object('error', 'Lien introuvable');
  end if;
  if u !~* '^https?://' then u := 'http://' || u; end if;
  if length(u) < 12 or length(u) > 1000 then raise exception 'Lien invalide'; end if;
  if exists (select 1 from device_portals where app = lower(p_app) and mac = m and url = u and id <> p_id) then
    raise exception 'Ce lien est déjà ajouté pour cette MAC';
  end if;
  e := _pin_error(p_id, p_pin);
  if e is not null then return jsonb_build_object('error', e); end if;
  update device_portals
     set name = left(coalesce(nullif(trim(p_name), ''), name), 60), url = u,
         pin_hash = _pin_hash(p_new_pin), pin_fails = 0, pin_wait = null
   where id = p_id;
  return customer_portals(p_app, m);
end $$;

drop function if exists public.customer_del_portal(text, text, bigint);
create or replace function public.customer_del_portal(p_app text, p_mac text, p_id bigint, p_pin text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _customer_check(p_app, p_mac); e text;
begin
  if exists (select 1 from device_portals where id = p_id and app = lower(p_app) and mac = m and added_by = 'client') then
    e := _pin_error(p_id, p_pin);
    if e is not null then return jsonb_build_object('error', e); end if;
    delete from device_portals where id = p_id;
  end if;
  return customer_portals(p_app, m);
end $$;

revoke all on function public._pin_hash(text), public._pin_error(bigint, text),
  public._portal_list(text, text), public._portal_add(text, text, text, text, uuid, text)
  from public, anon, authenticated;
grant execute on function
  public.app_portals(text, text), public.admin_portals(text, text, text),
  public.admin_add_portal(text, text, text, text, text, text),
  public.admin_set_pin(text, bigint, text, text),
  public.reseller_add_portal(text, text, text, text, text, text, text),
  public.reseller_del_portal(text, text, bigint, text),
  public.reseller_set_pin(text, text, bigint, text, text),
  public.customer_portals(text, text),
  public.customer_add_portal(text, text, text, text, text),
  public.customer_open_portal(text, text, bigint, text),
  public.customer_edit_portal(text, text, bigint, text, text, text, text),
  public.customer_del_portal(text, text, bigint, text)
to anon, authenticated;

commit;
notify pgrst, 'reload schema';
select 'Mot de passe installé ✔' as resultat;
