-- 21/12/2026 anh: "tạo cho t 1 cái quản lý đơn hàng mẫu điền đủ tất cả các bước".  Monsieur Claude
-- Đơn mẫu trên đơn THẬT DH003212 (Shidai, NVKD Nguyễn Trung Khánh Nguyên, 3 mặt hàng, vận đơn Nhất Tín CP17686604105 4 kiện, đã giao 17/12).
-- Thông tin Kiot + hành trình Nhất Tín là THẬT; người làm từng bước, mã điều chuyển, cước, giờ các bước là SỐ LIỆU MẪU (ghi chú "ĐƠN MẪU").
-- Đủ 01 → 08 (có điều chuyển 03–04). Không có ảnh / video. Xoá đơn mẫu: delete from vh_buoc where ma_dh='DH003212'; delete from vh_don where ma_dh='DH003212';
delete from vh_buoc where ma_dh = 'DH003212';
delete from vh_don where ma_dh = 'DH003212';
with v as (select * from vh_vd where ma_van_don = 'CP17686604105'),
ct as (select jsonb_build_object(
  'yc',      jsonb_build_object('hang', 'nhattin', 'tra_cuoc', 'khach', 'cod', 5380000, 'ngay_xuat', '2026-12-08', 'ghi_chu', 'ĐƠN MẪU — nến dễ vỡ, chèn xốp kỹ'),
  'nhan',    jsonb_build_object('ql', 'Nguyễn Tân Hảo', 'phan_cong', 'Nguyễn Quang Duy, Nguyễn Văn Uân', 'du_kien', '2026-12-08T15:00:00+07:00', 'tu_cs', 'Đồ Thờ Chánh Tâm', 'dieu_chuyen', true),
  'dc',      jsonb_build_object('ma', 'DC00125', 'thuc_hien', 'Nguyễn Văn Uân', 'tu', 'Đồ Thờ Chánh Tâm', 'den', 'Kho tổng', 'yeu_cau', 'Nguyễn Tân Hảo', 'han', '2026-12-08T10:00:00+07:00',
                                'hang', 'SP006904 Nến Bơ Cốc Hoa Sen TQ - màu vàng - 3 Ngày x1'),
  'dc_xong', jsonb_build_object('so_luong', '1/1', 'thuc_hien', 'Nguyễn Văn Uân', 'kiem_nhan', 'Nguyễn Tân Hảo', 'kt', 'Nguyễn Thị Vân Anh'),
  'dong',    jsonb_build_object('nguoi_dong', 'Nguyễn Quang Duy'),
  'dat_vc',  jsonb_build_object('cuoc', 185000, 'tra_cuoc', 'khach', 'cod', 5380000, 'du_kien_lay', '2026-12-08T17:00:00+07:00'),
  'ban_giao', jsonb_build_object('kien', 4, 'nguoi', 'Nguyễn Quang Duy', 'xac_nhan', 'Tài xế Nhất Tín – bưu cục Kiến An'),
  'nhan_hang', jsonb_build_object('kien', '04/04', 'tinh_trang', 'du', 'nvkd', 'Nguyễn Trung Khánh Nguyên', 'luc', '2026-12-17T18:30:00+07:00')) c)
insert into vh_don (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, cap_nhat_luc, cap_nhat_boi, vc_tt_id, vc_tt, vc_luc, vc_du_kien, vc_ls, vc_kiem,
                    so_kien, nguoi_kiem, ct, len_luc, len_boi)
select 'DH003212', 'khach_nhan', 'nhattin', 'CP17686604105', 'ĐƠN MẪU — khách nhận đủ 4 kiện', '2026-12-17 19:00+07', 'Nguyễn Trung Khánh Nguyên',
       v.vc_tt_id, v.vc_tt, v.vc_luc, v.vc_du_kien, v.vc_ls, v.vc_kiem, 4, 'Nguyễn Thị Thu Trang', ct.c, now(), 'Nguyễn Trung Khánh Nguyên'   -- ngày đề xuất = lúc chạy, để đơn mẫu hiện ở bộ lọc "7 ngày"
from v, ct;
insert into vh_buoc (ma_dh, buoc, hang_vc, ma_van_don, ghi_chu, nguoi, nguoi_id, luc, ct)
select 'DH003212', b, h, m, g, n, i, l::timestamptz, c from (values
  ('cho_dong',       null, null, 'Lên đơn từ Kiot · ĐƠN MẪU', 'Nguyễn Trung Khánh Nguyên', 'mau', '2026-12-07 09:00+07', null),
  ('cho_dong',       null, null, null, 'Nguyễn Trung Khánh Nguyên', 'mau', '2026-12-07 09:05+07', (select jsonb_build_object('yc', d.ct->'yc') from vh_don d where d.ma_dh='DH003212')),
  ('da_nhan',        null, null, 'Thiếu: SP006904 Nến Bơ Cốc Hoa Sen TQ 3 Ngày x1 — lấy từ Chánh Tâm', 'Nguyễn Tân Hảo', 'mau', '2026-12-07 09:30+07', (select jsonb_build_object('nhan', d.ct->'nhan') from vh_don d where d.ma_dh='DH003212')),
  ('dieu_chuyen',    null, null, null, 'Nguyễn Tân Hảo', 'mau', '2026-12-07 10:00+07', (select jsonb_build_object('dc', d.ct->'dc') from vh_don d where d.ma_dh='DH003212')),
  ('da_dieu_chuyen', null, null, null, 'Nguyễn Văn Uân', 'mau', '2026-12-08 09:20+07', (select jsonb_build_object('dc_xong', d.ct->'dc_xong') from vh_don d where d.ma_dh='DH003212')),
  ('da_dong',        null, null, '4 kiện · Người kiểm: Nguyễn Thị Thu Trang', 'Nguyễn Quang Duy', 'mau', '2026-12-08 14:30+07', (select jsonb_build_object('dong', d.ct->'dong') from vh_don d where d.ma_dh='DH003212')),
  ('da_dat_vc',      'nhattin', 'CP17686604105', null, 'Hoàng Thuý Hằng', 'mau', '2026-12-08 15:10+07', (select jsonb_build_object('dat_vc', d.ct->'dat_vc') from vh_don d where d.ma_dh='DH003212')),
  ('da_gui',         'nhattin', 'CP17686604105', null, 'Nguyễn Quang Duy', 'mau', '2026-12-08 17:30+07', (select jsonb_build_object('ban_giao', d.ct->'ban_giao') from vh_don d where d.ma_dh='DH003212')),
  ('dang_giao',      'nhattin', 'CP17686604105', 'Đang giao hàng', 'Nhất Tín (tự động)', 'nhattin', '2026-12-09 06:10+07', null),
  ('da_giao',        'nhattin', 'CP17686604105', 'Đã giao hàng', 'Nhất Tín (tự động)', 'nhattin', '2026-12-17 18:12+07', null),
  ('khach_nhan',     'nhattin', 'CP17686604105', 'Khách nhận đủ 04/04 kiện, nguyên vẹn · ĐƠN MẪU', 'Nguyễn Trung Khánh Nguyên', 'mau', '2026-12-17 19:00+07', (select jsonb_build_object('nhan_hang', d.ct->'nhan_hang') from vh_don d where d.ma_dh='DH003212'))
) x(b, h, m, g, n, i, l, c);
select buoc, so_kien, vc_tt, jsonb_object_keys(ct) k from vh_don where ma_dh = 'DH003212';
