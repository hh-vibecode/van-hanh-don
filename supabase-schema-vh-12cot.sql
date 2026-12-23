-- 23/12/2026 — Monsieur Claude. Chạy: scripts/sql.js supabase-schema-vh-12cot.sql (chạy lại nhiều lần được).
-- 1) Bảng Quản lý đơn hàng 12 cột (anh Hải 23/12): vh__cot_them = SĐT che bớt, Phường/Xã – Tỉnh, cân nặng, vị trí gần nhất, cước + ai chịu, COD + đối soát.
-- 2) Phân quyền (Thinh Ho 23/12): "Quản lý mới nhìn được Bước 3 và B4. Kinh doanh chỉ nhìn được bước 2 và đến bước 5"
--    → chỉ tài khoản Quản lý / Quản trị thấy + làm 03–04; vai khác (Kinh doanh, Thủ kho, Kế toán, mã chung) thấy đơn ở 02 rồi tới 05.
-- 3) Báo cáo cuối ngày: vh_bao_cao (theo cơ sở, nhân sự, trạng thái) — chỉ Quản lý / Quản trị.
-- Không thêm bảng / cột.

-- vh.dc do vh__vai_ip đặt: '1' = thấy 03–04, '0' = không. Chưa đặt (lịch chạy nền) = thấy.
create or replace function vh__xem_dc() returns boolean language sql stable set search_path to 'public' as $$
  select coalesce(current_setting('vh.dc', true), '') <> '0' $$;
create or replace function vh__che_buoc(b text) returns text language sql stable set search_path to 'public' as $$
  select case when b in ('dieu_chuyen', 'da_dieu_chuyen') and not vh__xem_dc() then 'da_nhan' else b end $$;
create or replace function vh__che_ct(c jsonb) returns jsonb language sql stable set search_path to 'public' as $$
  select case when vh__xem_dc() or jsonb_typeof(c) is distinct from 'object' then c else (c - 'dc' - 'dc_xong') #- '{nhan,tu_cs}' end $$;
create or replace function vh__so(t text) returns numeric language sql immutable as $$
  select case when t ~ '^-?[0-9]+(\.[0-9]+)?$' then t::numeric end $$;
-- "0912345675" → "09xxx675". Số đầy đủ KHÔNG ra khỏi máy chủ.
create or replace function vh__che_sdt(t text) returns text language sql immutable as $$
  select case when length(s) >= 8 then left(s, 2) || 'xxx' || right(s, 3) end from (select regexp_replace(coalesce(t, ''), '\D', '', 'g') s) z $$;

-- Phần thêm cho 1 dòng của bảng 12 cột. Đơn nhiều vận đơn: cân, cước, COD cộng hết.
create or replace function vh__cot_them(p_ma_dh text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare d vh_don; o kiot_orders; vd vh_vd; k kiot_customers; s record; v_kg numeric; v_cuoc numeric; v_tra text; v_cod numeric; v_tt text;
        v_xa text; v_tinh text; v_sdt text; v_noi text; v_giao timestamptz;
begin
  select * into d from vh_don where ma_dh = p_ma_dh;
  if d.ma_dh is null then return '{}'; end if;
  select * into o from kiot_orders where code = p_ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  select * into vd from vh_vd where ma_van_don = d.ma_van_don;
  if o.customer_code is not null then
    select * into k from kiot_customers where code = o.customer_code;
    v_sdt := coalesce(vh__che_sdt(k.phone), vh__che_sdt((select i.customer_phone from kiot_invoices i
               where i.customer_code = o.customer_code and coalesce(i.customer_phone, '') <> '' order by i.purchase_date desc limit 1)));
  end if;
  select sum(vh__so(x.nt ->> 'weight')) kg, sum(vh__so(x.nt ->> 'total_fee') - coalesce(vh__so(x.nt ->> 'cod_fee'), 0)) cuoc, sum(vh__so(x.nt ->> 'cod_amt')) cod,
         bool_and(coalesce(x.nt ->> 'payment_status', '') <> '') filter (where vh__so(x.nt ->> 'cod_amt') > 0) da_tra,
         max(left(x.nt ->> 'payment_at', 10)) tra_ngay
    into s from vh_vd x where x.nt is not null and (x.ma_dh = d.ma_dh or x.ma_van_don = d.ma_van_don);
  -- địa chỉ: hãng báo → địa chỉ giao trên đơn Kiot → (đơn không ghi địa chỉ giao) địa chỉ khách
  v_xa := nullif(trim(vd.nt ->> 'receiver_ward'), '');
  v_tinh := coalesce(nullif(trim(vd.nt ->> 'receiver_province'), ''), nullif(trim(vd.tinh_nhan), ''));
  if v_tinh is null then
    v_tinh := nullif(trim(split_part(coalesce(o.giao_khu_vuc, ''), ' - ', 1)), '');
    if v_tinh is null and coalesce(trim(o.giao_dia_chi), '') = '' then
      v_tinh := nullif(trim(split_part(coalesce(k.location_name, ''), ' - ', 1)), ''); v_xa := nullif(trim(k.ward_name), '');
    end if;
  end if;
  if v_xa is null then
    select trim(m[1]) into v_xa from regexp_matches(coalesce(o.giao_dia_chi, ''), '((?:[Pp]hường|(?<![Tt]hị )[Xx]ã|[Tt]hị trấn|[Đđ]ặc khu) [^,()–-]+)', 'g') with ordinality r(m, n) order by n desc limit 1;
  end if;
  v_tinh := regexp_replace(v_tinh, '^(Thành phố|Tỉnh|TP\.?) +', '');
  v_kg := coalesce(nullif(s.kg, 0), (select sum(coalesce(vh__so(e ->> 'sl'), 1) * vh__so(e ->> 'kg'))
            from jsonb_array_elements(case when jsonb_typeof(d.ct #> '{dong,kich_thuoc}') = 'array' then d.ct #> '{dong,kich_thuoc}' else '[]' end) e));
  if s.cuoc > 0 then v_cuoc := s.cuoc; v_tra := case when vd.nt ->> 'pay_method' like 'NN%' then 'khach' when vd.nt ->> 'pay_method' like 'NG%' then 'shop' end;
  else v_cuoc := vh__so(d.ct #>> '{dat_vc,cuoc}'); end if;
  v_tra := coalesce(v_tra, nullif(d.ct #>> '{dat_vc,tra_cuoc}', ''), nullif(d.ct #>> '{yc,tra_cuoc}', ''));
  v_cod := coalesce(s.cod, vh__so(d.ct #>> '{dat_vc,cod}'), vh__so(d.ct #>> '{yc,cod}'));
  v_tt := case when v_cod is null then null when v_cod = 0 then 'khong' when s.cod > 0 and s.da_tra then 'da_ds'
               when d.buoc = 'hoan' then 'hoan' when d.buoc in ('da_giao', 'khach_nhan') then 'cho_ds' else 'chua_thu' end;
  select coalesce(nullif(e ->> 'tinh', ''), nullif(e ->> 'noi', '')) into v_noi
    from jsonb_array_elements(coalesce(vd.vc_ls, d.vc_ls, '[]')) e order by e ->> 'luc' desc limit 1;
  if d.buoc in ('da_giao', 'khach_nhan') then
    v_giao := coalesce(case when vd.vc_tt_id = 4 then vd.vc_luc end, vh__gio(d.ct #>> '{nhan_hang,luc}'),
                       (select min(b.luc) from vh_buoc b where b.ma_dh = d.ma_dh and b.buoc = d.buoc));
  end if;
  return jsonb_build_object('sdt', v_sdt, 'xa', v_xa, 'tinh', v_tinh, 'kg', v_kg, 'noi', v_noi, 'cuoc', v_cuoc, 'tra_cuoc', v_tra,
    'cod', v_cod, 'cod_tt', v_tt, 'cod_ngay', case when v_tt = 'da_ds' then s.tra_ngay end, 'giao_luc', v_giao, 'ngay_lay', vd.ngay_lay,
    'hen_giao', case when d.hang_vc = 'tugiao' then nullif(d.ct #>> '{dat_vc,hen_giao}', '') end);
end $$;

CREATE OR REPLACE FUNCTION public.vh__vai_ip(p_ma text, p_ip text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v text; t vh_tk;
begin
  perform set_config('vh.ten', '', true), set_config('vh.id', '', true), set_config('vh.qt', '', true), set_config('vh.dc', '0', true);
  if coalesce(trim(p_ma), '') = '' then return null; end if;
  if (select count(*) from vh_sai where ip = coalesce(p_ip, '?') and luc > now() - interval '15 minutes') >= 10 then return 'khoa'; end if;
  if p_ma like 'tk.%' then
    select k.* into t from vh_phien p join vh_tk k on k.nick = p.nick
    where p.the_hash = encode(digest(substr(p_ma, 4), 'sha256'), 'hex') and p.het_luc > now() and not k.khoa;
    if t.nick is not null then
      perform set_config('vh.ten', t.ten, true), set_config('vh.id', 'tk:' || t.nick, true), set_config('vh.qt', case when t.vai = 'qt' then '1' else '' end, true),
              set_config('vh.dc', case when t.vai in ('qt', 'nv') then '1' else '0' end, true);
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
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'anh')::int so_anh,
           (select count(*) from vh_tep f where f.ma_dh = d.ma_dh and f.kieu = 'video')::int so_video,
           d.vc_tt_id, d.vc_tt, d.vc_luc, d.vc_du_kien, d.so_kien,
           (select sum(v.so_kien) from vh_vd v where v.ma_dh = d.ma_dh) kien_gui,
           vh__che_ct(coalesce(d.ct, '{}')) ct, d.van_de, d.len_luc, d.loai
    from vh_don d cross join q
    left join lateral (select * from kiot_orders k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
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

CREATE OR REPLACE FUNCTION public.vh_ds(p_ma text, p_tu date, p_den date, p_buoc text DEFAULT ''::text, p_tim text DEFAULT ''::text, p_chi_giao boolean DEFAULT false, p_bo integer DEFAULT 0, p_lay integer DEFAULT 50, p_cs text DEFAULT ''::text, p_loai text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); r jsonb;
  mo constant text[] := array['cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc'];   -- 01–06: chưa bàn giao VC
  tr constant text[] := array['cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen'];                         -- 01–04: chưa đóng hàng = đang treo
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den - p_tu > 400 then raise exception 'Khoảng ngày tối đa 400 ngày'; end if;
  with xa as (select * from vh__loc(date '2000-01-01', greatest(p_den, (now() at time zone 'Asia/Ho_Chi_Minh')::date + 1), p_tim, p_chi_giao) l
              where coalesce(trim(p_tim), '') <> '' or l.buoc = any (mo) or l.ma_dh in (select ma_dh from vh_don where mau)
                 or (coalesce(l.len_luc, l.ngay, l.cap_nhat_luc) at time zone 'Asia/Ho_Chi_Minh')::date between p_tu and p_den),
  xm as (select * from xa where xa.ma_dh in (select ma_dh from vh_don where mau)),
  x0 as (select * from xa where xa.ma_dh not in (select ma_dh from vh_don where mau)),
  xl as (select * from x0 where coalesce(p_loai, '') = '' or x0.loai = p_loai),
  x as (select * from xl where coalesce(p_cs, '') = '' or xl.chi_nhanh = p_cs),
  y as (select * from x where coalesce(p_buoc, '') = ''
                           or (p_buoc = 'treo' and x.buoc = any (tr))
                           or (p_buoc = 'bg' and x.buoc in ('da_gui', 'dang_giao', 'da_giao'))
                           or (p_buoc = 'chuan_bi' and x.buoc in ('da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc'))
                           or (p_buoc = 'dc' and x.buoc in ('dieu_chuyen', 'da_dieu_chuyen'))
                           or (p_buoc = 'van_de' and x.van_de is not null)
                           or (p_buoc = 'chua_xong' and x.buoc = any (mo))
                           or (p_buoc = 'dang_di' and x.buoc in ('da_gui', 'dang_giao'))
                           or (p_buoc = 'xong_loi' and x.buoc in ('hoan', 'huy'))
                           or (p_buoc = 'chu_y' and x.canh is not null)
                           or x.buoc = p_buoc)
  select jsonb_build_object(
    'vai', v, 'xem_dc', vh__xem_dc(),
    'tong', (select count(*) from y),
    'treo', (select count(*) from x where x.buoc = any (tr)),
    'chu_y', (select count(*) from x where x.canh is not null),
    'van_de', (select count(*) from x where x.van_de is not null),
    'loai', coalesce((select jsonb_object_agg(l, n) from (select x0.loai l, count(*) n from x0 where coalesce(p_cs, '') = '' or x0.chi_nhanh = p_cs group by x0.loai) z), '{}'),
    'dem', coalesce((select jsonb_object_agg(b, n) from (select x.buoc b, count(*) n from x group by x.buoc) z), '{}'),
    'cs', coalesce((select jsonb_agg(jsonb_build_object('ten', c, 'so', t, 'tong', n) order by t desc, n desc, c)
                    from (select xl.chi_nhanh c, count(*) filter (where xl.buoc = any (tr)) t, count(*) n from xl where xl.chi_nhanh is not null group by xl.chi_nhanh) z), '[]'),
    'dong', coalesce((select jsonb_agg(
               case when v in ('kho', 'nv') then to_jsonb(p) - 'k' || jsonb_build_object('noi_dong', p.ct -> 'yc' ->> 'noi_dong')
                    else jsonb_build_object('ma_dh', p.ma_dh, 'ngay', p.ngay, 'chi_nhanh', p.chi_nhanh, 'sale', p.sale,
                      'khach', vh__bo_so(p.khach), 'khu_vuc', split_part(coalesce(p.khu_vuc, ''), ' - ', 1),
                      'buoc', p.buoc, 'hang_vc', p.hang_vc, 'ma_van_don', p.ma_van_don, 'ghi_chu', p.ghi_chu,
                      'cap_nhat_luc', p.cap_nhat_luc, 'cap_nhat_boi', p.cap_nhat_boi, 'so_anh', p.so_anh, 'so_video', p.so_video,
                      'vc_tt_id', p.vc_tt_id, 'vc_tt', p.vc_tt, 'vc_luc', p.vc_luc, 'vc_du_kien', p.vc_du_kien,
                      'so_kien', p.so_kien, 'kien_gui', p.kien_gui, 'canh', case when p.mau then null else p.canh end,
                      'len_luc', p.len_luc, 'loai', p.loai, 'noi_dong', p.ct -> 'yc' ->> 'noi_dong')
                      || case when v = 'kho' then jsonb_build_object('dia_chi', p.dia_chi, 'khu_vuc', p.khu_vuc) else '{}' end
               end || jsonb_build_object('mau', p.mau, 'ngay_can', vh__ngay(p.ct -> 'yc' ->> 'ngay_can'), 'ngay_bg', vh__ngay_bg(p.ma_dh, p.buoc),
                    'bg_du_kien', case when p.hang_vc = 'tugiao' then p.ct -> 'dat_vc' ->> 'hen_giao' else p.ct -> 'dat_vc' ->> 'du_kien_lay' end)
                    || case when v in ('kho', 'nv') then vh__cot_them(p.ma_dh) else '{}' end order by p.k, coalesce(p.len_luc, p.ngay) desc)
             from (select xm.*, true mau, 0 k from xm where greatest(p_bo, 0) = 0
                   union all (select y.*, false, 1 from y order by coalesce(y.len_luc, y.ngay) desc offset greatest(p_bo, 0) limit least(greatest(p_lay, 1), 200))) p), '[]'))
  into r;
  return r;
end $function$;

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
    select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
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
              'nguoi', b.nguoi, 'luc', b.luc, 'ghi_chu', b.ghi_chu, 'ct', vh__che_ct(b.ct)) order by b.luc) from vh_buoc b where b.ma_dh = v_ma
              and (vh__xem_dc() or not (coalesce(b.ct ?| array['dc', 'dc_xong'], false) or coalesce(b.ghi_chu, '') like 'Gắn phiếu chuyển hàng%'
                   or (b.buoc in ('dieu_chuyen', 'da_dieu_chuyen') and not coalesce(b.ct ?| array['yc', 'nhan', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang'], false))))), '[]'),
    'tep', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'giai_doan', t.giai_doan, 'kieu', t.kieu,
              'duong_dan', t.duong_dan, 'kich_thuoc', t.kich_thuoc, 'nguoi', t.nguoi, 'luc', t.luc, 'vi_do', t.vi_do, 'kinh_do', t.kinh_do,
              'xoa_duoc', v_qt or (v in ('kho', 'nv') and t.luc > now() - interval '30 minutes')) order by t.luc)
              from vh_tep t where t.ma_dh = v_ma and (vh__xem_dc() or t.giai_doan not in ('dieu_chuyen', 'dc_xong'))), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don; o vh_don;
        v_ten text; v_id text; v_kien int; v_gc text; v_ct jsonb; v_vd jsonb; v_ghi text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được — cần mã KHO'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  v_id  := coalesce(nullif(current_setting('vh.id', true), ''), 'kho');
  if jsonb_typeof(p_ds) <> 'array' or jsonb_array_length(p_ds) = 0 then raise exception 'Danh sách trống'; end if;
  if jsonb_array_length(p_ds) > 500 then raise exception 'Tối đa 500 đơn / lần'; end if;
  for e in select * from jsonb_array_elements(p_ds) loop
    v_ma := upper(trim(coalesce(e ->> 'ma', ''))); v_buoc := e ->> 'buoc';
    if v_buoc is null or v_buoc not in ('cho_dong','da_nhan','dieu_chuyen','da_dieu_chuyen','da_dong','da_dat_vc','da_gui','dang_giao','da_giao','khach_nhan','hoan') then
      raise exception 'Bước không hợp lệ: %', coalesce(v_buoc, '(trống)');
    end if;
    if not vh__xem_dc() and (v_buoc in ('dieu_chuyen', 'da_dieu_chuyen') or coalesce(e -> 'ct' ?| array['dc', 'dc_xong'], false)) then
      raise exception 'Bước 03, 04 (điều chuyển) chỉ tài khoản Quản lý làm được';
    end if;
    v_kien := null;
    if e ? 'so_kien' then
      if coalesce(e ->> 'so_kien', '') !~ '^\d{1,3}$' or (e ->> 'so_kien')::int < 1 then raise exception 'Số kiện phải từ 1 đến 999'; end if;
      v_kien := (e ->> 'so_kien')::int;
    end if;
    -- ct: thông tin bước, dạng {khoá bước: {...}}; van_de: mở vấn đề {nd, so_lieu, de_xuat}; xong_van_de: đóng vấn đề
    v_ct := case when jsonb_typeof(e -> 'ct') = 'object' then e -> 'ct' end;
    if v_ct is not null and length(v_ct::text) > 6000 then raise exception 'Thông tin bước quá dài'; end if;
    v_vd := case when jsonb_typeof(e -> 'van_de') = 'object' then e -> 'van_de' end;
    if v_vd is not null and (coalesce(trim(v_vd ->> 'nd'), '') = '' or length(v_vd::text) > 2000) then raise exception 'Nhập nội dung vấn đề'; end if;
    if v_ma = '' or not exists (select 1 from vh_don where ma_dh = v_ma) then   -- chỉ đơn đã lên app (21/12)
      khong := khong || v_ma; continue;
    end if;
    if exists (select 1 from vh_don where ma_dh = v_ma and mau) then raise exception 'Đơn % là ĐƠN MẪU — không sửa được', v_ma; end if;
    d := null; o := null;
    select * into o from vh_don where ma_dh = v_ma for update;
    -- vai không thấy 03–04 nhìn đơn như đang ở 02 → lưu / báo vấn đề không được kéo đơn từ 03–04 về 02
    if not vh__xem_dc() then
      if v_buoc = 'da_nhan' and o.buoc in ('dieu_chuyen', 'da_dieu_chuyen') then v_buoc := o.buoc; end if;
      if v_ct ? 'nhan' and o.ct #> '{nhan,tu_cs}' is not null then v_ct := jsonb_set(v_ct, '{nhan,tu_cs}', o.ct #> '{nhan,tu_cs}'); end if;
    end if;
    update vh_don set buoc = v_buoc,
      hang_vc    = case when e ? 'hang_vc'    then nullif(trim(e ->> 'hang_vc'), '')    else hang_vc end,
      ma_van_don = case when e ? 'ma_van_don' then nullif(upper(trim(e ->> 'ma_van_don')), '') else ma_van_don end,
      ghi_chu    = case when e ? 'ghi_chu'    then nullif(trim(e ->> 'ghi_chu'), '')    else ghi_chu end,
      so_kien    = case when e ? 'so_kien'    then v_kien else so_kien end,
      nguoi_kiem = case when e ? 'nguoi_kiem' then nullif(left(trim(e ->> 'nguoi_kiem'), 40), '') else nguoi_kiem end,
      ct         = case when v_ct is not null then coalesce(ct, '{}') || v_ct else ct end,
      van_de     = case when v_vd is not null then v_vd || jsonb_build_object('nguoi', v_ten, 'luc', now())
                        when (e ->> 'xong_van_de') = 'true' then null else van_de end,
      cap_nhat_luc = now(), cap_nhat_boi = v_ten
    where ma_dh = v_ma returning * into d;
    if d.ma_dh is null then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, so_kien, nguoi_kiem, ct, van_de, cap_nhat_luc, cap_nhat_boi)
      values (v_ma, v_buoc, nullif(trim(e ->> 'hang_vc'), ''), nullif(upper(trim(e ->> 'ma_van_don')), ''),
              nullif(trim(e ->> 'ghi_chu'), ''), v_kien, nullif(left(trim(e ->> 'nguoi_kiem'), 40), ''), coalesce(v_ct, '{}'),
              case when v_vd is not null then v_vd || jsonb_build_object('nguoi', v_ten, 'luc', now()) end, now(), v_ten)
      returning * into d;
    elsif d.ma_van_don is distinct from o.ma_van_don or d.hang_vc is distinct from o.hang_vc then
      update vh_don set vc_tt_id = null, vc_tt = null, vc_luc = null, vc_du_kien = null, vc_ls = null, vc_kiem = null, vc_loi = null
      where ma_dh = v_ma;
    end if;
    -- nhật ký: ghi chú + số kiện + người kiểm
    v_gc := nullif(concat_ws(' · ', nullif(trim(e ->> 'ghi_chu'), ''),
              case when v_kien is not null then v_kien || ' kiện' end,
              case when nullif(trim(e ->> 'nguoi_kiem'), '') is not null then 'Người kiểm: ' || left(trim(e ->> 'nguoi_kiem'), 40) end), '');
    -- nhật ký: mở / đóng vấn đề ghi bước riêng (không đổi bước đơn)
    v_ghi := case when v_vd is not null then 'van_de' when (e ->> 'xong_van_de') = 'true' then 'xong_van_de' else v_buoc end;
    if v_vd is not null then v_gc := nullif(concat_ws(' · ', v_vd ->> 'nd', v_gc), ''); end if;
    insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, ct)
    values (v_ma, v_ghi, d.hang_vc, d.ma_van_don, v_gc, v_ten, v_id, coalesce(v_ct, v_vd));
    n := n + 1;
  end loop;
  return jsonb_build_object('da_ghi', n, 'khong_thay', to_jsonb(khong));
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
  if v_cho is not null and not vh__xem_dc() then return jsonb_build_object('loi', 'Gắn phiếu điều chuyển (bước 03) chỉ tài khoản Quản lý làm được'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into k from vh_kiot_chuyen where ma = upper(trim(coalesce(p_chuyen, '')));
  if k.id is null then return jsonb_build_object('loi', 'Không thấy phiếu chuyển hàng ' || coalesce(p_chuyen, '') || ' — bấm Tải lại từ Kiot'); end if;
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

CREATE OR REPLACE FUNCTION public.vh__them_tep_sv(p_ma_dh text, p_giai_doan text, p_kieu text, p_duong_dan text, p_kich_thuoc bigint, p_nguoi text, p_nguoi_id text, p_vi_do double precision DEFAULT NULL::double precision, p_kinh_do double precision DEFAULT NULL::double precision)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ma text := upper(trim(coalesce(p_ma_dh, ''))); v_id bigint;
begin
  if not exists (select 1 from vh_don where ma_dh = v_ma) then raise exception 'Không thấy đơn % trong app', v_ma; end if;
  if exists (select 1 from vh_don where ma_dh = v_ma and mau) then raise exception 'ĐƠN MẪU — không thêm ảnh / video'; end if;
  if p_giai_doan in ('dieu_chuyen', 'dc_xong') and not exists (select 1 from vh_tk where 'tk:' || nick = p_nguoi_id and vai in ('qt', 'nv')) then
    raise exception 'Bước 03, 04 (điều chuyển) chỉ tài khoản Quản lý làm được';
  end if;
  if left(coalesce(p_duong_dan, ''), length(v_ma) + 1) <> v_ma || '/' then raise exception 'Đường dẫn tệp không khớp mã đơn'; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'vh-don' and name = p_duong_dan) then
    raise exception 'Chưa thấy tệp trên kho lưu trữ — tải lên lại';
  end if;
  insert into vh_tep (ma_dh, giai_doan, kieu, duong_dan, kich_thuoc, nguoi, nguoi_id, vi_do, kinh_do)
  values (v_ma, p_giai_doan, p_kieu, p_duong_dan, p_kich_thuoc, p_nguoi, p_nguoi_id,
          case when p_vi_do between -90 and 90 and p_kinh_do between -180 and 180 then p_vi_do end,
          case when p_vi_do between -90 and 90 and p_kinh_do between -180 and 180 then p_kinh_do end)
  returning id into v_id;
  return v_id;
end $function$;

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
    select * into o from kiot_orders where code = vd.ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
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
        left join lateral (select * from kiot_orders where code = g ->> 'dh' and kiot_da_xoa is null order by modified_date desc nulls last limit 1) k on true
        left join vh_don dd on dd.ma_dh = g ->> 'dh') end));
end $function$;

CREATE OR REPLACE FUNCTION public.vh__vc_can_keo_sv(p_ma_dh text DEFAULT NULL::text, p_ma_van_don text DEFAULT NULL::text, p_lay integer DEFAULT 300)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('ma_van_don', ma_van_don, 'hang_vc', hang_vc)), '[]')
  from (select v.ma_van_don, v.hang_vc from vh_vd v
        where v.hang_vc in ('nhattin', 'ghn')
          and case when p_ma_dh is not null then v.ma_van_don = (select d.ma_van_don from vh_don d where d.ma_dh = upper(trim(p_ma_dh)) and d.hang_vc = v.hang_vc)
                                                 and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   when p_ma_van_don is not null then v.ma_van_don = upper(trim(p_ma_van_don))
                                                 and (v.vc_kiem is null or v.vc_kiem < now() - interval '1 minute')
                   else (v.hang_vc = 'nhattin' and v.vc_tt_id = 4 and vh__so(v.nt ->> 'cod_amt') > 0 and coalesce(v.nt ->> 'payment_status', '') = ''
                         and v.vc_luc > now() - interval '45 days' and v.vc_kiem < now() - interval '20 hours')   -- đã giao: hỏi 1 lần / ngày tới khi hãng báo đã trả COD
                     or coalesce(v.vc_tt_id, 0) not in (4, 6, 10) and v.tao_luc > now() - interval '45 days'
                        and (v.vc_luc is null or v.vc_luc > now() - interval '30 days')   -- vận đơn cũ đứng im > 30 ngày (nhập từ Excel) thì thôi hỏi
                        and (v.vc_kiem is null or v.vc_kiem < now() - interval '50 minutes') end
        order by v.vc_kiem nulls first limit least(greatest(p_lay, 1), 500)) x
$function$;

-- ── Báo cáo cuối ngày: tự tổng hợp từ nhật ký (vh_buoc), xem được mọi ngày; không gồm đơn mẫu, đơn huỷ trên Kiot. ──
-- "Trong ngày" = đơn CHUYỂN SANG bước đó trong ngày (lưu lại bước cũ không tính). "Cuối ngày" = đơn đang ở bước nào lúc hết ngày.
create or replace function vh_bao_cao(p_ma text, p_ngay date) returns jsonb language plpgsql security definer set search_path to 'public' as $$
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
    left join lateral (select * from kiot_orders k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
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
end $$;

revoke all on function vh__xem_dc(), vh__che_buoc(text), vh__che_ct(jsonb), vh__so(text), vh__che_sdt(text), vh__cot_them(text) from public, anon, authenticated;
revoke all on function vh_bao_cao(text, date) from public;
grant execute on function vh_bao_cao(text, date) to anon, authenticated, service_role;
