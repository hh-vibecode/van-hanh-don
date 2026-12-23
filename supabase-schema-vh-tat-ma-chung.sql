-- 23/12/2026 — anh: "tắt mã chung đi". Đã xoá dòng vh_ma vai kho (giống nút "Tắt mã chung"). Chạy SAU pa3-3. Bật lại: menu Tài khoản & mã chung. Monsieur Claude
CREATE OR REPLACE FUNCTION public.vh__vai_ip(p_ma text, p_ip text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v text; t vh_tk;
begin
  perform set_config('vh.ten', '', true), set_config('vh.id', '', true), set_config('vh.qt', '', true), set_config('vh.dc', '0', true),
          set_config('vh.vt', '', true), set_config('vh.bp', '', true);
  if coalesce(trim(p_ma), '') = '' then return null; end if;
  -- mã chung đã tắt (vh_ma trống): mã cũ còn nhớ trên máy bị từ chối luôn, KHÔNG tính lượt sai — kẻo tab cũ tự gọi lại làm khoá cả mạng của kho
  if p_ma not like 'tk.%' and not exists (select 1 from vh_ma) then return null; end if;
  if (select count(*) from vh_sai where ip = coalesce(p_ip, '?') and luc > now() - interval '15 minutes') >= 10 then return 'khoa'; end if;
  if p_ma like 'tk.%' then
    select k.* into t from vh_phien p join vh_tk k on k.nick = p.nick
    where p.the_hash = encode(digest(substr(p_ma, 4), 'sha256'), 'hex') and p.het_luc > now() and not k.khoa;
    if t.nick is not null then
      -- 03 – Kho, 04 – Kho + Kế toán (mục II). Kinh doanh vẫn không thấy 03–04 (Thinh Ho 23/12).
      perform set_config('vh.ten', t.ten, true), set_config('vh.id', 'tk:' || t.nick, true), set_config('vh.qt', case when t.vai = 'qt' then '1' else '' end, true),
              set_config('vh.dc', case when t.vai = 'kd' then '0' else '1' end, true), set_config('vh.vt', t.vai, true), set_config('vh.bp', vh__bp_nick(t.nick), true);
      v := case when t.vai = 'kho' then 'kho' else 'nv' end;
    end if;
  else
    select vai into v from vh_ma where ma_hash = encode(digest(lower(trim(p_ma)), 'sha256'), 'hex');
    if v is not null then perform set_config('vh.vt', 'chung', true), set_config('vh.bp', case when v = 'xem' then '' else 'kho' end, true); end if;
  end if;
  if v is null then
    insert into vh_sai (ip) values (coalesce(p_ip, '?'));
    delete from vh_sai where luc < now() - interval '1 day';
    perform pg_sleep(0.4);
  end if;
  return v;
end $function$;
