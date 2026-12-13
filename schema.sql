-- MasonOffice: run this once in Supabase → SQL Editor.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null,
  plan text not null default 'basic' check (plan in ('basic','plus','premium')),
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.payment_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  plan text not null check (plan in ('plus','premium')),
  status text not null default 'pending' check (status in ('pending','confirmed','rejected')),
  created_at timestamptz not null default now()
);

create table if not exists public.free_links (
  code text primary key,
  plan text not null check (plan in ('plus','premium')),
  max_uses int not null default 1 check (max_uses > 0),
  created_at timestamptz not null default now()
);

create table if not exists public.free_redemptions (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  code text not null references public.free_links(code) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.documents (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  doc text,
  sheet jsonb not null default '{}'::jsonb,
  slides jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);

-- Admin check (security definer avoids RLS recursion)
create or replace function public.is_admin() returns boolean
language sql security definer set search_path = public stable as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
$$;

-- New sign-ups get a profile. The very first account becomes the admin.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, username, is_admin)
  values (new.id, lower(new.raw_user_meta_data->>'username'),
          not exists (select 1 from public.profiles));
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Row level security
alter table public.profiles          enable row level security;
alter table public.payment_requests  enable row level security;
alter table public.free_links        enable row level security;
alter table public.free_redemptions  enable row level security;
alter table public.documents         enable row level security;

create policy "profiles: read own or admin" on public.profiles
  for select using (id = auth.uid() or public.is_admin());
create policy "profiles: admin update" on public.profiles
  for update using (public.is_admin());

create policy "requests: read own or admin" on public.payment_requests
  for select using (user_id = auth.uid() or public.is_admin());
create policy "requests: insert own pending" on public.payment_requests
  for insert with check (user_id = auth.uid() and status = 'pending');
create policy "requests: admin update" on public.payment_requests
  for update using (public.is_admin());

create policy "links: admin only" on public.free_links
  for all using (public.is_admin()) with check (public.is_admin());

create policy "redemptions: read own or admin" on public.free_redemptions
  for select using (user_id = auth.uid() or public.is_admin());

create policy "documents: own" on public.documents
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Redeem a free link (checked on the server, so it can't be faked)
create or replace function public.redeem_link(p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare l public.free_links; used int; cur text;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  select * into l from public.free_links where code = upper(p_code);
  if not found then raise exception 'That free link is not valid.'; end if;
  if exists (select 1 from public.free_redemptions where user_id = auth.uid()) then
    raise exception 'You already used a free link.'; end if;
  select count(*) into used from public.free_redemptions where code = l.code;
  if used >= l.max_uses then raise exception 'That free link has no uses left.'; end if;
  insert into public.free_redemptions (user_id, code) values (auth.uid(), l.code);
  select plan into cur from public.profiles where id = auth.uid();
  if (case l.plan when 'premium' then 2 when 'plus' then 1 else 0 end)
   > (case cur   when 'premium' then 2 when 'plus' then 1 else 0 end) then
    update public.profiles set plan = l.plan where id = auth.uid();
  end if;
  return l.plan;
end $$;

-- Admin confirms a Venmo payment: marks it confirmed and upgrades the user
create or replace function public.confirm_payment(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.payment_requests;
begin
  if not public.is_admin() then raise exception 'Admins only.'; end if;
  select * into r from public.payment_requests where id = p_id;
  if not found then raise exception 'Request not found.'; end if;
  update public.payment_requests set status = 'confirmed' where id = p_id;
  update public.profiles set plan = r.plan where id = r.user_id;
end $$;

revoke all on function public.redeem_link(text)   from public;
revoke all on function public.confirm_payment(uuid) from public;
grant execute on function public.redeem_link(text)   to authenticated;
grant execute on function public.confirm_payment(uuid) to authenticated;
