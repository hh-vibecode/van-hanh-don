-- Chuông cảnh báo (anh 15/12: "phần cảnh báo phải có chuông nữa, để cảnh báo tới quản lý khi có vấn đề").
-- vh_chuong(p_ma): mọi cảnh báo đang mở — đơn 30 ngày gần nhất (vh__loc: vấn đề, sự cố, thiếu kiện, quá hẹn, trễ hẹn, chưa lấy, đứng im, chưa gửi)
-- + vận đơn Nhất Tín CHƯA gắn đơn (90 ngày, vh__canh_vd). Mỗi dòng có "luc" = lúc cảnh báo phát sinh (để trang biết cái nào mới).
-- Chỉ đọc. Chạy lại nhiều lần được. Monsieur Claude.
create or replace function public.vh_chuong(p_ma text)
returns jsonb language plpgsql security definer set search_path = public as $$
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
      where x.canh is not null
      union all
      select jsonb_build_object('loai', 'vd', 'ma', y.ma_van_don, 'ma_dh', null, 'canh', y.canh, 'chi', y.vc_tt, 'tinh', y.tinh_nhan,
               'luc', case y.canh when 'qua_hen' then y.vc_du_kien when 'chua_lay' then y.tao_luc + interval '4 hours'
                                  when 'dung_im' then y.vc_luc + interval '24 hours' else coalesce(y.vc_luc, y.tao_luc) end)
      from (select vd.*, vh__canh_vd(vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), vd.vc_tt_id, vd.tao_luc, vd.vc_luc, vd.vc_du_kien) canh
            from vh_vd vd where vd.hang_vc = 'nhattin' and vd.ma_dh is null and vd.tao_luc > now() - interval '90 days') y
      where y.canh is not null
    ) t(z)), '[]'));
end $$;
revoke all on function public.vh_chuong(text) from public;
grant execute on function public.vh_chuong(text) to anon, authenticated;
