-- 21/12/2026 anh: "làm hết đi, và thêm cả cột STT nhé" — 6 đề xuất của Jaycie.  Monsieur Claude
-- (1) Nơi đóng: Sale chọn lúc đề xuất — kho đóng / cửa hàng tự đóng (ct.yc.noi_dong = 'kho' | 'cua_hang').
-- (2) Danh sách trả len_luc (ngày đề xuất) để có cột Ngày; sắp theo ngày đề xuất mới nhất.
-- (3)(4) Phiếu điều chuyển nội bộ = PHIẾU CHUYỂN HÀNG KIOT (TRF…). Anh 21/12: "m là app vận đơn riêng, chủ động lấy api của kiot … t cho phép"
--        → app tự đọc API Kiot /transfers (CHỈ ĐỌC, secret VH_KIOT_*), lưu bảng vh_kiot_chuyen (lịch vh-kiot-chuyen 15 phút + nút tải lại).
--        Đề xuất phiếu → vh_don.loai = 'nb', ma_dh = mã TRF; luồng 01 → 02 → 05 → 07 → 08 (Kiot "Đã nhận" = 08 tự xong).
--        Đơn khách cần hàng cơ sở khác → gắn phiếu TRF (cho_don = mã DH); bước 03/04 chỉ theo phiếu Kiot, không khai tay nữa.
alter table vh_don add column if not exists loai text not null default 'khach';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'vh_don_loai_check') then
    alter table vh_don add constraint vh_don_loai_check check (loai in ('khach', 'nb'));
  end if;
end $$;
-- Phiếu chuyển hàng Kiot (đồng bộ bằng vh-api, chỉ service_role ghi)
create table if not exists vh_kiot_chuyen (
  id bigint primary key, ma text not null unique, tu text, den text, tt int, ghi_chu text,
  ngay_chuyen timestamptz, ngay_nhan timestamptz, hang jsonb not null default '[]', dong_bo_luc timestamptz not null default now());
alter table vh_kiot_chuyen enable row level security;
revoke all on vh_kiot_chuyen from public, anon, authenticated;
create table if not exists vh_kiot_moc (k text primary key, luc timestamptz not null);
alter table vh_kiot_moc enable row level security;
revoke all on vh_kiot_moc from public, anon, authenticated;

drop function if exists vh__loc(date, date, text, boolean);
CREATE OR REPLACE FUNCTION public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean)
 RETURNS TABLE(ma_dh text, ngay timestamp with time zone, chi_nhanh text, sale text, khach text, tong numeric, kiot_tt text, dia_chi text, khu_vuc text, buoc text, hang_vc text, ma_van_don text, ghi_chu text, cap_nhat_luc timestamp with time zone, cap_nhat_boi text, so_anh integer, so_video integer, vc_tt_id integer, vc_tt text, vc_luc timestamp with time zone, vc_du_kien timestamp with time zone, so_kien integer, kien_gui bigint, ct jsonb, van_de jsonb, canh text, len_luc timestamp with time zone, loai text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with q as (select nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '') q),
  z as (
    select d.ma_dh code, coalesce(o.purchase_date, d.len_luc, d.cap_nhat_luc) purchase_date,
           coalesce(o.branch_name, d.ct -> 'nb' ->> 'tu') branch_name, coalesce(o.sold_by_name, d.len_boi) sold_by_name,
           case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct -> 'nb' ->> 'den', '?') else o.customer_name end customer_name, o.total,
           coalesce(o.status_value, case kc.tt when 1 then 'Phiếu tạm' when 2 then 'Đang chuyển' when 3 then 'Đã nhận' when 4 then 'Đã huỷ' end) status_value,
           o.giao_dia_chi, o.giao_khu_vuc,
           case when o.status = 4 or kc.tt = 4 then 'huy' else d.buoc end buoc,
           d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'anh')::int so_anh,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'video')::int so_video,
           d.vc_tt_id, d.vc_tt, d.vc_luc, d.vc_du_kien, d.so_kien,
           (select sum(v.so_kien) from vh_vd v where v.ma_dh = d.ma_dh) kien_gui,
           coalesce(d.ct, '{}') ct, d.van_de, d.len_luc, d.loai
    from vh_don d cross join q
    left join lateral (select * from kiot_orders k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh
    where d.mau or ((not p_chi_giao or coalesce(o.giao_dia_chi, '') <> '')
      and case when q.q is null then
             (coalesce(d.len_luc, o.purchase_date, d.cap_nhat_luc) at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den
           else
             d.ma_dh ilike '%' || q.q || '%' or d.ma_van_don ilike '%' || q.q || '%'
             or o.customer_name ilike '%' || q.q || '%' or o.sold_by_name ilike '%' || q.q || '%' or (d.ct -> 'nb' ->> 'ma_kiot') ilike '%' || q.q || '%'
           end))
  select z.code, z.purchase_date, z.branch_name, z.sold_by_name, z.customer_name, z.total, z.status_value, z.giao_dia_chi, z.giao_khu_vuc, z.buoc,
         z.hang_vc, z.ma_van_don, z.ghi_chu, z.cap_nhat_luc, z.cap_nhat_boi, z.so_anh, z.so_video, z.vc_tt_id, z.vc_tt, z.vc_luc, z.vc_du_kien,
         z.so_kien, z.kien_gui, z.ct, z.van_de,
         coalesce(vh__canh_them(z.buoc, z.ct, z.van_de), vh__canh_don(z.buoc, z.hang_vc, z.vc_tt_id, z.purchase_date, z.cap_nhat_luc, z.vc_luc, z.vc_du_kien, z.so_kien, z.kien_gui)),
         z.len_luc, z.loai from z
$function$;
revoke all on function vh__loc(date, date, text, boolean) from public, anon, authenticated;

drop function if exists vh_ds(text, date, date, text, text, boolean, integer, integer, text);
CREATE OR REPLACE FUNCTION public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text DEFAULT ''::text, p_tim text DEFAULT ''::text, p_chi_giao boolean DEFAULT false, p_bo integer DEFAULT 0, p_lay integer DEFAULT 50, p_cs text DEFAULT ''::text, p_loai text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with xa as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao)),
  xm as (select * from xa where xa.ma_dh in (select ma_dh from vh_don where mau)),
  x0 as (select * from xa where xa.ma_dh not in (select ma_dh from vh_don where mau)),
  x as (select * from x0 where (coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs) and (coalesce(p_loai, '') = '' or x0.loai = p_loai)),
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
    'loai', coalesce((select jsonb_object_agg(l, n) from (select x0.loai l, count(*) n from x0 group by x0.loai) z), '{}'),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by n desc, c)
                    from (select x0.chi_nhanh c, count(*) n from x0 where x0.chi_nhanh is not null group by x0.chi_nhanh) z), '[]'),
    'dong', coalesce((select jsonb_agg(
               case when v in ('kho', 'nv') then to_jsonb(p) - 'k' || jsonb_build_object('noi_dong', p.ct -> 'yc' ->> 'noi_dong')
                    else jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
                      'khach', vh__bo_so(p.khach), 'khu_vuc', split_part(coalesce(p.khu_vuc, ''), ' - ', 1),
                      'buoc', p.buoc, 'hang_vc', p.hang_vc, 'ma_van_don', p.ma_van_don, 'ghi_chu', p.ghi_chu,
                      'cap_nhat_luc', p.cap_nhat_luc, 'cap_nhat_boi', p.cap_nhat_boi, 'so_anh', p.so_anh, 'so_video', p.so_video,
                      'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien,
                      'so_kien', p.so_kien, 'kien_gui', p.kien_gui, 'canh', case when p.mau then null else p.canh end,
                      'len_luc', p.len_luc, 'loai', p.loai, 'noi_dong', p.ct -> 'yc' ->> 'noi_dong')
                      || case when v = 'kho' then jsonb_build_object('dia_chi', p.dia_chi, 'khu_vuc', p.khu_vuc) else '{}' end
               end || jsonb_build_object('mau', p.mau) order by p.k, coalesce(p.len_luc, p.ngay) desc)
             from (select xm.*, true mau, 0 k from xm where greatest(p_bo, 0) = 0
                   union all (select y.*, false, 1 from y order by coalesce(y.len_luc, y.ngay) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200))) p), '[]'))
  into r;
  return r;
end $function$;
grant execute on function vh_ds(text, date, date, text, text, boolean, integer, integer, text, text) to anon, authenticated;

CREATE OR REPLACE FUNCTION public.vh_don_ct(p_ma text, p_ma_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; d vh_don; kc vh_kiot_chuyen;
        v_qt boolean := vh__qt(); v_gui bigint; v_buoc text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into d from vh_don where ma_dh = v_ma;
  if d.loai = 'nb' then select * into kc from vh_kiot_chuyen where ma = v_ma; end if;
  if coalesce(d.loai, 'khach') <> 'nb' then
    select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
    if o.id is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  end if;
  select sum(so_kien) into v_gui from vh_vd where ma_dh = v_ma;
  v_buoc := case when o.status = 4 or kc.tt = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end;
  return jsonb_build_object(
    'vai', v, 'quan_tri', v_qt,
    'don', jsonb_build_object('ma_dh', v_ma, 'ngay', coalesce(o.purchase_date, d.len_luc), 'chi_nhanh', coalesce(o.branch_name, d.ct -> 'nb' ->> 'tu'),
              'sale', coalesce(o.sold_by_name, d.len_boi), 'loai', coalesce(d.loai, 'khach'), 'len_luc', d.len_luc, 'len_boi', d.len_boi,
              'khach', case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct -> 'nb' ->> 'den', '?') when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
              'khu_vuc', case when v = 'xem' then split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1) else o.giao_khu_vuc end,
              'hang', coalesce(o.items, (select jsonb_agg(jsonb_build_object('code', h ->> 'productCode', 'name', h ->> 'productName', 'qty', (h ->> 'sendQuantity')::numeric,
                        'nhan', (h ->> 'receiveQuantity')::numeric)) from jsonb_array_elements(kc.hang) h)),
              'kiot_tt', coalesce(o.status_value, case kc.tt when 1 then 'Phiếu tạm' when 2 then 'Đang chuyển' when 3 then 'Đã nhận' when 4 then 'Đã huỷ' end),
              'chuyen', case when kc.id is not null then jsonb_build_object('tu', kc.tu, 'den', kc.den, 'tt', kc.tt, 'ngay_chuyen', kc.ngay_chuyen, 'ngay_nhan', kc.ngay_nhan, 'ghi_chu', kc.ghi_chu, 'dong_bo', kc.dong_bo_luc) end,
              'buoc', v_buoc, 'chua_len', d.ma_dh is null, 'mau', coalesce(d.mau, false),
              'hang_vc', d.hang_vc, 'ma_van_don', d.ma_van_don, 'ghi_chu', d.ghi_chu,
              'cap_nhat_luc', d.cap_nhat_luc, 'cap_nhat_boi', d.cap_nhat_boi,
              'vc_tt_id', d.vc_tt_id, 'vc_tt', d.vc_tt, 'vc_luc', d.vc_luc, 'vc_du_kien', d.vc_du_kien,
              'vc_ls', coalesce(d.vc_ls, '[]'), 'vc_kiem', d.vc_kiem, 'vc_loi', d.vc_loi,
              'so_kien', d.so_kien, 'nguoi_kiem', d.nguoi_kiem, 'kien_gui', v_gui,
              'ct', coalesce(d.ct, '{}'), 'van_de', d.van_de,
              'canh', coalesce(vh__canh_them(v_buoc, coalesce(d.ct, '{}'), d.van_de), vh__canh_don(v_buoc, d.hang_vc, d.vc_tt_id, coalesce(o.purchase_date, d.len_luc), d.cap_nhat_luc, d.vc_luc, d.vc_du_kien, d.so_kien, v_gui)))
          || case when v in ('kho', 'nv') then jsonb_build_object('dia_chi', o.giao_dia_chi) else '{}' end
          || case when v in ('kho', 'nv') then jsonb_build_object('ma_kh', o.customer_code, 'tong', o.total) else '{}' end,
    'nb', coalesce((select jsonb_agg(jsonb_build_object('ma', n.ma_dh, 'buoc', n.buoc, 'tu', n.ct -> 'nb' ->> 'tu', 'den', n.ct -> 'nb' ->> 'den',
              'kiot_tt', k2.tt, 'ngay_nhan', k2.ngay_nhan, 'so_mon', jsonb_array_length(coalesce(k2.hang, '[]')), 'luc', n.len_luc) order by n.len_luc)
              from vh_don n left join vh_kiot_chuyen k2 on k2.ma = n.ma_dh where n.loai = 'nb' and n.ct -> 'nb' ->> 'cho_don' = v_ma), '[]'),
    'vd', coalesce((select jsonb_agg(jsonb_build_object('ma_van_don', x.ma_van_don, 'so_kien', x.so_kien, 'nhom', vh__vd_nhom(x.vc_tt_id, x.vc_loi),
              'vc_tt', x.vc_tt, 'vc_luc', x.vc_luc, 'ngay_lay', x.ngay_lay, 'nt', vh__nt_xem(x.nt, v)) order by x.tao_luc)
              from vh_vd x where x.ma_dh = v_ma), '[]'),
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', b.buoc, 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', b.ghi_chu, 'ct', b.ct) order by b.luc) from vh_buoc b where b.ma_dh = v_ma), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc, 'vi_do', t.vi_do, 'kinh_do', t.kinh_do,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh__them_tep_sv(p_ma_dh text, p_giai_doan text, p_kieu text, p_duong_dan text, p_kich_thuoc bigint, p_nguoi text, p_nguoi_id text, p_vi_do double precision DEFAULT NULL::double precision, p_kinh_do double precision DEFAULT NULL::double precision)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ma text := upper(trim(coalesce(p_ma_dh, ''))); v_id bigint;
begin
  if not exists (select 1 from vh_don where ma_dh = v_ma) then raise exception 'Không thấy đơn % trong app', v_ma; end if;
  if exists (select 1 from vh_don where ma_dh = v_ma and mau) then raise exception 'ĐƠN MẪU — không thêm ảnh / video'; end if;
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
end $function$;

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
           (select sum(x.so_kien) from vh_vd x where x.ma_dh = b.ma_dh) kien_gui,
           case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end khach,
           coalesce((select x.tinh_nhan from vh_vd x where x.ma_van_don = d.ma_van_don), nullif(split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1), '')) den,
           case when v in ('kho', 'nv') then (select (x.nt ->> 'cod_amt')::numeric from vh_vd x where x.ma_van_don = d.ma_van_don and x.nt ->> 'cod_amt' ~ '^[0-9.]+$') end cod
    from vh_buoc b
    join vh_don d on d.ma_dh = b.ma_dh
    left join lateral (select * from kiot_orders k where k.code = b.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    where b.buoc = 'da_gui' and not d.mau and d.loai <> 'nb' and (b.luc at time zone 'Asia/Ho_Chi_Minh')::date = p_ngay
      and d.buoc not in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc')
      and (coalesce(p_hang, '') = '' or coalesce(b.hang_vc, d.hang_vc) = p_hang)
    order by b.ma_dh, b.luc desc) z), '[]'));
end $function$;

-- Đề xuất đơn khách (bước 01) — thêm nơi đóng
drop function if exists vh_len_don(text, text, text);
create or replace function public.vh_len_don(p_ma text, p_ten text, p_dh text, p_noi text default 'kho')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_ten text; v_dh text := upper(trim(coalesce(p_dh, ''))); o kiot_orders; vv vh_vd; v_kq text;
        v_noi text := case when p_noi = 'cua_hang' then 'cua_hang' else 'kho' end;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Mã XEM không lên đơn được'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into o from kiot_orders where code = v_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('loi', 'Không thấy đơn ' || v_dh || ' trên Kiot'); end if;
  if o.status = 4 then return jsonb_build_object('loi', 'Đơn ' || v_dh || ' đã huỷ trên Kiot'); end if;
  insert into vh_don (ma_dh, buoc, cap_nhat_luc, cap_nhat_boi, len_luc, len_boi, ct)
  values (v_dh, 'cho_dong', now(), v_ten, now(), v_ten, jsonb_build_object('yc', jsonb_build_object('noi_dong', v_noi))) on conflict (ma_dh) do nothing;
  if not found then return jsonb_build_object('da_co', true, 'ma_dh', v_dh); end if;
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id, ct)
  values (v_dh, 'cho_dong', 'Lên đơn từ Kiot · ' || case v_noi when 'cua_hang' then 'Cửa hàng tự đóng' else 'Kho đóng' end, v_ten,
          coalesce(nullif(current_setting('vh.id', true), ''), 'kho'), jsonb_build_object('yc', jsonb_build_object('noi_dong', v_noi)));
  for vv in select * from vh_vd where ma_dh = v_dh order by coalesce(ngay_lay, tao_luc) loop
    v_kq := vh__vd_gan(vv.ma_van_don, v_dh, 'Vận đơn đã nối sẵn', 'Vận đơn ' || vv.ma_van_don || ' đã nối với đơn trước khi lên đơn');
  end loop;
  return jsonb_build_object('ok', true, 'ma_dh', v_dh, 'van_don', v_kq is not null);
end $$;
revoke all on function vh_len_don(text, text, text, text) from public;
grant execute on function vh_len_don(text, text, text, text) to anon, authenticated;

-- Ghi phiếu chuyển hàng Kiot (vh-api gọi bằng service_role). Kiot báo "Đã nhận" (3) → phiếu trong app tự sang 08 "Cơ sở đã nhận đủ".
create or replace function public.vh__kiot_chuyen_ghi_sv(p_ds jsonb, p_moc timestamptz default null)
returns int language plpgsql security definer set search_path to 'public' as $$
declare e jsonb; n int := 0; d vh_don;
begin
  for e in select * from jsonb_array_elements(coalesce(p_ds, '[]')) loop
    insert into vh_kiot_chuyen (id, ma, tu, den, tt, ghi_chu, ngay_chuyen, ngay_nhan, hang, dong_bo_luc)
    values ((e ->> 'id')::bigint, upper(e ->> 'ma'), e ->> 'tu', e ->> 'den', (e ->> 'tt')::int, nullif(e ->> 'ghi_chu', ''),
            (e ->> 'ngay_chuyen')::timestamptz, (e ->> 'ngay_nhan')::timestamptz, coalesce(e -> 'hang', '[]'), now())
    on conflict (id) do update set ma = excluded.ma, tu = excluded.tu, den = excluded.den, tt = excluded.tt, ghi_chu = excluded.ghi_chu,
      ngay_chuyen = excluded.ngay_chuyen, ngay_nhan = excluded.ngay_nhan, hang = excluded.hang, dong_bo_luc = now();
    n := n + 1;
    if (e ->> 'tt')::int = 3 then
      select * into d from vh_don where ma_dh = upper(e ->> 'ma') and loai = 'nb' and not mau for update;
      if d.ma_dh is not null and d.buoc <> 'khach_nhan' then
        update vh_don set buoc = 'khach_nhan', cap_nhat_luc = now(), cap_nhat_boi = 'Kiot (tự động)' where ma_dh = d.ma_dh;
        insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id, luc)
        values (d.ma_dh, 'khach_nhan', 'Kiot: ' || coalesce(e ->> 'den', 'cơ sở đến') || ' đã nhận hàng', 'Kiot (tự động)', 'kiot',
                least(coalesce((e ->> 'ngay_nhan')::timestamptz, now()), now()));
      end if;
    end if;
  end loop;
  if p_moc is not null then insert into vh_kiot_moc (k, luc) values ('chuyen', p_moc) on conflict (k) do update set luc = excluded.luc; end if;
  return n;
end $$;
create or replace function public.vh__kiot_moc_sv() returns timestamptz language sql stable security definer set search_path to 'public' as $$
  select luc from vh_kiot_moc where k = 'chuyen' $$;
revoke all on function vh__kiot_chuyen_ghi_sv(jsonb, timestamptz), vh__kiot_moc_sv() from public, anon, authenticated;
grant execute on function vh__kiot_chuyen_ghi_sv(jsonb, timestamptz), vh__kiot_moc_sv() to service_role;

-- Tìm phiếu chuyển hàng Kiot để đề xuất (gõ mã TRF / tên hàng; trống = 30 phiếu mới nhất chưa nhận). p_den: lọc cơ sở đến (đơn khách cần hàng về đâu).
create or replace function public.vh_tim_chuyen(p_ma text, p_q text default '', p_den text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_q text := nullif(replace(replace(trim(coalesce(p_q, '')), '%', ''), '_', '\_'), '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('vai', v, 'moc', vh__kiot_moc_sv(), 'ds', coalesce((select jsonb_agg(jsonb_build_object(
      'ma', k.ma, 'tu', k.tu, 'den', k.den, 'tt', k.tt, 'ngay_chuyen', k.ngay_chuyen, 'ngay_nhan', k.ngay_nhan, 'ghi_chu', k.ghi_chu,
      'so_mon', jsonb_array_length(k.hang), 'hang', (select string_agg((h ->> 'productName') || ' x' || (h ->> 'sendQuantity'), ' · ') from (select * from jsonb_array_elements(k.hang) limit 3) z(h)),
      'da_len', d.ma_dh is not null, 'cho_don', d.ct -> 'nb' ->> 'cho_don') order by k.id desc)
    from (select * from vh_kiot_chuyen k0
          where (coalesce(p_den, '') = '' or k0.den = p_den)
            and case when v_q is null then k0.tt in (1, 2)
                     else k0.ma ilike '%' || v_q || '%' or exists (select 1 from jsonb_array_elements(k0.hang) h where h ->> 'productName' ilike '%' || v_q || '%' or h ->> 'productCode' ilike '%' || v_q || '%') end
          order by k0.id desc limit 30) k
    left join vh_don d on d.ma_dh = k.ma), '[]'::jsonb));
end $$;

-- Đề xuất phiếu điều chuyển nội bộ từ phiếu chuyển hàng Kiot. p_cho_don: đơn khách đang chờ hàng này (có thể trống).
-- Phiếu đã đề xuất mà có p_cho_don → chỉ gắn thêm vào đơn khách.
create or replace function public.vh_len_nb(p_ma text, p_ten text, p_chuyen text, p_cho_don text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_ten text; k vh_kiot_chuyen; d vh_don; v_cho text := nullif(upper(trim(coalesce(p_cho_don, ''))), '');
        v_id text := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Mã XEM không đề xuất được'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into k from vh_kiot_chuyen where ma = upper(trim(coalesce(p_chuyen, '')));
  if k.id is null then return jsonb_build_object('loi', 'Không thấy phiếu chuyển hàng ' || coalesce(p_chuyen, '') || ' — bấm Tải lại từ Kiot'); end if;
  if k.tt = 4 then return jsonb_build_object('loi', 'Phiếu ' || k.ma || ' đã huỷ trên Kiot'); end if;
  if v_cho is not null and not exists (select 1 from vh_don where ma_dh = v_cho and loai = 'khach') then return jsonb_build_object('loi', 'Không thấy đơn ' || v_cho || ' trong app'); end if;
  select * into d from vh_don where ma_dh = k.ma for update;
  if d.ma_dh is not null then
    if v_cho is null or d.ct -> 'nb' ->> 'cho_don' = v_cho then return jsonb_build_object('da_co', true, 'ma', k.ma); end if;
    update vh_don set ct = jsonb_set(coalesce(ct, '{}'), '{nb,cho_don}', to_jsonb(v_cho)) where ma_dh = k.ma;
  else
    insert into vh_don (ma_dh, loai, buoc, cap_nhat_luc, cap_nhat_boi, len_luc, len_boi, ct)
    values (k.ma, 'nb', case when k.tt = 3 then 'khach_nhan' else 'cho_dong' end, now(), v_ten, now(), v_ten,
            jsonb_build_object('nb', jsonb_strip_nulls(jsonb_build_object('tu', k.tu, 'den', k.den, 'cho_don', v_cho))));
    insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
    values (k.ma, 'cho_dong', 'Đề xuất điều chuyển ' || coalesce(k.tu, '?') || ' → ' || coalesce(k.den, '?') || coalesce(' · cho đơn ' || v_cho, ''), v_ten, v_id);
  end if;
  if v_cho is not null then
    insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
    select v_cho, x.buoc, 'Gắn phiếu chuyển hàng ' || k.ma || ' (' || coalesce(k.tu, '?') || ' → ' || coalesce(k.den, '?') || ')', v_ten, v_id from vh_don x where x.ma_dh = v_cho;
  end if;
  return jsonb_build_object('ok', true, 'ma', k.ma);
end $$;
revoke all on function vh_tim_chuyen(text, text, text), vh_len_nb(text, text, text, text) from public;
grant execute on function vh_tim_chuyen(text, text, text), vh_len_nb(text, text, text, text) to anon, authenticated;

-- Lịch 15 phút: vh-api tự đọc phiếu chuyển hàng Kiot đổi gần đây (giờ VN: chạy suốt ngày, phút 3/18/33/48).
create or replace function public.vh__goi_kiot() returns bigint language plpgsql security definer set search_path to 'public', 'extensions', 'net' as $$
declare id bigint;
begin
  select net.http_post(url := 'https://bcrpxfvvjsjpvbksqzls.supabase.co/functions/v1/vh-api',
    headers := jsonb_build_object('Content-Type', 'application/json'),
    body := jsonb_build_object('viec', 'kiot_cron', 'khoa', vh__khoa_cron()), timeout_milliseconds := 120000) into id;
  return id;
end $$;
revoke all on function vh__goi_kiot() from public, anon, authenticated;
select cron.unschedule('vh-kiot-chuyen') where exists (select 1 from cron.job where jobname = 'vh-kiot-chuyen');
select cron.schedule('vh-kiot-chuyen', '3,18,33,48 * * * *', 'select public.vh__goi_kiot()');
