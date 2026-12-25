-- Tanqib update 2: the platform admin signs in with a real e-mail so the password can be recovered by e-mail.
-- Paste all of this into Supabase: SQL Editor > New query > Run.

-- 1) start the accounts again (test server only): removes every account so the admin can be created afresh
delete from auth.users;

-- 2) keep the admin's e-mail and take the mobile number from the sign-up data
alter table public.profiles add column if not exists email text;

create or replace function public.on_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare t text := coalesce(nullif(new.raw_user_meta_data->>'tel',''), split_part(new.email,'@',1));
begin
  insert into public.profiles(id, tel, name, nid, is_admin, email)
  values (new.id, t, coalesce(new.raw_user_meta_data->>'name',''), coalesce(new.raw_user_meta_data->>'nid',''),
          not exists(select 1 from public.profiles where is_admin),
          case when new.email like '%@tanqib.app' then null else new.email end)
  on conflict (id) do nothing;
  update public.members set st = 'pending' where tel = t and st = 'invited';
  return new;
end $$;

-- 3) the sign-in screen asks which e-mail belongs to a mobile number
create or replace function public.login_email(p_tel text) returns text language sql stable security definer set search_path=public,auth as
$$ select coalesce((select u.email from auth.users u join public.profiles p on p.id = u.id where p.tel = p_tel limit 1), p_tel || '@tanqib.app') $$;
grant execute on function public.login_email(text) to anon, authenticated;
-- (applied on the test server 25 Dec 2026, with the API grants added at the end of schema.sql)
