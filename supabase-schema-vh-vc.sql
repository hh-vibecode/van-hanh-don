-- APP VẬN HÀNH ĐƠN — nối API Nhất Tín + bước "Đang giao". Monsieur Claude 14/12/2026
-- Anh 14/12: "Nhất Tín xác nhận API rồi, kết nối luôn, hoàn thiện chạy luồng real".
-- Luồng: thủ kho khai mã vận đơn Nhất Tín (bước Đã gửi VC) → Edge vh-api kéo trạng thái (lịch mỗi giờ + nút "Cập nhật từ hãng" + ngay sau khi khai)
--   → lưu vào vh_don.vc_* → tự chuyển bước: Đã lấy / đang vận chuyển / đang giao / sự cố → Đang giao · Đã giao → Đã giao · chuyển hoàn → Hoàn.
-- CHỈ lưu trạng thái + lịch sử hành trình (giờ, việc, tỉnh / quận). KHÔNG lưu tên / SĐT / địa chỉ người nhận, tiền cước từ API.
-- LƯU Ý: API tra của Nhất Tín khớp cả "mã tham chiếu" → trả về vận đơn của người khác. Edge chỉ nhận vận đơn có bill_code KHỚP ĐÚNG mã đã khai.
-- Chạy lại được nhiều lần.

-- ── Bước mới 'dang_giao' + cột trạng thái hãng ──────────────────────────────
do $$ declare c text; begin
  for c in select conname from pg_constraint where conrelid = 'public.vh_don'::regclass and contype = 'c' and pg_get_constraintdef(oid) ilike '%buoc%' loop
    execute format('alter table public.vh_don drop constraint %I', c);
  end loop;
end $$;
alter table public.vh_don add constraint vh_don_buoc_check check (buoc in ('cho_dong','da_dong','da_gui','dang_giao','da_giao','hoan'));
alter table public.vh_don
  add column if not exists vc_tt_id   int,            -- bill_status_id của hãng (Nhất Tín: 2 chờ lấy · 3 đã lấy · 15 đang vận chuyển · 13 đang giao · 4 đã giao · 7/11 sự cố · 9/10/16 hoàn · 6 huỷ)
  add column if not exists vc_tt      text,           -- chữ trạng thái của hãng
  add column if not exists vc_luc     timestamptz,    -- giờ của sự kiện mới nhất
  add column if not exists vc_du_kien timestamptz,    -- ngày giao dự kiến của hãng
  add column if not exists vc_ls      jsonb,          -- lịch sử hành trình [{luc, tt, noi, ma}]
  add column if not exists vc_kiem    timestamptz,    -- lần kéo gần nhất
  add column if not exists vc_loi     text;           -- lỗi lần kéo gần nhất (vd hãng chưa thấy mã)

-- ── Ghi: cho phép bước 'dang_giao'; đổi mã vận đơn / hãng thì xoá trạng thái hãng cũ ──
create or replace function public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don; o vh_don;
        v_ten text; v_id text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được — cần mã KHO'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  v_id  := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
  if jsonb_typeof(p_ds) <> 'array' or jsonb_array_length(p_ds) = 0 then raise exception 'Danh sách trống'; end if;
  if jsonb_array_length(p_ds) > 500 then raise exception 'Tối đa 500 đơn / lần'; end if;
  for e in select * from jsonb_array_elements(p_ds) loop
    v_ma := upper(trim(coalesce(e ->> 'ma', ''))); v_buoc := e ->> 'buoc';
    if v_buoc is null or v_buoc not in ('cho_dong','da_dong','da_gui','dang_giao','da_giao','hoan') then
      raise exception 'Bước không hợp lệ: %', coalesce(v_buoc, '(trống)');
    end if;
    if v_ma = '' or not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then
      khong := khong || v_ma; continue;
    end if;
    d := null; o := null;
    select * into o from vh_don where ma_dh = v_ma;
    update vh_don set buoc = v_buoc,
      hang_vc    = case when e ? 'hang_vc'    then nullif(trim(e ->> 'hang_vc'), '')    else hang_vc end,
      ma_van_don = case when e ? 'ma_van_don' then nullif(upper(trim(e ->> 'ma_van_don')), '') else ma_van_don end,
      ghi_chu    = case when e ? 'ghi_chu'    then nullif(trim(e ->> 'ghi_chu'), '')    else ghi_chu end,
      cap_nhat_luc = now(), cap_nhat_boi = v_ten
    where ma_dh = v_ma returning * into d;
    if d.ma_dh is null then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, cap_nhat_luc, cap_nhat_boi)
      values (v_ma, v_buoc, nullif(trim(e ->> 'hang_vc'), ''), nullif(upper(trim(e ->> 'ma_van_don')), ''),
              nullif(trim(e ->> 'ghi_chu'), ''), now(), v_ten)
      returning * into d;
    elsif d.ma_van_don is distinct from o.ma_van_don or d.hang_vc is distinct from o.hang_vc then
      update vh_don set vc_tt_id = null, vc_tt = null, vc_luc = null, vc_du_kien = null, vc_ls = null, vc_kiem = null, vc_loi = null
      where ma_dh = v_ma;
    end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
    values (v_ma, v_buoc, d.hang_vc, d.ma_van_don, nullif(trim(e ->> 'ghi_chu'), ''), v_ten, v_id);
    n := n + 1;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
end $$;

-- ── Đọc: danh sách + chi tiết kèm trạng thái hãng ───────────────────────────
drop function if exists public.vh__loc(date, date, text, boolean);
create function public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean)
returns table (ma_dh text, ngay timestamptz, chi_nhanh text, sale text, khach text, tong numeric, kiot_tt text,
               dia_chi text, khu_vuc text, buoc text, hang_vc text, ma_van_don text, ghi_chu text,
               cap_nhat_luc timestamptz, cap_nhat_boi text, so_anh int, so_video int, vc_tt_id int, vc_tt text, vc_luc timestamptz)
language sql stable security definer set search_path = public as $$
  with q as (select nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '') q)
  select o.code, o.purchase_date, o.branch_name, o.sold_by_name, o.customer_name, o.total, o.status_value,
         o.giao_dia_chi, o.giao_khu_vuc,
         case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
         d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
         (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'anh')::int,
         (select count(*) from vh_tep f where f.ma_dh = o.code and f.kieu = 'video')::int,
         d.vc_tt_id, d.vc_tt, d.vc_luc
  from kiot_orders o cross join q
  left join vh_don d on d.ma_dh = o.code
  where o.kiot_da_xoa is null
    and (not p_chi_giao or coalesce(o.giao_dia_chi, '') <> '')
    and case when q.q is null then
           (o.purchase_date at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den
           and (o.purchase_date >= vh__moc() or d.ma_dh is not null)
         else
           o.code ilike '%' || q.q || '%' or d.ma_van_don ilike '%' || q.q || '%'
           or o.customer_name ilike '%' || q.q || '%' or o.sold_by_name ilike '%' || q.q || '%'
         end
$$;
revoke all on function public.vh__loc(date, date, text, boolean) from public, anon, authenticated;

create or replace function public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text default '', p_tim text default '',
                                        p_chi_giao boolean default false, p_bo int default 0, p_lay int default 50)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with x as (select * from vh__loc(p_tu, p_den, p_tim, p_chi_giao)),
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

create or replace function public.vh_don_ct(p_ma text, p_ma_dh text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; d vh_don;
        v_qt boolean := vh__qt();
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  select * into d from vh_don where ma_dh = v_ma;
  return jsonb_build_object(
    'vai', v, 'quan_tri', v_qt,
    'don', jsonb_build_object('ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name,
              'khach', case when v = 'nv' then o.customer_name else vh__bo_so(o.customer_name) end,
              'khu_vuc', case when v = 'xem' then split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1) else o.giao_khu_vuc end,
              'hang', o.items, 'kiot_tt', o.status_value,
              'buoc', case when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
              'hang_vc', d.hang_vc, 'ma_van_don', d.ma_van_don, 'ghi_chu', d.ghi_chu,
              'cap_nhat_luc', d.cap_nhat_luc, 'cap_nhat_boi', d.cap_nhat_boi,
              'vc_tt_id', d.vc_tt_id, 'vc_tt', d.vc_tt, 'vc_luc', d.vc_luc, 'vc_du_kien', d.vc_du_kien,
              'vc_ls', coalesce(d.vc_ls, '[]'), 'vc_kiem', d.vc_kiem, 'vc_loi', d.vc_loi)
          || case when v in ('kho', 'nv') then jsonb_build_object('dia_chi', o.giao_dia_chi) else '{}' end
          || case when v = 'nv' then jsonb_build_object('ma_kh', o.customer_code, 'tong', o.total) else '{}' end,
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', b.buoc, 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', b.ghi_chu) order by b.luc) from vh_buoc b where b.ma_dh = v_ma), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma), '[]'));
end $$;

-- ── Hàm cho Edge vh-api (service_role) ────────────────────────────────────────
-- Danh sách đơn Nhất Tín cần kéo: đang trên đường (hoặc đang hoàn), kéo lần trước > 50 phút, khai trong 45 ngày.
-- p_ma_dh: kéo 1 đơn (nút trên trang) — bỏ điều kiện 50 phút, nhưng cách lần trước ≥ 1 phút (chống bấm liên tục).
create or replace function public.vh__vc_can_keo_sv(p_ma_dh text default null, p_lay int default 300) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('ma_dh', ma_dh, 'ma_van_don', ma_van_don)), '[]')
  from (select ma_dh, ma_van_don from vh_don
        where hang_vc = 'nhattin' and ma_van_don is not null
          and case when p_ma_dh is not null then ma_dh = upper(trim(p_ma_dh)) and (vc_kiem is null or vc_kiem < now() - interval '1 minute')
                   else (buoc in ('da_gui', 'dang_giao') or (buoc = 'hoan' and coalesce(vc_tt_id, 0) in (9, 16)))
                        and (vc_kiem is null or vc_kiem < now() - interval '50 minutes')
                        and cap_nhat_luc > now() - interval '45 days' end
        order by vc_kiem nulls first limit least(greatest(p_lay, 1), 500)) x
$$;
-- Ghi kết quả kéo 1 vận đơn. p_loi khác null = hãng chưa thấy mã / lỗi gọi. Trả bước sau khi ghi.
create or replace function public.vh__vc_ghi_sv(p_ma_dh text, p_ma_van_don text, p_tt_id int, p_tt text, p_du_kien timestamptz,
                                                p_ls jsonb, p_loi text) returns text
language plpgsql security definer set search_path = public as $$
declare d vh_don; moi text; v_luc timestamptz; v_ten text := 'Nhất Tín (tự động)';
begin
  select * into d from vh_don where ma_dh = upper(trim(p_ma_dh)) for update;
  if d.ma_dh is null or d.ma_van_don is distinct from upper(trim(p_ma_van_don)) then return null; end if;   -- mã đã đổi giữa chừng
  if p_loi is not null then
    update vh_don set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_dh = d.ma_dh;
    return d.buoc;
  end if;
  select max((e ->> 'luc')::timestamptz) into v_luc from jsonb_array_elements(coalesce(p_ls, '[]')) e;
  update vh_don set vc_kiem = now(), vc_loi = null, vc_tt_id = p_tt_id, vc_tt = left(p_tt, 120), vc_du_kien = p_du_kien,
                    vc_ls = p_ls, vc_luc = v_luc
  where ma_dh = d.ma_dh;
  moi := case when p_tt_id = 4 then 'da_giao' when p_tt_id in (9, 10, 16) then 'hoan'
              when p_tt_id in (3, 7, 11, 13, 15) then 'dang_giao' end;
  -- Chỉ tự chuyển khi đơn đang ở bước vận chuyển (không đè bước người làm đã chốt Đã giao / Hoàn bằng tay).
  if moi is not null and moi <> d.buoc
     and (d.buoc in ('da_gui', 'dang_giao') or (d.buoc in ('hoan', 'da_giao') and d.cap_nhat_boi = v_ten)) then
    update vh_don set buoc = moi, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = d.ma_dh;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
    values (d.ma_dh, moi, d.hang_vc, d.ma_van_don, left(p_tt, 120), v_ten, 'nhattin', least(coalesce(v_luc, now()), now()));
    return moi;
  end if;
  return d.buoc;
end $$;
revoke all on function public.vh__vc_can_keo_sv(text, int) from public, anon, authenticated;
revoke all on function public.vh__vc_ghi_sv(text, text, int, text, timestamptz, jsonb, text) from public, anon, authenticated;
grant execute on function public.vh__vc_can_keo_sv(text, int) to service_role;
grant execute on function public.vh__vc_ghi_sv(text, text, int, text, timestamptz, jsonb, text) to service_role;

-- ── Lịch kéo trạng thái Nhất Tín: mỗi giờ phút 07 (giờ VN = giờ UTC + 7, chạy cả ngày) ──
create or replace function public.vh__goi_keo_vc() returns bigint
language plpgsql security definer set search_path = public, extensions, net as $$
declare id bigint;
begin
  select net.http_post(url := 'https://bcrpxfvvjsjpvbksqzls.supabase.co/functions/v1/vh-api',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-region', 'ap-southeast-1'),   -- Nhất Tín chỉ nhận vùng Singapore
    body := jsonb_build_object('viec', 'vc_cron', 'khoa', vh__khoa_cron()),
    timeout_milliseconds := 120000) into id;
  return id;
end $$;
revoke all on function public.vh__goi_keo_vc() from public, anon, authenticated;
select cron.unschedule(jobname) from cron.job where jobname = 'vh-keo-nhattin';
select cron.schedule('vh-keo-nhattin', '7 * * * *', $$select public.vh__goi_keo_vc()$$);   -- mỗi giờ, phút 07 (VN cũng phút 07)
