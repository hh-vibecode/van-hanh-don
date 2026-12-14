-- APP VẬN HÀNH ĐƠN — đọc mã vận đơn từ GHI CHÚ HOÁ ĐƠN Kiot. Monsieur Claude 14/12/2026
-- Anh 14/12: "điền mã vận đơn vào note có được không" · "theo đơn đặt hàng thôi" · "thông tin gì Kiot cũng có thể sử dụng".
-- Kho ghi mã vận đơn vào ghi chú HOÁ ĐƠN Kiot (ghi chú đơn đặt hàng KHÔNG được đồng bộ về). Hoá đơn sửa sau vẫn đồng bộ lại (kiểm 468/468).
-- Mỗi 10 phút: quét hoá đơn mới sửa (kiot_invoices — CHỈ ĐỌC) → hoá đơn có order_code (DH) + ghi chú có mã vận đơn:
--   Nhất Tín: CP + 8–13 số (+ 1 chữ), vd CP13166377715, CP16658276R  ·  SPX: SPXVN + số.
--   → vận đơn vào vh_vd (nguồn 'kiot', gắn DH), đơn DH đang Chờ đóng / Đã đóng → Đã gửi VC (hãng + mã); nhật ký ghi "Kiot (ghi chú HĐ …)"
--     kèm "Người đóng hàng: …" nếu ghi chú có. Đơn đã gửi / đã giao thì không đổi bước (chỉ điền mã nếu đơn chưa có mã).
--   Hoá đơn bán thẳng (không có DH) → bỏ qua (anh chốt: theo đơn đặt hàng).
-- Chỉ lấy mã vận đơn + tên người đóng hàng từ ghi chú; KHÔNG lưu địa chỉ / SĐT trong ghi chú.
-- Chạy SAU supabase-schema-vh-vd.sql. Chạy lại được nhiều lần.

alter table public.vh_vd drop constraint if exists vh_vd_nguon_check;
alter table public.vh_vd add constraint vh_vd_nguon_check check (nguon in ('kho', 'nhap', 'webhook', 'kiot'));
alter table public.vh_vd add column if not exists ma_hd text;   -- hoá đơn Kiot có ghi mã (nguồn 'kiot')

create table if not exists public.vh_hd_quet (                -- cặp (hoá đơn, mã vận đơn) đã xử lý — không xử lý lại
  ma_hd       text not null,
  ma_van_don  text not null,
  ma_dh       text,
  hang_vc     text,
  ket_qua     text,                                        -- da_gui | dien_ma | them_vd | bo_qua
  quet_luc    timestamptz not null default now(),
  primary key (ma_hd, ma_van_don)
);
alter table public.vh_hd_quet enable row level security;
revoke all on public.vh_hd_quet from anon, authenticated;

-- p_tu: quét hoá đơn có updated_at (giờ đồng bộ) từ mốc này. Lịch dùng 1 ngày; chạy tay '2026-01-01' để quét cả năm.
create or replace function public.vh__quet_ghi_chu_hd(p_tu timestamptz default now() - interval '1 day') returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; d vh_don; v_ten text; v_dong text; v_luc timestamptz; v_kq text; n_moi int := 0; n_nt int := 0; ds jsonb := '[]';
begin
  for r in
    with hd as (
      select i.code ma_hd, upper(trim(i.order_code)) ma_dh, i.description gc, least(coalesce(i.kiot_modified_date, i.updated_at), now()) luc
      from kiot_invoices i
      where i.updated_at >= p_tu and coalesce(i.kiot_da_xoa::text, '') = '' and i.status <> 2
        and nullif(trim(i.order_code), '') is not null
        and i.description ~* '(\mCP[0-9]{8,13}[A-Z]?\M|SPXVN[0-9]{6,})')
    select hd.*, upper(m[1]) mvd,
           case when upper(m[1]) like 'SPXVN%' then 'spx' else 'nhattin' end hang
    from hd cross join lateral regexp_matches(hd.gc, '(\mCP[0-9]{8,13}[A-Z]?\M|SPXVN[0-9]{6,})', 'gi') m
    where exists (select 1 from kiot_orders o where o.code = hd.ma_dh and o.kiot_da_xoa is null)
      and not exists (select 1 from vh_hd_quet q where q.ma_hd = hd.ma_hd and q.ma_van_don = upper(m[1]))
  loop
    v_dong := nullif(trim(substring(r.gc from '(?i)ng[uư][oơờ]i\s*[đd][oóòô]ng\s*h[aà]ng\s*:\s*([^\n\r,;.]{2,40})')), '');
    v_ten := 'Kiot (ghi chú ' || r.ma_hd || ')';
    v_luc := r.luc;
    -- vận đơn vào bảng theo dõi trước (trigger từ vh_don chỉ gắn thêm mã DH)
    insert into vh_vd (ma_van_don, hang_vc, ma_dh, ma_hd, nguon, tao_boi)
    values (r.mvd, r.hang, r.ma_dh, r.ma_hd, 'kiot', v_ten)
    on conflict (ma_van_don) do update set ma_dh = coalesce(vh_vd.ma_dh, excluded.ma_dh), ma_hd = coalesce(vh_vd.ma_hd, excluded.ma_hd);
    select * into d from vh_don where ma_dh = r.ma_dh for update;
    if d.ma_dh is null or d.buoc in ('cho_dong', 'da_dong') then
      insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, cap_nhat_luc, cap_nhat_boi)
      values (r.ma_dh, 'da_gui', r.hang, r.mvd, v_luc, v_ten)
      on conflict (ma_dh) do update set buoc = 'da_gui', hang_vc = excluded.hang_vc, ma_van_don = excluded.ma_van_don,
        cap_nhat_luc = excluded.cap_nhat_luc, cap_nhat_boi = excluded.cap_nhat_boi;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc)
      values (r.ma_dh, 'da_gui', r.hang, r.mvd, 'Mã vận đơn ghi ở hoá đơn ' || r.ma_hd || coalesce(' · Người đóng hàng: ' || v_dong, ''),
              v_ten, 'kiot', v_luc);
      v_kq := 'da_gui'; n_moi := n_moi + 1;
    elsif d.ma_van_don is null then
      update vh_don set hang_vc = r.hang, ma_van_don = r.mvd, cap_nhat_luc = now(), cap_nhat_boi = v_ten where ma_dh = r.ma_dh;
      insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id)
      values (r.ma_dh, d.buoc, r.hang, r.mvd, 'Điền mã vận đơn từ hoá đơn ' || r.ma_hd, v_ten, 'kiot');
      v_kq := 'dien_ma'; n_moi := n_moi + 1;
    elsif d.ma_van_don = r.mvd then v_kq := 'bo_qua';
    else v_kq := 'them_vd';   -- đơn đã có mã khác (tách nhiều kiện) → chỉ thêm vận đơn vào trang Nhất Tín, gắn DH
    end if;
    if r.hang = 'nhattin' then n_nt := n_nt + 1; end if;
    insert into vh_hd_quet (ma_hd, ma_van_don, ma_dh, hang_vc, ket_qua) values (r.ma_hd, r.mvd, r.ma_dh, r.hang, v_kq)
    on conflict do nothing;
    ds := ds || jsonb_build_object('hd', r.ma_hd, 'dh', r.ma_dh, 'mvd', r.mvd, 'kq', v_kq);
  end loop;
  return jsonb_build_object('doi_don', n_moi, 'van_don_nt', n_nt, 'ds', ds);
end $$;
revoke all on function public.vh__quet_ghi_chu_hd(timestamptz) from public, anon, authenticated;

-- Lịch: quét mỗi 10 phút (giờ VN cũng vậy); có mã Nhất Tín mới → hỏi Nhất Tín luôn (không đợi lượt mỗi giờ).
create or replace function public.vh__chay_quet_ghi_chu() returns void
language plpgsql security definer set search_path = public as $$
declare k jsonb := vh__quet_ghi_chu_hd();
begin
  if (k ->> 'van_don_nt')::int > 0 then perform vh__goi_keo_vc(); end if;
end $$;
revoke all on function public.vh__chay_quet_ghi_chu() from public, anon, authenticated;
select cron.unschedule(jobname) from cron.job where jobname = 'vh-quet-ghi-chu-hd';
select cron.schedule('vh-quet-ghi-chu-hd', '*/10 * * * *', $$select public.vh__chay_quet_ghi_chu()$$);   -- mỗi 10 phút
