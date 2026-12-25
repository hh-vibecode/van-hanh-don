-- GÓP Ý THINH HO 25/12/2026 cho luồng cửa hàng tự vận chuyển. Monsieur Claude. Chạy SAU supabase-schema-vh-tu-vc.sql, chạy lại được.
-- 1) Gửi chành xe: thêm "Người gửi hàng" (ct.dong.nguoi_gui khai ở 05, ct.dat_vc.nguoi_gui chốt ở 06–07) → phụ trách việc gửi, lịch giao vận, người bàn giao kiện.
-- 2) Giao trực tiếp, 08: khách trả tiền mặt / chuyển khoản / chưa thanh toán có ngày giờ (ct.thu.luc_tt, hen_ck_gio). Lúc phân công không ghi số cần thu
--    thì người giao tự ghi số tiền (ct.thu.khai = 1): số đó thành số cần thu của vận đơn để Kế toán đối soát như cũ.
-- 3) Giao trực tiếp, 07: người được phân công thuộc Kinh doanh cũng tải được ảnh xuất phát.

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

do $do$ begin
  perform pg_temp.va('vh_tvc_viec(text,text,jsonb)', 'v_khai', array[
    [$q$v_xl text; gc text; v_cu jsonb;$q$, $q$v_xl text; gc text; v_cu jsonb; v_khai boolean := false; v_luc timestamptz; v_gui text;$q$],
    -- 06–07 gửi nhà xe: người gửi hàng
    [$q$x := jsonb_strip_nulls(jsonb_build_object('nha_xe',$q$, $q$v_gui := left(coalesce(nullif(trim(p_dl ->> 'nguoi_gui'), ''), nullif(d.ct #>> '{dong,nguoi_gui}', '')), 60);
    x := jsonb_strip_nulls(jsonb_build_object('nguoi_gui', v_gui, 'nha_xe',$q$],
    [$q$gc := concat_ws(' · ', x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe');$q$, $q$gc := concat_ws(' · ', x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe', 'người gửi: ' || v_gui);$q$],
    [$q$n := vh__giao(v_ma, v_so, v_ten, coalesce(x ->> 'nha_xe'$q$, $q$n := vh__giao(v_ma, v_so, coalesce(v_gui, v_ten), coalesce(x ->> 'nha_xe'$q$],
    [$q$c := jsonb_build_object('nguoi', v_ten, 'xac_nhan', coalesce(x ->> 'nha_xe'$q$, $q$c := jsonb_build_object('nguoi', coalesce(v_gui, v_ten), 'xac_nhan', coalesce(x ->> 'nha_xe'$q$],
    -- 08 kết quả: thanh toán
    [$q$if kq <> 'khong' and v_con > 0 then
      kieu := p_dl ->> 'thu_kieu'; if kieu is null$q$, $q$kieu := nullif(p_dl ->> 'thu_kieu', '');
    -- lúc phân công không ghi số cần thu: số người giao ghi thành số cần thu; giao nhiều lần thì cộng dồn
    if kq <> 'khong' and v_con = 0 and kieu in ('tien_mat', 'ck', 'hen_ck') and (v_cod = 0 or v_cu ->> 'khai' = '1') then
      if exists (select 1 from vh_van_don where ma_van_don = d.ma_van_don and cod_doi_luc is not null) then raise exception 'Kế toán đã đối soát tiền đơn này — báo Kế toán ghi thêm'; end if;
      v_thu := vh__tvc_tien(p_dl ->> 'thuc_thu', 'Số tiền'); if coalesce(v_thu, 0) = 0 then raise exception '%', case kieu when 'hen_ck' then 'Nhập số tiền khách còn phải trả' else 'Nhập số tiền khách trả' end; end if;
      v_khai := true; v_cod := v_cod + v_thu; v_con := v_thu;
      update vh_van_don set cod = v_cod, sua_luc = now(), sua_boi = v_ten where ma_van_don = d.ma_van_don;
      update vh_don set ct = jsonb_set(ct, '{dat_vc,cod}', to_jsonb(v_cod)) where ma_dh = v_ma;
    end if;
    if kq <> 'khong' and (v_con > 0 or (kieu = 'truoc' and v_cod = 0)) then
      v_luc := coalesce(vh__gio(p_dl ->> 'luc_tt'), now()); if kieu in ('tien_mat', 'ck') and v_luc > now() + interval '5 minutes' then raise exception 'Giờ khách trả tiền chưa tới — kiểm lại ngày giờ'; end if;
      if kieu is null$q$],
    [$q$'hen_ck', case when v_con > 0 then vh__ngay(p_dl ->> 'hen_ck') end, 'nguoi', v_ten,$q$, $q$'hen_ck', case when v_con > 0 then vh__ngay(left(p_dl ->> 'hen_ck', 10)) end, 'hen_ck_gio', case when v_con > 0 then vh__gio(p_dl ->> 'hen_ck') end,
        'luc_tt', case when kieu in ('tien_mat', 'ck') then v_luc else vh__gio(v_cu ->> 'luc_tt') end, 'khai', case when v_khai or v_cu ->> 'khai' = '1' then '1' end, 'nguoi', v_ten,$q$],
    [$q$'thu tiền mặt ' || vh__tien(v_thu) when 'ck' then 'khách báo chuyển khoản ' || vh__tien(v_thu) when 'hen_ck' then 'khách hẹn chuyển khoản' end$q$,
     $q$'khách trả tiền mặt ' || vh__tien(v_thu) || ' lúc ' || to_char(v_luc at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM') when 'ck' then 'khách chuyển khoản ' || vh__tien(v_thu) || ' lúc ' || to_char(v_luc at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM')
        when 'hen_ck' then 'khách chưa thanh toán' || coalesce(', hẹn ' || to_char(vh__gio(p_dl ->> 'hen_ck') at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM'), '') end$q$]]);

  perform pg_temp.va('vh_tvc_lich(text,date,date,text,text,text)', 'nguoi_gui', array[
    [$q$nullif(d.ct #>> '{ban_giao,nguoi}', '')) ng$q$, $q$nullif(d.ct #>> '{ban_giao,nguoi}', ''), case when vh__pt(d.ct) = 'nhaxe' then nullif(d.ct #>> '{dong,nguoi_gui}', '') end) ng$q$]]);
  perform pg_temp.va('vh__tinh(vh_don,boolean,text,jsonb)', 'nguoi_gui', array[
    [$q$viec := 'Gửi nhà xe / chành xe'; bp := 'kho';$q$, $q$viec := 'Gửi nhà xe / chành xe'; bp := 'kho'; ng := nullif(d.ct #>> '{dong,nguoi_gui}', '');$q$]]);
  perform pg_temp.va('vh__quyen_tep(text,text,text)', $q$p_gd in ('nhan', 'gui')$q$, array[
    [$q$if p_gd = 'nhan' and (select vh__pt(ct) from vh_don where ma_dh = p_ma_dh) = 'giao' then can := can || '{kho}'; end if;$q$,
     $q$if p_gd in ('nhan', 'gui') and (select vh__pt(ct) from vh_don where ma_dh = p_ma_dh) = 'giao' then can := can || case p_gd when 'nhan' then '{kho}' else '{kd}' end::text[]; end if;$q$]]);
end $do$;
