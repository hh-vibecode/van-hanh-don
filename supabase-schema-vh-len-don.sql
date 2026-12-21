-- 21/12/2026 anh: "clear lại hết phần dữ liệu đơn hàng kéo từ kiot, k hiển thị về auto nữa … sale muốn lên đơn nào thì lên app nhập mã, chọn"
--   · "làm đơn nào thì đẩy đơn đấy" · "clear là clear phần quản lý đơn hàng, vận đơn tự nối thì đúng r".  Monsieur Claude
-- 1) Trang Quản lý đơn hàng chỉ hiện đơn có dòng vh_don (= Sale đã lên đơn), không tự hiện mọi đơn Kiot nữa. Lọc ngày theo ngày đề xuất (len_luc).
-- 2) Xoá sạch vh_don + vh_buoc cũ (đã sao lưu vào vh_don_bk_1221 / vh_buoc_bk_1221). vh_vd (vận đơn + nối mã DH) GIỮ NGUYÊN.
-- 3) Nối vận đơn tự động (ghi chú hoá đơn, ghép Nhất Tín, gắn tay) với đơn CHƯA lên app: chỉ nối vh_vd, không tạo đơn.
--    Sale lên đơn sau → vận đơn đã nối được kéo vào đơn (như gắn bình thường).
-- 4) vh_len_don: lên đơn (bước 01) · vh_tim_kiot: tìm đơn Kiot theo mã / tên khách để chọn.

alter table vh_don add column if not exists len_luc timestamptz, add column if not exists len_boi text;

create table if not exists vh_don_bk_1221 as select * from vh_don;
create table if not exists vh_buoc_bk_1221 as select * from vh_buoc;
alter table vh_don_bk_1221 enable row level security;
alter table vh_buoc_bk_1221 enable row level security;
revoke all on vh_don_bk_1221, vh_buoc_bk_1221 from public, anon, authenticated;
delete from vh_buoc where ma_dh in (select ma_dh from vh_don_bk_1221) or id in (select id from vh_buoc_bk_1221);
delete from vh_don where ma_dh in (select ma_dh from vh_don_bk_1221);

-- Danh sách: từ vh_don (đơn đã lên), lấy thông tin Kiot kèm theo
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
    where (not p_chi_giao or coalesce(o.giao_dia_chi, '') <> '')
      and case when q.q is null then
             (coalesce(d.len_luc, o.purchase_date, d.cap_nhat_luc) at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den
           else
             d.ma_dh ilike '%' || q.q || '%' or d.ma_van_don ilike '%' || q.q || '%'
             or o.customer_name ilike '%' || q.q || '%' or o.sold_by_name ilike '%' || q.q || '%'
           end)
  select z.*, coalesce(vh__canh_them(z.buoc, z.ct, z.van_de), vh__canh_don(z.buoc, z.hang_vc, z.vc_tt_id, z.purchase_date, z.cap_nhat_luc, z.vc_luc, z.vc_du_kien, z.so_kien, z.kien_gui)) from z
$function$;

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
    if d.ma_dh is null then
      v_kq := 'chua_len';   -- đơn chưa lên app: chỉ nối vận đơn (vh_vd), không tạo đơn
    elsif d.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') then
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
  if d.ma_dh is null then
    kq := 'chua_len';   -- đơn chưa lên app: chỉ nối vận đơn, Sale lên đơn thì tự kéo vào
  elsif d.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') then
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
              'buoc', v_buoc, 'chua_len', d.ma_dh is null,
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

-- Tìm đơn Kiot để lên đơn (≥ 3 ký tự, tối đa 10 đơn, mới nhất trước)
create or replace function public.vh_tim_kiot(p_ma text, p_q text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_q text := nullif(replace(replace(trim(coalesce(p_q, '')), '%', ''), '_', '\_'), '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v_q is null or length(v_q) < 3 then return jsonb_build_object('vai', v, 'ds', '[]'::jsonb); end if;
  return jsonb_build_object('vai', v, 'ds', coalesce((select jsonb_agg(jsonb_build_object(
      'ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name,
      'khach', case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
      'tong', case when v in ('kho', 'nv') then o.total end, 'kiot_tt', o.status_value, 'huy', o.status = 4,
      'da_len', exists (select 1 from vh_don d where d.ma_dh = o.code)) order by o.purchase_date desc)
    from (select distinct on (k.code) k.* from kiot_orders k
          where k.kiot_da_xoa is null and (k.code ilike '%' || v_q || '%' or k.customer_name ilike '%' || v_q || '%')
          order by k.code, k.modified_date desc nulls last) o
    where o.code in (select k2.code from kiot_orders k2 where k2.kiot_da_xoa is null
                       and (k2.code ilike '%' || v_q || '%' or k2.customer_name ilike '%' || v_q || '%')
                     order by k2.purchase_date desc nulls last limit 30)
    ), '[]'::jsonb));
end $$;

-- Lên đơn = bước 01 (Yêu cầu xuất). Vận đơn đã tự nối sẵn với mã DH thì kéo vào luôn.
create or replace function public.vh_len_don(p_ma text, p_ten text, p_dh text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_ten text; v_dh text := upper(trim(coalesce(p_dh, ''))); o kiot_orders; vv vh_vd; v_kq text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Mã XEM không lên đơn được'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into o from kiot_orders where code = v_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('loi', 'Không thấy đơn ' || v_dh || ' trên Kiot'); end if;
  if o.status = 4 then return jsonb_build_object('loi', 'Đơn ' || v_dh || ' đã huỷ trên Kiot'); end if;
  insert into vh_don (ma_dh, buoc, cap_nhat_luc, cap_nhat_boi, len_luc, len_boi)
  values (v_dh, 'cho_dong', now(), v_ten, now(), v_ten) on conflict (ma_dh) do nothing;
  if not found then return jsonb_build_object('da_co', true, 'ma_dh', v_dh); end if;
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
  values (v_dh, 'cho_dong', 'Lên đơn từ Kiot', v_ten, coalesce(nullif(current_setting('vh.id', true), ''), 'kho'));
  for vv in select * from vh_vd where ma_dh = v_dh order by coalesce(ngay_lay, tao_luc) loop
    v_kq := vh__vd_gan(vv.ma_van_don, v_dh, 'Vận đơn đã nối sẵn', 'Vận đơn ' || vv.ma_van_don || ' đã nối với đơn trước khi lên đơn');
  end loop;
  return jsonb_build_object('ok', true, 'ma_dh', v_dh, 'van_don', v_kq is not null);
end $$;
revoke all on function vh_tim_kiot(text, text), vh_len_don(text, text, text) from public;
grant execute on function vh_tim_kiot(text, text), vh_len_don(text, text, text) to anon, authenticated;
