-- ============================================================
-- Smart ZTR / Smart ZTR M3U : le client ajoute son portail ou sa liste
-- depuis le site avec sa MAC seulement (comme Smart STB).
-- À coller UNE FOIS dans Supabase > SQL Editor > Run.
-- ============================================================

alter table public.device_portals add column if not exists added_by text not null default 'panel';

create or replace function public._customer_check(p_app text, p_mac text) returns text
language plpgsql stable security definer set search_path = public as $$
declare m text := _norm_mac(p_mac);
begin
  if lower(p_app) not in ('smartztr', 'smartztrm3u') then raise exception 'Application inconnue'; end if;
  if length(m) <> 17 then raise exception 'Adresse MAC invalide (format 00:1A:79:XX:XX:XX)'; end if;
  if not exists (select 1 from subscriptions where app = 'smartztr' and mac = m) then
    raise exception 'MAC introuvable : ouvrez d''abord l''application sur votre appareil, puis réessayez.';
  end if;
  return m;
end $$;

create or replace function public.customer_portals(p_app text, p_mac text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _customer_check(p_app, p_mac);
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'url', url,
            'mine', added_by = 'client') order by created_at)
    from device_portals where app = lower(p_app) and mac = m), '[]'::jsonb);
end $$;

create or replace function public.customer_add_portal(p_app text, p_mac text, p_name text, p_url text)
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
  insert into device_portals (app, mac, name, url, added_by)
  values (lower(p_app), m, left(coalesce(nullif(trim(p_name), ''),
          case lower(p_app) when 'smartztrm3u' then 'Ma liste' else 'Mon portail' end), 60), u, 'client');
  return customer_portals(p_app, m);
end $$;

create or replace function public.customer_del_portal(p_app text, p_mac text, p_id bigint)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare m text := _customer_check(p_app, p_mac);
begin
  delete from device_portals
   where id = p_id and app = lower(p_app) and mac = m and added_by = 'client';
  return customer_portals(p_app, m);
end $$;

revoke all on function public._customer_check(text, text) from public, anon, authenticated;
grant execute on function public.customer_portals(text, text),
  public.customer_add_portal(text, text, text, text),
  public.customer_del_portal(text, text, bigint) to anon, authenticated;
