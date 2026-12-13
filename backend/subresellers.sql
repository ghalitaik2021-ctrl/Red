-- ============================================================
-- Sous-revendeurs : un revendeur crée ses propres revendeurs et
-- leur transfère des crédits pris sur son solde.
-- À coller UNE FOIS dans Supabase > SQL Editor > Run.
-- ============================================================

alter table public.resellers add column if not exists parent_id uuid references public.resellers(id) on delete set null;

-- Le sous-revendeur doit appartenir au revendeur connecté.
create or replace function public._my_sub(p_parent uuid, p_sub text) returns resellers
language plpgsql stable security definer set search_path = public as $$
declare s resellers;
begin
  select * into s from resellers where lower(username) = lower(trim(p_sub)) and parent_id = p_parent;
  if s.id is null then raise exception 'Sous-revendeur introuvable'; end if;
  return s;
end $$;

create or replace function public.reseller_subs(p_user text, p_pass text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass);
begin
  return coalesce((select jsonb_agg(jsonb_build_object(
      'username', s.username, 'credits', s.credits, 'active', s.active, 'note', s.note,
      'activations', (select count(*) from credit_log l where l.reseller_id = s.id and l.delta < 0 and l.mac is not null))
      order by s.created_at) from resellers s where s.parent_id = r.id), '[]'::jsonb);
end $$;

-- Créer un sous-revendeur, ou changer son mot de passe / sa note.
create or replace function public.reseller_sub_save(p_user text, p_pass text, p_sub text, p_new_pass text, p_note text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass); s resellers; name text := trim(coalesce(p_sub, ''));
begin
  if length(name) < 3 then raise exception 'Identifiant trop court (3 minimum)'; end if;
  select * into s from resellers where lower(username) = lower(name);
  if s.id is not null then
    if s.parent_id is distinct from r.id then raise exception 'Cet identifiant est déjà pris, choisissez-en un autre'; end if;
    update resellers
       set note = coalesce(p_note, note),
           pass_hash = case when coalesce(p_new_pass, '') <> '' then crypt(p_new_pass, gen_salt('bf')) else pass_hash end
     where id = s.id;
  else
    if length(coalesce(p_new_pass, '')) < 4 then raise exception 'Mot de passe trop court (4 minimum)'; end if;
    if (select count(*) from resellers where parent_id = r.id) >= 200 then raise exception 'Maximum 200 sous-revendeurs'; end if;
    insert into resellers (username, pass_hash, note, parent_id)
    values (name, crypt(p_new_pass, gen_salt('bf')), coalesce(p_note, ''), r.id);
  end if;
  return reseller_subs(p_user, p_pass);
end $$;

-- Transférer des crédits (positif = donner, négatif = reprendre).
create or replace function public.reseller_sub_credits(p_user text, p_pass text, p_sub text, p_amount int)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass); s resellers := _my_sub(r.id, p_sub);
begin
  if coalesce(p_amount, 0) = 0 then raise exception 'Nombre de crédits invalide'; end if;
  select * into r from resellers where id = r.id for update;
  select * into s from resellers where id = s.id for update;
  if p_amount > 0 and r.credits < p_amount then raise exception 'Crédits insuffisants (% restant)', r.credits; end if;
  if p_amount < 0 and s.credits < -p_amount then raise exception 'Le sous-revendeur n''a que % crédits', s.credits; end if;
  update resellers set credits = credits - p_amount where id = r.id returning * into r;
  update resellers set credits = credits + p_amount where id = s.id returning * into s;
  insert into credit_log (reseller_id, delta, note) values
    (r.id, -p_amount, case when p_amount > 0 then 'Transfert vers ' else 'Repris de ' end || s.username),
    (s.id, p_amount, case when p_amount > 0 then 'Reçu de ' else 'Repris par ' end || r.username);
  return jsonb_build_object('credits', r.credits, 'subs', reseller_subs(p_user, p_pass));
end $$;

create or replace function public.reseller_sub_set_active(p_user text, p_pass text, p_sub text, p_active boolean)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r resellers := _reseller(p_user, p_pass); s resellers := _my_sub(r.id, p_sub);
begin
  update resellers set active = p_active where id = s.id;
  return reseller_subs(p_user, p_pass);
end $$;

-- Admin : voir à qui appartient chaque revendeur ; ne compter que les vraies activations.
create or replace function public.admin_overview(p_pass text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _is_admin(p_pass) then raise exception 'Mot de passe admin incorrect'; end if;
  return jsonb_build_object(
    'trial_days', (select trial_days from panel_settings where id = 1),
    'resellers', coalesce((select jsonb_agg(jsonb_build_object(
        'username', r.username, 'credits', r.credits, 'active', r.active, 'note', r.note,
        'parent', (select p.username from resellers p where p.id = r.parent_id),
        'activations', (select count(*) from credit_log l where l.reseller_id = r.id and l.delta < 0 and l.mac is not null))
        order by r.created_at) from resellers r), '[]'::jsonb),
    'stats', jsonb_build_object(
        'devices', (select count(*) from subscriptions),
        'active', (select count(*) from subscriptions where lifetime or expires_at > now())));
end $$;

revoke all on function public._my_sub(uuid, text) from public, anon, authenticated;
grant execute on function public.reseller_subs(text, text),
  public.reseller_sub_save(text, text, text, text, text),
  public.reseller_sub_credits(text, text, text, int),
  public.reseller_sub_set_active(text, text, text, boolean) to anon, authenticated;
