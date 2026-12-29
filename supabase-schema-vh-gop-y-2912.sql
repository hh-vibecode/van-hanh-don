-- 5 VIỆC NGÀY 29/12/2026 (anh Hải). Monsieur Claude. Chạy SAU supabase-schema-vh-gop-y-2812.sql, chạy lại được nhiều lần.
-- 1) Nguyên + Oanh (BP Sales) làm chung: việc của người này người kia làm được (vh_tk.nhom). XOÁ phiếu vẫn chỉ người tạo / Quản trị.
-- 2) Bước bị khoá: trả thêm lý do thật ("Đơn này giao cho …") thay câu chung "Chỉ Kho hoặc Quản lý".
-- 3) Phiếu điều chuyển nội bộ: thời gian cần lấy hàng (ct.yc.can_lay), người đề xuất hoặc Quản lý chọn; chưa có "Dự kiến hoàn thành" thì lấy làm hạn soạn hàng.
-- 4) Đề xuất đơn bằng HOÁ ĐƠN bán hàng (HD…) không qua đơn đặt hàng. Sửa hoá đơn trên Kiot = huỷ mã cũ, sinh mã .01 .02 → app giữ 1 mã GỐC, nội dung theo bản mới nhất.
-- 5) Nhanh: vh_ko = bản sao riêng có chỉ mục của đơn + hoá đơn Kiot. Edge hỏi thẳng Kiot 30 giây / lần (6h–22h), chép từ kiot_orders / kiot_invoices 1 phút / lần. vh_nhip = trang hỏi "có gì mới" rất nhẹ.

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

-- ── 1) Làm chung ──
alter table vh_tk add column if not exists nhom text;
comment on column vh_tk.nhom is 'Cùng nhom + cùng vai = làm được việc của nhau (29/12/2026)';
update vh_tk set nhom = 'sales-si' where nick in ('tht172', 'tht173') and vai = 'kd' and nhom is null;

-- tên người đó + những người làm chung (cùng nhóm, CÙNG VAI, còn tài khoản; Quản lý / Quản trị không tính → không ai được thêm quyền qua đường này)
create or replace function vh__cung_ten(p_ten text) returns text[] language sql stable security definer set search_path to 'public' as $$
  select array[p_ten] || coalesce((select array_agg(b.ten) from vh_tk a join vh_tk b on b.nhom = a.nhom and b.vai = a.vai and b.nick <> a.nick and not b.khoa
    where a.ten = p_ten and not a.khoa and a.vai not in ('nv', 'qt')), '{}') $$;
create or replace function vh__cung_nick(p_nick text) returns text[] language sql stable security definer set search_path to 'public' as $$
  select array[p_nick] || coalesce((select array_agg(b.nick) from vh_tk a join vh_tk b on b.nhom = a.nhom and b.vai = a.vai and b.nick <> a.nick and not b.khoa
    where a.nick = p_nick and not a.khoa and a.vai not in ('nv', 'qt')), '{}') $$;
revoke all on function vh__cung_ten(text), vh__cung_nick(text) from public, anon, authenticated;

do $do$ begin
  perform pg_temp.va('vh__chan(text,vh_don,text[],text,text,text)', 'vh__cung_ten', array[
    [$q$'ql' = any (cua) then return null; end if;$q$, $q$'ql' = any (cua) then return null; end if;
  if d.loai = 'nb' and p_khoa = 'yc' then return case when d.len_boi = any (vh__cung_ten(me.ten)) then null else 'Thời gian cần lấy hàng do người đề xuất (' || coalesce(d.len_boi, '?') || ') hoặc Quản lý chọn' end; end if;$q$],
    [$q$me.ten = any (vh__nguoi_viec(d, 'kd', p_khoa, c.sale))$q$, $q$vh__cung_ten(me.ten) && vh__nguoi_viec(d, 'kd', p_khoa, c.sale)$q$],
    [$q$me.ten = d.ct #>> '{dc,xu_ly}'$q$, $q$d.ct #>> '{dc,xu_ly}' = any (vh__cung_ten(me.ten))$q$],
    [$q$if me.ten = any (ng) then$q$, $q$if vh__cung_ten(me.ten) && ng then$q$]]);
  perform pg_temp.va('vh__tu_dong_dx(vh_don,text,text)', 'vh__cung_ten', array[[$q$vh__kd_don(d, null) = p_ten$q$, $q$vh__kd_don(d, null) = any (vh__cung_ten(p_ten))$q$]]);
  perform pg_temp.va('vh__chan_vd(text,vh_don,text,text)', 'vh__cung_nick', array[
    [$q$when p_nick = any (ng) then$q$, $q$when vh__cung_nick(p_nick) && ng then$q$],
    [$q$if p_nick = any (vh__tb_nick(d.van_de ->> 'nguoi')) then$q$, $q$if vh__cung_nick(p_nick) && vh__tb_nick(d.van_de ->> 'nguoi') then$q$]]);
  perform pg_temp.va('vh__chan_canh(text,vh_don,text,text,text,text,text)', 'vh__cung_nick', array[[$q$if p_nick = any (ng) then$q$, $q$if vh__cung_nick(p_nick) && ng then$q$]]);
  perform pg_temp.va('vh__tvc_duoc(text,vh_don,text)', 'vh__cung_ten', array[
    [$q$when ng is distinct from t then$q$, $q$when not ng = any (vh__cung_ten(t)) then$q$],
    [$q$t in (d.ct #>> '{dong,nguoi_gui}', d.ct #>> '{dat_vc,nguoi_gui}')$q$, $q$vh__cung_ten(t) && array[d.ct #>> '{dong,nguoi_gui}', d.ct #>> '{dat_vc,nguoi_gui}']$q$],
    [$q$t = any (regexp_split_to_array(coalesce(d.ct #>> '{nhan,phan_cong}', ''), '\s*,\s*'))$q$, $q$vh__cung_ten(t) && regexp_split_to_array(coalesce(d.ct #>> '{nhan,phan_cong}', ''), '\s*,\s*')$q$]]);
end $do$;

-- ── 2) Lý do khoá từng bước ──
do $do$ begin
  perform pg_temp.va('vh_don_them(text,text)', 'duoc_ly', array[
    [$q$tien boolean := v in ('kho', 'nv');$q$, $q$tien boolean := v in ('kho', 'nv'); ly jsonb;$q$],
    [$q$  return jsonb_build_object('tvc',$q$, $q$  if vh__tb_toi() is not null and not d.mau then
    select jsonb_agg(vh__chan(vh__tb_toi(), d, case when d.loai = 'nb' then '{kho}'::text[] else vh__bp_buoc(x) end, x, o.branch_name, o.sold_by_name) order by i) into ly from unnest(array['yc', 'nhan', 'dc', 'dc_xong', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang']) with ordinality z(x, i); end if;
  return jsonb_build_object('tvc',$q$],
    [$q$case when vh__tb_toi() is not null and not d.mau then (select jsonb_agg(vh__chan(vh__tb_toi(), d, case when d.loai = 'nb' then '{kho}'::text[] else vh__bp_buoc(x) end, x, o.branch_name, o.sold_by_name) is null order by i) from unnest(array['yc', 'nhan', 'dc', 'dc_xong', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang']) with ordinality z(x, i)) end,$q$,
     $q$(select jsonb_agg(e = 'null'::jsonb order by i) from jsonb_array_elements(ly) with ordinality z(e, i)), 'duoc_ly', ly,$q$]]);
end $do$;

-- ── 3) Phiếu nội bộ: thời gian cần lấy hàng ──
do $do$ declare s text; begin
  if to_regprocedure('vh_len_nb(text,text,text,text,timestamptz)') is null then
    s := pg_get_functiondef('vh_len_nb(text,text,text,text)'::regprocedure);
    if position($q$p_cho_don text DEFAULT ''::text)$q$ in s) = 0 or position($q$'den', k.den, 'cho_don', v_cho))));$q$ in s) = 0 then raise exception 'vh_len_nb khác bản đã đọc'; end if;
    s := replace(s, $q$p_cho_don text DEFAULT ''::text)$q$, $q$p_cho_don text DEFAULT ''::text, p_can timestamptz DEFAULT NULL)$q$);
    s := replace(s, $q$'den', k.den, 'cho_don', v_cho))));$q$, $q$'den', k.den, 'cho_don', v_cho)))
              || case when p_can is not null then jsonb_build_object('yc', jsonb_build_object('can_lay', to_char(p_can at time zone 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD"T"HH24:MI:00+07:00'))) else '{}' end);$q$);
    drop function vh_len_nb(text, text, text, text);   -- bỏ bản 4 tham số, không thì PostgREST không biết gọi bản nào; trang cũ gọi 4 tham số vẫn chạy
    execute s;
    revoke all on function vh_len_nb(text, text, text, text, timestamptz) from public;
    grant execute on function vh_len_nb(text, text, text, text, timestamptz) to anon, authenticated, service_role;
  end if;
  perform pg_temp.va('vh__tinh(vh_don,boolean,text,jsonb)', 'can_lay', array[
    [$q$h_dong := coalesce(vh__gio(d.ct #>> '{nhan,du_kien}'),$q$, $q$h_dong := coalesce(vh__gio(d.ct #>> '{nhan,du_kien}'), case when nb then vh__gio(d.ct #>> '{yc,can_lay}') end,$q$],
    [$q$viec := 'Bàn giao chuyển đi'; bp := 'kho';$q$, $q$viec := 'Bàn giao chuyển đi'; bp := 'kho'; v_han := vh__gio(d.ct #>> '{yc,can_lay}');$q$]]);
end $do$;

-- ── 4 + 5) Bản sao đơn + hoá đơn Kiot ──
create table if not exists vh_ko (
  code text primary key, nguon text not null check (nguon in ('don', 'hd')), ma_kiot text not null,   -- ma_kiot: mã đang hiệu lực trên Kiot (HD061703 → HD061703.03)
  id bigint, purchase_date timestamptz, branch_name text, sold_by_name text, customer_code text, customer_name text, total numeric, total_payment numeric,
  status smallint, status_value text, items jsonb, modified_date timestamptz, created_date timestamptz, synced_at timestamptz not null default now(),   -- synced_at: lúc ĐỌC từ Kiot; bản đọc sau thắng
  sale_channel text, sale_channel_id bigint, giao_dia_chi text, giao_khu_vuc text, kenh_lay_luc timestamptz,
  ghi_luc timestamptz not null default now());   -- ghi_luc: lúc nội dung đổi thật
create index if not exists vh_ko_ngay on vh_ko (purchase_date desc);
create index if not exists vh_ko_ghi on vh_ko (ghi_luc desc);
create index if not exists vh_don_cap_nhat on vh_don (cap_nhat_luc desc);
alter table vh_ko enable row level security;
revoke all on vh_ko from anon, authenticated;

-- Kiot có lúc trả dòng hàng hoá đơn khác thứ tự (id dòng = 0 hết) → so nội dung không kể thứ tự, không thì hoá đơn cũ bị tính là vừa đổi
create or replace function vh__xep(p jsonb) returns jsonb language sql immutable parallel safe set search_path to 'public' as $$ select case when jsonb_typeof(p) = 'array' then (select jsonb_agg(x order by x) from jsonb_array_elements(p) x) else p end $$;
create or replace function vh__xep_goc(p jsonb) returns jsonb language sql immutable parallel safe set search_path to 'public' as $$
  select p || case when p ? 'invoiceDetails' then jsonb_build_object('invoiceDetails', vh__xep(p -> 'invoiceDetails')) else '{}' end || case when p ? 'orderDetails' then jsonb_build_object('orderDetails', vh__xep(p -> 'orderDetails')) else '{}' end $$;
revoke all on function vh__xep(jsonb), vh__xep_goc(jsonb) from public, anon, authenticated;

-- ghi 1 mẻ (jsonb mảng, khoá = tên cột vh_ko, code = mã GỐC). Trả số dòng đổi thật.
-- hoá đơn khác bản sửa: bản chưa huỷ thắng, rồi ngày, rồi mã (.02 > .01). Cùng mã: lần đọc sau thắng.
create or replace function vh__ko_ghi_sv(p_ds jsonb, p_moc timestamptz default null) returns integer language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  insert into vh_ko as c (code, nguon, ma_kiot, id, purchase_date, branch_name, sold_by_name, customer_code, customer_name, total, total_payment, status, status_value, items, modified_date, created_date, synced_at, sale_channel, sale_channel_id, giao_dia_chi, giao_khu_vuc, kenh_lay_luc)
  select distinct on (r.code) r.code, r.nguon, r.ma_kiot, r.id, r.purchase_date, r.branch_name, r.sold_by_name, r.customer_code, r.customer_name, r.total, r.total_payment, r.status, r.status_value, r.items, r.modified_date, r.created_date, coalesce(r.synced_at, now()), r.sale_channel, r.sale_channel_id, r.giao_dia_chi, r.giao_khu_vuc, r.kenh_lay_luc
  from jsonb_populate_recordset(null::vh_ko, coalesce(p_ds, '[]')) r where coalesce(r.code, '') <> '' and r.ma_kiot is not null
  order by r.code, (r.status is distinct from 4) desc, r.purchase_date desc nulls last, r.ma_kiot desc, r.synced_at desc
  on conflict (code) do update set nguon = excluded.nguon, ma_kiot = excluded.ma_kiot, id = excluded.id, purchase_date = excluded.purchase_date, branch_name = excluded.branch_name, sold_by_name = excluded.sold_by_name,
    customer_code = excluded.customer_code, customer_name = excluded.customer_name, total = excluded.total, total_payment = excluded.total_payment, status = excluded.status, status_value = excluded.status_value,
    items = excluded.items, modified_date = excluded.modified_date, created_date = coalesce(excluded.created_date, c.created_date), synced_at = excluded.synced_at,
    sale_channel = coalesce(excluded.sale_channel, c.sale_channel), sale_channel_id = coalesce(excluded.sale_channel_id, c.sale_channel_id), giao_dia_chi = coalesce(excluded.giao_dia_chi, c.giao_dia_chi),
    giao_khu_vuc = coalesce(excluded.giao_khu_vuc, c.giao_khu_vuc), kenh_lay_luc = coalesce(excluded.kenh_lay_luc, c.kenh_lay_luc), ghi_luc = now()
  where case when c.nguon = 'hd' and excluded.ma_kiot <> c.ma_kiot
      then (excluded.status is distinct from 4, excluded.purchase_date, excluded.ma_kiot) > (c.status is distinct from 4, c.purchase_date, c.ma_kiot)
      else excluded.synced_at >= c.synced_at end
    and (excluded.ma_kiot, excluded.purchase_date, excluded.branch_name, excluded.sold_by_name, excluded.customer_code, excluded.customer_name, excluded.total, excluded.total_payment, excluded.status, excluded.status_value, vh__xep(excluded.items), excluded.modified_date,
         coalesce(excluded.sale_channel, c.sale_channel), coalesce(excluded.giao_dia_chi, c.giao_dia_chi), coalesce(excluded.giao_khu_vuc, c.giao_khu_vuc))
      is distinct from (c.ma_kiot, c.purchase_date, c.branch_name, c.sold_by_name, c.customer_code, c.customer_name, c.total, c.total_payment, c.status, c.status_value, vh__xep(c.items), c.modified_date, c.sale_channel, c.giao_dia_chi, c.giao_khu_vuc);
  get diagnostics n = row_count;
  -- 'goc_tu' = kho chung vh_kiot_goc đủ mọi thay đổi từ lúc này. Ngừng hỏi quá 1 ngày (Edge chỉ hỏi lùi tối đa 1 ngày) → có lỗ hổng, dời mốc lên
  if p_moc is not null and coalesce((select luc from vh_kiot_moc where k = 'don'), '-infinity') - interval '3 minutes' < p_moc - interval '1 day' then
    insert into vh_kiot_moc (k, luc) values ('goc_tu', p_moc - interval '1 day') on conflict (k) do update set luc = greatest(vh_kiot_moc.luc, excluded.luc); end if;
  if p_moc is not null then insert into vh_kiot_moc (k, luc) values ('don', p_moc) on conflict (k) do update set luc = greatest(vh_kiot_moc.luc, excluded.luc); end if;
  return n;
end $$;

-- KHO CHUNG 3 app (anh 29/12 "xài chung đi"): nguyên bản đơn + hoá đơn Kiot trả về, app này hỏi 1 lượt, app MKT + Kế toán đọc bằng service_role. Giữ 7 ngày từ lần đọc cuối.
-- doi_luc = lúc nội dung đổi thật (bên đọc lấy theo cột này) · doc_luc = lúc đọc từ Kiot · vh_kiot_moc k='don' = lượt hỏi thành công gần nhất (cũ quá 20 phút → bên đọc tự hỏi Kiot).
-- KHÔNG có SĐT người nhận (bỏ từ Edge); có tên khách + địa chỉ giao → khoá với anon / authenticated.
create table if not exists vh_kiot_goc (loai text not null check (loai in ('don', 'hd')), id bigint not null, ma text not null, sua_kiot timestamptz, kenh_id bigint, kenh_ten text, du_lieu jsonb not null,
  doc_luc timestamptz not null, doi_luc timestamptz not null default now(), primary key (loai, id));
create index if not exists vh_kiot_goc_doi on vh_kiot_goc (loai, doi_luc);
alter table vh_kiot_goc enable row level security;
revoke all on vh_kiot_goc from public, anon, authenticated;
grant select on vh_kiot_goc, vh_kiot_moc to service_role;
insert into vh_kiot_moc (k, luc) values ('goc_tu', '2026-12-28 14:15+07') on conflict (k) do nothing;   -- lần nạp đầu 29/12 14:09 lùi 24 giờ. Xoá / dựng lại kho thì phải đặt lại mốc này
create or replace function vh__kiot_goc_ghi_sv(p_ds jsonb) returns integer language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  insert into vh_kiot_goc as c (loai, id, ma, sua_kiot, kenh_id, kenh_ten, du_lieu, doc_luc)
  select distinct on (r.loai, r.id) r.loai, r.id, r.ma, r.sua_kiot, r.kenh_id, r.kenh_ten, r.du_lieu, r.doc_luc from jsonb_populate_recordset(null::vh_kiot_goc, coalesce(p_ds, '[]')) r order by r.loai, r.id, r.doc_luc desc
  on conflict (loai, id) do update set ma = excluded.ma, sua_kiot = excluded.sua_kiot, kenh_id = excluded.kenh_id, kenh_ten = excluded.kenh_ten, du_lieu = excluded.du_lieu, doc_luc = excluded.doc_luc,
    doi_luc = case when (c.ma, c.kenh_id, c.kenh_ten, vh__xep_goc(c.du_lieu)) is distinct from (excluded.ma, excluded.kenh_id, excluded.kenh_ten, vh__xep_goc(excluded.du_lieu)) then now() else c.doi_luc end
  where excluded.doc_luc >= c.doc_luc;
  get diagnostics n = row_count; return n;
end $$;
revoke all on function vh__kiot_goc_ghi_sv(jsonb) from public, anon, authenticated;
grant execute on function vh__kiot_goc_ghi_sv(jsonb) to service_role;

-- chép từ bảng app MKT / Kế toán đồng bộ về (lưới an toàn khi hỏi thẳng Kiot hỏng). p_het = chép lại tất cả (mỗi giờ 1 lần)
create or replace function vh__ko_dong_bo(p_het boolean default false) returns integer language plpgsql security definer set search_path to 'public' as $$
declare v_tu timestamptz := case when p_het then '-infinity' else now() - interval '40 minutes' end; ds jsonb; n int := 0;
begin
  select jsonb_agg(jsonb_build_object('code', upper(o.code), 'nguon', 'don', 'ma_kiot', upper(o.code), 'id', o.id, 'purchase_date', o.purchase_date, 'branch_name', o.branch_name, 'sold_by_name', o.sold_by_name, 'customer_code', o.customer_code,
      'customer_name', o.customer_name, 'total', o.total, 'total_payment', o.total_payment, 'status', o.status, 'status_value', o.status_value, 'items', o.items, 'modified_date', o.modified_date, 'created_date', o.created_date,
      'synced_at', o.synced_at, 'sale_channel', o.sale_channel, 'sale_channel_id', o.sale_channel_id, 'giao_dia_chi', o.giao_dia_chi, 'giao_khu_vuc', o.giao_khu_vuc, 'kenh_lay_luc', o.kenh_lay_luc)) into ds
  from kiot_orders o where o.kiot_da_xoa is null and o.code is not null and o.synced_at >= v_tu
    -- app này vừa đọc thẳng Kiot trong 1 giờ, bản không cũ hơn → khỏi chép ngược (MKT đọc lại từ kho chung nên giờ ghi mới hơn mà nội dung có thể cũ hơn)
    and not exists (select 1 from vh_kiot_goc g where g.loai = 'don' and g.id = o.id and g.doc_luc > now() - interval '1 hour' and g.sua_kiot >= coalesce(o.modified_date, o.created_date, o.purchase_date));
  n := vh__ko_ghi_sv(ds);
  -- hoá đơn KHÔNG có đơn đặt hàng, 90 ngày gần đây (hoặc đang có trong app). Trạng thái quy về cách ghi của đơn: 1 xong → 3 · 2 huỷ → 4 · 3 đang xử lý → 1 · 5 không giao được → 2
  select jsonb_agg(jsonb_build_object('code', split_part(upper(i.code), '.', 1), 'nguon', 'hd', 'ma_kiot', upper(i.code), 'id', i.id, 'purchase_date', i.purchase_date, 'branch_name', i.branch_name, 'sold_by_name', i.sold_by_name, 'customer_code', i.customer_code,
      'customer_name', i.customer_name, 'total', i.total, 'total_payment', i.total_payment, 'status', case i.status when 1 then 3 when 2 then 4 when 3 then 1 else 2 end, 'status_value', i.status_value,
      'items', (select jsonb_agg(jsonb_build_object('code', h -> 'code', 'name', h -> 'name', 'qty', h -> 'qty', 'price', case when coalesce(vh__so(h ->> 'discount'), 0) <> 0 and vh__so(h ->> 'qty') <> 0 then to_jsonb(round(vh__so(h ->> 'subtotal') / vh__so(h ->> 'qty'))) else h -> 'price' end) order by t)
                from jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]' end) with ordinality z(h, t)),
      'modified_date', coalesce(i.kiot_modified_date, i.purchase_date), 'synced_at', i.updated_at, 'sale_channel', i.sale_channel, 'sale_channel_id', i.sale_channel_id)) into ds
  from kiot_invoices i where i.kiot_da_xoa is null and i.code is not null and nullif(trim(i.order_code), '') is null and i.updated_at >= v_tu
    and not exists (select 1 from vh_kiot_goc g where g.loai = 'hd' and g.id = i.id and g.doc_luc > now() - interval '1 hour' and g.sua_kiot >= coalesce(i.kiot_modified_date, i.purchase_date))
    and (i.purchase_date > now() - interval '90 days' or split_part(upper(i.code), '.', 1) in (select ma_dh from vh_don where ma_dh like 'HD%'));
  n := n + vh__ko_ghi_sv(ds);
  delete from vh_ko k where (k.nguon = 'don' and exists (select 1 from kiot_orders o where o.id = k.id and o.kiot_da_xoa is not null)) or (k.nguon = 'hd' and exists (select 1 from kiot_invoices i where i.id = k.id and i.kiot_da_xoa is not null));
  if p_het then delete from vh_kiot_goc where doc_luc < now() - interval '7 days'; end if;
  if p_het then delete from cron.job_run_details r using cron.job j where j.jobid = r.jobid and j.jobname in ('vh-kiot-chuyen', 'vh-ko-dong-bo') and r.start_time < now() - interval '2 days'; end if;
  return n;
end $$;
create or replace function vh__ko_moc_sv() returns timestamptz language sql stable security definer set search_path to 'public' as $$ select luc from vh_kiot_moc where k = 'don' $$;
revoke all on function vh__ko_ghi_sv(jsonb, timestamptz), vh__ko_dong_bo(boolean), vh__ko_moc_sv() from public, anon, authenticated;
grant execute on function vh__ko_ghi_sv(jsonb, timestamptz), vh__ko_moc_sv() to service_role;
grant select on vh_ko to service_role;
select vh__ko_dong_bo(true);

-- mọi hàm đọc đơn Kiot đi qua vh__ko(): giữ đúng tên + thứ tự 20 cột của kiot_orders (nhiều hàm chép cả dòng vào biến kiot_orders)
do $do$ begin
  if (select prorettype <> 'record'::regtype from pg_proc where oid = 'vh__ko()'::regprocedure) then drop function vh__ko(); end if;
end $do$;
create or replace function vh__ko() returns table (id bigint, code text, purchase_date timestamptz, branch_name text, sold_by_name text, customer_code text, customer_name text, total numeric, total_payment numeric, status smallint,
  status_value text, items jsonb, modified_date timestamptz, created_date timestamptz, synced_at timestamptz, sale_channel text, sale_channel_id bigint, giao_dia_chi text, giao_khu_vuc text, kenh_lay_luc timestamptz, kiot_da_xoa timestamptz) language sql stable as $$
  select k.id, k.code, k.purchase_date, k.branch_name, k.sold_by_name, k.customer_code, k.customer_name, k.total, k.total_payment, k.status, k.status_value, k.items, k.modified_date, k.created_date, k.synced_at,
    k.sale_channel, k.sale_channel_id, k.giao_dia_chi, k.giao_khu_vuc, k.kenh_lay_luc, null::timestamptz from public.vh_ko k $$;
revoke all on function vh__ko() from public, anon, authenticated;
grant execute on function vh__ko() to service_role;

do $do$ declare f text; begin
  foreach f in array array['vh_bang(text,jsonb)', 'vh_bc(text,jsonb)', 'vh_tvc_lich(text,date,date,text,text,text)'] loop   -- chỉ ghép đơn có trong app
    perform pg_temp.va(f, 'code in (select ma_dh from vh_don)', array[[$q$from vh__ko() where kiot_da_xoa is null order by code$q$, $q$from vh__ko() where code in (select ma_dh from vh_don) order by code$q$]]);
  end loop;
  perform pg_temp.va('vh__cot_them(text)', 'from vh__ko()', array[[$q$from kiot_orders where code = p_ma_dh$q$, $q$from vh__ko() where code = p_ma_dh$q$]]);
  perform pg_temp.va('vh__vd_webhook_sv(text,text,text)', 'from vh__ko()', array[[$q$from kiot_orders where code = v_ref$q$, $q$from vh__ko() where code = v_ref$q$]]);
end $do$;

-- tìm đơn để đề xuất: đơn đặt hàng + hoá đơn bán lẻ. Gõ mã hoá đơn ĐÃ có đơn đặt hàng → ra đơn đặt hàng đó (theo_hd), khỏi tạo 2 phiếu cho cùng 1 lô hàng
create or replace function vh_tim_kiot(p_ma text, p_q text, p_cs text default ''::text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_goc text := regexp_replace(trim(coalesce(p_q, '')), '^(HD[A-Z_]*\d+)(\.\d+)+$', '\1', 'i'); v_q text := nullif(replace(replace(v_goc, '%', ''), '_', '\_'), ''); v_cs text := coalesce(p_cs, ''); dh text[];
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v_q is null or length(v_goc) < 3 then return jsonb_build_object('vai', v, 'ds', '[]'::jsonb); end if;
  if v_goc ~* '^HD[A-Z_]*\d{4,}$' then select array_agg(distinct upper(trim(i.order_code))) into dh from kiot_invoices i where split_part(upper(i.code), '.', 1) = upper(v_goc) and nullif(trim(i.order_code), '') is not null; end if;
  return jsonb_build_object('vai', v, 'ds', coalesce((select jsonb_agg(jsonb_build_object(
      'ma_dh', o.code, 'ngay', o.purchase_date, 'chi_nhanh', o.branch_name, 'sale', o.sold_by_name, 'hd', o.nguon = 'hd', 'theo_hd', case when o.code = any (dh) then upper(v_goc) end,
      'khach', case when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
      'tong', case when v in ('kho', 'nv') then o.total end, 'kiot_tt', o.status_value, 'huy', o.status = 4,
      'da_len', exists (select 1 from vh_don d where d.ma_dh = o.code)) order by o.purchase_date desc)
    from (select * from vh_ko k where (v_cs = '' or k.branch_name = v_cs) and (k.code ilike '%' || v_q || '%' or k.customer_name ilike '%' || v_q || '%' or k.code = any (dh))
          order by k.purchase_date desc nulls last limit 30) o), '[]'::jsonb));
end $$;

-- trang hỏi mỗi 10 giây "có gì mới không": chỉ trả 2 mốc, đổi mốc thì trang mới tải lại
create or replace function vh_nhip(p_ma text, p_ma_dh text default '') returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); m text := upper(trim(coalesce(p_ma_dh, '')));
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('ds', concat_ws('|', (select max(cap_nhat_luc) from vh_don), (select count(*) from vh_don), (select max(k.ghi_luc) from vh_ko k where k.code in (select ma_dh from vh_don))),
    'don', case when m <> '' then concat_ws('|', (select cap_nhat_luc from vh_don where ma_dh = m), (select concat(count(*), '-', max(id)) from vh_tep where ma_dh = m), (select ghi_luc from vh_ko where code = m), (select concat(tt, '-', ngay_nhan) from vh_kiot_chuyen where ma = m)) end);
end $$;
revoke all on function vh_nhip(text, text) from public;
grant execute on function vh_nhip(text, text) to anon, authenticated, service_role;

-- app Kế toán đọc để tính hoa hồng đóng gói: thêm đơn theo hoá đơn (giữ nguyên tên + thứ tự cột)
create or replace view vh_dong_hang_kt as
 select d.ma_dh,
    case when o.nguon = 'hd' then array[o.ma_kiot] else (select array_agg(i.code order by i.purchase_date) from kiot_invoices i where i.order_code = d.ma_dh and i.kiot_da_xoa is null) end as hoa_don,
    o.branch_name as chi_nhanh, coalesce(d.ct -> 'yc' ->> 'noi_dong', 'kho') as noi_dong, d.buoc, d.so_kien,
    array(select btrim(t.t) from regexp_split_to_table(d.ct -> 'dong' ->> 'nguoi_dong', '[,;]') t(t) where btrim(t.t) <> '') as nguoi_dong,
    case when d.hang_vc = 'tugiao' and d.buoc = any (array['da_gui', 'dang_giao', 'da_giao', 'khach_nhan']) then array(select btrim(t.t) from regexp_split_to_table(d.ct -> 'dat_vc' ->> 'nguoi_giao', '[,;]') t(t) where btrim(t.t) <> '') else '{}'::text[] end as nguoi_giao,
    (select min(b.luc) from vh_buoc b where b.ma_dh = d.ma_dh and b.buoc = 'da_dong') as dong_luc, vh__ngay_bg(d.ma_dh, d.buoc) as ban_giao_luc
   from vh_don d left join vh_ko o on o.code = d.ma_dh
  where d.loai = 'khach' and not d.mau and coalesce(o.status::integer, 0) <> 4 and d.buoc = any (array['da_dong', 'da_dat_vc', 'da_gui', 'dang_giao', 'da_giao', 'khach_nhan']);

-- lịch: hỏi thẳng Kiot 30 giây / lần từ 6h tới 22h giờ VN, ban đêm 15 phút / lần
do $do$ begin
  perform pg_temp.va('vh__goi_kiot()', 'gio_vn', array[
    [$q$declare id bigint;$q$, $q$declare id bigint; gio_vn timestamp := now() at time zone 'Asia/Ho_Chi_Minh';$q$],
    [$q$  select net.http_post($q$, $q$  if extract(hour from gio_vn) not between 6 and 21 and not (extract(minute from gio_vn)::int % 15 = 3 and extract(second from gio_vn) < 30) then return null; end if;
  select net.http_post($q$]]);
end $do$;
select cron.schedule('vh-kiot-chuyen', '30 seconds', 'select public.vh__goi_kiot()');   -- Edge kiot_cron: đơn + hoá đơn + phiếu chuyển
select cron.schedule('vh-ko-dong-bo', '* * * * *', $$select public.vh__ko_dong_bo(extract(minute from now()) = 4)$$);   -- chép từ bảng app khác, phút 04 mỗi giờ chép hết
-- bảng tạm 28/12 không ai đọc nữa (vh_ko thay)
drop function if exists vh__kiot_don_ghi_sv(jsonb);
drop table if exists vh_kiot_don;

-- 29/12 anh: "tránh 2 bên đều hỏi 1 lúc". Kế toán hỏi Kiot ở phút 02, 17, 32, 47; MKT ở phút 05, 20, 35, 50 → app này nghỉ đúng phút đó (đơn MKT vừa lấy thì vh-ko-dong-bo chép sang). Gõ mã / mở hộp đề xuất vẫn hỏi ngay.
create or replace function vh__kiot_ne(p_gio_vn timestamp) returns boolean language sql immutable set search_path to 'public' as $$ select extract(minute from p_gio_vn)::int % 15 in (2, 5) $$;
revoke all on function vh__kiot_ne(timestamp) from public, anon, authenticated;
do $do$ begin
  perform pg_temp.va('vh__goi_kiot()', 'vh__kiot_ne', array[[$q$  select net.http_post($q$, $q$  if vh__kiot_ne(gio_vn) then return null; end if;
  select net.http_post($q$]]);
end $do$;
