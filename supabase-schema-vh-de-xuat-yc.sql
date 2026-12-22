-- 22/12/2026 — Đề xuất đơn: nhận đủ thông tin bước 01 ngay lúc tạo (p_yc). Thay bản trong supabase-schema-vh-gantt.sql. Monsieur Claude
begin;
drop function if exists public.vh_len_don(text, text, text, text, date);
CREATE OR REPLACE FUNCTION public.vh_len_don(p_ma text, p_ten text, p_dh text, p_noi text DEFAULT 'kho'::text, p_can date DEFAULT NULL::date, p_yc jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text; v_dh text := upper(trim(coalesce(p_dh, ''))); o kiot_orders; vv vh_vd; v_kq text;
        v_noi text := case when p_noi = 'cua_hang' then 'cua_hang' else 'kho' end;
        v_yc jsonb := jsonb_strip_nulls(jsonb_build_object('noi_dong', v_noi, 'ngay_can', p_can)
          || coalesce((select jsonb_object_agg(k, x) from jsonb_each(case when jsonb_typeof(p_yc) = 'object' then p_yc else '{}' end) e(k, x)
                       where k in ('hang', 'tra_cuoc', 'cod', 'ngay_xuat', 'ngay_can', 'ghi_chu')), '{}'));
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Mã XEM không lên đơn được'); end if;
  if length(v_yc::text) > 2000 then return jsonb_build_object('loi', 'Thông tin yêu cầu xuất quá dài'); end if;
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
revoke all on function public.vh_len_don(text, text, text, text, date, jsonb) from public;
grant execute on function public.vh_len_don(text, text, text, text, date, jsonb) to anon, authenticated, service_role;
commit;
notify pgrst, 'reload schema';
