-- APP VẬN HÀNH ĐƠN — trang "Nhất Tín": theo dõi MỌI vận đơn Nhất Tín của shop (có / không gắn đơn Kiot). Monsieur Claude 14/12/2026
-- Anh 14/12: "thiết lập 1 giao diện có thể theo dõi các đơn hàng của mình đang được xử lý bởi Nhất Tín".
-- Nhất Tín KHÔNG có API liệt kê vận đơn; tra theo mã tham chiếu lẫn vận đơn shop khác (thử 14/12: 64 vận đơn lạ trùng mã DH) → không dò được.
-- Nguồn vận đơn vào bảng vh_vd:  'kho'     = kho khai mã ở đơn Kiot (trigger từ vh_don)
--                                 'nhap'    = dán mã trên trang Nhất Tín
--                                 'webhook' = Nhất Tín tự đẩy (cần cài URL + mã trên khachhang.ntlogistics.vn)
-- Trạng thái + hành trình nằm ở vh_vd; đơn Kiot đã gắn mã (vh_don) được chép trạng thái + tự chuyển bước như trước.
-- Chạy SAU supabase-schema-vh-vc.sql. Chạy lại được nhiều lần.

create table if not exists public.vh_vd (
  ma_van_don  text primary key,                 -- mã vận đơn Nhất Tín (viết hoa)
  hang_vc     text not null default 'nhattin',
  ma_dh       text,                             -- đơn Kiot gắn kèm (nếu có)
  ref_code    text,                             -- mã tham chiếu shop điền lúc tạo vận đơn (từ webhook / API)
  nguon       text not null default 'nhap' check (nguon in ('kho', 'nhap', 'webhook')),
  tao_luc     timestamptz not null default now(),
  tao_boi     text,
  tinh_nhan   text,                             -- tỉnh người nhận (KHÔNG lưu tên / SĐT / địa chỉ)
  ngay_lay    timestamptz,                      -- ngày hãng lấy hàng
  vc_tt_id    int, vc_tt text, vc_luc timestamptz, vc_du_kien timestamptz, vc_ls jsonb, vc_kiem timestamptz, vc_loi text
);
alter table public.vh_vd add column if not exists wh_luc timestamptz;   -- lần gần nhất Nhất Tín đẩy webhook cho vận đơn này
alter table public.vh_vd add column if not exists wh_so int not null default 0;   -- số lần nhận webhook
create index if not exists vh_vd_ma_dh_idx on public.vh_vd (ma_dh);
alter table public.vh_vd add column if not exists goi_y jsonb;           -- gợi ý ghép đơn Kiot (supabase-schema-vh-ghep.sql)
alter table public.vh_vd add column if not exists goi_y_luc timestamptz;
create index if not exists vh_vd_tao_idx on public.vh_vd (tao_luc);
alter table public.vh_vd enable row level security;
revoke all on public.vh_vd from anon, authenticated;

-- Nhóm hiển thị theo trạng thái Nhất Tín.
create or replace function public.vh__vd_nhom(p_id int, p_loi text) returns text
language sql immutable as $$
  select case when p_id is null then case when p_loi is not null then 'chua_thay' else 'cho_lay' end
              when p_id in (1, 2, 12) then 'cho_lay' when p_id in (3, 15) then 'dang_di' when p_id = 13 then 'dang_giao'
              when p_id in (7, 11, 17) then 'su_co' when p_id = 4 then 'da_giao' when p_id in (9, 10, 16) then 'hoan'
              when p_id = 6 then 'huy' else 'khac' end
$$;

-- Kho khai / đổi mã Nhất Tín ở đơn Kiot → vận đơn vào vh_vd (gắn mã DH).
create or replace function public.vh__vd_tu_don() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.hang_vc = 'nhattin' and new.ma_van_don is not null then
    insert into vh_vd (ma_van_don, ma_dh, nguon, tao_boi) values (new.ma_van_don, new.ma_dh, 'kho', new.cap_nhat_boi)
    on conflict (ma_van_don) do update set ma_dh = excluded.ma_dh;
    -- đã có trạng thái từ trước (vd webhook về trước khi kho khai) → chép sang đơn
    update vh_don d set vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_luc = v.vc_luc, vc_du_kien = v.vc_du_kien, vc_ls = v.vc_ls,
                        vc_kiem = v.vc_kiem, vc_loi = v.vc_loi
    from vh_vd v where v.ma_van_don = new.ma_van_don and d.ma_dh = new.ma_dh and d.vc_tt_id is null and v.vc_tt_id is not null;
  end if;
  return null;
end $$;
drop trigger if exists vh_vd_tu_don on public.vh_don;
create trigger vh_vd_tu_don after insert or update of hang_vc, ma_van_don on public.vh_don
  for each row execute function public.vh__vd_tu_don();
insert into public.vh_vd (ma_van_don, ma_dh, nguon, tao_boi, tao_luc)
select ma_van_don, ma_dh, 'kho', cap_nhat_boi, cap_nhat_luc from public.vh_don where hang_vc = 'nhattin' and ma_van_don is not null
on conflict (ma_van_don) do nothing;

-- ── Hàm cho Edge vh-api (service_role) — thay bản theo đơn ở supabase-schema-vh-vc.sql ──
drop function if exists public.vh__vc_can_keo_sv(text, int);
drop function if exists public.vh__vc_ghi_sv(text, text, int, text, timestamptz, jsonb, text);
-- Vận đơn cần kéo. p_ma_dh / p_ma_van_don: kéo 1 (nút trên trang, cách lần trước ≥ 1 phút).
-- Lịch: vận đơn chưa xong (chưa giao / chưa hoàn xong / chưa huỷ), tạo trong 45 ngày, kéo lần trước > 50 phút.
create or replace function public.vh__vc_can_keo_sv(p_ma_dh text default null, p_ma_van_don text default null, p_lay int default 300)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('ma_van_don', ma_van_don)), '[]')
  from (select v.ma_van_don from vh_vd v
        where v.hang_vc = 'nhattin'
          and case when p_ma_dh is not null then v.ma_van_don = (select d.ma_van_don from vh_don d where d.ma_dh = upper(trim(p_ma_dh)) and d.hang_vc = 'nhattin')
                                                 and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   when p_ma_van_don is not null then v.ma_van_don = upper(trim(p_ma_van_don))
                                                 and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   else coalesce(v.vc_tt_id, 0) not in (4, 6, 10) and v.tao_luc > now() - interval '45 days'
                        and (v.vc_luc is null or v.vc_luc > now() - interval '30 days')   -- vận đơn cũ đứng im > 30 ngày (nhập từ Excel) thì thôi hỏi
                        and (v.vc_kiem is null or v.vc_kiem < now() - interval '50 minutes') end
        order by v.vc_kiem nulls first limit least(greatest(p_lay, 1), 500)) x
$$;
-- Ghi kết quả 1 vận đơn (API tra hoặc webhook). p_ls / p_du_kien null = giữ cái cũ (webhook không có lịch sử).
-- Đơn Kiot gắn mã này: chép trạng thái + tự chuyển bước (như supabase-schema-vh-vc.sql). Trả { buoc } của đơn gắn kèm.
create or replace function public.vh__vc_ghi_sv(p_ma_van_don text, p_tt_id int, p_tt text, p_du_kien timestamptz, p_ls jsonb, p_loi text,
                                                p_tinh_nhan text default null, p_ngay_lay timestamptz default null, p_ref text default null,
                                                p_luc timestamptz default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v vh_vd; d vh_don; moi text; v_luc timestamptz; v_ten text := 'Nhất Tín (tự động)'; kq text;
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_ma_van_don)) for update;
  if v.ma_van_don is null then return jsonb_build_object('khong_thay', true); end if;
  if p_loi is not null then
    update vh_vd set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don;
    update vh_don set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don and hang_vc = 'nhattin';
    return jsonb_build_object('loi', p_loi);
  end if;
  if p_ls is not null then select max((e ->> 'luc')::timestamptz) into v_luc from jsonb_array_elements(p_ls) e; end if;
  v_luc := coalesce(v_luc, p_luc, v.vc_luc);
  update vh_vd set vc_kiem = now(), vc_loi = null, vc_tt_id = coalesce(p_tt_id, vc_tt_id), vc_tt = coalesce(left(p_tt, 120), vc_tt),
                   vc_du_kien = coalesce(p_du_kien, vc_du_kien), vc_ls = coalesce(p_ls, vc_ls), vc_luc = v_luc,
                   tinh_nhan = coalesce(nullif(left(p_tinh_nhan, 60), ''), tinh_nhan), ngay_lay = coalesce(p_ngay_lay, ngay_lay),
                   ref_code = coalesce(nullif(left(p_ref, 60), ''), ref_code)
  where ma_van_don = v.ma_van_don returning * into v;
  moi := case when v.vc_tt_id = 4 then 'da_giao' when v.vc_tt_id in (9, 10, 16) then 'hoan'
              when v.vc_tt_id in (3, 7, 11, 13, 15) then 'dang_giao' end;
  -- Mã tham chiếu trên vận đơn CỦA SHOP trùng 1 mã DH Kiot → gắn mã DH (chỉ để xem; không đổi bước đơn Kiot).
  -- (vận đơn vào vh_vd đều là của shop: kho khai / dán từ danh sách Nhất Tín của shop / webhook tài khoản shop)
  if v.ma_dh is null and v.ref_code is not null
     and exists (select 1 from kiot_orders where code = upper(v.ref_code) and kiot_da_xoa is null) then
    update vh_vd set ma_dh = upper(v.ref_code) where ma_van_don = v.ma_van_don;
  end if;
  for d in select * from vh_don where ma_van_don = v.ma_van_don and hang_vc = 'nhattin' for update loop
    update vh_don set vc_kiem = now(), vc_loi = null, vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_du_kien = v.vc_du_kien,
                      vc_ls = v.vc_ls, vc_luc = v.vc_luc where ma_dh = d.ma_dh;
    kq := d.buoc;
    -- Chỉ tự chuyển khi đơn đang ở bước vận chuyển (không đè bước người làm đã chốt Đã giao / Hoàn bằng tay).
    if moi is not null and moi <> d.buoc
       and (d.buoc in ('da_gui', 'dang_giao') or (d.buoc in ('hoan', 'da_giao') and d.cap_nhat_boi = v_ten)) then
      update vh_don set buoc = moi, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = d.ma_dh;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
      values (d.ma_dh, moi, d.hang_vc, d.ma_van_don, v.vc_tt, v_ten, 'nhattin', least(coalesce(v.vc_luc, now()), now()));
      kq := moi;
    end if;
  end loop;
  return jsonb_build_object('buoc', kq, 'tt', v.vc_tt,
    'can_ghep', (select ma_dh is null and goi_y_luc is null from vh_vd where ma_van_don = v.ma_van_don));
end $$;
-- Dán mã trên trang: thêm vận đơn chưa có. Trả danh sách mã mới thêm.
create or replace function public.vh__vd_them_sv(p_ds text[], p_nguoi text) returns jsonb
language sql security definer set search_path = public as $$
  with x as (insert into vh_vd (ma_van_don, nguon, tao_boi)
             select distinct upper(trim(m)), 'nhap', left(p_nguoi, 40) from unnest(p_ds) m where trim(m) <> ''
             on conflict (ma_van_don) do nothing returning ma_van_don)
  select coalesce(jsonb_agg(ma_van_don), '[]') from x
$$;
-- Webhook Nhất Tín: vận đơn của tài khoản shop → thêm nếu chưa có; mã tham chiếu trùng 1 mã DH Kiot → gắn mã DH (chỉ để xem, không đổi bước đơn).
create or replace function public.vh__vd_webhook_sv(p_ma_van_don text, p_ref text) returns void
language plpgsql security definer set search_path = public as $$
declare v_ref text := upper(trim(coalesce(p_ref, '')));
begin
  insert into vh_vd (ma_van_don, nguon, tao_boi, ref_code) values (upper(trim(p_ma_van_don)), 'webhook', 'Nhất Tín', nullif(v_ref, ''))
  on conflict (ma_van_don) do update set ref_code = coalesce(vh_vd.ref_code, excluded.ref_code);
  update vh_vd set wh_luc = now(), wh_so = wh_so + 1 where ma_van_don = upper(trim(p_ma_van_don));
  if v_ref <> '' and exists (select 1 from kiot_orders where code = v_ref and kiot_da_xoa is null) then
    update vh_vd set ma_dh = v_ref where ma_van_don = upper(trim(p_ma_van_don)) and ma_dh is null;
  end if;
end $$;
-- Nhập hàng loạt: trong danh sách mã, mã nào đang theo dõi và chưa kiểm trong 1 phút (để Edge hỏi Nhất Tín theo lô).
create or replace function public.vh__vd_loc_sv(p_ds text[]) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(ma_van_don), '[]') from vh_vd
  where ma_van_don = any (select upper(trim(m)) from unnest(p_ds) m) and (vc_kiem is null or vc_kiem < now() - interval '1 minute')
$$;
do $$ declare f text; begin
  foreach f in array array['vh__vd_loc_sv(text[])', 'vh__vc_can_keo_sv(text, text, int)',
    'vh__vc_ghi_sv(text, int, text, timestamptz, jsonb, text, text, timestamptz, text, timestamptz)',
    'vh__vd_them_sv(text[], text)', 'vh__vd_webhook_sv(text, text)', 'vh__vd_tu_don()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- ── Đọc cho trang (mã chung / tài khoản) ──────────────────────────────────────
-- p_nhom: 'dang_xl' (chờ lấy + đang đi + đang giao + sự cố + hãng chưa thấy) · '' tất cả · hoặc 1 nhóm. Mặc định 90 ngày gần nhất; tìm thì bỏ giới hạn ngày.
create or replace function public.vh_vd_ds(p_ma text, p_nhom text default 'dang_xl', p_tim text default '', p_bo int default 0, p_lay int default 50)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); q text := nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), ''); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  with x as (
    select vd.*, vh__vd_nhom(vd.vc_tt_id, vd.vc_loi) nhom, o.customer_name, o.giao_khu_vuc
    from vh_vd vd
    left join lateral (select k.customer_name, k.giao_khu_vuc from kiot_orders k where k.code = vd.ma_dh and k.kiot_da_xoa is null
                       order by k.modified_date desc nulls last limit 1) o on true
    where vd.hang_vc = 'nhattin' and case when q is null then vd.tao_luc > now() - interval '90 days'
               else vd.ma_van_don ilike '%' || q || '%' or vd.ma_dh ilike '%' || q || '%' or vd.ref_code ilike '%' || q || '%' end),
  y as (select * from x where coalesce(p_nhom, '') = ''
                           or (p_nhom = 'dang_xl' and x.nhom in ('cho_lay', 'dang_di', 'dang_giao', 'su_co', 'chua_thay'))
                           or (p_nhom = 'chua_gan' and x.ma_dh is null)   -- vận đơn chưa gắn đơn Kiot (trang Việc kho → Ghép)
                           or x.nhom = p_nhom)
  select jsonb_build_object('vai', v, 'tong', (select count(*) from y),
    'dem', coalesce((select jsonb_object_agg(n, c) from (select x.nhom n, count(*) c from x group by x.nhom) z), '{}'),
    'chua_gan', (select count(*) from x where x.ma_dh is null),
    'dong', coalesce((select jsonb_agg(jsonb_build_object(
        'ma_van_don', p.ma_van_don, 'ma_dh', p.ma_dh, 'ref_code', p.ref_code, 'nguon', p.nguon, 'tao_luc', p.tao_luc, 'tao_boi', p.tao_boi,
        'khach', case when v = 'nv' then p.customer_name else vh__bo_so(p.customer_name) end,
        'tinh_nhan', coalesce(p.tinh_nhan, nullif(split_part(coalesce(p.giao_khu_vuc, ''), ' - ', 1), '')),
        'nhom', p.nhom, 'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien, 'ngay_lay', p.ngay_lay,
        'vc_kiem', p.vc_kiem, 'vc_loi', p.vc_loi, 'moi', p.vc_ls -> -1,
        'goi_y', case when p.ma_dh is null then p.goi_y -> 0 end, 'goi_y_luc', p.goi_y_luc) order by coalesce(p.vc_luc, p.tao_luc) desc)
      from (select * from y order by coalesce(y.vc_luc, y.tao_luc) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $$;
create or replace function public.vh_vd_ct(p_ma text, p_ma_van_don text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); vd vh_vd; o kiot_orders; d vh_don;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into vd from vh_vd where ma_van_don = upper(trim(coalesce(p_ma_van_don, '')));
  if vd.ma_van_don is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  if vd.ma_dh is not null then
    select * into o from kiot_orders where code = vd.ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
    select * into d from vh_don where ma_dh = vd.ma_dh;
  end if;
  return jsonb_build_object('vai', v, 'vd', to_jsonb(vd) - 'vc_ls' || jsonb_build_object(
      'nhom', vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), 'vc_ls', coalesce(vd.vc_ls, '[]'),
      'khach', case when o.id is null then null when v = 'nv' then o.customer_name else vh__bo_so(o.customer_name) end,
      'sale', o.sold_by_name, 'buoc_don', case when o.id is null then null when o.status = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end,
      -- gợi ý ghép (chưa gắn đơn): thêm tên khách (kho: che số), tổng tiền, sale, bước, mã vận đơn cũ
      'goi_y', case when vd.ma_dh is null then (select coalesce(jsonb_agg(g || jsonb_build_object(
          'khach', case when v = 'nv' then k.customer_name else vh__bo_so(k.customer_name) end, 'tong', case when v = 'nv' then round(k.total) end, 'sale', k.sold_by_name,
          'kv', k.giao_khu_vuc, 'buoc', case when k.status = 4 then 'huy' else coalesce(dd.buoc, 'cho_dong') end, 'mvd_cu', dd.ma_van_don) order by n), '[]')
        from jsonb_array_elements(coalesce(vd.goi_y, '[]')) with ordinality t(g, n)
        left join lateral (select * from kiot_orders where code = g ->> 'dh' and kiot_da_xoa is null order by modified_date desc nulls last limit 1) k on true
        left join vh_don dd on dd.ma_dh = g ->> 'dh') end));
end $$;
revoke all on function public.vh_vd_ds(text, text, text, int, int) from public, anon, authenticated;
revoke all on function public.vh_vd_ct(text, text) from public, anon, authenticated;
revoke all on function public.vh__vd_nhom(int, text) from public, anon, authenticated;
grant execute on function public.vh_vd_ds(text, text, text, int, int) to anon, authenticated;
grant execute on function public.vh_vd_ct(text, text) to anon, authenticated;
