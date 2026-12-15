-- APP VẬN HÀNH ĐƠN — đợt 2 (anh duyệt 15/12/2026: "auke, triển đi, thêm bước xác nhận của kho trước khi đóng hàng"). Monsieur Claude
--   1. Bước mới "Kho xác nhận" (da_nhan) giữa Chờ kho nhận (cho_dong) và Đã đóng (da_dong).
--   2. Đóng hàng ghi SỐ KIỆN + người kiểm; vận đơn Nhất Tín có số kiện → "đã gửi x/y kiện", thiếu thì cảnh báo.
--   3. Lưu đủ thông tin vận đơn Nhất Tín (vh_vd.nt): cân, kích thước, dịch vụ, COD, từng loại phí, HTTT, YC khi giao, ngày giao,
--      người nhận (tên + địa chỉ, chữ ký). KHÔNG lưu SĐT (Nhất Tín cũng che hết SĐT người nhận).
--      Ai xem gì (anh chốt 15/12): tên / địa chỉ / chữ ký người nhận + tiền → chỉ Quản trị / Quản lý (vai 'nv'). Thủ kho / mã chung: quận + tỉnh.
--   4. Cảnh báo "Cần chú ý": sự cố · thiếu kiện · quá ngày giao dự kiến · gửi quá 4 tiếng hãng chưa lấy · 24 tiếng không đổi trạng thái · chưa gửi quá 1 ngày.
--   5. Bảng kê bàn giao theo ngày (vh_bang_ke).
-- Chạy SAU các file supabase-schema-vh*.sql cũ. Chạy lại được nhiều lần.

-- ── cột mới ───────────────────────────────────────────────────────────────
alter table public.vh_don add column if not exists so_kien int;          -- tổng số kiện kho đóng (bước Đóng hàng)
alter table public.vh_don add column if not exists nguoi_kiem text;      -- người kiểm hàng lúc đóng
alter table public.vh_don drop constraint if exists vh_don_buoc_check;
alter table public.vh_don add constraint vh_don_buoc_check
  check (buoc in ('cho_dong','da_nhan','da_dong','da_gui','dang_giao','da_giao','hoan'));
alter table public.vh_vd add column if not exists nt jsonb;              -- thông tin vận đơn từ API Nhất Tín (bỏ SĐT + hành trình)
alter table public.vh_vd add column if not exists so_kien int;           -- package_no của vận đơn

-- Che thông tin vận đơn theo vai: thủ kho / mã chung không thấy tên / địa chỉ / chữ ký người nhận và tiền.
create or replace function public.vh__nt_xem(p_nt jsonb, p_vai text) returns jsonb language sql immutable as $$
  select case when p_nt is null then null when p_vai = 'nv' then p_nt
    else p_nt - array['receiver_name','receiver_address','receiver_ward','receiver_signature','cod_amt','cod_fee','main_fee','total_fee',
                      'remote_fee','insurance_fee','counting_fee','lifting_fee','packing_fee','delivery_fee','other_fee',
                      'payment_status','payment_at'] end
$$;

-- Cảnh báo 1 đơn (null = ổn). Thứ tự = mức nặng.
create or replace function public.vh__canh_don(p_buoc text, p_hang text, p_tt int, p_ngay timestamptz, p_cn timestamptz,
  p_vc_luc timestamptz, p_du_kien timestamptz, p_so_kien int, p_kien_gui bigint) returns text language sql stable as $$
  select case
    when p_buoc in ('da_gui','dang_giao') and p_tt in (6, 7, 11, 17) then 'su_co'
    when p_buoc in ('da_gui','dang_giao') and p_so_kien > 0 and p_kien_gui is not null and p_kien_gui < p_so_kien then 'thieu_kien'
    when p_buoc in ('da_gui','dang_giao') and p_du_kien < now() then 'qua_hen'
    when p_buoc = 'da_gui' and p_hang = 'nhattin' and coalesce(p_tt, 2) in (1, 2, 12) and p_cn < now() - interval '4 hours' then 'chua_lay'
    when p_buoc in ('da_gui','dang_giao') and p_hang = 'nhattin' and p_tt in (3, 13, 15) and p_vc_luc < now() - interval '24 hours' then 'dung_im'
    when p_buoc in ('cho_dong','da_nhan','da_dong') and p_ngay < now() - interval '1 day' then 'chua_gui'
  end
$$;
-- Cảnh báo 1 vận đơn (trang Vận đơn Nhất Tín).
create or replace function public.vh__canh_vd(p_nhom text, p_tt int, p_tao timestamptz, p_vc_luc timestamptz, p_du_kien timestamptz)
returns text language sql stable as $$
  select case
    when p_nhom = 'su_co' then 'su_co'
    when p_nhom in ('cho_lay','dang_di','dang_giao') and p_du_kien < now() then 'qua_hen'
    when p_nhom = 'cho_lay' and p_tt in (1, 2, 12) and p_tao < now() - interval '4 hours' then 'chua_lay'
    when p_nhom in ('dang_di','dang_giao') and p_vc_luc < now() - interval '24 hours' then 'dung_im'
  end
$$;

-- ── Nhất Tín ghi trạng thái: thêm p_nt (thông tin vận đơn) ─────────────────
drop function if exists public.vh__vc_ghi_sv(text, int, text, timestamptz, jsonb, text, text, timestamptz, text, timestamptz);
create or replace function public.vh__vc_ghi_sv(p_ma_van_don text, p_tt_id integer, p_tt text, p_du_kien timestamptz, p_ls jsonb, p_loi text,
  p_tinh_nhan text default null, p_ngay_lay timestamptz default null, p_ref text default null, p_luc timestamptz default null,
  p_nt jsonb default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v vh_vd; d vh_don; moi text; v_luc timestamptz; v_ten text := 'Nhất Tín (tự động)'; kq text;
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_ma_van_don)) for update;
  if v.ma_van_don is null then return jsonb_build_object('khong_thay', true); end if;
  if p_loi is not null then
    update vh_vd set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don;
    update vh_don set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don and hang_vc = 'nhattin';
    return jsonb_build_object('loi', p_loi);
  end if;
  if p_ls is not null then select max((e ->> 'luc')::timestamptz) into v_luc from jsonb_array_elements(p_ls) e; end if;
  v_luc := coalesce(v_luc, p_luc, v.vc_luc);
  update vh_vd set vc_kiem = now(), vc_loi = null, vc_tt_id = coalesce(p_tt_id, vc_tt_id), vc_tt = coalesce(left(p_tt, 120), vc_tt),
                   vc_du_kien = coalesce(p_du_kien, vc_du_kien), vc_ls = coalesce(p_ls, vc_ls), vc_luc = v_luc,
                   tinh_nhan = coalesce(nullif(left(p_tinh_nhan, 60), ''), tinh_nhan), ngay_lay = coalesce(p_ngay_lay, ngay_lay),
                   ref_code = coalesce(nullif(left(p_ref, 60), ''), ref_code),
                   nt = coalesce(p_nt, nt),
                   so_kien = coalesce(case when p_nt ->> 'package_no' ~ '^\d{1,4}$' then (p_nt ->> 'package_no')::int end, so_kien)
  where ma_van_don = v.ma_van_don returning * into v;
  moi := case when v.vc_tt_id = 4 then 'da_giao' when v.vc_tt_id in (9, 10, 16) then 'hoan'
              when v.vc_tt_id in (3, 7, 11, 13, 15) then 'dang_giao' end;
  if v.ma_dh is null and v.ref_code is not null
     and exists (select 1 from kiot_orders where code = upper(v.ref_code) and kiot_da_xoa is null) then
    update vh_vd set ma_dh = upper(v.ref_code) where ma_van_don = v.ma_van_don;
  end if;
  for d in select * from vh_don where ma_van_don = v.ma_van_don and hang_vc = 'nhattin' for update loop
    update vh_don set vc_kiem = now(), vc_loi = null, vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_du_kien = v.vc_du_kien,
                      vc_ls = v.vc_ls, vc_luc = v.vc_luc where ma_dh = d.ma_dh;
    kq := d.buoc;
    if moi is not null and moi <> d.buoc
       and (d.buoc in ('da_gui', 'dang_giao') or (d.buoc in ('hoan', 'da_giao') and d.cap_nhat_boi = v_ten)) then
      update vh_don set buoc = moi, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = d.ma_dh;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
      values (d.ma_dh, moi, d.hang_vc, d.ma_van_don, v.vc_tt, v_ten, 'nhattin', least(coalesce(v.vc_luc, now()), now()));
      kq := moi;
    end if;
  end loop;
  return jsonb_build_object('buoc', kq, 'tt', v.vc_tt,
    'can_ghep', (select ma_dh is null and goi_y_luc is null from vh_vd where ma_van_don = v.ma_van_don));
end $function$;

-- ── kho cập nhật: thêm bước da_nhan, số kiện, người kiểm ───────────────────
create or replace function public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don; o vh_don;
        v_ten text; v_id text; v_kien int; v_gc text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được — cần mã KHO'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  v_id  := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
  if jsonb_typeof(p_ds) <> 'array' or jsonb_array_length(p_ds) = 0 then raise exception 'Danh sách trống'; end if;
  if jsonb_array_length(p_ds) > 500 then raise exception 'Tối đa 500 đơn / lần'; end if;
  for e in select * from jsonb_array_elements(p_ds) loop
    v_ma := upper(trim(coalesce(e ->> 'ma', ''))); v_buoc := e ->> 'buoc';
    if v_buoc is null or v_buoc not in ('cho_dong','da_nhan','da_dong','da_gui','dang_giao','da_giao','hoan') then
      raise exception 'Bước không hợp lệ: %', coalesce(v_buoc, '(trống)');
    end if;
    v_kien := null;
    if e ? 'so_kien' then
      if coalesce(e ->> 'so_kien', '') !~ '^\d{1,3}$' or (e ->> 'so_kien')::int < 1 then raise exception 'Số kiện phải từ 1 đến 999'; end if;
      v_kien := (e ->> 'so_kien')::int;
    end if;
    if v_ma = '' or not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then
      khong := khong || v_ma; continue;
    end if;
    d := null; o := null;
    select * into o from vh_don where ma_dh = v_ma;
    update vh_don set buoc = v_buoc,
      hang_vc    = case when e ? 'hang_vc'    then nullif(trim(e ->> 'hang_vc'), '')    else hang_vc end,
      ma_van_don = case when e ? 'ma_van_don' then nullif(upper(trim(e ->> 'ma_van_don')), '') else ma_van_don end,
      ghi_chu    = case when e ? 'ghi_chu'    then nullif(trim(e ->> 'ghi_chu'), '')    else ghi_chu end,
      so_kien    = case when e ? 'so_kien'    then v_kien else so_kien end,
      nguoi_kiem = case when e ? 'nguoi_kiem' then nullif(left(trim(e ->> 'nguoi_kiem'), 40), '') else nguoi_kiem end,
      cap_nhat_luc = now(), cap_nhat_boi = v_ten
    where ma_dh = v_ma returning * into d;
    if d.ma_dh is null then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, so_kien, nguoi_kiem, cap_nhat_luc, cap_nhat_boi)
      values (v_ma, v_buoc, nullif(trim(e ->> 'hang_vc'), ''), nullif(upper(trim(e ->> 'ma_van_don')), ''),
              nullif(trim(e ->> 'ghi_chu'), ''), v_kien, nullif(left(trim(e ->> 'nguoi_kiem'), 40), ''), now(), v_ten)
      returning * into d;
    elsif d.ma_van_don is distinct from o.ma_van_don or d.hang_vc is distinct from o.hang_vc then
      update vh_don set vc_tt_id = null, vc_tt = null, vc_luc = null, vc_du_kien = null, vc_ls = null, vc_kiem = null, vc_loi = null
      where ma_dh = v_ma;
    end if;
    -- nhật ký: ghi chú + số kiện + người kiểm
    v_gc := nullif(concat_ws(' · ', nullif(trim(e ->> 'ghi_chu'), ''),
              case when v_kien is not null then v_kien || ' kiện' end,
              case when nullif(trim(e ->> 'nguoi_kiem'), '') is not null then 'Người kiểm: ' || left(trim(e ->> 'nguoi_kiem'), 40) end), '');
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
    values (v_ma, v_buoc, d.hang_vc, d.ma_van_don, v_gc, v_ten, v_id);
    n := n + 1;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
end $function$;

-- ── ghi chú hoá đơn Kiot / ghép vận đơn: đơn đang ở 'da_nhan' cũng chuyển sang Đã gửi ──
create or replace function public.vh__quet_ghi_chu_hd(p_tu timestamptz default (now() - interval '1 day')) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare r record; d vh_don; v_ten text; v_dong text; v_luc timestamptz; v_kq text; n_moi int := 0; n_nt int := 0; ds jsonb := '[]';
begin
  for r in
    with hd as (
      select i.code ma_hd, upper(trim(i.order_code)) ma_dh, i.description gc, least(coalesce(i.kiot_modified_date, i.updated_at), now()) luc
      from kiot_invoices i
      where i.updated_at >= p_tu and coalesce(i.kiot_da_xoa::text, '') = '' and i.status <> 2
        and nullif(trim(i.order_code), '') is not null
        and i.description ~* '(\mCP[0-9]{8,13}[A-Z]?\M|SPXVN[0-9]{6,})')
    select hd.*, upper(m[1]) mvd,
           case when upper(m[1]) like 'SPXVN%' then 'spx' else 'nhattin' end hang
    from hd cross join lateral regexp_matches(hd.gc, '(\mCP[0-9]{8,13}[A-Z]?\M|SPXVN[0-9]{6,})', 'gi') m
    where exists (select 1 from kiot_orders o where o.code = hd.ma_dh and o.kiot_da_xoa is null)
      and not exists (select 1 from vh_hd_quet q where q.ma_hd = hd.ma_hd and q.ma_van_don = upper(m[1]))
  loop
    v_dong := nullif(trim(substring(r.gc from '(?i)ng[uư][oơờ]i\s*[đd][oóòô]ng\s*h[aà]ng\s*:\s*([^\n\r,;.]{2,40})')), '');
    v_ten := 'Kiot (ghi chú ' || r.ma_hd || ')';
    v_luc := r.luc;
    insert into vh_vd (ma_van_don, hang_vc, ma_dh, ma_hd, nguon, tao_boi)
    values (r.mvd, r.hang, r.ma_dh, r.ma_hd, 'kiot', v_ten)
    on conflict (ma_van_don) do update set ma_dh = coalesce(vh_vd.ma_dh, excluded.ma_dh), ma_hd = coalesce(vh_vd.ma_hd, excluded.ma_hd);
    select * into d from vh_don where ma_dh = r.ma_dh for update;
    if d.ma_dh is null or d.buoc in ('cho_dong', 'da_nhan', 'da_dong') then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, cap_nhat_luc, cap_nhat_boi)
      values (r.ma_dh, 'da_gui', r.hang, r.mvd, v_luc, v_ten)
      on conflict (ma_dh) do update set buoc = 'da_gui', hang_vc = excluded.hang_vc, ma_van_don = excluded.ma_van_don,
        cap_nhat_luc = excluded.cap_nhat_luc, cap_nhat_boi = excluded.cap_nhat_boi;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
      values (r.ma_dh, 'da_gui', r.hang, r.mvd, 'Mã vận đơn ghi ở hoá đơn ' || r.ma_hd || coalesce(' · Người đóng hàng: ' || v_dong, ''),
              v_ten, 'kiot', v_luc);
      v_kq := 'da_gui'; n_moi := n_moi + 1;
    elsif d.ma_van_don is null then
      update vh_don set hang_vc = r.hang, ma_van_don = r.mvd, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = r.ma_dh;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
      values (r.ma_dh, d.buoc, r.hang, r.mvd, 'Điền mã vận đơn từ hoá đơn ' || r.ma_hd, v_ten, 'kiot');
      v_kq := 'dien_ma'; n_moi := n_moi + 1;
    elsif d.ma_van_don = r.mvd then v_kq := 'bo_qua';
    else v_kq := 'them_vd';
    end if;
    if r.hang = 'nhattin' then n_nt := n_nt + 1; end if;
    insert into vh_hd_quet (ma_hd, ma_van_don, ma_dh, hang_vc, ket_qua) values (r.ma_hd, r.mvd, r.ma_dh, r.hang, v_kq)
    on conflict do nothing;
    ds := ds || jsonb_build_object('hd', r.ma_hd, 'dh', r.ma_dh, 'mvd', r.mvd, 'kq', v_kq);
  end loop;
  return jsonb_build_object('doi_don', n_moi, 'van_don_nt', n_nt, 'ds', ds);
end $function$;

create or replace function public.vh__vd_gan(p_mvd text, p_dh text, p_ten text, p_ghi_chu text) returns text
language plpgsql security definer set search_path to 'public' as $function$
declare v vh_vd; d vh_don; v_dh text := upper(trim(p_dh)); kq text;
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_mvd)) for update;
  if v.ma_van_don is null then raise exception 'Chưa theo dõi vận đơn %', p_mvd; end if;
  if not exists (select 1 from kiot_orders where code = v_dh and kiot_da_xoa is null) then raise exception 'Không thấy đơn % trên Kiot', v_dh; end if;
  update vh_vd set ma_dh = v_dh where ma_van_don = v.ma_van_don;
  select * into d from vh_don where ma_dh = v_dh for update;
  if d.ma_dh is null or d.buoc in ('cho_dong', 'da_nhan', 'da_dong') then
    insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, cap_nhat_luc, cap_nhat_boi)
    values (v_dh, 'da_gui', v.hang_vc, v.ma_van_don, now(), p_ten)
    on conflict (ma_dh) do update set buoc = 'da_gui', hang_vc = excluded.hang_vc, ma_van_don = excluded.ma_van_don,
      cap_nhat_luc = now(), cap_nhat_boi = excluded.cap_nhat_boi;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
    values (v_dh, 'da_gui', v.hang_vc, v.ma_van_don, p_ghi_chu, p_ten, 'ghep', coalesce(least(v.ngay_lay, now()), now()));
    kq := 'da_gui';
  elsif d.ma_van_don is null then
    update vh_don set hang_vc = v.hang_vc, ma_van_don = v.ma_van_don, cap_nhat_luc = now(), cap_nhat_boi = p_ten where ma_dh = v_dh;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
    values (v_dh, d.buoc, v.hang_vc, v.ma_van_don, p_ghi_chu, p_ten, 'ghep');
    kq := 'dien_ma';
  else kq := 'them_vd';
  end if;
  update vh_don dd set vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_luc = v.vc_luc, vc_du_kien = v.vc_du_kien, vc_ls = v.vc_ls, vc_kiem = v.vc_kiem
  where dd.ma_dh = v_dh and dd.ma_van_don = v.ma_van_don and v.vc_tt_id is not null;
  if v.vc_tt_id is not null then perform vh__vc_ghi_sv(v.ma_van_don, v.vc_tt_id, v.vc_tt, v.vc_du_kien, v.vc_ls, null, null, null, null, v.vc_luc); end if;
  return kq;
end $function$;

-- ── danh sách đơn: thêm số kiện, kiện đã gửi (Nhất Tín), cảnh báo ───────────
drop function if exists public.vh__loc(date, date, text, boolean);
create function public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean)
returns table(ma_dh text, ngay timestamptz, chi_nhanh text, sale text, khach text, tong numeric, kiot_tt text, dia_chi text, khu_vuc text,
              buoc text, hang_vc text, ma_van_don text, ghi_chu text, cap_nhat_luc timestamptz, cap_nhat_boi text, so_anh int, so_video int,
              vc_tt_id int, vc_tt text, vc_luc timestamptz, vc_du_kien timestamptz, so_kien int, kien_gui bigint, canh text)
language sql stable security definer set search_path to 'public' as $function$
  with q as (select nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '') q),
  z as (
    select o.code, o.purchase_date, o.branch_name, o.sold_by_name, o.customer_name, o.total, o.status_value,
           o.giao_dia_chi, o.giao_khu_vuc,
           case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end buoc,
           d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
           (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'anh')::int so_anh,
           (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'video')::int so_video,
           d.vc_tt_id, d.vc_tt, d.vc_luc, d.vc_du_kien, d.so_kien,
           (select sum(v.so_kien) from vh_vd v where v.ma_dh = o.code and v.hang_vc = 'nhattin') kien_gui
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
           end)
  select z.*, vh__canh_don(z.buoc, z.hang_vc, z.vc_tt_id, z.purchase_date, z.cap_nhat_luc, z.vc_luc, z.vc_du_kien, z.so_kien, z.kien_gui) from z
$function$;

create or replace function public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text default '', p_tim text default '',
  p_chi_giao boolean default false, p_bo integer default 0, p_lay integer default 50, p_cs text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with x0 as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao)),
  x as (select * from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs),
  y as (select * from x where coalesce(p_buoc, '') = ''
                           or (p_buoc = 'chuan_bi' and x.buoc in ('da_nhan', 'da_dong'))
                           or (p_buoc = 'chua_xong' and x.buoc in ('cho_dong', 'da_nhan', 'da_dong'))
                           or (p_buoc = 'dang_di' and x.buoc in ('da_gui', 'dang_giao'))
                           or (p_buoc = 'xong_loi' and x.buoc in ('hoan', 'huy'))
                           or (p_buoc = 'chu_y' and x.canh is not null)
                           or x.buoc = p_buoc)
  select jsonb_build_object(
    'vai', v,
    'tong', (select count(*) from y),
    'chu_y', (select count(*) from x where x.canh is not null),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by n desc, c)
                    from (select x0.chi_nhanh c, count(*) n from x0 where x0.chi_nhanh is not null group by x0.chi_nhanh) z), '[]'),
    'dong', coalesce((select jsonb_agg(
               case when v = 'nv' then to_jsonb(p)
                    else jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
                      'khach', vh__bo_so(p.khach), 'khu_vuc', split_part(coalesce(p.khu_vuc, ''), ' - ', 1),
                      'buoc', p.buoc, 'hang_vc', p.hang_vc, 'ma_van_don', p.ma_van_don, 'ghi_chu', p.ghi_chu,
                      'cap_nhat_luc', p.cap_nhat_luc, 'cap_nhat_boi', p.cap_nhat_boi, 'so_anh', p.so_anh, 'so_video', p.so_video,
                      'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien,
                      'so_kien', p.so_kien, 'kien_gui', p.kien_gui, 'canh', p.canh)
                      || case when v = 'kho' then jsonb_build_object('dia_chi', p.dia_chi, 'khu_vuc', p.khu_vuc) else '{}' end
               end order by p.ngay desc)
             from (select * from y order by y.ngay desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $function$;

-- ── phiếu đơn: số kiện, người kiểm, mọi vận đơn của đơn, cảnh báo ──────────
create or replace function public.vh_don_ct(p_ma text, p_ma_dh text) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; d vh_don;
        v_qt boolean := vh__qt(); v_gui bigint; v_buoc text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  select * into d from vh_don where ma_dh = v_ma;
  select sum(so_kien) into v_gui from vh_vd where ma_dh = v_ma and hang_vc = 'nhattin';
  v_buoc := case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end;
  return jsonb_build_object(
    'vai', v, 'quan_tri', v_qt,
    'don', jsonb_build_object('ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name,
              'khach', case when v = 'nv' then o.customer_name else vh__bo_so(o.customer_name) end,
              'khu_vuc', case when v = 'xem' then split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1) else o.giao_khu_vuc end,
              'hang', o.items, 'kiot_tt', o.status_value,
              'buoc', v_buoc,
              'hang_vc', d.hang_vc, 'ma_van_don', d.ma_van_don, 'ghi_chu', d.ghi_chu,
              'cap_nhat_luc', d.cap_nhat_luc, 'cap_nhat_boi', d.cap_nhat_boi,
              'vc_tt_id', d.vc_tt_id, 'vc_tt', d.vc_tt, 'vc_luc', d.vc_luc, 'vc_du_kien', d.vc_du_kien,
              'vc_ls', coalesce(d.vc_ls, '[]'), 'vc_kiem', d.vc_kiem, 'vc_loi', d.vc_loi,
              'so_kien', d.so_kien, 'nguoi_kiem', d.nguoi_kiem, 'kien_gui', v_gui,
              'canh', vh__canh_don(v_buoc, d.hang_vc, d.vc_tt_id, o.purchase_date, d.cap_nhat_luc, d.vc_luc, d.vc_du_kien, d.so_kien, v_gui))
          || case when v in ('kho', 'nv') then jsonb_build_object('dia_chi', o.giao_dia_chi) else '{}' end
          || case when v = 'nv' then jsonb_build_object('ma_kh', o.customer_code, 'tong', o.total) else '{}' end,
    'vd', coalesce((select jsonb_agg(jsonb_build_object('ma_van_don', x.ma_van_don, 'so_kien', x.so_kien, 'nhom', vh__vd_nhom(x.vc_tt_id, x.vc_loi),
              'vc_tt', x.vc_tt, 'vc_luc', x.vc_luc, 'ngay_lay', x.ngay_lay, 'nt', vh__nt_xem(x.nt, v)) order by x.tao_luc)
              from vh_vd x where x.ma_dh = v_ma), '[]'),
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', b.buoc, 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', b.ghi_chu) order by b.luc) from vh_buoc b where b.ma_dh = v_ma), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma), '[]'));
end $function$;

-- ── vận đơn Nhất Tín: danh sách + chi tiết có đủ thông tin (che theo vai) ──
create or replace function public.vh_vd_ds(p_ma text, p_nhom text default 'dang_xl', p_tim text default '', p_bo integer default 0, p_lay integer default 50)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v text := vh__vai(p_ma); q text := nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), ''); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  with x0 as (
    select vd.*, vh__vd_nhom(vd.vc_tt_id, vd.vc_loi) nhom, o.customer_name, o.giao_khu_vuc
    from vh_vd vd
    left join lateral (select k.customer_name, k.giao_khu_vuc from kiot_orders k where k.code = vd.ma_dh and k.kiot_da_xoa is null
                       order by k.modified_date desc nulls last limit 1) o on true
    where vd.hang_vc = 'nhattin' and case when q is null then vd.tao_luc > now() - interval '90 days'
               else vd.ma_van_don ilike '%' || q || '%' or vd.ma_dh ilike '%' || q || '%' or vd.ref_code ilike '%' || q || '%'
                    or (v = 'nv' and vd.nt ->> 'receiver_name' ilike '%' || q || '%') end),
  x as (select x0.*, vh__canh_vd(x0.nhom, x0.vc_tt_id, x0.tao_luc, x0.vc_luc, x0.vc_du_kien) canh from x0),
  y as (select * from x where coalesce(p_nhom, '') = ''
                           or (p_nhom = 'dang_xl' and x.nhom in ('cho_lay', 'dang_di', 'dang_giao', 'su_co', 'chua_thay'))
                           or (p_nhom = 'chua_gan' and x.ma_dh is null)
                           or (p_nhom = 'chu_y' and x.canh is not null)
                           or x.nhom = p_nhom)
  select jsonb_build_object('vai', v, 'tong', (select count(*) from y),
    'dem', coalesce((select jsonb_object_agg(n, c) from (select x.nhom n, count(*) c from x group by x.nhom) z), '{}'),
    'chua_gan', (select count(*) from x where x.ma_dh is null),
    'chu_y', (select count(*) from x where x.canh is not null),
    'dong', coalesce((select jsonb_agg(jsonb_build_object(
        'ma_van_don', p.ma_van_don, 'ma_dh', p.ma_dh, 'ref_code', p.ref_code, 'nguon', p.nguon, 'tao_luc', p.tao_luc, 'tao_boi', p.tao_boi,
        'khach', case when v = 'nv' then p.customer_name else vh__bo_so(p.customer_name) end,
        'tinh_nhan', coalesce(p.tinh_nhan, nullif(split_part(coalesce(p.giao_khu_vuc, ''), ' - ', 1), '')),
        'nhom', p.nhom, 'canh', p.canh, 'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien, 'ngay_lay', p.ngay_lay,
        'vc_kiem', p.vc_kiem, 'vc_loi', p.vc_loi, 'moi', p.vc_ls -> -1, 'so_kien', p.so_kien,
        -- vài trường cho bảng (như trang Nhất Tín): dịch vụ, cân, HTTT, quận; tiền + người nhận chỉ vai nv
        'nt', case when p.nt is null then null else jsonb_strip_nulls(jsonb_build_object(
                'service', p.nt ->> 'service', 'weight', p.nt ->> 'weight', 'pay_method', p.nt ->> 'pay_method',
                'receiver_district', p.nt ->> 'receiver_district', 'date_delivery', p.nt ->> 'date_delivery')
              || case when v = 'nv' then jsonb_strip_nulls(jsonb_build_object('receiver_name', p.nt ->> 'receiver_name',
                   'receiver_address', p.nt ->> 'receiver_address', 'cod_amt', p.nt ->> 'cod_amt', 'total_fee', p.nt ->> 'total_fee',
                   'cod_fee', p.nt ->> 'cod_fee')) else '{}' end) end,
        'goi_y', case when p.ma_dh is null then p.goi_y -> 0 end, 'goi_y_luc', p.goi_y_luc) order by coalesce(p.vc_luc, p.tao_luc) desc)
      from (select * from y order by coalesce(y.vc_luc, y.tao_luc) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $function$;

create or replace function public.vh_vd_ct(p_ma text, p_ma_van_don text) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare v text := vh__vai(p_ma); vd vh_vd; o kiot_orders; d vh_don;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into vd from vh_vd where ma_van_don = upper(trim(coalesce(p_ma_van_don, '')));
  if vd.ma_van_don is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  if vd.ma_dh is not null then
    select * into o from kiot_orders where code = vd.ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
    select * into d from vh_don where ma_dh = vd.ma_dh;
  end if;
  return jsonb_build_object('vai', v, 'vd', to_jsonb(vd) - 'vc_ls' - 'nt' || jsonb_build_object(
      'nhom', vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), 'vc_ls', coalesce(vd.vc_ls, '[]'), 'nt', vh__nt_xem(vd.nt, v),
      'canh', vh__canh_vd(vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), vd.vc_tt_id, vd.tao_luc, vd.vc_luc, vd.vc_du_kien),
      'khach', case when o.id is null then null when v = 'nv' then o.customer_name else vh__bo_so(o.customer_name) end,
      'sale', o.sold_by_name, 'buoc_don', case when o.id is null then null when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
      'so_kien_don', d.so_kien,
      'goi_y', case when vd.ma_dh is null then (select coalesce(jsonb_agg(g || jsonb_build_object(
          'khach', case when v = 'nv' then k.customer_name else vh__bo_so(k.customer_name) end, 'tong', case when v = 'nv' then round(k.total) end, 'sale', k.sold_by_name,
          'kv', k.giao_khu_vuc, 'buoc', case when k.status = 4 then 'huy' else coalesce(dd.buoc, 'cho_dong') end, 'mvd_cu', dd.ma_van_don) order by n), '[]')
        from jsonb_array_elements(coalesce(vd.goi_y, '[]')) with ordinality t(g, n)
        left join lateral (select * from kiot_orders where code = g ->> 'dh' and kiot_da_xoa is null order by modified_date desc nulls last limit 1) k on true
        left join vh_don dd on dd.ma_dh = g ->> 'dh') end));
end $function$;

-- ── bảng kê bàn giao 1 ngày (giờ VN) theo hãng: các đơn đã chuyển sang "Đã gửi VC" trong ngày ──
create or replace function public.vh_bang_ke(p_ma text, p_ngay date, p_hang text default '') returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Không có quyền'); end if;
  return jsonb_build_object('vai', v, 'dong', coalesce((select jsonb_agg(z order by z.luc) from (
    select distinct on (b.ma_dh) b.ma_dh, b.luc, b.nguoi, coalesce(b.hang_vc, d.hang_vc) hang_vc, o.branch_name chi_nhanh,
           coalesce(d.ma_van_don, b.ma_van_don) ma_van_don, d.so_kien,
           (select string_agg(x.ma_van_don, ', ' order by x.tao_luc) from vh_vd x where x.ma_dh = b.ma_dh and x.ma_van_don <> coalesce(d.ma_van_don, '')) vd_them,
           (select sum(x.so_kien) from vh_vd x where x.ma_dh = b.ma_dh and x.hang_vc = 'nhattin') kien_gui,
           case when v = 'nv' then o.customer_name else vh__bo_so(o.customer_name) end khach,
           coalesce((select x.tinh_nhan from vh_vd x where x.ma_van_don = d.ma_van_don), nullif(split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1), '')) den,
           case when v = 'nv' then (select (x.nt ->> 'cod_amt')::numeric from vh_vd x where x.ma_van_don = d.ma_van_don and x.nt ->> 'cod_amt' ~ '^[0-9.]+$') end cod
    from vh_buoc b
    join vh_don d on d.ma_dh = b.ma_dh
    left join lateral (select * from kiot_orders k where k.code = b.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    where b.buoc = 'da_gui' and (b.luc at time zone 'Asia/Ho_Chi_Minh')::date = p_ngay
      and d.buoc not in ('cho_dong', 'da_nhan', 'da_dong')
      and (coalesce(p_hang, '') = '' or coalesce(b.hang_vc, d.hang_vc) = p_hang)
    order by b.ma_dh, b.luc desc) z), '[]'));
end $function$;

-- ── quyền: hàm nội bộ chỉ service_role; hàm trang cho anon / authenticated (kiểm mã bên trong) ──
revoke all on function public.vh__nt_xem(jsonb, text) from public, anon, authenticated;
revoke all on function public.vh__canh_don(text, text, int, timestamptz, timestamptz, timestamptz, timestamptz, int, bigint) from public, anon, authenticated;
revoke all on function public.vh__canh_vd(text, int, timestamptz, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public.vh__vc_ghi_sv(text, int, text, timestamptz, jsonb, text, text, timestamptz, text, timestamptz, jsonb) from public, anon, authenticated;
grant execute on function public.vh__vc_ghi_sv(text, int, text, timestamptz, jsonb, text, text, timestamptz, text, timestamptz, jsonb) to service_role;
revoke all on function public.vh__quet_ghi_chu_hd(timestamptz) from public, anon, authenticated;
revoke all on function public.vh__vd_gan(text, text, text, text) from public, anon, authenticated;
revoke all on function public.vh__loc(date, date, text, boolean) from public, anon, authenticated;
revoke all on function public.vh_cap_nhat(text, text, jsonb) from public;
grant execute on function public.vh_cap_nhat(text, text, jsonb) to anon, authenticated;
revoke all on function public.vh_ds(text, date, date, text, text, boolean, int, int, text) from public;
grant execute on function public.vh_ds(text, date, date, text, text, boolean, int, int, text) to anon, authenticated;
revoke all on function public.vh_don_ct(text, text) from public;
grant execute on function public.vh_don_ct(text, text) to anon, authenticated;
revoke all on function public.vh_vd_ds(text, text, text, int, int) from public;
grant execute on function public.vh_vd_ds(text, text, text, int, int) to anon, authenticated;
revoke all on function public.vh_vd_ct(text, text) from public;
grant execute on function public.vh_vd_ct(text, text) to anon, authenticated;
revoke all on function public.vh_bang_ke(text, date, text) from public;
grant execute on function public.vh_bang_ke(text, date, text) to anon, authenticated;
