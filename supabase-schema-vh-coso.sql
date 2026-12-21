-- 21/12/2026 — Jaycie (anh Hải chuyển): tách từng cơ sở (Tổng kho Shidai / Chánh Tâm / Hiền Thủy) cả đơn hàng lẫn vận đơn ("pháp lí khác nhau"),
-- đề xuất đơn mới cũng tách theo cơ sở.  Monsieur Claude
-- (a) vh_vd_ds thêm p_cs: cơ sở của vận đơn = chi nhánh Kiot của đơn đã gắn; vận đơn chưa gắn đơn = "chưa rõ" (p_cs = '?').
--     Trả thêm 'cs' = số vận đơn từng cơ sở (90 ngày / theo chữ tìm) để vẽ dải thư mục.
-- (b) vh_tim_kiot thêm p_cs: chỉ tìm đơn đặt hàng của cơ sở đó.
-- (c) vh_tim_chuyen thêm p_tu: chỉ phiếu chuyển hàng XUẤT từ cơ sở đó (cơ sở đó soạn / đóng hàng).

-- (d) 21/12 anh: "Quán Trữ là Shidai, Lương Khánh Thiện là Chánh Tâm, Phan Bội Châu là Hiền Thủy" → vận đơn CHƯA gắn đơn xếp cơ sở theo địa chỉ người gửi.
--     Đã gắn đơn thì vẫn theo chi nhánh Kiot của đơn (ưu tiên). Không khớp địa chỉ nào (vd Viettel Post không có địa chỉ gửi) = "chưa rõ".
create or replace function public.vh__cs_dia_chi(p_nt jsonb) returns text language sql immutable as $$
  select case when x ~* 'qu[áa]n\s*tr[ữu]' then 'Tổng kho sỉ Shidai'
              when x ~* 'l[ưu][ơo]ng\s*kh[áa]nh\s*thi[ệe]n' then 'Đồ Thờ Chánh Tâm'
              when x ~* 'phan\s*b[ộo]i\s*ch[âa]u' then 'Đồ thờ Hiền Thủy' end
  from (select coalesce(p_nt ->> 'sender_address', '') || ' ' || coalesce(p_nt ->> 'sender_name', '') x) z $$;
revoke all on function public.vh__cs_dia_chi(jsonb) from public, anon, authenticated;

drop function if exists public.vh_vd_ds(text, text, text, integer, integer);
create or replace function public.vh_vd_ds(p_ma text, p_nhom text default 'dang_xl', p_tim text default '', p_bo integer default 0, p_lay integer default 50, p_cs text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v text := vh__vai(p_ma); q text := nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), ''); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  with xa as (
    select vd.*, vh__vd_nhom(vd.vc_tt_id, vd.vc_loi) nhom, o.customer_name, o.giao_khu_vuc, coalesce(o.branch_name, vh__cs_dia_chi(vd.nt)) cs
    from vh_vd vd
    left join lateral (select k.customer_name, k.giao_khu_vuc, k.branch_name from kiot_orders k where k.code = vd.ma_dh and k.kiot_da_xoa is null
                       order by k.modified_date desc nulls last limit 1) o on true
    where case when q is null then vd.tao_luc > now() - interval '90 days'
               else vd.ma_van_don ilike '%' || q || '%' or vd.ma_dh ilike '%' || q || '%' or vd.ref_code ilike '%' || q || '%'
                    or (v in ('kho', 'nv') and vd.nt ->> 'receiver_name' ilike '%' || q || '%') end),
  x0 as (select * from xa where coalesce(p_cs, '') = '' or (p_cs = '?' and xa.cs is null) or xa.cs = p_cs),
  x as (select x0.*, vh__canh_vd(x0.nhom, x0.vc_tt_id, x0.tao_luc, x0.vc_luc, x0.vc_du_kien) canh from x0),
  y as (select * from x where coalesce(p_nhom, '') = ''
                           or (p_nhom = 'dang_xl' and x.nhom in ('cho_lay', 'dang_di', 'dang_giao', 'su_co', 'chua_thay'))
                           or (p_nhom = 'chua_gan' and x.ma_dh is null)
                           or (p_nhom = 'chu_y' and x.canh is not null)
                           or x.nhom = p_nhom)
  select jsonb_build_object('vai', v, 'tong', (select count(*) from y),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by c nulls last) from (select xa.cs c, count(*) n from xa group by xa.cs) z), '[]'),
    'dem', coalesce((select jsonb_object_agg(n, c) from (select x.nhom n, count(*) c from x group by x.nhom) z), '{}'),
    'chua_gan', (select count(*) from x where x.ma_dh is null),
    'chu_y', (select count(*) from x where x.canh is not null),
    'dong', coalesce((select jsonb_agg(jsonb_build_object(
        'ma_van_don', p.ma_van_don, 'hang_vc', p.hang_vc, 'ma_dh', p.ma_dh, 'chi_nhanh', p.cs, 'ref_code', p.ref_code, 'nguon', p.nguon, 'tao_luc', p.tao_luc, 'tao_boi', p.tao_boi,
        'khach', case when v in ('kho', 'nv') then p.customer_name else vh__bo_so(p.customer_name) end,
        'tinh_nhan', coalesce(p.tinh_nhan, nullif(split_part(coalesce(p.giao_khu_vuc, ''), ' - ', 1), '')),
        'nhom', p.nhom, 'canh', p.canh, 'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien, 'ngay_lay', p.ngay_lay,
        'vc_kiem', p.vc_kiem, 'vc_loi', p.vc_loi, 'moi', p.vc_ls -> -1, 'so_kien', p.so_kien,
        'nt', case when p.nt is null then null else jsonb_strip_nulls(jsonb_build_object(
                'service', p.nt ->> 'service', 'weight', p.nt ->> 'weight', 'pay_method', p.nt ->> 'pay_method',
                'receiver_district', p.nt ->> 'receiver_district', 'receiver_province', p.nt ->> 'receiver_province', 'date_delivery', p.nt ->> 'date_delivery',
                'cargo_content', p.nt ->> 'cargo_content', 'sender_name', p.nt ->> 'sender_name', 'sender_address', p.nt ->> 'sender_address',
                'sender_district', p.nt ->> 'sender_district', 'sender_province', p.nt ->> 'sender_province')
              || case when v in ('kho', 'nv') then jsonb_strip_nulls(jsonb_build_object('receiver_name', p.nt ->> 'receiver_name',
                   'receiver_address', p.nt ->> 'receiver_address', 'cod_amt', p.nt ->> 'cod_amt', 'total_fee', p.nt ->> 'total_fee',
                   'cod_fee', p.nt ->> 'cod_fee')) else '{}' end) end,
        'goi_y', case when p.ma_dh is null then p.goi_y -> 0 end, 'goi_y_luc', p.goi_y_luc) order by coalesce(p.vc_luc, p.tao_luc) desc)
      from (select * from y order by coalesce(y.vc_luc, y.tao_luc) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $function$;
revoke all on function public.vh_vd_ds(text, text, text, integer, integer, text) from public;
grant execute on function public.vh_vd_ds(text, text, text, integer, integer, text) to anon, authenticated;

drop function if exists public.vh_tim_kiot(text, text);
create or replace function public.vh_tim_kiot(p_ma text, p_q text, p_cs text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_q text := nullif(replace(replace(trim(coalesce(p_q, '')), '%', ''), '_', '\_'), ''); v_cs text := coalesce(p_cs, '');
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
    where (v_cs = '' or o.branch_name = v_cs)
      and o.code in (select k2.code from kiot_orders k2 where k2.kiot_da_xoa is null and (v_cs = '' or k2.branch_name = v_cs)
                       and (k2.code ilike '%' || v_q || '%' or k2.customer_name ilike '%' || v_q || '%')
                     order by k2.purchase_date desc nulls last limit 30)
    ), '[]'::jsonb));
end $$;
revoke all on function public.vh_tim_kiot(text, text, text) from public;
grant execute on function public.vh_tim_kiot(text, text, text) to anon, authenticated;

drop function if exists public.vh_tim_chuyen(text, text, text);
create or replace function public.vh_tim_chuyen(p_ma text, p_q text default '', p_den text default '', p_tu text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_q text := nullif(replace(replace(trim(coalesce(p_q, '')), '%', ''), '_', '\_'), '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('vai', v, 'moc', vh__kiot_moc_sv(), 'ds', coalesce((select jsonb_agg(jsonb_build_object(
      'ma', k.ma, 'tu', k.tu, 'den', k.den, 'tt', k.tt, 'ngay_chuyen', k.ngay_chuyen, 'ngay_nhan', k.ngay_nhan, 'ghi_chu', k.ghi_chu,
      'so_mon', jsonb_array_length(k.hang), 'hang', (select string_agg((h ->> 'productName') || ' x' || (h ->> 'sendQuantity'), ' · ') from (select * from jsonb_array_elements(k.hang) limit 3) z(h)),
      'da_len', d.ma_dh is not null, 'cho_don', d.ct -> 'nb' ->> 'cho_don') order by k.id desc)
    from (select * from vh_kiot_chuyen k0
          where (coalesce(p_den, '') = '' or k0.den = p_den)
            and (coalesce(p_tu, '') = '' or k0.tu = p_tu)
            and case when v_q is null then k0.tt in (1, 2)
                     else k0.ma ilike '%' || v_q || '%' or exists (select 1 from jsonb_array_elements(k0.hang) h where h ->> 'productName' ilike '%' || v_q || '%' or h ->> 'productCode' ilike '%' || v_q || '%') end
          order by k0.id desc limit 30) k
    left join vh_don d on d.ma_dh = k.ma), '[]'::jsonb));
end $$;
revoke all on function public.vh_tim_chuyen(text, text, text, text) from public;
grant execute on function public.vh_tim_chuyen(text, text, text, text) to anon, authenticated;
