-- 28/12/2026 (chạy SAU supabase-schema-vh-gop-y-2812.sql) — anh: "trừ quản lý, ai việc nào làm đúng phần đấy, không bị overload thông tin. Và thông báo cover được phần họ cần làm kịp lúc để chuyển tới luôn"
-- 1 luật cho cả "Việc của tôi" lẫn thông báo: giao đích danh → chỉ người đó; chưa giao (hoặc mới ghi tên Quản lý) → cả bộ phận ở cơ sở của đơn. Quản lý cơ sở vẫn được báo.
--   + bước 05 chưa phân công, 07: báo nhân viên kho (trước chỉ báo Quản lý) · + bước 03: báo cửa hàng ở ô Bên nhận điều chuyển chuẩn bị hàng · + quá hạn báo cả người đang phải làm
--   − bỏ báo "Theo dõi vận đơn" cho Kế toán (không phải làm gì; hãng gặp sự cố vẫn có cảnh báo) · − người đóng chỉ được báo khi hàng điều chuyển đã về · − người được giao đóng không phải lập phiếu điều chuyển
-- Monsieur Claude

CREATE OR REPLACE FUNCTION public.vh__nguoi_viec(d vh_don, p_bp text, p_khoa text, p_sale text)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with ten as (select unnest(case p_bp
      when 'kt' then array[d.ct #>> '{pt,kt}']
      when 'kd' then array[vh__kd_don(d, p_sale)]
      else array[coalesce(nullif(d.ct #>> '{pt,kho}', ''), d.ct #>> '{nhan,ql}'),
        case when p_khoa in ('ban_giao', 'nhan_hang') then case when d.hang_vc = 'tugiao' then d.ct #>> '{dat_vc,nguoi_giao}' else coalesce(nullif(d.ct #>> '{dat_vc,nguoi_gui}', ''), d.ct #>> '{dong,nguoi_gui}') end
             when p_khoa in ('dc', 'dc_xong') then d.ct #>> '{dc,xu_ly}' else d.ct #>> '{nhan,phan_cong}' end] end) t)
  select coalesce(array_agg(distinct k.ten), '{}') from ten cross join lateral regexp_split_to_table(coalesce(t, ''), '\s*,\s*') x(ten) join vh_tk k on k.ten = x.ten and not k.khoa
  where (p_bp = 'kd' or string_to_array(vh__bp_nick(k.nick), ',') @> array[p_bp]) and k.vai not in ('nv', 'qt') $function$;

-- Đơn đang chờ đúng người này không (dùng khi đã biết là LÀM ĐƯỢC): đã giao đích danh người khác thì không tính là việc của mình
create or replace function vh__dung_nguoi(p_nick text, d vh_don, p_bp text, p_khoa text, p_nguoi text, p_sale text) returns boolean language plpgsql stable security definer set search_path to 'public' as $function$
declare x text[];
begin
  if p_bp = 'kd' then x := vh__tb_nick(p_nguoi); return x = '{}' or p_nick = any (x); end if;   -- 01, 08: người đề xuất, kể cả là Quản lý
  x := vh__nguoi_viec(d, p_bp, p_khoa, p_sale);
  return x = '{}' or exists (select 1 from vh_tk where nick = p_nick and ten = any (x));
end $function$;
revoke all on function vh__dung_nguoi(text, vh_don, text, text, text, text) from public, anon, authenticated;

-- nút việc tiếp theo → phần việc (cùng cách chia với vh__chan)
create or replace function vh__khoa_nut(p_nut text) returns text language sql immutable set search_path to 'public' as $function$
  select case p_nut when 'Tiếp nhận' then 'nhan' when 'Lập phiếu' then 'dc' when 'Hàng về' then 'dc_xong' when 'Đóng hàng' then 'dong' when 'Đặt xe' then 'dat_vc' when 'Bàn giao' then 'ban_giao' when 'Giao tiếp' then 'ban_giao' else 'nhan_hang' end $function$;
revoke all on function vh__khoa_nut(text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.vh__gan_toi(d vh_don, t jsonb, p_cs text, p_sale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me text := vh__tb_toi(); ql boolean := vh__co_bp('ql'); nut text := coalesce(t ->> 'nut', 'Xem'); r text; cs jsonb; viec text;
begin
  if me is null or d.mau then return t; end if;
  if t ->> 'b' not in ('huy', 'khach_nhan', 'hoan') or d.van_de is not null or (t ->> 'b' = 'khach_nhan' and nut = 'Xác nhận') then
    if ql then if nut not in ('Xem', 'Theo dõi') then t := t || '{"toi":true}'; end if;
    else
      viec := case nut when 'Chuẩn bị' then 'phan_cong' when 'Gửi nhà xe' then 'gui' when 'Xuất phát' then 'giao' when 'Kết quả' then 'giao' end;
      r := case when t ->> 'b' = 'huy' or nut in ('Xem', 'Theo dõi') then '' when d.van_de is not null then vh__chan_vd(me, d, p_cs, p_sale) when viec is not null then vh__tvc_duoc(viec, d, coalesce(p_cs, ''))
        else vh__chan(me, d, array[t ->> 'bp'], vh__khoa_nut(nut), p_cs, p_sale) end;
      if r is null then if d.van_de is not null or viec is not null or vh__dung_nguoi(me, d, t ->> 'bp', vh__khoa_nut(nut), t ->> 'nguoi', p_sale) then t := t || '{"toi":true}'; end if; elsif r <> '' and vh__co_bp(coalesce(t ->> 'bp', '')) then t := t || jsonb_build_object('ly_do', r); end if;
    end if;
  end if;
  if jsonb_array_length(coalesce(t -> 'canh', '[]')) > 0 then
    select jsonb_agg(case when ql or vh__chan_canh(me, d, e ->> 'ma', e ->> 'bp', e ->> 'nguoi', p_cs, p_sale) is null then e || '{"lam":true}' else e end order by o) into cs from jsonb_array_elements(t -> 'canh') with ordinality z(e, o);
    t := t || jsonb_build_object('canh', cs);
  end if;
  return t;
end $function$;

CREATE OR REPLACE FUNCTION public.vh__tb_don(p_ma text, p_im boolean DEFAULT false, p_lich boolean DEFAULT false)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d vh_don; m vh_tb_moc; t jsonb; c jsonb := vh__ch(); s vh_canh_so; r record; v_huy boolean; v_sale text; v_cs text; dv text; dk text; ai text := vh__tb_toi(); v_dc text := current_setting('vh.dc', true);
  k text; nut text; b text; bp text; han timestamptz; ten_viec text; nhan text[] := '{}'; giao text[] := '{}'; ng jsonb; nd text; doi boolean; n int := 0; v_ten text; q text[]; lam timestamptz := vh__cong_gio(now(), 0, vh__ch()); cua numeric; con numeric;
begin
  select * into d from vh_don where ma_dh = p_ma; if d.ma_dh is null or d.mau then return 0; end if;
  if d.loai = 'nb' then select x.tt = 4 into v_huy from vh_kiot_chuyen x where x.ma = p_ma; v_sale := d.len_boi; v_cs := d.ct #>> '{nb,tu}';
  else select o.status = 4, o.sold_by_name, o.branch_name into v_huy, v_sale, v_cs from vh__ko() o where o.code = p_ma and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1; end if;
  dv := vh__tb_dv(v_cs);   -- dv = cơ sở bán (Kinh doanh), dk = nơi giữ hàng (Kho): theo người phụ trách kho, chưa có thì cửa hàng tự đóng = cửa hàng, còn lại = kho Shidai
  select n0.don_vi into dk from vh_nhan_su n0 where n0.ten = d.ct #>> '{nhan,ql}' and n0.dang_lam limit 1;
  dk := coalesce(dk, case when d.loai = 'nb' or d.ct #>> '{yc,noi_dong}' = 'cua_hang' then dv else 'Kho Shidai' end);
  insert into vh_tb_moc (ma_dh) values (p_ma) on conflict do nothing;
  if p_lich then select * into m from vh_tb_moc where ma_dh = p_ma for update skip locked; if m.ma_dh is null then return 0; end if;
  else select * into m from vh_tb_moc where ma_dh = p_ma for update; end if;

  perform set_config('vh.dc', '1', true);   -- tính bước thật 03–04, không che theo vai người đang bấm
  t := vh__tinh(d, coalesce(v_huy, false), v_sale, c);
  perform set_config('vh.dc', coalesce(v_dc, ''), true);
  b := t ->> 'b'; nut := t ->> 'nut'; bp := split_part(coalesce(t ->> 'bp', ''), ',', 1); han := (t ->> 'han')::timestamptz;
  k := concat_ws('|', case when b in ('huy', 'khach_nhan', 'hoan') then b end, t ->> 'viec', case when nut = 'Lập phiếu' then 'dc' end, d.van_de ->> 'luc'); doi := k is distinct from m.viec;
  ten_viec := case nut when 'Tiếp nhận' then 'Tiếp nhận đơn' when 'Lập phiếu' then 'Lập phiếu điều chuyển' when 'Hàng về' then 'Theo dõi hàng điều chuyển về' when 'Đặt xe' then 'Đặt vận chuyển' when 'Bàn giao' then 'Bàn giao vận chuyển'
    when 'Giao tiếp' then 'Bàn giao kiện còn lại' when 'Xác nhận' then 'Xác nhận khách đã nhận' when 'Liên hệ khách' then 'Liên hệ khách nhận hàng' when 'Theo dõi' then 'Theo dõi vận đơn' when 'Xử lý' then 'Xử lý sự cố' when 'Đóng hàng' then 'Đóng hàng'
    when 'Chuẩn bị' then 'Chuẩn bị hàng, phân công giao' when 'Xuất phát' then 'Xác nhận xuất phát' when 'Kết quả' then 'Xác nhận kết quả giao hàng' when 'Gửi nhà xe' then 'Gửi nhà xe / chành xe' else t ->> 'viec' end;
  nd := concat_ws(' · ', p_ma, dv, 'Hạn ' || vh__tb_gio(han));

  -- ai phải làm việc đang chờ: người được giao; chưa giao thì cả bộ phận ở cơ sở của đơn
  if (b not in ('huy', 'khach_nhan') or (b = 'khach_nhan' and nut = 'Xác nhận')) and (coalesce(nut, 'Xem') not in ('Xem', 'Theo dõi') or b = 'hoan') then
    v_ten := case when d.van_de is not null then t ->> 'nguoi'
      when nut = 'Đóng hàng' then coalesce(nullif(d.ct #>> '{nhan,phan_cong}', ''), t ->> 'nguoi')
      when nut in ('Bàn giao', 'Giao tiếp') and d.hang_vc = 'tugiao' then coalesce(nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''), t ->> 'nguoi')
      when nut in ('Bàn giao', 'Giao tiếp') then coalesce(nullif(d.ct #>> '{dat_vc,nguoi_gui}', ''), nullif(d.ct #>> '{dong,nguoi_gui}', ''), t ->> 'nguoi')
      else t ->> 'nguoi' end;
    nhan := vh__tb_nick(v_ten);
    if d.van_de is null then nhan := array(select x from unnest(nhan) x where string_to_array(vh__bp_nick(x), ',') && array[coalesce(nullif(bp, ''), 'kho'), 'ql']); end if;
    -- chưa giao ai, hoặc mới có tên Quản lý → báo cả nhân viên bộ phận đó ở cơ sở của đơn (riêng 01, 08 của người đề xuất thì thôi)
    if nhan = '{}' or (d.van_de is null and coalesce(bp, 'kho') <> 'kd' and not exists (select 1 from vh_tk x where x.nick = any (nhan) and x.vai not in ('nv', 'qt'))) then nhan := nhan || vh__tb_bp(coalesce(nullif(bp, ''), 'kho'), case when bp in ('kd', 'kt') then dv else dk end, nut in ('Bàn giao', 'Giao tiếp', 'Xuất phát', 'Kết quả', 'Gửi nhà xe'));
      if d.van_de is null and vh__tu_dong_dx(d, vh__kd_don(d, null), vh__khoa_nut(nut)) then nhan := nhan || vh__tb_nick(vh__kd_don(d, null)); end if;
      if nut = 'Đặt xe' then nhan := nhan || vh__tb_ql(dk); end if; end if;   -- bước 06: Quản lý kho hoặc Kế toán (anh 28/12)
  end if;

  -- phân công: người vừa được thêm vào 1 vai của đơn
  ng := jsonb_strip_nulls(jsonb_build_object('Phụ trách kho', nullif(d.ct #>> '{nhan,ql}', ''), 'Xử lý điều chuyển', nullif(d.ct #>> '{dc,xu_ly}', ''), 'Đóng hàng', case when nut in ('Lập phiếu', 'Hàng về') then null else nullif(d.ct #>> '{nhan,phan_cong}', '') end, 'Đi giao hàng', nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''),
    'Đi gửi hàng', coalesce(nullif(d.ct #>> '{dat_vc,nguoi_gui}', ''), nullif(d.ct #>> '{dong,nguoi_gui}', '')), 'Việc của kho', nullif(d.ct #>> '{pt,kho}', ''), 'Việc của kế toán', nullif(d.ct #>> '{pt,kt}', ''), 'Việc của kinh doanh', nullif(d.ct #>> '{pt,kd}', '')))
    || case when d.van_de is not null and coalesce(d.van_de ->> 'nguoi_xl', '') <> '' then jsonb_build_object('Xử lý sự cố#' || (d.van_de ->> 'luc'), d.van_de ->> 'nguoi_xl') else '{}' end
    || coalesce((select jsonb_object_agg('Xử lý cảnh báo#' || x.id, x.nguoi) from vh_canh_so x where x.ma_dh = p_ma and x.dong_luc is null and x.xl_luc is not null and coalesce(x.nguoi, '') <> ''), '{}');
  if doi then m.lan := m.lan + 1; m.viec_luc := now(); end if;
  if not p_im then
    for r in select w.nick, string_agg(distinct split_part(e.key, '#', 1), ', ') lam from jsonb_each_text(ng) e
        cross join lateral unnest(vh__tb_nick(e.value)) w(nick)
        where not w.nick = any (vh__tb_nick(m.nguoi ->> e.key)) and w.nick is distinct from ai group by w.nick loop
      giao := giao || r.nick;
      n := n + vh__tb_them(array[r.nick], p_ma, 'giao', 'Bạn được giao: ' || r.lam, nd, 'g' || p_ma || ':' || m.lan || ':' || md5(ng::text), m.lan, null, null);
    end loop;
    -- tới lượt bộ phận tiếp theo. Máy tự chuyển bước (hãng báo) ngoài giờ làm → đợi tới giờ làm; người bấm thì gửi ngay
    if doi and nhan <> '{}' then
      n := n + vh__tb_them(array(select x from unnest(nhan) x where x is distinct from ai and not x = any (giao)), p_ma, 'viec', 'Việc mới: ' || ten_viec, nd, 'v' || p_ma || ':' || m.lan, m.lan, null, case when ai is null then lam end);
    end if;
  end if;
  -- bước 03: cửa hàng ở ô Bên nhận điều chuyển chuẩn bị sẵn hàng cho người xử lý qua lấy (báo 1 lần / cửa hàng)
  if not p_im and b = 'dieu_chuyen' and d.van_de is null and coalesce(d.ct #>> '{dc,ben_nhan}', '') <> '' then
    n := n + vh__tb_them(array(select x from unnest(vh__tb_bp('kho', vh__tb_dv(d.ct #>> '{dc,ben_nhan}'), false)) x where x is distinct from ai and not x = any (vh__tb_nick(d.ct #>> '{dc,xu_ly}'))), p_ma, 'viec', 'Chuẩn bị hàng điều chuyển',
      concat_ws(' · ', p_ma, 'Người qua lấy: ' || nullif(d.ct #>> '{dc,xu_ly}', ''), nullif(d.ct #>> '{dc,ma}', '')), 'b' || p_ma || ':' || (d.ct #>> '{dc,ben_nhan}'), m.lan, null, null);
  end if;
  if doi then update vh_tb set xong_luc = now() where ma_dh = p_ma and xong_luc is null and loai in ('giao', 'viec', 'sap') and lan < m.lan; end if;

  -- nhắc trước hạn: việc dài báo trước 30 phút, việc ngắn báo trước 10 / 7 phút (lịch quét 5 phút 1 lần)
  if han > now() and nhan <> '{}' and nut not in ('Xem', 'Theo dõi') and m.sap is distinct from m.lan || ':' || han then
    cua := extract(epoch from han - coalesce(m.viec_luc, now())) / 60; con := extract(epoch from han - now()) / 60;
    if con <= (case when cua >= 60 then 30 when cua >= 20 then 10 else 7 end) then
      m.sap := m.lan || ':' || han;
      if not p_im and now() - m.viec_luc > interval '3 minutes' then n := n + vh__tb_them(nhan, p_ma, 'sap', 'Sắp đến hạn: ' || ten_viec, nd, 's' || p_ma || ':' || m.lan || ':' || extract(epoch from han)::bigint, m.lan, null, null); end if;
    end if;
  end if;
  -- quá hạn / sự cố: mỗi cảnh báo báo 1 lần cho người phụ trách; việc của kho báo thêm quản lý cơ sở đó
  for s in select * from vh_canh_so x where x.ma_dh = p_ma and x.dong_luc is null and x.canh <> 'van_de' and not x.id = any (m.canh) loop
    m.canh := m.canh || s.id;
    if p_im then continue; end if;
    q := vh__tb_nick(s.nguoi);
    if q = '{}' then select coalesce(array_agg(distinct y), '{}') into q from unnest(string_to_array(coalesce(s.bp, 'kho'), ',')) z cross join lateral unnest(vh__tb_bp(z, case when z = 'kd' then dv else dk end, false)) y; end if;
    if s.canh in ('chua_tiep_nhan', 'chua_dong', 'chua_dat_xe', 'chua_xac_nhan') and d.van_de is null then q := q || nhan; end if;   -- quá hạn: báo cả người đang phải làm
    if 'kho' = any (string_to_array(coalesce(s.bp, 'kho'), ',')) or s.canh in ('chua_dat_xe', 'xe_chua_lay') then q := q || vh__tb_ql(dk); end if;
    n := n + vh__tb_them(q, p_ma, 'qua', case s.canh when 'chua_tiep_nhan' then 'Quá hạn: Chưa tiếp nhận đơn' when 'chua_dong' then 'Quá hạn: Chưa đóng xong' when 'chua_dat_xe' then 'Quá hạn: Chưa đặt vận chuyển' when 'xe_chua_lay' then 'Quá hạn: Xe chưa lấy hàng'
        when 'chua_lay' then 'Quá hạn: Hãng chưa ghi nhận lấy hàng' when 'qua_hen' then 'Quá hạn giao hàng' when 'chua_xac_nhan' then 'Quá hạn: Chưa xác nhận với khách' when 'dung_im' then 'Cần xem: Hành trình đứng im' when 'su_co' then 'Cần xử lý: Hãng báo sự cố'
        when 'thieu_kien' then 'Cần xử lý: Lệch số kiện' when 'lech_cuoc' then 'Cần xử lý: Lệch cước' when 'lech_cod' then 'Cần xử lý: Lệch COD' else 'Cần xử lý' end,
      concat_ws(' · ', p_ma, dv, case when s.canh not in ('su_co', 'thieu_kien', 'lech_cuoc', 'lech_cod') then 'Hạn ' || vh__tb_gio(s.han) end), 'q' || s.id, m.lan, s.id, lam);
  end loop;
  if d.van_de is not null and han < now() and m.vd_qua is distinct from han::text then
    m.vd_qua := han::text;
    if not p_im then n := n + vh__tb_them(nhan || vh__tb_ql(dk), p_ma, 'qua', 'Quá hẹn: Xử lý sự cố', nd, 'h' || p_ma || ':' || extract(epoch from han)::bigint, m.lan, null, lam); end if;
  end if;
  update vh_tb x set xong_luc = now() from vh_canh_so y where x.ma_dh = p_ma and x.xong_luc is null and x.canh_id = y.id and y.dong_luc is not null;
  if b in ('huy', 'khach_nhan') and coalesce(nut, '') <> 'Xác nhận' then update vh_tb set xong_luc = now() where ma_dh = p_ma and xong_luc is null and canh_id is null; end if;
  if d.van_de is null then update vh_tb set xong_luc = now() where ma_dh = p_ma and xong_luc is null and loai = 'qua' and canh_id is null; end if;

  update vh_tb_moc set lan = m.lan, viec = k, viec_luc = coalesce(m.viec_luc, now()), nguoi = ng, sap = m.sap, vd_qua = m.vd_qua, canh = m.canh, sua_luc = now() where ma_dh = p_ma;
  return n;
end $function$;

-- thông báo "Theo dõi vận đơn" đang mở: không còn là việc phải làm → coi như xong
update vh_tb set xong_luc = now() where xong_luc is null and loai = 'viec' and tieu_de = 'Việc mới: Theo dõi vận đơn';
