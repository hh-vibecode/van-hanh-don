-- Lọc đơn theo cơ sở (chi nhánh Kiot: Tổng kho sỉ Shidai / Đồ Thờ Chánh Tâm / Đồ thờ Hiền Thủy…) — anh 14/12/2026. Monsieur Claude
-- vh_ds thêm p_cs (rỗng = mọi cơ sở). Trả thêm 'cs' = số đơn từng cơ sở trong khoảng ngày / ô tìm (chưa lọc bước, chưa lọc cơ sở)
-- để ô chọn hiện số. Số trên dải trạng thái (dem, chu_y) tính theo cơ sở đang chọn.
drop function if exists public.vh_ds(text, date, date, text, text, boolean, int, int);

create or replace function public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text default '', p_tim text default '',
                                        p_chi_giao boolean default false, p_bo int default 0, p_lay int default 50,
                                        p_cs text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with x0 as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao)),
  x as (select * from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs),
  y as (select * from x where coalesce(p_buoc, '') = ''
                           or (p_buoc = 'chua_xong' and x.buoc in ('cho_dong', 'da_dong'))
                           or (p_buoc = 'dang_di' and x.buoc in ('da_gui', 'dang_giao'))
                           or (p_buoc = 'xong_loi' and x.buoc in ('hoan', 'huy'))
                           -- cần chú ý (giao diện 14/12): hãng báo sự cố / không phát được / huỷ / lỗi lấy, hoặc chưa gửi quá 1 ngày
                           or (p_buoc = 'chu_y' and (x.vc_tt_id in (6, 7, 11, 17) and x.buoc in ('da_gui', 'dang_giao')
                                                     or x.buoc in ('cho_dong', 'da_dong') and x.ngay < now() - interval '1 day'))
                           or x.buoc = p_buoc)
  select jsonb_build_object(
    'vai', v,
    'tong', (select count(*) from y),
    'chu_y', (select count(*) from x where x.vc_tt_id in (6, 7, 11, 17) and x.buoc in ('da_gui', 'dang_giao')
                                      or x.buoc in ('cho_dong', 'da_dong') and x.ngay < now() - interval '1 day'),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by n desc, c)
                    from (select x0.chi_nhanh c, count(*) n from x0 where x0.chi_nhanh is not null group by x0.chi_nhanh) z), '[]'),
    'dong', coalesce((select jsonb_agg(
               case when v = 'nv' then to_jsonb(p)
                    else jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
                      'khach', vh__bo_so(p.khach), 'khu_vuc', split_part(coalesce(p.khu_vuc, ''), ' - ', 1),
                      'buoc', p.buoc, 'hang_vc', p.hang_vc, 'ma_van_don', p.ma_van_don, 'ghi_chu', p.ghi_chu,
                      'cap_nhat_luc', p.cap_nhat_luc, 'cap_nhat_boi', p.cap_nhat_boi, 'so_anh', p.so_anh, 'so_video', p.so_video,
                      'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc)
                      || case when v = 'kho' then jsonb_build_object('dia_chi', p.dia_chi, 'khu_vuc', p.khu_vuc) else '{}' end
               end order by p.ngay desc)
             from (select * from y order by y.ngay desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $$;

revoke all on function public.vh_ds(text, date, date, text, text, boolean, int, int, text) from public;
grant execute on function public.vh_ds(text, date, date, text, text, boolean, int, int, text) to anon, authenticated;
notify pgrst, 'reload schema';
