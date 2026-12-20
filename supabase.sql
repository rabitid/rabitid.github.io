-- RABit · skema database Supabase
-- Cara pakai: buka Supabase > SQL Editor > New query, tempel seluruh isi file ini, lalu tekan Run.
-- File ini aman dijalankan ulang, misalnya saat ada versi baru.

-- Cegah bentrok dengan tabel lain bernama sama di proyek yang sudah dipakai aplikasi lain.
do $$
declare t text;
begin
  foreach t in array array['companies','members','projects','rabs','katalog','paket','notif'] loop
    if to_regclass('public.' || t) is not null and not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = t and column_name = 'version'
    ) then
      raise exception 'Tabel public.% sudah ada dan bukan milik RABit. Buat proyek Supabase baru khusus RABit.', t;
    end if;
  end loop;
end $$;

create extension if not exists pgcrypto with schema extensions;

-- ===================== Tabel =====================

create table if not exists public.companies (
  id uuid primary key default gen_random_uuid(),
  settings jsonb not null default '{}'::jsonb,
  seq integer not null default 1,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table if not exists public.members (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('direktur','finance','staf')),
  aktif boolean not null default true,
  data jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  primary key (company_id, user_id),
  unique (user_id)
);

create table if not exists public.projects (
  company_id uuid not null references public.companies(id) on delete cascade,
  id text not null,
  anggota uuid[] not null default '{}',
  data jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  primary key (company_id, id)
);

create table if not exists public.rabs (
  company_id uuid not null references public.companies(id) on delete cascade,
  id text not null,
  proj text not null,
  created_by uuid not null,
  status text not null default 'draft'
    check (status in ('draft','finance','direktur','revisi','disetujui','ditolak')),
  data jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  primary key (company_id, id)
);
create index if not exists rabs_proj_idx on public.rabs (company_id, proj);

create table if not exists public.katalog (
  company_id uuid not null references public.companies(id) on delete cascade,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  primary key (company_id, id)
);

create table if not exists public.paket (
  company_id uuid not null references public.companies(id) on delete cascade,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  primary key (company_id, id)
);

create table if not exists public.notif (
  company_id uuid not null references public.companies(id) on delete cascade,
  id text not null,
  to_user uuid not null,
  data jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  primary key (company_id, id)
);
create index if not exists notif_to_idx on public.notif (to_user, created_at desc);

-- ===================== Fungsi bantu =====================

create or replace function public.rabit_company() returns uuid
language sql stable security definer set search_path = public as $$
  select company_id from public.members where user_id = auth.uid() and aktif limit 1
$$;

create or replace function public.rabit_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.members where user_id = auth.uid() and aktif limit 1
$$;

create or replace function public.rabit_in_project(p_company uuid, p_proj text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.projects
    where company_id = p_company and id = p_proj and auth.uid() = any(anggota)
  )
$$;

create or replace function public.rabit_is_member(p_company uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.members where company_id = p_company and user_id = p_user)
$$;

create or replace function public.rabit_num(p text) returns numeric
language plpgsql immutable as $$
begin
  return coalesce(p::numeric, 0);
exception when others then
  return 0;
end $$;

-- Riwayat dan komentar hanya boleh ditambah, dan entri baru harus atas nama pengguna yang sedang masuk.
create or replace function public.rabit_append_only(p_new jsonb, p_old jsonb) returns boolean
language sql stable set search_path = public as $$
  select coalesce(p_new, '[]'::jsonb) @> coalesce(p_old, '[]'::jsonb)
     and not exists (
       select 1 from jsonb_array_elements(coalesce(p_new, '[]'::jsonb)) e
       where not (coalesce(p_old, '[]'::jsonb) @> jsonb_build_array(e))
         and coalesce(e ->> 'uid', '') <> coalesce(auth.uid()::text, '')
     )
$$;

-- Nomor versi naik setiap kali baris berubah. Dipakai aplikasi untuk mendeteksi perubahan bersamaan.
create or replace function public.rabit_touch() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' then
    new.version := old.version + 1;
  else
    new.version := 1;
  end if;
  new.updated_at := now();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['companies','members','projects','rabs','katalog','paket','notif'] loop
    execute format('drop trigger if exists rabit_touch on public.%I', t);
    execute format('create trigger rabit_touch before insert or update on public.%I for each row execute function public.rabit_touch()', t);
  end loop;
end $$;

-- Hanya direktur yang mengubah peran atau status akun. Direktur tidak bisa menurunkan perannya sendiri.
create or replace function public.rabit_members_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- Perubahan dari dashboard Supabase atau secret key tidak dibatasi.
  if auth.uid() is null then
    return new;
  end if;
  if new.company_id <> old.company_id or new.user_id <> old.user_id then
    raise exception 'Perubahan akun tidak diizinkan';
  end if;
  if (new.role <> old.role or new.aktif <> old.aktif) then
    if public.rabit_role() is distinct from 'direktur' then
      raise exception 'Hanya direktur yang dapat mengubah peran atau status akun';
    end if;
    if old.user_id = auth.uid() then
      raise exception 'Anda tidak dapat mengubah peran atau menonaktifkan akun sendiri';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists rabit_members_guard on public.members;
create trigger rabit_members_guard before update on public.members
  for each row execute function public.rabit_members_guard();

-- Alur persetujuan dijaga di server: staf, finance, dan direktur hanya bisa mengubah status sesuai perannya.
create or replace function public.rabit_rab_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  r text := public.rabit_role();
  tot numeric;
  lim numeric;
  ppn numeric;
begin
  if auth.uid() is null then
    return new;
  end if;
  if r is null then
    raise exception 'Akun Anda tidak aktif';
  end if;

  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid() then
      raise exception 'Pembuat RAB tidak sesuai';
    end if;
    if r = 'staf' and new.status not in ('draft','finance') then
      raise exception 'Status RAB tidak diizinkan';
    end if;
    if r = 'staf' and jsonb_array_length(coalesce(new.data -> 'cair', '[]'::jsonb)) > 0 then
      raise exception 'Pencairan dana hanya dicatat oleh finance';
    end if;
    if not public.rabit_append_only(new.data -> 'log', null) or not public.rabit_append_only(new.data -> 'kom', null) then
      raise exception 'Riwayat dan komentar harus atas nama Anda sendiri';
    end if;
    return new;
  end if;

  if new.created_by <> old.created_by then
    raise exception 'Pembuat RAB tidak dapat diubah';
  end if;
  if not public.rabit_append_only(new.data -> 'log', old.data -> 'log') then
    raise exception 'Riwayat RAB tidak dapat diubah atau dihapus';
  end if;
  if not public.rabit_append_only(new.data -> 'kom', old.data -> 'kom') then
    raise exception 'Komentar orang lain tidak dapat diubah atau dihapus';
  end if;

  if r = 'staf' then
    if new.status <> old.status
       and not (old.status in ('draft','revisi') and new.status in ('draft','finance')) then
      raise exception 'Staf tidak dapat mengubah status RAB ini';
    end if;
    if old.status not in ('draft','revisi') then
      if (new.data -> 'items') is distinct from (old.data -> 'items') then
        raise exception 'Rincian RAB yang sudah diajukan tidak dapat diubah staf';
      end if;
      if new.proj <> old.proj then
        raise exception 'Proyek RAB yang sudah diajukan tidak dapat diubah';
      end if;
    end if;
    if (new.data -> 'cair') is distinct from (old.data -> 'cair') then
      raise exception 'Pencairan dana hanya dicatat oleh finance';
    end if;
  elsif r = 'finance' then
    if new.status <> old.status then
      if old.status = 'finance' and new.status in ('direktur','revisi') then
        null;
      elsif old.status = 'finance' and new.status = 'disetujui' then
        select public.rabit_num(settings ->> 'batas'), public.rabit_num(settings ->> 'ppn')
          into lim, ppn
          from public.companies where id = new.company_id;
        select coalesce(sum(public.rabit_num(x ->> 'vol') * public.rabit_num(x ->> 'harga')), 0)
          into tot
          from jsonb_array_elements(coalesce(new.data -> 'items', '[]'::jsonb)) x;
        if coalesce(new.data ->> 'ppn', 'false') = 'true' then
          tot := tot + round(tot * ppn / 100);
        end if;
        if lim <= 0 or tot > lim + 0.5 then
          raise exception 'Nilai RAB melebihi batas persetujuan finance, jadi harus disetujui direktur';
        end if;
      else
        raise exception 'Finance tidak dapat mengubah status RAB ini';
      end if;
    end if;
  end if;
  return new;
end $$;

drop trigger if exists rabit_rab_guard on public.rabs;
create trigger rabit_rab_guard before insert or update on public.rabs
  for each row execute function public.rabit_rab_guard();

-- ===================== Fungsi yang dipanggil aplikasi =====================

create or replace function public.rabit_create_company(p_settings jsonb, p_nama text, p_jab text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  cid uuid;
  em text;
begin
  if auth.uid() is null then
    raise exception 'Silakan masuk terlebih dahulu';
  end if;
  if exists (select 1 from public.members where user_id = auth.uid()) then
    raise exception 'Akun ini sudah terdaftar di sebuah perusahaan';
  end if;
  if coalesce(trim(p_nama), '') = '' then
    raise exception 'Nama wajib diisi';
  end if;
  select email into em from auth.users where id = auth.uid();
  insert into public.companies (settings) values (coalesce(p_settings, '{}'::jsonb)) returning id into cid;
  insert into public.members (company_id, user_id, role, data)
  values (cid, auth.uid(), 'direktur',
          jsonb_build_object('nama', trim(p_nama), 'jab', coalesce(nullif(trim(p_jab), ''), 'Direktur'), 'email', em));
  return cid;
end $$;

create or replace function public.rabit_next_no(p_company uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if p_company is distinct from public.rabit_company() then
    raise exception 'Tidak diizinkan';
  end if;
  update public.companies set seq = seq + 1 where id = p_company returning seq - 1 into n;
  return n;
end $$;

-- Menambahkan akun yang emailnya sudah terdaftar (misalnya pernah dihapus dari tim lalu ditambahkan lagi).
create or replace function public.rabit_add_member(p_email text, p_role text, p_nama text, p_jab text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  cid uuid := public.rabit_company();
  uid uuid;
  ucid uuid;
begin
  if public.rabit_role() is distinct from 'direktur' then
    raise exception 'Hanya direktur yang dapat menambah anggota tim';
  end if;
  if p_role not in ('direktur','finance','staf') then
    raise exception 'Peran tidak dikenal';
  end if;
  select id into uid from auth.users where lower(email) = lower(trim(p_email)) limit 1;
  if uid is null then
    raise exception 'Akun dengan email ini belum ada';
  end if;
  if uid = auth.uid() then
    raise exception 'Ini akun Anda sendiri';
  end if;
  select company_id into ucid from public.members where user_id = uid;
  if ucid is not null and ucid <> cid then
    raise exception 'Email ini sudah dipakai di perusahaan lain';
  end if;
  if ucid is null then
    insert into public.members (company_id, user_id, role, data)
    values (cid, uid, p_role, jsonb_build_object('nama', p_nama, 'jab', p_jab, 'email', lower(trim(p_email))));
  else
    update public.members
       set role = p_role, aktif = true,
           data = data || jsonb_build_object('nama', p_nama, 'jab', p_jab, 'email', lower(trim(p_email)))
     where user_id = uid;
  end if;
  return uid;
end $$;

-- Direktur dapat mengganti kata sandi anggota timnya, misalnya saat staf lupa kata sandi.
create or replace function public.rabit_set_password(p_user uuid, p_password text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if length(coalesce(p_password, '')) < 6 then
    raise exception 'Kata sandi minimal 6 karakter';
  end if;
  if public.rabit_role() is distinct from 'direktur'
     or not exists (select 1 from public.members where user_id = p_user and company_id = public.rabit_company()) then
    raise exception 'Tidak diizinkan';
  end if;
  update auth.users
     set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf', 10)),
         updated_at = now()
   where id = p_user;
end $$;

-- ===================== Hak akses (Row Level Security) =====================

alter table public.companies enable row level security;
alter table public.members enable row level security;
alter table public.projects enable row level security;
alter table public.rabs enable row level security;
alter table public.katalog enable row level security;
alter table public.paket enable row level security;
alter table public.notif enable row level security;

drop policy if exists "companies baca" on public.companies;
create policy "companies baca" on public.companies for select to authenticated
  using (id = (select public.rabit_company()));
drop policy if exists "companies ubah" on public.companies;
create policy "companies ubah" on public.companies for update to authenticated
  using (id = (select public.rabit_company()) and (select public.rabit_role()) = 'direktur')
  with check (id = (select public.rabit_company()) and (select public.rabit_role()) = 'direktur');

drop policy if exists "members baca" on public.members;
create policy "members baca" on public.members for select to authenticated
  using (company_id = (select public.rabit_company()));
drop policy if exists "members tambah" on public.members;
create policy "members tambah" on public.members for insert to authenticated
  with check (company_id = (select public.rabit_company()) and (select public.rabit_role()) = 'direktur');
drop policy if exists "members ubah" on public.members;
create policy "members ubah" on public.members for update to authenticated
  using (company_id = (select public.rabit_company()) and ((select public.rabit_role()) = 'direktur' or user_id = (select auth.uid())))
  with check (company_id = (select public.rabit_company()));

drop policy if exists "projects baca" on public.projects;
create policy "projects baca" on public.projects for select to authenticated
  using (company_id = (select public.rabit_company())
         and ((select public.rabit_role()) in ('direktur','finance') or (select auth.uid()) = any(anggota)));
drop policy if exists "projects kelola" on public.projects;
create policy "projects kelola" on public.projects for all to authenticated
  using (company_id = (select public.rabit_company()) and (select public.rabit_role()) = 'direktur')
  with check (company_id = (select public.rabit_company()) and (select public.rabit_role()) = 'direktur');

drop policy if exists "rabs baca" on public.rabs;
create policy "rabs baca" on public.rabs for select to authenticated
  using (company_id = (select public.rabit_company())
         and ((select public.rabit_role()) in ('direktur','finance') or public.rabit_in_project(company_id, proj)));
drop policy if exists "rabs tambah" on public.rabs;
create policy "rabs tambah" on public.rabs for insert to authenticated
  with check (company_id = (select public.rabit_company())
              and ((select public.rabit_role()) in ('direktur','finance') or public.rabit_in_project(company_id, proj)));
drop policy if exists "rabs ubah" on public.rabs;
create policy "rabs ubah" on public.rabs for update to authenticated
  using (company_id = (select public.rabit_company())
         and ((select public.rabit_role()) in ('direktur','finance') or public.rabit_in_project(company_id, proj)))
  with check (company_id = (select public.rabit_company())
              and ((select public.rabit_role()) in ('direktur','finance') or public.rabit_in_project(company_id, proj)));
drop policy if exists "rabs hapus draf" on public.rabs;
create policy "rabs hapus draf" on public.rabs for delete to authenticated
  using (company_id = (select public.rabit_company()) and status = 'draft'
         and ((select public.rabit_role()) = 'direktur' or public.rabit_in_project(company_id, proj)));

drop policy if exists "katalog baca" on public.katalog;
create policy "katalog baca" on public.katalog for select to authenticated
  using (company_id = (select public.rabit_company()));
drop policy if exists "katalog kelola" on public.katalog;
create policy "katalog kelola" on public.katalog for all to authenticated
  using (company_id = (select public.rabit_company()) and (select public.rabit_role()) in ('direktur','finance'))
  with check (company_id = (select public.rabit_company()) and (select public.rabit_role()) in ('direktur','finance'));

drop policy if exists "paket baca" on public.paket;
create policy "paket baca" on public.paket for select to authenticated
  using (company_id = (select public.rabit_company()));
drop policy if exists "paket kelola" on public.paket;
create policy "paket kelola" on public.paket for all to authenticated
  using (company_id = (select public.rabit_company()) and (select public.rabit_role()) in ('direktur','finance'))
  with check (company_id = (select public.rabit_company()) and (select public.rabit_role()) in ('direktur','finance'));

drop policy if exists "notif baca" on public.notif;
create policy "notif baca" on public.notif for select to authenticated
  using (to_user = (select auth.uid()) and company_id = (select public.rabit_company()));
drop policy if exists "notif kirim" on public.notif;
create policy "notif kirim" on public.notif for insert to authenticated
  with check (company_id = (select public.rabit_company()) and public.rabit_is_member(company_id, to_user));
drop policy if exists "notif ubah" on public.notif;
create policy "notif ubah" on public.notif for update to authenticated
  using (to_user = (select auth.uid())) with check (to_user = (select auth.uid()));
drop policy if exists "notif hapus" on public.notif;
create policy "notif hapus" on public.notif for delete to authenticated
  using (to_user = (select auth.uid()));

grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.companies, public.members, public.projects, public.rabs, public.katalog, public.paket, public.notif
  to authenticated;
revoke all on
  public.companies, public.members, public.projects, public.rabs, public.katalog, public.paket, public.notif
  from anon;

revoke execute on function public.rabit_create_company(jsonb, text, text) from public, anon;
revoke execute on function public.rabit_next_no(uuid) from public, anon;
revoke execute on function public.rabit_add_member(text, text, text, text) from public, anon;
revoke execute on function public.rabit_set_password(uuid, text) from public, anon;
grant execute on function public.rabit_company() to authenticated;
grant execute on function public.rabit_role() to authenticated;
grant execute on function public.rabit_in_project(uuid, text) to authenticated;
grant execute on function public.rabit_is_member(uuid, uuid) to authenticated;
grant execute on function public.rabit_append_only(jsonb, jsonb) to authenticated;
grant execute on function public.rabit_create_company(jsonb, text, text) to authenticated;
grant execute on function public.rabit_next_no(uuid) to authenticated;
grant execute on function public.rabit_add_member(text, text, text, text) to authenticated;
grant execute on function public.rabit_set_password(uuid, text) to authenticated;

-- ===================== Penyimpanan foto =====================
-- Folder: <id perusahaan>/set/... untuk kop surat, <id perusahaan>/rab/<id proyek>/... untuk foto RAB.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('rabit', 'rabit', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
  set file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.rabit_can_file(p_name text, p_write boolean) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when public.rabit_company() is null then false
    when split_part(p_name, '/', 1) <> public.rabit_company()::text then false
    when split_part(p_name, '/', 2) = 'set' then (not p_write) or public.rabit_role() = 'direktur'
    when split_part(p_name, '/', 2) = 'rab' then
      public.rabit_role() in ('direktur','finance')
      or public.rabit_in_project(public.rabit_company(), split_part(p_name, '/', 3))
    else false
  end
$$;
grant execute on function public.rabit_can_file(text, boolean) to authenticated;

drop policy if exists "rabit baca file" on storage.objects;
create policy "rabit baca file" on storage.objects for select to authenticated
  using (bucket_id = 'rabit' and public.rabit_can_file(name, false));
drop policy if exists "rabit unggah file" on storage.objects;
create policy "rabit unggah file" on storage.objects for insert to authenticated
  with check (bucket_id = 'rabit' and public.rabit_can_file(name, true));

-- ===================== Pembaruan otomatis antar HP =====================

do $$
declare t text;
begin
  foreach t in array array['companies','members','projects','rabs','katalog','paket','notif'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
              when undefined_object then null;
    end;
  end loop;
end $$;
