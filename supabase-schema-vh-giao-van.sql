-- App Vận hành đơn — Giao vận nội bộ (Jaycie 21/12/2026, anh duyệt "aukle"). Monsieur Claude.
-- Jaycie: "có cả trường hợp nhân sự nội bộ của mình đi giao trực tiếp cho khách nữa chứ ko phải mỗi bên thứ 3. khả năng cần tách thêm 1 mục giao vận để nắm lịch nữa"
-- Dữ liệu: đơn có hang_vc = 'tugiao' (bước 06 chọn "Nội bộ giao"). Lịch nằm trong vh_don.ct -> 'dat_vc': nguoi_giao, hen_giao (ISO +07:00), ghi_giao.
-- Không thêm bảng / cột mới. Chỉ ĐỌC qua vh__loc (vh_don + kiot_orders chỉ đọc).
-- 24/12: đơn đã xong / hoàn mà không có giờ hẹn → nằm ở NGÀY XONG (trước đó bị rơi khỏi lịch, anh thử DH000675 không thấy).
-- Hiện: đơn hẹn giao trong [p_tu, p_den] + MỌI đơn chưa giao xong mà chưa hẹn giờ hoặc đã quá hẹn (không để sót). Tối đa 300 dòng.

create or replace function public.vh_giao_lich(p_ma text, p_tu date, p_den date, p_cs text default '', p_tim text default '') returns jsonb
language plpgsql security definer set search_path = public as $function$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den < p_tu or p_den - p_tu > 62 then raise exception 'Khoảng ngày tối đa 62 ngày'; end if;
  with a as (
    select l.*,
      case when l.ct -> 'dat_vc' ->> 'hen_giao' ~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}' then (l.ct -> 'dat_vc' ->> 'hen_giao')::timestamptz end hen,
      coalesce(nullif(l.ct -> 'dat_vc' ->> 'nguoi_giao', ''), nullif(l.ct -> 'ban_giao' ->> 'xac_nhan', '')) ng,
      case when l.buoc = 'khach_nhan' then 'xong' when l.buoc = 'hoan' then 'hoan'
           when l.buoc in ('da_gui', 'dang_giao', 'da_giao') then 'dang' else 'cho' end tt,
      case when l.buoc in ('khach_nhan', 'hoan') then (select min(k.luc) from vh_buoc k where k.ma_dh = l.ma_dh and k.buoc = l.buoc) end luc_xong
    from vh__loc(date '2000-01-01', date '2100-01-01', p_tim, false) l
    where l.hang_vc = 'tugiao' and l.buoc <> 'huy' and l.ma_dh not in (select ma_dh from vh_don where mau)),
  b as (select a.*, (coalesce(a.hen, a.luc_xong) at time zone 'Asia/Ho_Chi_Minh')::date ngay_hen,
          a.tt in ('cho', 'dang') and a.hen < now() qua_hen from a),
  x0 as (select * from b where (b.ngay_hen between p_tu and p_den) or (b.tt in ('cho', 'dang') and (b.hen is null or b.ngay_hen < p_tu))),
  x as (select * from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs)
  select jsonb_build_object(
    'vai', v,
    'tong', (select count(*) from x),
    'dem', jsonb_build_object(
      'chua_hen', (select count(*) from x where x.hen is null and x.tt in ('cho', 'dang')),
      'qua_hen', (select count(*) from x where x.qua_hen),
      'cho', (select count(*) from x where x.tt = 'cho'), 'dang', (select count(*) from x where x.tt = 'dang'),
      'xong', (select count(*) from x where x.tt = 'xong'), 'hoan', (select count(*) from x where x.tt = 'hoan')),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by n desc, c)
                    from (select x0.chi_nhanh c, count(*) filter (where x0.tt in ('cho', 'dang')) n from x0 where x0.chi_nhanh is not null group by x0.chi_nhanh) z), '[]'),
    'nguoi', coalesce((select jsonb_agg(jsonb_build_object('ten', g, 'so', n) order by n desc, g)
                    from (select coalesce(x.ng, '') g, count(*) n from x where x.tt in ('cho', 'dang') group by 1) z), '[]'),
    'dong', coalesce((select jsonb_agg(jsonb_build_object(
               'ma_dh', p.ma_dh, 'loai', p.loai, 'buoc', p.buoc, 'tt', p.tt, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
               'khach', case when v in ('kho', 'nv') then p.khach else vh__bo_so(p.khach) end,
               'khu_vuc', case when v in ('kho', 'nv') then p.khu_vuc else split_part(coalesce(p.khu_vuc, ''), ' - ', 1) end,
               'dia_chi', case when v in ('kho', 'nv') then p.dia_chi end,
               'cod', case when v in ('kho', 'nv') then p.ct -> 'dat_vc' -> 'cod' end,
               'so_kien', p.so_kien, 'hen', p.hen, 'qua_hen', p.qua_hen, 'nguoi_giao', p.ng, 'ghi_giao', p.ct -> 'dat_vc' ->> 'ghi_giao',
               'luc_xong', p.luc_xong)
             order by coalesce(p.hen, p.luc_xong) nulls first, p.ma_dh)
             from (select * from x order by coalesce(x.hen, x.luc_xong) nulls first, x.ma_dh limit 300) p), '[]'))
  into r;
  return r;
end $function$;
revoke all on function public.vh_giao_lich(text, date, date, text, text) from public;
grant execute on function public.vh_giao_lich(text, date, date, text, text) to anon, authenticated;
notify pgrst, 'reload schema';
