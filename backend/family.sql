-- ============================================================
-- ZT Family : contrôle parental (téléphone parent -> téléphone enfant)
-- À coller UNE FOIS dans Supabase > SQL Editor > Run.
-- ============================================================

create table if not exists public.family_children (
  id            text primary key,              -- identifiant secret de l'enfant (généré par son téléphone)
  pair_code     text,                          -- code à 6 chiffres affiché sur le téléphone de l'enfant
  pair_expires  timestamptz,
  name          text not null default '',
  pin           text not null default '',      -- code parent pour arrêter la protection sur le téléphone enfant
  bed_enabled   boolean not null default true, -- heure du coucher
  bed_start     int not null default 1320,     -- minutes depuis minuit (22:00)
  bed_end       int not null default 420,      -- 07:00
  daily_limit   int not null default 0,        -- minutes par jour, 0 = sans limite
  lock_now      boolean not null default false,-- coupure immédiate
  allow_until   bigint not null default 0,     -- temps supplémentaire (epoch ms)
  used_today    int not null default 0,
  used_day      text not null default '',
  locked        boolean not null default false,
  lock_reason   text not null default '',
  protection_ok boolean not null default true,
  status_note   text not null default '',
  last_seen     timestamptz,
  created_at    timestamptz not null default now()
);

alter table public.family_children enable row level security;
revoke all on public.family_children from anon, authenticated;

create or replace function public.fam_row(p_id text) returns jsonb
language sql security definer set search_path = public as $$
  select to_jsonb(f) - 'id'
         || jsonb_build_object('server_now', floor(extract(epoch from now()) * 1000)::bigint,
                               'online', coalesce(f.last_seen > now() - interval '2 minutes', false))
  from family_children f where f.id = p_id;
$$;

-- Téléphone enfant : inscription + code de liaison (valable 30 min)
create or replace function public.fam_register(p_id text) returns text
language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if p_id is null or length(p_id) < 20 then raise exception 'bad id'; end if;
  loop
    c := lpad((floor(random() * 1000000))::int::text, 6, '0');
    exit when not exists (select 1 from family_children where pair_code = c and pair_expires > now());
  end loop;
  insert into family_children (id, pair_code, pair_expires, last_seen)
  values (p_id, c, now() + interval '30 minutes', now())
  on conflict (id) do update
    set pair_code = excluded.pair_code, pair_expires = excluded.pair_expires, last_seen = now();
  return c;
end $$;

-- Téléphone parent : liaison avec le code à 6 chiffres
create or replace function public.fam_pair(p_code text, p_name text, p_pin text) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  select id into v from family_children where pair_code = p_code and pair_expires > now();
  if v is null then return null; end if;
  update family_children
     set pair_code = null, pair_expires = null,
         name = coalesce(nullif(p_name, ''), name),
         pin  = coalesce(nullif(p_pin, ''), pin)
   where id = v;
  return v;
end $$;

-- Téléphone parent : lire l'état
create or replace function public.fam_get(p_id text) returns jsonb
language sql security definer set search_path = public as $$
  select public.fam_row(p_id);
$$;

-- Téléphone parent : modifier les règles
create or replace function public.fam_set(p_id text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  update family_children set
    name        = coalesce(p->>'name', name),
    pin         = coalesce(p->>'pin', pin),
    bed_enabled = coalesce((p->>'bed_enabled')::boolean, bed_enabled),
    bed_start   = coalesce((p->>'bed_start')::int, bed_start),
    bed_end     = coalesce((p->>'bed_end')::int, bed_end),
    daily_limit = coalesce((p->>'daily_limit')::int, daily_limit),
    lock_now    = coalesce((p->>'lock_now')::boolean, lock_now),
    allow_until = coalesce((p->>'allow_until')::bigint, allow_until)
  where id = p_id;
  return public.fam_row(p_id);
end $$;

-- Téléphone parent : donner X minutes d'Internet maintenant
create or replace function public.fam_allow(p_id text, p_min int) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  update family_children
     set lock_now = false,
         allow_until = floor(extract(epoch from now()) * 1000)::bigint + greatest(p_min, 0) * 60000
   where id = p_id;
  return public.fam_row(p_id);
end $$;

-- Téléphone parent : supprimer l'enfant
create or replace function public.fam_delete(p_id text) returns void
language sql security definer set search_path = public as $$
  delete from family_children where id = p_id;
$$;

-- Téléphone enfant : envoie son état et reçoit les règles (toutes les 30 s)
create or replace function public.fam_report(p_id text, p_used int, p_day text, p_locked boolean,
                                             p_reason text, p_ok boolean, p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  update family_children set
    used_today = p_used, used_day = p_day, locked = p_locked, lock_reason = coalesce(p_reason, ''),
    protection_ok = p_ok, status_note = coalesce(p_note, ''), last_seen = now()
  where id = p_id;
  return public.fam_row(p_id);
end $$;

revoke execute on function public.fam_row(text) from public, anon, authenticated;
grant execute on function public.fam_register(text) to anon, authenticated;
grant execute on function public.fam_pair(text, text, text) to anon, authenticated;
grant execute on function public.fam_get(text) to anon, authenticated;
grant execute on function public.fam_set(text, jsonb) to anon, authenticated;
grant execute on function public.fam_allow(text, int) to anon, authenticated;
grant execute on function public.fam_delete(text) to anon, authenticated;
grant execute on function public.fam_report(text, int, text, boolean, text, boolean, text) to anon, authenticated;
