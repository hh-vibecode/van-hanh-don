-- Phân quyền đúng người, đúng cơ sở (anh Hải 28/12/2026: "Mỗi nhân viên chỉ được báo và chỉ bấm được việc của mình… Quản lý theo dõi được toàn bộ" → "sửa đi sao cho chuẩn phân quyền").
-- Trước: chỉ chặn theo BỘ PHẬN. Nay thêm: (1) kho / cửa hàng chỉ làm đơn của cơ sở mình; (2) đơn đã giao ai thì người đó hoặc Quản lý; (3) sự cố: người được giao xử lý hoặc Quản lý bấm xong;
-- (4) thẻ Cảnh báo và mục "Việc của tôi" lọc theo từng người. XEM đơn vẫn mở hết như cũ (anh chốt 15/12). Chạy lại được nhiều lần. Phần thân hàm cũ lấy từ CSDL đang chạy rồi chèn thêm (28/12/2026). Monsieur Claude

-- cơ sở bán (dv), nơi giữ hàng (dk), cơ sở nhận (den, phiếu nội bộ), người bán. Cùng cách tính với vh__tb_don.
create or replace function vh__cs_don(d vh_don, p_cs text, p_sale text, out dv text, out dk text, out den text, out sale text) language plpgsql stable security definer set search_path to 'public' as $$
begin
  if d.loai = 'nb' then p_cs := d.ct #>> '{nb,tu}'; p_sale := d.len_boi; den := vh__tb_dv(d.ct #>> '{nb,den}');
  elsif p_cs is null then select o.branch_name, o.sold_by_name into p_cs, p_sale from kiot_orders o where o.code = d.ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1; end if;
  dv := vh__tb_dv(p_cs); sale := coalesce(nullif(p_sale, ''), d.len_boi);
  select n.don_vi into dk from vh_nhan_su n where n.ten = d.ct #>> '{nhan,ql}' and n.dang_lam limit 1;
  dk := coalesce(dk, case when d.loai = 'nb' or d.ct #>> '{yc,noi_dong}' = 'cua_hang' then dv else 'Kho Shidai' end);
end $$;

-- nhân viên (không tính Quản lý) đang được giao 1 phần việc của đơn; chỉ tính người còn tài khoản và đúng bộ phận. Trống = chưa giao riêng ai → cả bộ phận ở cơ sở đó làm được.
create or replace function vh__nguoi_viec(d vh_don, p_bp text, p_khoa text, p_sale text) returns text[] language sql stable security definer set search_path to 'public' as $$
  with ten as (select unnest(case p_bp
      when 'kt' then array[d.ct #>> '{pt,kt}']
      when 'kd' then array[coalesce(nullif(d.ct #>> '{pt,kd}', ''), p_sale), case when p_khoa = 'yc' then d.len_boi end]
      else array[coalesce(nullif(d.ct #>> '{pt,kho}', ''), d.ct #>> '{nhan,ql}'),
        case when p_khoa in ('ban_giao', 'nhan_hang') then case when d.hang_vc = 'tugiao' then d.ct #>> '{dat_vc,nguoi_giao}' else coalesce(nullif(d.ct #>> '{dat_vc,nguoi_gui}', ''), d.ct #>> '{dong,nguoi_gui}') end
             else d.ct #>> '{nhan,phan_cong}' end] end) t)
  select coalesce(array_agg(distinct k.ten), '{}') from ten cross join lateral regexp_split_to_table(coalesce(t, ''), '\s*,\s*') x(ten) join vh_tk k on k.ten = x.ten and not k.khoa
  where string_to_array(vh__bp_nick(k.nick), ',') @> array[p_bp] and k.vai not in ('nv', 'qt') $$;

-- null = làm được; có chữ = lý do không làm được. p_bp = bộ phận được làm phần việc p_khoa (yc · nhan · dc · dc_xong · dong · dat_vc · ban_giao · nhan_hang · hoan).
create or replace function vh__chan(p_nick text, d vh_don, p_bp text[], p_khoa text, p_cs text default null, p_sale text default null) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare me vh_tk; cua text[]; n vh_nhan_su; c record; bp text; ng text[]; noi text; ly text;
begin
  select * into me from vh_tk where nick = p_nick and not khoa; if me.nick is null then return 'Cần đăng nhập tài khoản riêng'; end if;
  cua := string_to_array(vh__bp_nick(me.nick), ','); if 'ql' = any (cua) then return null; end if;
  if not cua && p_bp then return 'Việc này của ' || (select string_agg(vh__ten_bp(x), ' / ') from unnest(p_bp) x); end if;
  select * into n from vh_nhan_su where ten = me.ten and dang_lam limit 1; select * into c from vh__cs_don(d, p_cs, p_sale);
  foreach bp in array p_bp loop
    continue when not bp = any (cua);
    ng := vh__nguoi_viec(d, bp, p_khoa, c.sale);
    if ng <> '{}' then
      if me.ten = any (ng) then return null; end if;
      ly := coalesce(ly, case when bp = 'kd' then 'Đơn này của ' else 'Đơn này giao cho ' end || array_to_string(ng, ', ') || '. Chỉ người đó hoặc Quản lý làm được');
      continue;
    end if;
    if bp = 'kt' then return null; end if;
    noi := case when bp = 'kd' then c.dv when d.loai = 'nb' and p_khoa = 'nhan_hang' then c.den else c.dk end;
    if bp = 'kd' and noi = 'Kho Shidai' and me.vai = 'kd' then return null; end if;   -- đơn sỉ Shidai: BP Sales
    if n.don_vi is distinct from noi or (bp = 'kd' and me.vai = 'kd') then ly := coalesce(ly, 'Đơn của ' || noi || '. Nhân viên ' || coalesce(n.don_vi, 'cơ sở khác') || ' không làm được'); continue; end if;
    if bp = 'kho' and n.chuc_danh ~* 'giao vận' and p_khoa not in ('ban_giao', 'nhan_hang', 'hoan') then ly := coalesce(ly, 'Giao vận chỉ làm phần bàn giao, đi giao hoặc đơn được phân công'); continue; end if;
    return null;
  end loop;
  return coalesce(ly, 'Việc này không thuộc tài khoản của bạn');
end $$;

-- sự cố đang mở: người được giao xử lý (hoặc Quản lý); chưa giao ai thì người báo / bộ phận đang giữ đơn
create or replace function vh__chan_vd(p_nick text, d vh_don, p_cs text default null, p_sale text default null) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare cua text[] := string_to_array(coalesce(vh__bp_nick(p_nick), ''), ','); ng text[];
begin
  if 'ql' = any (cua) or d.van_de is null then return null; end if;
  ng := vh__tb_nick(d.van_de ->> 'nguoi_xl');
  if ng <> '{}' then return case when p_nick = any (ng) then null else 'Sự cố này giao cho ' || (d.van_de ->> 'nguoi_xl') || '. Chỉ người đó hoặc Quản lý xác nhận xong được' end; end if;
  if p_nick = any (vh__tb_nick(d.van_de ->> 'nguoi')) then return null; end if;
  return vh__chan(p_nick, d, cua, 'van_de', p_cs, p_sale);
end $$;

-- 1 cảnh báo thuộc ai: đã giao người xử lý thì người đó, chưa thì theo bộ phận + cơ sở của đơn
create or replace function vh__chan_canh(p_nick text, d vh_don, p_canh text, p_bp text, p_nguoi text, p_cs text default null, p_sale text default null) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare cua text[] := string_to_array(coalesce(vh__bp_nick(p_nick), ''), ','); bp text[] := string_to_array(coalesce(nullif(p_bp, ''), 'kho'), ','); ng text[]; r text;
begin
  if 'ql' = any (cua) then return null; end if;
  if p_canh = 'van_de' then return vh__chan_vd(p_nick, d, p_cs, p_sale); end if;
  select coalesce(array_agg(x), '{}') into ng from unnest(vh__tb_nick(p_nguoi)) x where not string_to_array(vh__bp_nick(x), ',') && '{ql}';
  if p_nick = any (ng) then return null; end if;
  if ng <> '{}' then return 'Cảnh báo này giao cho ' || p_nguoi || '. Chỉ người đó hoặc Quản lý xử lý được'; end if;
  return vh__chan(p_nick, d, bp, case when p_canh in ('chua_lay', 'xe_chua_lay', 'thieu_kien') then 'ban_giao' else 'canh' end, p_cs, p_sale);
end $$;

-- kiểm + báo lỗi (dùng trong các hàm ghi)
create or replace function vh__can(d vh_don, p_bp text[], p_khoa text, p_viec text, p_cs text default null, p_sale text default null) returns void language plpgsql stable security definer set search_path to 'public' as $$
declare r text; begin
  if p_khoa = 'dat_vc' and p_bp = '{kt}' and not vh__co_bp('kt', 'ql') then raise exception '%: Đặt vận chuyển là việc của Quản lý kho hoặc Kế toán', d.ma_dh; end if;
  perform vh__can_bp(p_bp, p_viec); r := vh__chan(vh__tb_toi(), d, p_bp, p_khoa, p_cs, p_sale); if r is not null then raise exception '%: %', d.ma_dh, r; end if; end $$;
create or replace function vh__khoa_buoc(b text) returns text language sql immutable as $$
  select case b when 'cho_dong' then 'yc' when 'da_nhan' then 'nhan' when 'dieu_chuyen' then 'dc' when 'da_dieu_chuyen' then 'dc_xong' when 'da_dong' then 'dong' when 'da_dat_vc' then 'dat_vc' when 'khach_nhan' then 'nhan_hang' when 'hoan' then 'hoan' else 'ban_giao' end $$;

-- gắn vào kết quả vh__tinh: toi = việc tiếp theo là của người đang xem; từng cảnh báo có lam = người này xử lý được
create or replace function vh__gan_toi(d vh_don, t jsonb, p_cs text, p_sale text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare me text := vh__tb_toi(); ql boolean := vh__co_bp('ql'); nut text := coalesce(t ->> 'nut', 'Xem'); r text; cs jsonb; viec text;
begin
  if me is null or d.mau then return t; end if;
  if t ->> 'b' not in ('huy', 'khach_nhan', 'hoan') or d.van_de is not null then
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
end $$;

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
  if not vh__co_bp('kho') then return 'Việc này của nhân viên cửa hàng'; end if;
  select * into n from vh_nhan_su where ten = t and dang_lam limit 1;
  if n.don_vi ~* 'Chánh Tâm' and p_cs !~* 'Chánh Tâm' or n.don_vi ~* 'Hiền Th' and p_cs !~* 'Hiền Th' or n.don_vi ~* 'Shidai' and p_cs !~* 'Shidai' then return 'Đơn của ' || coalesce(nullif(p_cs, ''), 'cơ sở khác') || ' — nhân viên ' || n.don_vi || ' không làm được'; end if;
  if p_viec = 'phan_cong' and n.chuc_danh ~* 'giao vận' then return 'Chuẩn bị hàng và phân công là việc của nhân viên cửa hàng'; end if;
  return vh__chan(vh__tb_toi(), d, '{kho}', case p_viec when 'phan_cong' then 'dong' else 'ban_giao' end, p_cs);
end $function$;

CREATE OR REPLACE FUNCTION public.vh__quyen_tep(p_ma_dh text, p_gd text, p_id text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d vh_don; x text; r text; ly text; bp text[] := string_to_array(vh__bp_id(p_id), ','); can text[] := case p_gd when 'yc' then '{kd}' when 'dieu_chuyen' then '{kho}' when 'dc_xong' then '{kho,kt}' when 'dong' then '{kho}' when 'dat_vc' then '{kt}' when 'gui' then '{kho}' when 'nhan' then '{kd}' else '{kd,kho,kt}' end;
begin
  if p_gd in ('dieu_chuyen', 'dc_xong') and p_id = 'kho' then raise exception 'Bước 03, 04 (điều chuyển) cần đăng nhập tài khoản Kho / Kế toán'; end if;
  if (select loai from vh_don where ma_dh = p_ma_dh) = 'nb' then can := can || '{kho}'; end if;
  if p_gd in ('nhan', 'gui') and (select vh__pt(ct) from vh_don where ma_dh = p_ma_dh) = 'giao' then can := can || case p_gd when 'nhan' then '{kho}' else '{kd}' end::text[]; end if;
  if not bp && (can || '{ql}'::text[]) then raise exception 'Ảnh / video bước này do % tải', (select string_agg(vh__ten_bp(x), ' / ') from unnest(can) x); end if;
  if p_gd in ('van_de', 'khac') then return; end if;
  select * into d from vh_don where ma_dh = p_ma_dh;
  foreach x in array can loop
    r := vh__chan(substr(p_id, 4), d, array[x], case p_gd when 'dieu_chuyen' then 'dc' when 'gui' then case x when 'kd' then 'nhan_hang' else 'ban_giao' end when 'nhan' then case when x = 'kho' and d.loai <> 'nb' then 'ban_giao' else 'nhan_hang' end else p_gd end);
    if r is null then return; end if; if x = any (bp) then ly := coalesce(ly, r); end if;
  end loop;
  raise exception '%', coalesce(ly, r);
end $function$;

CREATE OR REPLACE FUNCTION public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don; o vh_don; k text; g jsonb; v_so int[]; v_n int;
        v_ten text; v_id text; v_kien int; v_gc text; v_ct jsonb; v_vd jsonb; v_ghi text; v_hang text; v_mvd text; i int; v_cs text; v_sale text; v_kiem boolean;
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
    v_vd := case when jsonb_typeof(e -> 'van_de') = 'object' then e -> 'van_de' end;
    if v_vd is not null and (coalesce(trim(v_vd ->> 'nd'), '') = '' or length(v_vd::text) > 2000) then raise exception 'Nhập nội dung vấn đề'; end if;
    d := null; o := null;
    select * into o from vh_don where ma_dh = v_ma for update;
    if o.ma_dh is null then khong := khong || v_ma; continue; end if;
    if o.mau then raise exception 'Đơn % là ĐƠN MẪU — không sửa được', v_ma; end if;
    v_cs := null; v_sale := null; v_kiem := false; select k0.branch_name, k0.sold_by_name into v_cs, v_sale from kiot_orders k0 where k0.code = v_ma and k0.kiot_da_xoa is null order by k0.modified_date desc nulls last limit 1;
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
    if v_buoc <> o.buoc then
      if array_position(tt, v_buoc) < array_position(tt, o.buoc) and not vh__co_bp('ql') then
        raise exception 'Đơn % đã sang bước sau — tải lại trang; đưa đơn lùi bước chỉ Quản lý làm được', v_ma; end if;
      perform vh__can(o, case when o.loai = 'nb' then array['kho'] else vh__bp_buoc(v_buoc) end, vh__khoa_buoc(v_buoc), 'Bước này', v_cs, v_sale); v_kiem := true;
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
      case when v_ct #>> '{dat_vc,nguoi_giao}' is distinct from o.ct #>> '{dat_vc,nguoi_giao}' then v_ct #>> '{dat_vc,nguoi_giao}' end, v_vd ->> 'nguoi_xl'));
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
      or a in (y.ct #>> '{pt,kho}', y.ct #>> '{pt,kt}', y.ct #>> '{pt,kd}', y.van_de ->> 'nguoi_xl') or (coalesce(y.ct #>> '{pt,kd}', '') = '' and exists (select 1 from kiot_orders o where o.code = y.ma_dh and o.kiot_da_xoa is null and o.status <> 4 and o.sold_by_name = a)));
    return jsonb_build_object('ok', true, 'so', n);
  elsif p_viec = 'chuyen_viec' then
    if not vh__qt() then raise exception 'Chỉ quản trị'; end if; a := trim(p_dl ->> 'tu'); b := trim(p_dl ->> 'den'); perform vh__dang_lam(b);
    if coalesce(a, '') = '' or coalesce(b, '') = '' or a = b then raise exception 'Chọn người tiếp nhận'; end if;
    for x in select y.*, (select o.sold_by_name from kiot_orders o where o.code = y.ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1) sale from vh_don y where not y.mau and y.buoc not in ('khach_nhan', 'hoan') for update of y loop
      declare c jsonb := coalesce(x.ct, '{}'); vd jsonb := x.van_de; pc text[] := regexp_split_to_array(coalesce(x.ct #>> '{nhan,phan_cong}', ''), '\s*,\s*'); begin
        if c #>> '{nhan,ql}' = a then c := jsonb_set(c, '{nhan,ql}', to_jsonb(b)); end if;
        if a = any (pc) then c := jsonb_set(c, '{nhan,phan_cong}', to_jsonb((select string_agg(z, ', ') from (select distinct z from unnest(array_replace(pc, a, b)) z) q))); end if;
        if c #>> '{dat_vc,nguoi_giao}' = a and x.buoc in ('da_dat_vc', 'da_dong') then c := jsonb_set(c, '{dat_vc,nguoi_giao}', to_jsonb(b)); end if;
        if c #>> '{pt,kho}' = a then c := jsonb_set(c, '{pt,kho}', to_jsonb(b)); end if; if c #>> '{pt,kt}' = a then c := jsonb_set(c, '{pt,kt}', to_jsonb(b)); end if;
        if c #>> '{pt,kd}' = a or (coalesce(c #>> '{pt,kd}', '') = '' and x.sale = a) then c := jsonb_set(c, '{pt}', coalesce(c -> 'pt', '{}') || jsonb_build_object('kd', b)); end if;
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

CREATE OR REPLACE FUNCTION public.vh_vd_gan(p_ma text, p_ten text, p_mvd text, p_dh text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := vh__vai(p_ma); v_ten text; d vh_don; ly text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Không có quyền'); end if;
  if not vh__co_bp('kho', 'kt', 'ql') then return jsonb_build_object('loi', 'Gắn vận đơn là việc của Kế toán / Kho'); end if;
  select * into d from vh_don where ma_dh = upper(trim(p_dh)); if d.ma_dh is not null then ly := vh__chan(vh__tb_toi(), d, '{kho,kt}', 'ban_giao'); if ly is not null then return jsonb_build_object('loi', ly); end if; end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  return jsonb_build_object('kq', vh__vd_gan(p_mvd, p_dh, v_ten, 'Gắn vận đơn ' || upper(trim(p_mvd)) || ' (chọn từ gợi ý ghép)'));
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
  if not vh__co_bp('kd', 'ql') then return jsonb_build_object('loi', 'Đề xuất đơn mới (bước 01) là việc của Kinh doanh — đăng nhập tài khoản Kinh doanh'); end if;
  if length(v_yc::text) > 2000 then return jsonb_build_object('loi', 'Thông tin yêu cầu xuất quá dài'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into o from kiot_orders where code = v_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  if o.id is null then return jsonb_build_object('loi', 'Không thấy đơn ' || v_dh || ' trên Kiot'); end if;
  if o.status = 4 then return jsonb_build_object('loi', 'Đơn ' || v_dh || ' đã huỷ trên Kiot'); end if;
  if not vh__co_bp('ql') and vh__ten() is distinct from o.sold_by_name and not (case when vh__tb_dv(o.branch_name) = 'Kho Shidai' then current_setting('vh.vt', true) = 'kd'
      else exists (select 1 from vh_nhan_su n where n.ten = vh__ten() and n.dang_lam and n.don_vi = vh__tb_dv(o.branch_name)) end) then
    return jsonb_build_object('loi', 'Đơn ' || v_dh || ' của ' || coalesce(o.branch_name, 'cơ sở khác') || coalesce(', người bán ' || o.sold_by_name, '') || '. Chỉ người bán, Kinh doanh của cơ sở đó hoặc Quản lý lên đơn được'); end if;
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
  if not vh__co_bp('kho', 'ql') then return jsonb_build_object('loi', 'Phiếu điều chuyển là việc của Kho'); end if;
  if v_cho is not null and not vh__xem_dc() then return jsonb_build_object('loi', 'Gắn phiếu điều chuyển (bước 03) cần đăng nhập tài khoản Kho'); end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự');
  select * into k from vh_kiot_chuyen where ma = upper(trim(coalesce(p_chuyen, '')));
  if k.id is null then return jsonb_build_object('loi', 'Không thấy phiếu chuyển hàng ' || coalesce(p_chuyen, '') || ' — bấm Tải lại từ Kiot'); end if;
  if not vh__co_bp('ql') then
    if v_cho is not null then select * into d from vh_don where ma_dh = v_cho; if d.ma_dh is not null and vh__chan(vh__tb_toi(), d, '{kho}', 'dc') is not null then return jsonb_build_object('loi', vh__chan(vh__tb_toi(), d, '{kho}', 'dc')); end if; d := null;
    elsif not exists (select 1 from vh_nhan_su n where n.ten = vh__ten() and n.dang_lam and n.don_vi in (vh__tb_dv(k.tu), vh__tb_dv(k.den))) then return jsonb_build_object('loi', 'Phiếu ' || k.ma || ' của cơ sở khác (' || coalesce(k.tu, '?') || ' → ' || coalesce(k.den, '?') || ')'); end if; end if;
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
      select jsonb_build_object('loai', 'don', 'ma', d.ma_dh, 'ma_dh', d.ma_dh, 'canh', s.canh, 'muc', s.muc, 'buoc', vh__che_buoc(d.buoc), 'chi_nhanh', coalesce(o.branch_name, d.ct #>> '{nb,tu}'),
               'khach', case when d.loai = 'nb' then 'Điều chuyển' when v in ('kho', 'nv') then o.customer_name else vh__bo_so(o.customer_name) end,
               'chi', case when v in ('kho', 'nv') then left(s.nguyen_nhan, 160) end, 'luc', least(coalesce(s.han, s.mo_luc), now()))
      from vh_canh_so s join vh_don d using (ma_dh)
      left join lateral (select * from kiot_orders k where k.code = d.ma_dh and k.kiot_da_xoa is null order by k.modified_date desc nulls last limit 1) o on true
      where s.dong_luc is null and (vh__co_bp('ql') or vh__chan_canh(vh__tb_toi(), d, s.canh, s.bp, s.nguoi, o.branch_name, o.sold_by_name) is null)
      union all
      select jsonb_build_object('loai', 'vd', 'ma', y.ma_van_don, 'ma_dh', null, 'canh', y.canh, 'chi', y.vc_tt, 'tinh', y.tinh_nhan,
               'luc', case y.canh when 'qua_hen' then y.vc_du_kien when 'chua_lay' then y.tao_luc + interval '4 hours' when 'dung_im' then y.vc_luc + interval '24 hours' else coalesce(y.vc_luc, y.tao_luc) end)
      from (select vd.*, vh__canh_vd(vh__vd_nhom(vd.vc_tt_id, vd.vc_loi), vd.vc_tt_id, vd.tao_luc, vd.vc_luc, vd.vc_du_kien) canh from vh_vd vd where vd.ma_dh is null and vd.tao_luc > now() - interval '90 days') y
      where y.canh is not null and vh__co_bp('kt', 'ql')) t(z)), '[]'));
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
  select * into o from kiot_orders where code = d.ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  v_huy := coalesce(o.status = 4, false) or exists (select 1 from vh_kiot_chuyen where ma = d.ma_dh and tt = 4 and d.loai = 'nb');
  return jsonb_build_object('tvc', case when vh__pt(d.ct) is not null then jsonb_build_object('pt', vh__pt(d.ct), 'phan_cong', vh__tvc_duoc('phan_cong', d, coalesce(o.branch_name, '')) is null, 'gui', vh__tvc_duoc('gui', d, coalesce(o.branch_name, '')) is null, 'giao', vh__tvc_duoc('giao', d, coalesce(o.branch_name, '')) is null) end, 'vt', current_setting('vh.vt', true), 'bp', string_to_array(current_setting('vh.bp', true), ','),
    'duoc', case when vh__tb_toi() is not null and not d.mau then (select jsonb_agg(vh__chan(vh__tb_toi(), d, case when d.loai = 'nb' then '{kho}'::text[] else vh__bp_buoc(x) end, x, o.branch_name, o.sold_by_name) is null order by i) from unnest(array['yc', 'nhan', 'dc', 'dc_xong', 'dong', 'dat_vc', 'ban_giao', 'nhan_hang']) with ordinality z(x, i)) end,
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
  with ko as materialized (select distinct on (code) code, status, branch_name, sold_by_name, customer_name, customer_code, giao_khu_vuc, giao_dia_chi, modified_date from kiot_orders where kiot_da_xoa is null order by code, modified_date desc nulls last),   -- kiot_orders (app MKT) không có chỉ mục theo mã đơn: đọc 1 lần rồi ghép
  a as materialized (
    select d.ma_dh, (d.len_luc at time zone 'Asia/Ho_Chi_Minh')::date ngay, d.len_luc, d.mau, d.loai, d.ghi_chu, d.ct #>> '{yc,noi_dong}' noi_dong, d.ct #>> '{yc,ngay_can}' ngay_can, d.buoc_luc,
      coalesce(o.branch_name, d.ct #>> '{nb,tu}') cs, coalesce(o.sold_by_name, d.len_boi) nv, case when d.loai = 'nb' then 'Điều chuyển → ' || coalesce(d.ct #>> '{nb,den}', '?') else o.customer_name end khach,
      o.giao_khu_vuc, o.giao_dia_chi, o.customer_code, vh__gan_toi(d, vh__tinh(d, coalesce(o.status = 4 or kc.tt = 4, false), coalesce(o.sold_by_name, d.len_boi), c), coalesce(o.branch_name, ''), o.sold_by_name) t
    from vh_don d
    left join ko o on o.code = d.ma_dh
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh
    where d.mau or (case when q is null then (d.len_luc at time zone 'Asia/Ho_Chi_Minh')::date between l_tu and l_den
        or d.buoc not in ('khach_nhan', 'hoan') or d.van_de is not null or exists (select 1 from vh_canh_so s where s.ma_dh = d.ma_dh and s.dong_luc is null)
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
    if d.van_de is null then nhan := array(select x from unnest(nhan) x where string_to_array(vh__bp_nick(x), ',') && array[coalesce(nullif(bp, ''), 'kho'), 'ql']); end if;
    if nhan = '{}' then nhan := vh__tb_bp(coalesce(nullif(bp, ''), 'kho'), case when bp in ('kd', 'kt') then dv else dk end, nut in ('Bàn giao', 'Giao tiếp', 'Xuất phát', 'Kết quả', 'Gửi nhà xe'));
      if nut = 'Đặt xe' then nhan := nhan || vh__tb_ql(dk); end if; end if;   -- bước 06: Quản lý kho hoặc Kế toán (anh 28/12)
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
  if b in ('huy', 'khach_nhan') then update vh_tb set xong_luc = now() where ma_dh = p_ma and xong_luc is null and canh_id is null; end if;
  if d.van_de is null then update vh_tb set xong_luc = now() where ma_dh = p_ma and xong_luc is null and loai = 'qua' and canh_id is null; end if;

  update vh_tb_moc set lan = m.lan, viec = k, viec_luc = coalesce(m.viec_luc, now()), nguoi = ng, sap = m.sap, vd_qua = m.vd_qua, canh = m.canh, sua_luc = now() where ma_dh = p_ma;
  return n;
end $function$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure s from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('vh__cs_don', 'vh__nguoi_viec', 'vh__chan', 'vh__chan_vd', 'vh__chan_canh', 'vh__can', 'vh__khoa_buoc', 'vh__gan_toi') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.s); end loop; end $$;
