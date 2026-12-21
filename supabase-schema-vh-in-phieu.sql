-- 21/12/2026 — In "PHIẾU YÊU CẦU XUẤT KHO" theo đúng mẫu Kiot anh gửi (ảnh phiếu DH003288).  Monsieur Claude
-- Phiếu cần thêm: ĐVT + ảnh từng mặt hàng, kênh bán. Đọc (CHỈ ĐỌC) bảng hàng app kế toán kt_kiot_hang (đồng bộ từ Kiot: don_vi, anh),
-- thiếu thì sp_hang (app sản phẩm). Ghi chú đơn Kiot (ĐVVC, phí VC, còn phải thu…) lấy qua Edge vh-api việc 'kiot_don' (API Kiot, chỉ đọc).
create or replace function public.vh_in_phieu(p_ma text, p_ma_dh text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; v_ma_sp text[];
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is not null then
    select array_agg(distinct h ->> 'code') into v_ma_sp from jsonb_array_elements(coalesce(o.items, '[]')) h;
  else
    select array_agg(distinct h ->> 'productCode') into v_ma_sp from vh_kiot_chuyen k, jsonb_array_elements(k.hang) h where k.ma = v_ma;
  end if;
  return jsonb_build_object('vai', v, 'kenh', o.sale_channel,
    'hang', coalesce((select jsonb_object_agg(c, jsonb_build_object('dv', coalesce(kh.don_vi, sh.don_vi), 'anh', coalesce(kh.anh, sh.anh ->> 0)))
      from unnest(coalesce(v_ma_sp, '{}')) c
      left join lateral (select x.don_vi, x.anh from kt_kiot_hang x where x.ma = c order by x.sua_kiot desc nulls last limit 1) kh on true
      left join lateral (select y.don_vi, y.anh from sp_hang y where y.ma = c and not coalesce(y.da_xoa, false) limit 1) sh on true), '{}'));
end $$;
revoke all on function public.vh_in_phieu(text, text) from public;
grant execute on function public.vh_in_phieu(text, text) to anon, authenticated;
