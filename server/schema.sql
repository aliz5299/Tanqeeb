-- Tanqib test server schema (Supabase / Postgres)
-- Paste all of this into Supabase: SQL Editor > New query > Run.
-- Accounts use Supabase Auth with an internal e-mail made from the mobile number (5XXXXXXXX@tanqib.app).

create extension if not exists pgcrypto;

-- ---------- tables ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  tel text unique not null,
  name text not null default '',
  nid text not null default '',
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.projects (
  id text primary key,
  type text not null check (type in ('srv','exc')),
  name text not null,
  start_date date not null,
  end_date date not null,
  sup_tel text not null,
  sup_name text not null,
  ext jsonb not null default '[]',
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.members (
  project_id text references public.projects(id) on delete cascade,
  tel text not null,
  role text not null default 'عضو',
  st text not null default 'invited' check (st in ('invited','pending','active')),
  joined date,
  created_at timestamptz not null default now(),
  primary key (project_id, tel)
);

create table if not exists public.resets (
  tel text primary key,
  pw_hash text not null,
  created_at timestamptz not null default now()
);

-- project records: one row per site, photo, track, grid square, plan, note ...
create table if not exists public.records (
  project_id text references public.projects(id) on delete cascade,
  kind text not null,
  rid text not null,
  data jsonb not null,
  deleted boolean not null default false,
  by_tel text,
  updated_at timestamptz not null default now(),
  primary key (project_id, kind, rid)
);
create index if not exists records_updated on public.records(project_id, updated_at);

-- ---------- helpers ----------
create or replace function public.my_tel() returns text language sql stable security definer set search_path=public as
$$ select tel from public.profiles where id = auth.uid() $$;
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as
$$ select coalesce((select is_admin from public.profiles where id = auth.uid()), false) $$;
create or replace function public.is_sup(p text) returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from public.projects where id = p and sup_tel = public.my_tel()) $$;
create or replace function public.is_member(p text) returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from public.members where project_id = p and tel = public.my_tel() and st = 'active') $$;

-- new account: profile row from the sign-up data, and pending membership where the supervisor already added the number
create or replace function public.on_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare t text := split_part(new.email,'@',1);
begin
  insert into public.profiles(id, tel, name, nid, is_admin)
  values (new.id, t, coalesce(new.raw_user_meta_data->>'name',''), coalesce(new.raw_user_meta_data->>'nid',''),
          not exists(select 1 from public.profiles where is_admin))  -- the very first account becomes the platform admin
  on conflict (id) do nothing;
  update public.members set st = 'pending' where tel = t and st = 'invited';
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.on_new_user();


-- a supervisor adds a number that already has an account: the request goes straight to "waiting for activation"
create or replace function public.on_member_add() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.st = 'invited' and exists(select 1 from public.profiles where tel = new.tel) then new.st := 'pending'; end if;
  return new;
end $$;
drop trigger if exists on_member_insert on public.members;
create trigger on_member_insert before insert on public.members for each row execute function public.on_member_add();

-- password reset: the member asks (stores only a bcrypt hash), the supervisor or admin approves
create or replace function public.request_reset(p_tel text, p_pw text) returns void language plpgsql security definer set search_path=public,extensions as $$
begin
  if length(p_pw) < 8 then raise exception 'short'; end if;
  if not exists(select 1 from public.profiles where tel = p_tel) then raise exception 'noaccount'; end if;
  insert into public.resets(tel, pw_hash) values (p_tel, crypt(p_pw, gen_salt('bf')))
  on conflict (tel) do update set pw_hash = excluded.pw_hash, created_at = now();
end $$;
create or replace function public.decide_reset(p_tel text, p_ok boolean) returns void language plpgsql security definer set search_path=public,auth as $$
begin
  if not (public.is_admin() or exists(select 1 from public.members m join public.projects p on p.id = m.project_id
          where m.tel = p_tel and p.sup_tel = public.my_tel())) then raise exception 'denied'; end if;
  if p_ok then
    update auth.users set encrypted_password = (select pw_hash from public.resets where tel = p_tel)
    where id = (select id from public.profiles where tel = p_tel);
  end if;
  delete from public.resets where tel = p_tel;
end $$;
-- the supervisor sees the national ID of people asking to join their projects
create or replace function public.member_people(p text) returns table(tel text, name text, nid text, created_at timestamptz)
language sql stable security definer set search_path=public as $$
  select pr.tel, pr.name, pr.nid, pr.created_at from public.profiles pr
  where (public.is_sup(p) or public.is_admin()) and pr.tel in (select m.tel from public.members m where m.project_id = p)
$$;
create or replace function public.reset_requests() returns table(tel text, name text, created_at timestamptz)
language sql stable security definer set search_path=public as $$
  select r.tel, pr.name, r.created_at from public.resets r join public.profiles pr on pr.tel = r.tel
  where public.is_admin() or exists(select 1 from public.members m join public.projects p on p.id = m.project_id
        where m.tel = r.tel and m.st = 'active' and p.sup_tel = public.my_tel())
$$;
-- is there an admin yet? (so the sign-in screen can say so)
create or replace function public.has_admin() returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from public.profiles where is_admin) $$;
-- is this number a supervisor without an account yet?
create or replace function public.sup_waiting(p_tel text) returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from public.projects where sup_tel = p_tel) and not exists(select 1 from public.profiles where tel = p_tel) $$;
grant execute on function public.has_admin(), public.sup_waiting(text), public.request_reset(text,text) to anon, authenticated;

-- ---------- row level security ----------
alter table public.profiles enable row level security;
alter table public.projects enable row level security;
alter table public.members enable row level security;
alter table public.resets enable row level security;
alter table public.records enable row level security;

drop policy if exists p_self on public.profiles;
create policy p_self on public.profiles for select using (id = auth.uid() or public.is_admin());
drop policy if exists p_self_upd on public.profiles;
create policy p_self_upd on public.profiles for update using (id = auth.uid()) with check (id = auth.uid() and is_admin = (select is_admin from public.profiles where id = auth.uid()));

drop policy if exists pr_read on public.projects;
create policy pr_read on public.projects for select using (public.is_admin() or sup_tel = public.my_tel() or public.is_member(id));
drop policy if exists pr_admin on public.projects;
create policy pr_admin on public.projects for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists m_read on public.members;
create policy m_read on public.members for select using (public.is_admin() or public.is_sup(project_id) or tel = public.my_tel());
drop policy if exists m_sup on public.members;
create policy m_sup on public.members for all using (public.is_sup(project_id) or public.is_admin()) with check (public.is_sup(project_id) or public.is_admin());

drop policy if exists r_read on public.records;
create policy r_read on public.records for select using (public.is_admin() or public.is_sup(project_id) or public.is_member(project_id));
drop policy if exists r_write on public.records;
create policy r_write on public.records for insert with check ((public.is_sup(project_id) or public.is_member(project_id)) and by_tel = public.my_tel());
drop policy if exists r_update on public.records;
create policy r_update on public.records for update using (public.is_sup(project_id) or public.is_member(project_id)) with check (by_tel = public.my_tel());

-- ---------- photo storage ----------
insert into storage.buckets (id, name, public) values ('photos','photos', false) on conflict (id) do nothing;
drop policy if exists ph_read on storage.objects;
create policy ph_read on storage.objects for select using (bucket_id = 'photos' and (public.is_admin() or public.is_sup(split_part(name,'/',1)) or public.is_member(split_part(name,'/',1))));
drop policy if exists ph_write on storage.objects;
create policy ph_write on storage.objects for insert with check (bucket_id = 'photos' and (public.is_sup(split_part(name,'/',1)) or public.is_member(split_part(name,'/',1))));

-- ---------- API access (needed when "grant API access to new tables" is off) ----------
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.profiles, public.projects, public.members, public.records to authenticated;
grant select on public.resets to authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.has_admin(), public.sup_waiting(text), public.request_reset(text,text) to anon, authenticated;
grant execute on function public.decide_reset(text,boolean), public.member_people(text), public.reset_requests(), public.is_admin(), public.is_sup(text), public.is_member(text), public.my_tel() to authenticated;
