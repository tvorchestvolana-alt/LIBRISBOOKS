-- LIBRISBOOKS: выполнить в SQL Editor отдельного проекта Supabase.
-- Не меняет таблицы книжного ежедневника.
begin;
create table if not exists public.libris_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.libris_admins enable row level security;
revoke all on public.libris_admins from anon, authenticated;
create or replace function public.is_libris_admin() returns boolean
language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.libris_admins where user_id = (select auth.uid())) $$;
revoke all on function public.is_libris_admin() from public;
grant execute on function public.is_libris_admin() to authenticated;
create table if not exists public.libris_books (
  id uuid primary key,
  data jsonb not null check (jsonb_typeof(data) = 'object'),
  published boolean not null default false,
  updated_at timestamptz not null default now(),
  constraint libris_published_content check (not published or (coalesce(length(trim(data->>'title')),0)>0 and coalesce(length(trim(data->>'author')),0)>0 and coalesce(data->>'coverPath','')<>'' and case when jsonb_typeof(data->'files')='array' then jsonb_array_length(data->'files')>0 else false end))
);
alter table public.libris_books enable row level security;
revoke all on public.libris_books from anon, authenticated;
grant select on public.libris_books to anon, authenticated;
grant insert, update, delete on public.libris_books to authenticated;
drop policy if exists libris_public_read on public.libris_books;
create policy libris_public_read on public.libris_books for select to anon, authenticated using (published);
drop policy if exists libris_admin_all on public.libris_books;
create policy libris_admin_all on public.libris_books for all to authenticated using ((select public.is_libris_admin())) with check ((select public.is_libris_admin()));
insert into storage.buckets (id,name,public,file_size_limit) values ('libris-files','libris-files',false,52428800)
on conflict (id) do update set public=false,file_size_limit=52428800;
drop policy if exists libris_files_read_published on storage.objects;
create policy libris_files_read_published on storage.objects for select to anon, authenticated using (
  bucket_id='libris-files' and exists (
    select 1 from public.libris_books b where b.published
    and b.id::text = split_part(storage.objects.name,'/',1)
    and (b.data->>'coverPath'=storage.objects.name or exists (
      select 1 from jsonb_array_elements(case when jsonb_typeof(b.data->'files')='array' then b.data->'files' else '[]'::jsonb end) f
      where f->>'path'=storage.objects.name
    ))
  )
);
drop policy if exists libris_files_admin on storage.objects;
create policy libris_files_admin on storage.objects for all to authenticated
using (bucket_id='libris-files' and (select public.is_libris_admin()))
with check (bucket_id='libris-files' and (select public.is_libris_admin()));
commit;
-- После создания пользователя в Authentication > Users выполнить отдельно:
-- insert into public.libris_admins(user_id) values ('UUID_ПОЛЬЗОВАТЕЛЯ') on conflict do nothing;
