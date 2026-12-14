-- 09/12/2026 anh chốt: 1 mã chung cho mọi nhân sự (bỏ mã XEM). Mã đặt bằng scripts/dat-ma.js (không ghi mã / băm vào repo).
-- !! 14/12/2026: phần đăng nhập (vh__vai, vh__ten, vh__la_nv, vh_dat_ma) đã thay bằng supabase-schema-vh-tk.sql (tài khoản riêng của app,
-- bỏ tài khoản app MKT). Chạy lại file này thì PHẢI chạy lại supabase-schema-vh-tk.sql ngay sau.
-- Monsieur Claude

create or replace function public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don;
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
    if v_buoc is null or v_buoc not in ('cho_dong','da_dong','da_gui','da_giao','hoan') then
      raise exception 'Bước không hợp lệ: %', coalesce(v_buoc, '(trống)');
    end if;
    if v_ma = '' or not exists (select 1 from kiot_orders where code = v_ma and kiot_da_xoa is null) then
      khong := khong || v_ma; continue;
    end if;
    d := null;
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
    end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
    values (v_ma, v_buoc, d.hang_vc, d.ma_van_don, nullif(trim(e ->> 'ghi_chu'), ''), v_ten, v_id);
    n := n + 1;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
end $$;

create or replace function public.vh_dat_ma(p_vai text, p_ma_moi text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not (vh__qt()) then raise exception 'Chỉ quản trị đổi được mã' using errcode = '42501'; end if;
  if p_vai <> 'kho' then raise exception 'Chỉ còn 1 mã chung'; end if;
  if length(trim(coalesce(p_ma_moi, ''))) < 4 then raise exception 'Mã tối thiểu 4 ký tự'; end if;
  insert into vh_ma (vai, ma_hash, doi_luc, doi_boi) values (p_vai, encode(digest(lower(trim(p_ma_moi)), 'sha256'), 'hex'), now(), vh__ten())
  on conflict (vai) do update set ma_hash = excluded.ma_hash, doi_luc = now(), doi_boi = excluded.doi_boi;
  return (select jsonb_object_agg(vai, jsonb_build_object('doi_luc', doi_luc, 'doi_boi', doi_boi)) from vh_ma);
end $$;
