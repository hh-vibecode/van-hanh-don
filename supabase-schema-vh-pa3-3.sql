-- PHƯƠNG ÁN 3 — phần 3/3: hãng tự cập nhật theo từng vận đơn, chuông, báo cáo, quyền tệp, tài khoản, xoá phiếu. Chạy SAU pa3-2. Monsieur Claude 23/12/2026.

-- Hãng báo trạng thái (mục VIII): vận đơn giao thành công chỉ tính kiện của vận đơn đó. Đơn sang "Hãng đã giao" khi MỌI vận đơn hiệu lực đã giao và kho giao đủ kiện.
CREATE OR REPLACE FUNCTION public.vh__vc_ghi_sv(p_ma_van_don text, p_tt_id integer, p_tt text, p_du_kien timestamp with time zone, p_ls jsonb, p_loi text, p_tinh_nhan text DEFAULT NULL::text, p_ngay_lay timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ref text DEFAULT NULL::text, p_luc timestamp with time zone DEFAULT NULL::timestamp with time zone, p_nt jsonb DEFAULT NULL::jsonb, p_ls_them jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
declare v vh_vd; d vh_don; moi text; v_luc timestamptz; v_ten text; kq text; v_moi_hon boolean := true; v_ls jsonb; x record; v_ds int[];
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_ma_van_don)) for update;
  if v.ma_van_don is null then return jsonb_build_object('khong_thay', true); end if;
  v_ten := case v.hang_vc when 'ghn' then 'GHN (tự động)' when 'viettelpost' then 'Viettel Post (tự động)' else 'Nhất Tín (tự động)' end;
  if p_loi is not null then
    update vh_vd set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don;
    update vh_don set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don and hang_vc = v.hang_vc;
    return jsonb_build_object('loi', p_loi);
  end if;
  v_ls := p_ls;
  if p_ls_them is not null and p_ls_them ->> 'luc' is not null then
    v_moi_hon := v.vc_luc is null or (p_ls_them ->> 'luc')::timestamptz >= v.vc_luc;   -- webhook có thể về lệch thứ tự
    select coalesce(jsonb_agg(e order by (e ->> 'luc')::timestamptz), '[]') into v_ls from (
      select distinct on (e ->> 'luc', e ->> 'ma') e from jsonb_array_elements(coalesce(v.vc_ls, '[]') || jsonb_build_array(p_ls_them)) e) z;
  end if;
  if v_ls is not null then select max((e ->> 'luc')::timestamptz) into v_luc from jsonb_array_elements(v_ls) e; end if;
  v_luc := coalesce(v_luc, p_luc, v.vc_luc);
  update vh_vd set vc_kiem = now(), vc_loi = null,
                   vc_tt_id = case when v_moi_hon then coalesce(p_tt_id, vc_tt_id) else vc_tt_id end,
                   vc_tt = case when v_moi_hon then coalesce(left(p_tt, 120), vc_tt) else vc_tt end,
                   vc_du_kien = coalesce(p_du_kien, vc_du_kien), vc_ls = coalesce(v_ls, vc_ls), vc_luc = v_luc,
                   tinh_nhan = coalesce(nullif(left(p_tinh_nhan, 60), ''), tinh_nhan),
                   ngay_lay = case when p_ls_them is not null then least(ngay_lay, p_ngay_lay) else coalesce(p_ngay_lay, ngay_lay) end,
                   ref_code = coalesce(nullif(left(p_ref, 60), ''), ref_code),
                   nt = case when p_nt is null then nt when v_moi_hon or nt is null then p_nt else nt end,
                   so_kien = coalesce(case when p_nt ->> 'package_no' ~ '^\d{1,4}$' then (p_nt ->> 'package_no')::int end, so_kien)
  where ma_van_don = v.ma_van_don returning * into v;
  if v.ma_dh is null and v.ref_code is not null and exists (select 1 from kiot_orders where code = upper(v.ref_code) and kiot_da_xoa is null) then
    update vh_vd set ma_dh = upper(v.ref_code) where ma_van_don = v.ma_van_don;
  end if;
  for d in select * from vh_don where ma_dh = (select w.ma_dh from vh_van_don w where w.ma_van_don = v.ma_van_don and w.hieu_luc) and not mau for update loop
    if d.ma_van_don = v.ma_van_don then
      update vh_don set vc_kiem = now(), vc_loi = null, vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_du_kien = v.vc_du_kien, vc_ls = v.vc_ls, vc_luc = v.vc_luc where ma_dh = d.ma_dh;
    end if;
    kq := d.buoc;
    if d.buoc in ('da_dat_vc', 'da_gui', 'dang_giao') or (d.buoc in ('hoan', 'da_giao') and d.cap_nhat_boi like '%(tự động)') then
      -- hãng đã lấy hàng: kiện của vận đơn này coi như đã bàn giao lúc hãng lấy
      if v.vc_tt_id in (3, 4, 7, 9, 10, 11, 13, 15, 16) then
        select array_agg(k.so) into v_ds from vh_kien_vd q join vh_kien k using (ma_kien) where q.ma_van_don = v.ma_van_don and q.den_luc is null and k.giao_luc is null;
        if v_ds is not null then perform vh__giao(d.ma_dh, v_ds, v_ten, null, v_ten, 'tu_dong', coalesce(v.ngay_lay, v.vc_luc, now())); end if;
      end if;
      select bool_and(coalesce(y.vc_tt_id, 0) = 4) giao, bool_and(coalesce(y.vc_tt_id, 0) in (9, 10, 16)) hoan, bool_or(y.vc_tt_id in (3, 4, 7, 9, 10, 11, 13, 15, 16)) di,
             exists (select 1 from vh_kien k where k.ma_dh = d.ma_dh and k.giao_luc is null) thieu
        into x from vh_van_don w left join vh_vd y using (ma_van_don) where w.ma_dh = d.ma_dh and w.hieu_luc;
      moi := case when x.giao and not x.thieu then 'da_giao' when x.hoan and not x.thieu then 'hoan' when x.di then 'dang_giao' end;
      if moi is not null and moi <> d.buoc then
        perform set_config('vh.tay', case when exists (select 1 from vh_kien where ma_dh = d.ma_dh) then '1' else '' end, true);   -- có mã kiện: chỉ tính kiện của vận đơn này
        update vh_don set buoc = moi, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = d.ma_dh;
        perform set_config('vh.tay', '', true);
        insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
        values (d.ma_dh, moi, v.hang_vc, v.ma_van_don, v.vc_tt, v_ten, v.hang_vc, least(coalesce(v.vc_luc, now()), now()));
        kq := moi;
      end if;
    end if;
    perform vh__canh_ghi(d.ma_dh);
  end loop;
  return jsonb_build_object('buoc', kq, 'tt', v.vc_tt, 'hang', v.hang_vc, 'can_ghep', (select ma_dh is null and goi_y_luc is null from vh_vd where ma_van_don = v.ma_van_don));
end $function$;

-- Kéo trạng thái theo mã đơn: hỏi mọi vận đơn hiệu lực của đơn (trước chỉ hỏi mã chính).
CREATE OR REPLACE FUNCTION public.vh__vc_can_keo_sv(p_ma_dh text DEFAULT NULL::text, p_ma_van_don text DEFAULT NULL::text, p_lay integer DEFAULT 300) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('ma_van_don', ma_van_don, 'hang_vc', hang_vc)), '[]')
  from (select v.ma_van_don, v.hang_vc from vh_vd v
        where v.hang_vc in ('nhattin', 'ghn')
          and case when p_ma_dh is not null then v.ma_van_don in (select w.ma_van_don from vh_van_don w where w.ma_dh = upper(trim(p_ma_dh)) and w.hieu_luc) and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   when p_ma_van_don is not null then v.ma_van_don = upper(trim(p_ma_van_don)) and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   else (v.hang_vc = 'nhattin' and v.vc_tt_id = 4 and vh__so(v.nt ->> 'cod_amt') > 0 and coalesce(v.nt ->> 'payment_status', '') = ''
                         and v.vc_luc > now() - interval '45 days' and v.vc_kiem < now() - interval '20 hours')
                     or coalesce(v.vc_tt_id, 0) not in (4, 6, 10) and v.tao_luc > now() - interval '45 days'
                        and (v.vc_luc is null or v.vc_luc > now() - interval '30 days') and (v.vc_kiem is null or v.vc_kiem < now() - interval '50 minutes') end
        order by v.vc_kiem nulls first limit least(greatest(p_lay, 1), 500)) x
$function$;

-- Chuông: đủ cảnh báo đang mở của mọi đơn (không giới hạn ngày) + vận đơn chưa gắn đơn.
CREATE OR REPLACE FUNCTION public.vh_chuong(p_ma text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('vai', v, 'dong', coalesce((
    select jsonb_agg(z order by z ->> 'luc' desc) from (
      select jsonb_build_object('loai', 'don', 'ma', d.ma_dh, 'ma_dh', d.ma_dh, 'canh', s.canh, 'muc', s.muc, 'buoc', vh__che_buoc(d.buoc), 'chi_nhanh', coalesce(o.branch_name, d.ct #>> '{nb,tu}'),
               'khach', case when d.loai = 'nb' then 'Điều chuyển' when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
               'chi', case when v in ('kho', 'nv') then left(s.nguyen_nhan, 160) end, 'luc', least(coalesce(s.han, s.mo_luc), now()))
      from vh_canh_so s join vh_don d using (ma_dh)
      left join lateral (select * from kiot_orders k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
      where s.dong_luc is null
      union all
      select jsonb_build_object('loai', 'vd', 'ma', y.ma_van_don, 'ma_dh', null, 'canh', y.canh, 'chi', y.vc_tt, 'tinh', y.tinh_nhan,
               'luc', case y.canh when 'qua_hen' then y.vc_du_kien when 'chua_lay' then y.tao_luc + interval '4 hours' when 'dung_im' then y.vc_luc + interval '24 hours' else coalesce(y.vc_luc, y.tao_luc) end)
      from (select vd.*, vh__canh_vd(vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), vd.vc_tt_id, vd.tao_luc, vd.vc_luc, vd.vc_du_kien) canh from vh_vd vd where vd.ma_dh is null and vd.tao_luc > now() - interval '90 days') y
      where y.canh is not null) t(z)), '[]'));
end $function$;

-- ── Báo cáo (mục VII, X). p_loc {tu, den, cs, nguoi, viec: ql|dong|kiem|ban_giao|dieu_chuyen}. Sản lượng tính theo NGÀY THỰC HIỆN. Chỉ Quản lý / Quản trị (giữ như cũ).
create or replace function vh_bc(p_ma text, p_loc jsonb) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); r jsonb; l_tu date := vh__ngay(p_loc ->> 'tu'); l_den date := vh__ngay(p_loc ->> 'den'); l_cs text := coalesce(p_loc ->> 'cs', ''); l_ng text := coalesce(p_loc ->> 'nguoi', ''); l_v text := coalesce(p_loc ->> 'viec', '');
  t1 timestamptz; t2 timestamptz; c jsonb := vh__ch(); hien_tai boolean;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if not vh__co_bp('ql') then return jsonb_build_object('vai', v, 'loi', 'Báo cáo cuối ngày chỉ tài khoản Quản lý / Quản trị xem được'); end if;
  if l_tu is null or l_den is null or l_den < l_tu or l_den - l_tu > 370 then raise exception 'Khoảng ngày không hợp lệ (tối đa 1 năm)'; end if;
  t1 := l_tu::timestamp at time zone 'Asia/Ho_Chi_Minh'; t2 := (l_den + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh'; hien_tai := t2 > now();
  with ko as materialized (select distinct on (code) code, status, branch_name, sold_by_name, customer_name, customer_code, giao_khu_vuc, giao_dia_chi, modified_date from kiot_orders where kiot_da_xoa is null order by code, modified_date desc nulls last),
  dn as materialized (
    select d.*, coalesce(o.branch_name, d.ct #>> '{nb,tu}', 'Chưa rõ cơ sở') cs, coalesce(o.sold_by_name, d.len_boi) sale, case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct #>> '{nb,den}', '?') else o.customer_name end khach,
           (o.status = 4 or kc.tt = 4) is true da_huy, case when d.giao_du_luc is not null then greatest(d.giao_du_luc, d.len_luc) end du_luc,
           case when (o.status = 4 or kc.tt = 4) and d.giao_du_luc is null then greatest(coalesce(d.huy_luc, o.modified_date, now()), d.len_luc) end h_luc
    from vh_don d left join ko o on o.code = d.ma_dh
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh where not d.mau and d.len_luc < t2),
  dc as (select * from dn where l_cs = '' or cs = l_cs),
  k as (select * from dc where loai <> 'nb'),
  -- người tham gia từng việc, theo ngày thực hiện
  tg as materialized (
    select z.ma_dh, z.cs, z.loai, z.viec, trim(p) nguoi, z.luc, z.kien, z.giao_id from (
      select ma_dh, cs, loai, 'ql' viec, ct #>> '{nhan,ql}' ng, vh__gio(buoc_luc ->> 'da_nhan') luc, 0 kien, null::bigint giao_id from dc where buoc_luc ? 'da_nhan'
      union all select ma_dh, cs, loai, 'dong', ct #>> '{dong,nguoi_dong}', vh__gio(buoc_luc ->> 'da_dong'), coalesce(so_kien, 0), null from dc where buoc_luc ? 'da_dong'
      union all select ma_dh, cs, loai, 'kiem', nguoi_kiem, vh__gio(buoc_luc ->> 'da_dong'), coalesce(so_kien, 0), null from dc where buoc_luc ? 'da_dong'
      union all select g.ma_dh, dc.cs, dc.loai, 'ban_giao', coalesce(g.nguoi, g.ghi_boi), g.luc, g.so, g.id from vh_giao g join dc using (ma_dh) where not g.huy
      union all select b.ma_dh, dc.cs, dc.loai, 'dieu_chuyen', b.nguoi, b.luc, 0, null from vh_buoc b join dc using (ma_dh) where b.buoc in ('dieu_chuyen', 'da_dieu_chuyen') or (dc.loai = 'nb' and b.buoc in ('da_nhan', 'da_dong', 'da_gui') )) z
      cross join lateral unnest(string_to_array(coalesce(nullif(z.ng, ''), '(chưa ghi tên)'), ',')) p where z.luc >= t1 and z.luc < t2),
  hop as (select distinct ma_dh, giao_id, viec from tg where l_ng = '' or (nguoi = l_ng and (l_v = '' or viec = l_v))),
  loc_ma as (select distinct ma_dh from hop),   -- lọc người: chỉ đơn người đó tham gia; mỗi mã đếm 1 lần
  sl as (
    select (vh__gio(buoc_luc ->> 'da_dong') at time zone 'Asia/Ho_Chi_Minh')::date ngay, 1 dong, coalesce(so_kien, 0) kien_dong, 0 du, 0 kien_giao, 0 chuyen from k
      where vh__gio(buoc_luc ->> 'da_dong') >= t1 and vh__gio(buoc_luc ->> 'da_dong') < t2 and (l_ng = '' or exists (select 1 from hop h where h.ma_dh = k.ma_dh and h.viec in ('ql', 'dong', 'kiem')))
    union all select (giao_du_luc at time zone 'Asia/Ho_Chi_Minh')::date, 0, 0, 1, 0, 0 from k where giao_du_luc >= t1 and giao_du_luc < t2 and (l_ng = '' or exists (select 1 from hop h where h.ma_dh = k.ma_dh and h.viec in ('ql', 'ban_giao')))
    union all select (g.luc at time zone 'Asia/Ho_Chi_Minh')::date, 0, 0, 0, g.so, 0 from vh_giao g join k using (ma_dh) where not g.huy and g.luc >= t1 and g.luc < t2 and (l_ng = '' or exists (select 1 from hop h where h.giao_id = g.id or (h.ma_dh = g.ma_dh and h.viec = 'ql')))
    union all select (vh__gio(buoc_luc ->> 'khach_nhan') at time zone 'Asia/Ho_Chi_Minh')::date, 0, 0, 0, 0, 1 from dc where loai = 'nb' and vh__gio(buoc_luc ->> 'khach_nhan') >= t1 and vh__gio(buoc_luc ->> 'khach_nhan') < t2 and (l_ng = '' or exists (select 1 from loc_ma h where h.ma_dh = dc.ma_dh))),
  ton as materialized (select k.*, (select count(*) from vh_kien q where q.ma_dh = k.ma_dh and q.giao_luc < t2)::int kg_luc,
        (select b.buoc from vh_buoc b where b.ma_dh = k.ma_dh and b.luc < t2 and b.buoc in ('cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao') order by b.luc desc, b.id desc limit 1) b2,
        (select b.buoc = 'van_de' from vh_buoc b where b.ma_dh = k.ma_dh and b.luc < t2 and b.buoc in ('van_de', 'xong_van_de') order by b.luc desc, b.id desc limit 1) dung
      from k where not (du_luc is not null and du_luc < t2) and not (h_luc is not null and h_luc < t2)),
  ton2 as (select ton.*, vh__tinh_cu(ton.ma_dh, ton.sale, c) t, case when kg_luc > 0 then 'mot_phan' when dung then 'tam_dung' when b2 = 'dieu_chuyen' then 'cho_dc' when b2 in ('da_dong', 'da_dat_vc') then 'cho_xe' else 'dang_xl' end nhom from ton),
  vd as (select w.*, dc.cs from dc cross join lateral vh__vdon(dc.ma_dh) w),
  cs_ds as (select distinct cs from dc),
  th as (select k.cs, count(*) filter (where len_luc < t1 and not (du_luc is not null and du_luc < t1) and not (h_luc is not null and h_luc < t1)) dau, count(*) filter (where len_luc >= t1) moi,
        count(*) filter (where h_luc >= t1 and h_luc < t2) huy, count(*) filter (where du_luc >= t1 and du_luc < t2) du,
        count(*) filter (where not (du_luc is not null and du_luc < t2) and not (h_luc is not null and h_luc < t2)) cuoi from k group by k.cs),
  kg as (select k.cs, sum(g.so) so from vh_giao g join k using (ma_dh) where not g.huy and g.luc >= t1 and g.luc < t2 group by k.cs),
  cb as (select s.*, dc.cs from vh_canh_so s join dc using (ma_dh) where s.mo_luc < t2 and (s.dong_luc is null or s.dong_luc >= t1))
  select jsonb_build_object('vai', v, 'luc', now(), 'tu', l_tu, 'den', l_den, 'hien_tai', hien_tai,
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', x.cs, 'dau', coalesce(th.dau, 0), 'moi', coalesce(th.moi, 0), 'huy', coalesce(th.huy, 0), 'du', coalesce(th.du, 0), 'cuoi', coalesce(th.cuoi, 0), 'kien_giao', coalesce(kg.so, 0),
        'qua_han', (select count(distinct cb.ma_dh) from cb where cb.cs = x.cs and cb.dong_luc is null and cb.canh in ('chua_tiep_nhan', 'chua_dong', 'chua_dat_xe', 'xe_chua_lay', 'qua_hen')),
        'cuoc', (select sum(coalesce(cuoc_tt, cuoc_dat)) from vd where vd.cs = x.cs and hieu_luc and (vd.w).tao_luc >= t1 and (vd.w).tao_luc < t2),
        'cho_ds', (select sum(cod) from vd where vd.cs = x.cs and hieu_luc and cod_tt = 'cho_ds')) order by x.cs) from cs_ds x left join th using (cs) left join kg using (cs)), '[]'),
    'ngay', coalesce((select jsonb_agg(z order by ngay) from (select ngay, sum(dong) dong, sum(kien_dong) kien_dong, sum(du) du, sum(kien_giao) kien_giao, sum(chuyen) chuyen from sl group by ngay) z), '[]'),
    'nguoi', coalesce((select jsonb_agg(z order by z.don desc, z.nguoi) from (select nguoi, viec, count(distinct ma_dh) don, coalesce(sum(kien), 0) kien, (select n.don_vi from vh_nhan_su n where n.ten = tg.nguoi order by n.dang_lam desc limit 1) don_vi from tg
        where (l_ng = '' or nguoi = l_ng) and (l_v = '' or viec = l_v) group by nguoi, viec) z), '[]'),
    'ton', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', ma_dh, 'cs', cs, 'khach', khach, 'sale', sale, 'len_luc', len_luc, 'nhom', nhom, 'b', b2, 'n', so_kien, 'giao', kg_luc, 'viec', t ->> 'viec', 'bp', t ->> 'bp', 'nguoi', t ->> 'nguoi', 'han', t ->> 'han',
        'canh', (select jsonb_agg(jsonb_build_object('ma', s.canh, 'nd', s.nguyen_nhan, 'nguoi', s.nguoi, 'han', s.han, 'hen', s.hen_luc, 'ket_qua', s.ket_qua, 'mo', s.dong_luc is null)) from vh_canh_so s where s.ma_dh = ton2.ma_dh and s.mo_luc < t2 and (s.dong_luc is null or s.dong_luc >= t2))) order by len_luc) from ton2), '[]'),
    'dc', (select jsonb_build_object('tong', count(*), 'xong', count(*) filter (where vh__gio(buoc_luc ->> 'khach_nhan') < t2), 'con', coalesce(jsonb_agg(ma_dh order by len_luc) filter (where vh__gio(buoc_luc ->> 'khach_nhan') is null or vh__gio(buoc_luc ->> 'khach_nhan') >= t2), '[]'))
        from dc where loai = 'nb' and not (h_luc is not null and h_luc < t2) and not (buoc_luc ? 'khach_nhan' and vh__gio(buoc_luc ->> 'khach_nhan') < t1)),
    'su_co', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', cb.ma_dh, 'canh', cb.canh, 'muc', cb.muc, 'nd', cb.nguyen_nhan, 'nguoi', cb.nguoi, 'bp', cb.bp, 'han', cb.han, 'hen', cb.hen_luc, 'ket_qua', cb.ket_qua, 'mo', cb.dong_luc is null or cb.dong_luc >= t2, 'tre', cb.tre_phut, 'khach', dc.khach, 'cs', cb.cs) order by cb.han) from cb join dc using (ma_dh) where cb.dong_luc is null or cb.dong_luc >= t2), '[]'),
    'tien', coalesce((select jsonb_agg(z order by z.cs) from (select cs, count(*) filter (where hieu_luc) so_vd, sum(cuoc_dat) filter (where hieu_luc) cuoc_dat, sum(cuoc_tt) filter (where hieu_luc) cuoc_tt, sum(coalesce(cuoc_tt, cuoc_dat)) filter (where hieu_luc) cuoc,
        sum(coalesce(cuoc_tt, cuoc_dat)) filter (where hieu_luc and chiu_phi = 'shop') cuoc_shop, sum(coalesce(cuoc_tt, cuoc_dat)) filter (where hieu_luc and chiu_phi = 'khach') cuoc_khach, sum((vd.w).phi_huy) phi_huy, sum((vd.w).phi_hoan) phi_hoan, sum(cuoc_lech) cuoc_lech, count(cuoc_lech) so_lech_cuoc,
        sum(cod) filter (where hieu_luc) cod, sum(cod) filter (where hieu_luc and cod_tt = 'chua_thu') cod_chua, sum(cod) filter (where hieu_luc and cod_tt = 'cho_ds') cod_cho, sum((vd.w).cod_nhan) filter (where hieu_luc and cod_tt = 'da_ds') cod_nhan, sum(cod) filter (where hieu_luc and cod_tt = 'da_ds') cod_ds,
        sum((vd.w).cod_khau_tru) filter (where hieu_luc and cod_tt = 'da_ds') cod_kt, sum(cod) filter (where hieu_luc and cod_tt = 'lech') cod_lech, count(*) filter (where hieu_luc and cod_tt = 'lech') so_lech_cod from vd where (vd.w).tao_luc >= t1 and (vd.w).tao_luc < t2 group by cs) z), '[]'),
    'cho_ds', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', (vd.w).ma_dh, 'mvd', ma_van_don, 'hang', hang_vc, 'cod', cod, 'tt', cod_tt, 'lech', cod_lech, 'luc', tt_luc, 'cs', cs, 'nguoi', (vd.w).cod_xl_nguoi, 'han', (vd.w).cod_xl_han) order by tt_luc) from vd where hieu_luc and cod_tt in ('cho_ds', 'lech')), '[]'),
    'hq', jsonb_build_object(
      'buoc', (select jsonb_build_object('nhan', jsonb_build_array(count(*) filter (where a > 0), avg(a)), 'dong', jsonb_build_array(count(*) filter (where b > 0), avg(b)), 'dat', jsonb_build_array(count(*) filter (where c1 > 0), avg(c1)), 'giao', jsonb_build_array(count(*) filter (where e > 0), avg(e)), 'tong', jsonb_build_array(count(*) filter (where f > 0), avg(f)))
         from (select extract(epoch from vh__gio(buoc_luc ->> 'da_nhan') - len_luc) / 60 a, extract(epoch from vh__gio(buoc_luc ->> 'da_dong') - vh__gio(buoc_luc ->> 'da_nhan')) / 60 b, extract(epoch from vh__gio(buoc_luc ->> 'da_dat_vc') - vh__gio(buoc_luc ->> 'da_dong')) / 60 c1,
             extract(epoch from giao_du_luc - vh__gio(buoc_luc ->> 'da_dat_vc')) / 60 e, extract(epoch from giao_du_luc - len_luc) / 60 f from k where len_luc >= t1) z),
      'canh', coalesce((select jsonb_agg(z order by z.so desc) from (select bp, coalesce(nguoi, 'Chưa phân công') nguoi, canh, count(*) so, count(*) filter (where dong_luc is null) mo, round(avg(tre_phut)) tre from cb where l_ng = '' or nguoi = l_ng group by 1, 2, 3) z), '[]')),
    'ghi', (select jsonb_build_object('ghi', ghi, 'chot', chot, 'chot_luc', chot_luc, 'chot_boi', chot_boi, 'sua_luc', sua_luc, 'sua_boi', sua_boi) from vh_bc_ghi where ngay = l_den and cs = l_cs),
    'truoc', (select jsonb_build_object('ngay', ngay, 'chot', chot, 'luc', chot_luc) from vh_bc_ghi where ngay < l_tu and cs = l_cs and chot is not null order by ngay desc limit 1),
    'dau_ma', coalesce((select jsonb_agg(ma_dh) from k where len_luc < t1 and not (du_luc is not null and du_luc < t1) and not (h_luc is not null and h_luc < t1)), '[]')) into r;
  return r;
end $$;
create or replace function vh__tinh_cu(p_ma_dh text, p_sale text, c jsonb) returns jsonb language sql stable security definer set search_path to 'public' as $$ select vh__tinh(d, false, p_sale, c) from vh_don d where d.ma_dh = p_ma_dh $$;

-- ── Quyền tải / gỡ ảnh theo bộ phận của bước
create or replace function vh__quyen_tep(p_ma_dh text, p_gd text, p_id text) returns void language plpgsql stable security definer set search_path to 'public' as $$
declare bp text[] := string_to_array(vh__bp_id(p_id), ','); can text[] := case p_gd when 'yc' then '{kd}' when 'dieu_chuyen' then '{kho}' when 'dc_xong' then '{kho,kt}' when 'dong' then '{kho}' when 'dat_vc' then '{kt}' when 'gui' then '{kho}' when 'nhan' then '{kd}' else '{kd,kho,kt}' end;
begin
  if p_gd in ('dieu_chuyen', 'dc_xong') and p_id = 'kho' then raise exception 'Bước 03, 04 (điều chuyển) cần đăng nhập tài khoản Kho / Kế toán'; end if;
  if (select loai from vh_don where ma_dh = p_ma_dh) = 'nb' then can := can || '{kho}'; end if;
  if not bp && (can || '{ql}'::text[]) then raise exception 'Ảnh / video bước này do % tải', (select string_agg(vh__ten_bp(x), ' / ') from unnest(can) x); end if;
end $$;
CREATE OR REPLACE FUNCTION public.vh__them_tep_sv(p_ma_dh text, p_giai_doan text, p_kieu text, p_duong_dan text, p_kich_thuoc bigint, p_nguoi text, p_nguoi_id text, p_vi_do double precision DEFAULT NULL::double precision, p_kinh_do double precision DEFAULT NULL::double precision) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
declare v_ma text := upper(trim(coalesce(p_ma_dh, ''))); v_id bigint;
begin
  if not exists (select 1 from vh_don where ma_dh = v_ma) then raise exception 'Không thấy đơn % trong app', v_ma; end if;
  if exists (select 1 from vh_don where ma_dh = v_ma and mau) then raise exception 'ĐƠN MẪU — không thêm ảnh / video'; end if;
  perform vh__quyen_tep(v_ma, p_giai_doan, p_nguoi_id);
  if left(coalesce(p_duong_dan, ''), length(v_ma) + 1) <> v_ma || '/' then raise exception 'Đường dẫn tệp không khớp mã đơn'; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'vh-don' and name = p_duong_dan) then raise exception 'Chưa thấy tệp trên kho lưu trữ — tải lên lại'; end if;
  insert into vh_tep (ma_dh, giai_doan, kieu, duong_dan, kich_thuoc, nguoi, nguoi_id, vi_do, kinh_do)
  values (v_ma, p_giai_doan, p_kieu, p_duong_dan, p_kich_thuoc, p_nguoi, p_nguoi_id, case when p_vi_do between -90 and 90 and p_kinh_do between -180 and 180 then p_vi_do end, case when p_vi_do between -90 and 90 and p_kinh_do between -180 and 180 then p_kinh_do end)
  returning id into v_id;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.vh__xoa_tep_sv(p_id bigint, p_quan_tri boolean, p_nguoi text, p_nguoi_id text) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
declare t vh_tep;
begin
  select * into t from vh_tep where id = p_id;
  if t.id is null then raise exception 'Không thấy tệp'; end if;
  if exists (select 1 from vh_don where ma_dh = t.ma_dh and mau) then raise exception 'ĐƠN MẪU — không gỡ ảnh / video'; end if;
  perform vh__quyen_tep(t.ma_dh, t.giai_doan, p_nguoi_id);
  if not (p_quan_tri or t.luc > now() - interval '30 minutes') then raise exception 'Chỉ gỡ được trong 30 phút sau khi tải — quá hạn thì nhờ quản trị'; end if;
  delete from vh_tep where id = p_id;
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id) values (t.ma_dh, 'tep', 'Gỡ ' || case when t.kieu = 'video' then 'video ' else 'ảnh ' end || t.duong_dan, p_nguoi, p_nguoi_id);
  return t.duong_dan;
end $function$;

-- 01 – Kinh doanh: đề xuất đơn khách. Phiếu điều chuyển nội bộ – Kho. Gắn vận đơn từ trang Vận đơn – Kế toán / Kho.
do $$ declare s text; begin
  s := pg_get_functiondef('vh_len_don(text,text,text,text,date,jsonb)'::regprocedure);
  if s not like '%vh__co_bp%' then s := replace(s, 'if length(v_yc::text) > 2000', $q$if not vh__co_bp('kd', 'ql') then return jsonb_build_object('loi', 'Đề xuất đơn mới (bước 01) là việc của Kinh doanh — đăng nhập tài khoản Kinh doanh'); end if;
  if length(v_yc::text) > 2000$q$); execute s; end if;
  s := pg_get_functiondef('vh_len_nb(text,text,text,text)'::regprocedure);
  if s not like '%vh__co_bp%' then s := replace(s, 'if v_cho is not null and not vh__xem_dc()', $q$if not vh__co_bp('kho', 'ql') then return jsonb_build_object('loi', 'Phiếu điều chuyển là việc của Kho'); end if;
  if v_cho is not null and not vh__xem_dc()$q$); s := replace(s, 'chỉ tài khoản Quản lý làm được', 'cần đăng nhập tài khoản Kho'); execute s; end if;
  s := pg_get_functiondef('vh_vd_gan(text,text,text,text)'::regprocedure);
  if s not like '%vh__co_bp%' then s := replace(s, 'v_ten := coalesce', $q$if not vh__co_bp('kho', 'kt', 'ql') then return jsonb_build_object('loi', 'Gắn vận đơn là việc của Kế toán / Kho'); end if;
  v_ten := coalesce$q$); execute s; end if;
  -- xoá phiếu: bản sao giữ thêm kiện, lần giao, vận đơn, cảnh báo
  s := pg_get_functiondef('vh_xoa_don(text,text,text)'::regprocedure);
  if s not like '%vh_van_don%' then
    s := replace(s, $q$'tep', coalesce($q$, $q$'kien', coalesce((select jsonb_agg(to_jsonb(k)) from vh_kien k where k.ma_dh = d.ma_dh), '[]'), 'kien_vd', coalesce((select jsonb_agg(to_jsonb(q)) from vh_kien_vd q join vh_kien k using (ma_kien) where k.ma_dh = d.ma_dh), '[]'),
            'giao', coalesce((select jsonb_agg(to_jsonb(g)) from vh_giao g where g.ma_dh = d.ma_dh), '[]'), 'van_don', coalesce((select jsonb_agg(to_jsonb(w)) from vh_van_don w where w.ma_dh = d.ma_dh), '[]'),
            'canh', coalesce((select jsonb_agg(to_jsonb(c)) from vh_canh_so c where c.ma_dh = d.ma_dh), '[]'),
            'tep', coalesce($q$);
    s := replace(s, 'delete from vh_tep where ma_dh = d.ma_dh;', 'delete from vh_tep where ma_dh = d.ma_dh; delete from vh_van_don where ma_dh = d.ma_dh; delete from vh_canh_so where ma_dh = d.ma_dh;'); execute s; end if;
  -- nhân sự nghỉ (bỏ Đang làm) → khoá luôn tài khoản cùng tên, thoát mọi máy; lịch sử cũ giữ nguyên
  s := pg_get_functiondef('vh_ns_luu(text,integer,text,text,text,text,text,boolean)'::regprocedure);
  if s not like '%vh_phien%' then s := replace(s, $q$return jsonb_build_object('id', kq);$q$, $q$if p_dang_lam = false and not exists (select 1 from vh_nhan_su where ten = t and dang_lam) then
    delete from vh_phien where nick in (select nick from vh_tk where ten = t and vai <> 'qt'); update vh_tk set khoa = true where ten = t and vai <> 'qt' and not khoa; end if;
  return jsonb_build_object('id', kq);$q$); execute s; end if;
end $$;

-- 5 phút / lần: mở / đóng sổ cảnh báo theo giờ.
select cron.unschedule(jobid) from cron.job where jobname = 'vh-canh-quet';
select cron.schedule('vh-canh-quet', '*/5 * * * *', 'select public.vh__canh_quet()');
revoke all on function vh__tinh_cu(text, text, jsonb), vh__quyen_tep(text, text, text) from public, anon, authenticated;
revoke all on function vh_bc(text, jsonb) from public; grant execute on function vh_bc(text, jsonb) to anon, authenticated, service_role;
