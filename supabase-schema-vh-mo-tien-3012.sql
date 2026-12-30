-- 30/12/2026 — Ai làm được bước 06 Đặt vận chuyển thì làm trọn phần tiền của vận đơn (anh Hải: "cho nhân sự được phép xử lý luôn phần này, chứ ai lại unlock 1 phần"):
-- cước thực tế, huỷ vận đơn / phí huỷ hoàn, xác nhận lệch cước, đối soát COD, kết quả lệch COD, và 2 cảnh báo lệch cước / lệch COD.
-- Cùng luật bước 06: đúng nơi giữ hàng, đơn có người phụ trách thì người đó hoặc Quản lý; Kế toán, Quản lý như cũ. Giao vận, BP Sales không có.
-- Chạy SAU mo-quyen-3012. Chạy lại được. Monsieur Claude
create or replace function pg_temp.va(p_ham text, p_dau text, p_cap text[]) returns void language plpgsql as $f$   -- cặp: chữ cũ, chữ mới, số chỗ phải khớp
declare s text := pg_get_functiondef(p_ham::regprocedure); i int;
begin
  if position(p_dau in s) > 0 then return; end if;   -- đã vá
  for i in 1 .. array_length(p_cap, 1) loop
    if (length(s) - length(replace(s, p_cap[i][1], ''))) / length(p_cap[i][1]) <> p_cap[i][3]::int then raise exception 'Vá %: đoạn % không khớp đúng % chỗ', p_ham, i, p_cap[i][3]; end if;
    s := replace(s, p_cap[i][1], p_cap[i][2]);
  end loop;
  execute s;
end $f$;

do $do$ begin
  perform pg_temp.va('vh_viec(text,text,text,jsonb)', $q$vh__can(d, vh__bp_buoc('dat_vc'), 'dat_vc', 'Huỷ vận đơn')$q$, array[
    [$q$cuoc_tt = case when vh__co_bp('kt', 'ql') then vh__so(p_dl ->> 'cuoc_tt') else cuoc_tt end, tra_hang$q$, $q$cuoc_tt = vh__so(p_dl ->> 'cuoc_tt'), tra_hang$q$, '1'],
    [$q$vh__can(d, '{kt}', 'dat_vc', $q$, $q$vh__can(d, vh__bp_buoc('dat_vc'), 'dat_vc', $q$, '4'],
    [$q$vh__can_bp('{kt}', 'Đối soát COD')$q$, $q$vh__can_bp(vh__bp_buoc('dat_vc'), 'Đối soát COD')$q$, '2']]);
  perform pg_temp.va('vh__chan_canh(text,vh_don,text,text,text,text,text)', $q$'lech_cod'$q$, array[
    [$q$if p_canh = 'chua_dat_xe' and bp = '{kt}'$q$, $q$if p_canh in ('chua_dat_xe', 'lech_cuoc', 'lech_cod') and bp = '{kt}'$q$, '1'],
    [$q$when p_canh = 'chua_dat_xe' then 'dat_vc'$q$, $q$when p_canh in ('chua_dat_xe', 'lech_cuoc', 'lech_cod') then 'dat_vc'$q$, '1']]);
end $do$;
