-- 29/12/2026 — Dùng khi mất mạng (anh: "vẫn cho thao tác, khi kết nối lại thì tự đẩy dữ liệu thay vì nhập lại").
-- App cất bước + ảnh trong máy (IndexedDB), có mạng thì gửi qua đây. Mỗi thao tác 1 mã riêng (vh_gui.id): gửi lại bao nhiêu lần cũng chỉ ghi 1 lần.
-- Đơn đã đổi bước so với lúc bấm → trả xung_dot, KHÔNG ghi đè. Quyền, thứ tự bước, ảnh bắt buộc: vẫn do vh_cap_nhat kiểm. Monsieur Claude
create table if not exists vh_gui (   -- thao tác đã nhận: chống ghi trùng khi máy gửi lại
  id uuid primary key, nick text not null, ma_dh text not null, buoc text, bam_luc timestamptz, gui_luc timestamptz not null default now(), kq jsonb);
create index if not exists vh_gui_luc_idx on vh_gui (gui_luc);
alter table vh_gui enable row level security;
revoke all on vh_gui from anon, authenticated;

-- giờ bấm thật = giờ máy chủ trừ số giây đã chờ (không tin đồng hồ điện thoại); tối đa 7 ngày
create or replace function vh__luc_bam(p_tre numeric) returns timestamptz language sql stable set search_path to 'public' as $$
  select case when coalesce(p_tre, 0) >= 60 then now() - make_interval(secs => least(p_tre, 604800)::float8) else now() end $$;
revoke all on function vh__luc_bam(numeric) from public, anon, authenticated;

create or replace function vh_gui_cho(p_ma text, p_ten text, p_id uuid, p_e jsonb, p_tu text, p_tre numeric default 0) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare v text := vh__vai(p_ma); v_id text; g vh_gui; d vh_don; v_ma text := upper(trim(coalesce(p_e ->> 'ma', ''))); r jsonb; v_luc timestamptz; v_b bigint; v_g bigint; v_nay text;
  dg constant text[] := array['da_gui', 'dang_giao', 'da_giao'];
  ten constant jsonb := '{"cho_dong":"01 Yêu cầu xuất hàng","da_nhan":"02 Đã tiếp nhận","dieu_chuyen":"03 Điều chuyển","da_dieu_chuyen":"04 Đã điều chuyển","da_dong":"05 Đã đóng hàng","da_dat_vc":"06 Đã đặt vận chuyển","da_gui":"07 Đã bàn giao","dang_giao":"07 Đang giao","da_giao":"07 Hãng đã giao","khach_nhan":"08 Khách đã nhận","hoan":"Hoàn hàng"}';
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' or p_id is null or jsonb_typeof(p_e) <> 'object' then raise exception 'Thao tác không hợp lệ'; end if;
  v_id := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
  perform pg_advisory_xact_lock(hashtext('vh_gui' || p_id::text));
  select * into g from vh_gui where id = p_id;
  if g.id is not null then
    if g.nick <> v_id then raise exception 'Thao tác này của tài khoản khác'; end if;
    return g.kq || '{"lap":true}'; end if;
  select * into d from vh_don where ma_dh = v_ma for update;
  if d.ma_dh is null then raise exception 'Không thấy đơn % trong app', v_ma; end if;
  v_nay := vh__che_buoc(d.buoc);
  -- hãng tự báo tiến độ trong lúc máy chờ gửi thì không coi là người khác sửa
  if v_nay is distinct from p_tu and v_nay = any (dg) and p_tu = any (dg) then
    if p_e ->> 'buoc' = p_tu then p_e := p_e || jsonb_build_object('buoc', d.buoc); end if;
  elsif v_nay is distinct from p_tu then
    return jsonb_build_object('xung_dot', true, 'loi', format('Đơn đã ở bước %s%s', coalesce(ten ->> v_nay, v_nay),
      coalesce(' (' || d.cap_nhat_boi || ', ' || to_char(d.cap_nhat_luc at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM') || ')', '')) || '. Mở đơn xem lại rồi bấm Bỏ nếu không cần nữa'); end if;
  select coalesce(max(id), 0) into v_b from vh_buoc; select coalesce(max(id), 0) into v_g from vh_giao;
  r := vh_cap_nhat(p_ma, p_ten, jsonb_build_array(p_e));
  if r ? 'loi' or coalesce((r ->> 'da_ghi')::int, 0) = 0 then return r; end if;
  v_luc := vh__luc_bam(p_tre);
  if v_luc < now() then   -- ghi giờ lúc bấm, không sớm hơn dòng nhật ký trước đó
    v_luc := greatest(v_luc, (select max(luc) + interval '1 second' from vh_buoc where ma_dh = v_ma and id <= v_b)); v_luc := least(v_luc, now());
    update vh_buoc set luc = v_luc, ghi_chu = concat_ws(' · ', ghi_chu, 'Bấm lúc mất mạng, gửi lên ' || to_char(now() at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM')) where ma_dh = v_ma and id > v_b;
    update vh_kien set giao_luc = v_luc where ma_dh = v_ma and giao_id in (select id from vh_giao where ma_dh = v_ma and id > v_g);
    update vh_giao set luc = v_luc where ma_dh = v_ma and id > v_g;
    update vh_kien set nhan_luc = v_luc where ma_dh = v_ma and nhan_luc = now();
    update vh_don set buoc_luc = buoc_luc || jsonb_build_object(buoc, v_luc) where ma_dh = v_ma and buoc is distinct from d.buoc;
    perform vh__giao_tinh(v_ma); perform vh__canh_ghi(v_ma);
  end if;
  insert into vh_gui (id, nick, ma_dh, buoc, bam_luc, kq) values (p_id, v_id, v_ma, p_e ->> 'buoc', v_luc, r);
  delete from vh_gui where gui_luc < now() - interval '60 days';
  return r;
end $f$;
revoke all on function vh_gui_cho(text, text, uuid, jsonb, text, numeric) from public;
grant execute on function vh_gui_cho(text, text, uuid, jsonb, text, numeric) to anon, authenticated, service_role;

-- ảnh / video gửi lại: cùng đường dẫn thì trả lại dòng cũ; ghi giờ chụp
do $do$ declare s text; begin
  if to_regprocedure('vh__them_tep_sv(text,text,text,text,bigint,text,text,double precision,double precision,numeric)') is not null then return; end if;
  s := pg_get_functiondef('vh__them_tep_sv(text,text,text,text,bigint,text,text,double precision,double precision)'::regprocedure);
  s := replace(s, 'p_kinh_do double precision DEFAULT NULL::double precision)', 'p_kinh_do double precision DEFAULT NULL::double precision, p_tre numeric DEFAULT 0)');
  s := replace(s, '  insert into vh_tep (ma_dh, giai_doan, kieu, duong_dan, kich_thuoc, nguoi, nguoi_id, vi_do, kinh_do)', '  select id into v_id from vh_tep where duong_dan = p_duong_dan and ma_dh = v_ma; if v_id is not null then return v_id; end if;' || chr(10) || '  insert into vh_tep (ma_dh, giai_doan, kieu, duong_dan, kich_thuoc, nguoi, nguoi_id, luc, vi_do, kinh_do)');
  s := replace(s, 'p_kich_thuoc, p_nguoi, p_nguoi_id, case', 'p_kich_thuoc, p_nguoi, p_nguoi_id, vh__luc_bam(p_tre), case');
  if (length(s) - length(replace(s, 'p_tre', ''))) <> 10 or position('v_id is not null' in s) = 0 then raise exception 'Vá vh__them_tep_sv không khớp'; end if;
  drop function vh__them_tep_sv(text,text,text,text,bigint,text,text,double precision,double precision);
  execute s;
  revoke all on function vh__them_tep_sv(text,text,text,text,bigint,text,text,double precision,double precision,numeric) from public, anon, authenticated;
  grant execute on function vh__them_tep_sv(text,text,text,text,bigint,text,text,double precision,double precision,numeric) to service_role;
end $do$;
notify pgrst, 'reload schema';
