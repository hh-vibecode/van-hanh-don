-- Vá phân quyền bước 03–04 (23/12/2026), chạy SAU supabase-schema-vh-12cot.sql, chạy lại được. Chỉ sửa hàm vh_*, giữ nguyên quyền gọi.
-- 1) Vai khác không nhảy cóc 05+ / kéo về 01 khi đơn chờ điều chuyển. 2) Không gỡ được ảnh 03–04. 3) Phiếu TRF không lộ "cho đơn DH…", số ảnh không đếm ảnh 03–04.

CREATE OR REPLACE FUNCTION public.vh__che_ct(c jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select case when vh__xem_dc() or jsonb_typeof(c) is distinct from 'object' then c else (c - 'dc' - 'dc_xong') #- '{nhan,tu_cs}' #- '{nb,cho_don}' end $function$;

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
           case when o.status = 4 or kc.tt = 4 then 'huy' else vh__che_buoc(d.buoc) end buoc,
           d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'anh' and (vh__xem_dc() or f.giai_doan not in ('dieu_chuyen', 'dc_xong')))::int so_anh,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'video' and (vh__xem_dc() or f.giai_doan not in ('dieu_chuyen', 'dc_xong')))::int so_video,
           d.vc_tt_id, d.vc_tt, d.vc_luc, d.vc_du_kien, d.so_kien,
           (select sum(v.so_kien) from vh_vd v where v.ma_dh = d.ma_dh) kien_gui,
           vh__che_ct(coalesce(d.ct, '{}')) ct, d.van_de, d.len_luc, d.loai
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
$function$;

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
    if not vh__xem_dc() and (v_buoc in ('dieu_chuyen', 'da_dieu_chuyen') or coalesce(e -> 'ct' ?| array['dc', 'dc_xong'], false)) then
      raise exception 'Bước 03, 04 (điều chuyển) chỉ tài khoản Quản lý làm được';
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
    if v_ma = '' or not exists (select 1 from vh_don where ma_dh = v_ma) then   -- chỉ đơn đã lên app (21/12)
      khong := khong || v_ma; continue;
    end if;
    if exists (select 1 from vh_don where ma_dh = v_ma and mau) then raise exception 'Đơn % là ĐƠN MẪU — không sửa được', v_ma; end if;
    d := null; o := null;
    select * into o from vh_don where ma_dh = v_ma for update;
    -- vai không thấy 03–04 nhìn đơn như đang ở 02 → lưu / báo vấn đề không được kéo đơn từ 03–04 về 02
    if not vh__xem_dc() then
      -- đang chờ Quản lý chuyển hàng: không nhảy cóc sang 05+, không kéo về 01
      if o.loai = 'khach' and ((o.buoc = 'dieu_chuyen' and v_buoc <> 'da_nhan') or (o.buoc = 'da_dieu_chuyen' and v_buoc = 'cho_dong')
         or (o.buoc = 'da_nhan' and coalesce(o.ct #>> '{nhan,dieu_chuyen}', '') = 'true' and v_buoc not in ('cho_dong', 'da_nhan'))) then
        raise exception 'Đơn % đang chờ Quản lý chuyển hàng về — chưa làm bước này được', v_ma;
      end if;
      if v_buoc = 'da_nhan' and o.buoc in ('dieu_chuyen', 'da_dieu_chuyen') then v_buoc := o.buoc; end if;
      if v_ct ? 'nhan' and o.ct #> '{nhan,tu_cs}' is not null then v_ct := jsonb_set(v_ct, '{nhan,tu_cs}', o.ct #> '{nhan,tu_cs}'); end if;
    end if;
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
end $function$;

CREATE OR REPLACE FUNCTION public.vh_don_ct(p_ma text, p_ma_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; d vh_don; kc vh_kiot_chuyen;
        v_qt boolean := vh__qt(); v_gui bigint; v_buoc text; v_cho_ql boolean;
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
  -- 03–04 chỉ Quản lý / Quản trị thấy: vai khác thấy đơn ở 02; cho_ql = còn chờ Quản lý, chưa đóng hàng được
  v_cho_ql := not vh__xem_dc() and d.loai = 'khach' and (v_buoc = 'dieu_chuyen' or (v_buoc = 'da_nhan' and coalesce(d.ct #>> '{nhan,dieu_chuyen}', '') = 'true'));
  v_buoc := vh__che_buoc(v_buoc); d.ct := vh__che_ct(d.ct);
  return jsonb_build_object(
    'vai', v, 'quan_tri', v_qt, 'xem_dc', vh__xem_dc(), 'cho_ql', coalesce(v_cho_ql, false),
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
              from vh_don n left join vh_kiot_chuyen k2 on k2.ma = n.ma_dh where n.loai = 'nb' and n.ct -> 'nb' ->> 'cho_don' = v_ma and vh__xem_dc()), '[]'),
    'vd', coalesce((select jsonb_agg(jsonb_build_object('ma_van_don', x.ma_van_don, 'so_kien', x.so_kien, 'nhom', vh__vd_nhom(x.vc_tt_id, x.vc_loi),
              'vc_tt', x.vc_tt, 'vc_luc', x.vc_luc, 'ngay_lay', x.ngay_lay, 'nt', vh__nt_xem(x.nt, v)) order by x.tao_luc)
              from vh_vd x where x.ma_dh = v_ma), '[]'),
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', vh__che_buoc(b.buoc), 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', case when vh__xem_dc() then b.ghi_chu else regexp_replace(b.ghi_chu, ' · cho đơn \S+$', '') end, 'ct', vh__che_ct(b.ct)) order by b.luc) from vh_buoc b where b.ma_dh = v_ma
              and (vh__xem_dc() or not (coalesce(b.ct ?| array['dc', 'dc_xong'], false) or coalesce(b.ghi_chu, '') like 'Gắn phiếu chuyển hàng%'
                   or (b.buoc = 'tep' and coalesce(b.ghi_chu, '') ~ '/(dieu_chuyen|dc_xong)-')
                   or (b.buoc in ('dieu_chuyen', 'da_dieu_chuyen') and not coalesce(b.ct ?| array['yc', 'nhan', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang'], false))))), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc, 'vi_do', t.vi_do, 'kinh_do', t.kinh_do,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma and (vh__xem_dc() or t.giai_doan not in ('dieu_chuyen', 'dc_xong'))), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_tim_chuyen(p_ma text, p_q text DEFAULT ''::text, p_den text DEFAULT ''::text, p_tu text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_q text := nullif(replace(replace(trim(coalesce(p_q, '')), '%', ''), '_', '\_'), '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('vai', v, 'moc', vh__kiot_moc_sv(), 'ds', coalesce((select jsonb_agg(jsonb_build_object(
      'ma', k.ma, 'tu', k.tu, 'den', k.den, 'tt', k.tt, 'ngay_chuyen', k.ngay_chuyen, 'ngay_nhan', k.ngay_nhan, 'ghi_chu', k.ghi_chu,
      'so_mon', jsonb_array_length(k.hang), 'hang', (select string_agg((h ->> 'productName') || ' x' || (h ->> 'sendQuantity'), ' · ') from (select * from jsonb_array_elements(k.hang) limit 3) z(h)),
      'da_len', d.ma_dh is not null, 'cho_don', case when vh__xem_dc() then d.ct -> 'nb' ->> 'cho_don' end) order by k.id desc)
    from (select * from vh_kiot_chuyen k0
          where (coalesce(p_den, '') = '' or k0.den = p_den)
            and (coalesce(p_tu, '') = '' or k0.tu = p_tu)
            and case when v_q is null then k0.tt in (1, 2)
                     else k0.ma ilike '%' || v_q || '%' or exists (select 1 from jsonb_array_elements(k0.hang) h where h ->> 'productName' ilike '%' || v_q || '%' or h ->> 'productCode' ilike '%' || v_q || '%') end
          order by k0.id desc limit 30) k
    left join vh_don d on d.ma_dh = k.ma), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.vh__xoa_tep_sv(p_id bigint, p_quan_tri boolean, p_nguoi text, p_nguoi_id text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t vh_tep;
begin
  select * into t from vh_tep where id = p_id;
  if t.id is null then raise exception 'Không thấy tệp'; end if;
  if exists (select 1 from vh_don where ma_dh = t.ma_dh and mau) then raise exception 'ĐƠN MẪU — không gỡ ảnh / video'; end if;
  if t.giai_doan in ('dieu_chuyen', 'dc_xong') and not exists (select 1 from vh_tk where 'tk:' || nick = p_nguoi_id and vai in ('qt', 'nv')) then
    raise exception 'Bước 03, 04 (điều chuyển) chỉ tài khoản Quản lý làm được';
  end if;
  if not (p_quan_tri or t.luc > now() - interval '30 minutes') then
    raise exception 'Chỉ gỡ được trong 30 phút sau khi tải — quá hạn thì nhờ quản trị';
  end if;
  delete from vh_tep where id = p_id;
  -- buoc = 'tep': dòng nhật ký về ảnh / video (không phải bước giao hàng)
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
  values (t.ma_dh, 'tep', 'Gỡ ' || case when t.kieu = 'video' then 'video ' else 'ảnh ' end || t.duong_dan, p_nguoi, p_nguoi_id);
  return t.duong_dan;
end $function$;
