-- PHƯƠNG ÁN 3 (PDF "SHIDAI-IT-PA3", 23/12/2026) — phần 1/3: bảng, trigger, hàm nền. Monsieur Claude. Chạy lại được.
-- Ngày tạo đơn giữ rule cũ (anh Hải): = vh_don.len_luc (lúc đề xuất vào app), KHÔNG phải ngày tạo trên Kiot.
-- vh_kien (mã kiện) · vh_kien_vd (kiện ↔ vận đơn, có lịch sử thay) · vh_van_don (cước / COD từng vận đơn) · vh_giao (từng lần bàn giao)
-- vh_canh_so (sổ cảnh báo) · vh_so_sua (giá trị cũ → mới) · vh_cau_hinh (mốc cảnh báo, giờ làm việc) · vh_bc_ghi (ghi chú + chốt báo cáo cuối ngày).

-- Sao lưu trước khi đổi (mục XII.05): chỉ tạo 1 lần.
do $$ begin
  if to_regclass('public.vh_don_bk_1223') is null then create table vh_don_bk_1223 as select * from vh_don; end if;
  if to_regclass('public.vh_buoc_bk_1223') is null then create table vh_buoc_bk_1223 as select * from vh_buoc; end if;
  if to_regclass('public.vh_vd_bk_1223') is null then create table vh_vd_bk_1223 as select * from vh_vd; end if;
end $$;

alter table vh_don add column if not exists buoc_luc jsonb not null default '{}',   -- {bước: lúc vào bước}
  add column if not exists dau_giao_luc timestamptz, add column if not exists giao_du_luc timestamptz,   -- lần bàn giao đầu / bàn giao đủ kiện
  add column if not exists kien_giao int not null default 0, add column if not exists kien_nhan int not null default 0,
  add column if not exists huy_luc timestamptz;
create index if not exists vh_don_len on vh_don (len_luc desc);

create table if not exists vh_van_don (
  ma_van_don text primary key, ma_dh text not null, hang_vc text, hieu_luc boolean not null default true,
  thay_bang text, ly_do text, ngung_luc timestamptz,
  cuoc_dat numeric, cuoc_tt numeric, tra_hang text check (tra_hang in ('khach', 'shop')), chiu_phi text check (chiu_phi in ('khach', 'shop', 'hang')),
  cuoc_kq text, cuoc_kq_boi text, cuoc_kq_luc timestamptz, cuoc_kq_cho numeric,   -- kết quả kiểm lệch cước; cuoc_kq_cho = mức lệch đã xác nhận
  phi_huy numeric, phi_hoan numeric, chung_tu text,
  cod numeric, cod_thu numeric, cod_khau_tru numeric, cod_nhan numeric, cod_gd text, cod_doi_luc timestamptz, cod_doi_boi text,
  cod_kq text, cod_kq_luc timestamptz, cod_kq_boi text, cod_kq_cho numeric, cod_xl_nguoi text, cod_xl_han timestamptz,
  tao_luc timestamptz not null default now(), tao_boi text, sua_luc timestamptz, sua_boi text);
create index if not exists vh_van_don_dh on vh_van_don (ma_dh);
create table if not exists vh_kien (
  ma_kien text primary key, ma_dh text not null references vh_don (ma_dh) on delete cascade, so int not null, kg numeric, kt text,
  giao_id bigint, giao_luc timestamptz, nhan_luc timestamptz, nhan_tt text, nhan_boi text, tao_luc timestamptz not null default now(), unique (ma_dh, so));
create table if not exists vh_kien_vd (
  id bigint generated always as identity primary key, ma_kien text not null references vh_kien (ma_kien) on delete cascade, ma_van_don text not null,
  tu_luc timestamptz not null default now(), den_luc timestamptz, ly_do text, nguoi text);
create unique index if not exists vh_kien_vd_1 on vh_kien_vd (ma_kien) where den_luc is null;   -- 1 kiện chỉ thuộc 1 vận đơn đang hiệu lực
create index if not exists vh_kien_vd_mvd on vh_kien_vd (ma_van_don);
create table if not exists vh_giao (
  id bigint generated always as identity primary key, ma_dh text not null references vh_don (ma_dh) on delete cascade, luc timestamptz not null default now(),
  so int not null, kien int[] not null default '{}', nguoi text, xac_nhan text, ghi_boi text, ghi_id text, huy boolean not null default false);
create index if not exists vh_giao_dh on vh_giao (ma_dh); create index if not exists vh_giao_luc on vh_giao (luc);
create table if not exists vh_canh_so (
  id bigint generated always as identity primary key, ma_dh text not null, canh text not null, khoa text not null default '', muc text, bp text, nguoi text,
  han timestamptz, mo_luc timestamptz not null default now(), dong_luc timestamptz, tre_phut int, nguyen_nhan text, hen_luc timestamptz, ket_qua text,
  bo_qua boolean not null default false, xl_boi text, xl_luc timestamptz);
create unique index if not exists vh_canh_so_mo on vh_canh_so (ma_dh, canh, khoa) where dong_luc is null;
create index if not exists vh_canh_so_luc on vh_canh_so (mo_luc);
create table if not exists vh_so_sua (
  id bigint generated always as identity primary key, bang text not null, khoa text not null, ma_dh text, viec text not null, cu jsonb, moi jsonb,
  nguoi text, nguoi_id text, luc timestamptz not null default now());
create index if not exists vh_so_sua_dh on vh_so_sua (ma_dh, luc desc);
create table if not exists vh_cau_hinh (k text primary key, v jsonb not null, sua_luc timestamptz not null default now(), sua_boi text);
create table if not exists vh_bc_ghi (ngay date not null, cs text not null default '', ghi jsonb not null default '{}', chot jsonb, chot_luc timestamptz, chot_boi text,
  sua_luc timestamptz not null default now(), sua_boi text, primary key (ngay, cs));
do $$ declare t text; begin
  foreach t in array array['vh_van_don','vh_kien','vh_kien_vd','vh_giao','vh_canh_so','vh_so_sua','vh_cau_hinh','vh_bc_ghi','vh_don_bk_1223','vh_buoc_bk_1223','vh_vd_bk_1223'] loop
    execute format('alter table %I enable row level security', t); execute format('revoke all on %I from anon, authenticated', t);
  end loop; end $$;

-- ── Quyền theo vai (mục II, XI): vh.vt = vai thật, vh.bp = các bộ phận được làm. Quản lý / Quản trị = mọi bộ phận.
-- Nhân sự bán hàng / SO / chăm sóc khách giữ vai Kho (cửa hàng) được làm thêm phần Kinh doanh. Mã chung = Kho, không thấy 03–04 (không biết ai đang dùng).
create or replace function vh__bp_nick(p_nick text) returns text language sql stable security definer set search_path to 'public' as $$
  select case t.vai when 'qt' then 'kd,kho,kt,ql' when 'nv' then 'kd,kho,kt,ql' else t.vai || case when t.vai <> 'kd' and exists (
    select 1 from vh_nhan_su n where n.dang_lam and n.ten = t.ten and n.chuc_danh ~* '(bán hàng|nhân viên so|chăm sóc khách)') then ',kd' else '' end end
  from vh_tk t where t.nick = p_nick and not t.khoa $$;
create or replace function vh__co_bp(variadic p text[]) returns boolean language sql stable set search_path to 'public' as $$
  select string_to_array(coalesce(current_setting('vh.bp', true), ''), ',') && p $$;
create or replace function vh__bp_id(p_id text) returns text language sql stable security definer set search_path to 'public' as $$
  select case when p_id like 'tk:%' then coalesce(vh__bp_nick(substr(p_id, 4)), '') when p_id = 'kho' then 'kho' else '' end $$;
create or replace function vh__ten_bp(p text) returns text language sql immutable as $$
  select case p when 'kd' then 'Kinh doanh' when 'kho' then 'Kho' when 'kt' then 'Kế toán' when 'ql' then 'Quản lý' else p end $$;

CREATE OR REPLACE FUNCTION public.vh__vai_ip(p_ma text, p_ip text) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions' AS $function$
declare v text; t vh_tk;
begin
  perform set_config('vh.ten', '', true), set_config('vh.id', '', true), set_config('vh.qt', '', true), set_config('vh.dc', '0', true),
          set_config('vh.vt', '', true), set_config('vh.bp', '', true);
  if coalesce(trim(p_ma), '') = '' then return null; end if;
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

-- ── Cấu hình (mục VI): mốc phút + giờ làm việc. Quản trị sửa ở menu Cấu hình cảnh báo; chưa sửa thì dùng mặc định này.
create or replace function vh__ch() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('chua_tiep_nhan', 15, 'chua_dong', 0, 'chua_dat_xe', 30, 'xe_chua_lay', 120, 'hang_chua_nhan', 240, 'dung_im', 1440, 'qua_hen', 0, 'chua_xac_nhan', 1440,
    'thu', jsonb_build_array(1, 2, 3, 4, 5, 6), 'tu', '08:00', 'den', '17:30', 'nghi_tu', '12:00', 'nghi_den', '13:30', 'ngay_nghi', '[]'::jsonb, 'tat', '[]'::jsonb)
    || coalesce((select v from vh_cau_hinh where k = 'canh'), '{}') $$;
-- Cộng p_phut phút LÀM VIỆC (bỏ giờ nghỉ trưa, ngoài giờ, ngày nghỉ).
create or replace function vh__cong_gio(t timestamptz, p_phut int, c jsonb) returns timestamptz language plpgsql stable set search_path to 'public' as $$
declare l timestamp := t at time zone 'Asia/Ho_Chi_Minh'; con interval := make_interval(mins => p_phut); d date; s timestamp; e timestamp; i int; j int;
begin
  if t is null then return null; end if;
  for i in 0..45 loop
    d := l::date + i;
    if c -> 'thu' @> to_jsonb(extract(isodow from d)::int) and not c -> 'ngay_nghi' @> to_jsonb(d::text) then
      for j in 1..2 loop
        s := greatest(d + (c ->> case j when 1 then 'tu' else 'nghi_den' end)::time, l); e := d + (c ->> case j when 1 then 'nghi_tu' else 'den' end)::time;
        if e > s then if e - s >= con then return (s + con) at time zone 'Asia/Ho_Chi_Minh'; end if; con := con - (e - s); end if;
      end loop;
    end if;
  end loop;
  return t + make_interval(mins => p_phut);
end $$;

-- ── Kiện, vận đơn, bàn giao ──
create or replace function vh__giao_tinh(p_ma_dh text) returns void language sql security definer set search_path to 'public' as $$
  update vh_don d set kien_giao = case when k.n > 0 then k.giao else coalesce(g.so, 0) end, kien_nhan = k.nhan,
    dau_giao_luc = g.dau, giao_du_luc = case when k.n > 0 then case when k.giao = k.n then k.cuoi end else g.cuoi end
  from (select count(*)::int n, count(giao_luc)::int giao, count(*) filter (where nhan_luc is not null and nhan_tt = 'du')::int nhan, max(giao_luc) cuoi from vh_kien where ma_dh = p_ma_dh) k,
       (select sum(so)::int so, min(luc) dau, max(luc) cuoi from vh_giao where ma_dh = p_ma_dh and not huy) g
  where d.ma_dh = p_ma_dh $$;

create or replace function vh__gan_kien(p_mvd text, p_kien text[], p_ten text, p_ly_do text) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  update vh_kien_vd set den_luc = now(), ly_do = p_ly_do where ma_kien = any (p_kien) and den_luc is null and ma_van_don <> p_mvd;
  insert into vh_kien_vd (ma_kien, ma_van_don, nguoi) select k, p_mvd, p_ten from unnest(p_kien) k
  where not exists (select 1 from vh_kien_vd x where x.ma_kien = k and x.den_luc is null);
end $$;

-- Sinh mã kiện theo tổng số kiện (DH003222-K01…): mã giữ nguyên khi đổi hãng. Chỉ có 1 vận đơn hiệu lực thì kiện tự thuộc vận đơn đó.
create or replace function vh__kien_dong_bo(p_ma_dh text) returns void language plpgsql security definer set search_path to 'public' as $$
declare d vh_don; v_mvd text;
begin
  select * into d from vh_don where ma_dh = p_ma_dh;
  if coalesce(d.so_kien, 0) > 0 then
    if exists (select 1 from vh_kien where ma_dh = p_ma_dh and so > d.so_kien and giao_luc is not null) then
      raise exception 'Đơn % đã bàn giao kiện số lớn hơn % — không giảm tổng số kiện được', p_ma_dh, d.so_kien; end if;
    delete from vh_kien where ma_dh = p_ma_dh and so > d.so_kien;
    insert into vh_kien (ma_kien, ma_dh, so) select p_ma_dh || '-K' || lpad(i::text, 2, '0'), p_ma_dh, i from generate_series(1, d.so_kien) i on conflict do nothing;
    if jsonb_typeof(d.ct #> '{dong,kich_thuoc}') = 'array' then
      update vh_kien k set kg = z.kg, kt = z.kt from (
        select row_number() over (order by n, i) so, vh__so(e ->> 'kg') kg, concat_ws('×', e ->> 'd', e ->> 'r', e ->> 'c') kt
        from jsonb_array_elements(d.ct #> '{dong,kich_thuoc}') with ordinality t(e, n), generate_series(1, greatest(1, coalesce(vh__so(e ->> 'sl'), 1))::int) i) z
      where k.ma_dh = p_ma_dh and k.so = z.so;
    end if;
  end if;
  select case when count(*) = 1 then min(ma_van_don) end into v_mvd from vh_van_don where ma_dh = p_ma_dh and hieu_luc;
  if v_mvd is not null then
    perform vh__gan_kien(v_mvd, array(select ma_kien from vh_kien k where ma_dh = p_ma_dh and not exists (select 1 from vh_kien_vd x where x.ma_kien = k.ma_kien and x.den_luc is null)), 'tự gán', null);
  end if;
  perform vh__giao_tinh(p_ma_dh);
end $$;

create or replace function vh__giao(p_ma_dh text, p_so int[], p_nguoi text, p_xn text, p_ten text, p_id text, p_luc timestamptz default now()) returns int language plpgsql security definer set search_path to 'public' as $$
declare v_id bigint; v_ds int[]; v_co boolean;
begin
  select count(*) > 0, array_agg(so order by so) filter (where giao_luc is null and (p_so is null or so = any (p_so))) into v_co, v_ds from vh_kien where ma_dh = p_ma_dh;
  if v_co and v_ds is null then return 0; end if;
  if not v_co and exists (select 1 from vh_giao where ma_dh = p_ma_dh and not huy) then return 0; end if;
  insert into vh_giao (ma_dh, luc, so, kien, nguoi, xac_nhan, ghi_boi, ghi_id)
  values (p_ma_dh, least(p_luc, now()), case when v_co then cardinality(v_ds) else coalesce((select sum(so_kien)::int from vh_vd where ma_dh = p_ma_dh), (select so_kien from vh_don where ma_dh = p_ma_dh), 0) end,
          coalesce(v_ds, '{}'), nullif(p_nguoi, ''), nullif(p_xn, ''), p_ten, p_id) returning id into v_id;
  update vh_kien set giao_luc = least(p_luc, now()), giao_id = v_id where ma_dh = p_ma_dh and so = any (v_ds);
  perform vh__giao_tinh(p_ma_dh);
  return coalesce(cardinality(v_ds), 1);
end $$;

-- Trigger vh_don: ghi lúc vào từng bước; mã vận đơn → vh_van_don (đổi mã = giữ mã cũ, chuyển kiện sang mã mới); bước ↔ bàn giao kiện.
create or replace function vh__don_truoc() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare tt constant text[] := array['cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao','da_giao','khach_nhan','hoan'];
begin
  if tg_op = 'INSERT' then new.buoc_luc := jsonb_build_object('cho_dong', coalesce(new.len_luc, new.cap_nhat_luc)) || jsonb_build_object(new.buoc, coalesce(new.len_luc, new.cap_nhat_luc)) || new.buoc_luc;
  elsif new.buoc is distinct from old.buoc then
    new.buoc_luc := (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(old.buoc_luc) where array_position(tt, key) < array_position(tt, new.buoc))
                    || jsonb_build_object(new.buoc, least(coalesce(new.cap_nhat_luc, now()), now()));
  end if;
  return new;
end $$;
create or replace function vh__don_sau() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare tr constant text[] := array['cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc']; cu text := case when tg_op = 'UPDATE' then old.ma_van_don end;
begin
  if new.ma_van_don is not null and new.ma_van_don is distinct from cu then
    insert into vh_van_don (ma_van_don, ma_dh, hang_vc, tao_boi) values (new.ma_van_don, new.ma_dh, new.hang_vc, new.cap_nhat_boi)
    on conflict (ma_van_don) do update set ma_dh = excluded.ma_dh, hang_vc = coalesce(excluded.hang_vc, vh_van_don.hang_vc), hieu_luc = true, thay_bang = null, ngung_luc = null;
    if cu is not null and exists (select 1 from vh_van_don where ma_van_don = cu and hieu_luc) then
      update vh_van_don set hieu_luc = false, thay_bang = new.ma_van_don, ly_do = coalesce(ly_do, 'Thay mã vận đơn'), ngung_luc = now() where ma_van_don = cu and ma_dh = new.ma_dh;
      perform vh__gan_kien(new.ma_van_don, array(select x.ma_kien from vh_kien_vd x where x.ma_van_don = cu and x.den_luc is null), new.cap_nhat_boi, 'Thay mã ' || cu || ' → ' || new.ma_van_don);
    end if;
  elsif tg_op = 'UPDATE' and new.hang_vc is distinct from old.hang_vc and new.ma_van_don is not null then
    update vh_van_don set hang_vc = new.hang_vc where ma_van_don = new.ma_van_don;
  end if;
  if new.so_kien is not null or new.ma_van_don is not null then perform vh__kien_dong_bo(new.ma_dh); end if;
  if tg_op = 'UPDATE' and new.buoc is distinct from old.buoc then
    if new.buoc = any (tr) and not old.buoc = any (tr) then   -- đưa về trước bàn giao: bỏ các lần bàn giao cũ (giữ dòng, đánh dấu huỷ)
      update vh_giao set huy = true where ma_dh = new.ma_dh and not huy;
      update vh_kien set giao_luc = null, giao_id = null, nhan_luc = null, nhan_tt = null, nhan_boi = null where ma_dh = new.ma_dh;
      perform vh__giao_tinh(new.ma_dh);
    elsif new.buoc in ('da_gui', 'dang_giao', 'da_giao', 'khach_nhan') and old.buoc = any (tr) and coalesce(current_setting('vh.tay', true), '') <> '1' then
      perform vh__giao(new.ma_dh, null, null, null, new.cap_nhat_boi, 'tu_dong', new.cap_nhat_luc);   -- hãng / Kiot báo đã đi: coi như giao đủ lúc đó
    end if;
  end if;
  return null;
end $$;
drop trigger if exists vh_don_truoc on vh_don; create trigger vh_don_truoc before insert or update of buoc on vh_don for each row execute function vh__don_truoc();
drop trigger if exists vh_don_sau on vh_don; create trigger vh_don_sau after insert or update of buoc, so_kien, ma_van_don, hang_vc, ct on vh_don for each row execute function vh__don_sau();
-- Vận đơn nối vào đơn từ hãng / ghi chú hoá đơn → thêm vào danh sách vận đơn của đơn.
create or replace function vh__vd_sau() returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.ma_dh is not null and exists (select 1 from vh_don where ma_dh = new.ma_dh) then
    insert into vh_van_don (ma_van_don, ma_dh, hang_vc, tao_boi) values (new.ma_van_don, new.ma_dh, new.hang_vc, new.tao_boi) on conflict (ma_van_don) do nothing;
    if found then perform vh__kien_dong_bo(new.ma_dh); end if;
  end if;
  return null;
end $$;
drop trigger if exists vh_vd_sau on vh_vd; create trigger vh_vd_sau after insert or update of ma_dh on vh_vd for each row execute function vh__vd_sau();

-- ── Sổ sửa (mục XI): người thao tác, thời điểm, giá trị cũ → mới. Không ghi mật khẩu, không ghi trạng thái hãng tự cập nhật.
create or replace function vh__sua_tg() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare o jsonb := '{}'; n jsonb := '{}'; cu jsonb; moi jsonb; r jsonb;
  bo constant text[] := array['mk_hash','cap_nhat_luc','cap_nhat_boi','buoc_luc','kien_giao','kien_nhan','dau_giao_luc','giao_du_luc','huy_luc','vc_tt_id','vc_tt','vc_luc','vc_du_kien','vc_ls','vc_kiem','vc_loi',
    'sua_luc','sua_boi','vao_luc','doi_mk_luc','thu_tu','ct','giao_id'];
begin
  if tg_op <> 'INSERT' then o := to_jsonb(old) - bo || coalesce((select jsonb_object_agg('ct.' || key, value) from jsonb_each(case when jsonb_typeof(to_jsonb(old) -> 'ct') = 'object' then to_jsonb(old) -> 'ct' else '{}' end)), '{}'); end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new) - bo || coalesce((select jsonb_object_agg('ct.' || key, value) from jsonb_each(case when jsonb_typeof(to_jsonb(new) -> 'ct') = 'object' then to_jsonb(new) -> 'ct' else '{}' end)), '{}'); end if;
  select jsonb_object_agg(k, o -> k) filter (where coalesce(o -> k, 'null') <> 'null'), jsonb_object_agg(k, n -> k) filter (where coalesce(n -> k, 'null') <> 'null') into cu, moi
  from (select jsonb_object_keys(o || n) k) z where coalesce(o -> k, 'null') is distinct from coalesce(n -> k, 'null');
  if cu is null and moi is null then return null; end if;
  r := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  insert into vh_so_sua (bang, khoa, ma_dh, viec, cu, moi, nguoi, nguoi_id)
  values (tg_table_name, coalesce(r ->> 'ma_van_don', r ->> 'ma_kien', r ->> 'ma_dh', r ->> 'nick', r ->> 'ten', r ->> 'k', '?'), r ->> 'ma_dh', lower(tg_op), cu, moi,
    coalesce(nullif(current_setting('vh.ten', true), ''), r ->> 'cap_nhat_boi', r ->> 'sua_boi', 'Hệ thống'), nullif(current_setting('vh.id', true), ''));
  return null;
end $$;
do $$ declare t text; begin
  foreach t in array array['vh_don', 'vh_van_don', 'vh_tk', 'vh_nhan_su', 'vh_cau_hinh'] loop
    execute format('drop trigger if exists vh_sua on %I', t);
    execute format('create trigger vh_sua after insert or update or delete on %I for each row execute function vh__sua_tg()', t);
  end loop; end $$;

-- Dữ liệu đang có: ngày vào từng bước lấy từ nhật ký, sinh mã kiện, vận đơn, lần bàn giao.
do $$ declare d vh_don; b record; begin
  perform set_config('vh.ten', 'Chuyển dữ liệu PA3', true);
  for d in select * from vh_don where buoc_luc = '{}' loop
    update vh_don set buoc_luc = coalesce((select jsonb_object_agg(buoc, l) from (select buoc, min(luc) l from vh_buoc where ma_dh = d.ma_dh
      and buoc in ('cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao','da_giao','khach_nhan','hoan') group by buoc) z), '{}') where ma_dh = d.ma_dh;
    insert into vh_van_don (ma_van_don, ma_dh, hang_vc, tao_boi, cuoc_dat, cod, tra_hang, chiu_phi)
    select m, d.ma_dh, h, 'Chuyển dữ liệu PA3', case when m = d.ma_van_don then vh__so(d.ct #>> '{dat_vc,cuoc}') end, case when m = d.ma_van_don then vh__so(d.ct #>> '{dat_vc,cod}') end,
      case when m = d.ma_van_don then nullif(d.ct #>> '{dat_vc,tra_cuoc}', '') end, case when m = d.ma_van_don then nullif(d.ct #>> '{dat_vc,tra_cuoc}', '') end
    from (select d.ma_van_don m, d.hang_vc h where d.ma_van_don is not null union select ma_van_don, hang_vc from vh_vd where ma_dh = d.ma_dh) z on conflict do nothing;
    perform vh__kien_dong_bo(d.ma_dh);
    if d.buoc in ('da_gui','dang_giao','da_giao','khach_nhan','hoan') then
      perform vh__giao(d.ma_dh, null, d.ct #>> '{ban_giao,nguoi}', d.ct #>> '{ban_giao,xac_nhan}', 'Chuyển dữ liệu PA3', 'pa3', coalesce(vh__ngay_bg(d.ma_dh, d.buoc), d.cap_nhat_luc)); end if;
    if d.buoc = 'khach_nhan' then update vh_kien set nhan_luc = d.cap_nhat_luc, nhan_tt = 'du', nhan_boi = d.cap_nhat_boi where ma_dh = d.ma_dh; perform vh__giao_tinh(d.ma_dh); end if;
  end loop; end $$;
revoke all on function vh__bp_nick(text), vh__co_bp(text[]), vh__bp_id(text), vh__ch(), vh__cong_gio(timestamptz, int, jsonb), vh__giao_tinh(text), vh__gan_kien(text, text[], text, text),
  vh__kien_dong_bo(text), vh__giao(text, int[], text, text, text, text, timestamptz), vh__don_truoc(), vh__don_sau(), vh__vd_sau(), vh__sua_tg() from public, anon, authenticated;
