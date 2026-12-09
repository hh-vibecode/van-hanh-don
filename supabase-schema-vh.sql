-- APP VẬN HÀNH ĐƠN (tiền tố vh_ / vh-) — Monsieur Claude soạn 09/12/2026.
-- Luồng: Sale lên đơn (tự lấy từ kiot_orders, KHÔNG ghi gì vào bảng Kiot) → kho đóng hàng → gửi vận chuyển → đã giao / hoàn.
-- Đọc: kiot_orders (bảng của app MKT/Sale — CHỈ ĐỌC). Ghi: chỉ vh_don, vh_buoc, vh_tep + bucket Storage vh-don.
-- Đăng nhập: dùng chung Edge Function dang-nhap (thẻ phiên có app_metadata.app_user_id). Không ai ghi thẳng bảng:
-- mọi thao tác đi qua hàm security definer bên dưới. Link công khai (anon) chỉ thấy bản che: không SĐT, không địa chỉ,
-- không tiền, không ảnh / video.
-- Chạy lại được nhiều lần (if not exists / create or replace).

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
  nguoi_id    text,                                   -- app_user_id trong thẻ phiên
  luc         timestamptz not null default now()
);
create index if not exists vh_buoc_ma_idx on public.vh_buoc (ma_dh, luc);

create table if not exists public.vh_tep (            -- ảnh / video gắn với đơn (tệp nằm ở bucket vh-don)
  id          bigserial primary key,
  ma_dh       text not null,
  giai_doan   text not null check (giai_doan in ('dong','gui','khac')),   -- lúc đóng hàng / lúc bàn giao VC
  kieu        text not null check (kieu in ('anh','video')),
  duong_dan   text not null unique,                   -- tên đối tượng trong bucket vh-don: <ma_dh>/<giai_doan>-....
  kich_thuoc  bigint,
  nguoi       text,
  nguoi_id    text,
  luc         timestamptz not null default now()
);
create index if not exists vh_tep_ma_idx on public.vh_tep (ma_dh);

do $$ declare t text; begin
  foreach t in array array['vh_don','vh_buoc','vh_tep'] loop
    execute format('alter table public.%I enable row level security', t);   -- bật RLS, KHÔNG policy
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ── Hàm phụ ─────────────────────────────────────────────────────────────────
-- Người trong công ty = thẻ phiên do dang-nhap cấp (có app_user_id). Khoá anon một mình → false.
create or replace function public.vh__la_nv() returns boolean
language sql stable set search_path = public as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'app_user_id', '') <> ''
$$;
create or replace function public.vh__ten() returns text
language sql stable set search_path = public as $$
  select coalesce(nullif(auth.jwt() -> 'app_metadata' ->> 'name', ''), auth.jwt() -> 'app_metadata' ->> 'username')
$$;
-- Mốc bắt đầu luồng: đơn đặt TRƯỚC mốc mà chưa có thao tác kho thì không hiện trong danh sách theo ngày
-- (tránh vài trăm đơn cũ đã giao xong hiện "Chờ đóng"). Tìm theo mã thì vẫn ra mọi đơn.
create or replace function public.vh__moc() returns timestamptz
language sql immutable as $$ select timestamptz '2026-12-09 00:00:00+07' $$;
-- Che tên khách cho link công khai: "Nguyễn Văn An" → "Nguyễn V. A."; bỏ dãy số (tên Kiot đôi khi kèm SĐT).
create or replace function public.vh__che_ten(t text) returns text
language sql immutable as $$
  select coalesce((select string_agg(case when i = 1 then w else left(w, 1) || '.' end, ' ' order by i)
    from unnest(regexp_split_to_array(trim(regexp_replace(coalesce(t, ''), '[0-9+().\-]{3,}', ' ', 'g')), '\s+'))
         with ordinality as x(w, i)
    where w ~ '[[:alpha:]]'), '')
$$;

-- Nguồn chung cho danh sách: đơn Kiot (chưa xoá) + trạng thái kho. Không cấp cho ai — chỉ hàm vh_ds gọi.
create or replace function public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean, p_nv boolean)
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
           or (p_nv and (o.customer_name ilike '%' || q.q || '%' or o.sold_by_name ilike '%' || q.q || '%'))
         end
$$;

-- ── Đọc: danh sách (anon + người đăng nhập; anon nhận bản che) ────────────
-- p_buoc: '' = tất cả · 'chua_xong' = chờ đóng + đã đóng · hoặc 1 bước. Trả { tong, dem: {buoc: số}, dong: [...] }.
create or replace function public.vh_ds(p_tu date, p_den date, p_buoc text default '', p_tim text default '',
                                        p_chi_giao boolean default false, p_bo int default 0, p_lay int default 50)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_nv boolean := vh__la_nv(); r jsonb;
begin
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with x as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao, v_nv)),
  y as (select * from x where coalesce(p_buoc, '') = ''
                           or (p_buoc = 'chua_xong' and x.buoc in ('cho_dong', 'da_dong'))
                           or x.buoc = p_buoc)
  select jsonb_build_object(
    'nv', v_nv,
    'tong', (select count(*) from y),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'dong', coalesce((select jsonb_agg(case when v_nv then to_jsonb(p)
                      else jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
                        'khach', vh__che_ten(p.khach), 'khu_vuc', split_part(coalesce(p.khu_vuc, ''), ' - ', 1),
                        'buoc', p.buoc, 'hang_vc', p.hang_vc, 'ma_van_don', p.ma_van_don, 'cap_nhat_luc', p.cap_nhat_luc,
                        'so_anh', p.so_anh, 'so_video', p.so_video) end order by p.ngay desc)
                      from (select * from y order by y.ngay desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $$;

-- ── Đọc: chi tiết 1 đơn ───────────────────────────────────────────────────
create or replace function public.vh_don_ct(p_ma text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_nv boolean := vh__la_nv(); v_ma text := upper(trim(coalesce(p_ma, ''))); o kiot_orders; d vh_don;
begin
  select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return null; end if;
  select * into d from vh_don where ma_dh = v_ma;
  return jsonb_build_object(
    'nv', v_nv,
    'don', case when v_nv then jsonb_build_object('ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name,
              'sale', o.sold_by_name, 'khach', o.customer_name, 'ma_kh', o.customer_code, 'tong', o.total,
              'kiot_tt', o.status_value, 'dia_chi', o.giao_dia_chi, 'khu_vuc', o.giao_khu_vuc, 'hang', o.items)
            else jsonb_build_object('ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name,
              'khach', vh__che_ten(o.customer_name), 'khu_vuc', split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1)) end
          || jsonb_build_object('buoc', case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
              'hang_vc', d.hang_vc, 'ma_van_don', d.ma_van_don, 'cap_nhat_luc', d.cap_nhat_luc)
          || case when v_nv then jsonb_build_object('ghi_chu', d.ghi_chu, 'cap_nhat_boi', d.cap_nhat_boi) else '{}' end,
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', b.buoc, 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc) || case when v_nv then jsonb_build_object('ghi_chu', b.ghi_chu) else '{}' end
              order by b.luc) from vh_buoc b where b.ma_dh = v_ma), '[]'),
    'so_anh', (select count(*) from vh_tep where ma_dh = v_ma and kieu = 'anh'),
    'so_video', (select count(*) from vh_tep where ma_dh = v_ma and kieu = 'video'),
    'tep', case when v_nv then coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc,
              'cua_toi', t.nguoi_id = (auth.jwt() -> 'app_metadata' ->> 'app_user_id')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma), '[]') else '[]' end);
end $$;

-- ── Ghi: cập nhật bước (1 đơn hoặc hàng loạt cuối ngày) ────────────────────
-- p_ds = [{ma, buoc, hang_vc?, ma_van_don?, ghi_chu?}] (tối đa 500). Khoá có mặt mà rỗng = xoá giá trị; khoá vắng = giữ nguyên.
create or replace function public.vh_cap_nhat(p_ds jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}';
        v_ten text := vh__ten(); v_id text := auth.jwt() -> 'app_metadata' ->> 'app_user_id'; d vh_don;
begin
  if not vh__la_nv() then raise exception 'Cần đăng nhập để cập nhật' using errcode = '28000'; end if;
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
    update vh_don set buoc = v_buoc,
      hang_vc    = case when e ? 'hang_vc'    then nullif(trim(e ->> 'hang_vc'), '')    else hang_vc end,
      ma_van_don = case when e ? 'ma_van_don' then nullif(trim(e ->> 'ma_van_don'), '') else ma_van_don end,
      ghi_chu    = case when e ? 'ghi_chu'    then nullif(trim(e ->> 'ghi_chu'), '')    else ghi_chu end,
      cap_nhat_luc = now(), cap_nhat_boi = v_ten
    where ma_dh = v_ma returning * into d;
    if d.ma_dh is null then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, cap_nhat_luc, cap_nhat_boi)
      values (v_ma, v_buoc, nullif(trim(e ->> 'hang_vc'), ''), nullif(trim(e ->> 'ma_van_don'), ''),
              nullif(trim(e ->> 'ghi_chu'), ''), now(), v_ten)
      returning * into d;
    end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
    values (v_ma, v_buoc, d.hang_vc, d.ma_van_don, nullif(trim(e ->> 'ghi_chu'), ''), v_ten, v_id);
    n := n + 1; d := null;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
end $$;

-- ── Ghi: gắn ảnh / video (sau khi trang đã tải tệp lên bucket vh-don) ──────
create or replace function public.vh_them_tep(p_ma text, p_giai_doan text, p_kieu text, p_duong_dan text, p_kich_thuoc bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_ma text := upper(trim(coalesce(p_ma, ''))); v_id bigint;
begin
  if not vh__la_nv() then raise exception 'Cần đăng nhập' using errcode = '28000'; end if;
  if not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then raise exception 'Không thấy đơn %', v_ma; end if;
  if left(coalesce(p_duong_dan, ''), length(v_ma) + 1) <> v_ma || '/' then raise exception 'Đường dẫn tệp không khớp mã đơn'; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'vh-don' and name = p_duong_dan) then
    raise exception 'Chưa thấy tệp trên kho lưu trữ — tải lên lại';
  end if;
  insert into vh_tep (ma_dh, giai_doan, kieu, duong_dan, kich_thuoc, nguoi, nguoi_id)
  values (v_ma, p_giai_doan, p_kieu, p_duong_dan, p_kich_thuoc, vh__ten(), auth.jwt() -> 'app_metadata' ->> 'app_user_id')
  returning id into v_id;
  return v_id;
end $$;

-- Gỡ tệp: người tải lên trong 30 phút (chụp nhầm) hoặc quản trị. Trả đường dẫn để trang xoá tệp ở bucket.
create or replace function public.vh_xoa_tep(p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
declare t vh_tep;
begin
  if not vh__la_nv() then raise exception 'Cần đăng nhập' using errcode = '28000'; end if;
  select * into t from vh_tep where id = p_id;
  if t.id is null then raise exception 'Không thấy tệp'; end if;
  if not (la_quan_tri() or (t.nguoi_id = auth.jwt() -> 'app_metadata' ->> 'app_user_id' and t.luc > now() - interval '30 minutes')) then
    raise exception 'Chỉ người tải lên (trong 30 phút) hoặc quản trị mới gỡ được tệp';
  end if;
  delete from vh_tep where id = p_id;
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
  select t.ma_dh, coalesce((select buoc from vh_don where ma_dh = t.ma_dh), 'cho_dong'), 'Gỡ tệp ' || t.duong_dan, vh__ten(),
         auth.jwt() -> 'app_metadata' ->> 'app_user_id';
  return t.duong_dan;
end $$;

-- ── Quyền gọi hàm ────────────────────────────────────────────────────────────
revoke all on function public.vh__loc(date, date, text, boolean, boolean) from public, anon, authenticated;
revoke all on function public.vh__che_ten(text) from public, anon, authenticated;
revoke all on function public.vh__ten() from public, anon, authenticated;
revoke all on function public.vh__moc() from public, anon, authenticated;
revoke all on function public.vh__la_nv() from public, anon;
grant execute on function public.vh__la_nv() to authenticated;                 -- luật Storage bên dưới cần
revoke all on function public.vh_ds(date, date, text, text, boolean, int, int) from public;
revoke all on function public.vh_don_ct(text) from public;
grant execute on function public.vh_ds(date, date, text, text, boolean, int, int) to anon, authenticated;
grant execute on function public.vh_don_ct(text) to anon, authenticated;
revoke all on function public.vh_cap_nhat(jsonb) from public, anon;
revoke all on function public.vh_them_tep(text, text, text, text, bigint) from public, anon;
revoke all on function public.vh_xoa_tep(bigint) from public, anon;
grant execute on function public.vh_cap_nhat(jsonb) to authenticated;
grant execute on function public.vh_them_tep(text, text, text, text, bigint) to authenticated;
grant execute on function public.vh_xoa_tep(bigint) to authenticated;

-- ── Storage: bucket riêng tư vh-don (ảnh / video), tối đa 50 MB / tệp ──────
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('vh-don', 'vh-don', false, 52428800, array['image/*', 'video/*'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "vh-don doc" on storage.objects;
drop policy if exists "vh-don ghi" on storage.objects;
drop policy if exists "vh-don xoa" on storage.objects;
create policy "vh-don doc" on storage.objects for select to authenticated
  using (bucket_id = 'vh-don' and public.vh__la_nv());
create policy "vh-don ghi" on storage.objects for insert to authenticated
  with check (bucket_id = 'vh-don' and public.vh__la_nv());
create policy "vh-don xoa" on storage.objects for delete to authenticated
  using (bucket_id = 'vh-don' and (public.la_quan_tri()
         or (owner_id = auth.uid()::text and created_at > now() - interval '30 minutes')));
