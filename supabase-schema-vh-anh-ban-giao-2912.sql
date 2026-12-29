-- 29/12/2026 — Đỗ Hoàng: bước 07 Bàn giao vận chuyển bắt buộc có ẢNH mới xác nhận được (trước chỉ hỏi lại, bấm "Vẫn xác nhận" là qua). Video không thay được ảnh.
-- Áp mọi đơn gửi khách đi qua vh_cap_nhat (hãng, nội bộ giao, nhà xe). Giao tiếp kiện còn lại: phải có ảnh chụp sau lần giao trước.
-- KHÔNG áp: phiếu điều chuyển nội bộ (TRF); hãng tự báo đã lấy hàng (vh__vc_ghi_sv). Monsieur Claude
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
  perform pg_temp.va('vh_cap_nhat(text,text,jsonb)', 'chưa có ảnh bàn giao', array[
    [$q$    -- hãng có kết nối đã báo giao xong: giờ khách nhận$q$, $q$    -- 07: bắt buộc có ảnh bàn giao (góp ý 29/12)
    if o.loai <> 'nb' and o.buoc = any (tt[1:6]) and v_buoc = any (tt[7:10]) and not exists (select 1 from vh_tep where ma_dh = v_ma and giai_doan = 'gui' and kieu = 'anh') then
      raise exception 'Đơn % chưa có ảnh bàn giao. Chụp hoặc tải ảnh lên rồi mới xác nhận được', v_ma; end if;
    if o.loai <> 'nb' and o.buoc = any (tt[7:9]) and jsonb_typeof(e -> 'giao') = 'object' and not exists (select 1 from vh_tep where ma_dh = v_ma and giai_doan = 'gui' and kieu = 'anh'
         and luc > coalesce((select max(luc) from vh_giao where ma_dh = v_ma and not huy), '-infinity')) then
      raise exception 'Đơn % chưa có ảnh của lần giao này. Chụp hoặc tải ảnh lên rồi mới xác nhận được', v_ma; end if;
    -- hãng có kết nối đã báo giao xong: giờ khách nhận$q$]]);
end $do$;
