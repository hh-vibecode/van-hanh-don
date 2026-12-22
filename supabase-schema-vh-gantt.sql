-- 22/12/2026 — Cột Khách cần nhận / Bàn giao VC, sơ đồ Gantt, dữ liệu đóng hàng cho Kế toán tính hoa hồng. Monsieur Claude
-- Chạy lại được nhiều lần. Không đổi bảng nào: ngày khách cần nhận ở vh_don.ct.yc.ngay_can, kích thước kiện ở ct.dong.kich_thuoc.
begin;

-- chữ → ngày, sai định dạng thì null (ct là jsonb người dùng nhập)
create or replace function public.vh__ngay(p text) returns date language plpgsql immutable set search_path = public as $$
begin
  if p !~ '^\d{4}-\d{2}-\d{2}$' then return null; end if;
  return p::date;
exception when others then return null;
end $$;

-- Lúc bàn giao vận chuyển thật = lần đầu sang 07 trở đi, sau lần cuối đơn còn ở 01–06 (đơn bị đưa về làm lại thì tính lần mới)
create or replace function public.vh__ngay_bg(p_dh text, p_buoc text) returns timestamptz language sql stable security definer set search_path = public as $$
  select case when p_buoc in ('da_gui', 'dang_giao', 'da_giao', 'khach_nhan', 'hoan') then
    (select min(b.luc) from vh_buoc b where b.ma_dh = p_dh and b.buoc in ('da_gui', 'dang_giao', 'da_giao', 'khach_nhan')
       and b.luc > coalesce((select max(c.luc) from vh_buoc c where c.ma_dh = p_dh
             and c.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc')), '-infinity')) end
$$;
revoke all on function public.vh__ngay(text), public.vh__ngay_bg(text, text) from public, anon, authenticated;

-- Danh sách đơn: thêm ngay_can, ngay_bg, bg_du_kien
CREATE OR REPLACE FUNCTION public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text DEFAULT ''::text, p_tim text DEFAULT ''::text, p_chi_giao boolean DEFAULT false, p_bo integer DEFAULT 0, p_lay integer DEFAULT 50, p_cs text DEFAULT ''::text, p_loai text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb;
  mo constant text[] := array['cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc'];   -- 01–06: chưa bàn giao VC
  tr constant text[] := array['cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen'];                         -- 01–04: chưa đóng hàng = đang treo
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with xa as (select * from vh__loc(date '2000-01-01', greatest(p_den, (now() at time zone 'Asia/Ho_Chi_Minh')::date + 1), p_tim, p_chi_giao) l
              where coalesce(trim(p_tim), '') <> '' or l.buoc = any (mo) or l.ma_dh in (select ma_dh from vh_don where mau)
                 or (coalesce(l.len_luc, l.ngay, l.cap_nhat_luc) at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den),
  xm as (select * from xa where xa.ma_dh in (select ma_dh from vh_don where mau)),
  x0 as (select * from xa where xa.ma_dh not in (select ma_dh from vh_don where mau)),
  xl as (select * from x0 where coalesce(p_loai, '') = '' or x0.loai = p_loai),
  x as (select * from xl where coalesce(p_cs, '') = '' or xl.chi_nhanh = p_cs),
  y as (select * from x where coalesce(p_buoc, '') = ''
                           or (p_buoc = 'treo' and x.buoc = any (tr))
                           or (p_buoc = 'bg' and x.buoc in ('da_gui', 'dang_giao', 'da_giao'))
                           or (p_buoc = 'chuan_bi' and x.buoc in ('da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc'))
                           or (p_buoc = 'dc' and x.buoc in ('dieu_chuyen', 'da_dieu_chuyen'))
                           or (p_buoc = 'van_de' and x.van_de is not null)
                           or (p_buoc = 'chua_xong' and x.buoc = any (mo))
                           or (p_buoc = 'dang_di' and x.buoc in ('da_gui', 'dang_giao'))
                           or (p_buoc = 'xong_loi' and x.buoc in ('hoan', 'huy'))
                           or (p_buoc = 'chu_y' and x.canh is not null)
                           or x.buoc = p_buoc)
  select jsonb_build_object(
    'vai', v,
    'tong', (select count(*) from y),
    'treo', (select count(*) from x where x.buoc = any (tr)),
    'chu_y', (select count(*) from x where x.canh is not null),
    'van_de', (select count(*) from x where x.van_de is not null),
    'loai', coalesce((select jsonb_object_agg(l, n) from (select x0.loai l, count(*) n from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs group by x0.loai) z), '{}'),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', t, 'tong', n) order by t desc, n desc, c)
                    from (select xl.chi_nhanh c, count(*) filter (where xl.buoc = any (tr)) t, count(*) n from xl where xl.chi_nhanh is not null group by xl.chi_nhanh) z), '[]'),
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
               end || jsonb_build_object('mau', p.mau, 'ngay_can', vh__ngay(p.ct -> 'yc' ->> 'ngay_can'), 'ngay_bg', vh__ngay_bg(p.ma_dh, p.buoc),
                    'bg_du_kien', case when p.hang_vc = 'tugiao' then p.ct -> 'dat_vc' ->> 'hen_giao' else p.ct -> 'dat_vc' ->> 'du_kien_lay' end) order by p.k, coalesce(p.len_luc, p.ngay) desc)
             from (select xm.*, true mau, 0 k from xm where greatest(p_bo, 0) = 0
                   union all (select y.*, false, 1 from y order by coalesce(y.len_luc, y.ngay) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200))) p), '[]'))
  into r;
  return r;
end $function$;

-- Đề xuất đơn: thêm p_can = ngày khách cần nhận (trang bản cũ gọi 4 tham số vẫn chạy)
drop function if exists public.vh_len_don(text, text, text, text);
CREATE OR REPLACE FUNCTION public.vh_len_don(p_ma text, p_ten text, p_dh text, p_noi text DEFAULT 'kho'::text, p_can date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text; v_dh text := upper(trim(coalesce(p_dh, ''))); o kiot_orders; vv vh_vd; v_kq text;
        v_noi text := case when p_noi = 'cua_hang' then 'cua_hang' else 'kho' end;
        v_yc jsonb := jsonb_strip_nulls(jsonb_build_object('noi_dong', v_noi, 'ngay_can', p_can));
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Mã XEM không lên đơn được'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into o from kiot_orders where code = v_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('loi', 'Không thấy đơn ' || v_dh || ' trên Kiot'); end if;
  if o.status = 4 then return jsonb_build_object('loi', 'Đơn ' || v_dh || ' đã huỷ trên Kiot'); end if;
  insert into vh_don (ma_dh, buoc, cap_nhat_luc, cap_nhat_boi, len_luc, len_boi, ct)
  values (v_dh, 'cho_dong', now(), v_ten, now(), v_ten, jsonb_build_object('yc', v_yc)) on conflict (ma_dh) do nothing;
  if not found then return jsonb_build_object('da_co', true, 'ma_dh', v_dh); end if;
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id, ct)
  values (v_dh, 'cho_dong', 'Lên đơn từ Kiot · ' || case v_noi when 'cua_hang' then 'Cửa hàng tự đóng' else 'Kho đóng' end, v_ten,
          coalesce(nullif(current_setting('vh.id', true), ''), 'kho'), jsonb_build_object('yc', v_yc));
  for vv in select * from vh_vd where ma_dh = v_dh order by coalesce(ngay_lay, tao_luc) loop
    v_kq := vh__vd_gan(vv.ma_van_don, v_dh, 'Vận đơn đã nối sẵn', 'Vận đơn ' || vv.ma_van_don || ' đã nối với đơn trước khi lên đơn');
  end loop;
  return jsonb_build_object('ok', true, 'ma_dh', v_dh, 'van_don', v_kq is not null);
end $function$;
revoke all on function public.vh_len_don(text, text, text, text, date) from public;
grant execute on function public.vh_len_don(text, text, text, text, date) to anon, authenticated, service_role;

-- Sơ đồ Gantt: đơn có đoạn nào nằm trong khoảng ngày; moc = các lần đổi bước (trang tự ghép thành đoạn). Tối đa 200 đơn. Không gồm đơn mẫu, đơn huỷ.
create or replace function public.vh_gantt(p_ma text, p_tu date, p_den date, p_cs text default '', p_tim text default '', p_tt text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den < p_tu or p_den - p_tu > 92 then raise exception 'Khoảng ngày tối đa 92 ngày'; end if;
  with a as (
    select l.*, m.moc, m.dau, m.cuoi, l.buoc not in ('khach_nhan', 'hoan') mo, vh__ngay(l.ct -> 'yc' ->> 'ngay_can') ngay_can
    from vh__loc(date '2000-01-01', date '2100-01-01', p_tim, false) l
    cross join lateral (select jsonb_agg(jsonb_build_object('b', b.buoc, 'l', b.luc) order by b.luc, b.id) moc, min(b.luc) dau, max(b.luc) cuoi
      from vh_buoc b where b.ma_dh = l.ma_dh and b.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc', 'da_gui', 'dang_giao', 'da_giao', 'khach_nhan', 'hoan')) m
    where l.buoc <> 'huy' and m.dau is not null and l.ma_dh not in (select ma_dh from vh_don where mau)),
  x0 as (select * from a where (a.dau at time zone 'Asia/Ho_Chi_Minh')::date <= p_den and (a.mo or (a.cuoi at time zone 'Asia/Ho_Chi_Minh')::date >= p_tu)
           and (coalesce(p_tt, '') = '' or (p_tt = 'mo' and a.mo) or (p_tt = 'xong' and not a.mo))),
  x as (select * from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs)
  select jsonb_build_object('vai', v, 'tong', (select count(*) from x), 'luc', now(),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by n desc, c)
                    from (select x0.chi_nhanh c, count(*) n from x0 where x0.chi_nhanh is not null group by x0.chi_nhanh) z), '[]'),
    'dong', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', p.ma_dh, 'loai', p.loai, 'buoc', p.buoc, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
               'khach', case when v in ('kho', 'nv') then p.khach else vh__bo_so(p.khach) end, 'ngay_can', p.ngay_can, 'mo', p.mo, 'moc', p.moc)
             order by p.mo desc, p.dau, p.ma_dh)
             from (select * from x order by x.mo desc, x.dau, x.ma_dh limit 200) p), '[]'))
  into r;
  return r;
end $$;
revoke all on function public.vh_gantt(text, date, date, text, text, text) from public;
grant execute on function public.vh_gantt(text, date, date, text, text, text) to anon, authenticated, service_role;

-- Cho app Kế toán đọc khi tính hoa hồng đóng gói / giao hàng (anh 22/12: "Kế toán đọc từ app này").
-- 1 dòng / đơn khách đã đóng hàng. nguoi_dong / nguoi_giao = mảng tên theo vh_nhan_su (tên gõ tay thì giữ như gõ).
-- nguoi_giao chỉ có khi nhân sự shop đi giao (bước 06 "Nội bộ giao") và đã bàn giao. CHỈ postgres / service_role đọc.
create or replace view public.vh_dong_hang_kt as
select d.ma_dh,
  (select array_agg(i.code order by i.purchase_date) from kiot_invoices i where i.order_code = d.ma_dh and i.kiot_da_xoa is null) hoa_don,
  o.branch_name chi_nhanh, coalesce(d.ct -> 'yc' ->> 'noi_dong', 'kho') noi_dong, d.buoc, d.so_kien,
  array(select btrim(t) from regexp_split_to_table(d.ct -> 'dong' ->> 'nguoi_dong', '[,;]') t where btrim(t) <> '') nguoi_dong,
  case when d.hang_vc = 'tugiao' and d.buoc in ('da_gui', 'dang_giao', 'da_giao', 'khach_nhan')
    then array(select btrim(t) from regexp_split_to_table(d.ct -> 'dat_vc' ->> 'nguoi_giao', '[,;]') t where btrim(t) <> '') else '{}'::text[] end nguoi_giao,
  (select min(b.luc) from vh_buoc b where b.ma_dh = d.ma_dh and b.buoc = 'da_dong') dong_luc,
  vh__ngay_bg(d.ma_dh, d.buoc) ban_giao_luc
from vh_don d
left join lateral (select k.branch_name, k.status from kiot_orders k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
where d.loai = 'khach' and not d.mau and coalesce(o.status, 0) <> 4
  and d.buoc in ('da_dong', 'da_dat_vc', 'da_gui', 'dang_giao', 'da_giao', 'khach_nhan');
revoke all on public.vh_dong_hang_kt from public, anon, authenticated;
grant select on public.vh_dong_hang_kt to service_role;

commit;
notify pgrst, 'reload schema';
