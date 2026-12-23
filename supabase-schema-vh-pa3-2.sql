-- PHƯƠNG ÁN 3 — phần 2/3: tính cho bảng 13 cột (việc tiếp theo, cảnh báo, cước, COD, thanh ngày) + ghi có kiểm quyền. Chạy SAU pa3-1. Monsieur Claude 23/12/2026.

-- Từng vận đơn của đơn: số lấy tay trước, không có thì lấy số hãng báo (vh_vd.nt).
create or replace function vh__vdon(p_ma_dh text) returns table (ma_van_don text, hang_vc text, hieu_luc boolean, kien int[], da_giao_kho int, tt_id int, tt text, tt_luc timestamptz, du_kien timestamptz, noi text,
  cuoc_dat numeric, cuoc_tt numeric, cuoc_lech numeric, tra_hang text, chiu_phi text, cod numeric, cod_tt text, cod_lech numeric, kg numeric, kien_hang int, w vh_van_don, hang_cod jsonb)
language plpgsql stable security definer set search_path to 'public' as $$   -- plpgsql để giữ kế hoạch truy vấn trong phiên (nhanh hơn ~5 lần)
#variable_conflict use_column
begin return query
  select w.ma_van_don, w.hang_vc, w.hieu_luc, k.ds, k.g, v.vc_tt_id, v.vc_tt, v.vc_luc, v.vc_du_kien, l.noi, w.cuoc_dat, s.tt,
    case when w.cuoc_dat is not null and s.tt is not null and s.tt <> w.cuoc_dat and w.cuoc_kq_cho is distinct from s.tt - w.cuoc_dat then s.tt - w.cuoc_dat end,
    coalesce(w.tra_hang, s.tra), coalesce(w.chiu_phi, w.tra_hang, s.tra), s.cod,
    case when s.lech is not null then 'lech' when s.cod is null then null when s.cod = 0 then 'khong' when w.cod_doi_luc is not null then 'da_ds'
         when v.vc_tt_id in (9, 10, 16) then 'hoan' when w.cod_thu is not null or v.vc_tt_id = 4 or d.buoc = 'khach_nhan' then 'cho_ds' else 'chua_thu' end,
    s.lech, vh__so(v.nt ->> 'weight'), v.so_kien, w, jsonb_strip_nulls(jsonb_build_object('cod', vh__so(v.nt ->> 'cod_amt'), 'tra', nullif(v.nt ->> 'payment_status', ''), 'tra_luc', nullif(v.nt ->> 'payment_at', '')))
  from vh_van_don w join vh_don d on d.ma_dh = w.ma_dh
  left join vh_vd v on v.ma_van_don = w.ma_van_don
  left join lateral (select array_agg(k.so order by k.so) ds, count(k.giao_luc)::int g from vh_kien_vd x join vh_kien k using (ma_kien) where x.ma_van_don = w.ma_van_don and x.den_luc is null) k on true
  left join lateral (select coalesce(nullif(e ->> 'noi', ''), nullif(e ->> 'tinh', '')) noi from jsonb_array_elements(coalesce(v.vc_ls, '[]')) e order by e ->> 'luc' desc limit 1) l on true
  cross join lateral (select coalesce(w.cuoc_tt, nullif(vh__so(v.nt ->> 'total_fee') - coalesce(vh__so(v.nt ->> 'cod_fee'), 0), 0)) tt,
     case when v.nt ->> 'pay_method' like 'NN%' then 'khach' when v.nt ->> 'pay_method' like 'NG%' then 'shop' end tra, coalesce(w.cod, vh__so(v.nt ->> 'cod_amt')) cod) s0
  cross join lateral (select s0.tt, s0.tra, s0.cod, (select z from (select case
       when w.cod_doi_luc is not null and w.cod_thu is distinct from s0.cod then w.cod_thu - s0.cod
       when w.cod_doi_luc is not null and w.cod_nhan + coalesce(w.cod_khau_tru, 0) <> w.cod_thu then w.cod_nhan + coalesce(w.cod_khau_tru, 0) - w.cod_thu
       when w.cod_doi_luc is null and w.cod is not null and vh__so(v.nt ->> 'cod_amt') <> w.cod then vh__so(v.nt ->> 'cod_amt') - w.cod end z) q where z is distinct from w.cod_kq_cho) lech) s
  where w.ma_dh = p_ma_dh; end $$;

create or replace function vh__bp_ten(p text) returns text language sql stable security definer set search_path to 'public' as $$
  select coalesce((select case when khoi = 'Kế toán' then 'kt' when don_vi ~* 'sale' then 'kd' else 'kho' end from vh_nhan_su where ten = p order by dang_lam desc limit 1), 'kho') $$;
create or replace function vh__nhom7(b text) returns boolean language sql immutable as $$ select b in ('da_gui', 'dang_giao', 'da_giao') $$;

-- Mọi số tính cho 1 đơn. p_huy = đã huỷ trên Kiot; c = vh__ch().
create or replace function vh__tinh(d vh_don, p_huy boolean, p_sale text, c jsonb) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare b text := case when p_huy then 'huy' else d.buoc end; nb boolean := d.loai = 'nb'; ch boolean := d.ct #>> '{yc,noi_dong}' = 'cua_hang'; n int; cs jsonb := '[]'; v_can_dc boolean;
  pt_kho text; pt_kt text; pt_kd text; du boolean := d.giao_du_luc is not null; v_han timestamptz; h_nhan timestamptz; h_dong timestamptz; h_dat timestamptz; h_lay timestamptz; h_lay2 timestamptz;
  viec text; bp text; nut text; ng text; v_soan boolean; now_ timestamptz := now(); cho_dong boolean; v_gan int; h_giao timestamptz;
  api boolean; cu record; bv text; so int; n_giao int; hang1 text; nhieu_hang boolean := false; w_cuoc numeric; w_dat numeric; w_tt numeric; w_chiu text; w_cod numeric; w_codtt text; w_kg numeric; w_giao_luc timestamptz; w_du_kien timestamptz; w_dang boolean := false;
  ht text; ht_noi text; ht_luc timestamptz; ht_lo boolean;
begin
  bv := case when b in ('dieu_chuyen', 'da_dieu_chuyen') and not vh__xem_dc() then 'da_nhan' else b end;   -- Kinh doanh / mã chung: 03–04 hiện như 02
  n := coalesce(d.so_kien, 0); v_can_dc := coalesce(d.ct #>> '{nhan,dieu_chuyen}', '') = 'true';
  pt_kho := coalesce(nullif(d.ct #>> '{pt,kho}', ''), nullif(d.ct #>> '{nhan,ql}', '')); pt_kt := nullif(d.ct #>> '{pt,kt}', ''); pt_kd := coalesce(nullif(d.ct #>> '{pt,kd}', ''), nullif(p_sale, ''));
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
    when b = 'cho_dong' and ch then viec := 'Đóng hàng tại cửa hàng'; bp := 'kho'; v_han := h_dong; nut := 'Đóng hàng';
    when b = 'cho_dong' then viec := 'Tiếp nhận và phân công'; bp := 'kho'; v_han := h_nhan; nut := 'Tiếp nhận';
    when bv = 'da_nhan' then viec := case when nb then 'Soạn hàng' else 'Soạn hàng hoặc lập phiếu chuyển' end; bp := 'kho'; v_han := h_dong; nut := case when v_can_dc and vh__xem_dc() then 'Lập phiếu' else 'Đóng hàng' end;
    when b = 'dieu_chuyen' then viec := 'Theo dõi hàng về'; bp := 'kho'; v_han := h_dong; nut := 'Hàng về';
    when b = 'da_dieu_chuyen' then viec := 'Kiểm tra và đóng hàng'; bp := 'kho'; v_han := h_dong; nut := 'Đóng hàng';
    when b = 'da_dong' and nb then viec := 'Bàn giao chuyển đi'; bp := 'kho'; nut := 'Bàn giao';
    when b = 'da_dong' then viec := 'Đặt vận chuyển'; bp := 'kt'; v_han := h_dat; nut := 'Đặt xe';
    when b = 'da_dat_vc' then viec := 'Chờ lấy, bàn giao và ký nhận'; bp := 'kho'; v_han := h_lay; nut := 'Bàn giao';
    when vh__nhom7(b) and nb then viec := 'Chờ cơ sở nhận trên Kiot'; bp := 'kho'; nut := 'Xem';
    when vh__nhom7(b) and not du then viec := 'Bàn giao kiện còn lại'; bp := 'kho'; v_han := h_lay; nut := 'Giao tiếp';
    when b = 'da_giao' then viec := 'Xác nhận đủ kiện và tình trạng'; bp := 'kd'; v_han := coalesce(w_giao_luc, vh__gio(d.buoc_luc ->> 'da_giao')) + make_interval(mins => (c ->> 'chua_xac_nhan')::int); nut := 'Xác nhận';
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
    if b = 'da_dong' and not nb and h_dat < now_ then cs := cs || jsonb_build_object('ma', 'chua_dat_xe', 'muc', 'cam', 'bp', 'kt', 'nguoi', pt_kt, 'han', h_dat); end if;
    if (b = 'da_dat_vc' or (vh__nhom7(b) and not du)) and not nb and h_lay2 < now_ then cs := cs || jsonb_build_object('ma', 'xe_chua_lay', 'muc', 'do', 'bp', 'kt', 'nguoi', pt_kt, 'han', h_lay2); end if;
    if not nb and (vh__nhom7(b) or b = 'khach_nhan') then
      if vh__nhom7(b) and b <> 'da_giao' and h_giao + make_interval(mins => (c ->> 'qua_hen')::int) < now_ then cs := cs || jsonb_build_object('ma', 'qua_hen', 'muc', 'do', 'bp', 'kt', 'nguoi', pt_kt, 'han', h_giao); end if;
      if b = 'da_giao' and v_han < now_ then cs := cs || jsonb_build_object('ma', 'chua_xac_nhan', 'muc', 'cam', 'bp', 'kd', 'nguoi', pt_kd, 'han', v_han); end if;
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
  return jsonb_strip_nulls(jsonb_build_object('b', bv, 'viec', viec, 'bp', bp, 'nguoi', ng, 'han', v_han, 'nut', nut, 'canh', cs, 'n', nullif(n, 0), 'giao', d.kien_giao, 'nhan', d.kien_nhan, 'du', du, 'mot_phan', n > 0 and d.kien_giao > 0 and not du,
    'cho_dong', cho_dong, 'cho_giao', b in ('da_dong', 'da_dat_vc') and d.kien_giao = 0, 'soan', v_soan,
    'qua_han', not du and exists (select 1 from jsonb_array_elements(cs) e where e ->> 'ma' in ('chua_tiep_nhan', 'chua_dong', 'chua_dat_xe', 'xe_chua_lay')),
    'kg', w_kg, 'mvd', d.ma_van_don, 'so_vd', so, 'hang', coalesce(d.hang_vc, hang1), 'nhieu_hang', nhieu_hang, 'giao_luc', case when d.kien_giao > 0 or du then (select max(luc) from vh_giao g where g.ma_dh = d.ma_dh and not g.huy) end,
    'hen_lay', case when d.kien_giao = 0 then h_lay end, 'ht', ht, 'ht_noi', ht_noi, 'ht_luc', ht_luc, 'ht_lo', ht_lo, 'cuoc', w_cuoc, 'cuoc_dat', w_dat, 'cuoc_tt', w_tt,
    'chiu', coalesce(w_chiu, nullif(d.ct #>> '{dat_vc,chiu_phi}', ''), nullif(d.ct #>> '{dat_vc,tra_cuoc}', ''), nullif(d.ct #>> '{yc,tra_cuoc}', '')), 'cod', w_cod, 'cod_tt', w_codtt));
end $$;
create or replace function vh__tien(x numeric) returns text language sql immutable as $$ select replace(to_char(round(x), 'FM999,999,999,990'), ',', '.') $$;

-- Sổ cảnh báo: mở dòng khi cảnh báo xuất hiện, đóng khi hết (ghi thời gian trễ). Chạy sau mỗi lần ghi + 5 phút / lần.
create or replace function vh__canh_ghi(p_ma_dh text) returns void language plpgsql security definer set search_path to 'public' as $$
declare d vh_don; cs jsonb; v_huy boolean; v_sale text;
begin
  select * into d from vh_don where ma_dh = p_ma_dh; if d.ma_dh is null or d.mau then return; end if;
  select o.status = 4, o.sold_by_name into v_huy, v_sale from kiot_orders o where o.code = p_ma_dh and o.kiot_da_xoa is null order by o.modified_date desc nulls last limit 1;
  if d.loai = 'nb' then select tt = 4 into v_huy from vh_kiot_chuyen where ma = p_ma_dh; v_sale := d.len_boi; end if;
  if v_huy and d.huy_luc is null then update vh_don set huy_luc = now() where ma_dh = p_ma_dh; elsif not v_huy and d.huy_luc is not null then update vh_don set huy_luc = null where ma_dh = p_ma_dh; end if;
  cs := vh__tinh(d, coalesce(v_huy, false), v_sale, vh__ch()) -> 'canh';
  update vh_canh_so s set dong_luc = now(), tre_phut = greatest(0, extract(epoch from now() - coalesce(s.han, s.mo_luc)) / 60)::int, ket_qua = coalesce(s.ket_qua, 'Đã làm xong việc bị trễ')
  where s.ma_dh = p_ma_dh and s.dong_luc is null and not exists (select 1 from jsonb_array_elements(cs) e where e ->> 'ma' = s.canh and coalesce(e ->> 'khoa', '') = s.khoa);
  insert into vh_canh_so (ma_dh, canh, khoa, muc, bp, nguoi, han, nguyen_nhan)
  select p_ma_dh, e ->> 'ma', coalesce(e ->> 'khoa', ''), e ->> 'muc', e ->> 'bp', e ->> 'nguoi', (e ->> 'han')::timestamptz, e ->> 'nd' from jsonb_array_elements(cs) e
  where not exists (select 1 from vh_canh_so s where s.ma_dh = p_ma_dh and s.canh = e ->> 'ma' and s.khoa = coalesce(e ->> 'khoa', '') and s.dong_luc is null) on conflict do nothing;
end $$;
create or replace function vh__canh_quet() returns int language plpgsql security definer set search_path to 'public' as $$
declare m text; n int := 0;
begin
  for m in select ma_dh from vh_don d where not mau and (buoc not in ('khach_nhan', 'hoan') or van_de is not null or cap_nhat_luc > now() - interval '2 days'
      or exists (select 1 from vh_canh_so s where s.ma_dh = d.ma_dh and s.dong_luc is null) or exists (select 1 from vh_van_don v join vh_vd x using (ma_van_don) where v.ma_dh = d.ma_dh and x.vc_kiem > now() - interval '1 day')) loop
    begin perform vh__canh_ghi(m); n := n + 1; exception when others then raise warning 'vh__canh_quet %: %', m, sqlerrm; end;
  end loop;
  return n;
end $$;

-- ── Bảng 13 cột. p_loc: {tu, den, buoc, tim, cs, nv, hang, loai, giao, ngay, chi, bo, lay} (ngay + chi = bấm chỉ tiêu trên thanh ngày).
create or replace function vh_bang(p_ma text, p_loc jsonb default '{}') returns jsonb language plpgsql security definer set search_path to 'public' as $$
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
      o.giao_khu_vuc, o.giao_dia_chi, o.customer_code, vh__tinh(d, coalesce(o.status = 4 or kc.tt = 4, false), coalesce(o.sold_by_name, d.len_boi), c) t
    from vh_don d
    left join ko o on o.code = d.ma_dh
    left join vh_kiot_chuyen kc on d.loai = 'nb' and kc.ma = d.ma_dh
    where d.mau or (case when q is null then (d.len_luc at time zone 'Asia/Ho_Chi_Minh')::date between l_tu and l_den
        or d.buoc not in ('khach_nhan', 'hoan') or d.van_de is not null or exists (select 1 from vh_canh_so s where s.ma_dh = d.ma_dh and s.dong_luc is null)
      else d.ma_dh ilike '%' || q || '%' or o.customer_name ilike '%' || q || '%' or o.sold_by_name ilike '%' || q || '%' or exists (select 1 from vh_van_don w where w.ma_dh = d.ma_dh and w.ma_van_don ilike '%' || q || '%') end)),
  x0 as (select a.*, vh__che_buoc(t ->> 'b') b, (q is not null or a.ngay between l_tu and l_den) trong, jsonb_array_length(t -> 'canh') > 0 cy from a where not mau and (l_loai = '' or a.loai = l_loai) and (coalesce(p_loc ->> 'giao', '') <> 'true' or coalesce(a.giao_dia_chi, '') <> '')),
  x as (select * from x0 where (l_cs = '' or cs = l_cs) and (l_nv = '' or nv = l_nv) and (l_h = '' or t ->> 'hang' = l_h or exists (select 1 from vh_van_don w where w.ma_dh = x0.ma_dh and w.hieu_luc and w.hang_vc = l_h))),
  y0 as (select * from x where case when l_b = 'chu_y' then cy when not trong then false when l_b = '' then true when l_b = 'bg' then vh__nhom7(b) when l_b = 'van_de' then t #>> '{canh,0,ma}' = 'van_de'
                                    when l_b = 'mot_phan' then t ->> 'mot_phan' = 'true' when l_b like 'cod:%' then t ->> 'cod_tt' = substr(l_b, 5) else b = l_b end),
  y as (select * from y0 where l_ngay is null or (ngay = l_ngay and case l_chi when 'cho_dong' then t ->> 'cho_dong' = 'true' when 'cho_giao' then t ->> 'cho_giao' = 'true' when 'chua_du' then t ->> 'du' = 'false' and b <> 'huy' when 'qua_han' then t ->> 'qua_han' = 'true' when 'du' then t ->> 'du' = 'true' and b <> 'huy' else b <> 'huy' end)),
  p as (select * from (select a.*, vh__che_buoc(t ->> 'b') b, true trong, false cy, 0 k from a where mau and l_bo = 0 and l_ngay is null and l_b <> 'chu_y' union all (select y.*, 1 from y order by len_luc desc, ma_dh desc offset l_bo limit l_lay)) z)
  select jsonb_build_object('vai', v, 'vt', current_setting('vh.vt', true), 'bp', string_to_array(current_setting('vh.bp', true), ','), 'xem_dc', vh__xem_dc(), 'luc', now(),
    'tong', (select count(*) from y), 'chu_y', (select count(*) from x where cy), 'chu_y_ngoai', (select count(*) from x where cy and not trong),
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
end $$;
-- Tỉnh giao: hãng báo → đơn Kiot → địa chỉ khách (đơn không ghi địa chỉ giao).
create or replace function vh__tinh_giao(p_ma_dh text, p_kv text, p_dc text, p_kh text) returns text language sql stable security definer set search_path to 'public' as $$
  select regexp_replace(coalesce((select coalesce(nullif(trim(v.nt ->> 'receiver_province'), ''), nullif(trim(v.tinh_nhan), '')) from vh_van_don w join vh_vd v using (ma_van_don) where w.ma_dh = p_ma_dh and w.hieu_luc order by 1 nulls last limit 1),
    nullif(trim(split_part(coalesce(p_kv, ''), ' - ', 1)), ''), case when coalesce(trim(p_dc), '') = '' then (select nullif(trim(split_part(coalesce(k.location_name, ''), ' - ', 1)), '') from kiot_customers k where k.code = p_kh limit 1) end), '^(Thành phố|Tỉnh|TP\.?) +', '') $$;

-- ── Phần thêm của phiếu chi tiết ──
create or replace function vh_don_them(p_ma text, p_ma_dh text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); d vh_don; o kiot_orders; v_huy boolean; tien boolean := v in ('kho', 'nv');
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  select * into d from vh_don where ma_dh = upper(trim(p_ma_dh)); if d.ma_dh is null then return '{}'; end if;
  select * into o from kiot_orders where code = d.ma_dh and kiot_da_xoa is null order by modified_date desc nulls last limit 1;
  v_huy := coalesce(o.status = 4, false) or exists (select 1 from vh_kiot_chuyen where ma = d.ma_dh and tt = 4 and d.loai = 'nb');
  return jsonb_build_object('vt', current_setting('vh.vt', true), 'bp', string_to_array(current_setting('vh.bp', true), ','),
    't', vh__tinh(d, v_huy, coalesce(o.sold_by_name, d.len_boi), vh__ch()) - case when tien then '{}'::text[] else array['cuoc', 'cuoc_dat', 'cuoc_tt', 'chiu', 'cod', 'cod_tt', 'canh'] end,
    'kien', coalesce((select jsonb_agg(jsonb_build_object('so', k.so, 'ma', k.ma_kien, 'kg', k.kg, 'kt', k.kt, 'giao_luc', k.giao_luc, 'nhan_luc', k.nhan_luc, 'nhan_tt', k.nhan_tt,
        'mvd', (select x.ma_van_don from vh_kien_vd x where x.ma_kien = k.ma_kien and x.den_luc is null),
        'cu', (select jsonb_agg(jsonb_build_object('mvd', x.ma_van_don, 'tu', x.tu_luc, 'den', x.den_luc, 'ly_do', x.ly_do, 'nguoi', x.nguoi) order by x.tu_luc) from vh_kien_vd x where x.ma_kien = k.ma_kien and x.den_luc is not null)) order by k.so) from vh_kien k where k.ma_dh = d.ma_dh), '[]'),
    'vdon', case when tien then coalesce((select jsonb_agg(to_jsonb(x) - 'w' || jsonb_strip_nulls(to_jsonb(x.w) - array['cuoc_tt', 'cuoc_dat', 'cod', 'tra_hang', 'chiu_phi']) || jsonb_build_object('cuoc_tay', (x.w).cuoc_tt) order by x.hieu_luc desc, (x.w).tao_luc) from vh__vdon(d.ma_dh) x), '[]') else '[]' end,
    'giao', coalesce((select jsonb_agg(jsonb_build_object('luc', g.luc, 'so', g.so, 'kien', g.kien, 'nguoi', coalesce(g.nguoi, g.ghi_boi), 'xac_nhan', g.xac_nhan, 'huy', g.huy) order by g.luc) from vh_giao g where g.ma_dh = d.ma_dh), '[]'),
    'canh_cu', coalesce((select jsonb_agg(to_jsonb(s) order by s.dong_luc desc) from (select canh, nguyen_nhan, ket_qua, tre_phut, nguoi, bp, mo_luc, dong_luc, xl_boi from vh_canh_so where ma_dh = d.ma_dh and dong_luc is not null order by dong_luc desc limit 30) s), '[]'),
    'sua', case when v in ('kho', 'nv') then coalesce((select jsonb_agg(z order by z.luc desc) from (select bang, khoa, viec, cu, moi, nguoi, luc from vh_so_sua s where s.ma_dh = d.ma_dh
        and (vh__xem_dc() or coalesce(s.cu::text, '') || coalesce(s.moi::text, '') !~ '(dieu_chuyen|ct\.dc|cho_don|tu_cs)') order by luc desc limit 60) z), '[]') else '[]' end);
end $$;

-- ── Ghi: kiểm quyền từng bước ở máy chủ (mục XI) ──
create or replace function vh__bp_buoc(b text) returns text[] language sql immutable as $$
  select case b when 'cho_dong' then '{kd}' when 'da_nhan' then '{kho}' when 'dieu_chuyen' then '{kho}' when 'da_dieu_chuyen' then '{kho,kt}' when 'da_dong' then '{kho}' when 'da_dat_vc' then '{kt}' when 'da_gui' then '{kho}'
    when 'dang_giao' then '{kho,kt}' when 'da_giao' then '{kho,kt}' when 'khach_nhan' then '{kd}' when 'hoan' then '{kd,kho}'
    when 'yc' then '{kd}' when 'nhan' then '{kho}' when 'dc' then '{kho}' when 'dc_xong' then '{kho,kt}' when 'dong' then '{kho}' when 'dat_vc' then '{kt}' when 'ban_giao' then '{kho}' when 'nhan_hang' then '{kd}'
    when 'gui' then '{kho}' when 'nhan_anh' then '{kd}' else '{kd,kho,kt}' end::text[] $$;
create or replace function vh__can_bp(p text[], p_viec text) returns void language plpgsql stable set search_path to 'public' as $$
begin if not vh__co_bp(variadic p || array['ql']) then raise exception '% là việc của % — tài khoản này không làm được', p_viec, (select string_agg(vh__ten_bp(x), ' / ') from unnest(p) x); end if; end $$;
create or replace function vh__dang_lam(p_ten text) returns void language plpgsql stable security definer set search_path to 'public' as $$
declare t text; begin
  foreach t in array string_to_array(coalesce(p_ten, ''), ',') loop
    if exists (select 1 from vh_nhan_su where ten = trim(t) and not dang_lam) and not exists (select 1 from vh_nhan_su where ten = trim(t) and dang_lam) then raise exception '% đã nghỉ — chọn người đang làm', trim(t); end if;
  end loop; end $$;

CREATE OR REPLACE FUNCTION public.vh_cap_nhat(p_ma text, p_ten text, p_ds jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
declare v text := vh__vai(p_ma); e jsonb; v_ma text; v_buoc text; n int := 0; khong text[] := '{}'; d vh_don; o vh_don; k text; g jsonb; v_so int[]; v_n int;
        v_ten text; v_id text; v_kien int; v_gc text; v_ct jsonb; v_vd jsonb; v_ghi text; v_hang text; v_mvd text; i int;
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
      perform vh__can_bp(case when o.loai = 'nb' then array['kho'] else vh__bp_buoc(v_buoc) end, 'Bước này');
      if not vh__co_bp('ql') and not (case o.buoc when 'cho_dong' then v_buoc = 'da_nhan' or (v_buoc = 'da_dong' and o.ct #>> '{yc,noi_dong}' = 'cua_hang')
          when 'da_nhan' then v_buoc in ('dieu_chuyen', 'da_dong') when 'dieu_chuyen' then v_buoc = 'da_dieu_chuyen' when 'da_dieu_chuyen' then v_buoc = 'da_dong'
          when 'da_dong' then v_buoc = 'da_dat_vc' or (o.loai = 'nb' and v_buoc = 'da_gui') when 'da_dat_vc' then v_buoc = 'da_gui' else true end) then
        raise exception 'Đơn % chưa tới bước này — làm lần lượt theo 8 bước', v_ma; end if;
    end if;
    for k in select jsonb_object_keys(coalesce(v_ct, '{}')) loop perform vh__can_bp(case when o.loai = 'nb' then array['kho'] else vh__bp_buoc(k) end, 'Sửa thông tin bước này'); end loop;
    if e ? 'so_kien' or e ? 'nguoi_kiem' then perform vh__can_bp('{kho}', 'Số kiện, kiểm hàng'); end if;
    if e ? 'hang_vc' or e ? 'ma_van_don' then perform vh__can_bp(case when v_buoc = 'da_gui' and o.ma_van_don is null then '{kho,kt}' else '{kt}' end::text[], 'Hãng và mã vận đơn'); end if;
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
      perform vh__can_bp('{kho}', 'Bàn giao kiện');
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

-- Việc ghi khác của PA3: vận đơn, cước, đối soát COD, xử lý cảnh báo, phân công, chuyển việc tồn, cấu hình, ghi chú + chốt báo cáo.
create or replace function vh_viec(p_ma text, p_ten text, p_viec text, p_dl jsonb) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); v_ten text; w vh_van_don; d vh_don; v_ma text := upper(trim(coalesce(p_dl ->> 'ma_dh', ''))); m text := upper(trim(coalesce(p_dl ->> 'ma_van_don', ''))); v_kien text[]; x record; n int := 0; a text; b text; s vh_canh_so; v_l numeric; v_cu text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v = 'xem' then return jsonb_build_object('loi', 'Mã XEM không cập nhật được'); end if;
  if length(p_dl::text) > 20000 then raise exception 'Nội dung quá dài'; end if;
  v_ten := coalesce(vh__ten(), nullif(left(trim(p_ten), 40), ''), 'Nhân sự'); perform set_config('vh.ten', v_ten, true);
  if m <> '' and p_viec <> 'vd_luu' then select * into w from vh_van_don where ma_van_don = m for update; if w.ma_van_don is null then raise exception 'Không thấy vận đơn %', m; end if; v_ma := w.ma_dh; end if;
  if v_ma <> '' then select * into d from vh_don where ma_dh = v_ma for update; if d.ma_dh is null then raise exception 'Không thấy đơn %', v_ma; end if; if d.mau then raise exception 'Đơn mẫu — không sửa được'; end if; end if;

  if p_viec = 'vd_luu' then   -- thêm / sửa 1 vận đơn của đơn + kiện thuộc vận đơn; thay = mã cũ bị thay
    perform vh__can_bp('{kt}', 'Vận đơn và cước');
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
    perform vh__can_bp('{kt}', 'Huỷ vận đơn');
    if coalesce(trim(p_dl ->> 'ly_do'), '') = '' then raise exception 'Nhập lý do'; end if;
    if coalesce(vh__so(p_dl ->> 'phi_huy'), 0) + coalesce(vh__so(p_dl ->> 'phi_hoan'), 0) > 0 and coalesce(trim(p_dl ->> 'chung_tu'), '') = '' then raise exception 'Có phí huỷ / hoàn thì phải ghi số chứng từ'; end if;
    if (p_dl ->> 'ngung') = 'true' and exists (select 1 from vh_kien_vd q join vh_kien k using (ma_kien) where q.ma_van_don = m and q.den_luc is null and k.giao_luc is not null) then raise exception 'Vận đơn đã bàn giao kiện — dùng Thay mã vận đơn, không huỷ thẳng'; end if;
    update vh_van_don set phi_huy = vh__so(p_dl ->> 'phi_huy'), phi_hoan = vh__so(p_dl ->> 'phi_hoan'), chung_tu = nullif(trim(p_dl ->> 'chung_tu'), ''), ly_do = p_dl ->> 'ly_do',
      hieu_luc = case when (p_dl ->> 'ngung') = 'true' then false else hieu_luc end, ngung_luc = case when (p_dl ->> 'ngung') = 'true' then now() else ngung_luc end, sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    if (p_dl ->> 'ngung') = 'true' then update vh_kien_vd set den_luc = now(), ly_do = 'Huỷ vận đơn ' || m where ma_van_don = m and den_luc is null;
      if d.ma_van_don = m then select ma_van_don into a from vh_van_don where ma_dh = v_ma and hieu_luc order by tao_luc limit 1;
        update vh_don set ma_van_don = a, hang_vc = coalesce((select hang_vc from vh_van_don where ma_van_don = a), hang_vc) where ma_dh = v_ma; end if; end if;

  elsif p_viec = 'cuoc_xn' then   -- lệch cước: Kế toán kiểm tra phụ phí và xác nhận kết quả
    perform vh__can_bp('{kt}', 'Xác nhận cước');
    if coalesce(trim(p_dl ->> 'ket_qua'), '') = '' then raise exception 'Nhập kết quả kiểm tra phụ phí'; end if;
    select q.cuoc_lech into v_l from vh__vdon(v_ma) q where q.ma_van_don = m; if v_l is null then raise exception 'Vận đơn này không còn lệch cước'; end if;
    update vh_van_don set cuoc_kq = left(p_dl ->> 'ket_qua', 500), cuoc_kq_cho = v_l, cuoc_kq_boi = v_ten, cuoc_kq_luc = now(), sua_luc = now(), sua_boi = v_ten where ma_van_don = m;

  elsif p_viec = 'cod_ds' then   -- đối soát 1 vận đơn: số thu, khấu trừ hợp lệ, thực nhận, mã giao dịch
    perform vh__can_bp('{kt}', 'Đối soát COD');
    if vh__so(p_dl ->> 'thu') is null or vh__so(p_dl ->> 'nhan') is null or coalesce(trim(p_dl ->> 'gd'), '') = '' then raise exception 'Nhập đủ số thu, thực nhận và mã giao dịch'; end if;
    update vh_van_don set cod_thu = vh__so(p_dl ->> 'thu'), cod_khau_tru = coalesce(vh__so(p_dl ->> 'khau_tru'), 0), cod_nhan = vh__so(p_dl ->> 'nhan'), cod_gd = left(trim(p_dl ->> 'gd'), 80), cod_doi_luc = now(), cod_doi_boi = v_ten,
      cod_xl_nguoi = nullif(p_dl ->> 'xl_nguoi', ''), cod_xl_han = vh__gio(p_dl ->> 'xl_han'), cod_kq_cho = null, sua_luc = now(), sua_boi = v_ten where ma_van_don = m;
    select q.cod_lech into v_l from vh__vdon(v_ma) q where q.ma_van_don = m;
    if v_l is not null and (nullif(p_dl ->> 'xl_nguoi', '') is null or vh__gio(p_dl ->> 'xl_han') is null) then raise exception 'Lệch % đ — chọn người xử lý và thời hạn rồi lưu', vh__tien(v_l); end if;
  elsif p_viec = 'cod_kq' then
    perform vh__can_bp('{kt}', 'Đối soát COD');
    if coalesce(trim(p_dl ->> 'ket_qua'), '') = '' then raise exception 'Nhập kết quả xử lý chênh lệch'; end if;
    select q.cod_lech into v_l from vh__vdon(v_ma) q where q.ma_van_don = m; if v_l is null then raise exception 'Vận đơn này không còn lệch COD'; end if;
    update vh_van_don set cod_kq = left(p_dl ->> 'ket_qua', 500), cod_kq_cho = v_l, cod_kq_boi = v_ten, cod_kq_luc = now(), sua_luc = now(), sua_boi = v_ten where ma_van_don = m;

  elsif p_viec = 'phu_trach' then
    if coalesce(p_dl ->> 'bp', '') not in ('kho', 'kt', 'kd') then raise exception 'Bộ phận không đúng'; end if;
    perform vh__can_bp(array[p_dl ->> 'bp'], 'Phân công'); perform vh__dang_lam(p_dl ->> 'nguoi');
    update vh_don set ct = jsonb_set(coalesce(ct, '{}'), '{pt}', coalesce(ct -> 'pt', '{}') || jsonb_build_object(p_dl ->> 'bp', left(coalesce(p_dl ->> 'nguoi', ''), 60))) where ma_dh = v_ma;

  elsif p_viec = 'canh' then   -- xử lý cảnh báo: nguyên nhân, người phụ trách, hẹn, kết quả. xong = đóng (chỉ loại chênh lệch / sự cố)
    perform vh__canh_ghi(v_ma);
    select * into s from vh_canh_so where ma_dh = v_ma and canh = p_dl ->> 'canh' and khoa = coalesce(p_dl ->> 'khoa', '') and dong_luc is null for update;
    if s.id is null then raise exception 'Cảnh báo này đã hết — tải lại phiếu'; end if;
    perform vh__can_bp(string_to_array(s.bp, ','), 'Cảnh báo này'); perform vh__dang_lam(p_dl ->> 'nguoi');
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
end $$;
revoke all on function vh__bp_ten(text), vh__vdon(text), vh__tinh(vh_don, boolean, text, jsonb), vh__canh_ghi(text), vh__canh_quet(), vh__tinh_giao(text, text, text, text), vh__can_bp(text[], text), vh__dang_lam(text), vh__bp_buoc(text) from public, anon, authenticated;
revoke all on function vh_bang(text, jsonb), vh_don_them(text, text), vh_viec(text, text, text, jsonb) from public;
grant execute on function vh_bang(text, jsonb), vh_don_them(text, text), vh_viec(text, text, text, jsonb) to anon, authenticated, service_role;
