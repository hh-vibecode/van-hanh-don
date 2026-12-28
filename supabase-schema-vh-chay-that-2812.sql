-- 28/12/2026 — anh Hải: "xóa hết data đi nhé, bắt đầu chạy từ bây giờ". "clear hết các dữ liệu người nhập vào app". Sao lưu rồi xoá đơn + mọi thứ đi theo đơn. Monsieur Claude
-- GIỮ: vận đơn hãng tự đẩy về (vh_vd), tài khoản, nhân sự, phiên đăng nhập, máy đã bật thông báo, mốc cảnh báo, phiếu chuyển hàng đọc từ Kiot, đơn MẪU (mau). Ảnh trong kho vh-don CHƯA xoá (bảng sao lưu còn đường dẫn).
-- Khôi phục: insert ngược từ các bảng *_bk_2812.
do $$ declare t text; begin
  foreach t in array array['vh_don','vh_buoc','vh_tep','vh_kien','vh_kien_vd','vh_giao','vh_van_don','vh_canh_so','vh_so_sua','vh_tb','vh_tb_moc','vh_vd','vh_don_xoa'] loop
    if to_regclass('public.' || t || '_bk_2812') is not null then raise exception 'Đã có bảng sao lưu %_bk_2812, dừng để không xoá lần 2', t; end if;
    execute format('create table %I as select * from %I', t || '_bk_2812', t);
    execute format('alter table %I enable row level security', t || '_bk_2812'); execute format('revoke all on %I from anon, authenticated', t || '_bk_2812');
  end loop; end $$;
delete from vh_don where not mau;   -- kiện, kiện ↔ vận đơn, bàn giao xoá theo
delete from vh_van_don v where not exists (select 1 from vh_don d where d.ma_dh = v.ma_dh);
delete from vh_buoc b where not exists (select 1 from vh_don d where d.ma_dh = b.ma_dh);
delete from vh_tep b where not exists (select 1 from vh_don d where d.ma_dh = b.ma_dh);
delete from vh_canh_so b where not exists (select 1 from vh_don d where d.ma_dh = b.ma_dh);
delete from vh_tb_moc b where not exists (select 1 from vh_don d where d.ma_dh = b.ma_dh);
delete from vh_tb; delete from vh_tb_an; delete from vh_don_xoa; delete from vh_kiot_don; delete from vh_so_sua;
