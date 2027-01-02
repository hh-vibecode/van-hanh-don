-- 02/01/2027 — Nguyễn Tấn Hào (DH003363): bàn giao xong, nhân viên kho được phân công không thêm được ảnh / thông tin ở bước 07.
-- Vì sao: bước 07 chỉ tính người phụ trách ở bước 02 (nhan.ql) hoặc Quản lý; tên ở ô "Bàn giao" và người được phân công ở bước 02 không được tính.
-- Nay làm được TRỌN bước 07 (ảnh, sửa thông tin, giao tiếp kiện còn lại; luật 30/12 "mở thì mở trọn bước"): (1) người có tên ở ô "Bàn giao" của bước 07; (2) người được phân công ở bước 02, từ lúc đơn đã bàn giao.
-- Không đổi người nhận thông báo (vh__nguoi_viec giữ nguyên). Không cần chạy lại Edge. Chạy SAU mo-tien-3012. Chạy lại được. Monsieur Claude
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

-- người kho được phân công ở bước 02, đơn đã bàn giao → làm được bước 07
create or replace function public.vh__anh_gui_pc(p_nick text, d vh_don) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(d.buoc in ('da_gui', 'dang_giao', 'da_giao', 'khach_nhan') and exists (select 1 from vh_tk t where t.nick = p_nick and not t.khoa
    and 'kho' = any (string_to_array(vh__bp_nick(t.nick), ',')) and t.ten = any (regexp_split_to_array(coalesce(d.ct #>> '{nhan,phan_cong}', ''), '\s*,\s*'))), false) $$;
revoke all on function public.vh__anh_gui_pc(text, vh_don) from public, anon, authenticated;

do $do$ begin
  perform pg_temp.va('vh__chan(text,vh_don,text[],text,text,text)', $q${ban_giao,nguoi}$q$, array[
    [$q$  select * into n from vh_nhan_su where ten = me.ten and dang_lam limit 1;$q$,
     $q$  if p_khoa = 'ban_giao' and 'kho' = any (p_bp) and me.ten = any (regexp_split_to_array(coalesce(d.ct #>> '{ban_giao,nguoi}', ''), '\s*,\s*')) then return null; end if;   -- 02/01: có tên ở ô Bàn giao của bước 07
  select * into n from vh_nhan_su where ten = me.ten and dang_lam limit 1;$q$, '1']]);
  perform pg_temp.va('vh__chan(text,vh_don,text[],text,text,text)', 'vh__anh_gui_pc', array[
    [$q$'{ban_giao,nguoi}', ''), '\s*,\s*')) then return null; end if;$q$,
     $q$'{ban_giao,nguoi}', ''), '\s*,\s*')) then return null; end if;
  if p_khoa = 'ban_giao' and 'kho' = any (p_bp) and vh__anh_gui_pc(me.nick, d) then return null; end if;$q$, '1']]);   -- tải ảnh (vh__quyen_tep) đi qua vh__chan nên được theo
  perform pg_temp.va('vh_don_them(text,text)', $q$'anh_gui'$q$, array[
    [$q$'duoc_ly', ly,$q$, $q$'duoc_ly', ly, 'anh_gui', coalesce(ly -> 6 = 'null'::jsonb, false),$q$, '1']]);
end $do$;
