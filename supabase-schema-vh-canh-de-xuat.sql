-- App Vận hành đơn — cảnh báo "quá N ngày chưa gửi" tính từ lúc ĐỀ XUẤT phiếu vào app (vh_don.len_luc), không tính từ ngày đơn Kiot.
-- Lý do (21/12/2026): đơn Kiot không tự vào app nữa (anh 21/12) — DH002916 (đơn Kiot 17/10) vừa đề xuất 21/12 đã báo "quá 65 ngày chưa gửi". Monsieur Claude.
-- Chỉ đổi 1 tham số ngày truyền vào vh__canh_don trong 2 hàm dưới (lấy nguyên bản đang chạy rồi thay).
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
         coalesce(vh__canh_them(z.buoc, z.ct, z.van_de), vh__canh_don(z.buoc, z.hang_vc, z.vc_tt_id, coalesce(z.len_luc, z.purchase_date), z.cap_nhat_luc, z.vc_luc, z.vc_du_kien, z.so_kien, z.kien_gui)),
         z.len_luc, z.loai from z
$function$
;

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
              'canh', coalesce(vh__canh_them(v_buoc, coalesce(d.ct, '{}'), d.van_de), vh__canh_don(v_buoc, d.hang_vc, d.vc_tt_id, coalesce(d.len_luc, o.purchase_date), d.cap_nhat_luc, d.vc_luc, d.vc_du_kien, d.so_kien, v_gui)))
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
end $function$
;
