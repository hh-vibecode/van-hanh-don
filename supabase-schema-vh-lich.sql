-- 22/12/2026 — Lịch xử lý đơn (anh: "trình bày thành lịch như lịch iphone, 1 ô có đơn nào đơn nào, để biết hôm nào cần xử lý đơn nào"). Thay sơ đồ Gantt. Monsieur Claude
-- han = ngày phải làm việc kế tiếp của đơn, theo bước đang đứng:
--   01–04: sớm nhất trong (dự kiến đóng xong, yêu cầu xuất, khách cần) · 05–06: dự kiến lấy hàng / hẹn giao nội bộ, không có thì sớm nhất (yêu cầu xuất, khách cần)
--   07: hẹn giao nội bộ / khách cần / hãng dự kiến giao · hãng báo đã giao: hôm nay (chờ xác nhận khách nhận) · 08, hoàn: ngày xong. Không có ngày nào → không lên lịch (anh 22/12: lịch chỉ để xem đơn đã có ngày).
create or replace function public.vh_lich(p_ma text, p_tu date, p_den date, p_cs text default '', p_tim text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); r jsonb; hn date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den < p_tu or p_den - p_tu > 62 then raise exception 'Khoảng ngày tối đa 62 ngày'; end if;
  with a as (
    select l.*, l.buoc not in ('khach_nhan', 'hoan') mo,
      vh__ngay(l.ct -> 'yc' ->> 'ngay_can') n_can, vh__ngay(l.ct -> 'yc' ->> 'ngay_xuat') n_xuat, vh__ngay(left(l.ct -> 'nhan' ->> 'du_kien', 10)) n_dong,
      vh__ngay(left(case when l.hang_vc = 'tugiao' then l.ct -> 'dat_vc' ->> 'hen_giao' else l.ct -> 'dat_vc' ->> 'du_kien_lay' end, 10)) n_lay,
      (select (max(b.luc) at time zone 'Asia/Ho_Chi_Minh')::date from vh_buoc b where b.ma_dh = l.ma_dh and b.buoc = l.buoc) n_buoc
    from vh__loc(date '2000-01-01', date '2100-01-01', p_tim, false) l
    where l.buoc <> 'huy' and l.ma_dh not in (select ma_dh from vh_don where mau)),
  b as (select a.*, case
      when a.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen') then least(a.n_dong, a.n_xuat, a.n_can)
      when a.buoc in ('da_dong', 'da_dat_vc') then coalesce(a.n_lay, least(a.n_xuat, a.n_can))
      when a.buoc in ('da_gui', 'dang_giao') then coalesce(case when a.hang_vc = 'tugiao' then a.n_lay end, a.n_can, (a.vc_du_kien at time zone 'Asia/Ho_Chi_Minh')::date)
      when a.buoc = 'da_giao' then hn else a.n_buoc end han from a),
  x0 as (select * from b where b.han is not null and (b.mo or b.han between p_tu and p_den)),
  x as (select * from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs)
  select jsonb_build_object('vai', v, 'hom_nay', hn, 'tong', (select count(*) from x),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by n desc, c)
                    from (select x0.chi_nhanh c, count(*) filter (where x0.mo) n from x0 where x0.chi_nhanh is not null group by x0.chi_nhanh) z), '[]'),
    'dong', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', p.ma_dh, 'loai', p.loai, 'buoc', p.buoc, 'mo', p.mo, 'han', p.han, 'ngay_can', p.n_can,
               'chi_nhanh', p.chi_nhanh, 'sale', p.sale, 'noi_dong', p.ct -> 'yc' ->> 'noi_dong', 'so_kien', p.so_kien,
               'khach', case when v in ('kho', 'nv') then p.khach else vh__bo_so(p.khach) end)
             order by p.mo desc, p.han nulls last, p.len_luc, p.ma_dh)
             from (select * from x order by x.mo desc, x.han nulls last, x.len_luc, x.ma_dh limit 500) p), '[]'))
  into r;
  return r;
end $$;
revoke all on function public.vh_lich(text, date, date, text, text) from public;
grant execute on function public.vh_lich(text, date, date, text, text) to anon, authenticated, service_role;
notify pgrst, 'reload schema';
-- bỏ sơ đồ Gantt (chỉ chạy sau khi trang mới đã lên)
drop function if exists public.vh_gantt(text, date, date, text, text, text);
