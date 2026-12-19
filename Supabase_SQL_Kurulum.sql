-- Kurban Hisse Programı: Supabase kurulum SQL'i
-- Supabase Dashboard > SQL Editor bölümünde bir kez çalıştırın.
-- Bu dosya service_role/secret anahtar gerektirmez.

create extension if not exists pgcrypto;

-- Yönetici listesi: auth.users içindeki kullanıcı ID'si buraya eklenir.
create table if not exists public.kurban_adminleri (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create or replace function public.kurban_yoneticisi_mi()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.kurban_adminleri a
    where a.user_id = auth.uid()
  );
$$;

revoke all on function public.kurban_yoneticisi_mi() from public;
grant execute on function public.kurban_yoneticisi_mi() to anon, authenticated;

-- Poster ve uygulama ayarları
create table if not exists public.kurban_ayarlar (
  id integer primary key default 1 check (id = 1),
  ayarlar jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
insert into public.kurban_ayarlar (id, ayarlar)
values (1, '{
  "theme":"theme-zumrut",
  "ornament":"orn-1",
  "fontFamily":"\u0027Amiri\u0027, Georgia, serif",
  "topQuote":"Sadaka malı eksiltmez; bilakis bereketlendirir.",
  "bottomQuote":"Allah yaptığınız hayırları ve kurbanlarınızı kabul eylesin.",
  "title":"Regaip Kandili",
  "subtitle":"Peygamber Efendimiz (s.a.v.) Niyetine Kurban",
  "org":"Erenler Talebelere Yardım Derneği",
  "iban":"TR65 0020 6000 3401 8734 4100 01",
  "payPrice":1000,
  "hissePrice":18000,
  "colCount":7,
  "rowCount":18,
  "colHeaders":{},
  "showPaidOnPoster":false
}'::jsonb)
on conflict (id) do nothing;

-- Onaylanmış kurban payları
create table if not exists public.kurban_paylari (
  hucre_anahtari text primary key,
  hisse_no integer not null check (hisse_no between 1 and 15),
  hisse_adi text,
  sira_no integer not null check (sira_no between 1 and 50),
  ad_soyad text not null check (char_length(trim(ad_soyad)) between 2 and 120),
  telefon text,
  referans_adi text,
  odeme_durumu boolean not null default false,
  guncelleme_tarihi timestamptz not null default now(),
  constraint kurban_paylari_hisse_sira_unique unique (hisse_no, sira_no)
);

-- Herkese yalnızca poster için gereken alanları gösteren görünüm.
-- Telefon ve referans bilgileri bu görünümde yer almaz.
create or replace view public.kurban_paylari_public
with (security_invoker = false)
as
select hucre_anahtari, hisse_no, hisse_adi, sira_no, ad_soyad, odeme_durumu
from public.kurban_paylari;

-- Herkese açık başvuru kuyruğu. Vatandaş yalnızca başvuru ekleyebilir.
create table if not exists public.kurban_basvurular (
  id uuid primary key default gen_random_uuid(),
  hisse_no integer not null check (hisse_no between 1 and 15),
  pay_adedi integer not null check (pay_adedi between 1 and 18),
  ad_soyad text not null check (char_length(trim(ad_soyad)) between 2 and 120),
  telefon text not null default '' check (char_length(telefon) <= 30),
  referans_adi text not null default '' check (char_length(referans_adi) <= 120),
  durum text not null default 'bekliyor' check (durum in ('bekliyor','onaylandi','reddedildi')),
  created_at timestamptz not null default now()
);

alter table public.kurban_adminleri enable row level security;
alter table public.kurban_ayarlar enable row level security;
alter table public.kurban_paylari enable row level security;
alter table public.kurban_basvurular enable row level security;

-- Admin kendi üyelik satırını doğrulayabilir; üye ekleyemez/silemez.
drop policy if exists "admin kendi kaydini okuyabilir" on public.kurban_adminleri;
create policy "admin kendi kaydini okuyabilir" on public.kurban_adminleri
for select to authenticated using (user_id = auth.uid());

-- Ayarlar herkesçe okunabilir, yalnızca admin değiştirebilir.
drop policy if exists "ayarlar herkese acik okunur" on public.kurban_ayarlar;
create policy "ayarlar herkese acik okunur" on public.kurban_ayarlar
for select to anon, authenticated using (true);
drop policy if exists "ayarlar admin yonetir" on public.kurban_ayarlar;
create policy "ayarlar admin yonetir" on public.kurban_ayarlar
for all to authenticated using (public.kurban_yoneticisi_mi()) with check (public.kurban_yoneticisi_mi());

-- Ana pay tablosu yalnızca admin tarafından okunur/değiştirilir.
drop policy if exists "paylari admin yonetir" on public.kurban_paylari;
create policy "paylari admin yonetir" on public.kurban_paylari
for all to authenticated using (public.kurban_yoneticisi_mi()) with check (public.kurban_yoneticisi_mi());

-- Herkes başvuru gönderebilir; listeleme ve durum değiştirme yalnızca admin.
drop policy if exists "herkes basvuru ekleyebilir" on public.kurban_basvurular;
create policy "herkes basvuru ekleyebilir" on public.kurban_basvurular
for insert to anon, authenticated with check (
  durum = 'bekliyor'
  and hisse_no between 1 and 15
  and pay_adedi between 1 and 18
  and char_length(trim(ad_soyad)) between 2 and 120
);
drop policy if exists "basvurulari admin okuyup yonetir" on public.kurban_basvurular;
create policy "basvurulari admin okuyup yonetir" on public.kurban_basvurular
for all to authenticated using (public.kurban_yoneticisi_mi()) with check (public.kurban_yoneticisi_mi());

-- API izinleri
 grant select on public.kurban_ayarlar to anon, authenticated;
 grant select on public.kurban_paylari_public to anon, authenticated;
 grant insert on public.kurban_basvurular to anon, authenticated;
 grant select, insert, update, delete on public.kurban_paylari to authenticated;
 grant select, update on public.kurban_basvurular to authenticated;
 grant select on public.kurban_adminleri to authenticated;
 grant insert, update on public.kurban_ayarlar to authenticated;

-- Yönetici hesabı oluşturma:
-- 1) Supabase Dashboard > Authentication > Users bölümünden kullanıcı oluşturun.
-- 2) Kullanıcının UUID'sini aşağıdaki sorguya yazıp SQL Editor'de çalıştırın:
-- insert into public.kurban_adminleri (user_id) values ('AUTH-USER-UUID');
