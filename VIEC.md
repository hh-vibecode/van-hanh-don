# Sổ việc — App Vận hành đơn

Monsieur Claude ghi. Đọc đầu mỗi phiên, xong việc cập nhật ngay.

## 1. Yêu cầu gốc (tin nhắn gửi anh Hải, 09/12/2026)
- "Làm 1 luồng vận hành từ khâu sales lên đơn → kho đóng hàng → gửi vận chuyển → đến tay khách. Kiểu theo dõi tình trạng từng đơn."
- "Nối với mã đơn đặt hàng trên Kiot."
- "Cho link vận hành riêng."
- "Xong có thể nối cả với thông tin đơn trên web của các bên vận chuyển T3 nữa."
- "Cuối ngày thủ kho sẽ update tình trạng hàng đơn nào đã đóng xong, đã gửi đi. Khai mã vận đơn là ok."
- "Ai vào link cũng theo dõi được tình trạng đơn."
- "Từng đơn khi đóng hàng và gửi hàng cho thủ kho attach luôn hình ảnh video vào từng đơn. Truy vết lại cho dễ."

## 2. Hiện trạng đã kiểm (09/12/2026)
- Đơn đặt hàng Kiot đã có sẵn trong Supabase bảng `kiot_orders` (app MKT/Sale đồng bộ 15 phút / lượt): mã DH, khách, Sale, chi nhánh,
  địa chỉ giao (`giao_dia_chi`, `giao_khu_vuc`), trạng thái. Hoá đơn ở `kiot_invoices` (có `order_code` nối về DH).
- **Kiot KHÔNG có mã vận đơn**: 839 hoá đơn 1/11–9/12/2026 chỉ 2 hoá đơn có khối giao hàng, 0 hoá đơn có đối tác VC / mã vận đơn.
  → Mã vận đơn + hãng VC phải do thủ kho khai trong app này.
- Trang tra cứu công khai của hãng VC:
  - Nhất Tín (ntlogistics.vn/tra-van-don.html): API của trang web có cơ chế bắt **captcha** khi gọi tự động → không cào được, và không nên cào.
  - Viettel Post (viettelpost.com.vn/tra-cuu-hanh-trinh-don): có lớp chống bot (cookie bằng JS) → cũng không nên cào.
  - Đường đúng: API đối tác chính thức (tài khoản khách hàng của shop với hãng, có token, thường có webhook đẩy trạng thái)
    hoặc dịch vụ tổng hợp trả phí (TrackingMore / AfterShip có hỗ trợ cả Viettel Post lẫn Nhất Tín).

## 3. Thiết kế dự kiến (chưa làm — chờ anh chốt mục 4)
- Bảng `vh_don` (1 dòng / mã DH Kiot): bước hiện tại, hãng VC, mã vận đơn, người cập nhật, giờ.
- Bảng `vh_buoc` (nhật ký từng bước: Sale lên đơn → Đã đóng → Đã gửi VC → Đang giao → Đã giao / Hoàn): ai, lúc nào, ghi chú.
- Bucket Storage `vh-don`: ảnh / video đóng hàng + bàn giao VC, gắn theo mã DH. Nén ảnh, giới hạn độ dài video (dung lượng gói Pro có hạn).
- Trang web (GitHub Pages): trang kho (tìm mã DH, chụp / quay, khai mã vận đơn, cập nhật cuối ngày hàng loạt) + trang theo dõi.
- Bước "Sale lên đơn" tự sinh từ `kiot_orders` — không ai phải nhập lại.

## 4. ĐANG CHỜ ANH
1. Tên repo trên GitHub: đề xuất `hh-vibecode/van-hanh-don`. GitHub Pages miễn phí cần repo **public** (mã nguồn công khai, khoá không nằm trong repo) — anh đồng ý public không?
2. "Ai vào link cũng theo dõi được": cho xem tới đâu? Đề xuất: link công khai chỉ hiện mã DH, tên khách che bớt, trạng thái, ảnh; KHÔNG hiện SĐT / địa chỉ.
   Trang kho (cập nhật, tải ảnh / video) vào bằng mã truy cập riêng.
3. Shop đang gửi những hãng nào (Viettel Post, Nhất Tín, còn hãng nào)? Shop có tài khoản khách hàng / API với hãng chưa — nếu có thì xin token để lấy trạng thái tự động.
4. Đơn nào vào luồng: mọi đơn đặt hàng Kiot, hay chỉ đơn có giao vận chuyển (bỏ đơn khách lấy tại quầy)? Chi nhánh nào?

## 5. ĐANG NỢ
- Dựng repo GitHub + Pages (sau khi anh trả lời mục 4.1).
- Đăng ký tiền tố `vh_` vào QUY-UOC-DUNG-CHUNG-SUPABASE.md (repo mkt-sale-app) — đã ghi "dự kiến" 09/12.

## 6. ĐÃ CHỐT
*(chưa có)*

## 7. NHẬT KÝ
- **09/12/2026** — Lập thư mục repo `van-hanh-don` (CLAUDE.md, VIEC.md, .gitignore, git init). Kiểm Kiot: 0 mã vận đơn trên 839 hoá đơn T11–T12.
  Dò trang tra cứu Nhất Tín / Viettel Post: có captcha / chống bot → không cào, đi đường API đối tác.
