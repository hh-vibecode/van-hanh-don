-- 21/12/2026 anh: "gắn cái mẫu ấy lên đầu vĩnh viễn, miễn nhiễm mọi thứ luôn đi, để làm mẫu, bôi khung nó đỏ vào và gắn tag mẫu nữa".  Monsieur Claude
-- vh_don.mau = true (DH003212): luôn đứng đầu trang 1 danh sách đơn hàng, lọt qua mọi bộ lọc / tìm kiếm / ngày / cơ sở / giai đoạn;
-- KHÔNG tính vào số đếm, cơ sở, chuông cảnh báo, bảng kê; không sửa bước / thêm / gỡ ảnh được. Bỏ ghim: update vh_don set mau = false where ma_dh = 'DH003212';
alter table vh_don add column if not exists mau boolean not null default false;
update vh_don set mau = true where ma_dh = 'DH003212';

CREATE OR REPLACE FUNCTION public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean)
 RETURNS TABLE(ma_dh text, ngay timestamp with time zone, chi_nhanh text, sale text, khach text, tong numeric, kiot_tt text, dia_chi text, khu_vuc text, buoc text, hang_vc text, ma_van_don text, ghi_chu text, cap_nhat_luc timestamp with time zone, cap_nhat_boi text, so_anh integer, so_video integer, vc_tt_id integer, vc_tt text, vc_luc timestamp with time zone, vc_du_kien timestamp with time zone, so_kien integer, kien_gui bigint, ct jsonb, van_de jsonb, canh text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with q as (select nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '') q),
  z as (
    select d.ma_dh code, coalesce(o.purchase_date, d.len_luc, d.cap_nhat_luc) purchase_date, o.branch_name, o.sold_by_name, o.customer_name, o.total, o.status_value,
           o.giao_dia_chi, o.giao_khu_vuc,
           case when o.status = 4 then 'huy' else d.buoc end buoc,
           d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'anh')::int so_anh,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'video')::int so_video,
           d.vc_tt_id, d.vc_tt, d.vc_luc, d.vc_du_kien, d.so_kien,
           (select sum(v.so_kien) from vh_vd v where v.ma_dh = d.ma_dh) kien_gui,
           coalesce(d.ct, '{}') ct, d.van_de
    from vh_don d cross join q
    left join lateral (select * from kiot_orders k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    where d.mau or ((not p_chi_giao or coalesce(o.giao_dia_chi, '') <> '')
      and case when q.q is null then
             (coalesce(d.len_luc, o.purchase_date, d.cap_nhat_luc) at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den
           else
             d.ma_dh ilike '%' || q.q || '%' or d.ma_van_don ilike '%' || q.q || '%'
             or o.customer_name ilike '%' || q.q || '%' or o.sold_by_name ilike '%' || q.q || '%'
           end))
  select z.*, coalesce(vh__canh_them(z.buoc, z.ct, z.van_de), vh__canh_don(z.buoc, z.hang_vc, z.vc_tt_id, z.purchase_date, z.cap_nhat_luc, z.vc_luc, z.vc_du_kien, z.so_kien, z.kien_gui)) from z
$function$;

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
  with xa as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao)),
  xm as (select * from xa where xa.ma_dh in (select ma_dh from vh_don where mau)),
  x0 as (select * from xa where xa.ma_dh not in (select ma_dh from vh_don where mau)),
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
               case when v in ('kho', 'nv') then to_jsonb(p) - 'k'
                    else jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
                      'khach', vh__bo_so(p.khach), 'khu_vuc', split_part(coalesce(p.khu_vuc, ''), ' - ', 1),
                      'buoc', p.buoc, 'hang_vc', p.hang_vc, 'ma_van_don', p.ma_van_don, 'ghi_chu', p.ghi_chu,
                      'cap_nhat_luc', p.cap_nhat_luc, 'cap_nhat_boi', p.cap_nhat_boi, 'so_anh', p.so_anh, 'so_video', p.so_video,
                      'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien,
                      'so_kien', p.so_kien, 'kien_gui', p.kien_gui, 'canh', case when p.mau then null else p.canh end)
                      || case when v = 'kho' then jsonb_build_object('dia_chi', p.dia_chi, 'khu_vuc', p.khu_vuc) else '{}' end
               end || jsonb_build_object('mau', p.mau) order by p.k, p.ngay desc)
             from (select xm.*, true mau, 0 k from xm where greatest(p_bo, 0) = 0
                   union all (select y.*, false, 1 from y order by y.ngay desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200))) p), '[]'))
  into r;
  return r;
end $function$
;

CREATE OR REPLACE FUNCTION public.vh_chuong(p_ma text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('vai', v, 'dong', coalesce((
    select jsonb_agg(z order by z ->> 'luc' desc) from (
      select jsonb_build_object('loai', 'don', 'ma', x.ma_dh, 'ma_dh', x.ma_dh, 'canh', x.canh, 'buoc', x.buoc, 'chi_nhanh', x.chi_nhanh,
               'khach', case when v in ('kho', 'nv') then x.khach else vh__bo_so(x.khach) end,
               'chi', case when x.canh = 'van_de' then left(x.van_de ->> 'nd', 160) when x.canh in ('su_co', 'qua_hen', 'dung_im', 'chua_lay') then x.vc_tt end,
               'luc', case x.canh
                        when 'van_de' then coalesce((x.van_de ->> 'luc')::timestamptz, x.cap_nhat_luc)
                        when 'su_co' then x.vc_luc
                        when 'thieu_kien' then x.vc_luc
                        when 'qua_hen' then x.vc_du_kien
                        when 'chua_lay' then x.cap_nhat_luc + interval '4 hours'
                        when 'dung_im' then x.vc_luc + interval '24 hours'
                        when 'chua_gui' then x.ngay + interval '1 day'
                        else coalesce(x.cap_nhat_luc, x.ngay) end) z
      from vh__loc(current_date - 30, current_date, '', false) x
      where x.canh is not null and x.ma_dh not in (select ma_dh from vh_don where mau)
      union all
      select jsonb_build_object('loai', 'vd', 'ma', y.ma_van_don, 'ma_dh', null, 'canh', y.canh, 'chi', y.vc_tt, 'tinh', y.tinh_nhan,
               'luc', case y.canh when 'qua_hen' then y.vc_du_kien when 'chua_lay' then y.tao_luc + interval '4 hours'
                                  when 'dung_im' then y.vc_luc + interval '24 hours' else coalesce(y.vc_luc, y.tao_luc) end)
      from (select vd.*, vh__canh_vd(vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), vd.vc_tt_id, vd.tao_luc, vd.vc_luc, vd.vc_du_kien) canh
            from vh_vd vd where vd.ma_dh is null and vd.tao_luc > now() - interval '90 days') y
      where y.canh is not null
    ) t(z)), '[]'));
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
           (select sum(x.so_kien) from vh_vd x where x.ma_dh = b.ma_dh) kien_gui,
           case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end khach,
           coalesce((select x.tinh_nhan from vh_vd x where x.ma_van_don = d.ma_van_don), nullif(split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1), '')) den,
           case when v in ('kho', 'nv') then (select (x.nt ->> 'cod_amt')::numeric from vh_vd x where x.ma_van_don = d.ma_van_don and x.nt ->> 'cod_amt' ~ '^[0-9.]+$') end cod
    from vh_buoc b
    join vh_don d on d.ma_dh = b.ma_dh
    left join lateral (select * from kiot_orders k where k.code = b.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    where b.buoc = 'da_gui' and not d.mau and (b.luc at time zone 'Asia/Ho_Chi_Minh')::date = p_ngay
      and d.buoc not in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc')
      and (coalesce(p_hang, '') = '' or coalesce(b.hang_vc, d.hang_vc) = p_hang)
    order by b.ma_dh, b.luc desc) z), '[]'));
end $function$
;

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
    if v_ma = '' or not exists (select 1 from vh_don where ma_dh = v_ma) then   -- chỉ đơn đã lên app (21/12)
      khong := khong || v_ma; continue;
    end if;
    if exists (select 1 from vh_don where ma_dh = v_ma and mau) then raise exception 'Đơn % là ĐƠN MẪU — không sửa được', v_ma; end if;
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
  select sum(so_kien) into v_gui from vh_vd where ma_dh = v_ma;
  v_buoc := case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end;
  return jsonb_build_object(
    'vai', v, 'quan_tri', v_qt,
    'don', jsonb_build_object('ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name,
              'khach', case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
              'khu_vuc', case when v = 'xem' then split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1) else o.giao_khu_vuc end,
              'hang', o.items, 'kiot_tt', o.status_value,
              'buoc', v_buoc, 'chua_len', d.ma_dh is null, 'mau', coalesce(d.mau, false),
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

CREATE OR REPLACE FUNCTION public.vh__them_tep_sv(p_ma_dh text, p_giai_doan text, p_kieu text, p_duong_dan text, p_kich_thuoc bigint, p_nguoi text, p_nguoi_id text, p_vi_do double precision DEFAULT NULL::double precision, p_kinh_do double precision DEFAULT NULL::double precision)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ma text := upper(trim(coalesce(p_ma_dh, ''))); v_id bigint;
begin
  if not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then raise exception 'Không thấy đơn %', v_ma; end if;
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
end $function$
;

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
  if not (p_quan_tri or t.luc > now() - interval '30 minutes') then
    raise exception 'Chỉ gỡ được trong 30 phút sau khi tải — quá hạn thì nhờ quản trị';
  end if;
  delete from vh_tep where id = p_id;
  -- buoc = 'tep': dòng nhật ký về ảnh / video (không phải bước giao hàng)
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
  values (t.ma_dh, 'tep', 'Gỡ ' || case when t.kieu = 'video' then 'video ' else 'ảnh ' end || t.duong_dan, p_nguoi, p_nguoi_id);
  return t.duong_dan;
end $function$
;
