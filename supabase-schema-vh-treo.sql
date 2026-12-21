-- App Vận hành đơn — "Đang treo" + thanh 8 bước (Jaycie 21/12/2026). Monsieur Claude.
-- Jaycie: "Phần tổng đơn này khi đã thực hiện đóng hàng xong thì cho biến mất … để khi mở màn hình ra cái mỗi cơ sở biết ngay có bn đơn đang treo"
--         "các bước này sẽ phải tương ứng với 8 bước mình đã chốt đúng chưa"
-- Thay đổi so với vh_ds cũ (supabase-schema-vh-coso.sql không đụng hàm này; bản trước ở supabase-schema-vh-jaycie.sql):
--  * Đơn CHƯA bàn giao VC (bước 01–06) luôn hiện, KHÔNG theo khoảng ngày (đơn treo lâu không bị khuất). Bước 07, 08, hoàn, huỷ vẫn theo khoảng ngày.
--  * p_buoc mới: 'treo' = 01–04 (chưa đóng hàng) · 'bg' = 07 Bàn giao VC (đã gửi + hãng đang chở + hãng đã giao, chưa xác nhận khách nhận).
--  * 'cs' (thư mục cơ sở): 'so' = số đơn ĐANG TREO của cơ sở; 'tong' = số đơn trong khung xem.
--  * Thêm 'treo' (tổng đang treo theo bộ lọc cơ sở / loại).

create or replace function public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text default '', p_tim text default '', p_chi_giao boolean default false,
  p_bo integer default 0, p_lay integer default 50, p_cs text default '', p_loai text default '') returns jsonb
language plpgsql security definer set search_path = public as $function$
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
               end || jsonb_build_object('mau', p.mau) order by p.k, coalesce(p.len_luc, p.ngay) desc)
             from (select xm.*, true mau, 0 k from xm where greatest(p_bo, 0) = 0
                   union all (select y.*, false, 1 from y order by coalesce(y.len_luc, y.ngay) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200))) p), '[]'))
  into r;
  return r;
end $function$;
revoke all on function public.vh_ds(text, date, date, text, text, boolean, integer, integer, text, text) from public;
grant execute on function public.vh_ds(text, date, date, text, text, boolean, integer, integer, text, text) to anon, authenticated;
