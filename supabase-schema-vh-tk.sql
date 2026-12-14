-- APP VẬN HÀNH ĐƠN — TÀI KHOẢN RIÊNG CỦA APP. Monsieur Claude 14/12/2026
-- Anh 14/12: "tạo acc admin, có full quyền", "xoá nick cũ", "app nào ra app đấy, không xài chung acc".
-- → Bỏ đăng nhập bằng tài khoản app MKT (không còn đọc thẻ phiên MKT / la_quan_tri()). App có bảng tài khoản riêng vh_tk:
--   vai 'qt' = quản trị (full: thấy hết, quản lý tài khoản, đổi / tắt mã chung, gỡ ảnh video bất kỳ lúc nào)
--   vai 'nv' = quản lý (thấy tên khách đầy đủ, tiền) · vai 'kho' = thủ kho (như mã chung nhưng nhật ký ghi đúng tên tài khoản).
-- Mật khẩu băm bcrypt (pgcrypto). Đăng nhập trả 1 thẻ phiên ngẫu nhiên (lưu băm sha256, sống 30 ngày); trang gửi thẻ trong p_ma dạng 'tk.<thẻ>'
-- → mọi hàm cũ nhận p_ma giữ nguyên. Sai mật khẩu / thẻ tính chung bộ đếm vh_sai (10 lần / 15 phút / IP → khoá 15 phút).
-- Mã chung (vh_ma 'kho') vẫn chạy tới khi quản trị bấm "Tắt mã chung".
-- KHÔNG ghi mật khẩu vào file này. Tài khoản admin tạo bằng lệnh riêng (mật khẩu anh đưa trong chat).

create table if not exists public.vh_tk (
  nick       text primary key check (nick ~ '^[a-z0-9_.-]{3,30}$'),
  ten        text not null,
  vai        text not null check (vai in ('qt', 'nv', 'kho')),
  mk_hash    text not null,
  khoa       boolean not null default false,
  tao_luc    timestamptz not null default now(),
  tao_boi    text,
  doi_mk_luc timestamptz,
  vao_luc    timestamptz
);
create table if not exists public.vh_phien (
  the_hash text primary key,
  nick     text not null references public.vh_tk (nick) on delete cascade,
  tao_luc  timestamptz not null default now(),
  het_luc  timestamptz not null default now() + interval '30 days'
);
create index if not exists vh_phien_nick_idx on public.vh_phien (nick);
alter table public.vh_tk enable row level security;
alter table public.vh_phien enable row level security;
revoke all on public.vh_tk, public.vh_phien from anon, authenticated;

-- Người gọi trong lượt này (đặt bởi vh__vai_ip, chỉ sống trong 1 giao dịch).
create or replace function public.vh__ten() returns text
language sql stable set search_path = public as $$ select nullif(current_setting('vh.ten', true), '') $$;
create or replace function public.vh__qt() returns boolean
language sql stable set search_path = public as $$ select coalesce(current_setting('vh.qt', true), '') = '1' $$;
create or replace function public.vh__la_nv() returns boolean      -- đăng nhập bằng tài khoản của app (không còn tài khoản MKT)
language sql stable set search_path = public as $$ select coalesce(current_setting('vh.id', true), '') like 'tk:%' $$;

create or replace function public.vh__vai_ip(p_ma text, p_ip text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare v text; t vh_tk;
begin
  perform set_config('vh.ten', '', true), set_config('vh.id', '', true), set_config('vh.qt', '', true);
  if coalesce(trim(p_ma), '') = '' then return null; end if;
  if (select count(*) from vh_sai where ip = coalesce(p_ip, '?') and luc > now() - interval '15 minutes') >= 10 then return 'khoa'; end if;
  if p_ma like 'tk.%' then
    select k.* into t from vh_phien p join vh_tk k on k.nick = p.nick
    where p.the_hash = encode(digest(substr(p_ma, 4), 'sha256'), 'hex') and p.het_luc > now() and not k.khoa;
    if t.nick is not null then
      perform set_config('vh.ten', t.ten, true), set_config('vh.id', 'tk:' || t.nick, true), set_config('vh.qt', case when t.vai = 'qt' then '1' else '' end, true);
      v := case when t.vai = 'kho' then 'kho' else 'nv' end;
    end if;
  else
    select vai into v from vh_ma where ma_hash = encode(digest(lower(trim(p_ma)), 'sha256'), 'hex');
  end if;
  if v is null then
    insert into vh_sai (ip) values (coalesce(p_ip, '?'));
    delete from vh_sai where luc < now() - interval '1 day';
    perform pg_sleep(0.4);
  end if;
  return v;
end $$;
-- Vai của lượt gọi: chỉ theo p_ma (mã chung hoặc thẻ phiên tài khoản của app).
create or replace function public.vh__vai(p_ma text) returns text
language plpgsql security definer set search_path = public as $$
begin
  return vh__vai_ip(p_ma, vh__ip());
end $$;
create or replace function public.vh__loi_vai(v text, p_ma text) returns jsonb
language sql immutable as $$
  select case when v = 'khoa' then jsonb_build_object('loi', 'Nhập sai quá nhiều lần — thử lại sau 15 phút', 'can_ma', true)
              when coalesce(p_ma, '') = '' then jsonb_build_object('loi', 'Đăng nhập để xem đơn', 'can_ma', true)
              when p_ma like 'tk.%' then jsonb_build_object('loi', 'Phiên đăng nhập hết hạn — đăng nhập lại', 'can_ma', true)
              else jsonb_build_object('loi', 'Sai mã truy cập', 'can_ma', true) end
$$;
-- Edge vh-api: thông tin người gọi theo thẻ phiên.
create or replace function public.vh__phien_sv(p_ma text, p_ip text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai_ip(p_ma, p_ip);
begin
  if v is null or v = 'khoa' then return jsonb_build_object('vai', v); end if;
  return jsonb_build_object('vai', v, 'ten', vh__ten(), 'id', nullif(current_setting('vh.id', true), ''), 'qt', vh__qt());
end $$;

-- Đăng nhập: trả thẻ phiên (chỉ trả 1 lần, CSDL chỉ giữ băm).
create or replace function public.vh_dang_nhap(p_nick text, p_mk text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare t vh_tk; the text; v_ip text := coalesce(vh__ip(), '?');
begin
  if (select count(*) from vh_sai where ip = v_ip and luc > now() - interval '15 minutes') >= 10 then
    return jsonb_build_object('loi', 'Nhập sai quá nhiều lần — thử lại sau 15 phút'); end if;
  select * into t from vh_tk where nick = lower(trim(coalesce(p_nick, '')));
  if t.nick is null or t.khoa or t.mk_hash <> crypt(coalesce(p_mk, ''), t.mk_hash) then
    insert into vh_sai (ip) values (v_ip);
    perform pg_sleep(0.4);
    return jsonb_build_object('loi', case when t.khoa then 'Tài khoản đã bị khoá' else 'Sai tên đăng nhập hoặc mật khẩu' end);
  end if;
  the := encode(gen_random_bytes(32), 'hex');
  insert into vh_phien (the_hash, nick) values (encode(digest(the, 'sha256'), 'hex'), t.nick);
  delete from vh_phien where het_luc < now();
  update vh_tk set vao_luc = now() where nick = t.nick;
  return jsonb_build_object('ma', 'tk.' || the, 'nick', t.nick, 'ten', t.ten, 'vai', t.vai);
end $$;
create or replace function public.vh_dang_xuat(p_ma text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_ma like 'tk.%' then delete from vh_phien where the_hash = encode(digest(substr(p_ma, 4), 'sha256'), 'hex'); end if;
  return jsonb_build_object('ok', true);
end $$;
-- Đổi mật khẩu của chính mình.
create or replace function public.vh_doi_mk(p_ma text, p_mk_cu text, p_mk_moi text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v text := vh__vai(p_ma); n text := substr(nullif(current_setting('vh.id', true), ''), 4); t vh_tk;
begin
  if n is null then return jsonb_build_object('loi', 'Cần đăng nhập tài khoản'); end if;
  select * into t from vh_tk where nick = n;
  if t.mk_hash <> crypt(coalesce(p_mk_cu, ''), t.mk_hash) then return jsonb_build_object('loi', 'Mật khẩu cũ không đúng'); end if;
  if length(coalesce(p_mk_moi, '')) < 6 then return jsonb_build_object('loi', 'Mật khẩu mới tối thiểu 6 ký tự'); end if;
  update vh_tk set mk_hash = crypt(p_mk_moi, gen_salt('bf', 10)), doi_mk_luc = now() where nick = n;
  delete from vh_phien where nick = n and the_hash <> encode(digest(substr(p_ma, 4), 'sha256'), 'hex');   -- đăng xuất các máy khác
  return jsonb_build_object('ok', true);
end $$;

-- ── Quản trị (vai qt) ──
create or replace function public.vh_tk_ds(p_ma text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma);
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  return jsonb_build_object('tk', coalesce((select jsonb_agg(jsonb_build_object('nick', nick, 'ten', ten, 'vai', vai, 'khoa', khoa,
           'tao_luc', tao_luc, 'vao_luc', vao_luc, 'tao_boi', tao_boi) order by vai, nick) from vh_tk), '[]'),
    'ma_chung', (select jsonb_build_object('doi_luc', doi_luc, 'doi_boi', doi_boi) from vh_ma where vai = 'kho'));
end $$;
-- Thêm / sửa tài khoản. p_mk rỗng khi sửa = giữ mật khẩu. Không tự hạ quyền / khoá chính mình.
create or replace function public.vh_tk_luu(p_ma text, p_nick text, p_ten text, p_vai text, p_mk text, p_khoa boolean default false) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v text := vh__vai(p_ma); n text := lower(trim(coalesce(p_nick, ''))); toi text := substr(nullif(current_setting('vh.id', true), ''), 4);
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  if n !~ '^[a-z0-9_.-]{3,30}$' then return jsonb_build_object('loi', 'Tên đăng nhập 3–30 ký tự: chữ thường không dấu, số, . _ -'); end if;
  if coalesce(trim(p_ten), '') = '' then return jsonb_build_object('loi', 'Nhập tên hiển thị'); end if;
  if p_vai not in ('qt', 'nv', 'kho') then return jsonb_build_object('loi', 'Vai không hợp lệ'); end if;
  if n = toi and (p_vai <> 'qt' or p_khoa) then return jsonb_build_object('loi', 'Không tự hạ quyền / khoá chính mình'); end if;
  if coalesce(p_mk, '') <> '' and length(p_mk) < 6 then return jsonb_build_object('loi', 'Mật khẩu tối thiểu 6 ký tự'); end if;
  if exists (select 1 from vh_tk where nick = n) then
    update vh_tk set ten = left(trim(p_ten), 40), vai = p_vai, khoa = coalesce(p_khoa, false),
      mk_hash = case when coalesce(p_mk, '') <> '' then crypt(p_mk, gen_salt('bf', 10)) else mk_hash end,
      doi_mk_luc = case when coalesce(p_mk, '') <> '' then now() else doi_mk_luc end where nick = n;
    if coalesce(p_mk, '') <> '' or p_khoa then delete from vh_phien where nick = n; end if;
  else
    if coalesce(p_mk, '') = '' then return jsonb_build_object('loi', 'Nhập mật khẩu cho tài khoản mới'); end if;
    insert into vh_tk (nick, ten, vai, mk_hash, khoa, tao_boi) values (n, left(trim(p_ten), 40), p_vai, crypt(p_mk, gen_salt('bf', 10)), coalesce(p_khoa, false), vh__ten());
  end if;
  return jsonb_build_object('ok', true);
end $$;
create or replace function public.vh_tk_xoa(p_ma text, p_nick text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); toi text := substr(nullif(current_setting('vh.id', true), ''), 4);
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  if lower(trim(p_nick)) = toi then return jsonb_build_object('loi', 'Không tự xoá chính mình'); end if;
  delete from vh_tk where nick = lower(trim(p_nick));   -- phiên xoá theo (cascade); nhật ký cũ giữ tên
  return jsonb_build_object('ok', true);
end $$;
-- Mã chung: đặt mã mới, hoặc p_ma_moi rỗng = TẮT mã chung (chỉ còn đăng nhập tài khoản).
drop function if exists public.vh_dat_ma(text, text);
create or replace function public.vh_dat_ma(p_ma text, p_ma_moi text, p_tat boolean) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v text := vh__vai(p_ma);
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  if p_tat then delete from vh_ma where vai = 'kho'; return jsonb_build_object('ok', true, 'tat', true); end if;
  if length(trim(coalesce(p_ma_moi, ''))) < 4 then return jsonb_build_object('loi', 'Mã tối thiểu 4 ký tự'); end if;
  insert into vh_ma (vai, ma_hash, doi_luc, doi_boi) values ('kho', encode(digest(lower(trim(p_ma_moi)), 'sha256'), 'hex'), now(), vh__ten())
  on conflict (vai) do update set ma_hash = excluded.ma_hash, doi_luc = now(), doi_boi = excluded.doi_boi;
  return jsonb_build_object('ok', true);
end $$;

-- Các hàm cũ còn đọc thẻ phiên MKT → đổi sang người gọi của app (chạy lại được: không còn mẫu cũ thì bỏ qua).
do $$ declare r record; d text; begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'vh%' and p.prokind = 'f' loop
    d := pg_get_functiondef(r.oid);
    if d like '%app_user_id%' or d like '%la_quan_tri()%' or d like '%then vh__ten() else%' then
      d := replace(d, $q$case when v = 'nv' then vh__ten() else coalesce(nullif(left(trim(p_ten), 40), ''), 'Nhân sự') end$q$,
                      $q$coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự')$q$);
      d := replace(d, $q$case when v = 'nv' then auth.jwt() -> 'app_metadata' ->> 'app_user_id' else 'kho' end$q$,
                      $q$coalesce(nullif(current_setting('vh.id', true), ''), 'kho')$q$);
      d := replace(d, 'vh__la_nv() and la_quan_tri()', 'vh__qt()');
      execute d;
    end if;
  end loop;
end $$;

-- Thẻ phiên MKT cũ không còn tác dụng ở app này; xoá luôn mọi phiên hết hạn.
delete from public.vh_phien where het_luc < now();

do $$ declare f text; begin
  foreach f in array array['vh__ten()', 'vh__qt()', 'vh__la_nv()', 'vh__vai_ip(text, text)', 'vh__vai(text)', 'vh__phien_sv(text, text)',
    'vh_dang_nhap(text, text)', 'vh_dang_xuat(text)', 'vh_doi_mk(text, text, text)', 'vh_tk_ds(text)',
    'vh_tk_luu(text, text, text, text, text, boolean)', 'vh_tk_xoa(text, text)', 'vh_dat_ma(text, text, boolean)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function public.vh__vai_ip(text, text) to service_role;
grant execute on function public.vh__phien_sv(text, text) to service_role;
grant execute on function public.vh_dang_nhap(text, text), public.vh_dang_xuat(text), public.vh_doi_mk(text, text, text),
  public.vh_tk_ds(text), public.vh_tk_luu(text, text, text, text, text, boolean), public.vh_tk_xoa(text, text),
  public.vh_dat_ma(text, text, boolean) to anon, authenticated;
