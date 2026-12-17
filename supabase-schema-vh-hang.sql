-- App Vận hành đơn — nối thêm GHN (tra theo mã, như Nhất Tín) + Viettel Post (webhook hãng đẩy sang). Monsieur Claude 17/12/2026
-- Anh 17/12: "có" (làm tự cập nhật trạng thái cho GHN + Viettel Post). Tài khoản: Nhất Tín + GHN = Shidai (công ty), Viettel Post = Hiền Thuỷ.
--
-- Cách làm: vh_vd dùng chung cho mọi hãng có API (hang_vc = 'nhattin' | 'ghn' | 'viettelpost').
-- vc_tt_id GIỮ BỘ MÃ NHẤT TÍN làm mã chung (Edge đổi mã GHN / Viettel Post về bộ này), nên nhóm màu (vh__vd_nhom), cảnh báo
-- (vh__canh_don / vh__canh_vd), chuông, tự chuyển bước đơn chạy y như Nhất Tín:
--   2 chờ lấy · 3 đã lấy · 15 đang vận chuyển · 13 đang giao · 7 không phát được · 11 sự cố · 4 đã giao · 9 đang hoàn · 10 hoàn xong · 6 huỷ.
-- vc_tt = chữ trạng thái của chính hãng; mã gốc của hãng lưu ở nt ->> 'hang_tt'. nt giữ tên khoá kiểu Nhất Tín (receiver_name, cod_amt, weight kg…)
-- để trang dùng chung; KHÔNG lưu SĐT.
-- Hãng tra được (Edge kéo theo lịch mỗi giờ + nút): nhattin, ghn. Viettel Post: không có API tra theo mã → chỉ webhook.

-- ── 1. Ghi trạng thái: theo hãng của vận đơn; thêm p_ls_them = 1 mốc hành trình (webhook Viettel Post) gộp vào vc_ls dưới khoá dòng ──
drop function if exists vh__vc_ghi_sv(text, integer, text, timestamptz, jsonb, text, text, timestamptz, text, timestamptz, jsonb);
create or replace function vh__vc_ghi_sv(p_ma_van_don text, p_tt_id integer, p_tt text, p_du_kien timestamptz, p_ls jsonb, p_loi text,
  p_tinh_nhan text default null, p_ngay_lay timestamptz default null, p_ref text default null, p_luc timestamptz default null,
  p_nt jsonb default null, p_ls_them jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v vh_vd; d vh_don; moi text; v_luc timestamptz; v_ten text; kq text; v_moi_hon boolean := true; v_ls jsonb;
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_ma_van_don)) for update;
  if v.ma_van_don is null then return jsonb_build_object('khong_thay', true); end if;
  v_ten := case v.hang_vc when 'ghn' then 'GHN (tự động)' when 'viettelpost' then 'Viettel Post (tự động)' else 'Nhất Tín (tự động)' end;
  if p_loi is not null then
    update vh_vd set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don;
    update vh_don set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don and hang_vc = v.hang_vc;
    return jsonb_build_object('loi', p_loi);
  end if;
  v_ls := p_ls;
  if p_ls_them is not null and p_ls_them ->> 'luc' is not null then
    -- webhook có thể về lệch thứ tự: mốc cũ hơn mốc đang có thì chỉ thêm vào hành trình, không đổi trạng thái
    v_moi_hon := v.vc_luc is null or (p_ls_them ->> 'luc')::timestamptz >= v.vc_luc;
    select coalesce(jsonb_agg(e order by (e ->> 'luc')::timestamptz), '[]') into v_ls from (
      select distinct on (e ->> 'luc', e ->> 'ma') e
      from jsonb_array_elements(coalesce(v.vc_ls, '[]') || jsonb_build_array(p_ls_them)) e) z;
  end if;
  if v_ls is not null then select max((e ->> 'luc')::timestamptz) into v_luc from jsonb_array_elements(v_ls) e; end if;
  v_luc := coalesce(v_luc, p_luc, v.vc_luc);
  update vh_vd set vc_kiem = now(), vc_loi = null,
                   vc_tt_id = case when v_moi_hon then coalesce(p_tt_id, vc_tt_id) else vc_tt_id end,
                   vc_tt = case when v_moi_hon then coalesce(left(p_tt, 120), vc_tt) else vc_tt end,
                   vc_du_kien = coalesce(p_du_kien, vc_du_kien), vc_ls = coalesce(v_ls, vc_ls), vc_luc = v_luc,
                   tinh_nhan = coalesce(nullif(left(p_tinh_nhan, 60), ''), tinh_nhan),
                   ngay_lay = case when p_ls_them is not null then least(ngay_lay, p_ngay_lay) else coalesce(p_ngay_lay, ngay_lay) end,
                   ref_code = coalesce(nullif(left(p_ref, 60), ''), ref_code),
                   nt = case when p_nt is null then nt when v_moi_hon or nt is null then p_nt else nt end,
                   so_kien = coalesce(case when p_nt ->> 'package_no' ~ '^\d{1,4}$' then (p_nt ->> 'package_no')::int end, so_kien)
  where ma_van_don = v.ma_van_don returning * into v;
  moi := case when v.vc_tt_id = 4 then 'da_giao' when v.vc_tt_id in (9, 10, 16) then 'hoan'
              when v.vc_tt_id in (3, 7, 11, 13, 15) then 'dang_giao' end;
  if v.ma_dh is null and v.ref_code is not null
     and exists (select 1 from kiot_orders where code = upper(v.ref_code) and kiot_da_xoa is null) then
    update vh_vd set ma_dh = upper(v.ref_code) where ma_van_don = v.ma_van_don;
  end if;
  for d in select * from vh_don where ma_van_don = v.ma_van_don and hang_vc = v.hang_vc for update loop
    update vh_don set vc_kiem = now(), vc_loi = null, vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_du_kien = v.vc_du_kien,
                      vc_ls = v.vc_ls, vc_luc = v.vc_luc where ma_dh = d.ma_dh;
    kq := d.buoc;
    if moi is not null and moi <> d.buoc
       and (d.buoc in ('da_dat_vc', 'da_gui', 'dang_giao') or (d.buoc in ('hoan', 'da_giao') and d.cap_nhat_boi = v_ten)) then
      update vh_don set buoc = moi, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = d.ma_dh;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
      values (d.ma_dh, moi, d.hang_vc, d.ma_van_don, v.vc_tt, v_ten, v.hang_vc, least(coalesce(v.vc_luc, now()), now()));
      kq := moi;
    end if;
  end loop;
  return jsonb_build_object('buoc', kq, 'tt', v.vc_tt, 'hang', v.hang_vc,
    'can_ghep', (select ma_dh is null and goi_y_luc is null from vh_vd where ma_van_don = v.ma_van_don));
end $$;
revoke all on function vh__vc_ghi_sv(text, integer, text, timestamptz, jsonb, text, text, timestamptz, text, timestamptz, jsonb, jsonb) from public, anon, authenticated;
grant execute on function vh__vc_ghi_sv(text, integer, text, timestamptz, jsonb, text, text, timestamptz, text, timestamptz, jsonb, jsonb) to service_role;

-- ── 2. Danh sách cần hỏi hãng: Nhất Tín + GHN (Viettel Post không tra được). Trả kèm hãng để Edge gọi đúng API ──
create or replace function vh__vc_can_keo_sv(p_ma_dh text default null, p_ma_van_don text default null, p_lay integer default 300)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('ma_van_don', ma_van_don, 'hang_vc', hang_vc)), '[]')
  from (select v.ma_van_don, v.hang_vc from vh_vd v
        where v.hang_vc in ('nhattin', 'ghn')
          and case when p_ma_dh is not null then v.ma_van_don = (select d.ma_van_don from vh_don d where d.ma_dh = upper(trim(p_ma_dh)) and d.hang_vc = v.hang_vc)
                                                 and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   when p_ma_van_don is not null then v.ma_van_don = upper(trim(p_ma_van_don))
                                                 and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   else coalesce(v.vc_tt_id, 0) not in (4, 6, 10) and v.tao_luc > now() - interval '45 days'
                        and (v.vc_luc is null or v.vc_luc > now() - interval '30 days')   -- vận đơn cũ đứng im > 30 ngày (nhập từ Excel) thì thôi hỏi
                        and (v.vc_kiem is null or v.vc_kiem < now() - interval '50 minutes') end
        order by v.vc_kiem nulls first limit least(greatest(p_lay, 1), 500)) x
$$;
revoke all on function vh__vc_can_keo_sv(text, text, integer) from public, anon, authenticated;
grant execute on function vh__vc_can_keo_sv(text, text, integer) to service_role;

-- ── 3. Kho khai mã của hãng có API → thêm vào theo dõi (vh_vd) đúng hãng ──
create or replace function vh__vd_tu_don() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.hang_vc in ('nhattin', 'ghn', 'viettelpost') and new.ma_van_don is not null then
    insert into vh_vd (ma_van_don, hang_vc, ma_dh, nguon, tao_boi) values (new.ma_van_don, new.hang_vc, new.ma_dh, 'kho', new.cap_nhat_boi)
    on conflict (ma_van_don) do update set ma_dh = excluded.ma_dh;
    -- đã có trạng thái từ trước (vd webhook về trước khi kho khai) → chép sang đơn
    update vh_don d set vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_luc = v.vc_luc, vc_du_kien = v.vc_du_kien, vc_ls = v.vc_ls,
                        vc_kiem = v.vc_kiem, vc_loi = v.vc_loi
    from vh_vd v where v.ma_van_don = new.ma_van_don and v.hang_vc = new.hang_vc and d.ma_dh = new.ma_dh and d.vc_tt_id is null and v.vc_tt_id is not null;
  end if;
  return null;
end $$;

-- ── 4. Webhook: thêm hãng (Nhất Tín cũ gọi không truyền p_hang → 'nhattin') ──
drop function if exists vh__vd_webhook_sv(text, text);
create or replace function vh__vd_webhook_sv(p_ma_van_don text, p_ref text, p_hang text default 'nhattin')
returns void language plpgsql security definer set search_path = public as $$
declare v_ref text := upper(trim(coalesce(p_ref, ''))); v_hang text := coalesce(nullif(p_hang, ''), 'nhattin');
begin
  if v_hang not in ('nhattin', 'ghn', 'viettelpost') then raise exception 'Hãng không hợp lệ'; end if;
  insert into vh_vd (ma_van_don, hang_vc, nguon, tao_boi, ref_code)
  values (upper(trim(p_ma_van_don)), v_hang, 'webhook',
          case v_hang when 'ghn' then 'GHN' when 'viettelpost' then 'Viettel Post' else 'Nhất Tín' end, nullif(v_ref, ''))
  on conflict (ma_van_don) do update set ref_code = coalesce(vh_vd.ref_code, excluded.ref_code);
  update vh_vd set wh_luc = now(), wh_so = wh_so + 1 where ma_van_don = upper(trim(p_ma_van_don));
  if v_ref <> '' and exists (select 1 from kiot_orders where code = v_ref and kiot_da_xoa is null) then
    update vh_vd set ma_dh = v_ref where ma_van_don = upper(trim(p_ma_van_don)) and ma_dh is null;
  end if;
end $$;
revoke all on function vh__vd_webhook_sv(text, text, text) from public, anon, authenticated;
grant execute on function vh__vd_webhook_sv(text, text, text) to service_role;

-- ── 5. Bỏ khoá cứng 'nhattin' ở các hàm đọc (sửa đúng chỗ, báo lỗi nếu không thấy chuỗi cũ) ──
do $$
declare
  sua text[][] := array[
    -- [hàm, chuỗi cũ, chuỗi mới]
    ['vh__loc'::text,  'where v.ma_dh = o.code and v.hang_vc = ''nhattin''', 'where v.ma_dh = o.code'],
    ['vh_bang_ke',     'x.ma_dh = b.ma_dh and x.hang_vc = ''nhattin''', 'x.ma_dh = b.ma_dh'],
    ['vh_don_ct',      'where ma_dh = v_ma and hang_vc = ''nhattin''', 'where ma_dh = v_ma'],
    ['vh_vd_ds',       'where vd.hang_vc = ''nhattin'' and case', 'where case'],
    ['vh_vd_ds',       '''ma_van_don'', p.ma_van_don, ''ma_dh'', p.ma_dh,', '''ma_van_don'', p.ma_van_don, ''hang_vc'', p.hang_vc, ''ma_dh'', p.ma_dh,'],
    ['vh_chuong',      'vd.hang_vc = ''nhattin'' and vd.ma_dh is null', 'vd.ma_dh is null'],
    ['vh__canh_don',   'p_buoc = ''da_gui'' and p_hang = ''nhattin''', 'p_buoc = ''da_gui'' and p_hang in (''nhattin'', ''ghn'', ''viettelpost'')'],
    ['vh__canh_don',   'p_buoc in (''da_gui'',''dang_giao'') and p_hang = ''nhattin''', 'p_buoc in (''da_gui'',''dang_giao'') and p_hang in (''nhattin'', ''ghn'', ''viettelpost'')']
  ];
  i int; f text; dn text;
begin
  for i in 1 .. array_length(sua, 1) loop
    select pg_get_functiondef(p.oid) into f from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = sua[i][1];
    if f is null then raise exception 'Không thấy hàm %', sua[i][1]; end if;
    if position(sua[i][2] in f) = 0 then
      if position(sua[i][3] in f) > 0 then continue; end if;   -- đã sửa ở lần chạy trước
      raise exception 'Hàm % không có chuỗi cần sửa: %', sua[i][1], sua[i][2];
    end if;
    dn := replace(f, sua[i][2], sua[i][3]);
    execute dn;
  end loop;
end $$;

notify pgrst, 'reload schema';
