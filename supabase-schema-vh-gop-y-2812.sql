-- Đợt góp ý 28/12/2026 (3 ảnh + "thông báo cho thêm nút tích đã xử lý"). Chạy SAU supabase-schema-vh-phan-quyen.sql. Chạy lại được nhiều lần. Monsieur Claude
-- (1) Bước 01 + 08 theo NGƯỜI ĐỀ XUẤT đơn, không chỉ Kinh doanh; Kinh doanh = nhân viên cửa hàng, thấy đủ 8 bước. (2) Bước 03 có người xử lý (phụ trách chính, đi lấy hàng) và bên nhận điều chuyển (cửa hàng chuẩn bị hàng); 04 phải tích Đã nhận hàng.
-- (3) Cửa hàng tự đóng / tự giao: bước 05 đủ thông tin mới qua. (4) Hãng có kết nối báo giao xong: đơn tự hoàn thành theo giờ hãng, vẫn để việc "Xác nhận" cho người đề xuất; khách thiếu / hỏng thì họ mở lại đơn. (5) Đơn Kiot vừa tạo đọc thẳng từ Kiot, giữ tạm ở vh_kiot_don tới khi app MKT đồng bộ về.
-- (6) Hồ sơ cá nhân: ảnh đại diện, đổi tên. (7) Thông báo: tích Đã xử lý thì ẩn khỏi chuông của người đó.

-- ── đơn Kiot vừa tạo (Edge vh-api đọc API Kiot, chỉ đọc). d = đúng tên cột kiot_orders. KHÔNG ghi vào kiot_orders (bảng của app MKT) ──
create table if not exists vh_kiot_don (id bigint primary key, code text not null, d jsonb not null, luc timestamptz not null default now());
create table if not exists vh_tk_anh (nick text primary key references vh_tk (nick) on delete cascade on update cascade, anh text not null, luc timestamptz not null default now());
create table if not exists vh_tb_an (nick text not null references vh_tk (nick) on delete cascade on update cascade, khoa text not null, luc timestamptz not null default now(), primary key (nick, khoa));
alter table vh_nhan_su add column if not exists ten_cu text[] not null default '{}';   -- tên trước khi đổi: đơn Kiot vẫn ghi người bán theo tên cũ
alter table vh_tk add column if not exists ten_cu text[] not null default '{}';
alter table vh_tb add column if not exists an_luc timestamptz;                          -- người nhận đã tích "Đã xử lý"
do $$ declare t text; begin foreach t in array array['vh_kiot_don', 'vh_tk_anh', 'vh_tb_an'] loop
  execute format('alter table %I enable row level security', t); execute format('revoke all on %I from anon, authenticated', t); end loop; end $$;

-- kiot_orders + đơn vừa tải thẳng mà app MKT chưa đồng bộ về. Không SECURITY DEFINER / không SET để Postgres gộp thẳng vào câu gọi (nhanh như đọc bảng).
create or replace function vh__ko() returns setof kiot_orders language sql stable as $$
  select k.* from public.kiot_orders k
  union all
  select r.* from public.vh_kiot_don m cross join lateral jsonb_populate_record(null::public.kiot_orders, m.d) r where not exists (select 1 from public.kiot_orders k where k.id = m.id) $$;
create or replace function vh__kiot_don_ghi_sv(p_ds jsonb) returns integer language plpgsql security definer set search_path to 'public' as $$
declare n int; begin
  delete from vh_kiot_don m where m.luc < now() - interval '3 days' or exists (select 1 from kiot_orders k where k.id = m.id);   -- đã đồng bộ về thì bỏ bản tạm
  insert into vh_kiot_don (id, code, d) select (e ->> 'id')::bigint, e ->> 'code', e from jsonb_array_elements(coalesce(p_ds, '[]')) e
  where e ->> 'id' ~ '^\d+$' and coalesce(e ->> 'code', '') <> '' and not exists (select 1 from kiot_orders k where k.id = (e ->> 'id')::bigint)
  on conflict (id) do update set code = excluded.code, d = excluded.d, luc = now(); get diagnostics n = row_count; return n; end $$;

-- ── tên đang dùng của 1 người (đơn Kiot có thể còn ghi tên cũ) ──
create or replace function vh__ten_app(p text) returns text language plpgsql stable security definer set search_path to 'public' as $$   -- plpgsql: giữ kế hoạch truy vấn, nhanh hơn hàm sql khi gọi cho từng đơn
declare r text; begin
  if p is null then return null; end if;
  if exists (select 1 from vh_tk where ten = p) or exists (select 1 from vh_nhan_su where ten = p) then return p; end if;
  select n.ten into r from vh_nhan_su n where p = any (n.ten_cu) limit 1; if r is null then select t.ten into r from vh_tk t where p = any (t.ten_cu) limit 1; end if;
  return coalesce(r, p); end $$;

-- ── bộ phận: nhân viên cửa hàng và Kinh doanh quyền như nhau (Kho Shidai không đề xuất đơn) ──
create or replace function vh__bp_nick(p_nick text) returns text language sql stable security definer set search_path to 'public' as $$
  select case when t.vai in ('qt', 'nv') then 'kd,kho,kt,ql' when t.vai = 'kd' then 'kho,kd'
    else t.vai || case when exists (select 1 from vh_nhan_su n where n.dang_lam and n.ten = t.ten and (n.chuc_danh ~* '(bán hàng|nhân viên so|chăm sóc khách)' or (t.vai = 'kho' and n.don_vi in ('Chánh Tâm', 'Hiền Thủy')))) then ',kd' else '' end end
  from vh_tk t where t.nick = p_nick and not t.khoa $$;

-- nhân viên giữ bước 01, 08: người Quản lý phân công → người đề xuất → (đơn do Quản lý / Admin đề xuất) người bán trên Kiot. null = cả cơ sở bán làm được
create or replace function vh__kd_don(d vh_don, p_sale text) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare t vh_tk; v text := nullif(d.ct #>> '{pt,kd}', '');
begin
  if v is not null then return v; end if;
  select * into t from vh_tk where ten = d.len_boi and not khoa limit 1; if t.nick is null and d.len_boi is not null then select * into t from vh_tk where ten = vh__ten_app(d.len_boi) and not khoa limit 1; end if;
  if t.vai not in ('nv', 'qt') then return t.ten; end if;
  if p_sale is null or p_sale = d.len_boi then return null; end if;
  select * into t from vh_tk where ten = p_sale and not khoa limit 1; if t.nick is null then select * into t from vh_tk where ten = vh__ten_app(p_sale) and not khoa limit 1; end if;
  if t.vai = 'kd' or (t.vai not in ('nv', 'qt') and 'kd' = any (string_to_array(vh__bp_nick(t.nick), ','))) then return t.ten; end if;
  return null; end $$;
-- tên hiện ở "Phụ trách" bước 01, 08: như trên; không có nhân viên thì Quản lý đã đề xuất, rồi tới người bán
create or replace function vh__kd_ten(d vh_don, p_sale text) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare v text := vh__kd_don(d, p_sale);
begin
  if v is null then select ten into v from vh_tk where ten = vh__ten_app(d.len_boi) and not khoa and vai = 'nv' limit 1; end if;
  return coalesce(v, nullif(p_sale, '')); end $$;

create or replace function vh__nguoi_viec(d vh_don, p_bp text, p_khoa text, p_sale text) returns text[] language sql stable security definer set search_path to 'public' as $$
  with ten as (select unnest(case p_bp
      when 'kt' then array[d.ct #>> '{pt,kt}']
      when 'kd' then array[vh__kd_don(d, p_sale)]
      else array[coalesce(nullif(d.ct #>> '{pt,kho}', ''), d.ct #>> '{nhan,ql}'),
        case when p_khoa in ('ban_giao', 'nhan_hang') then case when d.hang_vc = 'tugiao' then d.ct #>> '{dat_vc,nguoi_giao}' else coalesce(nullif(d.ct #>> '{dat_vc,nguoi_gui}', ''), d.ct #>> '{dong,nguoi_gui}') end
             else d.ct #>> '{nhan,phan_cong}' end] end) t)
  select coalesce(array_agg(distinct k.ten), '{}') from ten cross join lateral regexp_split_to_table(coalesce(t, ''), '\s*,\s*') x(ten) join vh_tk k on k.ten = x.ten and not k.khoa
  where (p_bp = 'kd' or string_to_array(vh__bp_nick(k.nick), ',') @> array[p_bp]) and k.vai not in ('nv', 'qt') $$;

-- cửa hàng tự đóng (anh Hải 28/12: "đơn tự đóng thì đôi khi nhân viên cũng cần thao tác"): người đề xuất làm được cả các bước kho của đơn đó
create or replace function vh__tu_dong_dx(d vh_don, p_ten text, p_khoa text) returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce(d.loai <> 'nb' and d.ct #>> '{yc,noi_dong}' = 'cua_hang' and p_khoa in ('nhan', 'dc', 'dc_xong', 'dong', 'ban_giao') and vh__kd_don(d, null) = p_ten, false) $$;
-- null = làm được; có chữ = lý do không làm được
create or replace function vh__chan(p_nick text, d vh_don, p_bp text[], p_khoa text, p_cs text default null, p_sale text default null) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare me vh_tk; cua text[]; n vh_nhan_su; c record; bp text; ng text[]; noi text; ly text;
begin
  select * into me from vh_tk where nick = p_nick and not khoa; if me.nick is null then return 'Cần đăng nhập tài khoản riêng'; end if;
  cua := string_to_array(vh__bp_nick(me.nick), ','); if 'ql' = any (cua) then return null; end if;
  select * into c from vh__cs_don(d, p_cs, p_sale);
  if 'kd' = any (p_bp) and me.ten = any (vh__nguoi_viec(d, 'kd', p_khoa, c.sale)) then return null; end if;
  if p_khoa in ('dc', 'dc_xong') and me.ten = d.ct #>> '{dc,xu_ly}' then return null; end if;   -- người xử lý điều chuyển ghi ở bước 03
  if 'kho' = any (p_bp) and vh__tu_dong_dx(d, me.ten, p_khoa) then return null; end if;   -- cửa hàng tự đóng: người đề xuất cũng thao tác được
  if not cua && p_bp then return 'Việc này của ' || (select string_agg(vh__ten_bp(x), ' / ') from unnest(p_bp) x); end if;
  select * into n from vh_nhan_su where ten = me.ten and dang_lam limit 1;
  foreach bp in array p_bp loop
    continue when not bp = any (cua);
    ng := vh__nguoi_viec(d, bp, p_khoa, c.sale);
    if ng <> '{}' then
      if me.ten = any (ng) then return null; end if;
      ly := coalesce(ly, case when bp = 'kd' then 'Phần này của ' || array_to_string(ng, ', ') || ' (người đề xuất đơn)' else 'Đơn này giao cho ' || array_to_string(ng, ', ') end || '. Chỉ người đó hoặc Quản lý làm được');
      continue;
    end if;
    if bp = 'kt' then return null; end if;
    noi := case when bp = 'kd' then c.dv when d.loai = 'nb' and p_khoa = 'nhan_hang' then c.den else c.dk end;
    if bp = 'kd' and noi = 'Kho Shidai' and me.vai = 'kd' then return null; end if;   -- đơn sỉ Shidai: BP Sales
    if n.don_vi is distinct from noi or (bp = 'kd' and me.vai = 'kd') then ly := coalesce(ly, 'Đơn của ' || noi || '. Nhân viên ' || coalesce(n.don_vi, 'cơ sở khác') || ' không làm được'); continue; end if;
    if (bp = 'kd' or p_khoa not in ('ban_giao', 'nhan_hang', 'hoan')) and n.chuc_danh ~* 'giao vận' then ly := coalesce(ly, 'Giao vận chỉ làm phần bàn giao, đi giao hoặc đơn được phân công'); continue; end if;
    return null;
  end loop;
  return coalesce(ly, 'Việc này không thuộc tài khoản của bạn');
end $$;

-- ── bước 05 cửa hàng: mỗi cỡ kiện đủ dài, rộng, cao, nặng và cộng lại đủ số kiện ──
create or replace function vh__du_kt(p jsonb, p_kien int) returns boolean language sql immutable as $$
  select jsonb_typeof(p) = 'array' and jsonb_array_length(p) > 0 and p_kien is not null
    and coalesce((select sum(case when e ->> 'sl' ~ '^\d+$' then (e ->> 'sl')::int else 0 end) = p_kien and bool_and((select bool_and(coalesce(e ->> k, '') ~ '^\d+(\.\d+)?$' and (e ->> k)::numeric > 0) from unnest(array['d', 'r', 'c', 'kg']) k)) from jsonb_array_elements(p) e), false) $$;
-- giờ giao xong do hãng báo: mọi vận đơn hiệu lực đều đã giao (chỉ hãng có kết nối mới có trạng thái), chưa đủ thì null
create or replace function vh__hang_giao(p_ma_dh text) returns timestamptz language sql stable security definer set search_path to 'public' as $$
  select case when count(*) > 0 and bool_and(coalesce(v.vc_tt_id, 0) = 4) then max(v.vc_luc) end from vh_van_don w left join vh_vd v using (ma_van_don) where w.ma_dh = p_ma_dh and w.hieu_luc $$;

-- ── hồ sơ cá nhân ──
-- đổi 1 tên ở mọi đơn (tên là khoá phân công). Nhật ký cũ giữ nguyên tên lúc đó.
create or replace function vh__doi_ten(a text, b text) returns integer language plpgsql security definer set search_path to 'public' as $$
declare x record; c jsonb; p text[]; v text; n int := 0;
  o constant text[] := array['nhan.ql','nhan.phan_cong','dc.xu_ly','dong.nguoi_dong','dong.nguoi_gui','dat_vc.nguoi_giao','dat_vc.nguoi_gui','ban_giao.nguoi','ban_giao.xac_nhan','nhan_hang.nvkd','pt.kho','pt.kt','pt.kd']; k text;
begin
  if coalesce(a, '') = '' or coalesce(b, '') = '' or a = b then return 0; end if;
  update vh_nhan_su set ten_cu = array(select distinct z from unnest(ten_cu || a) z where z <> b) where ten = b; update vh_tk set ten_cu = array(select distinct z from unnest(ten_cu || a) z where z <> b) where ten = b;
  -- mốc thông báo đổi trước, kẻo máy hiểu là vừa giao thêm người mới rồi báo lại cả loạt
  update vh_tb_moc m set nguoi = (select jsonb_object_agg(key, array_to_string(array_replace(regexp_split_to_array(value, '\s*,\s*'), a, b), ', ')) from jsonb_each_text(m.nguoi)) where jsonb_typeof(m.nguoi) = 'object' and m.nguoi <> '{}' and m.nguoi::text like '%' || a || '%';
  for x in select * from vh_don where not mau and (len_boi = a or coalesce(ct::text, '') like '%' || a || '%' or coalesce(van_de::text, '') like '%' || a || '%') for update loop
    c := coalesce(x.ct, '{}');
    foreach k in array o loop p := string_to_array(k, '.'); v := c #>> p;
      if v is not null and a = any (regexp_split_to_array(v, '\s*,\s*')) then c := jsonb_set(c, p, to_jsonb(array_to_string(array_replace(regexp_split_to_array(v, '\s*,\s*'), a, b), ', '))); end if; end loop;
    update vh_don set ct = c, len_boi = case when len_boi = a then b else len_boi end,
      van_de = case when van_de is null then null else van_de || jsonb_strip_nulls(jsonb_build_object('nguoi_xl', case when van_de ->> 'nguoi_xl' = a then b end, 'nguoi', case when van_de ->> 'nguoi' = a then b end)) end where ma_dh = x.ma_dh; n := n + 1;
  end loop;
  update vh_canh_so set nguoi = b where nguoi = a and dong_luc is null; update vh_van_don set cod_xl_nguoi = b where cod_xl_nguoi = a;
  return n;
end $$;
-- không truyền gì = xem; p_ten = đổi tên; p_anh = ảnh JPEG nhỏ dạng data URL ('' = gỡ ảnh)
create or replace function vh_ho_so(p_ma text, p_ten text default null, p_anh text default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); u text := vh__tb_toi(); t vh_tk; b text := regexp_replace(trim(normalize(coalesce(p_ten, ''), NFC)), '\s+', ' ', 'g');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if; if u is null then return jsonb_build_object('loi', 'Cần đăng nhập tài khoản riêng'); end if;
  select * into t from vh_tk where nick = u for update;
  if p_anh is not null then
    if p_anh = '' then delete from vh_tk_anh where nick = u;
    elsif length(p_anh) > 60000 or p_anh !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+=*$' then return jsonb_build_object('loi', 'Ảnh không hợp lệ, chọn ảnh khác');
    else insert into vh_tk_anh (nick, anh) values (u, p_anh) on conflict (nick) do update set anh = excluded.anh, luc = now(); end if;
  end if;
  if p_ten is not null and b <> t.ten then
    if length(b) not between 2 and 40 or b ~ '[0-9,;<>"|\\/@#$%^&*=+{}\[\]]' then return jsonb_build_object('loi', 'Tên từ 2 đến 40 chữ, không có số và ký hiệu'); end if;
    -- tên là khoá phân công: không cho lấy tên của người khác (kể cả người đã nghỉ, tên cũ, tên người bán trên Kiot)
    if exists (select 1 from vh_tk where nick <> u and (lower(ten) = lower(b) or b = any (ten_cu))) or exists (select 1 from vh_nhan_su where ten <> t.ten and (lower(ten) = lower(b) or b = any (ten_cu)))
      or (not b = any (t.ten_cu) and exists (select 1 from kiot_orders where lower(sold_by_name) = lower(b))) then return jsonb_build_object('loi', 'Tên ' || b || ' đã có người dùng'); end if;
    update vh_nhan_su set ten = b, sua_luc = now(), sua_boi = t.ten where ten = t.ten; update vh_tk set ten = b where nick = u; perform vh__doi_ten(t.ten, b); t.ten := b;
  end if;
  return jsonb_build_object('ok', true, 'nick', t.nick, 'ten', t.ten, 'vai', t.vai, 'anh', (select anh from vh_tk_anh where nick = u), 'don_vi', (select don_vi from vh_nhan_su where ten = t.ten and dang_lam limit 1), 'chuc_danh', (select chuc_danh from vh_nhan_su where ten = t.ten and dang_lam limit 1));
end $$;

-- ── tích "Đã xử lý" 1 thông báo: chỉ ẩn khỏi chuông của người bấm, không đổi gì ở đơn ──
create or replace function vh_tb_xong(p_ma text, p_id bigint default null, p_canh text default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); u text; n int := 0;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if; u := vh__tb_toi(); if u is null then return jsonb_build_object('loi', 'Cần đăng nhập tài khoản riêng'); end if;
  if p_id is not null then update vh_tb set an_luc = now(), doc_luc = coalesce(doc_luc, now()) where nick = u and id = p_id and an_luc is null; get diagnostics n = row_count; end if;
  if coalesce(p_canh, '') <> '' then insert into vh_tb_an (nick, khoa) values (u, left(p_canh, 80)) on conflict do nothing; n := n + 1;
    delete from vh_tb_an where luc < now() - interval '120 days'; end if;
  return jsonb_build_object('ok', true, 'so', n);
end $$;

do $$ declare f text; begin
  for f in select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace and proname in ('vh__ko', 'vh__kiot_don_ghi_sv', 'vh__ten_app', 'vh__kd_don', 'vh__kd_ten', 'vh__du_kt', 'vh__hang_giao', 'vh__tu_dong_dx', 'vh__doi_ten', 'vh__chan', 'vh__nguoi_viec', 'vh__bp_nick') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); execute format('grant execute on function %s to service_role', f); end loop;
  for f in select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace and proname in ('vh_ho_so', 'vh_tb_xong') loop
    execute format('revoke all on function %s from public', f); execute format('grant execute on function %s to anon, authenticated, service_role', f); end loop; end $$;

-- ══ Hàm cũ sửa thêm (thân hàm lấy từ CSDL đang chạy 28/12/2026) ══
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
      -- 28/12: Kinh doanh thấy đủ 8 bước như nhân viên cửa hàng (thay chốt 23/12).
      perform set_config('vh.ten', t.ten, true), set_config('vh.id', 'tk:' || t.nick, true), set_config('vh.qt', case when t.vai = 'qt' then '1' else '' end, true),
              set_config('vh.dc', '1', true), set_config('vh.vt', t.vai, true), set_config('vh.bp', vh__bp_nick(t.nick), true);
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

CREATE OR REPLACE FUNCTION public.vh__ten_bp(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case p when 'kd' then 'Người đề xuất' when 'kho' then 'Kho' when 'kt' then 'Kế toán' when 'ql' then 'Quản lý' else p end $function$;

CREATE OR REPLACE FUNCTION public.vh__tb_bp(p_bp text, p_dv text, p_giao boolean)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(array_agg(distinct t.nick), '{}') from vh_tk t join vh_nhan_su n on n.ten = t.ten and n.dang_lam
  where not t.khoa and case p_bp
    when 'kt' then t.vai = 'kt'
    when 'kd' then case when p_dv = 'Kho Shidai' then t.vai = 'kd' else n.don_vi = p_dv and t.vai = 'kho' and n.chuc_danh !~* 'giao vận' end
    else n.don_vi = p_dv and (t.vai = 'nv' or (t.vai = 'kho' and (p_giao or n.chuc_danh !~* 'giao vận'))) end $function$;

CREATE OR REPLACE FUNCTION public.vh__tinh(d vh_don, p_huy boolean, p_sale text, c jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b text := case when p_huy then 'huy' else d.buoc end; nb boolean := d.loai = 'nb'; ch boolean := d.ct #>> '{yc,noi_dong}' = 'cua_hang'; n int; cs jsonb := '[]'; v_can_dc boolean;
  pt_kho text; pt_kt text; pt_kd text; du boolean := d.giao_du_luc is not null; v_han timestamptz; h_nhan timestamptz; h_dong timestamptz; h_dat timestamptz; h_lay timestamptz; h_lay2 timestamptz;
  viec text; bp text; nut text; ng text; v_soan boolean; now_ timestamptz := now(); cho_dong boolean; v_gan int; h_giao timestamptz;
  api boolean; cu record; bv text; so int; n_giao int; hang1 text; nhieu_hang boolean := false; w_cuoc numeric; w_dat numeric; w_tt numeric; w_chiu text; w_cod numeric; w_codtt text; w_kg numeric; w_giao_luc timestamptz; w_du_kien timestamptz; w_dang boolean := false;
  ht text; ht_noi text; ht_luc timestamptz; ht_lo boolean; v_tu boolean := coalesce(d.buoc = 'khach_nhan' and d.loai <> 'nb' and not p_huy and d.ct #>> '{nhan_hang,tu_dong}' = 'true', false); pt text := vh__pt(d.ct); pt_giao text := nullif(d.ct #>> '{dat_vc,nguoi_giao}', '');
begin
  bv := case when b in ('dieu_chuyen', 'da_dieu_chuyen') and not vh__xem_dc() then 'da_nhan' else b end;   -- Kinh doanh / mã chung: 03–04 hiện như 02
  n := coalesce(d.so_kien, 0); v_can_dc := coalesce(d.ct #>> '{nhan,dieu_chuyen}', '') = 'true';
  pt_kho := coalesce(nullif(d.ct #>> '{pt,kho}', ''), nullif(d.ct #>> '{nhan,ql}', '')); pt_kt := nullif(d.ct #>> '{pt,kt}', ''); pt_kd := vh__kd_ten(d, p_sale);
  -- đọc các vận đơn hiệu lực 1 lần: cộng cước, COD, gom cảnh báo theo từng vận đơn
  so := 0; n_giao := 0;
  if exists (select 1 from vh_van_don where ma_dh = d.ma_dh) then
    for cu in select * from vh__vdon(d.ma_dh) x where x.hieu_luc loop
      so := so + 1; if hang1 is null then hang1 := cu.hang_vc; elsif cu.hang_vc <> hang1 then nhieu_hang := true; end if;
      if coalesce(cu.cuoc_tt, cu.cuoc_dat) is not null then w_cuoc := coalesce(w_cuoc, 0) + coalesce(cu.cuoc_tt, cu.cuoc_dat); end if;
      if cu.cuoc_dat is not null then w_dat := coalesce(w_dat, 0) + cu.cuoc_dat; end if; if cu.cuoc_tt is not null then w_tt := coalesce(w_tt, 0) + cu.cuoc_tt; end if;
      if cu.chiu_phi is not null then w_chiu := case when w_chiu is null or w_chiu = cu.chiu_phi then cu.chiu_phi else 'nhieu' end; end if;
      if cu.cod is not null then w_cod := coalesce(w_cod, 0) + cu.cod; end if;
      if cu.cod_tt <> 'khong' then w_codtt := case when w_codtt = 'lech' or cu.cod_tt = 'lech' then 'lech' when w_codtt is null or w_codtt = cu.cod_tt then cu.cod_tt else 'nhieu' end; end if;
      if cu.kg > 0 then w_kg := coalesce(w_kg, 0) + cu.kg; end if;
      if cu.tt_id = 4 then n_giao := n_giao + 1; w_giao_luc := greatest(w_giao_luc, cu.tt_luc); elsif coalesce(cu.tt_id, 0) not in (9, 10, 16) then w_du_kien := least(w_du_kien, cu.du_kien); end if;
      if cu.tt_id = 13 then w_dang := true; end if;
      ht := cu.tt; ht_noi := cu.noi; ht_luc := greatest(ht_luc, cu.tt_luc); if cu.tt_id in (6, 7, 11, 17) then ht_lo := true; end if;
      if not nb and not d.mau and (vh__nhom7(b) or b = 'khach_nhan') then
        if vh__nhom7(b) and cu.hang_vc in ('nhattin', 'ghn', 'viettelpost') then
          if coalesce(cu.tt_id, 2) in (1, 2, 12) and coalesce(cu.da_giao_kho, 1) > 0 and d.dau_giao_luc + make_interval(mins => (c ->> 'hang_chua_nhan')::int) < now_ then
            cs := cs || jsonb_build_object('ma', 'chua_lay', 'muc', 'do', 'bp', 'kho,kt', 'nguoi', coalesce(pt_kho, pt_kt), 'han', d.dau_giao_luc + make_interval(mins => (c ->> 'hang_chua_nhan')::int), 'khoa', cu.ma_van_don, 'nd', cu.ma_van_don); end if;
          if cu.tt_id in (3, 13, 15) and cu.tt_luc + make_interval(mins => (c ->> 'dung_im')::int) < now_ then
            cs := cs || jsonb_build_object('ma', 'dung_im', 'muc', 'cam', 'bp', 'kt', 'nguoi', pt_kt, 'han', cu.tt_luc + make_interval(mins => (c ->> 'dung_im')::int), 'khoa', cu.ma_van_don, 'nd', concat_ws(' · ', cu.ma_van_don, cu.tt)); end if;
          if cu.tt_id in (6, 7, 11, 17) then cs := cs || jsonb_build_object('ma', 'su_co', 'muc', 'do', 'bp', 'kt', 'nguoi', pt_kt, 'han', cu.tt_luc, 'khoa', cu.ma_van_don, 'nd', concat_ws(' · ', cu.ma_van_don, cu.tt)); end if;
        end if;
        if cu.cuoc_lech is not null then cs := cs || jsonb_build_object('ma', 'lech_cuoc', 'muc', 'do', 'bp', 'kt', 'nguoi', pt_kt, 'khoa', cu.ma_van_don || ':' || cu.cuoc_lech, 'nd', cu.ma_van_don || ': đặt ' || vh__tien(cu.cuoc_dat) || ', thực tế ' || vh__tien(cu.cuoc_tt) || ', lệch ' || vh__tien(cu.cuoc_lech)); end if;
        if cu.cod_lech is not null then cs := cs || jsonb_build_object('ma', 'lech_cod', 'muc', 'do', 'bp', 'kt', 'nguoi', coalesce((cu.w).cod_xl_nguoi, pt_kt), 'han', (cu.w).cod_xl_han, 'khoa', cu.ma_van_don || ':' || cu.cod_lech, 'nd', cu.ma_van_don || ': lệch COD ' || vh__tien(cu.cod_lech)); end if;
        if cu.kien is not null and cu.kien_hang > 0 and cu.kien_hang <> cardinality(cu.kien) then
          cs := cs || jsonb_build_object('ma', 'thieu_kien', 'muc', 'do', 'bp', 'kho', 'nguoi', pt_kho, 'khoa', cu.ma_van_don || ':' || cu.kien_hang || '/' || cardinality(cu.kien), 'nd', cu.ma_van_don || ': hãng nhận ' || cu.kien_hang || '/' || cardinality(cu.kien) || ' kiện'); end if;
      end if;
    end loop;
  end if;
  if so > 1 then ht := n_giao || '/' || so || ' mã đã giao'; ht_noi := null; elsif so = 0 then ht := d.vc_tt; ht_luc := d.vc_luc; ht_lo := d.vc_tt_id in (6, 7, 11, 17); end if;
  api := coalesce(hang1, d.hang_vc) in ('nhattin', 'ghn', 'viettelpost');
  -- hạn từng việc
  if b = 'cho_dong' then h_nhan := vh__cong_gio(d.len_luc, (c ->> 'chua_tiep_nhan')::int, c); end if;
  h_dong := coalesce(vh__gio(d.ct #>> '{nhan,du_kien}'), case when vh__ngay(d.ct #>> '{yc,ngay_xuat}') is not null then (vh__ngay(d.ct #>> '{yc,ngay_xuat}') + (c ->> 'den')::time) at time zone 'Asia/Ho_Chi_Minh' end);
  if b = 'da_dong' then h_dat := vh__cong_gio(vh__gio(d.buoc_luc ->> 'da_dong'), (c ->> 'chua_dat_xe')::int, c); end if;
  h_lay := coalesce(vh__gio(d.ct #>> '{dat_vc,hen_giao}'), vh__gio(d.ct #>> '{dat_vc,du_kien_lay}')); h_lay2 := h_lay + make_interval(mins => (c ->> 'xe_chua_lay')::int);
  h_giao := coalesce(w_du_kien, case when d.hang_vc = 'tugiao' then vh__gio(d.ct #>> '{dat_vc,hen_giao}') end);
  v_soan := b in ('da_nhan', 'da_dieu_chuyen', 'cho_dong') and exists (select 1 from vh_tep t where t.ma_dh = d.ma_dh and t.giai_doan = 'dong');   -- đã có ảnh / video đóng = đang soạn
  cho_dong := not v_soan and (b = 'da_dieu_chuyen' or (b = 'da_nhan' and not v_can_dc) or (b = 'cho_dong' and ch));

  -- việc tiếp theo – đầu mối (mục V)
  case
    when b = 'huy' then viec := 'Đã huỷ trên Kiot'; bp := null; nut := 'Xem';
    when d.van_de is not null then viec := 'Xử lý sự cố và hẹn cập nhật'; ng := nullif(d.van_de ->> 'nguoi_xl', ''); bp := vh__bp_ten(ng); v_han := vh__gio(d.van_de ->> 'hen'); nut := 'Xử lý';
    when pt = 'giao' and (b in ('cho_dong', 'da_dieu_chuyen', 'da_dong') or (bv = 'da_nhan' and not v_can_dc)) then viec := 'Chuẩn bị hàng, phân công giao'; bp := 'kho'; v_han := h_dong; nut := 'Chuẩn bị';
    when pt = 'giao' and b = 'da_dat_vc' then viec := 'Xác nhận xuất phát'; bp := 'kho'; ng := pt_giao; v_han := h_lay; nut := 'Xuất phát';
    when pt = 'giao' and vh__nhom7(b) then viec := 'Xác nhận kết quả giao hàng'; bp := 'kho'; ng := pt_giao; v_han := h_giao; nut := 'Kết quả';
    when pt = 'nhaxe' and b in ('da_dong', 'da_dat_vc') then viec := 'Gửi nhà xe / chành xe'; bp := 'kho'; ng := nullif(d.ct #>> '{dong,nguoi_gui}', ''); v_han := h_dat; nut := 'Gửi nhà xe';
    when b = 'cho_dong' and ch then viec := 'Đóng hàng tại cửa hàng'; bp := 'kho'; v_han := h_dong; nut := 'Đóng hàng';
    when b = 'cho_dong' then viec := 'Tiếp nhận và phân công'; bp := 'kho'; v_han := h_nhan; nut := 'Tiếp nhận';
    when bv = 'da_nhan' then viec := case when nb then 'Soạn hàng' else 'Soạn hàng hoặc lập phiếu chuyển' end; bp := 'kho'; v_han := h_dong; nut := case when v_can_dc and vh__xem_dc() then 'Lập phiếu' else 'Đóng hàng' end;
    when b = 'dieu_chuyen' then viec := 'Theo dõi hàng về'; bp := 'kho'; ng := nullif(d.ct #>> '{dc,xu_ly}', ''); v_han := h_dong; nut := 'Hàng về';
    when b = 'da_dieu_chuyen' then viec := 'Kiểm tra và đóng hàng'; bp := 'kho'; v_han := h_dong; nut := 'Đóng hàng';
    when b = 'da_dong' and nb then viec := 'Bàn giao chuyển đi'; bp := 'kho'; nut := 'Bàn giao';
    when b = 'da_dong' then viec := 'Đặt vận chuyển'; bp := 'kt'; v_han := h_dat; nut := 'Đặt xe';
    when b = 'da_dat_vc' then viec := 'Chờ lấy, bàn giao và ký nhận'; bp := 'kho'; v_han := h_lay; nut := 'Bàn giao';
    when vh__nhom7(b) and nb then viec := 'Chờ cơ sở nhận trên Kiot'; bp := 'kho'; nut := 'Xem';
    when vh__nhom7(b) and not du then viec := 'Bàn giao kiện còn lại'; bp := 'kho'; v_han := h_lay; nut := 'Giao tiếp';
    when b = 'da_giao' or v_tu then viec := 'Xác nhận đủ kiện và tình trạng'; bp := 'kd'; v_han := coalesce(w_giao_luc, vh__gio(d.buoc_luc ->> 'da_giao')) + make_interval(mins => (c ->> 'chua_xac_nhan')::int); nut := 'Xác nhận';
    when vh__nhom7(b) and w_dang then viec := 'Liên hệ khách nhận hàng'; bp := 'kd'; v_han := h_giao; nut := 'Liên hệ khách';
    when vh__nhom7(b) and not api then viec := 'Theo dõi hành trình, xác nhận khách nhận'; bp := 'kd'; v_han := h_giao; nut := 'Xác nhận';
    when vh__nhom7(b) then viec := 'Theo dõi hành trình'; bp := 'kt'; v_han := h_giao; nut := 'Theo dõi';
    when b = 'khach_nhan' then viec := 'Hoàn thành giao nhận'; bp := case when nb then 'kho' else 'kd' end; nut := 'Xem';
    else viec := 'Hàng hoàn về'; bp := 'kho'; nut := 'Xem';
  end case;
  if ng is null and d.van_de is null then ng := case bp when 'kho' then pt_kho when 'kt' then pt_kt when 'kd' then pt_kd end; end if;

  -- cảnh báo (mục VI)
  if b not in ('huy') and not d.mau then
    if d.van_de is not null then cs := cs || jsonb_build_object('ma', 'van_de', 'muc', 'do', 'bp', bp, 'nguoi', ng, 'han', coalesce(d.van_de ->> 'hen', d.van_de ->> 'luc'), 'nd', left(d.van_de ->> 'nd', 160), 'khoa', coalesce(d.van_de ->> 'luc', '')); end if;
    if b = 'cho_dong' and not ch and h_nhan < now_ then cs := cs || jsonb_build_object('ma', 'chua_tiep_nhan', 'muc', 'cam', 'bp', 'kho', 'nguoi', pt_kho, 'han', h_nhan); end if;
    if (b in ('da_nhan', 'dieu_chuyen', 'da_dieu_chuyen') or (b = 'cho_dong' and ch)) and h_dong + make_interval(mins => (c ->> 'chua_dong')::int) < now_ then cs := cs || jsonb_build_object('ma', 'chua_dong', 'muc', 'do', 'bp', 'kho', 'nguoi', pt_kho, 'han', h_dong); end if;
    if b = 'da_dong' and not nb and h_dat < now_ then cs := cs || jsonb_build_object('ma', 'chua_dat_xe', 'muc', 'cam', 'bp', case when pt is null then 'kt' else 'kho' end, 'nguoi', case when pt is null then pt_kt else pt_kho end, 'han', h_dat); end if;
    if pt = 'giao' and b = 'da_dat_vc' and h_lay + make_interval(mins => (c ->> 'qua_hen')::int) < now_ then cs := cs || jsonb_build_object('ma', 'qua_hen', 'muc', 'do', 'bp', 'kho', 'nguoi', pt_giao, 'han', h_lay, 'nd', 'Chưa xuất phát'); end if;
    if pt is null and (b = 'da_dat_vc' or (vh__nhom7(b) and not du)) and not nb and h_lay2 < now_ then cs := cs || jsonb_build_object('ma', 'xe_chua_lay', 'muc', 'do', 'bp', 'kt', 'nguoi', pt_kt, 'han', h_lay2); end if;
    if not nb and (vh__nhom7(b) or b = 'khach_nhan') then
      if vh__nhom7(b) and b <> 'da_giao' and h_giao + make_interval(mins => (c ->> 'qua_hen')::int) < now_ then cs := cs || jsonb_build_object('ma', 'qua_hen', 'muc', 'do', 'bp', case when pt = 'giao' then 'kho' else 'kt' end, 'nguoi', case when pt = 'giao' then pt_giao else pt_kt end, 'han', h_giao); end if;
      if (b = 'da_giao' or v_tu) and v_han < now_ then cs := cs || jsonb_build_object('ma', 'chua_xac_nhan', 'muc', 'cam', 'bp', 'kd', 'nguoi', pt_kd, 'han', v_han); end if;
      if so > 0 and d.ct #> '{yc,cod}' is not null and w_cod is not null and w_cod <> vh__so(d.ct #>> '{yc,cod}') then
        cs := cs || jsonb_build_object('ma', 'lech_cod', 'muc', 'do', 'bp', 'kt', 'nguoi', pt_kt, 'khoa', 'yc:' || w_cod, 'nd', 'COD vận đơn ' || vh__tien(w_cod) || ', yêu cầu ' || vh__tien(vh__so(d.ct #>> '{yc,cod}'))); end if;
      if so > 1 then select count(*) into v_gan from vh_kien k where k.ma_dh = d.ma_dh and not exists (select 1 from vh_kien_vd x where x.ma_kien = k.ma_kien and x.den_luc is null);
        if v_gan > 0 then cs := cs || jsonb_build_object('ma', 'thieu_kien', 'muc', 'do', 'bp', 'kho', 'nguoi', pt_kho, 'khoa', 'gan:' || v_gan, 'nd', v_gan || ' kiện chưa gắn vận đơn'); end if; end if;
      if coalesce(d.ct #>> '{nhan_hang,tinh_trang}', 'du') <> 'du' and b <> 'khach_nhan' then
        cs := cs || jsonb_build_object('ma', 'thieu_kien', 'muc', 'do', 'bp', 'kho', 'nguoi', pt_kho, 'khoa', 'nhan:' || d.kien_nhan, 'nd', 'Khách nhận ' || d.kien_nhan || '/' || n || ' kiện (' || case d.ct #>> '{nhan_hang,tinh_trang}' when 'thieu' then 'thiếu kiện' when 'hong' then 'hư hỏng' when 'sai' then 'giao sai' else 'khác' end || ')'); end if;
    end if;
    -- bỏ loại đã tắt trong cấu hình + chênh lệch đã có kết quả xử lý; kèm nguyên nhân / hẹn / kết quả đã ghi
    if cs <> '[]' then select coalesce(jsonb_agg(e || jsonb_strip_nulls(jsonb_build_object('id', s.id, 'nguyen_nhan', s.nguyen_nhan, 'hen', s.hen_luc, 'ket_qua', s.ket_qua, 'nguoi', coalesce(s.nguoi, e ->> 'nguoi')))
             order by (e ->> 'ma' = 'van_de') desc, (e ->> 'muc' = 'do') desc, e ->> 'han'), '[]') into cs
    from jsonb_array_elements(cs) e
    left join lateral (select * from vh_canh_so s where s.ma_dh = d.ma_dh and s.canh = e ->> 'ma' and s.khoa = coalesce(e ->> 'khoa', '') and (s.dong_luc is null or s.bo_qua) order by s.id desc limit 1) s on true
    where not coalesce(s.bo_qua, false) and not c -> 'tat' @> to_jsonb(e ->> 'ma'); end if;
  end if;

  if so = 0 then w_cuoc := vh__so(d.ct #>> '{dat_vc,cuoc}'); end if;
  if w_cod is null then w_cod := coalesce(vh__so(d.ct #>> '{dat_vc,cod}'), vh__so(d.ct #>> '{yc,cod}')); end if;
  if w_codtt is null then w_codtt := case when w_cod = 0 then 'khong' when w_cod > 0 then 'chua_thu' end; end if;
  if w_kg is null and n > 0 then select sum(kg) into w_kg from vh_kien where ma_dh = d.ma_dh; end if;
  return jsonb_strip_nulls(jsonb_build_object('pt', pt, 'b', bv, 'viec', viec, 'bp', bp, 'nguoi', ng, 'han', v_han, 'nut', nut, 'canh', cs, 'n', nullif(n, 0), 'giao', d.kien_giao, 'nhan', d.kien_nhan, 'du', du, 'mot_phan', n > 0 and d.kien_giao > 0 and not du,
    'cho_dong', cho_dong, 'cho_giao', b in ('da_dong', 'da_dat_vc') and d.kien_giao = 0, 'soan', v_soan,
    'qua_han', not du and exists (select 1 from jsonb_array_elements(cs) e where e ->> 'ma' in ('chua_tiep_nhan', 'chua_dong', 'chua_dat_xe', 'xe_chua_lay')),
    'kg', w_kg, 'mvd', d.ma_van_don, 'so_vd', so, 'hang', coalesce(d.hang_vc, hang1), 'nhieu_hang', nhieu_hang, 'giao_luc', case when d.kien_giao > 0 or du then (select max(luc) from vh_giao g where g.ma_dh = d.ma_dh and not g.huy) end,
    'hen_lay', case when d.kien_giao = 0 then h_lay end, 'ht', ht, 'ht_noi', ht_noi, 'ht_luc', ht_luc, 'ht_lo', ht_lo, 'cuoc', w_cuoc, 'cuoc_dat', w_dat, 'cuoc_tt', w_tt,
    'chiu', coalesce(w_chiu, nullif(d.ct #>> '{dat_vc,chiu_phi}', ''), nullif(d.ct #>> '{dat_vc,tra_cuoc}', ''), nullif(d.ct #>> '{yc,tra_cuoc}', '')), 'cod', w_cod, 'cod_tt', w_codtt));
end $function$;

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
        else vh__chan(me, d, array[t ->> 'bp'], case nut when 'Tiếp nhận' then 'nhan' when 'Lập phiếu' then 'dc' when 'Hàng về' then 'dc_xong' when 'Đóng hàng' then 'dong' when 'Đặt xe' then 'dat_vc' when 'Bàn giao' then 'ban_giao' when 'Giao tiếp' then 'ban_giao' else 'nhan_hang' end, p_cs, p_sale) end;
      if r is null then t := t || '{"toi":true}'; elsif r <> '' and vh__co_bp(coalesce(t ->> 'bp', '')) then t := t || jsonb_build_object('ly_do', r); end if;
    end if;
  end if;
  if jsonb_array_length(coalesce(t -> 'canh', '[]')) > 0 then
    select jsonb_agg(case when ql or vh__chan_canh(me, d, e ->> 'ma', e ->> 'bp', e ->> 'nguoi', p_cs, p_sale) is null then e || '{"lam":true}' else e end order by o) into cs from jsonb_array_elements(t -> 'canh') with ordinality z(e, o);
    t := t || jsonb_build_object('canh', cs);
  end if;
  return t;
end $function$;

CREATE OR REPLACE FUNCTION public.vh__tvc_duoc(p_viec text, d vh_don, p_cs text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t text := vh__ten(); n vh_nhan_su; ng text := nullif(d.ct #>> '{dat_vc,nguoi_giao}', '');
begin
  if vh__co_bp('ql') then return null; end if;
  if t is null then return 'Cần đăng nhập tài khoản riêng'; end if;
  if p_viec = 'giao' then return case when ng is null then 'Đơn chưa phân công người giao' when ng is distinct from t then 'Đơn này phân công cho ' || ng || ' — chỉ người đó hoặc Quản lý xác nhận được' end; end if;
  if vh__tu_dong_dx(d, t, 'dong') or (p_viec = 'gui' and t in (d.ct #>> '{dong,nguoi_gui}', d.ct #>> '{dat_vc,nguoi_gui}')) or t = any (regexp_split_to_array(coalesce(d.ct #>> '{nhan,phan_cong}', ''), '\s*,\s*')) then return null; end if;   -- người đề xuất hoặc người được phân công
  if not vh__co_bp('kho') then return 'Việc này của nhân viên cửa hàng'; end if;
  select * into n from vh_nhan_su where ten = t and dang_lam limit 1;
  if n.don_vi ~* 'Chánh Tâm' and p_cs !~* 'Chánh Tâm' or n.don_vi ~* 'Hiền Th' and p_cs !~* 'Hiền Th' or n.don_vi ~* 'Shidai' and p_cs !~* 'Shidai' then return 'Đơn của ' || coalesce(nullif(p_cs, ''), 'cơ sở khác') || ' — nhân viên ' || n.don_vi || ' không làm được'; end if;
  if p_viec = 'phan_cong' and n.chuc_danh ~* 'giao vận' then return 'Chuẩn bị hàng và phân công là việc của nhân viên cửa hàng'; end if;
  return vh__chan(vh__tb_toi(), d, '{kho}', case p_viec when 'phan_cong' then 'dong' else 'ban_giao' end, p_cs);
end $function$;

CREATE OR REPLACE FUNCTION public.vh__vc_ghi_sv(p_ma_van_don text, p_tt_id integer, p_tt text, p_du_kien timestamp with time zone, p_ls jsonb, p_loi text, p_tinh_nhan text DEFAULT NULL::text, p_ngay_lay timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ref text DEFAULT NULL::text, p_luc timestamp with time zone DEFAULT NULL::timestamp with time zone, p_nt jsonb DEFAULT NULL::jsonb, p_ls_them jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v vh_vd; d vh_don; moi text; v_luc timestamptz; v_ten text; kq text; v_moi_hon boolean := true; v_ls jsonb; x record; v_ds int[];
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_ma_van_don)) for update;
  if v.ma_van_don is null then return jsonb_build_object('khong_thay', true); end if;
  v_ten := case v.hang_vc when 'ghn' then 'GHN (tự động)' when 'viettelpost' then 'Viettel Post (tự động)' else 'Nhất Tín (tự động)' end;
  if p_loi is not null then
    update vh_vd set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don;
    update vh_don set vc_kiem = now(), vc_loi = left(p_loi, 200) where ma_van_don = v.ma_van_don and hang_vc = v.hang_vc;
    return jsonb_build_object('loi', p_loi);
  end if;
  v_ls := p_ls;
  if p_ls_them is not null and p_ls_them ->> 'luc' is not null then
    v_moi_hon := v.vc_luc is null or (p_ls_them ->> 'luc')::timestamptz >= v.vc_luc;   -- webhook có thể về lệch thứ tự
    select coalesce(jsonb_agg(e order by (e ->> 'luc')::timestamptz), '[]') into v_ls from (
      select distinct on (e ->> 'luc', e ->> 'ma') e from jsonb_array_elements(coalesce(v.vc_ls, '[]') || jsonb_build_array(p_ls_them)) e) z;
  end if;
  if v_ls is not null then select max((e ->> 'luc')::timestamptz) into v_luc from jsonb_array_elements(v_ls) e; end if;
  v_luc := coalesce(v_luc, p_luc, v.vc_luc);
  update vh_vd set vc_kiem = now(), vc_loi = null,
                   vc_tt_id = case when v_moi_hon then coalesce(p_tt_id, vc_tt_id) else vc_tt_id end,
                   vc_tt = case when v_moi_hon then coalesce(left(p_tt, 120), vc_tt) else vc_tt end,
                   vc_du_kien = coalesce(p_du_kien, vc_du_kien), vc_ls = coalesce(v_ls, vc_ls), vc_luc = v_luc,
                   tinh_nhan = coalesce(nullif(left(p_tinh_nhan, 60), ''), tinh_nhan),
                   ngay_lay = case when p_ls_them is not null then least(ngay_lay, p_ngay_lay) else coalesce(p_ngay_lay, ngay_lay) end,
                   ref_code = coalesce(nullif(left(p_ref, 60), ''), ref_code),
                   nt = case when p_nt is null then nt when v_moi_hon or nt is null then p_nt else nt end,
                   so_kien = coalesce(case when p_nt ->> 'package_no' ~ '^\d{1,4}$' then (p_nt ->> 'package_no')::int end, so_kien)
  where ma_van_don = v.ma_van_don returning * into v;
  if v.ma_dh is null and v.ref_code is not null and exists (select 1 from vh__ko() where code = upper(v.ref_code) and kiot_da_xoa is null) then
    update vh_vd set ma_dh = upper(v.ref_code) where ma_van_don = v.ma_van_don;
  end if;
  for d in select * from vh_don where ma_dh = (select w.ma_dh from vh_van_don w where w.ma_van_don = v.ma_van_don and w.hieu_luc) and not mau for update loop
    if d.ma_van_don = v.ma_van_don then
      update vh_don set vc_kiem = now(), vc_loi = null, vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_du_kien = v.vc_du_kien, vc_ls = v.vc_ls, vc_luc = v.vc_luc where ma_dh = d.ma_dh;
    end if;
    kq := d.buoc;
    if d.buoc in ('da_dat_vc', 'da_gui', 'dang_giao') or (d.buoc in ('hoan', 'da_giao') and d.cap_nhat_boi like '%(tự động)') or (d.buoc = 'khach_nhan' and d.ct #>> '{nhan_hang,tu_dong}' = 'true' and coalesce(v.vc_tt_id, 0) <> 4) then
      -- hãng đã lấy hàng: kiện của vận đơn này coi như đã bàn giao lúc hãng lấy
      if v.vc_tt_id in (3, 4, 7, 9, 10, 11, 13, 15, 16) then
        select array_agg(k.so) into v_ds from vh_kien_vd q join vh_kien k using (ma_kien) where q.ma_van_don = v.ma_van_don and q.den_luc is null and k.giao_luc is null;
        if v_ds is not null then perform vh__giao(d.ma_dh, v_ds, v_ten, null, v_ten, 'tu_dong', coalesce(v.ngay_lay, v.vc_luc, now())); end if;
      end if;
      select bool_and(coalesce(y.vc_tt_id, 0) = 4) giao, bool_and(coalesce(y.vc_tt_id, 0) in (9, 10, 16)) hoan, bool_or(y.vc_tt_id in (3, 4, 7, 9, 10, 11, 13, 15, 16)) di,
             exists (select 1 from vh_kien k where k.ma_dh = d.ma_dh and k.giao_luc is null) thieu
        into x from vh_van_don w left join vh_vd y using (ma_van_don) where w.ma_dh = d.ma_dh and w.hieu_luc;
      moi := case when x.giao and not x.thieu then 'da_giao' when x.hoan and not x.thieu then 'hoan' when x.di then 'dang_giao' end;
      if moi is not null and moi <> d.buoc then
        perform set_config('vh.tay', case when exists (select 1 from vh_kien where ma_dh = d.ma_dh) then '1' else '' end, true);   -- có mã kiện: chỉ tính kiện của vận đơn này
        update vh_don set buoc = moi, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = d.ma_dh;
        perform set_config('vh.tay', '', true);
        insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
        values (d.ma_dh, moi, v.hang_vc, v.ma_van_don, v.vc_tt, v_ten, v.hang_vc, least(coalesce(v.vc_luc, now()), now()));
        kq := moi;
        -- 28/12: hãng giao xong hết thì đơn tự hoàn thành, trừ khi đang có sự cố hoặc đã ghi khách nhận thiếu. ct.nhan_hang.tu_dong = còn chờ người đề xuất xác nhận
        if moi = 'da_giao' and d.van_de is null and coalesce(d.ct #>> '{nhan_hang,tinh_trang}', 'du') = 'du' then
          update vh_kien set nhan_luc = coalesce(nhan_luc, v.vc_luc, now()), nhan_tt = 'du', nhan_boi = coalesce(nhan_boi, v_ten) where ma_dh = d.ma_dh;
          update vh_don set buoc = 'khach_nhan', cap_nhat_luc = now(), cap_nhat_boi = v_ten, ct = coalesce(ct, '{}') || jsonb_build_object('nhan_hang', coalesce(ct -> 'nhan_hang', '{}') || jsonb_build_object('luc', coalesce(vh__hang_giao(d.ma_dh), v.vc_luc, now()), 'tu_dong', true)) where ma_dh = d.ma_dh;
          perform vh__giao_tinh(d.ma_dh);
          insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc) values (d.ma_dh, 'khach_nhan', v.hang_vc, v.ma_van_don, 'Tự hoàn thành theo hãng', v_ten, v.hang_vc, least(coalesce(v.vc_luc, now()), now()));
          kq := 'khach_nhan';
        end if;
      end if;
    end if;
    perform vh__canh_ghi(d.ma_dh);
  end loop;
  return jsonb_build_object('buoc', kq, 'tt', v.vc_tt, 'hang', v.hang_vc, 'can_ghep', (select ma_dh is null and goi_y_luc is null from vh_vd where ma_van_don = v.ma_van_don));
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
  k := concat_ws('|', case when b in ('huy', 'khach_nhan', 'hoan') then b end, t ->> 'viec', d.van_de ->> 'luc'); doi := k is distinct from m.viec;
  ten_viec := case nut when 'Tiếp nhận' then 'Tiếp nhận đơn' when 'Lập phiếu' then 'Lập phiếu điều chuyển' when 'Hàng về' then 'Theo dõi hàng điều chuyển về' when 'Đặt xe' then 'Đặt vận chuyển' when 'Bàn giao' then 'Bàn giao vận chuyển'
    when 'Giao tiếp' then 'Bàn giao kiện còn lại' when 'Xác nhận' then 'Xác nhận khách đã nhận' when 'Liên hệ khách' then 'Liên hệ khách nhận hàng' when 'Theo dõi' then 'Theo dõi vận đơn' when 'Xử lý' then 'Xử lý sự cố' when 'Đóng hàng' then 'Đóng hàng'
    when 'Chuẩn bị' then 'Chuẩn bị hàng, phân công giao' when 'Xuất phát' then 'Xác nhận xuất phát' when 'Kết quả' then 'Xác nhận kết quả giao hàng' when 'Gửi nhà xe' then 'Gửi nhà xe / chành xe' else t ->> 'viec' end;
  nd := concat_ws(' · ', p_ma, dv, 'Hạn ' || vh__tb_gio(han));

  -- ai phải làm việc đang chờ: người được giao; chưa giao thì cả bộ phận ở cơ sở của đơn
  if (b not in ('huy', 'khach_nhan') or (b = 'khach_nhan' and nut = 'Xác nhận')) and (coalesce(nut, 'Xem') <> 'Xem' or b = 'hoan') then
    v_ten := case when d.van_de is not null then t ->> 'nguoi'
      when nut = 'Đóng hàng' then coalesce(nullif(d.ct #>> '{nhan,phan_cong}', ''), t ->> 'nguoi')
      when nut in ('Bàn giao', 'Giao tiếp') and d.hang_vc = 'tugiao' then coalesce(nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''), t ->> 'nguoi')
      when nut in ('Bàn giao', 'Giao tiếp') then coalesce(nullif(d.ct #>> '{dat_vc,nguoi_gui}', ''), nullif(d.ct #>> '{dong,nguoi_gui}', ''), t ->> 'nguoi')
      else t ->> 'nguoi' end;
    nhan := vh__tb_nick(v_ten);
    if d.van_de is null then nhan := array(select x from unnest(nhan) x where string_to_array(vh__bp_nick(x), ',') && array[coalesce(nullif(bp, ''), 'kho'), 'ql']); end if;
    if nhan = '{}' then nhan := vh__tb_bp(coalesce(nullif(bp, ''), 'kho'), case when bp in ('kd', 'kt') then dv else dk end, nut in ('Bàn giao', 'Giao tiếp', 'Xuất phát', 'Kết quả', 'Gửi nhà xe'));
      if nut = 'Đặt xe' then nhan := nhan || vh__tb_ql(dk); end if; end if;   -- bước 06: Quản lý kho hoặc Kế toán (anh 28/12)
  end if;

  -- phân công: người vừa được thêm vào 1 vai của đơn
  ng := jsonb_strip_nulls(jsonb_build_object('Phụ trách kho', nullif(d.ct #>> '{nhan,ql}', ''), 'Xử lý điều chuyển', nullif(d.ct #>> '{dc,xu_ly}', ''), 'Đóng hàng', nullif(d.ct #>> '{nhan,phan_cong}', ''), 'Đi giao hàng', nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''),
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

CREATE OR REPLACE FUNCTION public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don; o vh_don; k text; g jsonb; v_so int[]; v_n int;
        v_ten text; v_id text; v_kien int; v_gc text; v_ct jsonb; v_vd jsonb; v_ghi text; v_hang text; v_mvd text; i int; v_cs text; v_sale text; v_kiem boolean; v_luc timestamptz; v_mo boolean;
        tt constant text[] := array['cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao','da_giao','khach_nhan','hoan'];
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được — cần mã KHO'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  v_id  := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
  if vh__ten() is null then perform set_config('vh.ten', v_ten, true); end if;
  perform set_config('vh.tay', '1', true);   -- bàn giao kiện ghi ở dưới, trigger không tự giao đủ
  if jsonb_typeof(p_ds) <> 'array' or jsonb_array_length(p_ds) = 0 then raise exception 'Danh sách trống'; end if;
  if jsonb_array_length(p_ds) > 500 then raise exception 'Tối đa 500 đơn / lần'; end if;
  for e in select * from jsonb_array_elements(p_ds) loop
    v_ma := upper(trim(coalesce(e ->> 'ma', ''))); v_buoc := e ->> 'buoc';
    if v_buoc is null or not v_buoc = any (tt) then raise exception 'Bước không hợp lệ: %', coalesce(v_buoc, '(trống)'); end if;
    if not vh__xem_dc() and (v_buoc in ('dieu_chuyen', 'da_dieu_chuyen') or coalesce(e -> 'ct' ?| array['dc', 'dc_xong'], false)) then raise exception 'Bước 03, 04 (điều chuyển) là việc của Kho / Kế toán'; end if;
    v_kien := null;
    if e ? 'so_kien' then
      if coalesce(e ->> 'so_kien', '') !~ '^\d{1,3}$' or (e ->> 'so_kien')::int < 1 then raise exception 'Số kiện phải từ 1 đến 999'; end if;
      v_kien := (e ->> 'so_kien')::int;
    end if;
    v_ct := case when jsonb_typeof(e -> 'ct') = 'object' then e -> 'ct' end;
    if v_ct is not null and length(v_ct::text) > 6000 then raise exception 'Thông tin bước quá dài'; end if;
    if v_ct is not null and exists (select 1 from jsonb_object_keys(v_ct) x where x not in ('yc', 'nhan', 'dc', 'dc_xong', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang')) then raise exception 'Thông tin bước không hợp lệ'; end if;
    if v_buoc = 'da_dieu_chuyen' and v_ct ? 'dc_xong' and coalesce(v_ct #>> '{dc_xong,da_nhan}', '') <> 'true' then raise exception 'Tích ô Đã nhận hàng rồi mới hoàn tất điều chuyển (chưa thấy ô thì tải lại trang)'; end if;
    v_vd := case when jsonb_typeof(e -> 'van_de') = 'object' then e -> 'van_de' end;
    if v_vd is not null and (coalesce(trim(v_vd ->> 'nd'), '') = '' or length(v_vd::text) > 2000) then raise exception 'Nhập nội dung vấn đề'; end if;
    d := null; o := null;
    select * into o from vh_don where ma_dh = v_ma for update;
    if o.ma_dh is null then khong := khong || v_ma; continue; end if;
    if o.mau then raise exception 'Đơn % là ĐƠN MẪU — không sửa được', v_ma; end if;
    v_cs := null; v_sale := null; v_kiem := false; select k0.branch_name, k0.sold_by_name into v_cs, v_sale from vh__ko() k0 where k0.code = v_ma and k0.kiot_da_xoa is null order by k0.modified_date desc nulls last limit 1;
    -- cửa hàng tự vận chuyển: các bước gộp ghi qua vh_tvc_viec (đủ kiện, tiền, người, ảnh), không đi lối này
    if vh__pt(o.ct) is not null and ((v_buoc <> o.buoc and (v_buoc in ('da_dat_vc', 'da_gui', 'dang_giao', 'da_giao') or (vh__pt(o.ct) = 'giao' and v_buoc in ('da_dong', 'khach_nhan'))))
       or coalesce(v_ct ?| array['dat_vc', 'ban_giao'], false) or (vh__pt(o.ct) = 'giao' and coalesce(v_ct ? 'nhan_hang', false)) or e ? 'hang_vc' or e ? 'ma_van_don') then
      raise exception 'Đơn % do cửa hàng tự vận chuyển — tải lại trang (F5) để dùng biểu mẫu mới', v_ma; end if;
    if not vh__xem_dc() then
      if o.loai = 'khach' and ((o.buoc = 'dieu_chuyen' and v_buoc <> 'da_nhan') or (o.buoc = 'da_dieu_chuyen' and v_buoc = 'cho_dong')
         or (o.buoc = 'da_nhan' and coalesce(o.ct #>> '{nhan,dieu_chuyen}', '') = 'true' and v_buoc not in ('cho_dong', 'da_nhan'))) then
        raise exception 'Đơn % đang chờ điều chuyển hàng về — chưa làm bước này được', v_ma;
      end if;
      if v_buoc = 'da_nhan' and o.buoc in ('dieu_chuyen', 'da_dieu_chuyen') then v_buoc := o.buoc; end if;
      if v_ct ? 'nhan' and o.ct #> '{nhan,tu_cs}' is not null then v_ct := jsonb_set(v_ct, '{nhan,tu_cs}', o.ct #> '{nhan,tu_cs}'); end if;
    end if;
    -- quyền: đổi bước theo bộ phận của bước; sửa thông tin theo bộ phận của bước đó; phiếu nội bộ do Kho làm
    -- đơn tự hoàn thành theo hãng mà khách nhận thiếu / hỏng: người đề xuất mở lại đơn (về da_giao)
    v_mo := coalesce(o.buoc = 'khach_nhan' and v_buoc = 'da_giao' and o.ct #>> '{nhan_hang,tu_dong}' = 'true' and coalesce(v_ct #>> '{nhan_hang,tinh_trang}', 'du') <> 'du', false);
    if v_buoc <> o.buoc then
      if array_position(tt, v_buoc) < array_position(tt, o.buoc) and not vh__co_bp('ql') and not v_mo then
        raise exception 'Đơn % đã sang bước sau — tải lại trang; đưa đơn lùi bước chỉ Quản lý làm được', v_ma; end if;
      perform vh__can(o, case when o.loai = 'nb' then array['kho'] when v_mo then '{kd}' else vh__bp_buoc(v_buoc) end, case when v_mo then 'nhan_hang' else vh__khoa_buoc(v_buoc) end, 'Bước này', v_cs, v_sale); v_kiem := true;
      if not vh__co_bp('ql') and not (case o.buoc when 'cho_dong' then v_buoc = 'da_nhan' or (v_buoc = 'da_dong' and o.ct #>> '{yc,noi_dong}' = 'cua_hang')
          when 'da_nhan' then v_buoc in ('dieu_chuyen', 'da_dong') when 'dieu_chuyen' then v_buoc = 'da_dieu_chuyen' when 'da_dieu_chuyen' then v_buoc = 'da_dong'
          when 'da_dong' then v_buoc = 'da_dat_vc' or (o.loai = 'nb' and v_buoc = 'da_gui') when 'da_dat_vc' then v_buoc = 'da_gui' else true end) then
        raise exception 'Đơn % chưa tới bước này — làm lần lượt theo 8 bước', v_ma; end if;
    end if;
    for k in select jsonb_object_keys(coalesce(v_ct, '{}')) loop perform vh__can(o, case when o.loai = 'nb' then array['kho'] else vh__bp_buoc(k) end, k, 'Sửa thông tin bước này', v_cs, v_sale); v_kiem := true; end loop;
    if e ? 'so_kien' or e ? 'nguoi_kiem' then perform vh__can(o, '{kho}', 'dong', 'Số kiện, kiểm hàng', v_cs, v_sale); v_kiem := true; end if;
    if e ? 'hang_vc' or e ? 'ma_van_don' then perform vh__can(o, case when v_buoc = 'da_gui' and o.ma_van_don is null then '{kho,kt}' else '{kt}' end::text[], case when v_buoc = 'da_gui' then 'ban_giao' else 'dat_vc' end, 'Hãng và mã vận đơn', v_cs, v_sale); v_kiem := true; end if;
    -- sự cố: đóng / ghi đè sự cố đang mở chỉ người được giao xử lý hoặc Quản lý. Báo sự cố mới: ai cũng báo được
    if o.van_de is not null and ((e ->> 'xong_van_de') = 'true' or v_vd is not null) then v_ghi := vh__chan_vd(vh__tb_toi(), o, v_cs, v_sale); if v_ghi is not null then raise exception '%: %', v_ma, v_ghi; end if; v_kiem := true; end if;
    if not v_kiem and v_vd is null and not e ? 'giao' then perform vh__can(o, '{kho,kt,kd}', vh__khoa_buoc(o.buoc), 'Ghi chú đơn', v_cs, v_sale); end if;
    perform vh__dang_lam(concat_ws(',', case when v_ct #>> '{nhan,ql}' is distinct from o.ct #>> '{nhan,ql}' then v_ct #>> '{nhan,ql}' end, case when v_ct #>> '{nhan,phan_cong}' is distinct from o.ct #>> '{nhan,phan_cong}' then v_ct #>> '{nhan,phan_cong}' end,
      case when v_ct #>> '{dat_vc,nguoi_giao}' is distinct from o.ct #>> '{dat_vc,nguoi_giao}' then v_ct #>> '{dat_vc,nguoi_giao}' end,
      case when v_ct #>> '{dc,xu_ly}' is distinct from o.ct #>> '{dc,xu_ly}' then v_ct #>> '{dc,xu_ly}' end, v_vd ->> 'nguoi_xl'));
    -- cửa hàng tự đóng: bước 05 phải đủ thông tin mới qua bước (góp ý 28/12)
    if v_buoc = 'da_dong' and o.buoc <> 'da_dong' and array_position(tt, o.buoc) < array_position(tt, 'da_dong') and o.loai <> 'nb' and o.ct #>> '{yc,noi_dong}' = 'cua_hang' then
      v_ghi := concat_ws(', ', case when coalesce(v_kien, o.so_kien) is null then 'số kiện' end, case when coalesce(v_ct #>> '{dong,nguoi_dong}', '') = '' then 'người đóng hàng' end,
        case when vh__pt(o.ct) = 'nhaxe' and coalesce(v_ct #>> '{dong,nguoi_gui}', '') = '' then 'người gửi hàng ra chành xe' end,
        case when not vh__du_kt(v_ct #> '{dong,kich_thuoc}', coalesce(v_kien, o.so_kien)) then 'kích thước và cân nặng đủ các kiện' end,
        case when not exists (select 1 from vh_tep where ma_dh = v_ma and giai_doan = 'dong') then 'ảnh đóng hàng' end);
      if v_ghi <> '' then raise exception 'Còn thiếu: %. Điền đủ mới xác nhận đóng hàng được', v_ghi; end if;
    end if;
    -- hãng có kết nối đã báo giao xong: giờ khách nhận lấy theo hãng, không sửa tay (góp ý 28/12)
    if v_ct ? 'nhan_hang' and o.loai <> 'nb' then select vh__hang_giao(v_ma) into v_luc; if v_luc is not null then v_ct := jsonb_set(v_ct, '{nhan_hang,luc}', to_jsonb(v_luc)); end if; end if;
    -- hãng không cấp mã (nội bộ giao, nhà xe, khác): app tự cấp mã NB + ngày tháng + số thứ tự, vd NB231201
    v_hang := case when e ? 'hang_vc' then nullif(trim(e ->> 'hang_vc'), '') else o.hang_vc end; v_mvd := case when e ? 'ma_van_don' then nullif(upper(trim(e ->> 'ma_van_don')), '') else o.ma_van_don end;
    if e ? 'hang_vc' and v_mvd is null and v_hang in ('tugiao', 'nhaxe', 'khac') then
      if o.ma_van_don like 'NB%' then v_mvd := o.ma_van_don; else
        perform pg_advisory_xact_lock(hashtext('vh_nb')); i := 1;
        loop v_mvd := 'NB' || to_char(now() at time zone 'Asia/Ho_Chi_Minh', 'DDMM') || lpad(i::text, 2, '0'); exit when not exists (select 1 from vh_van_don where ma_van_don = v_mvd); i := i + 1; end loop;
      end if;
    end if;
    if v_mvd is not null and v_mvd is distinct from o.ma_van_don and exists (select 1 from vh_van_don where ma_van_don = v_mvd and ma_dh <> v_ma) then raise exception 'Mã vận đơn % đã thuộc đơn %', v_mvd, (select ma_dh from vh_van_don where ma_van_don = v_mvd); end if;
    -- 08: chỉ chốt khi kho giao đủ, khách nhận đủ, nguyên vẹn (mục VIII); chưa đủ thì giữ đơn mở
    if v_ct ? 'nhan_hang' and o.loai <> 'nb' then
      v_so := case when jsonb_typeof(v_ct #> '{nhan_hang,so}') = 'array' then array(select jsonb_array_elements_text(v_ct #> '{nhan_hang,so}')::int) end;
      v_ct := v_ct #- '{nhan_hang,so}';
    end if;
    if v_buoc = 'khach_nhan' and (o.buoc <> 'khach_nhan' or v_ct ? 'nhan_hang') and o.loai <> 'nb' then
      if coalesce(v_ct #>> '{nhan_hang,tinh_trang}', 'du') <> 'du' then raise exception 'Khách nhận chưa đủ / chưa nguyên vẹn — lưu số kiện đã nhận và báo phát sinh, chưa hoàn tất đơn được'; end if;
      if exists (select 1 from vh_kien where ma_dh = v_ma and giao_luc is null) then raise exception 'Kho mới bàn giao %/% kiện — chưa hoàn tất đơn được', o.kien_giao, o.so_kien; end if;
      if v_so is not null and exists (select 1 from vh_kien where ma_dh = v_ma and not so = any (v_so)) then raise exception 'Khách mới nhận %/% kiện — chưa hoàn tất đơn được', cardinality(v_so), o.so_kien; end if;
    end if;
    update vh_don set buoc = v_buoc, hang_vc = v_hang, ma_van_don = v_mvd,
      ghi_chu    = case when e ? 'ghi_chu'    then nullif(trim(e ->> 'ghi_chu'), '')    else ghi_chu end,
      so_kien    = case when e ? 'so_kien'    then v_kien else so_kien end,
      nguoi_kiem = case when e ? 'nguoi_kiem' then nullif(left(trim(e ->> 'nguoi_kiem'), 40), '') else nguoi_kiem end,
      ct         = case when v_ct is not null then coalesce(ct, '{}') || v_ct else ct end,
      van_de     = case when v_vd is not null then v_vd || jsonb_build_object('nguoi', v_ten, 'luc', now()) when (e ->> 'xong_van_de') = 'true' then null else van_de end,
      cap_nhat_luc = now(), cap_nhat_boi = v_ten
    where ma_dh = v_ma returning * into d;
    if d.ma_van_don is distinct from o.ma_van_don or d.hang_vc is distinct from o.hang_vc then
      update vh_don set vc_tt_id = x.vc_tt_id, vc_tt = x.vc_tt, vc_luc = x.vc_luc, vc_du_kien = x.vc_du_kien, vc_ls = x.vc_ls, vc_kiem = x.vc_kiem, vc_loi = x.vc_loi
      from (select 1) z left join vh_vd x on x.ma_van_don = d.ma_van_don and x.hang_vc = d.hang_vc where vh_don.ma_dh = v_ma;
    end if;
    -- 06: cước đặt, bên trả hãng, bên chịu, COD của vận đơn chính
    if v_ct ? 'dat_vc' and d.ma_van_don is not null then
      update vh_van_don set cuoc_dat = vh__so(v_ct #>> '{dat_vc,cuoc}'), tra_hang = nullif(v_ct #>> '{dat_vc,tra_cuoc}', ''), chiu_phi = coalesce(nullif(v_ct #>> '{dat_vc,chiu_phi}', ''), nullif(v_ct #>> '{dat_vc,tra_cuoc}', '')),
        cod = case when (select count(*) from vh_van_don where ma_dh = v_ma and hieu_luc) > 1 and cod is not null then cod else coalesce(vh__so(v_ct #>> '{dat_vc,cod}'), vh__so(d.ct #>> '{yc,cod}'), 0) end,
        ly_do = nullif(v_ct #>> '{dat_vc,ly_do}', ''), sua_luc = now(), sua_boi = v_ten where ma_van_don = d.ma_van_don;
    end if;
    -- 07: bàn giao kiện (đủ hoặc một phần); bấm lần nữa = giao tiếp kiện còn lại
    g := e -> 'giao'; v_n := 0;
    if (v_buoc = 'da_gui' and o.buoc = any (tt[1:6])) or jsonb_typeof(g) = 'object' then
      perform vh__can(o, '{kho}', 'ban_giao', 'Bàn giao kiện', v_cs, v_sale);
      if not d.buoc = any (tt[7:9]) then raise exception 'Đơn chưa tới bước bàn giao'; end if;
      v_so := case when jsonb_typeof(g -> 'so') = 'array' then array(select jsonb_array_elements_text(g -> 'so')::int)
                   when g is null and vh__so(v_ct #>> '{ban_giao,kien}') < d.so_kien then array(select generate_series(1, vh__so(v_ct #>> '{ban_giao,kien}')::int)) end;
      if v_so = '{}' then raise exception 'Chọn kiện bàn giao'; end if;
      v_n := vh__giao(v_ma, v_so, coalesce(nullif(g ->> 'nguoi', ''), v_ct #>> '{ban_giao,nguoi}', v_ten), coalesce(nullif(g ->> 'xac_nhan', ''), v_ct #>> '{ban_giao,xac_nhan}'), v_ten, v_id);
      if v_n = 0 then raise exception 'Các kiện này đã bàn giao rồi — tải lại phiếu'; end if;
      select * into d from vh_don where ma_dh = v_ma;
      update vh_don set ct = jsonb_set(coalesce(ct, '{}'), '{ban_giao}', coalesce(ct -> 'ban_giao', '{}') || jsonb_strip_nulls(jsonb_build_object('kien', d.kien_giao, 'nguoi', nullif(g ->> 'nguoi', ''), 'xac_nhan', nullif(g ->> 'xac_nhan', '')))) where ma_dh = v_ma;
    end if;
    -- 08: kiện khách đã nhận
    if v_ct ? 'nhan_hang' or (v_buoc = 'khach_nhan' and o.buoc <> 'khach_nhan') then
      if v_so is null or v_buoc = 'khach_nhan' then v_so := array(select so from vh_kien where ma_dh = v_ma and giao_luc is not null and (v_buoc = 'khach_nhan' or coalesce(v_ct #>> '{nhan_hang,tinh_trang}', 'du') = 'du')); end if;
      if exists (select 1 from vh_kien where ma_dh = v_ma and so = any (v_so) and giao_luc is null) then raise exception 'Có kiện chưa bàn giao mà ghi khách đã nhận'; end if;
      update vh_kien set nhan_luc = case when so = any (v_so) then coalesce(nhan_luc, vh__gio(v_ct #>> '{nhan_hang,luc}'), now()) end, nhan_tt = case when so = any (v_so) then 'du' end, nhan_boi = case when so = any (v_so) then v_ten end where ma_dh = v_ma;
      perform vh__giao_tinh(v_ma);
    end if;
    select * into d from vh_don where ma_dh = v_ma;
    v_gc := nullif(concat_ws(' · ', nullif(trim(e ->> 'ghi_chu'), ''), case when v_kien is not null then v_kien || ' kiện' end, case when v_n > 0 and d.so_kien > 0 then 'Bàn giao ' || v_n || ' kiện, tổng ' || d.kien_giao || '/' || d.so_kien end,
              case when v_ct ? 'nhan_hang' and d.so_kien > 0 then 'Khách nhận ' || d.kien_nhan || '/' || d.so_kien || ' kiện' end,
              case when nullif(trim(e ->> 'nguoi_kiem'), '') is not null then 'Người kiểm: ' || left(trim(e ->> 'nguoi_kiem'), 40) end), '');
    v_ghi := case when v_vd is not null then 'van_de' when (e ->> 'xong_van_de') = 'true' then 'xong_van_de' else v_buoc end;
    if v_vd is not null then v_gc := nullif(concat_ws(' · ', v_vd ->> 'nd', v_gc), ''); end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, ct) values (v_ma, v_ghi, d.hang_vc, d.ma_van_don, v_gc, v_ten, v_id, coalesce(v_ct, v_vd));
    perform vh__canh_ghi(v_ma);
    n := n + 1;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_len_don(p_ma text, p_ten text, p_dh text, p_noi text DEFAULT 'kho'::text, p_can date DEFAULT NULL::date, p_yc jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text; v_dh text := upper(trim(coalesce(p_dh, ''))); o kiot_orders; vv vh_vd; v_kq text;
        v_noi text := case when p_noi = 'cua_hang' then 'cua_hang' else 'kho' end;
        v_yc jsonb := jsonb_strip_nulls(jsonb_build_object('noi_dong', v_noi, 'ngay_can', p_can)
          || coalesce((select jsonb_object_agg(k, x) from jsonb_each(case when jsonb_typeof(p_yc) = 'object' then p_yc else '{}' end) e(k, x)
                       where k in ('hang', 'tra_cuoc', 'cod', 'ngay_xuat', 'ngay_can', 'ghi_chu', 'pt')), '{}'));
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Mã XEM không lên đơn được'); end if;
  if not vh__co_bp('kd', 'ql') then return jsonb_build_object('loi', 'Đề xuất đơn mới (bước 01) là việc của Kinh doanh, nhân viên cửa hàng hoặc Quản lý'); end if;
  if length(v_yc::text) > 2000 then return jsonb_build_object('loi', 'Thông tin yêu cầu xuất quá dài'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into o from vh__ko() where code = v_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('loi', 'Không thấy đơn ' || v_dh || ' trên Kiot'); end if;
  if o.status = 4 then return jsonb_build_object('loi', 'Đơn ' || v_dh || ' đã huỷ trên Kiot'); end if;
  if not vh__co_bp('ql') and vh__ten() is distinct from vh__ten_app(o.sold_by_name) and not (case when vh__tb_dv(o.branch_name) = 'Kho Shidai' then current_setting('vh.vt', true) = 'kd'
      else exists (select 1 from vh_nhan_su n where n.ten = vh__ten() and n.dang_lam and n.don_vi = vh__tb_dv(o.branch_name)) end) then
    return jsonb_build_object('loi', 'Đơn ' || v_dh || ' của ' || coalesce(o.branch_name, 'cơ sở khác') || coalesce(', người bán ' || o.sold_by_name, '') || '. Chỉ người bán, nhân viên của cơ sở đó hoặc Quản lý đề xuất được'); end if;
  insert into vh_don (ma_dh, buoc, cap_nhat_luc, cap_nhat_boi, len_luc, len_boi, ct)
  values (v_dh, 'cho_dong', now(), v_ten, now(), v_ten, jsonb_build_object('yc', v_yc)) on conflict (ma_dh) do nothing;
  if not found then return jsonb_build_object('da_co', true, 'ma_dh', v_dh); end if;
  insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id, ct)
  values (v_dh, 'cho_dong', 'Lên đơn từ Kiot · ' || case v_noi when 'cua_hang' then 'Cửa hàng tự đóng' || case v_yc ->> 'pt' when 'nhaxe' then ' · gửi nhà xe / chành xe' when 'giao' then ' · giao trực tiếp cho khách' else '' end else 'Kho đóng' end, v_ten,
          coalesce(nullif(current_setting('vh.id', true), ''), 'kho'), jsonb_build_object('yc', v_yc));
  for vv in select * from vh_vd where ma_dh = v_dh order by coalesce(ngay_lay, tao_luc) loop
    v_kq := vh__vd_gan(vv.ma_van_don, v_dh, 'Vận đơn đã nối sẵn', 'Vận đơn ' || vv.ma_van_don || ' đã nối với đơn trước khi lên đơn');
  end loop;
  return jsonb_build_object('ok', true, 'ma_dh', v_dh, 'van_don', v_kq is not null);
end $function$;

CREATE OR REPLACE FUNCTION public.vh_len_nb(p_ma text, p_ten text, p_chuyen text, p_cho_don text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text; k vh_kiot_chuyen; d vh_don; v_cho text := nullif(upper(trim(coalesce(p_cho_don, ''))), '');
        v_id text := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Mã XEM không đề xuất được'); end if;
  if not vh__co_bp('kho', 'ql') then return jsonb_build_object('loi', 'Phiếu điều chuyển là việc của Kho, cửa hàng hoặc Kinh doanh'); end if;
  if v_cho is not null and not vh__xem_dc() then return jsonb_build_object('loi', 'Gắn phiếu điều chuyển (bước 03) cần đăng nhập tài khoản Kho'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into k from vh_kiot_chuyen where ma = upper(trim(coalesce(p_chuyen, '')));
  if k.id is null then return jsonb_build_object('loi', 'Không thấy phiếu chuyển hàng ' || coalesce(p_chuyen, '') || ' — bấm Tải lại từ Kiot'); end if;
  if not vh__co_bp('ql') then
    if v_cho is not null then select * into d from vh_don where ma_dh = v_cho; if d.ma_dh is not null and vh__chan(vh__tb_toi(), d, '{kho}', 'dc') is not null then return jsonb_build_object('loi', vh__chan(vh__tb_toi(), d, '{kho}', 'dc')); end if; d := null;
    elsif not (current_setting('vh.vt', true) = 'kd' and 'Kho Shidai' in (vh__tb_dv(k.tu), vh__tb_dv(k.den))) and not exists (select 1 from vh_nhan_su n where n.ten = vh__ten() and n.dang_lam and n.don_vi in (vh__tb_dv(k.tu), vh__tb_dv(k.den))) then return jsonb_build_object('loi', 'Phiếu ' || k.ma || ' của cơ sở khác (' || coalesce(k.tu, '?') || ' → ' || coalesce(k.den, '?') || ')'); end if; end if;
  if k.tt = 4 then return jsonb_build_object('loi', 'Phiếu ' || k.ma || ' đã huỷ trên Kiot'); end if;
  if v_cho is not null and not exists (select 1 from vh_don where ma_dh = v_cho and loai = 'khach') then return jsonb_build_object('loi', 'Không thấy đơn ' || v_cho || ' trong app'); end if;
  select * into d from vh_don where ma_dh = k.ma for update;
  if d.ma_dh is not null then
    if v_cho is null or d.ct -> 'nb' ->> 'cho_don' = v_cho then return jsonb_build_object('da_co', true, 'ma', k.ma); end if;
    update vh_don set ct = jsonb_set(coalesce(ct, '{}'), '{nb,cho_don}', to_jsonb(v_cho)) where ma_dh = k.ma;
  else
    insert into vh_don (ma_dh, loai, buoc, cap_nhat_luc, cap_nhat_boi, len_luc, len_boi, ct)
    values (k.ma, 'nb', case when k.tt = 3 then 'khach_nhan' else 'cho_dong' end, now(), v_ten, now(), v_ten,
            jsonb_build_object('nb', jsonb_strip_nulls(jsonb_build_object('tu', k.tu, 'den', k.den, 'cho_don', v_cho))));
    insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
    values (k.ma, 'cho_dong', 'Đề xuất điều chuyển ' || coalesce(k.tu, '?') || ' → ' || coalesce(k.den, '?') || coalesce(' · cho đơn ' || v_cho, ''), v_ten, v_id);
  end if;
  if v_cho is not null then
    insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id)
    select v_cho, x.buoc, 'Gắn phiếu chuyển hàng ' || k.ma || ' (' || coalesce(k.tu, '?') || ' → ' || coalesce(k.den, '?') || ')', v_ten, v_id from vh_don x where x.ma_dh = v_cho;
  end if;
  return jsonb_build_object('ok', true, 'ma', k.ma);
end $function$;

CREATE OR REPLACE FUNCTION public.vh_viec(p_ma text, p_ten text, p_viec text, p_dl jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text; w vh_van_don; d vh_don; v_ma text := upper(trim(coalesce(p_dl ->> 'ma_dh', ''))); m text := upper(trim(coalesce(p_dl ->> 'ma_van_don', ''))); v_kien text[]; x record; n int := 0; a text; b text; s vh_canh_so; v_l numeric; v_cu text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được'); end if;
  if length(p_dl::text) > 20000 then raise exception 'Nội dung quá dài'; end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự'); perform set_config('vh.ten', v_ten, true);
  if m <> '' and p_viec <> 'vd_luu' then select * into w from vh_van_don where ma_van_don = m for update; if w.ma_van_don is null then raise exception 'Không thấy vận đơn %', m; end if; v_ma := w.ma_dh; end if;
  if v_ma <> '' then select * into d from vh_don where ma_dh = v_ma for update; if d.ma_dh is null then raise exception 'Không thấy đơn %', v_ma; end if; if d.mau then raise exception 'Đơn mẫu — không sửa được'; end if; end if;

  if p_viec = 'vd_luu' then   -- thêm / sửa 1 vận đơn của đơn + kiện thuộc vận đơn; thay = mã cũ bị thay
    perform vh__can(d, '{kt}', 'dat_vc', 'Vận đơn và cước');
    if d.ma_dh is null then raise exception 'Thiếu mã đơn'; end if;
    if d.loai = 'nb' or not d.buoc in ('da_dong', 'da_dat_vc', 'da_gui', 'dang_giao', 'da_giao', 'khach_nhan') then raise exception 'Đơn chưa đóng hàng xong — chưa đặt vận chuyển được'; end if;
    if m !~ '^[A-Z0-9][A-Z0-9._/-]{3,39}$' then raise exception 'Mã vận đơn không hợp lệ'; end if;
    if coalesce(p_dl ->> 'hang_vc', '') = '' then raise exception 'Chọn hãng vận chuyển'; end if;
    select * into w from vh_van_don where ma_van_don = m for update;
    if w.ma_dh is not null and w.ma_dh <> v_ma then raise exception 'Mã vận đơn % đã thuộc đơn %', m, w.ma_dh; end if;
    if exists (select 1 from vh_vd where ma_van_don = m and ma_dh is not null and ma_dh <> v_ma) then raise exception 'Mã vận đơn % đã gắn đơn khác', m; end if;
    v_cu := nullif(upper(trim(coalesce(p_dl ->> 'thay', ''))), '');
    if v_cu is not null and (v_cu = m or not exists (select 1 from vh_van_don where ma_van_don = v_cu and ma_dh = v_ma)) then raise exception 'Mã cần thay không đúng'; end if;
    insert into vh_van_don (ma_van_don, ma_dh, hang_vc, tao_boi) values (m, v_ma, p_dl ->> 'hang_vc', v_ten) on conflict (ma_van_don) do nothing;
    update vh_van_don set hang_vc = p_dl ->> 'hang_vc', cuoc_dat = vh__so(p_dl ->> 'cuoc_dat'), cuoc_tt = vh__so(p_dl ->> 'cuoc_tt'), tra_hang = nullif(p_dl ->> 'tra_hang', ''), chiu_phi = nullif(p_dl ->> 'chiu_phi', ''),
      cod = coalesce(vh__so(p_dl ->> 'cod'), 0), sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    if p_dl ->> 'hang_vc' in ('nhattin', 'ghn', 'viettelpost') then
      insert into vh_vd (ma_van_don, hang_vc, ma_dh, nguon, tao_boi) values (m, p_dl ->> 'hang_vc', v_ma, 'kho', v_ten) on conflict (ma_van_don) do update set ma_dh = excluded.ma_dh; end if;
    if v_cu is not null then
      update vh_van_don set hieu_luc = false, thay_bang = m, ly_do = coalesce(nullif(p_dl ->> 'ly_do', ''), 'Thay mã vận đơn'), ngung_luc = now(), sua_luc = now(), sua_boi = v_ten where ma_van_don = v_cu;
      perform vh__gan_kien(m, array(select ma_kien from vh_kien_vd where ma_van_don = v_cu and den_luc is null), v_ten, 'Thay mã ' || v_cu || ' → ' || m || coalesce(': ' || nullif(p_dl ->> 'ly_do', ''), ''));
    elsif jsonb_typeof(p_dl -> 'kien') = 'array' then
      v_kien := array(select k.ma_kien from vh_kien k where k.ma_dh = v_ma and k.so in (select t::int from jsonb_array_elements_text(p_dl -> 'kien') t));
      if exists (select 1 from vh_kien k join vh_kien_vd kx on kx.ma_kien = k.ma_kien and kx.den_luc is null where k.ma_kien = any (v_kien) and kx.ma_van_don <> m and k.giao_luc is not null) then raise exception 'Có kiện đã bàn giao theo mã khác — dùng Thay mã vận đơn'; end if;
      update vh_kien_vd set den_luc = now(), ly_do = 'Bỏ khỏi ' || m where ma_van_don = m and den_luc is null and not ma_kien = any (v_kien);
      perform vh__gan_kien(m, v_kien, v_ten, 'Chuyển sang ' || m);
    end if;
    if d.ma_van_don is null or d.ma_van_don = v_cu then update vh_don set hang_vc = p_dl ->> 'hang_vc', ma_van_don = m, vc_tt_id = null, vc_tt = null, vc_luc = null, vc_du_kien = null, vc_ls = null, vc_kiem = null, vc_loi = null where ma_dh = v_ma; end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id) values (v_ma, d.buoc, p_dl ->> 'hang_vc', m, case when v_cu is not null then 'Thay mã vận đơn ' || v_cu when w.ma_van_don is null then 'Thêm vận đơn' else 'Sửa vận đơn' end, v_ten, coalesce(nullif(current_setting('vh.id', true), ''), 'kho'));

  elsif p_viec = 'vd_huy' then   -- phí huỷ / hoàn thực tế phải có chứng từ, theo dõi riêng, không cộng vào tổng cước
    perform vh__can(d, '{kt}', 'dat_vc', 'Huỷ vận đơn');
    if coalesce(trim(p_dl ->> 'ly_do'), '') = '' then raise exception 'Nhập lý do'; end if;
    if coalesce(vh__so(p_dl ->> 'phi_huy'), 0) + coalesce(vh__so(p_dl ->> 'phi_hoan'), 0) > 0 and coalesce(trim(p_dl ->> 'chung_tu'), '') = '' then raise exception 'Có phí huỷ / hoàn thì phải ghi số chứng từ'; end if;
    if (p_dl ->> 'ngung') = 'true' and exists (select 1 from vh_kien_vd q join vh_kien k using (ma_kien) where q.ma_van_don = m and q.den_luc is null and k.giao_luc is not null) then raise exception 'Vận đơn đã bàn giao kiện — dùng Thay mã vận đơn, không huỷ thẳng'; end if;
    update vh_van_don set phi_huy = vh__so(p_dl ->> 'phi_huy'), phi_hoan = vh__so(p_dl ->> 'phi_hoan'), chung_tu = nullif(trim(p_dl ->> 'chung_tu'), ''), ly_do = p_dl ->> 'ly_do',
      hieu_luc = case when (p_dl ->> 'ngung') = 'true' then false else hieu_luc end, ngung_luc = case when (p_dl ->> 'ngung') = 'true' then now() else ngung_luc end, sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    if (p_dl ->> 'ngung') = 'true' then update vh_kien_vd set den_luc = now(), ly_do = 'Huỷ vận đơn ' || m where ma_van_don = m and den_luc is null;
      if d.ma_van_don = m then select ma_van_don into a from vh_van_don where ma_dh = v_ma and hieu_luc order by tao_luc limit 1;
        update vh_don set ma_van_don = a, hang_vc = coalesce((select hang_vc from vh_van_don where ma_van_don = a), hang_vc) where ma_dh = v_ma; end if; end if;

  elsif p_viec = 'cuoc_xn' then   -- lệch cước: Kế toán kiểm tra phụ phí và xác nhận kết quả
    perform vh__can(d, '{kt}', 'dat_vc', 'Xác nhận cước');
    if coalesce(trim(p_dl ->> 'ket_qua'), '') = '' then raise exception 'Nhập kết quả kiểm tra phụ phí'; end if;
    select q.cuoc_lech into v_l from vh__vdon(v_ma) q where q.ma_van_don = m; if v_l is null then raise exception 'Vận đơn này không còn lệch cước'; end if;
    update vh_van_don set cuoc_kq = left(p_dl ->> 'ket_qua', 500), cuoc_kq_cho = v_l, cuoc_kq_boi = v_ten, cuoc_kq_luc = now(), sua_luc = now(), sua_boi = v_ten where ma_van_don = m;

  elsif p_viec = 'cod_ds' then   -- đối soát 1 vận đơn: số thu, khấu trừ hợp lệ, thực nhận, mã giao dịch
    perform vh__can_bp('{kt}', 'Đối soát COD'); if w.cod_xl_nguoi is distinct from vh__ten() then perform vh__can(d, '{kt}', 'dat_vc', 'Đối soát COD'); end if;
    if vh__so(p_dl ->> 'thu') is null or vh__so(p_dl ->> 'nhan') is null or coalesce(trim(p_dl ->> 'gd'), '') = '' then raise exception 'Nhập đủ số thu, thực nhận và mã giao dịch'; end if;
    update vh_van_don set cod_thu = vh__so(p_dl ->> 'thu'), cod_khau_tru = coalesce(vh__so(p_dl ->> 'khau_tru'), 0), cod_nhan = vh__so(p_dl ->> 'nhan'), cod_gd = left(trim(p_dl ->> 'gd'), 80), cod_doi_luc = now(), cod_doi_boi = v_ten,
      cod_xl_nguoi = nullif(p_dl ->> 'xl_nguoi', ''), cod_xl_han = vh__gio(p_dl ->> 'xl_han'), cod_kq_cho = null, sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    select q.cod_lech into v_l from vh__vdon(v_ma) q where q.ma_van_don = m;
    if v_l is not null and (nullif(p_dl ->> 'xl_nguoi', '') is null or vh__gio(p_dl ->> 'xl_han') is null) then raise exception 'Lệch % đ — chọn người xử lý và thời hạn rồi lưu', vh__tien(v_l); end if;
  elsif p_viec = 'cod_kq' then
    perform vh__can_bp('{kt}', 'Đối soát COD'); if w.cod_xl_nguoi is distinct from vh__ten() then perform vh__can(d, '{kt}', 'dat_vc', 'Đối soát COD'); end if;
    if coalesce(trim(p_dl ->> 'ket_qua'), '') = '' then raise exception 'Nhập kết quả xử lý chênh lệch'; end if;
    select q.cod_lech into v_l from vh__vdon(v_ma) q where q.ma_van_don = m; if v_l is null then raise exception 'Vận đơn này không còn lệch COD'; end if;
    update vh_van_don set cod_kq = left(p_dl ->> 'ket_qua', 500), cod_kq_cho = v_l, cod_kq_boi = v_ten, cod_kq_luc = now(), sua_luc = now(), sua_boi = v_ten where ma_van_don = m;

  elsif p_viec = 'phu_trach' then
    if coalesce(p_dl ->> 'bp', '') not in ('kho', 'kt', 'kd') then raise exception 'Bộ phận không đúng'; end if;
    if d.ma_dh is null then raise exception 'Thiếu mã đơn'; end if;
    perform vh__can(d, array[p_dl ->> 'bp'], case p_dl ->> 'bp' when 'kho' then vh__khoa_buoc(d.buoc) else 'pt' end, 'Phân công'); perform vh__dang_lam(p_dl ->> 'nguoi');
    update vh_don set ct = jsonb_set(coalesce(ct, '{}'), '{pt}', coalesce(ct -> 'pt', '{}') || jsonb_build_object(p_dl ->> 'bp', left(coalesce(p_dl ->> 'nguoi', ''), 60))) where ma_dh = v_ma;

  elsif p_viec = 'canh' then   -- xử lý cảnh báo: nguyên nhân, người phụ trách, hẹn, kết quả. xong = đóng (chỉ loại chênh lệch / sự cố)
    perform vh__canh_ghi(v_ma);
    select * into s from vh_canh_so where ma_dh = v_ma and canh = p_dl ->> 'canh' and khoa = coalesce(p_dl ->> 'khoa', '') and dong_luc is null for update;
    if s.id is null then raise exception 'Cảnh báo này đã hết — tải lại phiếu'; end if;
    a := vh__chan_canh(vh__tb_toi(), d, s.canh, s.bp, s.nguoi); if a is not null then raise exception '%: %', v_ma, a; end if; perform vh__dang_lam(p_dl ->> 'nguoi');
    if (p_dl ->> 'xong') = 'true' and s.canh not in ('thieu_kien', 'su_co') then raise exception 'Cảnh báo này chỉ hết khi làm xong việc bị trễ / xác nhận ở khung cước, COD'; end if;
    if (p_dl ->> 'xong') = 'true' and coalesce(trim(p_dl ->> 'ket_qua'), '') = '' then raise exception 'Nhập kết quả xử lý'; end if;
    update vh_canh_so set nguyen_nhan = coalesce(nullif(trim(p_dl ->> 'nguyen_nhan'), ''), nguyen_nhan), nguoi = coalesce(nullif(p_dl ->> 'nguoi', ''), nguoi), hen_luc = coalesce(vh__gio(p_dl ->> 'hen'), hen_luc), ket_qua = coalesce(nullif(trim(p_dl ->> 'ket_qua'), ''), ket_qua),
      xl_boi = v_ten, xl_luc = now(), bo_qua = (p_dl ->> 'xong') = 'true', dong_luc = case when (p_dl ->> 'xong') = 'true' then now() end,
      tre_phut = case when (p_dl ->> 'xong') = 'true' then greatest(0, extract(epoch from now() - coalesce(han, mo_luc)) / 60)::int end where id = s.id;

  elsif p_viec = 'ton_cua' then   -- việc đang mở của 1 người (trước khi khoá / cho nghỉ)
    if not vh__qt() then raise exception 'Chỉ quản trị'; end if; a := p_dl ->> 'tu';
    select count(*) into n from vh_don y where not y.mau and y.buoc not in ('khach_nhan', 'hoan') and (y.ct #>> '{nhan,ql}' = a or a = any (regexp_split_to_array(coalesce(y.ct #>> '{nhan,phan_cong}', ''), '\s*,\s*')) or y.ct #>> '{dat_vc,nguoi_giao}' = a
      or a in (y.ct #>> '{pt,kho}', y.ct #>> '{pt,kt}', y.ct #>> '{pt,kd}', y.van_de ->> 'nguoi_xl') or (coalesce(y.ct #>> '{pt,kd}', '') = '' and vh__kd_ten(y, (select o.sold_by_name from vh__ko() o where o.code = y.ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1)) = a)
      or a = y.ct #>> '{dc,xu_ly}');
    return jsonb_build_object('ok', true, 'so', n);
  elsif p_viec = 'chuyen_viec' then
    if not vh__qt() then raise exception 'Chỉ quản trị'; end if; a := trim(p_dl ->> 'tu'); b := trim(p_dl ->> 'den'); perform vh__dang_lam(b);
    if coalesce(a, '') = '' or coalesce(b, '') = '' or a = b then raise exception 'Chọn người tiếp nhận'; end if;
    for x in select y.*, (select o.sold_by_name from vh__ko() o where o.code = y.ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1) sale from vh_don y where not y.mau and y.buoc not in ('khach_nhan', 'hoan') for update of y loop
      declare c jsonb := coalesce(x.ct, '{}'); vd jsonb := x.van_de; pc text[] := regexp_split_to_array(coalesce(x.ct #>> '{nhan,phan_cong}', ''), '\s*,\s*'); v_kd text; begin
        select vh__kd_ten(y, x.sale) into v_kd from vh_don y where y.ma_dh = x.ma_dh;
        if c #>> '{dc,xu_ly}' = a then c := jsonb_set(c, '{dc,xu_ly}', to_jsonb(b)); end if;
        if c #>> '{nhan,ql}' = a then c := jsonb_set(c, '{nhan,ql}', to_jsonb(b)); end if;
        if a = any (pc) then c := jsonb_set(c, '{nhan,phan_cong}', to_jsonb((select string_agg(z, ', ') from (select distinct z from unnest(array_replace(pc, a, b)) z) q))); end if;
        if c #>> '{dat_vc,nguoi_giao}' = a and x.buoc in ('da_dat_vc', 'da_dong') then c := jsonb_set(c, '{dat_vc,nguoi_giao}', to_jsonb(b)); end if;
        if c #>> '{pt,kho}' = a then c := jsonb_set(c, '{pt,kho}', to_jsonb(b)); end if; if c #>> '{pt,kt}' = a then c := jsonb_set(c, '{pt,kt}', to_jsonb(b)); end if;
        if c #>> '{pt,kd}' = a or (coalesce(c #>> '{pt,kd}', '') = '' and v_kd = a) then c := jsonb_set(c, '{pt}', coalesce(c -> 'pt', '{}') || jsonb_build_object('kd', b)); end if;
        if vd ->> 'nguoi_xl' = a then vd := jsonb_set(vd, '{nguoi_xl}', to_jsonb(b)); end if;
        if c is distinct from x.ct or vd is distinct from x.van_de then
          update vh_don set ct = c, van_de = vd where ma_dh = x.ma_dh; n := n + 1;
          insert into vh_buoc (ma_dh, buoc, ghi_chu, nguoi, nguoi_id) values (x.ma_dh, x.buoc, 'Chuyển việc từ ' || a || ' sang ' || b, v_ten, coalesce(nullif(current_setting('vh.id', true), ''), 'kho'));
        end if; end;
    end loop;
    update vh_canh_so set nguoi = b where nguoi = a and dong_luc is null; update vh_van_don set cod_xl_nguoi = b where cod_xl_nguoi = a and cod_kq_luc is null;
    return jsonb_build_object('ok', true, 'so', n);

  elsif p_viec = 'cau_hinh' then
    if not vh__qt() then raise exception 'Chỉ quản trị'; end if;
    for a, b in select key, value #>> '{}' from jsonb_each(p_dl) where jsonb_typeof(value) = 'number' loop
      if a not in ('chua_tiep_nhan','chua_dong','chua_dat_xe','xe_chua_lay','hang_chua_nhan','dung_im','qua_hen','chua_xac_nhan') or b::numeric not between 0 and 20160 or b::numeric <> trunc(b::numeric) then raise exception 'Mốc % không hợp lệ', a; end if; end loop;
    if exists (select 1 from jsonb_object_keys(p_dl) y where y not in ('chua_tiep_nhan','chua_dong','chua_dat_xe','xe_chua_lay','hang_chua_nhan','dung_im','qua_hen','chua_xac_nhan','thu','tu','den','nghi_tu','nghi_den','ngay_nghi','tat')) then raise exception 'Cấu hình lạ'; end if;
    if jsonb_array_length(p_dl -> 'thu') = 0 or not ((p_dl ->> 'tu')::time < (p_dl ->> 'nghi_tu')::time and (p_dl ->> 'nghi_tu')::time <= (p_dl ->> 'nghi_den')::time and (p_dl ->> 'nghi_den')::time < (p_dl ->> 'den')::time) then raise exception 'Giờ làm việc không hợp lệ'; end if;
    insert into vh_cau_hinh (k, v, sua_boi) values ('canh', p_dl, v_ten) on conflict (k) do update set v = excluded.v, sua_luc = now(), sua_boi = v_ten;
    perform vh__canh_quet();
  elsif p_viec = 'cau_hinh_xem' then return jsonb_build_object('ok', true, 'ch', vh__ch(), 'sua', (select jsonb_build_object('luc', sua_luc, 'boi', sua_boi) from vh_cau_hinh where k = 'canh'));

  elsif p_viec = 'bc_ghi' then
    if not vh__co_bp('ql') then raise exception 'Báo cáo cuối ngày chỉ Quản lý / Quản trị ghi được'; end if;
    insert into vh_bc_ghi (ngay, cs, ghi, chot, chot_luc, chot_boi, sua_boi) values ((p_dl ->> 'ngay')::date, coalesce(p_dl ->> 'cs', ''), coalesce(p_dl -> 'ghi', '{}'), p_dl -> 'chot', case when p_dl ? 'chot' then now() end, case when p_dl ? 'chot' then v_ten end, v_ten)
    on conflict (ngay, cs) do update set ghi = excluded.ghi, chot = coalesce(excluded.chot, vh_bc_ghi.chot), chot_luc = coalesce(excluded.chot_luc, vh_bc_ghi.chot_luc), chot_boi = coalesce(excluded.chot_boi, vh_bc_ghi.chot_boi), sua_luc = now(), sua_boi = v_ten;
  else raise exception 'Việc không hợp lệ'; end if;
  if v_ma <> '' then perform vh__kien_dong_bo(v_ma); perform vh__canh_ghi(v_ma); end if;
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION public.vh_tvc_viec(p_ma text, p_viec text, p_dl jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text; v_id text; d vh_don; o kiot_orders; v_pt text; v_ma text := upper(trim(coalesce(p_dl ->> 'ma_dh', ''))); loi text; m text; c jsonb; x jsonb; v_so int[]; n int; nk int;
  v_cuoc numeric; v_cod numeric; v_thu numeric; v_con numeric; v_chiu text; a text; kq text; kieu text; v_hen timestamptz; v_xl text; gc text; v_cu jsonb; v_khai boolean := false; v_luc timestamptz; v_gui text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được'); end if;
  if length(coalesce(p_dl::text, '')) > 6000 then raise exception 'Nội dung quá dài'; end if;
  v_ten := vh__ten(); v_id := nullif(current_setting('vh.id', true), ''); if v_ten is null then raise exception 'Cần đăng nhập tài khoản riêng'; end if;
  perform set_config('vh.tay', '1', true);
  select * into d from vh_don where ma_dh = v_ma for update; if d.ma_dh is null then raise exception 'Không thấy đơn %', v_ma; end if;
  if d.mau then raise exception 'Đơn mẫu — không sửa được'; end if;
  select * into o from vh__ko() where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.status = 4 then raise exception 'Đơn % đã huỷ trên Kiot', v_ma; end if;
  v_pt := vh__pt(d.ct);
  if v_pt is null or v_pt <> (case when p_viec = 'gui_nhaxe' then 'nhaxe' else 'giao' end) then raise exception 'Đơn % không đi theo phương thức này — tải lại phiếu', v_ma; end if;
  loi := vh__tvc_duoc(case p_viec when 'phan_cong' then 'phan_cong' when 'gui_nhaxe' then 'gui' else 'giao' end, d, coalesce(o.branch_name, '')); if loi is not null then raise exception '%', loi; end if;
  select count(*) into nk from vh_kien where ma_dh = v_ma;

  if p_viec = 'gui_nhaxe' then
    if d.buoc not in ('da_dong', 'da_dat_vc') then raise exception '%', case when vh__nhom7(d.buoc) or d.buoc = 'khach_nhan' then 'Đơn đã xác nhận gửi nhà xe rồi — tải lại phiếu' else 'Đơn chưa đóng hàng xong' end; end if;
    if not exists (select 1 from vh_tep where ma_dh = v_ma and giai_doan = 'gui') then raise exception 'Chụp ảnh bàn giao thực tế trước khi xác nhận'; end if;
    v_cuoc := vh__tvc_tien(p_dl ->> 'cuoc', 'Cước vận chuyển'); v_cod := coalesce(vh__tvc_tien(p_dl ->> 'cod', 'Tiền COD'), vh__so(d.ct #>> '{yc,cod}'), 0); v_chiu := nullif(p_dl ->> 'chiu_phi', '');
    if v_chiu is null or v_chiu not in ('khach', 'shop') then raise exception 'Chọn bên chịu cước'; end if;
    if v_chiu = 'shop' and v_cuoc is null then raise exception 'Cửa hàng chịu cước — nhập số tiền cước'; end if;
    if coalesce(trim(p_dl ->> 'sdt_xe'), '') = '' and coalesce(trim(p_dl ->> 'bien_so'), '') = '' then raise exception 'Nhập số điện thoại nhà xe / tài xế hoặc biển số xe'; end if;
    if coalesce(trim(p_dl ->> 'sdt_xe'), '') <> '' and p_dl ->> 'sdt_xe' !~ '^[0-9 +.()-]{8,20}$' then raise exception 'Số điện thoại nhà xe không hợp lệ'; end if;
    m := upper(nullif(trim(p_dl ->> 'ma_van_don'), ''));
    if m is not null and m !~ '^[A-Z0-9][A-Z0-9._/-]{3,39}$' then raise exception 'Mã vận đơn không hợp lệ'; end if;
    m := coalesce(m, vh__cap_nb(d.ma_van_don));
    if exists (select 1 from vh_van_don where ma_van_don = m and ma_dh <> v_ma) then raise exception 'Mã vận đơn % đã thuộc đơn khác', m; end if;
    v_so := case when jsonb_typeof(p_dl -> 'so') = 'array' then array(select jsonb_array_elements_text(p_dl -> 'so')::int) end;
    if v_so = '{}' then raise exception 'Chọn kiện bàn giao'; end if;
    v_gui := left(coalesce(nullif(trim(p_dl ->> 'nguoi_gui'), ''), nullif(d.ct #>> '{dong,nguoi_gui}', '')), 60);
    x := jsonb_strip_nulls(jsonb_build_object('nguoi_gui', v_gui, 'nha_xe', left(nullif(trim(p_dl ->> 'nha_xe'), ''), 100), 'sdt_xe', nullif(trim(p_dl ->> 'sdt_xe'), ''), 'bien_so', upper(left(nullif(trim(p_dl ->> 'bien_so'), ''), 20)),
           'cuoc', v_cuoc, 'tra_cuoc', v_chiu, 'chiu_phi', v_chiu, 'cod', v_cod, 'ghi_giao', left(nullif(trim(p_dl ->> 'ghi_giao'), ''), 300)));
    gc := concat_ws(' · ', x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe', 'người gửi: ' || v_gui);
    update vh_don set buoc = 'da_dat_vc', hang_vc = 'nhaxe', ma_van_don = m, ct = ct || jsonb_build_object('dat_vc', x), cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
    update vh_van_don set cuoc_dat = v_cuoc, tra_hang = v_chiu, chiu_phi = v_chiu, cod = v_cod, sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    perform vh__tvc_log(d, 'da_dat_vc', gc, jsonb_build_object('dat_vc', x), v_ten, v_id);
    update vh_don set buoc = 'da_gui', cap_nhat_luc = now() where ma_dh = v_ma;
    n := vh__giao(v_ma, v_so, coalesce(v_gui, v_ten), coalesce(x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe'), v_ten, v_id); if n = 0 then raise exception 'Các kiện này đã bàn giao rồi — tải lại phiếu'; end if;
    select * into d from vh_don where ma_dh = v_ma;
    c := jsonb_build_object('nguoi', coalesce(v_gui, v_ten), 'xac_nhan', coalesce(x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe'), 'kien', d.kien_giao);
    update vh_don set ct = ct || jsonb_build_object('ban_giao', c) where ma_dh = v_ma returning * into d;
    perform vh__tvc_log(d, 'da_gui', 'Gửi nhà xe ' || case when nk > 0 then n || ' kiện, tổng ' || d.kien_giao || '/' || nk else '' end, jsonb_build_object('ban_giao', c), v_ten, v_id);

  elsif p_viec = 'phan_cong' then
    if d.buoc = 'dieu_chuyen' or (d.buoc = 'da_nhan' and d.ct #>> '{nhan,dieu_chuyen}' = 'true') then raise exception 'Đơn đang chờ hàng điều chuyển về'; end if;
    if d.buoc not in ('cho_dong', 'da_nhan', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') then raise exception 'Đơn đã xuất phát — không đổi phân công được nữa'; end if;
    if coalesce(p_dl ->> 'so_kien', '') !~ '^\d{1,3}$' or (p_dl ->> 'so_kien')::int < 1 then raise exception 'Nhập số kiện hàng (1–999)'; end if;
    n := (p_dl ->> 'so_kien')::int; a := nullif(trim(p_dl ->> 'nguoi_giao'), ''); if a is null then raise exception 'Chọn nhân viên đi giao'; end if;
    if not exists (select 1 from vh_nhan_su where ten = a and dang_lam) then raise exception '% không có trong danh sách nhân sự đang làm', a; end if;
    v_hen := vh__gio(p_dl ->> 'hen_giao'); if v_hen is null then raise exception 'Nhập ngày giờ hẹn giao'; end if;
    if coalesce(trim(p_dl ->> 'can_thu'), '') = '' then raise exception 'Nhập số tiền cần thu (không thu thì ghi 0)'; end if;
    if coalesce(trim(p_dl ->> 'dia_chi'), '') = '' then raise exception 'Nhập địa chỉ giao hàng'; end if;
    v_cod := coalesce(vh__tvc_tien(p_dl ->> 'can_thu', 'Số tiền cần thu'), 0);
    x := jsonb_strip_nulls(jsonb_build_object('nguoi_giao', a, 'hen_giao', p_dl ->> 'hen_giao', 'dia_chi', left(nullif(trim(p_dl ->> 'dia_chi'), ''), 300), 'cod', v_cod, 'ghi_giao', left(nullif(trim(p_dl ->> 'ghi_giao'), ''), 300)));
    if d.buoc <> 'da_dat_vc' then
      if d.buoc <> 'da_dong' then
        c := coalesce(d.ct -> 'dong', '{}') || jsonb_build_object('nguoi_dong', coalesce(nullif(d.ct #>> '{dong,nguoi_dong}', ''), v_ten));
        update vh_don set buoc = 'da_dong', so_kien = n, ct = ct || jsonb_build_object('dong', c), cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
        perform vh__tvc_log(d, 'da_dong', n || ' kiện', jsonb_build_object('dong', c), v_ten, v_id);
      end if;
      m := vh__cap_nb(d.ma_van_don);
    else m := d.ma_van_don; end if;
    update vh_don set buoc = 'da_dat_vc', hang_vc = 'tugiao', ma_van_don = m, so_kien = n, ct = ct || jsonb_build_object('dat_vc', x), cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
    update vh_van_don set cod = v_cod, sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    perform vh__tvc_log(d, 'da_dat_vc', 'Giao cho ' || a || ', hẹn ' || to_char(v_hen at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM'), jsonb_build_object('dat_vc', x), v_ten, v_id);

  elsif p_viec = 'xuat_phat' then
    if d.buoc <> 'da_dat_vc' then raise exception '%', case when vh__nhom7(d.buoc) then 'Đơn đã xuất phát rồi' when d.buoc = 'khach_nhan' then 'Đơn đã giao xong' else 'Đơn chưa phân công giao' end; end if;
    c := jsonb_build_object('nguoi', v_ten, 'xac_nhan', d.ct #>> '{dat_vc,nguoi_giao}');
    update vh_don set buoc = 'da_gui', cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma;
    n := vh__giao(v_ma, null, v_ten, d.ct #>> '{dat_vc,nguoi_giao}', v_ten, v_id);
    select * into d from vh_don where ma_dh = v_ma; c := c || jsonb_build_object('kien', d.kien_giao);
    update vh_don set ct = ct || jsonb_build_object('ban_giao', c) where ma_dh = v_ma returning * into d;
    perform vh__tvc_log(d, 'da_gui', 'Xuất phát đi giao' || case when nk > 0 then ' · ' || d.kien_giao || '/' || nk || ' kiện' else '' end, jsonb_build_object('ban_giao', c), v_ten, v_id);

  elsif p_viec = 'ket_qua' then
    if not vh__nhom7(d.buoc) then raise exception '%', case when d.buoc = 'khach_nhan' then 'Đơn đã xác nhận giao xong rồi' else 'Bấm Xác nhận xuất phát trước' end; end if;
    kq := p_dl ->> 'kq'; if kq is null or kq not in ('du', 'mot_phan', 'khong') then raise exception 'Chọn kết quả giao hàng'; end if;
    a := left(nullif(trim(p_dl ->> 'ly_do'), ''), 300); if kq <> 'du' and a is null then raise exception '%', case kq when 'khong' then 'Ghi lý do không giao được' else 'Ghi rõ phần chưa giao và lý do' end; end if;
    if kq <> 'khong' and not exists (select 1 from vh_tep where ma_dh = v_ma and giai_doan = 'nhan') then raise exception 'Đính kèm ảnh giao hàng Timemark trước khi xác nhận'; end if;
    v_hen := vh__gio(p_dl ->> 'hen_lai');
    -- tiền: tách khỏi trạng thái giao. Mỗi lần xác nhận ghi số thu LẦN NÀY (lan); tien_mat / ck / thuc_thu là cộng dồn, con = còn phải thu.
    select coalesce(w.cod, 0) into v_cod from vh_van_don w where w.ma_van_don = d.ma_van_don; v_cod := coalesce(v_cod, 0);
    v_cu := coalesce(d.ct -> 'thu', '{}'); v_con := case when v_cu ->> 'kieu' = 'truoc' then 0 else greatest(v_cod - coalesce(vh__so(v_cu ->> 'thuc_thu'), 0), 0) end; x := null;
    kieu := nullif(p_dl ->> 'thu_kieu', '');
    -- lúc phân công không ghi số cần thu: số người giao ghi thành số cần thu; giao nhiều lần thì cộng dồn
    if kq <> 'khong' and v_con = 0 and kieu in ('tien_mat', 'ck', 'hen_ck') and (v_cod = 0 or v_cu ->> 'khai' = '1') then
      if exists (select 1 from vh_van_don where ma_van_don = d.ma_van_don and cod_doi_luc is not null) then raise exception 'Kế toán đã đối soát tiền đơn này — báo Kế toán ghi thêm'; end if;
      v_thu := vh__tvc_tien(p_dl ->> 'thuc_thu', 'Số tiền'); if coalesce(v_thu, 0) = 0 then raise exception '%', case kieu when 'hen_ck' then 'Nhập số tiền khách còn phải trả' else 'Nhập số tiền khách trả' end; end if;
      v_khai := true; v_cod := v_cod + v_thu; v_con := v_thu;
      update vh_van_don set cod = v_cod, sua_luc = now(), sua_boi = v_ten where ma_van_don = d.ma_van_don;
      update vh_don set ct = jsonb_set(ct, '{dat_vc,cod}', to_jsonb(v_cod)) where ma_dh = v_ma;
    end if;
    if kq <> 'khong' and (v_con > 0 or (kieu = 'truoc' and v_cod = 0)) then
      v_luc := coalesce(vh__gio(p_dl ->> 'luc_tt'), now()); if kieu in ('tien_mat', 'ck') and v_luc > now() + interval '5 minutes' then raise exception 'Giờ khách trả tiền chưa tới — kiểm lại ngày giờ'; end if;
      if kieu is null or kieu not in ('truoc', 'tien_mat', 'ck', 'hen_ck') then raise exception 'Chọn khách thanh toán thế nào'; end if;
      v_thu := case when kieu in ('tien_mat', 'ck') then vh__tvc_tien(p_dl ->> 'thuc_thu', 'Số tiền thực thu') else 0 end;
      if v_thu is null or (kieu in ('tien_mat', 'ck') and v_thu = 0) then raise exception 'Nhập số tiền thực thu'; end if;
      if v_thu > v_con then raise exception 'Số thực thu lớn hơn số còn phải thu (%)', vh__tien(v_con); end if;
      v_con := case when kieu = 'truoc' then 0 else v_con - v_thu end;
      x := jsonb_strip_nulls(jsonb_build_object('kieu', kieu, 'can_thu', v_cod, 'lan', v_thu, 'tien_mat', coalesce(vh__so(v_cu ->> 'tien_mat'), 0) + case when kieu = 'tien_mat' then v_thu else 0 end,
        'ck', coalesce(vh__so(v_cu ->> 'ck'), 0) + case when kieu = 'ck' then v_thu else 0 end, 'thuc_thu', coalesce(vh__so(v_cu ->> 'thuc_thu'), 0) + v_thu, 'con', v_con,
        'hen_ck', case when v_con > 0 then vh__ngay(left(p_dl ->> 'hen_ck', 10)) end, 'hen_ck_gio', case when v_con > 0 then vh__gio(p_dl ->> 'hen_ck') end,
        'luc_tt', case when kieu in ('tien_mat', 'ck') then v_luc else vh__gio(v_cu ->> 'luc_tt') end, 'khai', case when v_khai or v_cu ->> 'khai' = '1' then '1' end, 'nguoi', v_ten, 'luc', now()));
      update vh_van_don set cod_thu = case when kieu = 'truoc' then v_cod else vh__so(x ->> 'thuc_thu') end, sua_luc = now(), sua_boi = v_ten where ma_van_don = d.ma_van_don and cod_doi_luc is null;
    end if;
    -- kiện khách nhận
    v_so := case when kq = 'du' then array(select so from vh_kien where ma_dh = v_ma) when kq = 'mot_phan' and jsonb_typeof(p_dl -> 'so') = 'array' then array(select jsonb_array_elements_text(p_dl -> 'so')::int) else '{}' end;
    if kq = 'mot_phan' and nk > 1 and cardinality(v_so) = 0 then raise exception 'Chọn kiện khách đã nhận'; end if;
    if exists (select 1 from vh_kien where ma_dh = v_ma and so = any (v_so) and giao_luc is null) then raise exception 'Có kiện chưa xuất đi mà ghi khách đã nhận'; end if;
    if kq <> 'khong' then update vh_kien set nhan_luc = case when so = any (v_so) then coalesce(nhan_luc, now()) end, nhan_tt = case when so = any (v_so) then 'du' end, nhan_boi = case when so = any (v_so) then v_ten end where ma_dh = v_ma; perform vh__giao_tinh(v_ma); end if;
    select * into d from vh_don where ma_dh = v_ma;
    c := jsonb_strip_nulls(jsonb_build_object('kq', kq, 'kien', case when nk > 0 then lpad(d.kien_nhan::text, 2, '0') || '/' || lpad(nk::text, 2, '0') end, 'ly_do', a, 'ghi_chu', left(nullif(trim(p_dl ->> 'ghi_chu'), ''), 300), 'nguoi', v_ten, 'luc', now(), 'hen_lai', case when v_hen is not null then p_dl ->> 'hen_lai' end));
    gc := concat_ws(' · ', case kq when 'du' then 'Giao đủ' when 'mot_phan' then 'Giao một phần' else 'Không giao được' end, case when nk > 0 and kq <> 'khong' then 'khách nhận ' || d.kien_nhan || '/' || nk || ' kiện' end, a,
      case x ->> 'kieu' when 'truoc' then 'đã thanh toán trước' when 'tien_mat' then 'khách trả tiền mặt ' || vh__tien(v_thu) || ' lúc ' || to_char(v_luc at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM') when 'ck' then 'khách chuyển khoản ' || vh__tien(v_thu) || ' lúc ' || to_char(v_luc at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM')
        when 'hen_ck' then 'khách chưa thanh toán' || coalesce(', hẹn ' || to_char(vh__gio(p_dl ->> 'hen_ck') at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM'), '') end, case when x is not null and v_con > 0 then 'còn phải thu ' || vh__tien(v_con) end);
    if kq = 'du' then
      update vh_don set buoc = 'khach_nhan', ct = ct || jsonb_strip_nulls(jsonb_build_object('nhan_hang', c || '{"tinh_trang":"du"}', 'thu', x)), van_de = case when van_de ->> 'tvc' = '1' then null else van_de end, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
      perform vh__tvc_log(d, 'khach_nhan', gc, jsonb_strip_nulls(jsonb_build_object('nhan_hang', c, 'thu', x)), v_ten, v_id);
    else
      select coalesce((select ten from vh_nhan_su where ten = vh__kd_ten(d, o.sold_by_name) and dang_lam limit 1), d.ct #>> '{dat_vc,nguoi_giao}') into v_xl;
      update vh_don set ct = jsonb_set(ct || jsonb_strip_nulls(jsonb_build_object('nhan_hang', c, 'thu', x)), '{dat_vc,hen_giao}', case when v_hen is not null then p_dl -> 'hen_lai' else coalesce(ct #> '{dat_vc,hen_giao}', '""') end),
        van_de = jsonb_strip_nulls(jsonb_build_object('tvc', '1', 'nd', case kq when 'khong' then 'Không giao được: ' else 'Giao một phần: ' end || a, 'so_lieu', case when nk > 0 then 'Khách nhận ' || d.kien_nhan || '/' || nk || ' kiện' end, 'nguoi_xl', v_xl, 'hen', case when v_hen is not null then p_dl ->> 'hen_lai' end, 'nguoi', v_ten, 'luc', now())),
        cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
      perform vh__tvc_log(d, 'van_de', gc, jsonb_strip_nulls(jsonb_build_object('nhan_hang', c, 'thu', x)), v_ten, v_id);
    end if;
  else raise exception 'Việc không hợp lệ'; end if;
  perform vh__canh_ghi(v_ma);
  return jsonb_build_object('ok', true, 'buoc', d.buoc, 'ma_van_don', d.ma_van_don);
end $function$;

CREATE OR REPLACE FUNCTION public.vh_nguoi_luu(p_ma text, p_ten text, p_ns jsonb DEFAULT NULL::jsonb, p_tk jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); t text := left(trim(coalesce(p_ten, '')), 40); k jsonb; n text := lower(trim(coalesce(p_tk->>'nick', ''))); i int := (p_ns->>'id')::int; v_cu text;
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  if p_ns is null and p_tk is null then return jsonb_build_object('loi', 'Chưa có gì để lưu'); end if;
  if p_ns is not null and exists (select 1 from vh_nhan_su where lower(ten) = lower(t) and id is distinct from i) then return jsonb_build_object('loi', 'Đã có nhân sự tên ' || t); end if;
  if p_tk is not null and (p_tk->>'moi')::boolean and exists (select 1 from vh_tk where nick = n) then return jsonb_build_object('loi', 'Tên đăng nhập ' || n || ' đã có người dùng'); end if;
  v_cu := coalesce((select ten from vh_nhan_su where id = i), (select ten from vh_tk where nick = n));
  begin
    if p_ns is not null then
      k := vh_ns_luu(p_ma, i, p_ns->>'ma', t, p_ns->>'don_vi', p_ns->>'chuc_danh', p_ns->>'khoi', (p_ns->>'dang_lam')::boolean);
      if k ? 'loi' then raise exception using errcode = 'VH001', message = k->>'loi'; end if;
    end if;
    if p_tk is not null then
      k := vh_tk_luu(p_ma, n, t, p_tk->>'vai', p_tk->>'mk', coalesce((p_tk->>'khoa')::boolean, false));
      if k ? 'loi' then raise exception using errcode = 'VH001', message = k->>'loi'; end if;
    end if;
    if v_cu is not null and v_cu <> t then perform vh__doi_ten(v_cu, t); end if;   -- đổi tên: đơn đang giao cho người đó đổi theo
  exception when sqlstate 'VH001' then return jsonb_build_object('loi', sqlerrm);
  end;
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION public.vh_tb(p_ma text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); u text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  u := vh__tb_toi(); if u is null then return jsonb_build_object('dong', '[]'::jsonb, 'chua', 0, 'may', 0); end if;
  return jsonb_build_object('chua', (select count(*) from vh_tb where nick = u and doc_luc is null and xong_luc is null and an_luc is null and gui_tu <= now()), 'may', (select count(*) from vh_day where nick = u),
    'dong', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'ma', ma_dh, 'loai', loai, 'td', tieu_de, 'nd', nd, 'luc', gui_tu, 'doc', doc_luc is not null, 'xong', xong_luc is not null) order by gui_tu desc, id desc)
      from (select * from vh_tb where nick = u and an_luc is null and gui_tu <= now() and luc > now() - interval '14 days' order by gui_tu desc, id desc limit 60) z), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_chuong(p_ma text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('vai', v, 'dong', coalesce((
    select jsonb_agg(z order by z ->> 'luc' desc) from (
      select jsonb_build_object('loai', 'don', 'an', s.id::text, 'ma', d.ma_dh, 'ma_dh', d.ma_dh, 'canh', s.canh, 'muc', s.muc, 'buoc', vh__che_buoc(d.buoc), 'chi_nhanh', coalesce(o.branch_name, d.ct #>> '{nb,tu}'),
               'khach', case when d.loai = 'nb' then 'Điều chuyển' when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
               'chi', case when v in ('kho', 'nv') then left(s.nguyen_nhan, 160) end, 'luc', least(coalesce(s.han, s.mo_luc), now()))
      from vh_canh_so s join vh_don d using (ma_dh)
      left join lateral (select * from vh__ko() k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
      where s.dong_luc is null and not exists (select 1 from vh_tb_an a where a.nick = vh__tb_toi() and a.khoa = s.id::text) and (vh__co_bp('ql') or vh__chan_canh(vh__tb_toi(), d, s.canh, s.bp, s.nguoi, o.branch_name, o.sold_by_name) is null)
      union all
      select jsonb_build_object('loai', 'vd', 'an', y.ma_van_don || ':' || y.canh, 'ma', y.ma_van_don, 'ma_dh', null, 'canh', y.canh, 'chi', y.vc_tt, 'tinh', y.tinh_nhan,
               'luc', case y.canh when 'qua_hen' then y.vc_du_kien when 'chua_lay' then y.tao_luc + interval '4 hours' when 'dung_im' then y.vc_luc + interval '24 hours' else coalesce(y.vc_luc, y.tao_luc) end)
      from (select vd.*, vh__canh_vd(vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), vd.vc_tt_id, vd.tao_luc, vd.vc_luc, vd.vc_du_kien) canh from vh_vd vd where vd.ma_dh is null and vd.tao_luc > now() - interval '90 days') y
      where y.canh is not null and not exists (select 1 from vh_tb_an a where a.nick = vh__tb_toi() and a.khoa = y.ma_van_don || ':' || y.canh) and vh__co_bp('kt', 'ql')) t(z)), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_bang(p_ma text, p_loc jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb; c jsonb := vh__ch(); hn date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  l_tu date := coalesce(vh__ngay(p_loc ->> 'tu'), hn - 6); l_den date := coalesce(vh__ngay(p_loc ->> 'den'), hn); l_b text := coalesce(p_loc ->> 'buoc', ''); l_cs text := coalesce(p_loc ->> 'cs', '');
  l_nv text := coalesce(p_loc ->> 'nv', ''); l_h text := coalesce(p_loc ->> 'hang', ''); l_loai text := coalesce(p_loc ->> 'loai', ''); l_ngay date := vh__ngay(p_loc ->> 'ngay'); l_chi text := coalesce(p_loc ->> 'chi', '');
  l_bo int := greatest(coalesce(vh__so(p_loc ->> 'bo'), 0), 0)::int; l_lay int := least(greatest(coalesce(vh__so(p_loc ->> 'lay'), 50), 1), 200)::int;
  q text := nullif(replace(replace(trim(coalesce(p_loc ->> 'tim', '')), '%', ''), '_', '\_'), '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if l_den - l_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with ko as materialized (select distinct on (code) code, status, branch_name, sold_by_name, customer_name, customer_code, giao_khu_vuc, giao_dia_chi, modified_date from vh__ko() where kiot_da_xoa is null order by code, modified_date desc nulls last),   -- kiot_orders (app MKT) không có chỉ mục theo mã đơn: đọc 1 lần rồi ghép
  a as materialized (
    select d.ma_dh, (d.len_luc at time zone 'Asia/Ho_Chi_Minh')::date ngay, d.len_luc, d.mau, d.loai, d.ghi_chu, d.ct #>> '{yc,noi_dong}' noi_dong, d.ct #>> '{yc,ngay_can}' ngay_can, d.buoc_luc,
      coalesce(o.branch_name, d.ct #>> '{nb,tu}') cs, coalesce(o.sold_by_name, d.len_boi) nv, case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct #>> '{nb,den}', '?') else o.customer_name end khach,
      o.giao_khu_vuc, o.giao_dia_chi, o.customer_code, vh__gan_toi(d, vh__tinh(d, coalesce(o.status = 4 or kc.tt = 4, false), coalesce(o.sold_by_name, d.len_boi), c), coalesce(o.branch_name, ''), o.sold_by_name) t
    from vh_don d
    left join ko o on o.code = d.ma_dh
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh
    where d.mau or (case when q is null then (d.len_luc at time zone 'Asia/Ho_Chi_Minh')::date between l_tu and l_den
        or d.buoc not in ('khach_nhan', 'hoan') or d.van_de is not null or d.ct #>> '{nhan_hang,tu_dong}' = 'true' or exists (select 1 from vh_canh_so s where s.ma_dh = d.ma_dh and s.dong_luc is null)
      else d.ma_dh ilike '%' || q || '%' or o.customer_name ilike '%' || q || '%' or o.sold_by_name ilike '%' || q || '%' or exists (select 1 from vh_van_don w where w.ma_dh = d.ma_dh and w.ma_van_don ilike '%' || q || '%') end)),
  x0 as (select a.*, vh__che_buoc(t ->> 'b') b, (q is not null or a.ngay between l_tu and l_den) trong, jsonb_array_length(t -> 'canh') > 0 cy, (t ? 'toi' or t -> 'canh' @> '[{"lam":true}]') toi from a where not mau and (l_loai = '' or a.loai = l_loai) and (coalesce(p_loc ->> 'giao', '') <> 'true' or coalesce(a.giao_dia_chi, '') <> '')),
  x as (select * from x0 where (l_cs = '' or cs = l_cs) and (l_nv = '' or nv = l_nv) and (l_h = '' or t ->> 'hang' = l_h or exists (select 1 from vh_van_don w where w.ma_dh = x0.ma_dh and w.hieu_luc and w.hang_vc = l_h))),
  y0 as (select * from x where case when l_b = 'chu_y' then cy when l_b = 'toi' then toi when not trong then false when l_b = '' then true when l_b = 'bg' then vh__nhom7(b) when l_b = 'van_de' then t #>> '{canh,0,ma}' = 'van_de'
                                    when l_b = 'mot_phan' then t ->> 'mot_phan' = 'true' when l_b like 'cod:%' then t ->> 'cod_tt' = substr(l_b, 5) else b = l_b end),
  y as (select * from y0 where l_ngay is null or (ngay = l_ngay and case l_chi when 'cho_dong' then t ->> 'cho_dong' = 'true' when 'cho_giao' then t ->> 'cho_giao' = 'true' when 'chua_du' then t ->> 'du' = 'false' and b <> 'huy' when 'qua_han' then t ->> 'qua_han' = 'true' when 'du' then t ->> 'du' = 'true' and b <> 'huy' else b <> 'huy' end)),
  p as (select * from (select a.*, vh__che_buoc(t ->> 'b') b, true trong, false cy, false toi, 0 k from a where mau and l_bo = 0 and l_ngay is null and l_b not in ('chu_y', 'toi') union all (select y.*, 1 from y order by len_luc desc, ma_dh desc offset l_bo limit l_lay)) z)
  select jsonb_build_object('vai', v, 'vt', current_setting('vh.vt', true), 'bp', string_to_array(current_setting('vh.bp', true), ','), 'xem_dc', vh__xem_dc(), 'luc', now(),
    'tong', (select count(*) from y), 'chu_y', (select count(*) from x where cy), 'cua_toi', (select count(*) from x where toi), 'chu_y_ngoai', (select count(*) from x where cy and not trong),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select b, count(*) n from x where trong group by b) z), '{}'),
    'ngay', coalesce((select jsonb_agg(z order by z.ngay desc) from (select ngay, count(*) tong, count(*) filter (where t ->> 'cho_dong' = 'true') cho_dong, count(*) filter (where t ->> 'cho_giao' = 'true') cho_giao,
        count(*) filter (where t ->> 'du' = 'false') chua_du, count(*) filter (where t ->> 'qua_han' = 'true') qua_han, count(*) filter (where t ->> 'du' = 'true') du from y0 where b <> 'huy' group by ngay) z), '[]'),
    'so_ngay', (select count(distinct ngay) from y),
    'ds_cs', coalesce((select jsonb_agg(distinct cs) from x0 where cs is not null), '[]'), 'ds_nv', coalesce((select jsonb_agg(distinct nv) from x0 where nv is not null), '[]'),
    'dong', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'len_luc', p.len_luc, 'mau', p.mau, 'loai', p.loai, 'noi_dong', p.noi_dong, 'ngay_can', p.ngay_can, 'cs', p.cs, 'nv', p.nv, 'b', p.b, 'xong_luc', p.buoc_luc ->> 'khach_nhan',
          'khach', case when v in ('kho', 'nv') then p.khach else vh__bo_so(p.khach) end, 'tinh', vh__tinh_giao(p.ma_dh, p.giao_khu_vuc, p.giao_dia_chi, p.customer_code), 'trong', p.trong))
          || case when p.mau then p.t - 'canh' when v in ('kho', 'nv') then p.t else p.t - array['cuoc', 'cuoc_dat', 'cuoc_tt', 'chiu', 'cod', 'cod_tt', 'canh'] end
        order by p.k, p.len_luc desc, p.ma_dh desc) from p), '[]')) into r;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.vh_tk_ds(p_ma text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma);
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  return jsonb_build_object('tk', coalesce((select jsonb_agg(jsonb_build_object('nick', t.nick, 'ten', t.ten, 'vai', t.vai, 'anh', (select anh from vh_tk_anh z0 where z0.nick = t.nick), 'khoa', t.khoa, 'tao_luc', t.tao_luc, 'vao_luc', t.vao_luc, 'tao_boi', t.tao_boi,
      'ds_may', (select jsonb_agg(jsonb_build_object('may', y.may, 'bat', y.tao_luc, 'nhan', y.ok_luc, 'loi', y.loi > 0, 'mota', y.mota, 'mo', y.mo_luc, 'duoi', right(y.endpoint, 10)) order by y.id) from vh_day y where y.nick = t.nick),
      'tt', z.tt, 'tt_nd', z.nd, 'tt_luc', z.luc) order by t.vai, t.nick) from vh_tk t left join vh_day_tt z on z.nick = t.nick), '[]'),
    'ma_chung', (select jsonb_build_object('doi_luc', doi_luc, 'doi_boi', doi_boi) from vh_ma where vai = 'kho'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_don_them(p_ma text, p_ma_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); d vh_don; o kiot_orders; v_huy boolean; tien boolean := v in ('kho', 'nv');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into d from vh_don where ma_dh = upper(trim(p_ma_dh)); if d.ma_dh is null then return '{}'; end if;
  select * into o from vh__ko() where code = d.ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  v_huy := coalesce(o.status = 4, false) or exists (select 1 from vh_kiot_chuyen where ma = d.ma_dh and tt = 4 and d.loai = 'nb');
  return jsonb_build_object('tvc', case when vh__pt(d.ct) is not null then jsonb_build_object('pt', vh__pt(d.ct), 'phan_cong', vh__tvc_duoc('phan_cong', d, coalesce(o.branch_name, '')) is null, 'gui', vh__tvc_duoc('gui', d, coalesce(o.branch_name, '')) is null, 'giao', vh__tvc_duoc('giao', d, coalesce(o.branch_name, '')) is null) end, 'vt', current_setting('vh.vt', true), 'bp', string_to_array(current_setting('vh.bp', true), ','),
    'duoc', case when vh__tb_toi() is not null and not d.mau then (select jsonb_agg(vh__chan(vh__tb_toi(), d, case when d.loai = 'nb' then '{kho}'::text[] else vh__bp_buoc(x) end, x, o.branch_name, o.sold_by_name) is null order by i) from unnest(array['yc', 'nhan', 'dc', 'dc_xong', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang']) with ordinality z(x, i)) end,
    'nguoi_dx', case when d.loai <> 'nb' then vh__kd_ten(d, o.sold_by_name) end, 'hang_giao', case when d.loai <> 'nb' then vh__hang_giao(d.ma_dh) end,
    'duoc_vd', case when d.van_de is not null then vh__chan_vd(vh__tb_toi(), d, o.branch_name, o.sold_by_name) is null end,
    't', vh__gan_toi(d, vh__tinh(d, v_huy, coalesce(o.sold_by_name, d.len_boi), vh__ch()), coalesce(o.branch_name, ''), o.sold_by_name) - case when tien then '{}'::text[] else array['cuoc', 'cuoc_dat', 'cuoc_tt', 'chiu', 'cod', 'cod_tt', 'canh'] end,
    'kien', coalesce((select jsonb_agg(jsonb_build_object('so', k.so, 'ma', k.ma_kien, 'kg', k.kg, 'kt', k.kt, 'giao_luc', k.giao_luc, 'nhan_luc', k.nhan_luc, 'nhan_tt', k.nhan_tt,
        'mvd', (select x.ma_van_don from vh_kien_vd x where x.ma_kien = k.ma_kien and x.den_luc is null),
        'cu', (select jsonb_agg(jsonb_build_object('mvd', x.ma_van_don, 'tu', x.tu_luc, 'den', x.den_luc, 'ly_do', x.ly_do, 'nguoi', x.nguoi) order by x.tu_luc) from vh_kien_vd x where x.ma_kien = k.ma_kien and x.den_luc is not null)) order by k.so) from vh_kien k where k.ma_dh = d.ma_dh), '[]'),
    'vdon', case when tien then coalesce((select jsonb_agg(to_jsonb(x) - 'w' || jsonb_strip_nulls(to_jsonb(x.w) - array['cuoc_tt', 'cuoc_dat', 'cod', 'tra_hang', 'chiu_phi']) || jsonb_build_object('cuoc_tay', (x.w).cuoc_tt) order by x.hieu_luc desc, (x.w).tao_luc) from vh__vdon(d.ma_dh) x), '[]') else '[]' end,
    'giao', coalesce((select jsonb_agg(jsonb_build_object('luc', g.luc, 'so', g.so, 'kien', g.kien, 'nguoi', coalesce(g.nguoi, g.ghi_boi), 'xac_nhan', g.xac_nhan, 'huy', g.huy) order by g.luc) from vh_giao g where g.ma_dh = d.ma_dh), '[]'),
    'canh_cu', coalesce((select jsonb_agg(to_jsonb(s) order by s.dong_luc desc) from (select canh, nguyen_nhan, ket_qua, tre_phut, nguoi, bp, mo_luc, dong_luc, xl_boi from vh_canh_so where ma_dh = d.ma_dh and dong_luc is not null order by dong_luc desc limit 30) s), '[]'),
    'sua', case when v in ('kho', 'nv') then coalesce((select jsonb_agg(z order by z.luc desc) from (select bang, khoa, viec, cu, moi, nguoi, luc from vh_so_sua s where s.ma_dh = d.ma_dh
        and (vh__xem_dc() or coalesce(s.cu::text, '') || coalesce(s.moi::text, '') !~ '(dieu_chuyen|ct\.dc|cho_don|tu_cs)') order by luc desc limit 60) z), '[]') else '[]' end);
end $function$;

-- ══ Chỉ đổi chỗ đọc đơn Kiot: bảng kiot_orders → vh__ko() (kèm đơn vừa tải thẳng từ Kiot) ══
CREATE OR REPLACE FUNCTION public.vh_don_ct(p_ma text, p_ma_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; d vh_don; kc vh_kiot_chuyen;
        v_qt boolean := vh__qt(); v_gui bigint; v_buoc text; v_cho_ql boolean;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into d from vh_don where ma_dh = v_ma;
  if d.loai = 'nb' then select * into kc from vh_kiot_chuyen where ma = v_ma; end if;
  if coalesce(d.loai, 'khach') <> 'nb' then
    select * into o from vh__ko() where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
    if o.id is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  end if;
  select sum(so_kien) into v_gui from vh_vd where ma_dh = v_ma;
  v_buoc := case when o.status = 4 or kc.tt = 4 then 'huy' else coalesce(d.buoc, 'cho_dong') end;
  -- 03–04 chỉ Quản lý / Quản trị thấy: vai khác thấy đơn ở 02; cho_ql = còn chờ Quản lý, chưa đóng hàng được
  v_cho_ql := not vh__xem_dc() and d.loai = 'khach' and (v_buoc = 'dieu_chuyen' or (v_buoc = 'da_nhan' and coalesce(d.ct #>> '{nhan,dieu_chuyen}', '') = 'true'));
  v_buoc := vh__che_buoc(v_buoc); d.ct := vh__che_ct(d.ct);
  return jsonb_build_object(
    'vai', v, 'quan_tri', v_qt, 'xem_dc', vh__xem_dc(), 'cho_ql', coalesce(v_cho_ql, false),
    'don', jsonb_build_object('ma_dh', v_ma, 'ngay', coalesce(o.purchase_date, d.len_luc), 'chi_nhanh', coalesce(o.branch_name, d.ct -> 'nb' ->> 'tu'),
              'sale', coalesce(o.sold_by_name, d.len_boi), 'loai', coalesce(d.loai, 'khach'), 'len_luc', d.len_luc, 'len_boi', d.len_boi,
              'khach', case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct -> 'nb' ->> 'den', '?') when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
              'khu_vuc', case when v = 'xem' then split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1) else o.giao_khu_vuc end,
              'hang', coalesce(o.items, (select jsonb_agg(jsonb_build_object('code', h ->> 'productCode', 'name', h ->> 'productName', 'qty', (h ->> 'sendQuantity')::numeric,
                        'nhan', (h ->> 'receiveQuantity')::numeric)) from jsonb_array_elements(kc.hang) h)),
              'kiot_tt', coalesce(o.status_value, case kc.tt when 1 then 'Phiếu tạm' when 2 then 'Đang chuyển' when 3 then 'Đã nhận' when 4 then 'Đã huỷ' end),
              'chuyen', case when kc.id is not null then jsonb_build_object('tu', kc.tu, 'den', kc.den, 'tt', kc.tt, 'ngay_chuyen', kc.ngay_chuyen, 'ngay_nhan', kc.ngay_nhan, 'ghi_chu', kc.ghi_chu, 'dong_bo', kc.dong_bo_luc) end,
              'buoc', v_buoc, 'chua_len', d.ma_dh is null, 'mau', coalesce(d.mau, false),
              'hang_vc', d.hang_vc, 'ma_van_don', d.ma_van_don, 'ghi_chu', d.ghi_chu,
              'cap_nhat_luc', d.cap_nhat_luc, 'cap_nhat_boi', d.cap_nhat_boi,
              'vc_tt_id', d.vc_tt_id, 'vc_tt', d.vc_tt, 'vc_luc', d.vc_luc, 'vc_du_kien', d.vc_du_kien,
              'vc_ls', coalesce(d.vc_ls, '[]'), 'vc_kiem', d.vc_kiem, 'vc_loi', d.vc_loi,
              'so_kien', d.so_kien, 'nguoi_kiem', d.nguoi_kiem, 'kien_gui', v_gui,
              'ct', coalesce(d.ct, '{}'), 'van_de', d.van_de,
              'canh', coalesce(vh__canh_them(v_buoc, coalesce(d.ct, '{}'), d.van_de), vh__canh_don(v_buoc, d.hang_vc, d.vc_tt_id, coalesce(d.len_luc, o.purchase_date), d.cap_nhat_luc, d.vc_luc, d.vc_du_kien, d.so_kien, v_gui)))
          || case when v in ('kho', 'nv') then jsonb_build_object('dia_chi', o.giao_dia_chi) else '{}' end
          || case when v in ('kho', 'nv') then jsonb_build_object('ma_kh', o.customer_code, 'tong', o.total) else '{}' end,
    'nb', coalesce((select jsonb_agg(jsonb_build_object('ma', n.ma_dh, 'buoc', n.buoc, 'tu', n.ct -> 'nb' ->> 'tu', 'den', n.ct -> 'nb' ->> 'den',
              'kiot_tt', k2.tt, 'ngay_nhan', k2.ngay_nhan, 'so_mon', jsonb_array_length(coalesce(k2.hang, '[]')), 'luc', n.len_luc) order by n.len_luc)
              from vh_don n left join vh_kiot_chuyen k2 on k2.ma = n.ma_dh where n.loai = 'nb' and n.ct -> 'nb' ->> 'cho_don' = v_ma and vh__xem_dc()), '[]'),
    'vd', coalesce((select jsonb_agg(jsonb_build_object('ma_van_don', x.ma_van_don, 'so_kien', x.so_kien, 'nhom', vh__vd_nhom(x.vc_tt_id, x.vc_loi),
              'vc_tt', x.vc_tt, 'vc_luc', x.vc_luc, 'ngay_lay', x.ngay_lay, 'nt', vh__nt_xem(x.nt, v)) order by x.tao_luc)
              from vh_vd x where x.ma_dh = v_ma), '[]'),
    'buoc', coalesce((select jsonb_agg(jsonb_build_object('buoc', vh__che_buoc(b.buoc), 'hang_vc', b.hang_vc, 'ma_van_don', b.ma_van_don,
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', case when vh__xem_dc() then b.ghi_chu else regexp_replace(b.ghi_chu, ' · cho đơn \S+$', '') end, 'ct', vh__che_ct(b.ct)) order by b.luc) from vh_buoc b where b.ma_dh = v_ma
              and (vh__xem_dc() or not (coalesce(b.ct ?| array['dc', 'dc_xong'], false) or coalesce(b.ghi_chu, '') like 'Gắn phiếu chuyển hàng%'
                   or (b.buoc = 'tep' and coalesce(b.ghi_chu, '') ~ '/(dieu_chuyen|dc_xong)-')
                   or (b.buoc in ('dieu_chuyen', 'da_dieu_chuyen') and not coalesce(b.ct ?| array['yc', 'nhan', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang'], false))))), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc, 'vi_do', t.vi_do, 'kinh_do', t.kinh_do,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma and (vh__xem_dc() or t.giai_doan not in ('dieu_chuyen', 'dc_xong'))), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_tim_kiot(p_ma text, p_q text, p_cs text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_q text := nullif(replace(replace(trim(coalesce(p_q, '')), '%', ''), '_', '\_'), ''); v_cs text := coalesce(p_cs, '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v_q is null or length(v_q) < 3 then return jsonb_build_object('vai', v, 'ds', '[]'::jsonb); end if;
  return jsonb_build_object('vai', v, 'ds', coalesce((select jsonb_agg(jsonb_build_object(
      'ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name,
      'khach', case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
      'tong', case when v in ('kho', 'nv') then o.total end, 'kiot_tt', o.status_value, 'huy', o.status = 4,
      'da_len', exists (select 1 from vh_don d where d.ma_dh = o.code)) order by o.purchase_date desc)
    from (select distinct on (k.code) k.* from vh__ko() k
          where k.kiot_da_xoa is null and (k.code ilike '%' || v_q || '%' or k.customer_name ilike '%' || v_q || '%')
          order by k.code, k.modified_date desc nulls last) o
    where (v_cs = '' or o.branch_name = v_cs)
      and o.code in (select k2.code from vh__ko() k2 where k2.kiot_da_xoa is null and (v_cs = '' or k2.branch_name = v_cs)
                       and (k2.code ilike '%' || v_q || '%' or k2.customer_name ilike '%' || v_q || '%')
                     order by k2.purchase_date desc nulls last limit 30)
    ), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_in_phieu(p_ma text, p_ma_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ma text := upper(trim(coalesce(p_ma_dh, ''))); o kiot_orders; v_ma_sp text[];
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into o from vh__ko() where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is not null then
    select array_agg(distinct h ->> 'code') into v_ma_sp from jsonb_array_elements(coalesce(o.items, '[]')) h;
  else
    select array_agg(distinct h ->> 'productCode') into v_ma_sp from vh_kiot_chuyen k, jsonb_array_elements(k.hang) h where k.ma = v_ma;
  end if;
  return jsonb_build_object('vai', v, 'kenh', o.sale_channel,
    'hang', coalesce((select jsonb_object_agg(c, jsonb_build_object('dv', coalesce(kh.don_vi, sh.don_vi), 'anh', coalesce(kh.anh, sh.anh ->> 0)))
      from unnest(coalesce(v_ma_sp, '{}')) c
      left join lateral (select x.don_vi, x.anh from kt_kiot_hang x where x.ma = c order by x.sua_kiot desc nulls last limit 1) kh on true
      left join lateral (select y.don_vi, y.anh from sp_hang y where y.ma = c and not coalesce(y.da_xoa, false) limit 1) sh on true), '{}'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh__cs_don(d vh_don, p_cs text, p_sale text, OUT dv text, OUT dk text, OUT den text, OUT sale text)
 RETURNS record
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if d.loai = 'nb' then p_cs := d.ct #>> '{nb,tu}'; p_sale := d.len_boi; den := vh__tb_dv(d.ct #>> '{nb,den}');
  elsif p_cs is null then select o.branch_name, o.sold_by_name into p_cs, p_sale from vh__ko() o where o.code = d.ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1; end if;
  dv := vh__tb_dv(p_cs); sale := coalesce(nullif(p_sale, ''), d.len_boi);
  select n.don_vi into dk from vh_nhan_su n where n.ten = d.ct #>> '{nhan,ql}' and n.dang_lam limit 1;
  dk := coalesce(dk, case when d.loai = 'nb' or d.ct #>> '{yc,noi_dong}' = 'cua_hang' then dv else 'Kho Shidai' end);
end $function$;

CREATE OR REPLACE FUNCTION public.vh__canh_ghi(p_ma_dh text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d vh_don; cs jsonb; v_huy boolean; v_sale text;
begin
  select * into d from vh_don where ma_dh = p_ma_dh; if d.ma_dh is null or d.mau then return; end if;
  select o.status = 4, o.sold_by_name into v_huy, v_sale from vh__ko() o where o.code = p_ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1;
  if d.loai = 'nb' then select tt = 4 into v_huy from vh_kiot_chuyen where ma = p_ma_dh; v_sale := d.len_boi; end if;
  if v_huy and d.huy_luc is null then update vh_don set huy_luc = now() where ma_dh = p_ma_dh; elsif not v_huy and d.huy_luc is not null then update vh_don set huy_luc = null where ma_dh = p_ma_dh; end if;
  cs := vh__tinh(d, coalesce(v_huy, false), v_sale, vh__ch()) -> 'canh';
  update vh_canh_so s set dong_luc = now(), tre_phut = greatest(0, extract(epoch from now() - coalesce(s.han, s.mo_luc)) / 60)::int, ket_qua = coalesce(s.ket_qua, 'Đã làm xong việc bị trễ')
  where s.ma_dh = p_ma_dh and s.dong_luc is null and not exists (select 1 from jsonb_array_elements(cs) e where e ->> 'ma' = s.canh and coalesce(e ->> 'khoa', '') = s.khoa);
  insert into vh_canh_so (ma_dh, canh, khoa, muc, bp, nguoi, han, nguyen_nhan)
  select p_ma_dh, e ->> 'ma', coalesce(e ->> 'khoa', ''), e ->> 'muc', e ->> 'bp', e ->> 'nguoi', (e ->> 'han')::timestamptz, e ->> 'nd' from jsonb_array_elements(cs) e
  where not exists (select 1 from vh_canh_so s where s.ma_dh = p_ma_dh and s.canh = e ->> 'ma' and s.khoa = coalesce(e ->> 'khoa', '') and s.dong_luc is null) on conflict do nothing;
end $function$;

CREATE OR REPLACE FUNCTION public.vh__loc(p_tu date, p_den date, p_tim text, p_chi_giao boolean)
 RETURNS TABLE(ma_dh text, ngay timestamp with time zone, chi_nhanh text, sale text, khach text, tong numeric, kiot_tt text, dia_chi text, khu_vuc text, buoc text, hang_vc text, ma_van_don text, ghi_chu text, cap_nhat_luc timestamp with time zone, cap_nhat_boi text, so_anh integer, so_video integer, vc_tt_id integer, vc_tt text, vc_luc timestamp with time zone, vc_du_kien timestamp with time zone, so_kien integer, kien_gui bigint, ct jsonb, van_de jsonb, canh text, len_luc timestamp with time zone, loai text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with q as (select nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '') q),
  z as (
    select d.ma_dh code, coalesce(o.purchase_date, d.len_luc, d.cap_nhat_luc) purchase_date,
           coalesce(o.branch_name, d.ct -> 'nb' ->> 'tu') branch_name, coalesce(o.sold_by_name, d.len_boi) sold_by_name,
           case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct -> 'nb' ->> 'den', '?') else o.customer_name end customer_name, o.total,
           coalesce(o.status_value, case kc.tt when 1 then 'Phiếu tạm' when 2 then 'Đang chuyển' when 3 then 'Đã nhận' when 4 then 'Đã huỷ' end) status_value,
           o.giao_dia_chi, o.giao_khu_vuc,
           case when o.status = 4 or kc.tt = 4 then 'huy' else vh__che_buoc(d.buoc) end buoc,
           d.hang_vc, d.ma_van_don, d.ghi_chu, d.cap_nhat_luc, d.cap_nhat_boi,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'anh' and (vh__xem_dc() or f.giai_doan not in ('dieu_chuyen', 'dc_xong')))::int so_anh,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'video' and (vh__xem_dc() or f.giai_doan not in ('dieu_chuyen', 'dc_xong')))::int so_video,
           d.vc_tt_id, d.vc_tt, d.vc_luc, d.vc_du_kien, d.so_kien,
           (select sum(v.so_kien) from vh_vd v where v.ma_dh = d.ma_dh) kien_gui,
           vh__che_ct(coalesce(d.ct, '{}')) ct, d.van_de, d.len_luc, d.loai
    from vh_don d cross join q
    left join lateral (select * from vh__ko() k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh
    where d.mau or ((not p_chi_giao or coalesce(o.giao_dia_chi, '') <> '')
      and case when q.q is null then
             (coalesce(d.len_luc, o.purchase_date, d.cap_nhat_luc) at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den
           else
             d.ma_dh ilike '%' || q.q || '%' or d.ma_van_don ilike '%' || q.q || '%'
             or o.customer_name ilike '%' || q.q || '%' or o.sold_by_name ilike '%' || q.q || '%' or (d.ct -> 'nb' ->> 'ma_kiot') ilike '%' || q.q || '%'
           end))
  select z.code, z.purchase_date, z.branch_name, z.sold_by_name, z.customer_name, z.total, z.status_value, z.giao_dia_chi, z.giao_khu_vuc, z.buoc,
         z.hang_vc, z.ma_van_don, z.ghi_chu, z.cap_nhat_luc, z.cap_nhat_boi, z.so_anh, z.so_video, z.vc_tt_id, z.vc_tt, z.vc_luc, z.vc_du_kien,
         z.so_kien, z.kien_gui, z.ct, z.van_de,
         coalesce(vh__canh_them(z.buoc, z.ct, z.van_de), vh__canh_don(z.buoc, z.hang_vc, z.vc_tt_id, coalesce(z.len_luc, z.purchase_date), z.cap_nhat_luc, z.vc_luc, z.vc_du_kien, z.so_kien, z.kien_gui)),
         z.len_luc, z.loai from z
$function$;

CREATE OR REPLACE FUNCTION public.vh_bc(p_ma text, p_loc jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb; l_tu date := vh__ngay(p_loc ->> 'tu'); l_den date := vh__ngay(p_loc ->> 'den'); l_cs text := coalesce(p_loc ->> 'cs', ''); l_ng text := coalesce(p_loc ->> 'nguoi', ''); l_v text := coalesce(p_loc ->> 'viec', '');
  t1 timestamptz; t2 timestamptz; c jsonb := vh__ch(); hien_tai boolean;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if not vh__co_bp('ql') then return jsonb_build_object('vai', v, 'loi', 'Báo cáo cuối ngày chỉ tài khoản Quản lý / Quản trị xem được'); end if;
  if l_tu is null or l_den is null or l_den < l_tu or l_den - l_tu > 370 then raise exception 'Khoảng ngày không hợp lệ (tối đa 1 năm)'; end if;
  t1 := l_tu::timestamp at time zone 'Asia/Ho_Chi_Minh'; t2 := (l_den + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh'; hien_tai := t2 > now();
  with ko as materialized (select distinct on (code) code, status, branch_name, sold_by_name, customer_name, customer_code, giao_khu_vuc, giao_dia_chi, modified_date from vh__ko() where kiot_da_xoa is null order by code, modified_date desc nulls last),
  dn as materialized (
    select d.*, coalesce(o.branch_name, d.ct #>> '{nb,tu}', 'Chưa rõ cơ sở') cs, coalesce(o.sold_by_name, d.len_boi) sale, case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct #>> '{nb,den}', '?') else o.customer_name end khach,
           (o.status = 4 or kc.tt = 4) is true da_huy, case when d.giao_du_luc is not null then greatest(d.giao_du_luc, d.len_luc) end du_luc,
           case when (o.status = 4 or kc.tt = 4) and d.giao_du_luc is null then greatest(coalesce(d.huy_luc, o.modified_date, now()), d.len_luc) end h_luc
    from vh_don d left join ko o on o.code = d.ma_dh
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh where not d.mau and d.len_luc < t2),
  dc as (select * from dn where l_cs = '' or cs = l_cs),
  k as (select * from dc where loai <> 'nb'),
  -- người tham gia từng việc, theo ngày thực hiện
  tg as materialized (
    select z.ma_dh, z.cs, z.loai, z.viec, trim(p) nguoi, z.luc, z.kien, z.giao_id from (
      select ma_dh, cs, loai, 'ql' viec, ct #>> '{nhan,ql}' ng, vh__gio(buoc_luc ->> 'da_nhan') luc, 0 kien, null::bigint giao_id from dc where buoc_luc ? 'da_nhan'
      union all select ma_dh, cs, loai, 'dong', ct #>> '{dong,nguoi_dong}', vh__gio(buoc_luc ->> 'da_dong'), coalesce(so_kien, 0), null from dc where buoc_luc ? 'da_dong'
      union all select ma_dh, cs, loai, 'kiem', nguoi_kiem, vh__gio(buoc_luc ->> 'da_dong'), coalesce(so_kien, 0), null from dc where buoc_luc ? 'da_dong'
      union all select g.ma_dh, dc.cs, dc.loai, 'ban_giao', coalesce(g.nguoi, g.ghi_boi), g.luc, g.so, g.id from vh_giao g join dc using (ma_dh) where not g.huy
      union all select b.ma_dh, dc.cs, dc.loai, 'dieu_chuyen', b.nguoi, b.luc, 0, null from vh_buoc b join dc using (ma_dh) where b.buoc in ('dieu_chuyen', 'da_dieu_chuyen') or (dc.loai = 'nb' and b.buoc in ('da_nhan', 'da_dong', 'da_gui') )) z
      cross join lateral unnest(string_to_array(coalesce(nullif(z.ng, ''), '(chưa ghi tên)'), ',')) p where z.luc >= t1 and z.luc < t2),
  hop as (select distinct ma_dh, giao_id, viec from tg where l_ng = '' or (nguoi = l_ng and (l_v = '' or viec = l_v))),
  loc_ma as (select distinct ma_dh from hop),   -- lọc người: chỉ đơn người đó tham gia; mỗi mã đếm 1 lần
  sl as (
    select (vh__gio(buoc_luc ->> 'da_dong') at time zone 'Asia/Ho_Chi_Minh')::date ngay, 1 dong, coalesce(so_kien, 0) kien_dong, 0 du, 0 kien_giao, 0 chuyen from k
      where vh__gio(buoc_luc ->> 'da_dong') >= t1 and vh__gio(buoc_luc ->> 'da_dong') < t2 and (l_ng = '' or exists (select 1 from hop h where h.ma_dh = k.ma_dh and h.viec in ('ql', 'dong', 'kiem')))
    union all select (giao_du_luc at time zone 'Asia/Ho_Chi_Minh')::date, 0, 0, 1, 0, 0 from k where giao_du_luc >= t1 and giao_du_luc < t2 and (l_ng = '' or exists (select 1 from hop h where h.ma_dh = k.ma_dh and h.viec in ('ql', 'ban_giao')))
    union all select (g.luc at time zone 'Asia/Ho_Chi_Minh')::date, 0, 0, 0, g.so, 0 from vh_giao g join k using (ma_dh) where not g.huy and g.luc >= t1 and g.luc < t2 and (l_ng = '' or exists (select 1 from hop h where h.giao_id = g.id or (h.ma_dh = g.ma_dh and h.viec = 'ql')))
    union all select (vh__gio(buoc_luc ->> 'khach_nhan') at time zone 'Asia/Ho_Chi_Minh')::date, 0, 0, 0, 0, 1 from dc where loai = 'nb' and vh__gio(buoc_luc ->> 'khach_nhan') >= t1 and vh__gio(buoc_luc ->> 'khach_nhan') < t2 and (l_ng = '' or exists (select 1 from loc_ma h where h.ma_dh = dc.ma_dh))),
  ton as materialized (select k.*, (select count(*) from vh_kien q where q.ma_dh = k.ma_dh and q.giao_luc < t2)::int kg_luc,
        (select b.buoc from vh_buoc b where b.ma_dh = k.ma_dh and b.luc < t2 and b.buoc in ('cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao') order by b.luc desc, b.id desc limit 1) b2,
        (select b.buoc = 'van_de' from vh_buoc b where b.ma_dh = k.ma_dh and b.luc < t2 and b.buoc in ('van_de', 'xong_van_de') order by b.luc desc, b.id desc limit 1) dung
      from k where not (du_luc is not null and du_luc < t2) and not (h_luc is not null and h_luc < t2)),
  ton2 as (select ton.*, vh__tinh_cu(ton.ma_dh, ton.sale, c) t, case when kg_luc > 0 then 'mot_phan' when dung then 'tam_dung' when b2 = 'dieu_chuyen' then 'cho_dc' when b2 in ('da_dong', 'da_dat_vc') then 'cho_xe' else 'dang_xl' end nhom from ton),
  vd as (select w.*, dc.cs from dc cross join lateral vh__vdon(dc.ma_dh) w),
  cs_ds as (select distinct cs from dc),
  th as (select k.cs, count(*) filter (where len_luc < t1 and not (du_luc is not null and du_luc < t1) and not (h_luc is not null and h_luc < t1)) dau, count(*) filter (where len_luc >= t1) moi,
        count(*) filter (where h_luc >= t1 and h_luc < t2) huy, count(*) filter (where du_luc >= t1 and du_luc < t2) du,
        count(*) filter (where not (du_luc is not null and du_luc < t2) and not (h_luc is not null and h_luc < t2)) cuoi from k group by k.cs),
  kg as (select k.cs, sum(g.so) so from vh_giao g join k using (ma_dh) where not g.huy and g.luc >= t1 and g.luc < t2 group by k.cs),
  cb as (select s.*, dc.cs from vh_canh_so s join dc using (ma_dh) where s.mo_luc < t2 and (s.dong_luc is null or s.dong_luc >= t1))
  select jsonb_build_object('vai', v, 'luc', now(), 'tu', l_tu, 'den', l_den, 'hien_tai', hien_tai, 'tvc', vh__tvc_bc(t1, t2, l_cs),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', x.cs, 'dau', coalesce(th.dau, 0), 'moi', coalesce(th.moi, 0), 'huy', coalesce(th.huy, 0), 'du', coalesce(th.du, 0), 'cuoi', coalesce(th.cuoi, 0), 'kien_giao', coalesce(kg.so, 0),
        'qua_han', (select count(distinct cb.ma_dh) from cb where cb.cs = x.cs and cb.dong_luc is null and cb.canh in ('chua_tiep_nhan', 'chua_dong', 'chua_dat_xe', 'xe_chua_lay', 'qua_hen')),
        'cuoc', (select sum(coalesce(cuoc_tt, cuoc_dat)) from vd where vd.cs = x.cs and hieu_luc and (vd.w).tao_luc >= t1 and (vd.w).tao_luc < t2),
        'cho_ds', (select sum(case cod_tt when 'con_no' then (vd.w).cod_thu else cod end) from vd where vd.cs = x.cs and hieu_luc and cod_tt in ('cho_ds', 'con_no'))) order by x.cs) from cs_ds x left join th using (cs) left join kg using (cs)), '[]'),
    'ngay', coalesce((select jsonb_agg(z order by ngay) from (select ngay, sum(dong) dong, sum(kien_dong) kien_dong, sum(du) du, sum(kien_giao) kien_giao, sum(chuyen) chuyen from sl group by ngay) z), '[]'),
    'nguoi', coalesce((select jsonb_agg(z order by z.don desc, z.nguoi) from (select nguoi, viec, count(distinct ma_dh) don, coalesce(sum(kien), 0) kien, (select n.don_vi from vh_nhan_su n where n.ten = tg.nguoi order by n.dang_lam desc limit 1) don_vi from tg
        where (l_ng = '' or nguoi = l_ng) and (l_v = '' or viec = l_v) group by nguoi, viec) z), '[]'),
    'ton', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', ma_dh, 'cs', cs, 'khach', khach, 'sale', sale, 'len_luc', len_luc, 'nhom', nhom, 'b', b2, 'n', so_kien, 'giao', kg_luc, 'viec', t ->> 'viec', 'bp', t ->> 'bp', 'nguoi', t ->> 'nguoi', 'han', t ->> 'han',
        'canh', (select jsonb_agg(jsonb_build_object('ma', s.canh, 'nd', s.nguyen_nhan, 'nguoi', s.nguoi, 'han', s.han, 'hen', s.hen_luc, 'ket_qua', s.ket_qua, 'mo', s.dong_luc is null)) from vh_canh_so s where s.ma_dh = ton2.ma_dh and s.mo_luc < t2 and (s.dong_luc is null or s.dong_luc >= t2))) order by len_luc) from ton2), '[]'),
    'dc', (select jsonb_build_object('tong', count(*), 'xong', count(*) filter (where vh__gio(buoc_luc ->> 'khach_nhan') < t2), 'con', coalesce(jsonb_agg(ma_dh order by len_luc) filter (where vh__gio(buoc_luc ->> 'khach_nhan') is null or vh__gio(buoc_luc ->> 'khach_nhan') >= t2), '[]'))
        from dc where loai = 'nb' and not (h_luc is not null and h_luc < t2) and not (buoc_luc ? 'khach_nhan' and vh__gio(buoc_luc ->> 'khach_nhan') < t1)),
    'su_co', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', cb.ma_dh, 'canh', cb.canh, 'muc', cb.muc, 'nd', cb.nguyen_nhan, 'nguoi', cb.nguoi, 'bp', cb.bp, 'han', cb.han, 'hen', cb.hen_luc, 'ket_qua', cb.ket_qua, 'mo', cb.dong_luc is null or cb.dong_luc >= t2, 'tre', cb.tre_phut, 'khach', dc.khach, 'cs', cb.cs) order by cb.han) from cb join dc using (ma_dh) where cb.dong_luc is null or cb.dong_luc >= t2), '[]'),
    'tien', coalesce((select jsonb_agg(z order by z.cs) from (select cs, count(*) filter (where hieu_luc) so_vd, sum(cuoc_dat) filter (where hieu_luc) cuoc_dat, sum(cuoc_tt) filter (where hieu_luc) cuoc_tt, sum(coalesce(cuoc_tt, cuoc_dat)) filter (where hieu_luc) cuoc,
        sum(coalesce(cuoc_tt, cuoc_dat)) filter (where hieu_luc and chiu_phi = 'shop') cuoc_shop, sum(coalesce(cuoc_tt, cuoc_dat)) filter (where hieu_luc and chiu_phi = 'khach') cuoc_khach, sum((vd.w).phi_huy) phi_huy, sum((vd.w).phi_hoan) phi_hoan, sum(cuoc_lech) cuoc_lech, count(cuoc_lech) so_lech_cuoc,
        sum(cod) filter (where hieu_luc) cod, sum(case cod_tt when 'con_no' then cod - (vd.w).cod_thu else cod end) filter (where hieu_luc and cod_tt in ('chua_thu', 'con_no')) cod_chua, sum(case cod_tt when 'con_no' then (vd.w).cod_thu else cod end) filter (where hieu_luc and cod_tt in ('cho_ds', 'con_no')) cod_cho, sum((vd.w).cod_nhan) filter (where hieu_luc and cod_tt = 'da_ds') cod_nhan, sum(cod) filter (where hieu_luc and cod_tt = 'da_ds') cod_ds,
        sum((vd.w).cod_khau_tru) filter (where hieu_luc and cod_tt = 'da_ds') cod_kt, sum(cod) filter (where hieu_luc and cod_tt = 'lech') cod_lech, count(*) filter (where hieu_luc and cod_tt = 'lech') so_lech_cod from vd where (vd.w).tao_luc >= t1 and (vd.w).tao_luc < t2 group by cs) z), '[]'),
    'cho_ds', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', (vd.w).ma_dh, 'mvd', ma_van_don, 'hang', hang_vc, 'cod', cod, 'thu', (vd.w).cod_thu, 'tt', cod_tt, 'lech', cod_lech, 'luc', tt_luc, 'cs', cs, 'nguoi', (vd.w).cod_xl_nguoi, 'han', (vd.w).cod_xl_han) order by tt_luc) from vd where hieu_luc and cod_tt in ('cho_ds', 'lech', 'con_no')), '[]'),
    'hq', jsonb_build_object(
      'buoc', (select jsonb_build_object('nhan', jsonb_build_array(count(*) filter (where a > 0), avg(a)), 'dong', jsonb_build_array(count(*) filter (where b > 0), avg(b)), 'dat', jsonb_build_array(count(*) filter (where c1 > 0), avg(c1)), 'giao', jsonb_build_array(count(*) filter (where e > 0), avg(e)), 'tong', jsonb_build_array(count(*) filter (where f > 0), avg(f)))
         from (select extract(epoch from vh__gio(buoc_luc ->> 'da_nhan') - len_luc) / 60 a, extract(epoch from vh__gio(buoc_luc ->> 'da_dong') - vh__gio(buoc_luc ->> 'da_nhan')) / 60 b, extract(epoch from vh__gio(buoc_luc ->> 'da_dat_vc') - vh__gio(buoc_luc ->> 'da_dong')) / 60 c1,
             extract(epoch from giao_du_luc - vh__gio(buoc_luc ->> 'da_dat_vc')) / 60 e, extract(epoch from giao_du_luc - len_luc) / 60 f from k where len_luc >= t1) z),
      'canh', coalesce((select jsonb_agg(z order by z.so desc) from (select bp, coalesce(nguoi, 'Chưa phân công') nguoi, canh, count(*) so, count(*) filter (where dong_luc is null) mo, round(avg(tre_phut)) tre from cb where l_ng = '' or nguoi = l_ng group by 1, 2, 3) z), '[]')),
    'ghi', (select jsonb_build_object('ghi', ghi, 'chot', chot, 'chot_luc', chot_luc, 'chot_boi', chot_boi, 'sua_luc', sua_luc, 'sua_boi', sua_boi) from vh_bc_ghi where ngay = l_den and cs = l_cs),
    'truoc', (select jsonb_build_object('ngay', ngay, 'chot', chot, 'luc', chot_luc) from vh_bc_ghi where ngay < l_tu and cs = l_cs and chot is not null order by ngay desc limit 1),
    'dau_ma', coalesce((select jsonb_agg(ma_dh) from k where len_luc < t1 and not (du_luc is not null and du_luc < t1) and not (h_luc is not null and h_luc < t1)), '[]')) into r;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.vh_bao_cao(p_ma text, p_ngay date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb; v_den timestamptz := (p_ngay + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh'; v_tu timestamptz := p_ngay::timestamp at time zone 'Asia/Ho_Chi_Minh';
  cac constant text[] := array['cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc', 'da_gui', 'dang_giao', 'da_giao', 'khach_nhan', 'hoan'];
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if not vh__la_nv() or not vh__xem_dc() then return jsonb_build_object('vai', v, 'loi', 'Báo cáo cuối ngày chỉ tài khoản Quản lý / Quản trị xem được'); end if;
  if p_ngay is null then raise exception 'Chọn ngày báo cáo'; end if;
  with dn as (
    select d.ma_dh, d.ct, d.so_kien, d.hang_vc, d.van_de, d.len_luc, d.loai, coalesce(o.branch_name, d.ct #>> '{nb,tu}', 'Chưa rõ cơ sở') cs, o.sold_by_name sale,
           case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct #>> '{nb,den}', '?') else o.customer_name end khach
    from vh_don d
    left join lateral (select * from vh__ko() k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh
    where not d.mau and o.status is distinct from 4 and kc.tt is distinct from 4),
  nk as (select b.*, lag(b.buoc) over (partition by b.ma_dh order by b.luc, b.id) truoc, row_number() over (partition by b.ma_dh order by b.luc desc, b.id desc) nguoc
         from vh_buoc b where b.buoc = any (cac) and b.luc < v_den),
  vao as (select distinct on (n.ma_dh, n.buoc) n.ma_dh, n.buoc, n.nguoi, n.nguoi_id, dn.cs, dn.ct, dn.so_kien, dn.hang_vc
          from nk n join dn using (ma_dh) where n.luc >= v_tu and n.buoc is distinct from n.truoc order by n.ma_dh, n.buoc, n.luc desc),
  cuoi as (select n.ma_dh, n.buoc, dn.cs, dn.khach, dn.sale, dn.len_luc, dn.so_kien, dn.ct, dn.loai, dn.van_de from nk n join dn using (ma_dh) where n.nguoc = 1),
  vd as (select dn.cs, count(distinct b.ma_dh) n from vh_buoc b join dn using (ma_dh) where b.buoc = 'van_de' and b.luc >= v_tu and b.luc < v_den group by dn.cs),
  viec as (
    select cs, ma_dh, case buoc when 'cho_dong' then 'de_xuat' when 'da_nhan' then 'tiep_nhan' when 'da_dat_vc' then 'dat_vc' when 'khach_nhan' then 'khach_nhan' else 'dieu_chuyen' end viec, nguoi, 0 kien
      from vao where buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dat_vc', 'khach_nhan')
    union all select cs, ma_dh, 'dong', trim(t), coalesce(so_kien, 0) from vao, unnest(string_to_array(coalesce(nullif(ct #>> '{dong,nguoi_dong}', ''), nguoi), ',')) t where buoc = 'da_dong'
    union all select cs, ma_dh, 'ban_giao', coalesce(nullif(ct #>> '{ban_giao,nguoi}', ''), nguoi), coalesce(vh__so(ct #>> '{ban_giao,kien}')::int, so_kien, 0) from vao where buoc = 'da_gui'
    union all select cs, ma_dh, 'di_giao', ct #>> '{dat_vc,nguoi_giao}', 0 from vao where buoc = 'da_gui' and hang_vc = 'tugiao'),
  ns as (select cs, nguoi, viec, count(distinct ma_dh) n, sum(kien) kien from viec where coalesce(trim(nguoi), '') <> '' and nguoi not like '%(tự động)' group by 1, 2, 3)
  select jsonb_build_object('vai', v, 'xem_dc', true, 'ngay', p_ngay, 'luc', now(),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c.cs,
              'ngay', coalesce((select jsonb_object_agg(buoc, n) from (select buoc, count(*) n from vao where vao.cs = c.cs group by buoc) z), '{}'),
              'kien_dong', (select coalesce(sum(so_kien), 0) from vao where vao.cs = c.cs and buoc = 'da_dong'),
              'kien_bg', (select coalesce(sum(coalesce(vh__so(ct #>> '{ban_giao,kien}'), so_kien)), 0) from vao where vao.cs = c.cs and buoc = 'da_gui'),
              'van_de', coalesce((select n from vd where vd.cs = c.cs), 0),
              'cuoi', coalesce((select jsonb_object_agg(buoc, n) from (select buoc, count(*) n from cuoi where cuoi.cs = c.cs group by buoc) z), '{}')) order by c.cs)
            from (select distinct cs from cuoi) c), '[]'),
    'ns', coalesce((select jsonb_agg(jsonb_build_object('cs', ns.cs, 'ten', ns.nguoi, 'viec', ns.viec, 'so', ns.n, 'kien', ns.kien,
              'don_vi', (select x.don_vi from vh_nhan_su x where x.ten = ns.nguoi order by x.dang_lam desc limit 1)) order by ns.nguoi) from ns), '[]'),
    'ton', coalesce((select jsonb_agg(jsonb_build_object('ma_dh', c.ma_dh, 'cs', c.cs, 'buoc', c.buoc, 'khach', c.khach, 'sale', c.sale, 'len_luc', c.len_luc, 'so_kien', c.so_kien,
              'ngay_can', vh__ngay(c.ct #>> '{yc,ngay_can}'), 'van_de', case when v_den > now() then c.van_de ->> 'nd' end) order by c.len_luc, c.ma_dh)
              from (select * from cuoi where buoc = any (cac[1:6]) order by len_luc, ma_dh limit 500) c), '[]'))
  into r;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.vh_bang_ke(p_ma text, p_ngay date, p_hang text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Không có quyền'); end if;
  return jsonb_build_object('vai', v, 'dong', coalesce((select jsonb_agg(z order by z.luc) from (
    select distinct on (b.ma_dh) b.ma_dh, b.luc, b.nguoi, coalesce(b.hang_vc, d.hang_vc) hang_vc, o.branch_name chi_nhanh,
           coalesce(d.ma_van_don, b.ma_van_don) ma_van_don, d.so_kien,
           (select string_agg(x.ma_van_don, ', ' order by x.tao_luc) from vh_vd x where x.ma_dh = b.ma_dh and x.ma_van_don <> coalesce(d.ma_van_don, '')) vd_them,
           (select sum(x.so_kien) from vh_vd x where x.ma_dh = b.ma_dh) kien_gui,
           case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end khach,
           coalesce((select x.tinh_nhan from vh_vd x where x.ma_van_don = d.ma_van_don), nullif(split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1), '')) den,
           case when v in ('kho', 'nv') then (select (x.nt ->> 'cod_amt')::numeric from vh_vd x where x.ma_van_don = d.ma_van_don and x.nt ->> 'cod_amt' ~ '^[0-9.]+$') end cod
    from vh_buoc b
    join vh_don d on d.ma_dh = b.ma_dh
    left join lateral (select * from vh__ko() k where k.code = b.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
    where b.buoc = 'da_gui' and not d.mau and d.loai <> 'nb' and (b.luc at time zone 'Asia/Ho_Chi_Minh')::date = p_ngay
      and d.buoc not in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc')
      and (coalesce(p_hang, '') = '' or coalesce(b.hang_vc, d.hang_vc) = p_hang)
    order by b.ma_dh, b.luc desc) z), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_tvc_lich(p_ma text, p_tu date, p_den date, p_cs text DEFAULT ''::text, p_tim text DEFAULT ''::text, p_loai text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb; q text := nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den < p_tu or p_den - p_tu > 62 then raise exception 'Khoảng ngày tối đa 62 ngày'; end if;
  with ko as materialized (select distinct on (code) code, status, branch_name, sold_by_name, customer_name, giao_khu_vuc, giao_dia_chi from vh__ko() where kiot_da_xoa is null order by code, modified_date desc nulls last),
  a as (select d.*, vh__pt(d.ct) pt, o.branch_name cs, o.sold_by_name sale, o.customer_name khach, o.giao_khu_vuc kv, coalesce(d.ct #>> '{dat_vc,dia_chi}', o.giao_dia_chi) dc,
      case when d.hang_vc = 'nhaxe' or (vh__pt(d.ct) = 'nhaxe') then 'nhaxe' else 'giao' end lv, vh__gio(d.ct #>> '{dat_vc,hen_giao}') hen,
      coalesce(nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''), nullif(d.ct #>> '{ban_giao,nguoi}', ''), case when vh__pt(d.ct) = 'nhaxe' then nullif(d.ct #>> '{dong,nguoi_gui}', '') end) ng
    from vh_don d join ko o on o.code = d.ma_dh
    where not d.mau and d.loai = 'khach' and o.status is distinct from 4 and (d.hang_vc in ('tugiao', 'nhaxe') or vh__pt(d.ct) is not null)
      and (q is null or d.ma_dh ilike '%' || q || '%' or o.customer_name ilike '%' || q || '%' or d.ma_van_don ilike '%' || q || '%')),
  b as (select a.*, case when buoc = 'khach_nhan' then 'nhan' when buoc = 'hoan' then 'loi' when lv = 'nhaxe' then case when vh__nhom7(buoc) and giao_du_luc is not null then 'gui_xe' else 'cho' end
          when vh__nhom7(buoc) then 'dang' when buoc = 'da_dat_vc' and ng is not null then 'cho' else 'chua_pc' end goc,
        case when lv = 'nhaxe' then coalesce((vh__ngay(ct #>> '{yc,ngay_xuat}') + time '23:59') at time zone 'Asia/Ho_Chi_Minh', null) else hen end han,
        case when buoc in ('khach_nhan', 'hoan') then vh__gio(buoc_luc ->> buoc) end xong from a),
  c as (select b.*, goc in ('chua_pc', 'cho', 'dang') mo, goc in ('chua_pc', 'cho', 'dang') and han < now() qua, case when lv = 'nhaxe' then coalesce(giao_du_luc, xong, han) else coalesce(hen, xong) end moc from b),
  e as (select c.*, (moc at time zone 'Asia/Ho_Chi_Minh')::date ngay, case when (qua or van_de is not null) and goc <> 'nhan' then 'loi' else goc end tt from c),
  x0 as (select * from e where (coalesce(p_cs, '') = '' or cs = p_cs) and (ngay between p_tu and p_den or ((mo or van_de is not null) and (ngay is null or ngay < p_tu)))),
  x as (select * from x0 where coalesce(p_loai, '') = '' or lv = p_loai)
  select jsonb_build_object('vai', v, 'tvc', true, 'tong', (select count(*) from x), 'loai', jsonb_build_object('', (select count(*) from x0), 'nhaxe', (select count(*) from x0 where lv = 'nhaxe'), 'giao', (select count(*) from x0 where lv = 'giao')),
    'dem', coalesce((select jsonb_object_agg(tt, n) from (select tt, count(*) n from x group by tt) z), '{}'),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', cs, 'so', n) order by n desc, cs) from (select cs, count(*) filter (where mo) n from e where cs is not null and (ngay between p_tu and p_den or mo) group by cs) z), '[]'),
    'nguoi', coalesce((select jsonb_agg(jsonb_build_object('ten', g, 'so', n) order by n desc, g) from (select coalesce(ng, '') g, count(*) n from x where mo group by 1) z), '[]'),
    'dong', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('ma_dh', ma_dh, 'lv', lv, 'pt', pt, 'buoc', buoc, 'tt', tt, 'goc', goc, 'qua_hen', qua, 'van_de', case when v in ('kho', 'nv') then van_de ->> 'nd' end, 'chi_nhanh', cs, 'sale', sale,
        'khach', case when v in ('kho', 'nv') then khach else vh__bo_so(khach) end, 'khu_vuc', case when v in ('kho', 'nv') then kv else split_part(coalesce(kv, ''), ' - ', 1) end, 'dia_chi', case when v in ('kho', 'nv') then dc end,
        'cod', case when v in ('kho', 'nv') then vh__so(ct #>> '{dat_vc,cod}') end, 'thu', case when v in ('kho', 'nv') then ct -> 'thu' end, 'so_kien', so_kien, 'kien_giao', kien_giao, 'hen', hen, 'moc', moc, 'giao_luc', giao_du_luc, 'luc_xong', xong, 'nguoi_giao', ng,
        'ghi_giao', ct #>> '{dat_vc,ghi_giao}', 'nha_xe', ct #>> '{dat_vc,nha_xe}', 'bien_so', ct #>> '{dat_vc,bien_so}')) order by moc nulls first, ma_dh) from (select * from x order by moc nulls first, ma_dh limit 300) p), '[]')) into r;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.vh__tvc_bc(t1 timestamp with time zone, t2 timestamp with time zone, p_cs text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with k as (select d.*, coalesce((select o.branch_name from vh__ko() o where o.code = d.ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1), 'Chưa rõ cơ sở') cs, vh__pt(d.ct) pt from vh_don d where not d.mau and vh__pt(d.ct) is not null),
  y as (select * from k where p_cs = '' or cs = p_cs),
  th as (select y.cs, b.ct -> 'thu' t from vh_buoc b join y using (ma_dh) where b.luc >= t1 and b.luc < t2 and b.ct -> 'thu' is not null),
  b as (select y.cs, b.ct #>> '{nhan_hang,kq}' kq from vh_buoc b join y using (ma_dh) where b.luc >= t1 and b.luc < t2 and b.buoc in ('khach_nhan', 'van_de') and b.ct #>> '{nhan_hang,kq}' is not null)
  select coalesce(jsonb_agg(z order by z.cs), '[]') from (select c.cs,
    (select count(distinct g.ma_dh) from vh_giao g join y using (ma_dh) where y.cs = c.cs and y.pt = 'nhaxe' and not g.huy and g.luc >= t1 and g.luc < t2) gui_xe,
    (select coalesce(sum(g.so), 0) from vh_giao g join y using (ma_dh) where y.cs = c.cs and y.pt = 'nhaxe' and not g.huy and g.luc >= t1 and g.luc < t2) gui_kien,
    (select count(distinct g.ma_dh) from vh_giao g join y using (ma_dh) where y.cs = c.cs and y.pt = 'giao' and not g.huy and g.luc >= t1 and g.luc < t2) xuat_phat,
    (select count(*) from b where b.cs = c.cs and kq = 'du') du, (select count(*) from b where b.cs = c.cs and kq = 'mot_phan') mot_phan, (select count(*) from b where b.cs = c.cs and kq = 'khong') khong,
    (select coalesce(sum(vh__so(t ->> 'lan')), 0) from th where th.cs = c.cs and t ->> 'kieu' = 'tien_mat') tien_mat,
    (select coalesce(sum(vh__so(t ->> 'lan')), 0) from th where th.cs = c.cs and t ->> 'kieu' = 'ck') ck,
    (select coalesce(sum(vh__so(t ->> 'can_thu') - vh__so(t ->> 'thuc_thu')), 0) from th where th.cs = c.cs and t ->> 'kieu' = 'truoc') truoc,
    (select coalesce(sum(vh__so(y.ct #>> '{thu,con}')), 0) from y where y.cs = c.cs and vh__gio(y.ct #>> '{thu,luc}') >= t1 and vh__gio(y.ct #>> '{thu,luc}') < t2) con
    from (select distinct cs from y) c) z $function$;

CREATE OR REPLACE FUNCTION public.vh_vd_ct(p_ma text, p_ma_van_don text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); vd vh_vd; o kiot_orders; d vh_don;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into vd from vh_vd where ma_van_don = upper(trim(coalesce(p_ma_van_don, '')));
  if vd.ma_van_don is null then return jsonb_build_object('vai', v, 'khong_thay', true); end if;
  if vd.ma_dh is not null then
    select * into o from vh__ko() where code = vd.ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
    select * into d from vh_don where ma_dh = vd.ma_dh;
  end if;
  return jsonb_build_object('vai', v, 'vd', to_jsonb(vd) - 'vc_ls' - 'nt' || jsonb_build_object(
      'nhom', vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), 'vc_ls', coalesce(vd.vc_ls, '[]'), 'nt', vh__nt_xem(vd.nt, v),
      'canh', vh__canh_vd(vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), vd.vc_tt_id, vd.tao_luc, vd.vc_luc, vd.vc_du_kien),
      'khach', case when o.id is null then null when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
      'sale', o.sold_by_name, 'buoc_don', case when o.id is null then null when o.status = 4 then 'huy' else vh__che_buoc(coalesce(d.buoc, 'cho_dong')) end,
      'so_kien_don', d.so_kien,
      'goi_y', case when vd.ma_dh is null then (select coalesce(jsonb_agg(g || jsonb_build_object(
          'khach', case when v in ('kho', 'nv') then k.customer_name else vh__bo_so(k.customer_name) end, 'tong', case when v in ('kho', 'nv') then round(k.total) end, 'sale', k.sold_by_name,
          'kv', k.giao_khu_vuc, 'buoc', case when k.status = 4 then 'huy' else vh__che_buoc(coalesce(dd.buoc, 'cho_dong')) end, 'mvd_cu', dd.ma_van_don) order by n), '[]')
        from jsonb_array_elements(coalesce(vd.goi_y, '[]')) with ordinality t(g, n)
        left join lateral (select * from vh__ko() where code = g ->> 'dh' and kiot_da_xoa is null order by modified_date desc nulls last limit 1) k on true
        left join vh_don dd on dd.ma_dh = g ->> 'dh') end));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_vd_ds(p_ma text, p_nhom text DEFAULT 'dang_xl'::text, p_tim text DEFAULT ''::text, p_bo integer DEFAULT 0, p_lay integer DEFAULT 50, p_cs text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); q text := nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), ''); r jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  with xa as (
    select vd.*, vh__vd_nhom(vd.vc_tt_id, vd.vc_loi) nhom, o.customer_name, o.giao_khu_vuc, coalesce(o.branch_name, vh__cs_dia_chi(vd.nt)) cs
    from vh_vd vd
    left join lateral (select k.customer_name, k.giao_khu_vuc, k.branch_name from vh__ko() k where k.code = vd.ma_dh and k.kiot_da_xoa is null
                       order by k.modified_date desc nulls last limit 1) o on true
    where case when q is null then vd.tao_luc > now() - interval '90 days'
               else vd.ma_van_don ilike '%' || q || '%' or vd.ma_dh ilike '%' || q || '%' or vd.ref_code ilike '%' || q || '%'
                    or (v in ('kho', 'nv') and vd.nt ->> 'receiver_name' ilike '%' || q || '%') end),
  x0 as (select * from xa where coalesce(p_cs, '') = '' or (p_cs = '?' and xa.cs is null) or xa.cs = p_cs),
  x as (select x0.*, vh__canh_vd(x0.nhom, x0.vc_tt_id, x0.tao_luc, x0.vc_luc, x0.vc_du_kien) canh from x0),
  y as (select * from x where coalesce(p_nhom, '') = ''
                           or (p_nhom = 'dang_xl' and x.nhom in ('cho_lay', 'dang_di', 'dang_giao', 'su_co', 'chua_thay'))
                           or (p_nhom = 'chua_gan' and x.ma_dh is null)
                           or (p_nhom = 'chu_y' and x.canh is not null)
                           or x.nhom = p_nhom)
  select jsonb_build_object('vai', v, 'tong', (select count(*) from y),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', n) order by c nulls last) from (select xa.cs c, count(*) n from xa group by xa.cs) z), '[]'),
    'dem', coalesce((select jsonb_object_agg(n, c) from (select x.nhom n, count(*) c from x group by x.nhom) z), '{}'),
    'chua_gan', (select count(*) from x where x.ma_dh is null),
    'chu_y', (select count(*) from x where x.canh is not null),
    'dong', coalesce((select jsonb_agg(jsonb_build_object(
        'ma_van_don', p.ma_van_don, 'hang_vc', p.hang_vc, 'ma_dh', p.ma_dh, 'chi_nhanh', p.cs, 'ref_code', p.ref_code, 'nguon', p.nguon, 'tao_luc', p.tao_luc, 'tao_boi', p.tao_boi,
        'khach', case when v in ('kho', 'nv') then p.customer_name else vh__bo_so(p.customer_name) end,
        'tinh_nhan', coalesce(p.tinh_nhan, nullif(split_part(coalesce(p.giao_khu_vuc, ''), ' - ', 1), '')),
        'nhom', p.nhom, 'canh', p.canh, 'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien, 'ngay_lay', p.ngay_lay,
        'vc_kiem', p.vc_kiem, 'vc_loi', p.vc_loi, 'moi', p.vc_ls -> -1, 'so_kien', p.so_kien,
        'nt', case when p.nt is null then null else jsonb_strip_nulls(jsonb_build_object(
                'service', p.nt ->> 'service', 'weight', p.nt ->> 'weight', 'pay_method', p.nt ->> 'pay_method',
                'receiver_district', p.nt ->> 'receiver_district', 'receiver_province', p.nt ->> 'receiver_province', 'date_delivery', p.nt ->> 'date_delivery',
                'cargo_content', p.nt ->> 'cargo_content', 'sender_name', p.nt ->> 'sender_name', 'sender_address', p.nt ->> 'sender_address',
                'sender_district', p.nt ->> 'sender_district', 'sender_province', p.nt ->> 'sender_province')
              || case when v in ('kho', 'nv') then jsonb_strip_nulls(jsonb_build_object('receiver_name', p.nt ->> 'receiver_name',
                   'receiver_address', p.nt ->> 'receiver_address', 'cod_amt', p.nt ->> 'cod_amt', 'total_fee', p.nt ->> 'total_fee',
                   'cod_fee', p.nt ->> 'cod_fee')) else '{}' end) end,
        'goi_y', case when p.ma_dh is null then p.goi_y -> 0 end, 'goi_y_luc', p.goi_y_luc) order by coalesce(p.vc_luc, p.tao_luc) desc)
      from (select * from y order by coalesce(y.vc_luc, y.tao_luc) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200)) p), '[]'))
  into r;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.vh__vd_gan(p_mvd text, p_dh text, p_ten text, p_ghi_chu text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v vh_vd; d vh_don; v_dh text := upper(trim(p_dh)); kq text;
begin
  select * into v from vh_vd where ma_van_don = upper(trim(p_mvd)) for update;
  if v.ma_van_don is null then raise exception 'Chưa theo dõi vận đơn %', p_mvd; end if;
  if not exists (select 1 from vh__ko() where code = v_dh and kiot_da_xoa is null) then raise exception 'Không thấy đơn % trên Kiot', v_dh; end if;
  update vh_vd set ma_dh = v_dh where ma_van_don = v.ma_van_don;
  select * into d from vh_don where ma_dh = v_dh for update;
  if d.ma_dh is null then
    kq := 'chua_len';   -- đơn chưa lên app: chỉ nối vận đơn, Sale lên đơn thì tự kéo vào
  elsif d.buoc in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') then
    insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, cap_nhat_luc, cap_nhat_boi)
    values (v_dh, 'da_gui', v.hang_vc, v.ma_van_don, now(), p_ten)
    on conflict (ma_dh) do update set buoc = 'da_gui', hang_vc = excluded.hang_vc, ma_van_don = excluded.ma_van_don,
      cap_nhat_luc = now(), cap_nhat_boi = excluded.cap_nhat_boi;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
    values (v_dh, 'da_gui', v.hang_vc, v.ma_van_don, p_ghi_chu, p_ten, 'ghep', coalesce(least(v.ngay_lay, now()), now()));
    kq := 'da_gui';
  elsif d.ma_van_don is null then
    update vh_don set hang_vc = v.hang_vc, ma_van_don = v.ma_van_don, cap_nhat_luc = now(), cap_nhat_boi = p_ten where ma_dh = v_dh;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
    values (v_dh, d.buoc, v.hang_vc, v.ma_van_don, p_ghi_chu, p_ten, 'ghep');
    kq := 'dien_ma';
  else kq := 'them_vd';
  end if;
  update vh_don dd set vc_tt_id = v.vc_tt_id, vc_tt = v.vc_tt, vc_luc = v.vc_luc, vc_du_kien = v.vc_du_kien, vc_ls = v.vc_ls, vc_kiem = v.vc_kiem
  where dd.ma_dh = v_dh and dd.ma_van_don = v.ma_van_don and v.vc_tt_id is not null;
  if v.vc_tt_id is not null then perform vh__vc_ghi_sv(v.ma_van_don, v.vc_tt_id, v.vc_tt, v.vc_du_kien, v.vc_ls, null, null, null, null, v.vc_luc); end if;
  return kq;
end $function$;
