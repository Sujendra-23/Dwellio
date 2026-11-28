-- Accounts and delivery profiles only. Room projects/photos are never uploaded.
begin;
create table public.delivery_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 80),
  country text not null check (country ~ '^[A-Z]{2}$'),
  address_line1 text not null check (char_length(address_line1) between 3 and 160),
  address_line2 text not null default '' check (char_length(address_line2) <= 160),
  city text not null check (char_length(city) between 1 and 100),
  region text not null default '' check (char_length(region) <= 100),
  postal_code text not null default '' check (char_length(postal_code) <= 20),
  updated_at timestamptz not null default now(),
  check (country <> 'IN' or postal_code ~ '^[1-9][0-9]{5}$'),
  check (country <> 'US' or postal_code ~ '^[0-9]{5}(-[0-9]{4})?$')
);
alter table public.delivery_profiles enable row level security;
revoke all on public.delivery_profiles from anon, authenticated;
grant select, insert, update, delete on public.delivery_profiles to authenticated;
create policy "Read own delivery profile" on public.delivery_profiles for select to authenticated using (id = (select auth.uid()));
create policy "Create own delivery profile" on public.delivery_profiles for insert to authenticated with check (id = (select auth.uid()));
create policy "Update own delivery profile" on public.delivery_profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy "Remove own delivery profile" on public.delivery_profiles for delete to authenticated using (id = (select auth.uid()));
create or replace function public.delivery_profile_timestamp() returns trigger
language plpgsql set search_path = '' as $$ begin new.updated_at = now(); return new; end $$;
create trigger delivery_profile_timestamp before update on public.delivery_profiles for each row execute function public.delivery_profile_timestamp();
commit;
