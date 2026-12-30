-- 30/12/2026 — Mở quyền theo VỊ TRÍ, không theo từng người (anh Hải: "vị trí nào tương tự open ra để tránh xử lý từng case 1").
-- Hào: Trang (Admin kho) không đặt vận chuyển được · Lệ: Diệp (bán hàng Chánh Tâm) cũng vậy · Đỗ Hoàng: Cường (giao vận Hiền Thủy) không đóng hàng được.
-- (1) Bước 06 Đặt vận chuyển: thêm nhân viên kho / cửa hàng ở nơi giữ hàng của đơn (trước: Kế toán + Quản lý). Gồm thêm / sửa / thay mã vận đơn, ảnh vận đơn.
--     Người đóng hàng ghi ở bước 02 không khoá bước 06; chỉ người phụ trách đơn (nhan.ql / pt.kho) mới khoá.
-- (2) Bước 05 Đóng hàng: thêm giao vận ở nơi giữ hàng. (3) Cảnh báo trễ của 2 bước này: ai làm được bước thì ghi xử lý được.
-- GIỮ NGUYÊN: đúng cơ sở; đã giao đích danh thì người đó hoặc Quản lý; cước thực tế, huỷ vận đơn, xác nhận lệch cước, đối soát COD = Kế toán + Quản lý. Thông báo đẩy không đổi.
-- Chạy SAU mọi file 29/12. Chạy lại được. Monsieur Claude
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
  perform pg_temp.va('vh__bp_buoc(text)', $q$when 'dat_vc' then '{kho,kt}'$q$, array[
    [$q$when 'da_dat_vc' then '{kt}'$q$, $q$when 'da_dat_vc' then '{kho,kt}'$q$],
    [$q$when 'dat_vc' then '{kt}'$q$, $q$when 'dat_vc' then '{kho,kt}'$q$]]);
  perform pg_temp.va('vh__can(vh_don,text[],text,text,text,text)', 'mo quyen 30/12', array[
    [$q$  if p_khoa = 'dat_vc' and p_bp = '{kt}' and not vh__co_bp('kt', 'ql') then raise exception '%: Đặt vận chuyển là việc của Quản lý kho hoặc Kế toán', d.ma_dh; end if;$q$, $q$  -- mo quyen 30/12: bước 06 mở cho kho / cửa hàng, việc còn để '{kt}' là phần tiền của Kế toán$q$]]);
  perform pg_temp.va('vh__chan(text,vh_don,text[],text,text,text)', $q$('dong', 'ban_giao', 'nhan_hang', 'hoan')$q$, array[
    [$q$p_khoa not in ('ban_giao', 'nhan_hang', 'hoan')$q$, $q$p_khoa not in ('dong', 'ban_giao', 'nhan_hang', 'hoan')$q$],
    [$q$'Giao vận chỉ làm phần bàn giao, đi giao hoặc đơn được phân công'$q$, $q$'Giao vận chỉ làm phần đóng hàng, bàn giao, đi giao hoặc đơn được phân công'$q$]]);
  perform pg_temp.va('vh__nguoi_viec(vh_don,text,text,text)', $q$when p_khoa <> 'dat_vc'$q$, array[
    [$q$             else d.ct #>> '{nhan,phan_cong}' end]$q$, $q$             when p_khoa <> 'dat_vc' then d.ct #>> '{nhan,phan_cong}' end]$q$]]);
  perform pg_temp.va('vh__tu_dong_dx(vh_don,text,text)', $q$'dat_vc'$q$, array[
    [$q$'dong', 'ban_giao')$q$, $q$'dong', 'dat_vc', 'ban_giao')$q$]]);
  perform pg_temp.va('vh__quyen_tep(text,text,text)', $q$when 'dat_vc' then '{kho,kt}'$q$, array[
    [$q$when 'dat_vc' then '{kt}'$q$, $q$when 'dat_vc' then '{kho,kt}'$q$]]);
  perform pg_temp.va('vh__gan_toi(vh_don,jsonb,text,text)', $q$vh__bp_buoc('dat_vc')$q$, array[
    [$q$vh__chan(me, d, array[t ->> 'bp'], $q$, $q$vh__chan(me, d, case when nut = 'Đặt xe' then vh__bp_buoc('dat_vc') else array[t ->> 'bp'] end, $q$]]);
  perform pg_temp.va('vh__chan_canh(text,vh_don,text,text,text,text,text)', $q$'chua_dat_xe'$q$, array[
    [$q$  return vh__chan(p_nick, d, bp, case when$q$, $q$  if p_canh = 'chua_dat_xe' and bp = '{kt}' then bp := vh__bp_buoc('dat_vc'); end if;
  return vh__chan(p_nick, d, bp, case when p_canh = 'chua_dong' then 'dong' when p_canh = 'chua_dat_xe' then 'dat_vc' when$q$]]);
  perform pg_temp.va('vh_cap_nhat(text,text,jsonb)', $q$else vh__bp_buoc('dat_vc') end$q$, array[
    [$q$then '{kho,kt}' else '{kt}' end::text[], case when v_buoc = 'da_gui' then 'ban_giao' else 'dat_vc' end$q$, $q$then '{kho,kt}'::text[] else vh__bp_buoc('dat_vc') end, case when v_buoc = 'da_gui' then 'ban_giao' else 'dat_vc' end$q$]]);
  perform pg_temp.va('vh_viec(text,text,text,jsonb)', $q$vh__can(d, vh__bp_buoc('dat_vc')$q$, array[
    [$q$perform vh__can(d, '{kt}', 'dat_vc', 'Vận đơn và cước');$q$, $q$perform vh__can(d, vh__bp_buoc('dat_vc'), 'dat_vc', 'Vận đơn và cước');$q$],
    [$q$cuoc_tt = vh__so(p_dl ->> 'cuoc_tt'), tra_hang$q$, $q$cuoc_tt = case when vh__co_bp('kt', 'ql') then vh__so(p_dl ->> 'cuoc_tt') else cuoc_tt end, tra_hang$q$]]);
end $do$;
