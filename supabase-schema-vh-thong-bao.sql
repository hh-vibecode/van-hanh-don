-- Thông báo đẩy ra điện thoại (Thinh Ho 28/12/2026: "Yêu cầu kiểm tra chức năng thông báo trên điện thoại"). Chạy SAU pa3-1/2/3, tu-vc, tvc-gop-y. Chạy lại được. Monsieur Claude
-- Nguyên tắc: chỉ gửi đúng người phải xử lý. Có người được giao → chỉ người đó. Chưa giao ai → bộ phận phụ trách ở ĐÚNG CƠ SỞ của đơn. Người vừa bấm thì không nhận.
-- 4 loại: giao (được phân công) · viec (tới lượt mình) · sap (sắp đến hạn) · qua (quá hạn, sự cố) + thu (gửi thử).
-- Nội dung đẩy KHÔNG có tên khách, SĐT, địa chỉ, tiền (hiện trên màn hình khoá).
-- Đường đi: ghi đơn → trigger cuối giao dịch vh__tb_don → vh_tb → pg_net gọi Edge vh-api {viec: tb_gui} → máy của người nhận. Lỗi ở đây KHÔNG BAO GIỜ được làm hỏng việc ghi đơn.

create table if not exists vh_day (   -- máy đã bật nhận thông báo
  id bigint generated always as identity primary key, nick text not null, endpoint text not null unique, p256dh text not null, auth text not null, may text,
  tao_luc timestamptz not null default now(), ok_luc timestamptz, loi int not null default 0, loi_nd text, loi_luc timestamptz);
create index if not exists vh_day_nick on vh_day (nick);
create table if not exists vh_tb (    -- từng thông báo của từng người. unique (nick, khoa) = chống trùng
  id bigint generated always as identity primary key, nick text not null, ma_dh text, loai text not null, tieu_de text not null, nd text, khoa text not null, lan int, canh_id bigint,
  luc timestamptz not null default now(), gui_tu timestamptz not null default now(), nhan_luc timestamptz, nhan_lan int not null default 0, gui_luc timestamptz, so_may int, kq text,
  doc_luc timestamptz, xong_luc timestamptz, unique (nick, khoa));
create index if not exists vh_tb_nick on vh_tb (nick, luc desc);
create index if not exists vh_tb_dh on vh_tb (ma_dh);
create index if not exists vh_tb_cho on vh_tb (gui_tu) where gui_luc is null;
create table if not exists vh_tb_moc (   -- đơn đã báo tới đâu
  ma_dh text primary key, lan int not null default 0, viec text, viec_luc timestamptz, nguoi jsonb not null default '{}', sap text, vd_qua text, canh bigint[] not null default '{}', sua_luc timestamptz not null default now());
do $$ declare t text; begin foreach t in array array['vh_day', 'vh_tb', 'vh_tb_moc'] loop
  execute format('alter table %I enable row level security', t); execute format('revoke all on %I from anon, authenticated', t); end loop; end $$;

create or replace function vh__tb_toi() returns text language sql stable set search_path to 'public' as $$
  select case when current_setting('vh.id', true) like 'tk:%' then substr(current_setting('vh.id', true), 4) end $$;
-- Tên người (danh sách cách nhau dấu phẩy) → tài khoản còn mở
create or replace function vh__tb_nick(p_ten text) returns text[] language sql stable security definer set search_path to 'public' as $$
  select coalesce(array_agg(distinct t.nick), '{}') from vh_tk t where not t.khoa and t.ten = any (regexp_split_to_array(coalesce(p_ten, ''), '\s*,\s*')) $$;
create or replace function vh__tb_dv(p_cs text) returns text language sql immutable as $$
  select case when p_cs ~* 'chánh tâm' then 'Chánh Tâm' when p_cs ~* 'hiền th' then 'Hiền Thủy' else 'Kho Shidai' end $$;
-- Bộ phận ở 1 cơ sở, dùng khi chưa giao ai. Kho: quản lý + nhân viên kho cơ sở đó (giao vận chỉ nhận việc bàn giao). Kế toán: phòng Kế toán. Kinh doanh: Tổng kho = BP Sales, cửa hàng = nhân viên bán hàng ở đó.
create or replace function vh__tb_bp(p_bp text, p_dv text, p_giao boolean) returns text[] language sql stable security definer set search_path to 'public' as $$
  select coalesce(array_agg(distinct t.nick), '{}') from vh_tk t join vh_nhan_su n on n.ten = t.ten and n.dang_lam
  where not t.khoa and case p_bp
    when 'kt' then t.vai = 'kt'
    when 'kd' then case when p_dv = 'Kho Shidai' then t.vai = 'kd' else n.don_vi = p_dv and vh__bp_nick(t.nick) = 'kho,kd' end
    else n.don_vi = p_dv and (t.vai = 'nv' or (t.vai = 'kho' and (p_giao or n.chuc_danh !~* 'giao vận'))) end $$;
create or replace function vh__tb_ql(p_dv text) returns text[] language sql stable security definer set search_path to 'public' as $$
  select coalesce(array_agg(distinct t.nick), '{}') from vh_tk t join vh_nhan_su n on n.ten = t.ten and n.dang_lam where not t.khoa and t.vai = 'nv' and n.don_vi = p_dv $$;
create or replace function vh__tb_gio(t timestamptz) returns text language sql stable as $$ select to_char(t at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM') $$;
create or replace function vh__tb_them(p_nick text[], p_ma text, p_loai text, p_td text, p_nd text, p_khoa text, p_lan int, p_canh bigint, p_tu timestamptz) returns int language sql security definer set search_path to 'public' as $$
  with x as (insert into vh_tb (nick, ma_dh, loai, tieu_de, nd, khoa, lan, canh_id, gui_tu)
    select distinct n, p_ma, p_loai, left(p_td, 90), left(p_nd, 160), p_khoa, p_lan, p_canh, coalesce(p_tu, now()) from unnest(p_nick) n where n is not null on conflict (nick, khoa) do nothing returning 1)
  select count(*)::int from x $$;

-- So đơn với lần báo trước → tạo thông báo cho phần vừa đổi. p_im = chỉ ghi mốc, không báo (lúc cài). p_lich = gọi từ lịch (đơn đang có người ghi thì bỏ qua lượt này).
create or replace function vh__tb_don(p_ma text, p_im boolean default false, p_lich boolean default false) returns int language plpgsql security definer set search_path to 'public' as $$
declare d vh_don; m vh_tb_moc; t jsonb; c jsonb := vh__ch(); s vh_canh_so; r record; v_huy boolean; v_sale text; v_cs text; dv text; dk text; ai text := vh__tb_toi(); v_dc text := current_setting('vh.dc', true);
  k text; nut text; b text; bp text; han timestamptz; ten_viec text; nhan text[] := '{}'; giao text[] := '{}'; ng jsonb; nd text; doi boolean; n int := 0; v_ten text; q text[]; lam timestamptz := vh__cong_gio(now(), 0, vh__ch()); cua numeric; con numeric;
begin
  select * into d from vh_don where ma_dh = p_ma; if d.ma_dh is null or d.mau then return 0; end if;
  if d.loai = 'nb' then select x.tt = 4 into v_huy from vh_kiot_chuyen x where x.ma = p_ma; v_sale := d.len_boi; v_cs := d.ct #>> '{nb,tu}';
  else select o.status = 4, o.sold_by_name, o.branch_name into v_huy, v_sale, v_cs from kiot_orders o where o.code = p_ma and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1; end if;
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
  k := concat_ws('|', case when b in ('huy', 'khach_nhan', 'hoan') then b end, t ->> 'viec', d.van_de ->> 'luc'); doi := k is distinct from m.viec;
  ten_viec := case nut when 'Tiếp nhận' then 'Tiếp nhận đơn' when 'Lập phiếu' then 'Lập phiếu điều chuyển' when 'Hàng về' then 'Theo dõi hàng điều chuyển về' when 'Đặt xe' then 'Đặt vận chuyển' when 'Bàn giao' then 'Bàn giao vận chuyển'
    when 'Giao tiếp' then 'Bàn giao kiện còn lại' when 'Xác nhận' then 'Xác nhận khách đã nhận' when 'Liên hệ khách' then 'Liên hệ khách nhận hàng' when 'Theo dõi' then 'Theo dõi vận đơn' when 'Xử lý' then 'Xử lý sự cố' when 'Đóng hàng' then 'Đóng hàng'
    when 'Chuẩn bị' then 'Chuẩn bị hàng, phân công giao' when 'Xuất phát' then 'Xác nhận xuất phát' when 'Kết quả' then 'Xác nhận kết quả giao hàng' when 'Gửi nhà xe' then 'Gửi nhà xe / chành xe' else t ->> 'viec' end;
  nd := concat_ws(' · ', p_ma, dv, 'Hạn ' || vh__tb_gio(han));

  -- ai phải làm việc đang chờ: người được giao; chưa giao thì cả bộ phận ở cơ sở của đơn
  if b not in ('huy', 'khach_nhan') and (coalesce(nut, 'Xem') <> 'Xem' or b = 'hoan') then
    v_ten := case when d.van_de is not null then t ->> 'nguoi'
      when nut = 'Đóng hàng' then coalesce(nullif(d.ct #>> '{nhan,phan_cong}', ''), t ->> 'nguoi')
      when nut in ('Bàn giao', 'Giao tiếp') and d.hang_vc = 'tugiao' then coalesce(nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''), t ->> 'nguoi')
      when nut in ('Bàn giao', 'Giao tiếp') then coalesce(nullif(d.ct #>> '{dat_vc,nguoi_gui}', ''), nullif(d.ct #>> '{dong,nguoi_gui}', ''), t ->> 'nguoi')
      else t ->> 'nguoi' end;
    nhan := vh__tb_nick(v_ten);
    if nhan = '{}' then nhan := vh__tb_bp(coalesce(nullif(bp, ''), 'kho'), case when bp in ('kd', 'kt') then dv else dk end, nut in ('Bàn giao', 'Giao tiếp', 'Xuất phát', 'Kết quả', 'Gửi nhà xe')); end if;
  end if;

  -- phân công: người vừa được thêm vào 1 vai của đơn
  ng := jsonb_strip_nulls(jsonb_build_object('Phụ trách kho', nullif(d.ct #>> '{nhan,ql}', ''), 'Đóng hàng', nullif(d.ct #>> '{nhan,phan_cong}', ''), 'Đi giao hàng', nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''),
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
    if 'kho' = any (string_to_array(coalesce(s.bp, 'kho'), ',')) then q := q || vh__tb_ql(dk); end if;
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
  if b in ('huy', 'khach_nhan') then update vh_tb set xong_luc = now() where ma_dh = p_ma and xong_luc is null and canh_id is null; end if;
  if d.van_de is null then update vh_tb set xong_luc = now() where ma_dh = p_ma and xong_luc is null and loai = 'qua' and canh_id is null; end if;

  update vh_tb_moc set lan = m.lan, viec = k, viec_luc = coalesce(m.viec_luc, now()), nguoi = ng, sap = m.sap, vd_qua = m.vd_qua, canh = m.canh, sua_luc = now() where ma_dh = p_ma;
  return n;
end $$;

-- Gọi Edge gửi ngay (pg_net chạy sau khi giao dịch ghi xong). Mỗi giao dịch gọi 1 lần.
create or replace function vh__tb_goi() returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if current_setting('vh.tb_goi', true) = '1' then return; end if;
  if not exists (select 1 from vh_tb x where x.gui_luc is null and x.gui_tu <= now() and x.luc > now() - interval '3 days' and x.nhan_lan < 3 and (x.nhan_luc is null or x.nhan_luc < now() - interval '2 minutes')) then return; end if;
  perform set_config('vh.tb_goi', '1', true);
  perform net.http_post(url := 'https://bcrpxfvvjsjpvbksqzls.supabase.co/functions/v1/vh-api', headers := '{"Content-Type":"application/json"}'::jsonb,
    body := jsonb_build_object('viec', 'tb_gui', 'khoa', vh__khoa_cron()), timeout_milliseconds := 30000);
end $$;
create or replace function vh__tb_tg() returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  begin if vh__tb_don(new.ma_dh) > 0 then perform vh__tb_goi(); end if; exception when others then raise warning 'vh__tb_tg %: %', new.ma_dh, sqlerrm; end;
  return null;
end $$;
-- Lịch 5 phút: nhắc trước hạn, quá hạn, gửi phần đang chờ giờ làm, dọn thông báo quá 60 ngày
create or replace function vh__tb_quet() returns int language plpgsql security definer set search_path to 'public' as $$
declare x text; n int := 0;
begin
  for x in select ma_dh from vh_don d where not mau and (buoc not in ('khach_nhan', 'hoan') or van_de is not null or cap_nhat_luc > now() - interval '1 day' or exists (select 1 from vh_canh_so s where s.ma_dh = d.ma_dh and s.dong_luc is null)) loop
    begin n := n + vh__tb_don(x, false, true); exception when others then raise warning 'vh__tb_quet %: %', x, sqlerrm; end;
  end loop;
  delete from vh_tb where luc < now() - interval '60 days';
  perform vh__tb_goi();
  return n;
end $$;

-- ── Edge (service_role): nhận phần cần gửi, ghi kết quả ──
create or replace function vh__tb_lay_sv() returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare r jsonb;
begin
  -- việc đã xong trong lúc chờ (vd chờ tới giờ làm) thì không gửi nữa
  update vh_tb set gui_luc = now(), so_may = 0, kq = 'viec_xong' where gui_luc is null and xong_luc is not null;
  update vh_tb set gui_luc = now(), so_may = 0, kq = 'qua_lau' where gui_luc is null and (luc < now() - interval '3 days' or nhan_lan >= 3) and coalesce(nhan_luc, luc) < now() - interval '2 minutes';
  with a as (update vh_tb x set nhan_luc = now(), nhan_lan = nhan_lan + 1 where x.id in (select id from vh_tb where gui_luc is null and gui_tu <= now() and nhan_lan < 3 and (nhan_luc is null or nhan_luc < now() - interval '2 minutes') order by id limit 60 for update skip locked) returning x.*)
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'ma_dh', a.ma_dh, 'td', a.tieu_de, 'nd', a.nd, 'khoa', a.khoa, 'loai', a.loai,
    'chua', (select count(*) from vh_tb z where z.nick = a.nick and z.doc_luc is null and z.xong_luc is null),
    'may', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'e', y.endpoint, 'p', y.p256dh, 'a', y.auth)) from vh_day y join vh_tk k on k.nick = y.nick and not k.khoa where y.nick = a.nick), '[]'))), '[]') into r from a;
  return r;
end $$;
create or replace function vh__tb_xong_sv(p jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  update vh_tb x set gui_luc = now(), so_may = (e ->> 'duoc')::int, kq = left(e ->> 'kq', 200) from jsonb_array_elements(coalesce(p -> 'tb', '[]')) e where x.id = (e ->> 'id')::bigint;
  update vh_day y set ok_luc = now(), loi = 0, loi_nd = null from jsonb_array_elements_text(coalesce(p -> 'duoc', '[]')) e where y.id = e::bigint;
  update vh_day y set loi = loi + 1, loi_nd = left(e ->> 'nd', 200), loi_luc = now() from jsonb_array_elements(coalesce(p -> 'loi', '[]')) e where y.id = (e ->> 'id')::bigint;
  delete from vh_day y using jsonb_array_elements_text(coalesce(p -> 'chet', '[]')) e where y.id = e::bigint;   -- máy đã gỡ app / tắt thông báo (hãng trả 404, 410)
end $$;

-- ── Trang ──
create or replace function vh_tb(p_ma text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); u text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  u := vh__tb_toi(); if u is null then return jsonb_build_object('dong', '[]'::jsonb, 'chua', 0, 'may', 0); end if;
  return jsonb_build_object('chua', (select count(*) from vh_tb where nick = u and doc_luc is null and xong_luc is null and gui_tu <= now()), 'may', (select count(*) from vh_day where nick = u),
    'dong', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'ma', ma_dh, 'loai', loai, 'td', tieu_de, 'nd', nd, 'luc', gui_tu, 'doc', doc_luc is not null, 'xong', xong_luc is not null) order by gui_tu desc, id desc)
      from (select * from vh_tb where nick = u and gui_tu <= now() and luc > now() - interval '14 days' order by gui_tu desc, id desc limit 60) z), '[]'));
end $$;
create or replace function vh_tb_doc(p_ma text, p_id bigint default null, p_ma_dh text default null, p_het boolean default false) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); u text; n int;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if; u := vh__tb_toi();
  update vh_tb set doc_luc = now() where nick = u and doc_luc is null and gui_tu <= now() and (p_het or id = p_id or ma_dh = p_ma_dh); get diagnostics n = row_count;
  return jsonb_build_object('ok', true, 'so', n);
end $$;
create or replace function vh_day_luu(p_ma text, p_e text, p_p text, p_a text, p_may text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); u text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if; u := vh__tb_toi();
  if u is null then return jsonb_build_object('loi', 'Đăng nhập tài khoản riêng mới nhận được thông báo'); end if;
  if coalesce(p_may, '') not in ('iPhone', 'Android') then return jsonb_build_object('loi', 'Thông báo chỉ dùng trên điện thoại'); end if;   -- anh Hải 28/12
  -- chỉ nhận địa chỉ của Google, Apple, Mozilla, Microsoft (máy chủ sẽ gọi tới địa chỉ này)
  if p_e !~ '^https://(fcm\.googleapis\.com|web\.push\.apple\.com|updates\.push\.services\.mozilla\.com|[a-z0-9-]+\.notify\.windows\.com)/' or length(p_e) > 1000 or p_p !~ '^[A-Za-z0-9_-]{80,100}$' or p_a !~ '^[A-Za-z0-9_-]{16,40}$' then
    return jsonb_build_object('loi', 'Trình duyệt này chưa hỗ trợ thông báo'); end if;
  insert into vh_day (nick, endpoint, p256dh, auth, may) values (u, p_e, p_p, p_a, left(p_may, 60))
    on conflict (endpoint) do update set nick = excluded.nick, p256dh = excluded.p256dh, auth = excluded.auth, may = excluded.may, loi = 0, loi_nd = null;   -- máy đổi người dùng → thông báo theo người mới
  delete from vh_day where nick = u and id not in (select id from vh_day where nick = u order by coalesce(ok_luc, tao_luc) desc limit 6);
  return jsonb_build_object('ok', true);
end $$;
create or replace function vh_day_xoa(p_ma text, p_e text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  delete from vh_day where endpoint = p_e and nick = vh__tb_toi(); return jsonb_build_object('ok', true);
end $$;
create or replace function vh_tb_thu(p_ma text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); u text; n int;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if; u := vh__tb_toi();
  select count(*) into n from vh_day where nick = u; if n = 0 then return jsonb_build_object('loi', 'Chưa có máy nào bật thông báo'); end if;
  if exists (select 1 from vh_tb where nick = u and loai = 'thu' and luc > now() - interval '15 seconds') then return jsonb_build_object('loi', 'Vừa gửi thử rồi, đợi vài giây'); end if;
  perform vh__tb_them(array[u], null, 'thu', 'Thử thông báo', 'Máy này nhận được thông báo của app Vận hành đơn', 't' || extract(epoch from clock_timestamp())::bigint, null, null, null);
  perform vh__tb_goi(); return jsonb_build_object('ok', true, 'may', n);
end $$;
-- Quản lý / Quản trị xem ai đã bật (Thinh Ho: "yêu cầu 100% nhân sự bật quyền nhận thông báo")
create or replace function vh_tb_ai(p_ma text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if not vh__co_bp('ql') then return jsonb_build_object('loi', 'Chỉ Quản lý / Quản trị xem được'); end if;
  return jsonb_build_object('dong', (select jsonb_agg(jsonb_build_object('ten', t.ten, 'dv', n.don_vi, 'vai', t.vai, 'may', (select string_agg(distinct coalesce(y.may, 'Máy khác'), ', ') from vh_day y where y.nick = t.nick), 'ok', (select max(ok_luc) from vh_day y where y.nick = t.nick), 'tt', (select z.tt from vh_day_tt z where z.nick = t.nick)) order by n.thu_tu nulls last, t.ten)
    from vh_tk t left join vh_nhan_su n on n.ten = t.ten and n.dang_lam where not t.khoa));
end $$;

revoke all on function vh__tb_toi(), vh__tb_nick(text), vh__tb_dv(text), vh__tb_bp(text, text, boolean), vh__tb_ql(text), vh__tb_gio(timestamptz), vh__tb_them(text[], text, text, text, text, text, int, bigint, timestamptz), vh__tb_don(text, boolean, boolean), vh__tb_goi(), vh__tb_tg(), vh__tb_quet(), vh__tb_lay_sv(), vh__tb_xong_sv(jsonb) from public, anon, authenticated;
grant execute on function vh__tb_lay_sv(), vh__tb_xong_sv(jsonb) to service_role;
revoke all on function vh_tb(text), vh_tb_doc(text, bigint, text, boolean), vh_day_luu(text, text, text, text, text), vh_day_xoa(text, text), vh_tb_thu(text), vh_tb_ai(text) from public;
grant execute on function vh_tb(text), vh_tb_doc(text, bigint, text, boolean), vh_day_luu(text, text, text, text, text), vh_day_xoa(text, text), vh_tb_thu(text), vh_tb_ai(text) to anon, authenticated;

-- Đơn đang có: ghi mốc, không báo dồn. Chỉ làm cho đơn chưa có mốc nên chạy lại file không mất thông báo.
do $$ declare x text; begin for x in select ma_dh from vh_don d where not mau and not exists (select 1 from vh_tb_moc m where m.ma_dh = d.ma_dh) loop perform vh__tb_don(x, true); end loop; end $$;
drop trigger if exists vh_tb_don on vh_don;
create constraint trigger vh_tb_don after insert or update of buoc, ct, van_de, hang_vc, kien_giao, giao_du_luc on vh_don deferrable initially deferred for each row execute function vh__tb_tg();
drop trigger if exists vh_tb_canh on vh_canh_so;
create constraint trigger vh_tb_canh after update of nguoi, xl_luc on vh_canh_so deferrable initially deferred for each row execute function vh__tb_tg();
select cron.schedule('vh-tb-quet', '1-59/5 * * * *', 'select public.vh__tb_quet()');   -- cả ngày; ngoài giờ làm thì "quá hạn" tự đợi tới giờ làm

-- Máy chưa bật được: ghi lại vì sao (mở bằng Safari, đã chặn, lỗi gì) để Quản lý xem ở "Ai đã bật" và để dò lỗi. Mỗi tài khoản giữ lần cuối.
create table if not exists vh_day_tt (nick text primary key, tt text not null, may text, nd text, luc timestamptz not null default now());
alter table vh_day_tt enable row level security; revoke all on vh_day_tt from anon, authenticated;
create or replace function vh_day_bao(p_ma text, p_tt text, p_may text, p_nd text default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); u text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if; u := vh__tb_toi(); if u is null then return jsonb_build_object('ok', false); end if;
  if p_tt not in ('chua', 'chan', 'cai', 'khong', 'loi', 'bat', 'sau') then return jsonb_build_object('ok', false); end if;
  insert into vh_day_tt (nick, tt, may, nd) values (u, p_tt, left(p_may, 20), left(p_nd, 200)) on conflict (nick) do update set tt = excluded.tt, may = excluded.may, nd = excluded.nd, luc = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function vh_day_bao(text, text, text, text) from public; grant execute on function vh_day_bao(text, text, text, text) to anon, authenticated;
