-- CỬA HÀNG TỰ ĐÓNG + TỰ VẬN CHUYỂN (thông báo của Ban Giám đốc, anh Hải giao 24/12/2026). Monsieur Claude. Chạy SAU pa3-1/2/3, chạy lại được.
-- ct.yc.pt: 'nhaxe' = cửa hàng chở ra nhà xe / chành xe (01 → 05 → 06–07 → 08) · 'giao' = cửa hàng giao thẳng cho khách (01 → 05–06 → 07 → 08) · 'hang' / trống = qua hãng như cũ.
-- Giữ nguyên 8 bước của đơn: 1 lần bấm gộp vẫn ghi đủ từng bước vào vh_buoc + buoc_luc. Không thêm bảng, không tạo đơn / hoá đơn / phiếu xuất nào.
-- CÔNG TẮC vh_cau_hinh.tu_vc.bat: đang TẮT = chỉ Quản trị chọn được phương thức mới (trình Ban Giám đốc duyệt rồi mới bật cho cửa hàng).
-- Tiền thu của khách: ct.thu (người giao khai) + vh_van_don.cod / cod_thu → Kế toán đối soát ở khung vận đơn như COD. con_no = khách còn phải trả.

create or replace function vh__pt(c jsonb) returns text language sql immutable set search_path to 'public' as $$
  select case when c #>> '{yc,noi_dong}' = 'cua_hang' and c #>> '{yc,pt}' in ('nhaxe', 'giao') then c #>> '{yc,pt}' end $$;
create or replace function vh__tvc_mo() returns boolean language sql stable security definer set search_path to 'public' as $$
  select vh__qt() or coalesce((select v ->> 'bat' = 'true' from vh_cau_hinh where k = 'tu_vc'), false) $$;
-- Xem / bật tắt công tắc (chỉ Quản trị đổi).
create or replace function vh_tvc(p_ma text, p_bat boolean default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_bat is not null then
    if not vh__qt() then return jsonb_build_object('loi', 'Chỉ Quản trị bật / tắt được'); end if;
    insert into vh_cau_hinh (k, v, sua_luc, sua_boi) values ('tu_vc', jsonb_build_object('bat', p_bat), now(), vh__ten())
    on conflict (k) do update set v = excluded.v, sua_luc = now(), sua_boi = excluded.sua_boi;
  end if;
  return jsonb_build_object('mo', vh__tvc_mo(), 'bat', coalesce((select x.v ->> 'bat' = 'true' from vh_cau_hinh x where k = 'tu_vc'), false), 'qt', vh__qt());
end $$;

-- Kiểm phương thức mỗi khi ghi ct (đề xuất đơn, sửa yêu cầu xuất…).
create or replace function vh__tvc_truoc() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare cu text; moi text; r text;
begin
  if jsonb_typeof(new.ct -> 'yc') is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then cu := vh__pt(old.ct); end if;
  -- máy còn bản web cũ gửi yêu cầu xuất thiếu ô phương thức → giữ phương thức đang có
  if tg_op = 'UPDATE' and new.ct #>> '{yc,noi_dong}' = 'cua_hang' and old.ct #> '{yc,pt}' is not null and not (new.ct -> 'yc') ? 'pt' then new.ct := jsonb_set(new.ct, '{yc,pt}', old.ct #> '{yc,pt}'); end if;
  if new.ct #>> '{yc,noi_dong}' is distinct from 'cua_hang' then new.ct := new.ct #- '{yc,pt}'; end if;
  r := new.ct #>> '{yc,pt}'; if r is not null and r not in ('hang', 'nhaxe', 'giao') then raise exception 'Phương thức vận chuyển không hợp lệ'; end if;
  moi := vh__pt(new.ct);
  if moi is distinct from cu then
    if moi is not null and not vh__tvc_mo() then raise exception 'Luồng cửa hàng tự vận chuyển chưa mở — đang chờ Ban Giám đốc duyệt'; end if;
    if tg_op = 'UPDATE' and old.buoc not in ('cho_dong', 'da_nhan', 'dieu_chuyen', 'da_dieu_chuyen', 'da_dong') then
      raise exception 'Đơn % đã đặt vận chuyển — muốn đổi phương thức thì Quản lý đưa đơn về bước 01 trước', new.ma_dh; end if;
  end if;
  if moi is not null then new.ct := jsonb_set(new.ct, '{yc,hang}', to_jsonb(case moi when 'nhaxe' then 'nhaxe' else 'tugiao' end)); end if;
  return new;
end $$;
drop trigger if exists vh_tvc_truoc on vh_don; create trigger vh_tvc_truoc before insert or update of ct on vh_don for each row execute function vh__tvc_truoc();

-- Quyền: null = được làm, có chữ = lý do không được. Quản lý / Quản trị làm được hết.
--   phan_cong (05–06): nhân viên cửa hàng của đúng cơ sở, không phải nhân viên giao vận · gui (06–07): nhân viên của cơ sở, kể cả giao vận · giao (07, 08): đúng người được phân công.
create or replace function vh__tvc_duoc(p_viec text, d vh_don, p_cs text) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare t text := vh__ten(); n vh_nhan_su; ng text := nullif(d.ct #>> '{dat_vc,nguoi_giao}', '');
begin
  if vh__co_bp('ql') then return null; end if;
  if t is null then return 'Cần đăng nhập tài khoản riêng'; end if;
  if p_viec = 'giao' then return case when ng is null then 'Đơn chưa phân công người giao' when ng is distinct from t then 'Đơn này phân công cho ' || ng || ' — chỉ người đó hoặc Quản lý xác nhận được' end; end if;
  if not vh__co_bp('kho') then return 'Việc này của nhân viên cửa hàng'; end if;
  select * into n from vh_nhan_su where ten = t and dang_lam limit 1;
  if n.don_vi ~* 'Chánh Tâm' and p_cs !~* 'Chánh Tâm' or n.don_vi ~* 'Hiền Th' and p_cs !~* 'Hiền Th' or n.don_vi ~* 'Shidai' and p_cs !~* 'Shidai' then return 'Đơn của ' || coalesce(nullif(p_cs, ''), 'cơ sở khác') || ' — nhân viên ' || n.don_vi || ' không làm được'; end if;
  if p_viec = 'phan_cong' and n.chuc_danh ~* 'giao vận' then return 'Chuẩn bị hàng và phân công là việc của nhân viên cửa hàng'; end if;
  return null;
end $$;

create or replace function vh__cap_nb(p_cu text) returns text language plpgsql security definer set search_path to 'public' as $$
declare i int := 1; m text;
begin
  if p_cu like 'NB%' then return p_cu; end if;
  perform pg_advisory_xact_lock(hashtext('vh_nb'));
  loop m := 'NB' || to_char(now() at time zone 'Asia/Ho_Chi_Minh', 'DDMM') || lpad(i::text, 2, '0'); exit when not exists (select 1 from vh_van_don where ma_van_don = m); i := i + 1; end loop;
  return m;
end $$;
create or replace function vh__tvc_log(d vh_don, p_buoc text, p_gc text, p_ct jsonb, p_ten text, p_id text) returns void language sql security definer set search_path to 'public' as $$
  insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, ct, luc) values (d.ma_dh, p_buoc, d.hang_vc, d.ma_van_don, nullif(p_gc, ''), p_ten, p_id, p_ct, clock_timestamp()) $$;
-- Số tiền trong biểu mẫu: trống = null, chữ / số âm = lỗi.
create or replace function vh__tvc_tien(p text, p_nhan text) returns numeric language plpgsql immutable set search_path to 'public' as $$
begin if coalesce(trim(p), '') = '' then return null; end if; if trim(p) !~ '^\d{1,12}$' then raise exception '% không hợp lệ', p_nhan; end if; return trim(p)::numeric; end $$;

-- 4 việc ghi: gui_nhaxe (06–07) · phan_cong (05–06) · xuat_phat (07) · ket_qua (08).
create or replace function vh_tvc_viec(p_ma text, p_viec text, p_dl jsonb) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_ten text; v_id text; d vh_don; o kiot_orders; v_pt text; v_ma text := upper(trim(coalesce(p_dl ->> 'ma_dh', ''))); loi text; m text; c jsonb; x jsonb; v_so int[]; n int; nk int;
  v_cuoc numeric; v_cod numeric; v_thu numeric; v_con numeric; v_chiu text; a text; kq text; kieu text; v_hen timestamptz; v_xl text; gc text; v_cu jsonb;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được'); end if;
  if length(coalesce(p_dl::text, '')) > 6000 then raise exception 'Nội dung quá dài'; end if;
  v_ten := vh__ten(); v_id := nullif(current_setting('vh.id', true), ''); if v_ten is null then raise exception 'Cần đăng nhập tài khoản riêng'; end if;
  perform set_config('vh.tay', '1', true);
  select * into d from vh_don where ma_dh = v_ma for update; if d.ma_dh is null then raise exception 'Không thấy đơn %', v_ma; end if;
  if d.mau then raise exception 'Đơn mẫu — không sửa được'; end if;
  select * into o from kiot_orders where code = v_ma and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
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
    if v_chiu = 'shop' and v_cuoc is null then raise exception 'Shop chịu cước — nhập số tiền cước'; end if;
    if coalesce(trim(p_dl ->> 'sdt_xe'), '') = '' and coalesce(trim(p_dl ->> 'bien_so'), '') = '' then raise exception 'Nhập số điện thoại nhà xe / tài xế hoặc biển số xe'; end if;
    if coalesce(trim(p_dl ->> 'sdt_xe'), '') <> '' and p_dl ->> 'sdt_xe' !~ '^[0-9 +.()-]{8,20}$' then raise exception 'Số điện thoại nhà xe không hợp lệ'; end if;
    m := upper(nullif(trim(p_dl ->> 'ma_van_don'), ''));
    if m is not null and m !~ '^[A-Z0-9][A-Z0-9._/-]{3,39}$' then raise exception 'Mã vận đơn không hợp lệ'; end if;
    m := coalesce(m, vh__cap_nb(d.ma_van_don));
    if exists (select 1 from vh_van_don where ma_van_don = m and ma_dh <> v_ma) then raise exception 'Mã vận đơn % đã thuộc đơn khác', m; end if;
    v_so := case when jsonb_typeof(p_dl -> 'so') = 'array' then array(select jsonb_array_elements_text(p_dl -> 'so')::int) end;
    if v_so = '{}' then raise exception 'Chọn kiện bàn giao'; end if;
    x := jsonb_strip_nulls(jsonb_build_object('nha_xe', left(nullif(trim(p_dl ->> 'nha_xe'), ''), 100), 'sdt_xe', nullif(trim(p_dl ->> 'sdt_xe'), ''), 'bien_so', upper(left(nullif(trim(p_dl ->> 'bien_so'), ''), 20)),
           'cuoc', v_cuoc, 'tra_cuoc', v_chiu, 'chiu_phi', v_chiu, 'cod', v_cod, 'ghi_giao', left(nullif(trim(p_dl ->> 'ghi_giao'), ''), 300)));
    gc := concat_ws(' · ', x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe');
    update vh_don set buoc = 'da_dat_vc', hang_vc = 'nhaxe', ma_van_don = m, ct = ct || jsonb_build_object('dat_vc', x), cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
    update vh_van_don set cuoc_dat = v_cuoc, tra_hang = v_chiu, chiu_phi = v_chiu, cod = v_cod, sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    perform vh__tvc_log(d, 'da_dat_vc', gc, jsonb_build_object('dat_vc', x), v_ten, v_id);
    update vh_don set buoc = 'da_gui', cap_nhat_luc = now() where ma_dh = v_ma;
    n := vh__giao(v_ma, v_so, v_ten, coalesce(x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe'), v_ten, v_id); if n = 0 then raise exception 'Các kiện này đã bàn giao rồi — tải lại phiếu'; end if;
    select * into d from vh_don where ma_dh = v_ma;
    c := jsonb_build_object('nguoi', v_ten, 'xac_nhan', coalesce(x ->> 'nha_xe', x ->> 'bien_so', x ->> 'sdt_xe'), 'kien', d.kien_giao);
    update vh_don set ct = ct || jsonb_build_object('ban_giao', c) where ma_dh = v_ma returning * into d;
    perform vh__tvc_log(d, 'da_gui', 'Gửi nhà xe ' || case when nk > 0 then n || ' kiện, tổng ' || d.kien_giao || '/' || nk else '' end, jsonb_build_object('ban_giao', c), v_ten, v_id);

  elsif p_viec = 'phan_cong' then
    if d.buoc = 'dieu_chuyen' or (d.buoc = 'da_nhan' and d.ct #>> '{nhan,dieu_chuyen}' = 'true') then raise exception 'Đơn đang chờ hàng điều chuyển về'; end if;
    if d.buoc not in ('cho_dong', 'da_nhan', 'da_dieu_chuyen', 'da_dong', 'da_dat_vc') then raise exception 'Đơn đã xuất phát — không đổi phân công được nữa'; end if;
    if coalesce(p_dl ->> 'so_kien', '') !~ '^\d{1,3}$' or (p_dl ->> 'so_kien')::int < 1 then raise exception 'Nhập số kiện hàng (1–999)'; end if;
    n := (p_dl ->> 'so_kien')::int; a := nullif(trim(p_dl ->> 'nguoi_giao'), ''); if a is null then raise exception 'Chọn nhân viên đi giao'; end if;
    if not exists (select 1 from vh_nhan_su where ten = a and dang_lam) then raise exception '% không có trong danh sách nhân sự đang làm', a; end if;
    v_hen := vh__gio(p_dl ->> 'hen_giao'); if v_hen is null then raise exception 'Nhập ngày giờ hẹn giao'; end if;
    v_cod := coalesce(vh__tvc_tien(p_dl ->> 'can_thu', 'Số tiền cần thu'), vh__so(d.ct #>> '{yc,cod}'), 0);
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
    if kq <> 'khong' and v_con > 0 then
      kieu := p_dl ->> 'thu_kieu'; if kieu is null or kieu not in ('truoc', 'tien_mat', 'ck', 'hen_ck') then raise exception 'Chọn khách thanh toán thế nào'; end if;
      v_thu := case when kieu in ('tien_mat', 'ck') then vh__tvc_tien(p_dl ->> 'thuc_thu', 'Số tiền thực thu') else 0 end;
      if v_thu is null or (kieu in ('tien_mat', 'ck') and v_thu = 0) then raise exception 'Nhập số tiền thực thu'; end if;
      if v_thu > v_con then raise exception 'Số thực thu lớn hơn số còn phải thu (%)', vh__tien(v_con); end if;
      v_con := case when kieu = 'truoc' then 0 else v_con - v_thu end;
      x := jsonb_strip_nulls(jsonb_build_object('kieu', kieu, 'can_thu', v_cod, 'lan', v_thu, 'tien_mat', coalesce(vh__so(v_cu ->> 'tien_mat'), 0) + case when kieu = 'tien_mat' then v_thu else 0 end,
        'ck', coalesce(vh__so(v_cu ->> 'ck'), 0) + case when kieu = 'ck' then v_thu else 0 end, 'thuc_thu', coalesce(vh__so(v_cu ->> 'thuc_thu'), 0) + v_thu, 'con', v_con,
        'hen_ck', case when v_con > 0 then vh__ngay(p_dl ->> 'hen_ck') end, 'nguoi', v_ten, 'luc', now()));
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
      case x ->> 'kieu' when 'truoc' then 'đã thanh toán trước' when 'tien_mat' then 'thu tiền mặt ' || vh__tien(v_thu) when 'ck' then 'khách báo chuyển khoản ' || vh__tien(v_thu) when 'hen_ck' then 'khách hẹn chuyển khoản' end, case when x is not null and v_con > 0 then 'còn phải thu ' || vh__tien(v_con) end);
    if kq = 'du' then
      update vh_don set buoc = 'khach_nhan', ct = ct || jsonb_strip_nulls(jsonb_build_object('nhan_hang', c || '{"tinh_trang":"du"}', 'thu', x)), van_de = case when van_de ->> 'tvc' = '1' then null else van_de end, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
      perform vh__tvc_log(d, 'khach_nhan', gc, jsonb_strip_nulls(jsonb_build_object('nhan_hang', c, 'thu', x)), v_ten, v_id);
    else
      select coalesce((select ten from vh_nhan_su where ten = o.sold_by_name and dang_lam limit 1), d.ct #>> '{dat_vc,nguoi_giao}') into v_xl;
      update vh_don set ct = jsonb_set(ct || jsonb_strip_nulls(jsonb_build_object('nhan_hang', c, 'thu', x)), '{dat_vc,hen_giao}', case when v_hen is not null then p_dl -> 'hen_lai' else coalesce(ct #> '{dat_vc,hen_giao}', '""') end),
        van_de = jsonb_strip_nulls(jsonb_build_object('tvc', '1', 'nd', case kq when 'khong' then 'Không giao được: ' else 'Giao một phần: ' end || a, 'so_lieu', case when nk > 0 then 'Khách nhận ' || d.kien_nhan || '/' || nk || ' kiện' end, 'nguoi_xl', v_xl, 'hen', case when v_hen is not null then p_dl ->> 'hen_lai' end, 'nguoi', v_ten, 'luc', now())),
        cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = v_ma returning * into d;
      perform vh__tvc_log(d, 'van_de', gc, jsonb_strip_nulls(jsonb_build_object('nhan_hang', c, 'thu', x)), v_ten, v_id);
    end if;
  else raise exception 'Việc không hợp lệ'; end if;
  perform vh__canh_ghi(v_ma);
  return jsonb_build_object('ok', true, 'buoc', d.buoc, 'ma_van_don', d.ma_van_don);
end $$;

-- Lịch Giao vận nội bộ (mục 4). Trạng thái: chua_pc xám · cho vàng · dang xanh dương · gui_xe xanh lá · nhan tím · loi đỏ (quá hạn / phát sinh).
-- Đơn gửi nhà xe: xong nhiệm vụ giao vận khi đã bàn giao đủ kiện; đơn chính vẫn chờ Kinh doanh ở bước 08.
create or replace function vh_tvc_lich(p_ma text, p_tu date, p_den date, p_cs text default '', p_tim text default '', p_loai text default '') returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); r jsonb; q text := nullif(replace(replace(trim(coalesce(p_tim, '')), '%', ''), '_', '\_'), '');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if p_den < p_tu or p_den - p_tu > 62 then raise exception 'Khoảng ngày tối đa 62 ngày'; end if;
  with ko as materialized (select distinct on (code) code, status, branch_name, sold_by_name, customer_name, giao_khu_vuc, giao_dia_chi from kiot_orders where kiot_da_xoa is null order by code, modified_date desc nulls last),
  a as (select d.*, vh__pt(d.ct) pt, o.branch_name cs, o.sold_by_name sale, o.customer_name khach, o.giao_khu_vuc kv, coalesce(d.ct #>> '{dat_vc,dia_chi}', o.giao_dia_chi) dc,
      case when d.hang_vc = 'nhaxe' or (vh__pt(d.ct) = 'nhaxe') then 'nhaxe' else 'giao' end lv, vh__gio(d.ct #>> '{dat_vc,hen_giao}') hen,
      coalesce(nullif(d.ct #>> '{dat_vc,nguoi_giao}', ''), nullif(d.ct #>> '{ban_giao,nguoi}', '')) ng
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
end $$;

-- Báo cáo cuối ngày: khối "Cửa hàng tự vận chuyển", theo ngày thực hiện + theo cơ sở.
create or replace function vh__tvc_bc(t1 timestamptz, t2 timestamptz, p_cs text) returns jsonb language sql stable security definer set search_path to 'public' as $$
  with k as (select d.*, coalesce((select o.branch_name from kiot_orders o where o.code = d.ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1), 'Chưa rõ cơ sở') cs, vh__pt(d.ct) pt from vh_don d where not d.mau and vh__pt(d.ct) is not null),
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
    from (select distinct cs from y) c) z $$;

-- ── Vá các hàm đang chạy (đọc bản trên máy chủ, thay đúng đoạn; không thấy đoạn cần thay thì DỪNG, không ghi nửa chừng) ──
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
  perform pg_temp.va('vh_len_don(text,text,text,text,date,jsonb)', $q$'ghi_chu', 'pt')$q$, array[[$q$'ngay_xuat', 'ngay_can', 'ghi_chu')$q$, $q$'ngay_xuat', 'ngay_can', 'ghi_chu', 'pt')$q$],
    [$q$case v_noi when 'cua_hang' then 'Cửa hàng tự đóng' else 'Kho đóng' end$q$, $q$case v_noi when 'cua_hang' then 'Cửa hàng tự đóng' || case v_yc ->> 'pt' when 'nhaxe' then ' · gửi nhà xe / chành xe' when 'giao' then ' · giao trực tiếp cho khách' else '' end else 'Kho đóng' end$q$]]);
  perform pg_temp.va('vh_cap_nhat(text,text,jsonb)', 'vh__pt(o.ct)', array[[$q$if o.mau then raise exception 'Đơn % là ĐƠN MẪU — không sửa được', v_ma; end if;$q$,
    $q$if o.mau then raise exception 'Đơn % là ĐƠN MẪU — không sửa được', v_ma; end if;
    -- cửa hàng tự vận chuyển: các bước gộp ghi qua vh_tvc_viec (đủ kiện, tiền, người, ảnh), không đi lối này
    if vh__pt(o.ct) is not null and ((v_buoc <> o.buoc and (v_buoc in ('da_dat_vc', 'da_gui', 'dang_giao', 'da_giao') or (vh__pt(o.ct) = 'giao' and v_buoc in ('da_dong', 'khach_nhan'))))
       or coalesce(v_ct ?| array['dat_vc', 'ban_giao'], false) or (vh__pt(o.ct) = 'giao' and coalesce(v_ct ? 'nhan_hang', false)) or e ? 'hang_vc' or e ? 'ma_van_don') then
      raise exception 'Đơn % do cửa hàng tự vận chuyển — tải lại trang (F5) để dùng biểu mẫu mới', v_ma; end if;$q$]]);
  perform pg_temp.va('vh__quyen_tep(text,text,text)', 'vh__pt(ct)', array[[$q$if not bp && (can$q$, $q$if p_gd = 'nhan' and (select vh__pt(ct) from vh_don where ma_dh = p_ma_dh) = 'giao' then can := can || '{kho}'; end if;
  if not bp && (can$q$]]);
  perform pg_temp.va('vh__vdon(text)', 'con_no', array[[$q$when w.cod_thu is not null or v.vc_tt_id = 4$q$, $q$when w.cod_thu < s.cod then 'con_no' when w.cod_thu is not null or v.vc_tt_id = 4$q$]]);
  perform pg_temp.va('vh_don_them(text,text)', 'vh__tvc_duoc', array[[$q$return jsonb_build_object('vt', current_setting('vh.vt', true),$q$, $q$return jsonb_build_object('tvc', case when vh__pt(d.ct) is not null then jsonb_build_object('pt', vh__pt(d.ct), 'phan_cong', vh__tvc_duoc('phan_cong', d, coalesce(o.branch_name, '')) is null, 'gui', vh__tvc_duoc('gui', d, coalesce(o.branch_name, '')) is null, 'giao', vh__tvc_duoc('giao', d, coalesce(o.branch_name, '')) is null) end, 'vt', current_setting('vh.vt', true),$q$]]);
  perform pg_temp.va('vh_bc(text,jsonb)', 'vh__tvc_bc', array[
    [$q$'cho_ds', (select sum(cod) from vd where vd.cs = x.cs and hieu_luc and cod_tt = 'cho_ds')$q$, $q$'cho_ds', (select sum(case cod_tt when 'con_no' then (vd.w).cod_thu else cod end) from vd where vd.cs = x.cs and hieu_luc and cod_tt in ('cho_ds', 'con_no'))$q$],
    [$q$sum(cod) filter (where hieu_luc and cod_tt = 'chua_thu') cod_chua, sum(cod) filter (where hieu_luc and cod_tt = 'cho_ds') cod_cho$q$,
     $q$sum(case cod_tt when 'con_no' then cod - (vd.w).cod_thu else cod end) filter (where hieu_luc and cod_tt in ('chua_thu', 'con_no')) cod_chua, sum(case cod_tt when 'con_no' then (vd.w).cod_thu else cod end) filter (where hieu_luc and cod_tt in ('cho_ds', 'con_no')) cod_cho$q$],
    [$q$from vd where hieu_luc and cod_tt in ('cho_ds', 'lech')), '[]')$q$, $q$from vd where hieu_luc and cod_tt in ('cho_ds', 'lech', 'con_no')), '[]')$q$],
    [$q$'cod', cod, 'tt', cod_tt,$q$, $q$'cod', cod, 'thu', (vd.w).cod_thu, 'tt', cod_tt,$q$],
    [$q$'hien_tai', hien_tai,$q$, $q$'hien_tai', hien_tai, 'tvc', vh__tvc_bc(t1, t2, l_cs),$q$]]);
  perform pg_temp.va('vh__tinh(vh_don,boolean,text,jsonb)', 'vh__pt(d.ct)', array[
    [$q$ht text; ht_noi text; ht_luc timestamptz; ht_lo boolean;$q$, $q$ht text; ht_noi text; ht_luc timestamptz; ht_lo boolean; pt text := vh__pt(d.ct); pt_giao text := nullif(d.ct #>> '{dat_vc,nguoi_giao}', '');$q$],
    [$q$when b = 'cho_dong' and ch then viec := 'Đóng hàng tại cửa hàng';$q$, $q$when pt = 'giao' and (b in ('cho_dong', 'da_dieu_chuyen', 'da_dong') or (bv = 'da_nhan' and not v_can_dc)) then viec := 'Chuẩn bị hàng, phân công giao'; bp := 'kho'; v_han := h_dong; nut := 'Chuẩn bị';
    when pt = 'giao' and b = 'da_dat_vc' then viec := 'Xác nhận xuất phát'; bp := 'kho'; ng := pt_giao; v_han := h_lay; nut := 'Xuất phát';
    when pt = 'giao' and vh__nhom7(b) then viec := 'Xác nhận kết quả giao hàng'; bp := 'kho'; ng := pt_giao; v_han := h_giao; nut := 'Kết quả';
    when pt = 'nhaxe' and b in ('da_dong', 'da_dat_vc') then viec := 'Gửi nhà xe / chành xe'; bp := 'kho'; v_han := h_dat; nut := 'Gửi nhà xe';
    when b = 'cho_dong' and ch then viec := 'Đóng hàng tại cửa hàng';$q$],
    [$q$'ma', 'chua_dat_xe', 'muc', 'cam', 'bp', 'kt', 'nguoi', pt_kt,$q$, $q$'ma', 'chua_dat_xe', 'muc', 'cam', 'bp', case when pt is null then 'kt' else 'kho' end, 'nguoi', case when pt is null then pt_kt else pt_kho end,$q$],
    [$q$if (b = 'da_dat_vc' or (vh__nhom7(b) and not du)) and not nb and h_lay2 < now_ then$q$, $q$if pt = 'giao' and b = 'da_dat_vc' and h_lay + make_interval(mins => (c ->> 'qua_hen')::int) < now_ then cs := cs || jsonb_build_object('ma', 'qua_hen', 'muc', 'do', 'bp', 'kho', 'nguoi', pt_giao, 'han', h_lay, 'nd', 'Chưa xuất phát'); end if;
    if pt is null and (b = 'da_dat_vc' or (vh__nhom7(b) and not du)) and not nb and h_lay2 < now_ then$q$],
    [$q$'ma', 'qua_hen', 'muc', 'do', 'bp', 'kt', 'nguoi', pt_kt, 'han', h_giao)$q$, $q$'ma', 'qua_hen', 'muc', 'do', 'bp', case when pt = 'giao' then 'kho' else 'kt' end, 'nguoi', case when pt = 'giao' then pt_giao else pt_kt end, 'han', h_giao)$q$],
    [$q$jsonb_strip_nulls(jsonb_build_object('b', bv,$q$, $q$jsonb_strip_nulls(jsonb_build_object('pt', pt, 'b', bv,$q$]]);
end $do$;

revoke all on function vh__pt(jsonb), vh__tvc_mo(), vh__tvc_truoc(), vh__tvc_duoc(text, vh_don, text), vh__cap_nb(text), vh__tvc_log(vh_don, text, text, jsonb, text, text), vh__tvc_tien(text, text), vh__tvc_bc(timestamptz, timestamptz, text) from public, anon, authenticated;
revoke all on function vh_tvc(text, boolean), vh_tvc_viec(text, text, jsonb), vh_tvc_lich(text, date, date, text, text, text) from public;
grant execute on function vh_tvc(text, boolean), vh_tvc_viec(text, text, jsonb), vh_tvc_lich(text, date, date, text, text, text) to anon, authenticated;
notify pgrst, 'reload schema';
