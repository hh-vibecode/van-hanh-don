-- 29/12/2026 — Nguyễn Tấn Hào: đơn KHO đóng, xe nhà đi gửi nhà xe / chành xe (DH003341).
-- Bước 07 đổi ô theo hãng chọn ở bước 06 (anh chốt 29/12): chọn Nhà xe / chành xe → bước 07 ghi Nhà xe, SĐT nhà xe, Cước vận chuyển, Giờ dự kiến nhận hàng, không hỏi bưu cục.
-- Bước 06 giữ nguyên thứ tự (đóng → 06 → 07). Luồng cửa hàng tự gửi nhà xe (vh__pt, vh_tvc_viec) giữ nguyên.
-- Monsieur Claude
create or replace function pg_temp.va(p_ham text, p_dau text, p_cap text[]) returns void language plpgsql as $f$
declare s text := pg_get_functiondef(p_ham::regprocedure); i int;
begin
  if position(p_dau in s) > 0 then return; end if;   -- đã vá
  for i in 1 .. array_length(p_cap, 1) loop
    if (length(s) - length(replace(s, p_cap[i][1], ''))) / length(p_cap[i][1]) <> 1 then raise exception 'Vá %: đoạn % không khớp đúng 1 chỗ', p_ham, i; end if;
    s := replace(s, p_cap[i][1], p_cap[i][2]);
  end loop;
  execute s;
end $f$;

create or replace function vh__nx(d vh_don) returns boolean language sql immutable set search_path to 'public' as $$
  select coalesce(d.loai <> 'nb' and vh__pt(d.ct) is null and d.hang_vc = 'nhaxe' and d.buoc not in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong'), false) $$;
revoke all on function vh__nx(vh_don) from public, anon, authenticated;

do $do$ begin
  perform pg_temp.va('vh_cap_nhat(text,text,jsonb)', 'vh__nx(', array[
    [$q$    -- sự cố: đóng / ghi đè sự cố đang mở$q$, $q$    -- gửi nhà xe (kho đóng): bước 07 ghi luôn nhà xe, SĐT, cước, giờ dự kiến nhận; cất vào dat_vc để vận đơn, lịch giao, báo cáo đọc chung với luồng cửa hàng
    if vh__nx(o) then
      if v_ct -> 'ban_giao' ? 'nha_xe' then
        if coalesce(v_ct #>> '{ban_giao,sdt_xe}', '') <> '' and v_ct #>> '{ban_giao,sdt_xe}' !~ '^[0-9 +.()-]{8,20}$' then raise exception 'Số điện thoại nhà xe không hợp lệ'; end if;
        if coalesce(v_ct #>> '{ban_giao,du_kien_nhan}', '') <> '' and vh__gio(v_ct #>> '{ban_giao,du_kien_nhan}') is null then raise exception 'Giờ dự kiến nhận hàng không hợp lệ'; end if;
        v_ct := v_ct || jsonb_build_object('dat_vc', (coalesce(o.ct -> 'dat_vc', '{}') - array['nha_xe', 'sdt_xe', 'cuoc', 'du_kien_nhan']) || jsonb_strip_nulls(jsonb_build_object(
          'nha_xe', left(nullif(trim(v_ct #>> '{ban_giao,nha_xe}'), ''), 100), 'sdt_xe', nullif(trim(v_ct #>> '{ban_giao,sdt_xe}'), ''), 'cuoc', vh__tvc_tien(v_ct #>> '{ban_giao,cuoc}', 'Cước vận chuyển'), 'du_kien_nhan', nullif(v_ct #>> '{ban_giao,du_kien_nhan}', ''),
          'tra_cuoc', coalesce(nullif(v_ct #>> '{ban_giao,tra_cuoc}', ''), nullif(o.ct #>> '{dat_vc,tra_cuoc}', ''), nullif(o.ct #>> '{yc,tra_cuoc}', '')))));
        if v_ct #>> '{dat_vc,tra_cuoc}' = 'shop' and v_ct #> '{dat_vc,cuoc}' is null then raise exception 'Cửa hàng trả cước: nhập số tiền cước vận chuyển'; end if;
        v_ct := jsonb_set(v_ct, '{ban_giao}', (v_ct -> 'ban_giao') - array['nha_xe', 'sdt_xe', 'cuoc', 'du_kien_nhan', 'tra_cuoc']);
      end if;
      if v_ct ? 'dat_vc' and not coalesce(v_ct -> 'ban_giao' ? 'nha_xe', false) and coalesce(e ->> 'hang_vc', 'nhaxe') = 'nhaxe' then   -- sửa bước 06 sau khi đã gửi: giữ phần nhà xe ghi ở bước 07
        v_ct := jsonb_set(v_ct, '{dat_vc}', coalesce((select jsonb_object_agg(z.key, z.value) from jsonb_each(o.ct -> 'dat_vc') z where z.key in ('nha_xe', 'sdt_xe', 'cuoc', 'du_kien_nhan')), '{}') || (v_ct -> 'dat_vc')); end if;
    end if;
    -- sự cố: đóng / ghi đè sự cố đang mở$q$]]);
  perform pg_temp.va('vh__tinh(vh_don,boolean,text,jsonb)', 'vh__nx(', array[
    [$q$    when b = 'da_dong' then viec := 'Đặt vận chuyển';$q$, $q$    when b = 'da_dat_vc' and vh__nx(d) then viec := 'Gửi nhà xe / chành xe'; bp := 'kho'; v_han := h_lay; nut := 'Gửi nhà xe';
    when b = 'da_dong' then viec := 'Đặt vận chuyển';$q$]]);
end $do$;
do $do$ begin
  perform pg_temp.va('vh_lich(text,date,date,text,text)', '''nx''', array[[$q$'noi_dong', p.ct -> 'yc' ->> 'noi_dong',$q$, $q$'noi_dong', p.ct -> 'yc' ->> 'noi_dong', 'nx', case when p.hang_vc = 'nhaxe' then true end,$q$]]);
end $do$;
