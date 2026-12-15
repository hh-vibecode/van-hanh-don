-- 15/12/2026 anh: "xem được hết nhé, cứ mở hết ra t xử lý sau" → Thủ kho / mã chung xem như Quản lý:
-- tên khách đầy đủ, mã KH, tiền đơn, tên + địa chỉ người nhận, COD, phí, tổng cước. SĐT vẫn không lưu / không trả.
-- Quyền GHI không đổi. Muốn khoá lại: đổi "v in ('kho', 'nv')" về "v = 'nv'" (và p_vai trong vh__nt_xem). Monsieur Claude

CREATE OR REPLACE FUNCTION public.vh__nt_xem(p_nt jsonb, p_vai text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case when p_nt is null then null when p_vai in ('kho', 'nv') then p_nt
    else p_nt - array['receiver_name','receiver_address','receiver_ward','receiver_signature','cod_amt','cod_fee','main_fee','total_fee',
                      'remote_fee','insurance_fee','counting_fee','lifting_fee','packing_fee','delivery_fee','other_fee',
                      'payment_status','payment_at'] end
$function$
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
      and d.buoc not in ('cho_dong', 'da_nhan', 'da_dong')
      and (coalesce(p_hang, '') = '' or coalesce(b.hang_vc, d.hang_vc) = p_hang)
    order by b.ma_dh, b.luc desc) z), '[]'));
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
              'canh', vh__canh_don(v_buoc, d.hang_vc, d.vc_tt_id, o.purchase_date, d.cap_nhat_luc, d.vc_luc, d.vc_du_kien, d.so_kien, v_gui))
          || case when v in ('kho', 'nv') then jsonb_build_object('dia_chi', o.giao_dia_chi) else '{}' end
          || case when v in ('kho', 'nv') then jsonb_build_object('ma_kh', o.customer_code, 'tong', o.total) else '{}' end,
    'vd', coalesce((select jsonb_agg(jsonb_build_object('ma_van_don', x.ma_van_don, 'so_kien', x.so_kien, 'nhom', vh__vd_nhom(x.vc_tt_id, x.vc_loi),
              'vc_tt', x.vc_tt, 'vc_luc', x.vc_luc, 'ngay_lay', x.ngay_lay, 'nt', vh__nt_xem(x.nt, v)) order by x.tao_luc)
              from vh_vd x where x.ma_dh = v_ma), '[]'),
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', b.buoc, 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', b.ghi_chu) order by b.luc) from vh_buoc b where b.ma_dh = v_ma), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc,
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

CREATE OR REPLACE FUNCTION public.vh_vd_ct(p_ma text, p_ma_van_don text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
      'khach', case when o.id is null then null when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
      'sale', o.sold_by_name, 'buoc_don', case when o.id is null then null when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
      'so_kien_don', d.so_kien,
      'goi_y', case when vd.ma_dh is null then (select coalesce(jsonb_agg(g || jsonb_build_object(
          'khach', case when v in ('kho', 'nv') then k.customer_name else vh__bo_so(k.customer_name) end, 'tong', case when v in ('kho', 'nv') then round(k.total) end, 'sale', k.sold_by_name,
          'kv', k.giao_khu_vuc, 'buoc', case when k.status = 4 then 'huy' else coalesce(dd.buoc, 'cho_dong') end, 'mvd_cu', dd.ma_van_don) order by n), '[]')
        from jsonb_array_elements(coalesce(vd.goi_y, '[]')) with ordinality t(g, n)
        left join lateral (select * from kiot_orders where code = g ->> 'dh' and kiot_da_xoa is null order by modified_date desc nulls last limit 1) k on true
        left join vh_don dd on dd.ma_dh = g ->> 'dh') end));
end $function$
;

CREATE OR REPLACE FUNCTION public.vh_vd_ds(p_ma text, p_nhom text DEFAULT 'dang_xl'::text, p_tim text DEFAULT ''::text, p_bo integer DEFAULT 0, p_lay integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
                    or (v in ('kho', 'nv') and vd.nt ->> 'receiver_name' ilike '%' || q || '%') end),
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
        'khach', case when v in ('kho', 'nv') then p.customer_name else vh__bo_so(p.customer_name) end,
        'tinh_nhan', coalesce(p.tinh_nhan, nullif(split_part(coalesce(p.giao_khu_vuc, ''), ' - ', 1), '')),
        'nhom', p.nhom, 'canh', p.canh, 'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien, 'ngay_lay', p.ngay_lay,
        'vc_kiem', p.vc_kiem, 'vc_loi', p.vc_loi, 'moi', p.vc_ls -> -1, 'so_kien', p.so_kien,
        -- trường cho bảng (như trang Nhất Tín): người gửi, người nhận, địa chỉ, dịch vụ, hàng, cân, HTTT, tiền (15/12: mọi vai xem)
        'nt', case when p.nt is null then null else jsonb_strip_nulls(jsonb_build_object(
                'service', p.nt ->> 'service', 'weight', p.nt ->> 'weight', 'pay_method', p.nt ->> 'pay_method',
                'receiver_district', p.nt ->> 'receiver_district', 'receiver_province', p.nt ->> 'receiver_province', 'date_delivery', p.nt ->> 'date_delivery',
                'cargo_content', p.nt ->> 'cargo_content', 'sender_name', p.nt ->> 'sender_name', 'sender_address', p.nt ->> 'sender_address',
                'sender_district', p.nt ->> 'sender_district', 'sender_province', p.nt ->> 'sender_province')
              || case when v in ('kho', 'nv') then jsonb_strip_nulls(jsonb_build_object('receiver_name', p.nt ->> 'receiver_name',
                   'receiver_address', p.nt ->> 'receiver_address', 'cod_amt', p.nt ->> 'cod_amt', 'total_fee', p.nt ->> 'total_fee',
                   'cod_fee', p.nt ->> 'cod_fee')) else '{}' end) end,
        'goi_y', case when p.ma_dh is null then p.goi_y -> 0 end, 'goi_y_luc', p.goi_y_luc) order by coalesce(p.vc_luc, p.tao_luc) desc)
      from (select * from y order by coalesce(y.vc_luc, y.tao_luc) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $function$
;

CREATE OR REPLACE FUNCTION public.vh_vd_gan(p_ma text, p_ten text, p_mvd text, p_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Không có quyền'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  return jsonb_build_object('kq', vh__vd_gan(p_mvd, p_dh, v_ten, 'Gắn vận đơn ' || upper(trim(p_mvd)) || ' (chọn từ gợi ý ghép)'));
end $function$
;
