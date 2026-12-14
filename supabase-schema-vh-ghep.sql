-- APP VẬN HÀNH ĐƠN — GHÉP vận đơn Nhất Tín ↔ đơn đặt hàng Kiot. Monsieur Claude 14/12/2026
-- Anh 14/12: "xem so khớp như nào chuẩn nhất, dựng thành khung, sau xài cho nhanh".
-- Nhất Tín che SĐT người nhận (*********) và shop không điền mã tham chiếu → ghép theo dấu vết (thử 8 vận đơn thật 3–11/12: 7/8 khớp đúng 1 đơn):
--   COD = tổng đơn / tổng hoá đơn / tổng − tiền cọc (+50) · ngày hoá đơn so ngày lấy hàng 0 / 1 / 2–3 ngày (+25 / +20 / +10)
--   cùng tỉnh +15, khác tỉnh −10 (tên tỉnh cũ / mới sau sáp nhập dễ lệch) · tên người nhận giống tên khách +10..+20 · đơn đã có mã khác −40
--   Tự gắn khi điểm ≥ 75 và hơn ứng viên thứ 2 ≥ 25 (chỉ khi COD > 0). Còn lại lưu gợi ý (top 5) để kho bấm "Gắn".
-- Chấm điểm ở Edge vh-api (tên người nhận chỉ dùng trong bộ nhớ, KHÔNG lưu). Bảng chỉ lưu mã DH, điểm, lý do.
-- Chạy SAU supabase-schema-vh-vd.sql + supabase-schema-vh-kiot-ghichu.sql. Chạy lại được nhiều lần.

alter table public.vh_vd add column if not exists goi_y jsonb;          -- [{dh, hd, diem, ly_do[]}] sắp theo điểm
alter table public.vh_vd add column if not exists goi_y_luc timestamptz; -- lần ghép gần nhất

-- Ứng viên: hoá đơn Kiot (không huỷ) của đơn đặt hàng (không huỷ) trong [ngày lấy − 30, ngày lấy + 7] (giờ VN).
-- (14/12 nhập 72 vận đơn cả năm: hoá đơn có khi lập trước ngày gửi 2 tuần / sau ngày gửi vài ngày; COD hay làm tròn: 10.600.000 vs 10.611.000)
-- COD > 0: tiền khớp 1 trong 4 cách (tổng HĐ, tổng đơn, tổng đơn − cọc, HĐ còn phải thu), cho lệch ≤ 0,5% (20k–100k). 'lech' = lệch nhỏ nhất.
-- COD = 0: lấy hết trong [ngày lấy − 1, ngày lấy + 1] (tối đa 300) — chỉ để gợi ý.
create or replace function public.vh__vd_ung_vien_sv(p_cod numeric, p_lay date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x), '[]') from (
    select distinct on (o.code) o.code dh, i.code hd,
           (i.purchase_date at time zone 'Asia/Ho_Chi_Minh')::date ngay_hd, (o.purchase_date at time zone 'Asia/Ho_Chi_Minh')::date ngay_dh,
           round(i.total) tong_hd, round(o.total) tong_dh, round(coalesce(o.total_payment, 0)) coc,
           coalesce(nullif(o.giao_khu_vuc, ''), c.location_name, '') kv, o.customer_name khach,
           d.ma_van_don mvd_cu, coalesce(d.buoc, 'cho_dong') buoc,
           least(abs(round(i.total) - round(p_cod)), abs(round(o.total) - round(p_cod)), abs(round(o.total - coalesce(o.total_payment, 0)) - round(p_cod)),
                 abs(round(i.total - coalesce(i.total_payment, 0)) - round(p_cod))) lech
    from kiot_invoices i
    join kiot_orders o on o.code = upper(trim(i.order_code)) and o.kiot_da_xoa is null and o.status <> 4
    left join kiot_customers c on c.code = o.customer_code
    left join vh_don d on d.ma_dh = o.code
    where i.status <> 2 and coalesce(i.kiot_da_xoa::text, '') = ''
      and (i.purchase_date at time zone 'Asia/Ho_Chi_Minh')::date between p_lay - case when p_cod > 0 then 30 else 1 end and p_lay + case when p_cod > 0 then 7 else 1 end
      and (coalesce(p_cod, 0) <= 0 or least(abs(round(i.total) - round(p_cod)), abs(round(o.total) - round(p_cod)),
                                            abs(round(o.total - coalesce(o.total_payment, 0)) - round(p_cod)),
                                            abs(round(i.total - coalesce(i.total_payment, 0)) - round(p_cod)))
                                      <= least(greatest(round(p_cod * 0.005), 20000), 100000))
    order by o.code, abs((i.purchase_date at time zone 'Asia/Ho_Chi_Minh')::date - p_lay)
    limit 300) x
$$;

-- Gắn vận đơn vào đơn DH (dùng chung cho tự gắn + kho bấm "Gắn"): vh_vd.ma_dh; đơn Chờ đóng / Đã đóng / chưa có → Đã gửi VC;
-- đơn chưa có mã → điền mã; đơn đã có mã khác → chỉ gắn vận đơn (tách kiện). Trạng thái hãng đã có được trigger chép sang đơn.
create or replace function public.vh__vd_gan(p_mvd text, p_dh text, p_ten text, p_ghi_chu text) returns text
language plpgsql security definer set search_path = public as $$
declare v vh_vd; d vh_don; v_dh text := upper(trim(p_dh)); kq text;
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_mvd)) for update;
  if v.ma_van_don is null then raise exception 'Chưa theo dõi vận đơn %', p_mvd; end if;
  if not exists (select 1 from kiot_orders where code = v_dh and kiot_da_xoa is null) then raise exception 'Không thấy đơn % trên Kiot', v_dh; end if;
  update vh_vd set ma_dh = v_dh where ma_van_don = v.ma_van_don;
  select * into d from vh_don where ma_dh = v_dh for update;
  if d.ma_dh is null or d.buoc in ('cho_dong', 'da_dong') then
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
  -- đơn vừa nhận mã: chép trạng thái hãng đã có (trigger chỉ chép khi vh_don đổi hãng / mã)
  update vh_don dd set vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_luc = v.vc_luc, vc_du_kien = v.vc_du_kien, vc_ls = v.vc_ls, vc_kiem = v.vc_kiem
  where dd.ma_dh = v_dh and dd.ma_van_don = v.ma_van_don and v.vc_tt_id is not null;
  -- trạng thái hãng đã giao / hoàn → đơn tự chuyển theo (như lúc kéo)
  if v.vc_tt_id is not null then perform vh__vc_ghi_sv(v.ma_van_don, v.vc_tt_id, v.vc_tt, v.vc_du_kien, v.vc_ls, null, null, null, null, v.vc_luc); end if;
  return kq;
end $$;

-- Edge lưu kết quả chấm điểm; p_gan khác null = tự gắn.
create or replace function public.vh__vd_ghep_sv(p_mvd text, p_goi_y jsonb, p_gan text, p_ly_do text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare kq text;
begin
  update vh_vd set goi_y = p_goi_y, goi_y_luc = now() where ma_van_don = upper(trim(p_mvd)) and ma_dh is null;
  if not found then return jsonb_build_object('bo_qua', true); end if;
  if p_gan is not null then kq := vh__vd_gan(p_mvd, p_gan, 'Ghép tự động (Nhất Tín)', p_ly_do); end if;
  return jsonb_build_object('gan', p_gan, 'kq', kq);
end $$;

-- Kho / quản lý bấm "Gắn" trên trang.
create or replace function public.vh_vd_gan(p_ma text, p_ten text, p_mvd text, p_dh text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); v_ten text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Không có quyền'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  return jsonb_build_object('kq', vh__vd_gan(p_mvd, p_dh, v_ten, 'Gắn vận đơn ' || upper(trim(p_mvd)) || ' (chọn từ gợi ý ghép)'));
end $$;

revoke all on function public.vh__vd_ung_vien_sv(numeric, date) from public, anon, authenticated;
revoke all on function public.vh__vd_gan(text, text, text, text) from public, anon, authenticated;
revoke all on function public.vh__vd_ghep_sv(text, jsonb, text, text) from public, anon, authenticated;
revoke all on function public.vh_vd_gan(text, text, text, text) from public, anon, authenticated;
grant execute on function public.vh__vd_ung_vien_sv(numeric, date) to service_role;
grant execute on function public.vh__vd_ghep_sv(text, jsonb, text, text) to service_role;
grant execute on function public.vh_vd_gan(text, text, text, text) to anon, authenticated;
