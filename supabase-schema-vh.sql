-- APP VẬN HÀNH ĐƠN (tiền tố vh_ / vh-) — Monsieur Claude soạn 09/12/2026.
-- !! 14/12/2026: phần đăng nhập (vh__vai, vh__ten, vh__la_nv, vh_dat_ma) đã thay bằng supabase-schema-vh-tk.sql (tài khoản riêng của app,
-- bỏ tài khoản app MKT). Chạy lại file này thì PHẢI chạy lại supabase-schema-vh-tk.sql ngay sau.
-- Luồng: Sale lên đơn (tự lấy từ kiot_orders, KHÔNG ghi gì vào bảng Kiot) → kho đóng hàng → gửi vận chuyển → đã giao / hoàn.
-- Đọc: kiot_orders (bảng của app MKT/Sale — CHỈ ĐỌC). Ghi: chỉ vh_* + bucket Storage vh-don.
--
-- VÀO APP (anh chốt 09/12: "mã dùng chung hết cho nhân sự, 1 vị trí chung thôi" — bỏ mã XEM riêng):
--   mã chung (vh_ma.vai = 'kho') → xem + cập nhật bước, khai mã vận đơn, tải / gỡ ảnh video (30 phút), thấy địa chỉ giao
--   (nhánh 'xem' trong hàm còn giữ nhưng không còn mã nào ra vai 'xem')
--   tài khoản app MKT (Edge Function dang-nhap) → toàn quyền + tiền + đổi mã (quản trị)
--   Không mã → không thấy gì. Sai mã 10 lần / 15 phút / IP → khoá IP đó 15 phút.
-- Bảng bật RLS, không policy: mọi thao tác qua hàm bên dưới / Edge Function vh-api (ảnh / video).
-- Chạy lại được nhiều lần.

create extension if not exists pgcrypto with schema extensions;

-- ── Bảng ────────────────────────────────────────────────────────────────────
create table if not exists public.vh_don (            -- 1 dòng / mã đơn đặt hàng Kiot đã có thao tác kho
  ma_dh         text primary key,                     -- = kiot_orders.code (DHxxxxx)
  buoc          text not null default 'cho_dong'
                check (buoc in ('cho_dong','da_dong','da_gui','da_giao','hoan')),
  hang_vc       text,                                 -- mã hãng vận chuyển (danh sách ở index.html: HANG)
  ma_van_don    text,
  ghi_chu       text,
  cap_nhat_luc  timestamptz not null default now(),
  cap_nhat_boi  text
);
create index if not exists vh_don_mvd_idx on public.vh_don (ma_van_don);

create table if not exists public.vh_buoc (           -- nhật ký từng lần cập nhật (truy vết)
  id          bigserial primary key,
  ma_dh       text not null,
  buoc        text not null,
  hang_vc     text,
  ma_van_don  text,
  ghi_chu     text,
  nguoi       text,
  nguoi_id    text,                                   -- app_user_id (tài khoản) hoặc 'kho' (mã kho)
  luc         timestamptz not null default now()
);
create index if not exists vh_buoc_ma_idx on public.vh_buoc (ma_dh, luc);

create table if not exists public.vh_tep (            -- ảnh / video gắn với đơn (tệp ở bucket vh-don)
  id          bigserial primary key,
  ma_dh       text not null,
  giai_doan   text not null check (giai_doan in ('dong','gui','khac')),
  kieu        text not null check (kieu in ('anh','video')),
  duong_dan   text not null unique,                   -- <ma_dh>/<giai_doan>-<giờ VN>-<ngẫu nhiên>.<đuôi>
  kich_thuoc  bigint,
  nguoi       text,
  nguoi_id    text,
  luc         timestamptz not null default now()
);
create index if not exists vh_tep_ma_idx on public.vh_tep (ma_dh);

create table if not exists public.vh_ma (             -- mã truy cập (chỉ lưu băm sha256)
  vai      text primary key check (vai in ('xem','kho')),
  ma_hash  text not null,
  doi_luc  timestamptz not null default now(),
  doi_boi  text
);
create table if not exists public.vh_sai (            -- lần nhập sai mã (chống dò mã)
  id   bigserial primary key,
  ip   text not null,
  luc  timestamptz not null default now()
);
create index if not exists vh_sai_ip_idx on public.vh_sai (ip, luc);

do $$ declare t text; begin
  foreach t in array array['vh_don','vh_buoc','vh_tep','vh_ma','vh_sai'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ── Bỏ chữ ký hàm của bản đầu (chưa từng chạy, để chắc) ───────────────────
drop function if exists public.vh_ds(date, date, text, text, boolean, int, int);
drop function if exists public.vh_don_ct(text);
drop function if exists public.vh_cap_nhat(jsonb);
drop function if exists public.vh_them_tep(text, text, text, text, bigint);
drop function if exists public.vh_xoa_tep(bigint);
drop function if exists public.vh__che_ten(text);
drop policy if exists "vh-don doc" on storage.objects;
drop policy if exists "vh-don ghi" on storage.objects;
drop policy if exists "vh-don xoa" on storage.objects;

-- ── Hàm phụ ─────────────────────────────────────────────────────────────────
create or replace function public.vh__la_nv() returns boolean      -- thẻ phiên tài khoản app MKT (dang-nhap)
language sql stable set search_path = public as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'app_user_id', '') <> ''
$$;
create or replace function public.vh__ten() returns text
language sql stable set search_path = public as $$
  select coalesce(nullif(auth.jwt() -> 'app_metadata' ->> 'name', ''), auth.jwt() -> 'app_metadata' ->> 'username')
$$;
-- Mốc luồng: đơn đặt TRƯỚC mốc mà chưa có thao tác kho thì không hiện theo ngày (tìm theo mã vẫn ra).
create or replace function public.vh__moc() returns timestamptz
language sql immutable as $$ select timestamptz '2026-12-09 00:00:00+07' $$;
-- Bỏ dãy số khỏi tên khách (tên Kiot đôi khi kèm SĐT) cho người vào bằng mã.
create or replace function public.vh__bo_so(t text) returns text
language sql immutable as $$
  select trim(regexp_replace(regexp_replace(coalesce(t, ''), '[0-9+().\-]{3,}', ' ', 'g'), '\s+', ' ', 'g'))
$$;
create or replace function public.vh__ip() returns text
language sql stable as $$
  select coalesce(nullif(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1), ''),
                  current_setting('request.headers', true)::json ->> 'cf-connecting-ip', '?')
$$;

-- Kiểm mã → 'xem' | 'kho' | 'khoa' (IP đang bị khoá) | null (sai / trống). Ghi lần sai.
create or replace function public.vh__vai_ip(p_ma text, p_ip text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare v text;
begin
  if coalesce(trim(p_ma), '') = '' then return null; end if;
  if (select count(*) from vh_sai where ip = coalesce(p_ip, '?') and luc > now() - interval '15 minutes') >= 10 then return 'khoa'; end if;
  select vai into v from vh_ma where ma_hash = encode(digest(lower(trim(p_ma)), 'sha256'), 'hex');
  if v is null then
    insert into vh_sai (ip) values (coalesce(p_ip, '?'));
    delete from vh_sai where luc < now() - interval '1 day';
    perform pg_sleep(0.4);
  end if;
  return v;
end $$;
-- Vai của lượt gọi hiện tại: tài khoản → 'nv'; không thì theo mã.
create or replace function public.vh__vai(p_ma text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if vh__la_nv() then return 'nv'; end if;
  return vh__vai_ip(p_ma, vh__ip());
end $$;
create or replace function public.vh__loi_vai(v text, p_ma text) returns jsonb
language sql immutable as $$
  select case when v = 'khoa' then jsonb_build_object('loi', 'Nhập sai mã quá nhiều lần — thử lại sau 15 phút', 'can_ma', true)
              when coalesce(p_ma, '') = '' then jsonb_build_object('loi', 'Nhập mã truy cập', 'can_ma', true)
              else jsonb_build_object('loi', 'Sai mã truy cập', 'can_ma', true) end
$$;

-- Nguồn chung cho danh sách (chỉ hàm vh_ds gọi).
create or replace function public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean)
returns table (ma_dh text, ngay timestamptz, chi_nhanh text, sale text, khach text, tong numeric, kiot_tt text,
               dia_chi text, khu_vuc text, buoc text, hang_vc text, ma_van_don text, ghi_chu text,
               cap_nhat_luc timestamptz, cap_nhat_boi text, so_anh int, so_video int)
language sql stable security definer set search_path = public as $$
  with q as (select nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '') q)
  select o.code, o.purchase_date, o.branch_name, o.sold_by_name, o.customer_name, o.total, o.status_value,
         o.giao_dia_chi, o.giao_khu_vuc,
         case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
         d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
         (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'anh')::int,
         (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'video')::int
  from kiot_orders o cross join q
  left join vh_don d on d.ma_dh = o.code
  where o.kiot_da_xoa is null
    and (not p_chi_giao or coalesce(o.giao_dia_chi, '') <> '')
    and case when q.q is null then
           (o.purchase_date at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den
           and (o.purchase_date >= vh__moc() or d.ma_dh is not null)
         else
           o.code ilike '%' || q.q || '%' or d.ma_van_don ilike '%' || q.q || '%'
           or o.customer_name ilike '%' || q.q || '%' or o.sold_by_name ilike '%' || q.q || '%'
         end
$$;

-- ── Đọc: danh sách ──────────────────────────────────────────────────────────
-- p_buoc: '' = tất cả · 'chua_xong' = chờ đóng + đã đóng · hoặc 1 bước. Trả { vai, tong, dem: {buoc: số}, dong: [...] } hoặc { loi }.
create or replace function public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text default '', p_tim text default '',
                                        p_chi_giao boolean default false, p_bo int default 0, p_lay int default 50)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with x as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao)),
  y as (select * from x where coalesce(p_buoc, '') = ''
                           or (p_buoc = 'chua_xong' and x.buoc in ('cho_dong', 'da_dong'))
                           or (p_buoc = 'dang_di' and x.buoc in ('da_gui', 'dang_giao'))
                           or (p_buoc = 'xong_loi' and x.buoc in ('hoan', 'huy'))
                           -- cần chú ý (giao diện 14/12): hãng báo sự cố / không phát được / huỷ / lỗi lấy, hoặc chưa gửi quá 1 ngày
                           or (p_buoc = 'chu_y' and (x.vc_tt_id in (6, 7, 11, 17) and x.buoc in ('da_gui', 'dang_giao')
                                                     or x.buoc in ('cho_dong', 'da_dong') and x.ngay < now() - interval '1 day'))
                           or x.buoc = p_buoc)
  select jsonb_build_object(
    'vai', v,
    'tong', (select count(*) from y),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'dong', coalesce((select jsonb_agg(
               case when v = 'nv' then to_jsonb(p)
                    else jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
                      'khach', vh__bo_so(p.khach), 'khu_vuc', split_part(coalesce(p.khu_vuc, ''), ' - ', 1),
                      'buoc', p.buoc, 'hang_vc', p.hang_vc, 'ma_van_don', p.ma_van_don, 'ghi_chu', p.ghi_chu,
                      'cap_nhat_luc', p.cap_nhat_luc, 'cap_nhat_boi', p.cap_nhat_boi, 'so_anh', p.so_anh, 'so_video', p.so_video)
                      || case when v = 'kho' then jsonb_build_object('dia_chi', p.dia_chi, 'khu_vuc', p.khu_vuc) else '{}' end
               end order by p.ngay desc)
             from (select * from y order by y.ngay desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $$;

-- ── Đọc: chi tiết 1 đơn ───────────────────────────────────────────────────
create or replace function public.vh_don_ct(p_ma text, p_ma_dh text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; d vh_don;
        v_qt boolean := vh__qt();
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  select * into d from vh_don where ma_dh = v_ma;
  return jsonb_build_object(
    'vai', v, 'quan_tri', v_qt,
    'don', jsonb_build_object('ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name,
              'khach', case when v = 'nv' then o.customer_name else vh__bo_so(o.customer_name) end,
              'khu_vuc', case when v = 'xem' then split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1) else o.giao_khu_vuc end,
              'hang', o.items, 'kiot_tt', o.status_value,
              'buoc', case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
              'hang_vc', d.hang_vc, 'ma_van_don', d.ma_van_don, 'ghi_chu', d.ghi_chu,
              'cap_nhat_luc', d.cap_nhat_luc, 'cap_nhat_boi', d.cap_nhat_boi)
          || case when v in ('kho', 'nv') then jsonb_build_object('dia_chi', o.giao_dia_chi) else '{}' end
          || case when v = 'nv' then jsonb_build_object('ma_kh', o.customer_code, 'tong', o.total) else '{}' end,
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', b.buoc, 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', b.ghi_chu) order by b.luc) from vh_buoc b where b.ma_dh = v_ma), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma), '[]'));
end $$;

-- ── Ghi: cập nhật bước (1 đơn hoặc hàng loạt cuối ngày) — mã KHO hoặc tài khoản ──
-- p_ten: tên người cập nhật (người vào bằng mã kho tự gõ 1 lần, lưu trên máy). p_ds = [{ma, buoc, hang_vc?, ma_van_don?, ghi_chu?}]
-- Khoá có mặt mà rỗng = xoá giá trị; khoá vắng = giữ nguyên.
create or replace function public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don;
        v_ten text; v_id text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được — cần mã KHO'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  v_id  := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
  if jsonb_typeof(p_ds) <> 'array' or jsonb_array_length(p_ds) = 0 then raise exception 'Danh sách trống'; end if;
  if jsonb_array_length(p_ds) > 500 then raise exception 'Tối đa 500 đơn / lần'; end if;
  for e in select * from jsonb_array_elements(p_ds) loop
    v_ma := upper(trim(coalesce(e ->> 'ma', ''))); v_buoc := e ->> 'buoc';
    if v_buoc is null or v_buoc not in ('cho_dong','da_dong','da_gui','da_giao','hoan') then
      raise exception 'Bước không hợp lệ: %', coalesce(v_buoc, '(trống)');
    end if;
    if v_ma = '' or not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then
      khong := khong || v_ma; continue;
    end if;
    d := null;
    update vh_don set buoc = v_buoc,
      hang_vc    = case when e ? 'hang_vc'    then nullif(trim(e ->> 'hang_vc'), '')    else hang_vc end,
      ma_van_don = case when e ? 'ma_van_don' then nullif(upper(trim(e ->> 'ma_van_don')), '') else ma_van_don end,
      ghi_chu    = case when e ? 'ghi_chu'    then nullif(trim(e ->> 'ghi_chu'), '')    else ghi_chu end,
      cap_nhat_luc = now(), cap_nhat_boi = v_ten
    where ma_dh = v_ma returning * into d;
    if d.ma_dh is null then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, cap_nhat_luc, cap_nhat_boi)
      values (v_ma, v_buoc, nullif(trim(e ->> 'hang_vc'), ''), nullif(upper(trim(e ->> 'ma_van_don')), ''),
              nullif(trim(e ->> 'ghi_chu'), ''), now(), v_ten)
      returning * into d;
    end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
    values (v_ma, v_buoc, d.hang_vc, d.ma_van_don, nullif(trim(e ->> 'ghi_chu'), ''), v_ten, v_id);
    n := n + 1;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
end $$;

-- ── Ảnh / video: CHỈ Edge Function vh-api gọi (khoá service_role) ─────────
create or replace function public.vh__them_tep_sv(p_ma_dh text, p_giai_doan text, p_kieu text, p_duong_dan text,
                                                  p_kich_thuoc bigint, p_nguoi text, p_nguoi_id text)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_ma text := upper(trim(coalesce(p_ma_dh, ''))); v_id bigint;
begin
  if not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then raise exception 'Không thấy đơn %', v_ma; end if;
  if left(coalesce(p_duong_dan, ''), length(v_ma) + 1) <> v_ma || '/' then raise exception 'Đường dẫn tệp không khớp mã đơn'; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'vh-don' and name = p_duong_dan) then
    raise exception 'Chưa thấy tệp trên kho lưu trữ — tải lên lại';
  end if;
  insert into vh_tep (ma_dh, giai_doan, kieu, duong_dan, kich_thuoc, nguoi, nguoi_id)
  values (v_ma, p_giai_doan, p_kieu, p_duong_dan, p_kich_thuoc, p_nguoi, p_nguoi_id)
  returning id into v_id;
  return v_id;
end $$;
-- Gỡ tệp: trong 30 phút sau khi tải (chụp nhầm) hoặc quản trị. Trả đường dẫn để Edge xoá tệp ở bucket.
create or replace function public.vh__xoa_tep_sv(p_id bigint, p_quan_tri boolean, p_nguoi text, p_nguoi_id text) returns text
language plpgsql security definer set search_path = public as $$
declare t vh_tep;
begin
  select * into t from vh_tep where id = p_id;
  if t.id is null then raise exception 'Không thấy tệp'; end if;
  if not (p_quan_tri or t.luc > now() - interval '30 minutes') then
    raise exception 'Chỉ gỡ được trong 30 phút sau khi tải — quá hạn thì nhờ quản trị';
  end if;
  delete from vh_tep where id = p_id;
  -- buoc = 'tep': dòng nhật ký về ảnh / video (không phải bước giao hàng)
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
  values (t.ma_dh, 'tep', 'Gỡ ' || case when t.kieu = 'video' then 'video ' else 'ảnh ' end || t.duong_dan, p_nguoi, p_nguoi_id);
  return t.duong_dan;
end $$;

-- ── Quản trị (tài khoản app MKT có quyền quản trị) đổi mã ─────────────────
create or replace function public.vh_dat_ma(p_vai text, p_ma_moi text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not (vh__qt()) then raise exception 'Chỉ quản trị đổi được mã' using errcode = '42501'; end if;
  if p_vai <> 'kho' then raise exception 'Chỉ còn 1 mã chung'; end if;
  if length(trim(coalesce(p_ma_moi, ''))) < 4 then raise exception 'Mã tối thiểu 4 ký tự'; end if;
  insert into vh_ma (vai, ma_hash, doi_luc, doi_boi) values (p_vai, encode(digest(lower(trim(p_ma_moi)), 'sha256'), 'hex'), now(), vh__ten())
  on conflict (vai) do update set ma_hash = excluded.ma_hash, doi_luc = now(), doi_boi = excluded.doi_boi;
  return (select jsonb_object_agg(vai, jsonb_build_object('doi_luc', doi_luc, 'doi_boi', doi_boi)) from vh_ma);
end $$;

-- ── Quyền gọi hàm ────────────────────────────────────────────────────────────
do $$ declare f text; begin
  foreach f in array array[
    'vh__la_nv()', 'vh__ten()', 'vh__moc()', 'vh__bo_so(text)', 'vh__ip()', 'vh__vai_ip(text, text)', 'vh__vai(text)',
    'vh__loi_vai(text, text)', 'vh__loc(date, date, text, boolean)',
    'vh_ds(text, date, date, text, text, boolean, int, int)', 'vh_don_ct(text, text)', 'vh_cap_nhat(text, text, jsonb)',
    'vh__them_tep_sv(text, text, text, text, bigint, text, text)', 'vh__xoa_tep_sv(bigint, boolean, text, text)',
    'vh_dat_ma(text, text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function public.vh_ds(text, date, date, text, text, boolean, int, int) to anon, authenticated;
grant execute on function public.vh_don_ct(text, text) to anon, authenticated;
grant execute on function public.vh_cap_nhat(text, text, jsonb) to anon, authenticated;
grant execute on function public.vh_dat_ma(text, text) to authenticated;
grant execute on function public.vh__vai_ip(text, text) to service_role;
grant execute on function public.vh__them_tep_sv(text, text, text, text, bigint, text, text) to service_role;
grant execute on function public.vh__xoa_tep_sv(bigint, boolean, text, text) to service_role;

-- ── Tự xoá VIDEO quá 90 ngày (anh chốt 09/12/2026: "90 ngày"). Ảnh giữ lại (nhẹ, ~300 KB). ─────────
-- pg_cron 'vh-xoa-video-90n' 19:40 UTC = 2h40 sáng giờ VN, mỗi ngày → vh__goi_xoa_video() → Edge vh-api {viec:'don_video', khoa}
-- → Edge xoá tệp ở bucket rồi gọi vh__xoa_video_sv (xoá dòng vh_tep + ghi nhật ký đơn). Khoá lấy từ Vault 'vh_cron_key'.
create or replace function public.vh__video_het_han(p_ngay int default 90, p_lay int default 200) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'duong_dan', duong_dan)), '[]')
  from (select id, duong_dan from vh_tep where kieu = 'video' and luc < now() - make_interval(days => p_ngay)
        order by luc limit p_lay) x
$$;
create or replace function public.vh__xoa_video_sv(p_ids bigint[], p_ngay int default 90) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
  select ma_dh, 'tep', 'Tự xoá ' || count(*) || ' video quá ' || p_ngay || ' ngày (tiết kiệm dung lượng)', 'Hệ thống', 'he-thong'
  from vh_tep where id = any(p_ids) and kieu = 'video' group by ma_dh;
  delete from vh_tep where id = any(p_ids) and kieu = 'video';
  get diagnostics n = row_count;
  return n;
end $$;
create or replace function public.vh__khoa_cron() returns text
language sql stable security definer set search_path = public, vault as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'vh_cron_key'
$$;
do $$ begin
  if not exists (select 1 from vault.secrets where name = 'vh_cron_key') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(24), 'hex'), 'vh_cron_key', 'App Vận hành đơn: lịch tự xoá video gọi Edge vh-api');
  end if;
end $$;
create or replace function public.vh__goi_xoa_video() returns bigint
language plpgsql security definer set search_path = public, extensions, net as $$
declare id bigint;
begin
  select net.http_post(url := 'https://bcrpxfvvjsjpvbksqzls.supabase.co/functions/v1/vh-api',
    headers := jsonb_build_object('Content-Type', 'application/json'),
    body := jsonb_build_object('viec', 'don_video', 'khoa', vh__khoa_cron()),
    timeout_milliseconds := 60000) into id;
  return id;
end $$;
revoke all on function public.vh__video_het_han(int, int) from public, anon, authenticated;
revoke all on function public.vh__xoa_video_sv(bigint[], int) from public, anon, authenticated;
revoke all on function public.vh__khoa_cron() from public, anon, authenticated;
revoke all on function public.vh__goi_xoa_video() from public, anon, authenticated;
grant execute on function public.vh__video_het_han(int, int) to service_role;
grant execute on function public.vh__xoa_video_sv(bigint[], int) to service_role;
grant execute on function public.vh__khoa_cron() to service_role;
select cron.unschedule(jobname) from cron.job where jobname = 'vh-xoa-video-90n';
select cron.schedule('vh-xoa-video-90n', '40 19 * * *', $$select public.vh__goi_xoa_video()$$);   -- 2h40 sáng giờ VN

-- ── Storage: bucket riêng tư vh-don, 50 MB / tệp, chỉ ảnh + video. Không policy:
--    chỉ Edge Function vh-api (service_role) cấp link ký để xem / tải lên.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('vh-don', 'vh-don', false, 52428800, array['image/*', 'video/*'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
