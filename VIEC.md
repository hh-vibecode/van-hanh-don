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

## 3. Thiết kế (bản 1 đã viết xong 09/12 — `supabase-schema-vh.sql` + `index.html`)
- Bước: Sale lên đơn (tự lấy từ `kiot_orders`, không ai nhập lại) → Chờ đóng → Đã đóng → Đã gửi VC → Đã giao / Hoàn.
  Đơn Kiot trạng thái Huỷ tự hiện "Đã huỷ (Kiot)". Bỏ bước "Đang giao" vì chưa có API hãng (sẽ thêm khi nối API).
- Bảng: `vh_don` (trạng thái hiện tại / mã DH), `vh_buoc` (nhật ký từng lần cập nhật, ai, lúc nào), `vh_tep` (ảnh / video).
  RLS bật, không policy — mọi đọc / ghi qua hàm: `vh_ds`, `vh_don_ct` (anon + đăng nhập; anon nhận bản che),
  `vh_cap_nhat` (1 đơn hoặc tối đa 500 đơn / lần), `vh_them_tep`, `vh_xoa_tep` (người tải lên trong 30 phút / quản trị).
- Bucket `vh-don` riêng tư, 50 MB / tệp, chỉ ảnh + video. Ảnh nén trên điện thoại (cạnh dài 1600px, ~300 KB). Xem bằng link ký 6 tiếng.
- Mốc luồng `vh__moc()` = 09/12/2026 0h VN: đơn đặt trước mốc chưa có thao tác kho thì không hiện theo ngày (tìm theo mã vẫn ra).
- Trang: danh sách (lọc ngày, tab theo bước có đếm, tìm mã DH / mã vận đơn), chi tiết đơn (hành trình, hàng trong đơn,
  chụp ảnh / quay video ngay trên điện thoại, khai hãng + mã vận đơn), chọn nhiều đơn → cập nhật hàng loạt,
  "Khai mã vận đơn hàng loạt" (dán mỗi dòng `DHxxx  MÃVĐ`), nút "Tra cứu trên web hãng" (chép mã + mở trang tra cứu công khai — KHÔNG cào).

## 4. ĐANG CHỜ ANH
*(09/12 anh bảo "triển khai đi" mà chưa trả lời 4 câu → Claude áp phương án đề xuất, ghi ở mục 6; anh muốn khác thì nói.)*
1. Shop gửi những hãng nào ngoài Viettel Post / Nhất Tín? Có tài khoản khách hàng / API với hãng chưa (để lấy trạng thái tự động)?
2. Thủ kho đã có tài khoản app MKT / Sale chưa? Chưa thì tạo trong app MKT (mục Tài khoản) — app này dùng chung đăng nhập đó.
3. Cho phép phiên Claude dùng khoá GitHub + Supabase (sbp_) để triển khai: tạo file `vh-keys.local.txt` ở thư mục repo này
   (2 dòng `SUPABASE_ACCESS_TOKEN=...`, `GITHUB_TOKEN=...` — giống trong `mkt-sale-app/mkt-dev-env.local.txt`), hoặc bảo Claude chép sang.
   09/12 bước Claude tự chép khoá từ repo MKT bị hệ thống chặn → chưa chạy SQL, chưa tạo repo GitHub.

## 5. ĐANG NỢ
- Chạy `supabase-schema-vh.sql` lên Supabase + kiểm thử (anon chỉ thấy bản che, đăng nhập ghi được, tải ảnh / video) — chờ mục 4.3.
- Tạo repo `hh-vibecode/van-hanh-don` (public) + bật GitHub Pages: `scripts/tao-repo.js` — chờ mục 4.3.
- Kiểm `kiot_orders` còn mở cho anon đọc không (file schema gốc của MKT có policy `using (true)` → ai cầm khoá anon công khai đọc được
  tên khách + địa chỉ giao). Nếu còn → báo anh để phiên MKT khoá lại (bảng của MKT, app này không sửa).
- Đăng ký tiền tố `vh_` vào QUY-UOC-DUNG-CHUNG-SUPABASE.md (repo mkt-sale-app): đổi "dự kiến / chưa tạo gì" thành danh sách bảng + bucket thật sau khi chạy SQL.
- Dung lượng: theo dõi bucket `vh-don` (gói Pro 100 GB chung). Ước 1 đơn ~1 MB ảnh + 10–40 MB video. Tính tới việc tự xoá video sau N ngày — chờ anh.

## 6. ĐÃ CHỐT
- **09/12/2026 (anh: "triển khai đi" — Claude áp đề xuất mặc định, anh chưa nói khác):**
  - Repo `hh-vibecode/van-hanh-don`, **public** để chạy GitHub Pages miễn phí (không có khoá nào trong repo).
  - Link công khai: mã DH, tên khách đã che ("Nguyễn V. A."), Tỉnh / TP, Sale, chi nhánh, bước, hãng + mã vận đơn, số ảnh / video.
    KHÔNG hiện SĐT, địa chỉ, tiền, ghi chú, hàng trong đơn, ảnh / video. (Lệch đề xuất cũ: ảnh / video chỉ cho người đăng nhập
    xem, vì ảnh bàn giao thường chụp dính tem vận đơn có SĐT + địa chỉ khách.)
  - Đăng nhập: dùng chung `dang-nhap` (tài khoản app MKT / Sale) thay cho mã truy cập riêng — đúng quy ước dùng chung mục 3.6.
    Ai đăng nhập cũng cập nhật được (chưa tách quyền kho / Sale); mọi lần cập nhật ghi tên người vào `vh_buoc`.
  - Mọi đơn đặt hàng Kiot từ 09/12 vào luồng, mọi chi nhánh; có ô "Chỉ đơn có địa chỉ giao" để lọc bỏ đơn lấy tại quầy.
  - Hãng: Viettel Post, Nhất Tín, GHTK, GHN, J&T, VNPost, SPX, Nhà xe, Shop tự giao, Khác.

## 7. NHẬT KÝ
- **09/12/2026** — Lập thư mục repo `van-hanh-don` (CLAUDE.md, VIEC.md, .gitignore, git init). Kiểm Kiot: 0 mã vận đơn trên 839 hoá đơn T11–T12.
  Dò trang tra cứu Nhất Tín / Viettel Post: có captcha / chống bot → không cào, đi đường API đối tác.
- **09/12/2026** — Anh "triển khai đi". Viết bản 1: `supabase-schema-vh.sql`, `index.html`, `favicon.svg`, `scripts/` (khoa, sql, tao-repo).
  Cú pháp JS đã kiểm. CHƯA chạy SQL, CHƯA tạo repo / Pages, CHƯA thử trên trình duyệt: bước chép khoá GitHub + Supabase từ repo MKT bị chặn (mục 4.3).
  Link nút "Tra cứu" của J&T / GHN / GHTK gắn sẵn mã trên địa chỉ — chưa thử bấm thật.
