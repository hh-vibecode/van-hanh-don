-- Luồng 8 bước theo bộ tin nhắn nhóm "THT - Hệ Thống" (anh duyệt 15/12/2026: "auke xác nhận làm đi, phần zalo bỏ qua"). Monsieur Claude
-- 01 Yêu cầu xuất hàng (cho_dong) · 02 Đã tiếp nhận (da_nhan) · 03 Yêu cầu điều chuyển (dieu_chuyen) · 04 Đã hoàn tất điều chuyển (da_dieu_chuyen)
-- · 05 Đã đóng hàng (da_dong) · 06 Đã đặt vận chuyển (da_dat_vc) · 07 Đã bàn giao VC (da_gui → dang_giao → da_giao theo hãng) · 08 Khách đã nhận đủ (khach_nhan)
-- + Phát sinh vấn đề (vh_don.van_de, mở / đóng, không đổi bước). Thông tin từng bước: vh_don.ct (jsonb, khoá theo bước), nhật ký vh_buoc.ct.
-- Vai mới Kinh doanh (kd), Kế toán (kt) — quyền như Quản lý. Ảnh / video kèm định vị (vh_tep.vi_do / kinh_do) nếu máy cho phép.
-- Chạy lại nhiều lần được.

alter table vh_don add column if not exists ct jsonb not null default '{}';
alter table vh_don add column if not exists van_de jsonb;
alter table vh_buoc add column if not exists ct jsonb;
alter table vh_tep add column if not exists vi_do double precision;
alter table vh_tep add column if not exists kinh_do double precision;
alter table vh_don drop constraint if exists vh_don_buoc_check;
alter table vh_don add constraint vh_don_buoc_check check (buoc in ('cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao','da_giao','khach_nhan','hoan'));
alter table vh_tk drop constraint if exists vh_tk_vai_check;
alter table vh_tk add constraint vh_tk_vai_check check (vai in ('qt','nv','kho','kd','kt'));
alter table vh_tep drop constraint if exists vh_tep_giai_doan_check;
alter table vh_tep add constraint vh_tep_giai_doan_check check (giai_doan in ('dong','gui','khac','yc','dieu_chuyen','dc_xong','dat_vc','nhan','van_de'));

-- Đọc giờ trong ct an toàn (chuỗi hỏng → null, không làm lỗi danh sách).
create or replace function vh__gio(t text) returns timestamptz language plpgsql immutable as $$
begin return case when t ~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}' then t::timestamptz end; exception when others then return null; end $$;
-- Cảnh báo thêm: vấn đề đang mở (đỏ) · trễ hẹn bước 02 / 03 / 06 (cam).
create or replace function vh__canh_them(p_buoc text, p_ct jsonb, p_van_de jsonb) returns text language sql stable as $$
  select case
    when p_van_de is not null then 'van_de'
    when p_buoc in ('da_nhan', 'dieu_chuyen', 'da_dieu_chuyen') and vh__gio(p_ct #>> '{nhan,du_kien}') < now() then 'tre_hen'
    when p_buoc = 'dieu_chuyen' and vh__gio(p_ct #>> '{dc,han}') < now() then 'tre_hen'
    when p_buoc = 'da_dat_vc' and vh__gio(p_ct #>> '{dat_vc,du_kien_lay}') < now() - interval '1 hour' then 'tre_hen'
  end $$;


CREATE OR REPLACE FUNCTION public.vh__canh_don(p_buoc text, p_hang text, p_tt integer, p_ngay timestamp with time zone, p_cn timestamp with time zone, p_vc_luc timestamp with time zone, p_du_kien timestamp with time zone, p_so_kien integer, p_kien_gui bigint)
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$
  select case
    when p_buoc in ('da_gui','dang_giao') and p_tt in (6, 7, 11, 17) then 'su_co'
    when p_buoc in ('da_gui','dang_giao') and p_so_kien > 0 and p_kien_gui is not null and p_kien_gui < p_so_kien then 'thieu_kien'
    when p_buoc in ('da_gui','dang_giao') and p_du_kien < now() then 'qua_hen'
    when p_buoc = 'da_gui' and p_hang = 'nhattin' and coalesce(p_tt, 2) in (1, 2, 12) and p_cn < now() - interval '4 hours' then 'chua_lay'
    when p_buoc in ('da_gui','dang_giao') and p_hang = 'nhattin' and p_tt in (3, 13, 15) and p_vc_luc < now() - interval '24 hours' then 'dung_im'
    when p_buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') and p_ngay < now() - interval '1 day' then 'chua_gui'
  end
$function$
;

drop function if exists vh__loc(date, date, text, boolean);
CREATE OR REPLACE FUNCTION public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean)
 RETURNS TABLE(ma_dh text, ngay timestamp with time zone, chi_nhanh text, sale text, khach text, tong numeric, kiot_tt text, dia_chi text, khu_vuc text, buoc text, hang_vc text, ma_van_don text, ghi_chu text, cap_nhat_luc timestamp with time zone, cap_nhat_boi text, so_anh integer, so_video integer, vc_tt_id integer, vc_tt text, vc_luc timestamp with time zone, vc_du_kien timestamp with time zone, so_kien integer, kien_gui bigint, ct jsonb, van_de jsonb, canh text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with q as (select nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '') q),
  z as (
    select o.code, o.purchase_date, o.branch_name, o.sold_by_name, o.customer_name, o.total, o.status_value,
           o.giao_dia_chi, o.giao_khu_vuc,
           case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end buoc,
           d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
           (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'anh')::int so_anh,
           (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'video')::int so_video,
           d.vc_tt_id, d.vc_tt, d.vc_luc, d.vc_du_kien, d.so_kien,
           (select sum(v.so_kien) from vh_vd v where v.ma_dh = o.code and v.hang_vc = 'nhattin') kien_gui,
           coalesce(d.ct, '{}') ct, d.van_de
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
  select z.*, coalesce(vh__canh_them(z.buoc, z.ct, z.van_de), vh__canh_don(z.buoc, z.hang_vc, z.vc_tt_id, z.purchase_date, z.cap_nhat_luc, z.vc_luc, z.vc_du_kien, z.so_kien, z.kien_gui)) from z
$function$
;

CREATE OR REPLACE FUNCTION public.vh__quet_ghi_chu_hd(p_tu timestamp with time zone DEFAULT (now() - '1 day'::interval))
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    if d.ma_dh is null or d.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') then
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
end $function$
;

CREATE OR REPLACE FUNCTION public.vh__vd_gan(p_mvd text, p_dh text, p_ten text, p_ghi_chu text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v vh_vd; d vh_don; v_dh text := upper(trim(p_dh)); kq text;
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_mvd)) for update;
  if v.ma_van_don is null then raise exception 'Chưa theo dõi vận đơn %', p_mvd; end if;
  if not exists (select 1 from kiot_orders where code = v_dh and kiot_da_xoa is null) then raise exception 'Không thấy đơn % trên Kiot', v_dh; end if;
  update vh_vd set ma_dh = v_dh where ma_van_don = v.ma_van_don;
  select * into d from vh_don where ma_dh = v_dh for update;
  if d.ma_dh is null or d.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') then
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
end $function$
;

CREATE OR REPLACE FUNCTION public.vh__vc_ghi_sv(p_ma_van_don text, p_tt_id integer, p_tt text, p_du_kien timestamp with time zone, p_ls jsonb, p_loi text, p_tinh_nhan text DEFAULT NULL::text, p_ngay_lay timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ref text DEFAULT NULL::text, p_luc timestamp with time zone DEFAULT NULL::timestamp with time zone, p_nt jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
       and (d.buoc in ('da_dat_vc', 'da_gui', 'dang_giao') or (d.buoc in ('hoan', 'da_giao') and d.cap_nhat_boi = v_ten)) then
      update vh_don set buoc = moi, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = d.ma_dh;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
      values (d.ma_dh, moi, d.hang_vc, d.ma_van_don, v.vc_tt, v_ten, 'nhattin', least(coalesce(v.vc_luc, now()), now()));
      kq := moi;
    end if;
  end loop;
  return jsonb_build_object('buoc', kq, 'tt', v.vc_tt,
    'can_ghep', (select ma_dh is null and goi_y_luc is null from vh_vd where ma_van_don = v.ma_van_don));
end $function$
;

CREATE OR REPLACE FUNCTION public.vh_bang_ke(p_ma text, p_ngay date, p_hang text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Không có quyền'); end if;
  return jsonb_build_object('vai', v, 'dong', coalesce((select jsonb_agg(z order by z.luc) from (
    select distinct on (b.ma_dh) b.ma_dh, b.luc, b.nguoi, coalesce(b.hang_vc, d.hang_vc) hang_vc, o.branch_name chi_nhanh,
           coalesce(d.ma_van_don, b.ma_van_don) ma_van_don, d.so_kien,
           (select string_agg(x.ma_van_don, ', ' order by x.tao_luc) from vh_vd x where x.ma_dh = b.ma_dh and x.ma_van_don <> coalesce(d.ma_van_don, '')) vd_them,
           (select sum(x.so_kien) from vh_vd x where x.ma_dh = b.ma_dh and x.hang_vc = 'nhattin') kien_gui,
           case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end khach,
           coalesce((select x.tinh_nhan from vh_vd x where x.ma_van_don = d.ma_van_don), nullif(split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1), '')) den,
           case when v in ('kho', 'nv') then (select (x.nt ->> 'cod_amt')::numeric from vh_vd x where x.ma_van_don = d.ma_van_don and x.nt ->> 'cod_amt' ~ '^[0-9.]+$') end cod
    from vh_buoc b
    join vh_don d on d.ma_dh = b.ma_dh
    left join lateral (select * from kiot_orders k where k.code = b.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    where b.buoc = 'da_gui' and (b.luc at time zone 'Asia/Ho_Chi_Minh')::date = p_ngay
      and d.buoc not in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc')
      and (coalesce(p_hang, '') = '' or coalesce(b.hang_vc, d.hang_vc) = p_hang)
    order by b.ma_dh, b.luc desc) z), '[]'));
end $function$
;

drop function if exists vh__them_tep_sv(text, text, text, text, bigint, text, text);
CREATE OR REPLACE FUNCTION public.vh__them_tep_sv(p_ma_dh text, p_giai_doan text, p_kieu text, p_duong_dan text, p_kich_thuoc bigint, p_nguoi text, p_nguoi_id text, p_vi_do double precision DEFAULT NULL::double precision, p_kinh_do double precision DEFAULT NULL::double precision)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ma text := upper(trim(coalesce(p_ma_dh, ''))); v_id bigint;
begin
  if not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then raise exception 'Không thấy đơn %', v_ma; end if;
  if left(coalesce(p_duong_dan, ''), length(v_ma) + 1) <> v_ma || '/' then raise exception 'Đường dẫn tệp không khớp mã đơn'; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'vh-don' and name = p_duong_dan) then
    raise exception 'Chưa thấy tệp trên kho lưu trữ — tải lên lại';
  end if;
  insert into vh_tep (ma_dh, giai_doan, kieu, duong_dan, kich_thuoc, nguoi, nguoi_id, vi_do, kinh_do)
  values (v_ma, p_giai_doan, p_kieu, p_duong_dan, p_kich_thuoc, p_nguoi, p_nguoi_id,
          case when p_vi_do between -90 and 90 and p_kinh_do between -180 and 180 then p_vi_do end,
          case when p_vi_do between -90 and 90 and p_kinh_do between -180 and 180 then p_kinh_do end)
  returning id into v_id;
  return v_id;
end $function$
;
revoke all on function vh__them_tep_sv(text, text, text, text, bigint, text, text, double precision, double precision) from public, anon, authenticated;
grant execute on function vh__them_tep_sv(text, text, text, text, bigint, text, text, double precision, double precision) to service_role;

CREATE OR REPLACE FUNCTION public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don; o vh_don;
        v_ten text; v_id text; v_kien int; v_gc text; v_ct jsonb; v_vd jsonb; v_ghi text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được — cần mã KHO'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  v_id  := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
  if jsonb_typeof(p_ds) <> 'array' or jsonb_array_length(p_ds) = 0 then raise exception 'Danh sách trống'; end if;
  if jsonb_array_length(p_ds) > 500 then raise exception 'Tối đa 500 đơn / lần'; end if;
  for e in select * from jsonb_array_elements(p_ds) loop
    v_ma := upper(trim(coalesce(e ->> 'ma', ''))); v_buoc := e ->> 'buoc';
    if v_buoc is null or v_buoc not in ('cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao','da_giao','khach_nhan','hoan') then
      raise exception 'Bước không hợp lệ: %', coalesce(v_buoc, '(trống)');
    end if;
    v_kien := null;
    if e ? 'so_kien' then
      if coalesce(e ->> 'so_kien', '') !~ '^\d{1,3}$' or (e ->> 'so_kien')::int < 1 then raise exception 'Số kiện phải từ 1 đến 999'; end if;
      v_kien := (e ->> 'so_kien')::int;
    end if;
    -- ct: thông tin bước, dạng {khoá bước: {...}}; van_de: mở vấn đề {nd, so_lieu, de_xuat}; xong_van_de: đóng vấn đề
    v_ct := case when jsonb_typeof(e -> 'ct') = 'object' then e -> 'ct' end;
    if v_ct is not null and length(v_ct::text) > 6000 then raise exception 'Thông tin bước quá dài'; end if;
    v_vd := case when jsonb_typeof(e -> 'van_de') = 'object' then e -> 'van_de' end;
    if v_vd is not null and (coalesce(trim(v_vd ->> 'nd'), '') = '' or length(v_vd::text) > 2000) then raise exception 'Nhập nội dung vấn đề'; end if;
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
      ct         = case when v_ct is not null then coalesce(ct, '{}') || v_ct else ct end,
      van_de     = case when v_vd is not null then v_vd || jsonb_build_object('nguoi', v_ten, 'luc', now())
                        when (e ->> 'xong_van_de') = 'true' then null else van_de end,
      cap_nhat_luc = now(), cap_nhat_boi = v_ten
    where ma_dh = v_ma returning * into d;
    if d.ma_dh is null then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, so_kien, nguoi_kiem, ct, van_de, cap_nhat_luc, cap_nhat_boi)
      values (v_ma, v_buoc, nullif(trim(e ->> 'hang_vc'), ''), nullif(upper(trim(e ->> 'ma_van_don')), ''),
              nullif(trim(e ->> 'ghi_chu'), ''), v_kien, nullif(left(trim(e ->> 'nguoi_kiem'), 40), ''), coalesce(v_ct, '{}'),
              case when v_vd is not null then v_vd || jsonb_build_object('nguoi', v_ten, 'luc', now()) end, now(), v_ten)
      returning * into d;
    elsif d.ma_van_don is distinct from o.ma_van_don or d.hang_vc is distinct from o.hang_vc then
      update vh_don set vc_tt_id = null, vc_tt = null, vc_luc = null, vc_du_kien = null, vc_ls = null, vc_kiem = null, vc_loi = null
      where ma_dh = v_ma;
    end if;
    -- nhật ký: ghi chú + số kiện + người kiểm
    v_gc := nullif(concat_ws(' · ', nullif(trim(e ->> 'ghi_chu'), ''),
              case when v_kien is not null then v_kien || ' kiện' end,
              case when nullif(trim(e ->> 'nguoi_kiem'), '') is not null then 'Người kiểm: ' || left(trim(e ->> 'nguoi_kiem'), 40) end), '');
    -- nhật ký: mở / đóng vấn đề ghi bước riêng (không đổi bước đơn)
    v_ghi := case when v_vd is not null then 'van_de' when (e ->> 'xong_van_de') = 'true' then 'xong_van_de' else v_buoc end;
    if v_vd is not null then v_gc := nullif(concat_ws(' · ', v_vd ->> 'nd', v_gc), ''); end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, ct)
    values (v_ma, v_ghi, d.hang_vc, d.ma_van_don, v_gc, v_ten, v_id, coalesce(v_ct, v_vd));
    n := n + 1;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
end $function$
;

CREATE OR REPLACE FUNCTION public.vh_don_ct(p_ma text, p_ma_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
              'khach', case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
              'khu_vuc', case when v = 'xem' then split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1) else o.giao_khu_vuc end,
              'hang', o.items, 'kiot_tt', o.status_value,
              'buoc', v_buoc,
              'hang_vc', d.hang_vc, 'ma_van_don', d.ma_van_don, 'ghi_chu', d.ghi_chu,
              'cap_nhat_luc', d.cap_nhat_luc, 'cap_nhat_boi', d.cap_nhat_boi,
              'vc_tt_id', d.vc_tt_id, 'vc_tt', d.vc_tt, 'vc_luc', d.vc_luc, 'vc_du_kien', d.vc_du_kien,
              'vc_ls', coalesce(d.vc_ls, '[]'), 'vc_kiem', d.vc_kiem, 'vc_loi', d.vc_loi,
              'so_kien', d.so_kien, 'nguoi_kiem', d.nguoi_kiem, 'kien_gui', v_gui,
              'ct', coalesce(d.ct, '{}'), 'van_de', d.van_de,
              'canh', coalesce(vh__canh_them(v_buoc, coalesce(d.ct, '{}'), d.van_de), vh__canh_don(v_buoc, d.hang_vc, d.vc_tt_id, o.purchase_date, d.cap_nhat_luc, d.vc_luc, d.vc_du_kien, d.so_kien, v_gui)))
          || case when v in ('kho', 'nv') then jsonb_build_object('dia_chi', o.giao_dia_chi) else '{}' end
          || case when v in ('kho', 'nv') then jsonb_build_object('ma_kh', o.customer_code, 'tong', o.total) else '{}' end,
    'vd', coalesce((select jsonb_agg(jsonb_build_object('ma_van_don', x.ma_van_don, 'so_kien', x.so_kien, 'nhom', vh__vd_nhom(x.vc_tt_id, x.vc_loi),
              'vc_tt', x.vc_tt, 'vc_luc', x.vc_luc, 'ngay_lay', x.ngay_lay, 'nt', vh__nt_xem(x.nt, v)) order by x.tao_luc)
              from vh_vd x where x.ma_dh = v_ma), '[]'),
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', b.buoc, 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', b.ghi_chu, 'ct', b.ct) order by b.luc) from vh_buoc b where b.ma_dh = v_ma), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc, 'vi_do', t.vi_do, 'kinh_do', t.kinh_do,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma), '[]'));
end $function$
;

CREATE OR REPLACE FUNCTION public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text DEFAULT ''::text, p_tim text DEFAULT ''::text, p_chi_giao boolean DEFAULT false, p_bo integer DEFAULT 0, p_lay integer DEFAULT 50, p_cs text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with x0 as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao)),
  x as (select * from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs),
  y as (select * from x where coalesce(p_buoc, '') = ''
                           or (p_buoc = 'chuan_bi' and x.buoc in ('da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc'))
                           or (p_buoc = 'dc' and x.buoc in ('dieu_chuyen', 'da_dieu_chuyen'))
                           or (p_buoc = 'van_de' and x.van_de is not null)
                           or (p_buoc = 'chua_xong' and x.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc'))
                           or (p_buoc = 'dang_di' and x.buoc in ('da_gui', 'dang_giao'))
                           or (p_buoc = 'xong_loi' and x.buoc in ('hoan', 'huy'))
                           or (p_buoc = 'chu_y' and x.canh is not null)
                           or x.buoc = p_buoc)
  select jsonb_build_object(
    'vai', v,
    'tong', (select count(*) from y),
    'chu_y', (select count(*) from x where x.canh is not null),
    'van_de', (select count(*) from x where x.van_de is not null),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by n desc, c)
                    from (select x0.chi_nhanh c, count(*) n from x0 where x0.chi_nhanh is not null group by x0.chi_nhanh) z), '[]'),
    'dong', coalesce((select jsonb_agg(
               case when v in ('kho', 'nv') then to_jsonb(p)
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
end $function$
;

CREATE OR REPLACE FUNCTION public.vh_tk_luu(p_ma text, p_nick text, p_ten text, p_vai text, p_mk text, p_khoa boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v text := vh__vai(p_ma); n text := lower(trim(coalesce(p_nick, ''))); toi text := substr(nullif(current_setting('vh.id', true), ''), 4);
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  if n !~ '^[a-z0-9_.-]{3,30}$' then return jsonb_build_object('loi', 'Tên đăng nhập 3–30 ký tự: chữ thường không dấu, số, . _ -'); end if;
  if coalesce(trim(p_ten), '') = '' then return jsonb_build_object('loi', 'Nhập tên hiển thị'); end if;
  if p_vai not in ('qt', 'nv', 'kho', 'kd', 'kt') then return jsonb_build_object('loi', 'Vai không hợp lệ'); end if;
  if n = toi and (p_vai <> 'qt' or p_khoa) then return jsonb_build_object('loi', 'Không tự hạ quyền / khoá chính mình'); end if;
  if coalesce(p_mk, '') <> '' and length(p_mk) < 6 then return jsonb_build_object('loi', 'Mật khẩu tối thiểu 6 ký tự'); end if;
  if exists (select 1 from vh_tk where nick = n) then
    update vh_tk set ten = left(trim(p_ten), 40), vai = p_vai, khoa = coalesce(p_khoa, false),
      mk_hash = case when coalesce(p_mk, '') <> '' then crypt(p_mk, gen_salt('bf', 10)) else mk_hash end,
      doi_mk_luc = case when coalesce(p_mk, '') <> '' then now() else doi_mk_luc end where nick = n;
    if coalesce(p_mk, '') <> '' or p_khoa then delete from vh_phien where nick = n; end if;
  else
    if coalesce(p_mk, '') = '' then return jsonb_build_object('loi', 'Nhập mật khẩu cho tài khoản mới'); end if;
    insert into vh_tk (nick, ten, vai, mk_hash, khoa, tao_boi) values (n, left(trim(p_ten), 40), p_vai, crypt(p_mk, gen_salt('bf', 10)), coalesce(p_khoa, false), vh__ten());
  end if;
  return jsonb_build_object('ok', true);
end $function$
;

revoke all on function vh__canh_them(text, jsonb, jsonb), vh__gio(text) from public, anon, authenticated;
revoke all on function vh__loc(date, date, text, boolean) from public, anon, authenticated;
grant execute on function vh_cap_nhat(text, text, jsonb), vh_don_ct(text, text), vh_ds(text, date, date, text, text, boolean, integer, integer, text),
  vh_tk_luu(text, text, text, text, text, boolean), vh_bang_ke(text, date, text) to anon, authenticated;
