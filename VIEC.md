# Sổ việc — App Vận hành đơn

Monsieur Claude ghi. Đọc đầu mỗi phiên, xong việc cập nhật ngay.

## 0. ANH ĐỌC Ở MÁY MAC (30/12/2026 tối, việc Hào báo video tải lâu) — anh phản hồi xong thì xoá mục này
**Đã lên web.** Chọn ảnh / video xong là làm tiếp được ngay, app nén và gửi ngầm. Kho phải đóng app mở lại 1 lần mới có bản mới.
- Vì sao lâu (đơn DH003278): video gửi gần như bản gốc, tới 50 MB; mạng kho khoảng 1 Mbit/s nên 1 video mất 7 phút; rớt mạng là gửi lại từ đầu (1 video 27 MB từ 15:47 tới 17:12); ảnh nhẹ phải xếp sau video.
- CHƯA chắc vì sao điện thoại kho trước đây không nén được video. Cách nén mới chưa thử trên máy thật; máy nào không nén được thì vẫn gửi bản gốc.
- Gửi từng khúc với kho ảnh thật: CHẠY ĐƯỢC (nhật ký máy chủ 31/12: 1 máy Samsung + 1 máy tính Windows, 5 video, không lỗi khúc nào).
- Tắt màn hình hoặc thoát app là việc gửi dừng, mở lại app thì gửi tiếp.
- **Nhờ anh hỏi lại Hào / Uân sáng 31/12**: video DH003278 còn kẹt đã lên hết chưa, thanh vàng dưới đáy có hiện "nén video …%" không.

Tin gửi Nguyễn Tấn Hào:
```
1. Video hơn 1 phút tải lâu: đã sửa. App tự nén video nhẹ đi rồi mới gửi, rớt mạng thì gửi tiếp chứ không gửi lại từ đầu, ảnh được gửi trước video.
2. Chọn ảnh, video xong là làm tiếp và xác nhận bước được luôn, không phải đợi video gửi xong. Thanh vàng dưới đáy báo đang gửi tới bao nhiêu %.
3. Đóng hẳn app rồi mở lại 1 lần để nhận bản mới. Các video đang chờ của đơn DH003278 sẽ tự gửi tiếp, không cần quay lại.
4. Giữ app mở tới khi thanh vàng biến mất. Tắt màn hình hoặc thoát app thì tạm dừng, mở lại app sẽ gửi tiếp.
```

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

## 3. Thiết kế (đang chạy từ 09/12 — `supabase-schema-vh.sql`, `supabase/functions/vh-api`, `index.html`)
- Bước: Sale lên đơn (tự lấy từ `kiot_orders`, không ai nhập lại) → **Chờ kho nhận → Kho đã nhận** (thêm 15/12) → Đã đóng → Đã gửi VC → Đang giao → Đã giao / Hoàn.
  Đơn Kiot trạng thái Huỷ tự hiện "Đã huỷ (Kiot)". "Đang giao" / "Đã giao" / "Hoàn" tự chuyển theo API Nhất Tín (từ 14/12, `supabase-schema-vh-vc.sql`).
- **Luồng vận hành (làm lại 14/12 theo tin gốc anh):** đơn DH tự vào từ Kiot → kho mở Đơn hàng → chip "Chưa gửi" → bấm đơn → phiếu
  bước 2 "✓ Xác nhận đã đóng" → bước 3 chọn hãng + mã vận đơn (hoặc cuối ngày bấm "Dán danh sách mã vận đơn" ở chip "Chưa gửi") → Nhất Tín tự chuyển Đang giao / Đã giao / Hoàn.
  Không cần ai gõ tay khi: kho ghi mã vào ghi chú hoá đơn Kiot (mục 3d) hoặc vận đơn Nhất Tín ghép được đơn (mục 3e). Ai có quyền vào link xem được tình trạng.
- **Giao diện (14/12 chiều, anh: "giao diện hơi khó, xử lý lại"):** 2 trang trên đầu (bỏ trang Việc kho 14/12 tối, mục 6) — **Đơn hàng** (theo dõi: ô tìm / quét, chip Tất cả · Cần chú ý ·
  Chưa gửi · Đang giao · Đã giao · Hoàn / huỷ, chọn kỳ Hôm nay / 7 ngày / 30 ngày / Tháng này / Tuỳ chọn; chip "Chưa gửi" có nút "Dán danh sách mã vận đơn"
  cho người cập nhật được) · **Vận đơn** (mọi vận đơn Nhất Tín, chip theo trạng thái hãng + "Chưa gắn đơn"). "Cần chú ý" = hãng báo sự cố /
  không phát được / huỷ / lỗi lấy, hoặc chưa gửi quá 1 ngày.
- **Khung app kiểu trang quản lý đơn của hãng VC (14/12 tối, anh gửi ảnh mẫu GHN: "giao diện về nang như này"):** máy tính = **menu dọc trái** xanh lá
  (logo, người dùng + vai, Quản lý đơn hàng · Vận đơn Nhất Tín, Tài khoản & mã chung (quản trị), Đổi mật khẩu / đổi tên, Đăng xuất; ☰ thu về cột biểu tượng,
  màn 1000–1499px mở đơn thì tự thu) + **thanh trên** (tên trang, ô tìm / quét dùng chung, nút vàng "Dán mã vận đơn" / "+ Thêm mã vận đơn") + 1 thẻ trắng:
  dải trạng thái có số đếm → hàng **Bộ lọc** (**Cơ sở** — chi nhánh Kiot, có số đơn, nhớ trên máy; Thời gian, Từ / Đến ngày luôn hiện, Chỉ đơn giao đi, "Hiển thị x/y") → **bảng** (STT, mã + bước, khách, Sale · cơ sở,
  vận chuyển, ảnh / video, tiền cho Quản lý, nút Tra cứu / Xử lý). Cột danh sách hẹp (chia đôi) thì bỏ bớt cột, hẹp nữa thành thẻ (`@container trai`).
  Điện thoại = thanh xanh trên + **thanh dưới đáy** (Đơn hàng · Vận đơn · tên người → menu). Màu vẫn theo logo THT, không lấy màu GHN.
- **Phiếu đơn (14/12 tối, anh: "đi từng bước giống phiếu thu kế toán"; 15/12 thêm bước Kho xác nhận → 6 bước, xem mục 3f)** — trang 1 đơn = PHIẾU 5 bước, khung như phiếu thu / chi app kế toán: cột mốc bên trái
  (BƯỚC n, tên, trạng thái: xanh lá = xong, vàng = đang làm, đỏ = huỷ, xám = chưa tới) + ô xử lý bên phải, cột "Hoạt động" (nhật ký) bên phải trên máy tính.
  1 Lên đơn (Kiot, hàng) → 2 Đóng hàng (ảnh / video + "✓ Xác nhận đã đóng") → 3 Gửi vận chuyển (hãng + mã + ảnh bàn giao + "✓ Xác nhận đã gửi") →
  4 Vận chuyển (trạng thái hãng, 3 điểm hành trình gần nhất) → 5 Giao tới khách (Nhất Tín tự chốt khi hãng báo giao / hoàn; hãng khác bấm tay).
  Gửi bằng Nhất Tín → app kéo trạng thái ngay; đang mở phiếu thì cứ 3 phút tự kéo lại (khi đã quá 10 phút từ lần kiểm trước), không vẽ đè khi đang gõ.
  Điện thoại: tự cuộn tới bước đang làm.
- **Chia đôi màn hình (14/12, từ 1000px trở lên):** trái = danh sách (`#trang`: Đơn hàng / Vận đơn), phải = phiếu đơn / vận đơn đang mở (`#ben`), mỗi bên cuộn riêng.
  Chưa mở đơn: danh sách cả màn; bấm dòng → khung phải mọc ra, bấm ✕ → thu lại. Cập nhật bên nào bên kia tự theo. Ghi khung phải phải qua `datBen()`. Dưới 1000px (điện thoại): mở đơn thay danh sách, quay lại đúng chỗ cuộn.
- **Vào app (14/12, anh: "app nào ra app đấy, không xài chung acc")** — `supabase-schema-vh-tk.sql`: **tài khoản riêng của app** (`vh_tk`, mật khẩu băm bcrypt,
  thẻ phiên 30 ngày lưu băm ở `vh_phien`, trang gửi thẻ trong p_ma dạng 'tk.…'). Vai: **Quản trị** (toàn quyền + quản lý tài khoản + đổi / tắt mã chung
  + gỡ ảnh video bất kỳ lúc nào) · **Quản lý** (thêm tên khách đầy đủ, mã KH, tiền) · **Thủ kho** (cập nhật đơn, ảnh / video; nhật ký ghi tên tài khoản).
  **Bỏ hẳn đăng nhập bằng tài khoản app MKT** (không còn đọc thẻ MKT / `la_quan_tri()`; hàm `la_quan_tri()` của app khác KHÔNG đụng).
  Tài khoản đầu: `admin` (Quản trị) — mật khẩu anh đưa trong chat, KHÔNG ghi vào repo. Quản trị thêm tài khoản cho từng người ở menu ☰ → "Tài khoản & mã chung".
  **Mã chung** (`vh_ma` 'kho') vẫn chạy để thủ kho không bị khoá ngoài — quản trị bấm "Tắt mã chung" khi mọi người đã có tài khoản.
  Sai mật khẩu / mã / thẻ: 10 lần / 15 phút / IP → khoá 15 phút (`vh_sai`).
- Bảng: `vh_don`, `vh_buoc` (nhật ký từng lần cập nhật), `vh_tep` (ảnh / video), `vh_ma`, `vh_sai`, `vh_tk`, `vh_phien`. RLS bật, không policy.
  Hàm cho trang: `vh_ds`, `vh_don_ct`, `vh_cap_nhat` (≤ 500 đơn / lần), `vh_dat_ma` (quản trị). Hàm `vh__*_sv` chỉ service_role.
- Edge Function `vh-api` (verify_jwt tắt): ký link xem ảnh / video (6 tiếng), cấp link tải lên 1 lần, gắn tệp, gỡ tệp.
  Bucket `vh-don` riêng tư, không policy, 50 MB / tệp, chỉ ảnh + video. Ảnh nén trên máy (1600px, ~300 KB).
- Mốc luồng `vh__moc()` = 09/12/2026 0h VN: đơn đặt trước mốc chưa có thao tác kho thì không hiện theo ngày (tìm mã vẫn ra).
- Cuối ngày: tick nhiều đơn → 1 nút; hoặc "Khai mã vận đơn hàng loạt" (dán mỗi dòng `DHxxx  MÃVĐ`).
  Nút "Tra cứu trên web hãng": chép mã + mở trang tra cứu công khai (KHÔNG cào).

## 3b. Lấy trạng thái từ hãng vận chuyển (nghiên cứu 09/12/2026)
- Anh hỏi "không API, đưa mã rồi tự kéo về được không": trang tra cứu công khai của Viettel Post (lớp chống bot) và Nhất Tín
  (captcha) chặn máy gọi tự động → muốn kéo thì phải vượt captcha / chống bot = KHÔNG làm (luật CLAUDE.md; dễ bị khoá IP, vỡ bất cứ lúc nào).
- Đường được, KHÔNG cần ký hợp đồng riêng — dùng chính tài khoản khách hàng của shop với hãng:
  - **Nhất Tín** (docs.ntlogistics.vn): `POST /v1/auth/sign-in` {username, password} → JWT; `GET /v3/bill/tracking?bill_code=` → trạng thái
    (`bill_status_id`: 2 chờ lấy · 3 đã lấy · 15 đang vận chuyển · 13 đang giao · 4 đã giao · 11 sự cố · 7 không phát được · 9/10 hoàn)
    + lịch sử `histories`. Có webhook đẩy trạng thái. Host thật `apiws.ntlogistics.vn`; tài khoản API do Nhất Tín cấp (hỏi sale / CSKH Nhất Tín).
  - **Viettel Post** (dò lại 09/12 chiều — trang tài liệu chính thức document.viettelpost.vn KHÔNG mở được, tin dưới đây từ nguồn phụ: plugin DevVN, mã nguồn bên thứ 3):
    nhiều khả năng KHÔNG có API tra mã vận đơn → trạng thái chỉ về qua **webhook**. Webhook shop tự cài: partner.viettelpost.vn → Bảng điều khiển →
    Thông tin tài khoản → Cấu hình webhook (dán URL + mã bí mật → "Kiểm tra kết nối"). **Mỗi tài khoản chỉ 1 URL** — cài mới là đè cái cũ.
    Gói tin `{DATA: {ORDER_NUMBER, ORDER_STATUS, ORDER_REFERENCE, MONEY_COLLECTION…}, TOKEN}` (TOKEN = mã bí mật mình đặt). Mã: 501 phát thành công,
    504 chuyển hoàn, 101/107/201/503 huỷ, 100–104 chờ lấy, 105 đã lấy, 200–550 còn lại đang vận chuyển. Webhook chỉ cần URL + mã bí mật, không cần mật khẩu.
    CHƯA RÕ: đơn tạo trên web partner / gửi ở bưu cục có đẩy webhook không (tài liệu phụ không nói) → thử 1 đơn thật.
  - Dịch vụ tổng hợp (TrackingMore / AfterShip) có cả 2 hãng nhưng trả phí theo đơn — chỉ dùng khi không xin được tài khoản API.
- **Nhất Tín ĐÃ NỐI (14/12/2026)** — xem mục 3c. Viettel Post: chưa (chỉ có webhook, chờ anh xem mục Cấu hình webhook).
- Khi có tài khoản: anh tự ghi vào `vh-keys.local.txt` (NT_USER / NT_PASS / VTP_USER / VTP_PASS) → Claude đẩy vào secret Supabase,
  làm Edge Function `vh-hang-vc` kéo trạng thái 2 tiếng / lần cho đơn "Đã gửi VC" + nhận webhook → tự chuyển Đang giao / Đã giao / Hoàn.

## 3c. Nhất Tín — đang chạy (14/12/2026)
- Secret Edge `VH_NT_USER` / `VH_NT_PASS` (đẩy bằng `scripts/dat-secret-nt.js` từ `vh-keys.local.txt`). Thử tay: `scripts/nt-thu.js <mã>`.
- Edge `vh-api`: `vc_keo` (1 đơn — nút trên trang + tự gọi ngay khi khai mã Nhất Tín, cách nhau ≥ 1 phút), `vc_cron` (khoá Vault `vh_cron_key`).
  Lịch pg_cron `vh-keo-nhattin` `7 * * * *` = mỗi giờ phút 07 (giờ VN cũng phút 07): kéo đơn Nhất Tín đang Đã gửi / Đang giao (+ đang hoàn), khai trong 45 ngày.
- Ánh xạ: 3 đã lấy · 15 đang vận chuyển · 13 đang giao · 7 không phát được · 11 sự cố → Đang giao; 4 → Đã giao; 9 / 10 / 16 → Hoàn. 2 chờ lấy / 6 huỷ: giữ bước, hiện chữ.
  Không đè bước người đã chốt tay Đã giao / Hoàn. Nhật ký ghi "Nhất Tín (tự động)".
- **Máy chủ Nhất Tín CHỈ nhận kết nối từ vùng Singapore** (thử 14/12: ap-southeast-1 được; ap-northeast-1, us-east-1, vùng mặc định gần VN → hết giờ).
  → trang + lịch gọi `vh-api` kèm header `x-region: ap-southeast-1`. Đổi / thêm Edge gọi Nhất Tín phải giữ header này.
- **API tra khớp cả mã tham chiếu → trả vận đơn của shop khác** (gõ `123456789` ra 10 vận đơn lạ kèm tên / SĐT người nhận).
  Edge chỉ nhận dòng bill_code KHỚP ĐÚNG. Đến 14/12 chỉ lưu trạng thái + hành trình; **từ 15/12 lưu đủ trường hãng trả vào `vh_vd.nt`** (mục 3f) — KHÔNG BAO GIỜ lưu SĐT (Edge bỏ mọi khoá có "phone").
  Chữ hành trình của hãng có thể chứa tên gọi người nhận ("Trả vận đơn cho …") và tên nhân viên hãng — chỉ hiện trong app (cần mã).
- Tra được cả vận đơn không tạo qua API (đơn tạo trên web / gửi ở bưu cục) — đã thử bằng vận đơn có thật.
- **Trang "Nhất Tín" (#/nt, 14/12 — anh: "giao diện theo dõi các đơn của mình đang được Nhất Tín xử lý")**: mọi vận đơn Nhất Tín của shop,
  có / không gắn đơn Kiot. Bảng `vh_vd` (`supabase-schema-vh-vd.sql`), nguồn: kho khai (trigger từ vh_don) · dán mã trên trang · webhook Nhất Tín.
  Nhóm: chờ lấy / đang vận chuyển / đang giao / sự cố / hãng chưa thấy / đã giao / hoàn / huỷ; "quá ngày dự kiến" đỏ; chi tiết #/vd/<mã> có hành trình.
  Trạng thái + hành trình giờ nằm ở vh_vd; đơn Kiot gắn mã được chép sang vh_don + tự chuyển bước như trước. Lịch kéo theo vh_vd (chưa giao / chưa hoàn xong / chưa huỷ, 45 ngày).
- **Không tự dò được vận đơn của shop**: Nhất Tín không có API liệt kê; tra theo mã DH Kiot ra 64 vận đơn của SHOP KHÁC (2022–2024, mã DH trùng) → không dùng.
  Đường tự động duy nhất: **webhook** (Nhất Tín đẩy mọi vận đơn của tài khoản shop khi đổi trạng thái). Đã dựng sẵn trong `vh-api`:
  nhận gói có `bill_no` + `status_id`, header Authorization = secret `VH_NT_WEBHOOK` (= `NT_WEBHOOK_TOKEN` trong vh-keys.local.txt). Mã tham chiếu trùng mã DH Kiot → gắn mã DH (chỉ để xem).
- Kiot: 25 ngày tới 14/12 chỉ 1 đơn đặt hàng có điền địa chỉ giao → ô "Chỉ đơn có địa chỉ giao" gần như rỗng.

## 3d. Mã vận đơn từ ghi chú hoá đơn Kiot (14/12/2026 — `supabase-schema-vh-kiot-ghichu.sql`)
- Kho ghi mã vận đơn vào **ghi chú HOÁ ĐƠN** Kiot (ghi chú đơn đặt hàng KHÔNG đồng bộ về; ghi chú hoá đơn sửa sau vẫn đồng bộ lại — kiểm 468/468).
- pg_cron `vh-quet-ghi-chu-hd` `*/10 * * * *` (mỗi 10 phút, giờ VN cũng vậy) → `vh__quet_ghi_chu_hd`: hoá đơn có order_code (DH) + ghi chú có
  `CP` + 8–13 số (+1 chữ) = Nhất Tín, `SPXVN` + số = SPX → vh_vd (nguồn 'kiot', ma_hd) + đơn DH Chờ đóng / Đã đóng → Đã gửi VC; đơn chưa có mã thì điền mã;
  đơn đã có mã khác → chỉ thêm vận đơn (tách kiện). Nhật ký: "Mã vận đơn ghi ở hoá đơn HD… · Người đóng hàng: …". Có mã Nhất Tín mới → hỏi Nhất Tín ngay.
  Cặp (HĐ, mã) đã xử lý lưu ở `vh_hd_quet` — không làm lại. Hoá đơn bán thẳng (không DH) bỏ qua. Chỉ đọc mã + tên người đóng, không lưu địa chỉ / SĐT trong ghi chú.
- Quét cả năm 2026 lúc bật: chỉ 1 hoá đơn từng ghi mã (SPX, bán thẳng, không DH) → không đổi đơn nào.
- Từ 1/11: 755 hoá đơn bán thẳng vs 135 hoá đơn từ DH — app chỉ theo DH (anh chốt).

## 3e. Ghép vận đơn Nhất Tín ↔ đơn DH (14/12/2026 — `supabase-schema-vh-ghep.sql`, Edge `vh-api` hàm ghep)
- Vì sao cần: Nhất Tín che SĐT người nhận, nội dung hàng chỉ "Hàng Hóa", shop không điền mã tham chiếu → không có mã chung giữa vận đơn và đơn Kiot.
- Chấm điểm mỗi đơn DH có hoá đơn trong [ngày lấy − 30, ngày lấy + 7] (nới 14/12 chiều): COD = tổng đơn / tổng HĐ / tổng − cọc / còn phải thu HĐ **+50**
  (+45 cách cuối; COD lệch ≤ 0,5% do làm tròn, 20k–100k: **+35**) · ngày HĐ so ngày lấy 0 / 1 / 2–3 / 4–7 ngày **+25 / +20 / +10 / +5** · cùng tỉnh **+15**, khác tỉnh **−10** · tên người nhận giống tên khách **+20 / +10** ·
  đơn đã có mã vận đơn khác **−40** · đơn đã giao / huỷ **−30**. **Tự gắn khi COD > 0, ≥ 75 điểm và hơn đơn thứ 2 ≥ 25**; còn lại lưu 5 gợi ý.
- Chạy tự động lần đầu Nhất Tín trả thông tin của vận đơn chưa gắn (dán mã, Excel, webhook → lịch kéo). Kho xem / chọn ở trang Vận đơn → chip "Chưa gắn đơn"
  hoặc trang vận đơn → thẻ "Ghép đơn Kiot" (Gắn / Dò lại / gõ mã DH tay). Gắn: đơn Chờ đóng / Đã đóng → Đã gửi VC rồi theo trạng thái hãng.
- Tên người nhận: đến 14/12 chỉ dùng trong bộ nhớ Edge để chấm điểm; từ 15/12 có lưu ở `vh_vd.nt` (chỉ Quản lý / Quản trị xem, mục 3f). Gợi ý không trả tiền đơn cho vai Thủ kho.
- Thử thật 14/12 trên 8 vận đơn anh gửi ảnh: **7/8 tự gắn đúng** (trùng kết quả dò tay trước đó: DH003153, 3160, 3168, 3173, 3188, 3212, 3219 — 85–110 điểm);
  CP17786879999 (COD 6.568.000, Bình Dương) không có đơn Kiot khớp → để kho xem.
- **14/12 chiều — nhập file anh để Desktop `COD_Report_01012026_31122026.xlsx`** (báo cáo thu hộ Nhất Tín cả năm: 72 vận đơn có COD, 06/01–10/12,
  COD 794.219.060đ; chỉ có vận đơn CÓ thu hộ). Nhất Tín trả đủ 72. Ghép: **22 tự gắn** · **16 có gợi ý** (chờ kho / anh bấm Gắn: Vận đơn → "Chưa gắn đơn" → mở vận đơn)
  · **34 không khớp đơn DH**, trong đó 5 khớp tiền hoá đơn BÁN THẲNG (app không theo — anh chốt chỉ DH) và **29 (COD 401.696.060đ) không có hoá đơn Kiot nào
  cùng số tiền** trong 30 ngày trước → 7 ngày sau ngày gửi. Vì sao ghép khó: đơn Kiot gần như không ghi tỉnh giao (giao_khu_vuc trống), tên khách Kiot
  là tên đại lý / mã, hay có 2 đơn cùng số tiền; hoá đơn lập trước ngày gửi tới 2–4 tuần; COD làm tròn.

## 3f. Đợt 15/12/2026 — màu chuẩn, đủ trường Nhất Tín, số kiện, cảnh báo, bảng kê, bước Kho xác nhận (`supabase-schema-vh-dot2.sql`)
- **Màu trạng thái chuẩn** (nhãn, chip lọc có chấm màu, thẻ số liệu): xám chưa làm · vàng chờ · xanh dương đang đi · xanh lá xong · cam hoàn / chậm · đỏ huỷ / sự cố.
  Đơn hàng: 4 thẻ (Tổng đơn · Chưa gửi · Đang vận chuyển · Giao thành công) + chip Tất cả · Cần chú ý · Chờ kho nhận · Đang chuẩn bị · Đã gửi VC · Đang giao · Đã giao · Hoàn · Huỷ.
  Vận đơn: 4 thẻ như web Nhất Tín (Tổng vận đơn · Chờ lấy hàng · Đang xử lý · Giao thành công) + chip có màu.
- **Bước Kho xác nhận** (bước 2 phiếu): đơn mới = "Chờ kho nhận"; kho bấm "✓ Xác nhận nhận đơn" (kèm ghi chú: thiếu mã nào, hẹn ngày…) hoặc nút "Nhận đơn" ngay trên dòng danh sách
  → "Kho đã nhận" (`vh_don.buoc = 'da_nhan'`). Không bắt buộc: đóng / khai mã từ Chờ kho nhận vẫn được (quét ghi chú HĐ / ghép vận đơn vẫn đẩy thẳng sang Đã gửi VC).
- **Đóng hàng**: ô Số kiện (1–999) + Người kiểm → `vh_don.so_kien`, `nguoi_kiem`. Vận đơn Nhất Tín có `package_no` → `vh_vd.so_kien`; phiếu hiện "đã gửi x/y kiện".
- **Đủ trường Nhất Tín** → `vh_vd.nt` (jsonb): cân, cân quy đổi, kích thước, số kiện, dịch vụ, HTTT, COD, từng loại phí, YC khi giao, nội dung hàng, ngày lấy / giao / dự kiến,
  tên + địa chỉ + quận / tỉnh người gửi / nhận, người nhận ký, link ảnh hãng. Hành trình lưu thêm tỉnh / quận riêng. Đã kéo bù 72/73 vận đơn cũ (1 mã hãng chưa thấy).
  API KHÔNG có: ngày tạo vận đơn, nhân viên giao, bưu cục giao. "Tổng cước" = total_fee − cod_fee (như web Nhất Tín).
- **Ai xem gì — từ 15/12 chiều MỌI VAI XEM HẾT** (anh: "xem được hết nhé, cứ mở hết ra t xử lý sau"; `supabase-schema-vh-mo-xem.sql`): Thủ kho / mã chung thấy như Quản lý —
  tên khách đầy đủ, mã KH, tiền đơn, tên + địa chỉ người nhận, COD, phí, tổng cước. Quyền GHI không đổi. SĐT người nhận: hãng che toàn bộ, app không lưu.
  Khoá lại sau: đổi `v in ('kho', 'nv')` về `v = 'nv'` trong file đó (+ `xemHet()` trong index.html).
- **Bảng kẻ cột / kẻ hàng như web Nhất Tín** (anh gửi ảnh danh sách vận đơn Nhất Tín: "chia cột chia hàng chuẩn ra cho dễ nhìn"): mỗi ô có kẻ dọc, dòng kẻ ngang, đầu bảng nền xám.
  Bảng vận đơn: STT · Mã + nhãn · Đơn Kiot · Tổng cước · Người gửi · Người nhận · Địa chỉ nhận · Hành trình mới nhất · Dịch vụ / hàng hoá · HTTT · Tiền thu hộ · Thao tác
  (cột danh sách < 1320px bỏ Người gửi, < 1200px bỏ Địa chỉ nhận, < 900px bỏ thêm như cũ, < 600px thành thẻ).
- **Menu trái tự thu** (anh: "cột bên trái auto ẩn đi, để phần lộ ra bé thôi"): máy tính mặc định chỉ cột biểu tượng 64px, rê chuột vào bung ra đè lên trang; ☰ = ghim mở (nhớ trên máy).
- **Trang chi tiết vận đơn giống web Nhất Tín**: đầu trang mã + nút Chép + nhãn, mã tham chiếu / ngày giao dự kiến; khối người gửi → người nhận; "Thông tin thanh toán (ĐVT: VNĐ)";
  "Thông tin dịch vụ & hàng hoá"; thẻ Ghép đơn Kiot; bảng "Hành trình đơn hàng" Thời gian · Vận hành · Tỉnh thành · Quận huyện (dòng mới nhất tô vàng).
  Danh sách vận đơn: STT · Mã + nhãn · Đơn Kiot · Người nhận · Hành trình mới nhất · Dịch vụ / hàng hoá · HTTT · (Tiền thu hộ · Tổng cước: Quản lý) · Tra cứu.
- **Cảnh báo "Cần chú ý"** (`vh__canh_don`, `vh__canh_vd`): sự cố / không phát được / huỷ / lỗi lấy (đỏ) · thiếu kiện (so với số kiện kho ghi) · quá ngày giao dự kiến ·
  Nhất Tín: gửi > 4 tiếng hãng chưa lấy · đang đi mà 24 tiếng không đổi trạng thái · chưa gửi quá 1 ngày.
- **Bảng kê bàn giao** (nút "In bảng kê" thanh trên, `vh_bang_ke`): chọn ngày + hãng → các đơn chuyển sang Đã gửi VC trong ngày (theo giờ VN, lọc theo cơ sở đang chọn):
  STT · mã đơn · mã vận đơn · khách · điểm đến · số kiện (kho chưa ghi thì lấy số hãng báo, ghi "theo hãng") · dải số kiện · thực nhận · ghi chú + ô ký 2 bên. Tên khách che bớt với vai Thủ kho.

## 3g. Luồng 8 bước theo bộ tin nhắn nhóm "THT - Hệ Thống" (15/12/2026 — `supabase-schema-vh-8buoc.sql`, Edge `vh-api`, `index.html`)
- Bước đơn (`vh_don.buoc`): `cho_dong` 01 Yêu cầu xuất (vàng) → `da_nhan` 02 Tiếp nhận (xanh dương) → `dieu_chuyen` 03 (nâu) → `da_dieu_chuyen` 04 (trắng)
  → `da_dong` 05 Đã đóng (cam) → `da_dat_vc` 06 Đặt vận chuyển (xanh ngọc) → `da_gui` 07 Bàn giao VC (xanh lá) → `dang_giao` / `da_giao` (hãng báo) → `khach_nhan` 08 Khách nhận đủ (tím).
  `hoan` đỏ, `huy` (Kiot huỷ) xám. 03–04 chỉ hiện khi kho tích "Cần điều chuyển" lúc tiếp nhận; không thì ghi "Không cần điều chuyển".
- Thông tin từng bước lưu `vh_don.ct` (jsonb, ghép theo khoá): `yc` (hãng, ai trả cước, COD, ngày xuất, ghi chú) · `nhan` (QL kho, phân công, điều chuyển, từ cơ sở, dự kiến xong) ·
  `dc` (mã DC, từ → về, hàng – SL, thực hiện, yêu cầu, hạn) · `dc_xong` (x/y, kiểm nhận, KT cập nhật phần mềm) · `dong` (người đóng; số kiện + người kiểm vẫn ở cột riêng) ·
  `dat_vc` (cước, ai trả, COD, dự kiến lấy; hãng + mã vận đơn ở cột riêng) · `ban_giao` (kiện, người bàn giao, xác nhận tài xế) · `nhan_hang` (x/y kiện, tình trạng, NVKD, giờ).
  Nhật ký `vh_buoc.ct` giữ bản ghi từng lần; lưu lại 1 bước đã qua hiện "Cập nhật: <bước>".
- Ảnh / video theo bước (`vh_tep.giai_doan`): yc, dieu_chuyen, dc_xong, dong, dat_vc, gui, nhan, van_de. **Kèm định vị**: lúc tải, trang xin vị trí máy (không cho vẫn tải được)
  → `vh_tep.vi_do / kinh_do`; ô ảnh có nút "Vị trí" mở Google Maps.
- **Phát sinh vấn đề**: `vh_don.van_de` {nd, so_lieu, de_xuat, nguoi, luc} — khung đỏ trên cùng phiếu tới khi bấm "Đã xử lý xong"; không đổi bước đơn. Chip + thẻ "Vấn đề".
- Cảnh báo thêm (`vh__canh_them`): vấn đề đang mở; **trễ hẹn** = quá "dự kiến hoàn thành" (02) khi chưa đóng, quá hạn điều chuyển (03), quá giờ dự kiến lấy + 1 tiếng (06).
- Vai tài khoản thêm **Kinh doanh** (`kd`), **Kế toán** (`kt`). Hiện mọi vai ghi được mọi bước (anh: "cứ mở hết ra"); nhãn bộ phận trên từng bước chỉ để biết bước của ai.
  Khoá theo vai sau: kiểm `tk.vai` trong `vh_cap_nhat` theo khoá ct.
- Nhất Tín: đơn ở 06 / 07 / đang giao tự sang Đang giao / Hãng đã giao theo hãng; 08 do Kinh doanh bấm (hãng báo giao chưa phải khách nhận đủ). Bảng kê bàn giao bỏ đơn trước 07.
- Máy tính (≥ 1000px): chữ nhỏ + nhẹ hơn (13,5px, bớt đậm), danh sách rộng hết màn (bỏ giới hạn 1480px) — anh so với web Nhất Tín "nhìn gọn mà vừa đủ", "rộng hơn mình". Điện thoại giữ nút to.

## 3h. GHN + Viettel Post tự cập nhật trạng thái (17/12/2026 — `supabase-schema-vh-hang.sql`, Edge `vh-api`, `index.html`)
- Anh 17/12: "có" (làm tự cập nhật cho GHN + Viettel Post). **Tài khoản hãng (anh nói 17/12):** Nhất Tín = Shidai (công ty) · GHN = token Shidai (công ty) · Viettel Post = Hiền Thuỷ.
- **Mã chung:** `vh_vd` dùng cho mọi hãng (`hang_vc` nhattin / ghn / viettelpost). `vc_tt_id` GIỮ BỘ MÃ NHẤT TÍN làm mã chung (2 chờ lấy · 3 đã lấy · 15 đang vận chuyển ·
  13 đang giao · 7 không phát được · 11 sự cố · 4 đã giao · 9 đang hoàn · 10 hoàn xong · 6 huỷ) — Edge đổi mã hãng về bộ này → màu, cảnh báo, chuông, tự chuyển bước đơn dùng chung.
  `vc_tt` = chữ của hãng, mã gốc ở `nt.hang_tt`. `nt` dùng tên khoá kiểu Nhất Tín (receiver_name, cod_amt, weight kg…). KHÔNG lưu SĐT (kể cả SĐT bưu tá / bưu cục).
- **GHN** (API chính thức, secret `VH_GHN_TOKEN` ← `GHN_TOKEN`, đẩy bằng `scripts/dat-secret-hang.js`): `POST /v2/shipping-order/detail {order_code}` → trạng thái + log + người gửi / nhận,
  COD, cân, dịch vụ, ngày lấy / dự kiến / giao; quận → tỉnh lấy từ master-data GHN. Hỏi giống Nhất Tín: lịch `vh-keo-nhattin` mỗi giờ phút 07 (giờ VN cũng phút 07) + nút "Cập nhật từ hãng"
  + ngay khi kho khai mã. GHN: ready_to_pick/picking→2 · picked→3 · storing/transporting/sorting→15 · delivering→13 · delivered→4 · delivery_fail→7 · waiting_to_return…returning→9 ·
  returned→10 · cancel→6 · exception/damage/lost/return_fail→11. Thử 17/12 bằng mã giả: lịch gọi GHN ra "GHN chưa thấy mã vận đơn này" (đúng). CHƯA thử mã thật.
- **GHN từ 31/12: 2 tài khoản + chạy vùng Seoul.** Token chỉ tra được vận đơn của đúng tài khoản tạo đơn → app thử lần lượt Shidai (`VH_GHN_TOKEN`) rồi Chánh Tâm (`VH_GHN_CT_TOKEN` ← `GHN_CT_TOKEN`, cửa hàng 5276130); thêm tài khoản thì thêm vào `GHN_KHOA` trong Edge + `dat-secret-hang.js`. `vh-api` ở Singapore gọi GHN luôn hết giờ → `ghnVung` tự gọi lại chính nó ở `ap-northeast-2` (việc `ghn_mot`, khoá Vault); Nhất Tín vẫn Singapore.
- **Viettel Post** (KHÔNG có API tra theo mã — chỉ webhook): `vh-api` nhận gói `{DATA, TOKEN}`, TOKEN = secret `VH_VTP_WEBHOOK` (← `VTP_WEBHOOK_SECRET` trong vh-keys.local.txt, tạo ngẫu nhiên 17/12).
  Trả lời ngay (VTP đòi < 1 giây; đo ~0,1 giây), ghi ở nền. Mỗi gói = 1 mốc gộp vào hành trình; mốc về lệch thứ tự (cũ hơn) chỉ thêm hành trình, không đè trạng thái.
  Gói "Kiểm tra kết nối" của VTP (mã 123456789101112) chỉ trả OK. Vận đơn VTP mới tự thêm vào trang Vận đơn (nguồn "Hãng đẩy về"), tự dò ghép đơn Kiot khi có COD + ngày lấy.
  VTP: <105 →2 · 105→3 · 500/508/550→13 · 501→4 · 502/505/515→9 · 504→10 · 506/507→7 · 101/107/201/503→6 · còn lại 200–5xx→15. Lưu thêm bưu tá (tên), chỉ tiêu, ảnh giao hàng (POD).
  **Webhook ĐÃ CÀI 17/12** (em cài bằng token Quản lý token, qua `POST partner.viettelpost.vn/v2/user/approvedWebhook {URL, SECRET}` — đọc trước `user/webhookInfo`: đang TRỐNG, không đè gì).
  URL = `https://bcrpxfvvjsjpvbksqzls.supabase.co/functions/v1/vh-api`. **Mỗi TK VTP chỉ 1 URL** — sau này ai cài URL khác trên partner là app mất trạng thái VTP.
  Webhook đẩy MỌI đơn của TK Hiền Thuỷ (5 kho: Gốm Oánh Hà, Chị Thúy, Kho Shidai, Chánh Tâm, Đồ Thờ Hiền Thuỷ) → trang Vận đơn sẽ có cả vận đơn không phải đơn DH Kiot (chip "Chưa gắn đơn").
  Thử 17/12 bằng gói giả (mã VHTHU1712, GHNTHU1712 — đã xoá): sai mã → 401; đúng → ghi trạng thái, hành trình 2 mốc, không có SĐT; ghép không gắn nhầm đơn thật.
  Còn có (chưa dùng): `order/list-data-push-his?orderNumber=` (lịch sử gói đã đẩy) + `order/re-push-message-with-file` — nếu lỡ mất gói thì xem lại.
- Trang: menu "Vận đơn" (bỏ chữ Nhất Tín), bảng ghi tên hãng dưới mã, Tra cứu / "Tra trên web" theo đúng hãng; VTP không có nút "Cập nhật từ hãng". Dán mã ở trang Vận đơn vẫn là mã Nhất Tín.
- Thử API: `scripts/ghn-thu.js [mã]` (GHN), `scripts/vtp-thu.js` (VTP, đổi token qua LoginVTP). Token Quản lý token VTP (`VTP_TOKEN`) chỉ dùng cho script thử + cài webhook, Edge không cần.

## 3i. Danh sách nhân sự để CHỌN (17/12/2026 — `supabase-schema-vh-nhan-su.sql`, `index.html`)
- Anh 17/12 gửi ảnh "DANH SÁCH NHÂN VIÊN" — "tất cả khối vận hành và kế toán" → bảng riêng `vh_nhan_su` (16 người: Kho Shidai 4, Hiền Thủy 4, Chánh Tâm 3, BP Sales 2, Phòng Kế toán 3). Không mượn `kt_nhan_su` (trống).
  Tên đọc từ ảnh mờ, đã đối chiếu tên Sale trên Kiot / tài khoản kế toán; CHƯA chắc: Nguyễn Tân Hảo (Tấn?), Vũ Mạnh Cường, Nguyễn Quang Duy, các mã THT.
- Hàm: `vh_ns_ds(p_ma, p_het)` (mọi vai đọc; p_het = cả người đã ngừng, chỉ Quản trị) · `vh_ns_luu(...)` (chỉ Quản trị: thêm / sửa / ngừng).
- Phiếu: ô người thành ô CHỌN, nhóm theo đơn vị (khối Kế toán lên đầu ở ô "Kế toán cập nhật"): Quản lý kho (02), Thực hiện / Yêu cầu (03), Thực hiện / Kiểm nhận / KT cập nhật (04), Bàn giao (07), Xác nhận NVKD (08 — điền sẵn Sale của đơn nếu có trong danh sách).
  Phân công đóng hàng (02): chọn NHIỀU người (thẻ tên + "+ thêm người"), vẫn lưu chuỗi "A, B" như cũ. Bước 05 Đóng hàng / Kiểm hàng: GÕ ĐƯỢC + gợi ý tên (anh 16/12 "phần này gõ được").
  Tên đã ghi trước mà không có trong danh sách vẫn giữ (hiện "(đã ghi)"). Điền sẵn người đang đăng nhập CHỈ khi tên trùng danh sách — đăng nhập mã chung thì để trống, phải chọn.
- Quản trị: menu ☰ / cột trái → "Danh sách nhân sự" để thêm / sửa / ngừng (người ngừng không hiện trong ô chọn).
- Phiếu 01: danh sách hàng > 4 mặt thì thu gọn còn 4, nút "Xem đủ N mặt hàng" / "Thu gọn".

## 3j. 6 đề xuất Jaycie + cột STT (21/12/2026 — `supabase-schema-vh-jaycie.sql`, Edge `vh-api`, `scripts/dat-secret-kiot.js`, `index.html`)
- **App tự đọc API Kiot (CHỈ ĐỌC)** — anh 21/12 cho phép. Secret `VH_KIOT_CLIENT_ID/SECRET/RETAILER` (chép từ khoá app MKT trên máy anh bằng `scripts/dat-secret-kiot.js`, không in).
  Edge `vh-api` việc `kiot_cron` (pg_cron `vh-kiot-chuyen` phút 3/18/33/48 mỗi giờ, giờ VN cũng vậy) + việc `kiot_chuyen` (nút "Tải lại từ Kiot", ≥ 60 giây / lần): đọc `/transfers` đổi từ mốc − 15 phút → bảng `vh_kiot_chuyen` (+ mốc `vh_kiot_moc`). Lần đầu lấy 60 ngày: 197 phiếu.
- **Loại đơn** `vh_don.loai`: `khach` (đơn gửi khách, như cũ) | `nb` (điều chuyển nội bộ = 1 phiếu chuyển hàng Kiot, mã TRF…). Bộ lọc "Loại đơn" + nhãn NỘI BỘ ở dòng / phiếu.
- Hộp "+ Đề xuất đơn hàng mới" có 2 thẻ: **Đơn gửi khách** (chọn **Kho đóng / Cửa hàng tự đóng** → `ct.yc.noi_dong`) | **Điều chuyển nội bộ** (`vh_tim_chuyen`: trống = phiếu tạm / đang chuyển; lọc cơ sở đến; `vh_len_nb`).
- **Cửa hàng tự đóng**: bỏ 02–04, đơn đi thẳng 05 (bộ phận ghi "Cửa hàng"), rồi 06 kế toán đặt VC, 07 cửa hàng bàn giao, 08 KD. Nhãn "CỬA HÀNG ĐÓNG"; dòng không có nút "Tiếp nhận".
- **Phiếu nội bộ**: 01 thông tin phiếu Kiot (tuyến, trạng thái Kiot, cho đơn khách nào, bảng hàng SL gửi / đã nhận) → 02 kho tiếp nhận → 05 soạn / đóng → 07 bàn giao chuyển đi (không hãng) → 08 cơ sở nhận:
  **Kiot báo "Đã nhận" thì app tự chốt 08** ("Kiot (tự động)"), hoặc bấm tay. 03 / 04 / 06 bỏ.
- **Đơn khách cần điều chuyển**: 02 chỉ còn ô tick "Cần điều chuyển" (bỏ ô gõ cơ sở). 03 = **gắn phiếu chuyển hàng Kiot** (nút "+ Gắn phiếu chuyển hàng Kiot" → mở thẻ nội bộ lọc sẵn cơ sở đến; chưa gắn thì không xác nhận được). 04 hiện trạng thái Kiot từng phiếu, kho bấm "Hàng đã về kho".
- **Cột "Ngày tạo"** ở danh sách = ngày tạo (đề xuất) trên app, sắp mới nhất trước. Anh 21/12: "ngày tạo trên app, bỏ ngày đặt đi" → bỏ dòng ngày đặt Kiot (ngày đặt vẫn ở cột Khách hàng + phiếu đơn). Cột STT ở danh sách có từ trước; **thêm STT ở bảng hàng**.
- **Bảng hàng** (bước 01): STT · Mã · Tên · SL (+ Đơn giá / Thành tiền cho Quản lý; phiếu nội bộ: Đã nhận), cuộn trong khung, đầu bảng đứng yên. Nút **"Mở đơn trên Kiot ▶"** (`sieuthidotho285.kiotviet.vn/man/#/Order?Code=DH…`) và **"In danh sách hàng"** (STT, ô Đã soạn, ký Người soạn / Người kiểm).
- **Tem đổi theo mẫu Thinh Ho 24/12** (thay nội dung dòng dưới): tên cơ sở · KIỆN 01/N · mã đơn · mã vạch `<đơn>-01` · Người nhận · Địa chỉ (chỉ tỉnh) · Ngày đóng hàng. BỎ mã vận đơn, NVKD, ghi chú, dòng nhắc (hãng có tem riêng). Mã trên tem `-01` theo mẫu, mã kiện trong CSDL vẫn `-K01`.
- **In tem dán thùng** (bước 06 / 07; phiếu nội bộ 05 / 07): 100×150 mm, mỗi kiện 1 tem "Kiện 01/N", mã DH + mã vận đơn có **mã vạch Code 128** (tự vẽ, không gói ngoài), gửi từ, người nhận + tỉnh (KHÔNG SĐT / địa chỉ), NVKD, ghi chú xuất, ngày đóng.

## 3k. Đợt 2 góp ý Jaycie — tách cơ sở, in phiếu yêu cầu xuất kho (21/12/2026 — `supabase-schema-vh-coso.sql`, `index.html`)
- Anh gửi ảnh tin Jaycie 21/12 (6 ý): (1) tách giao diện đơn chờ vận hành từng nơi (kho / Chánh Tâm / Hiền Thuỷ) thành "thư mục bên ngoài", **vận đơn cũng tách từng cơ sở vì pháp lí khác nhau**;
  (2) đề xuất đơn mới tách 3 cơ sở; (3) cột Ngày tạo thêm năm, giờ xuống dòng; (4) cột riêng "điều chuyển nội bộ hay đơn gửi khách";
  (5) nút mở đơn Kiot chỉ ra màn tổng quan → chọn cách đơn giản hơn: vào thẳng phiếu trên Kiot để in, hoặc **in trên app theo mẫu phiếu yêu cầu xuất kho của Kiot**; (6) hàng thẻ tổng đơn → cần chú ý → chưa bàn giao… to, full ngang màn, ô mũi tên.
- Làm: **dải thư mục cơ sở** trên đầu trang Đơn hàng + Vận đơn (Tổng kho Shidai · Chánh Tâm · Hiền Thủy · [Chưa rõ cơ sở] · Tất cả, có số; nhớ trên máy: `vh_cs` đơn, `vh_cs_vd` vận đơn). Bỏ ô "Cơ sở" trong Bộ lọc.
  Cơ sở của vận đơn = chi nhánh Kiot của đơn đã gắn; **chưa gắn đơn = "Chưa rõ cơ sở"** (55/78 lúc làm). `vh_vd_ds` thêm `p_cs` ('?' = chưa rõ) + trả `cs`.
  Hộp đề xuất: chọn cơ sở trước (mặc định = thư mục đang mở); đơn khách chỉ tìm đơn Kiot của cơ sở đó (`vh_tim_kiot` + `p_cs`), điều chuyển chỉ phiếu XUẤT từ cơ sở đó (`vh_tim_chuyen` + `p_tu`; gắn phiếu cho đơn khách vẫn lọc cơ sở đến).
  Cột Ngày tạo "21/12/2026" + giờ dòng dưới; cột **Loại** (Gửi khách / Điều chuyển nội bộ, + "Cửa hàng đóng"). 5 thẻ số liệu trang Đơn hàng = **ô mũi tên** nối nhau, kín ngang, chữ to (điện thoại trượt ngang).
  (5) chọn **cách 2**: nút "In phiếu yêu cầu xuất kho" (phiếu nội bộ: "In phiếu xuất kho điều chuyển") — đầu phiếu cơ sở + số = mã DH + ngày, khách / khu vực / NVKD / hãng / ngày xuất / nơi đóng / ghi chú,
  bảng STT · Mã · Tên · SL yêu cầu · SL thực xuất · Ghi chú, 4 ô ký (Người lập · Thủ kho · Người kiểm · Người nhận / vận chuyển). Không in SĐT / địa chỉ đầy đủ. **Bỏ link "Mở đơn trên Kiot"** (không vào thẳng đơn được).

## 3l. Đợt 3 Jaycie — Đang treo + thanh 8 bước, tài khoản (21/12/2026 — `supabase-schema-vh-treo.sql`, `index.html`)
- Jaycie: "Phần tổng đơn này khi đã thực hiện đóng hàng xong thì cho biến mất … để khi mở màn hình ra cái mỗi cơ sở biết ngay có bn đơn đang treo"
  · "các bước này sẽ phải tương ứng với 8 bước mình đã chốt đúng chưa" · "em cho tạo account đi để c brief trainning test luôn".
- **Đang treo = bước 01–04 (chưa đóng hàng)**. Trang Đơn hàng mở ra mặc định lọc Đang treo; thanh thẻ: [Đang treo] → 01 Yêu cầu xuất → 02 Tiếp nhận → 03 Điều chuyển → 04 Đã điều chuyển
  → 05 Đóng hàng → 06 Đặt VC → 07 Bàn giao VC (gồm hãng đang chở / hãng báo đã giao) → 08 Khách nhận · [Cần chú ý] tách riêng cuối hàng. Đóng hàng xong đơn rời "Đang treo", sang ô 05.
  Số trên thẻ thư mục cơ sở = số đơn ĐANG TREO của cơ sở. "Tất cả giai đoạn" vẫn chọn ở ô Giai đoạn.
- **Bước 01–06 luôn hiện đủ, không theo khoảng ngày** (đơn treo lâu không bị khuất); 07, 08, hoàn, huỷ theo khoảng ngày. `vh_ds`: p_buoc mới `treo`, `bg`; trả thêm `treo`; `cs[].so` = đang treo, `cs[].tong` = tổng.
- **Tài khoản (21/12)**: 16 nhân sự `vh_nhan_su` + `jaycie` = 17 tài khoản, tên đăng nhập = mã nhân sự viết thường (tht25…), mật khẩu ngẫu nhiên 8 ký tự,
  danh sách + mật khẩu CHỈ ở `vh-tk.local.txt` máy anh (gitignore). Vai: QL kho / QL cửa hàng = Quản lý; NV kho / cửa hàng = Thủ kho; BP Sales = Kinh doanh; Kế toán = Kế toán; Jaycie = Quản lý.
  (kd / kt / nv khi đăng nhập đều là quyền "Quản lý" — xem tiền; Thủ kho xem địa chỉ giao, không xem tiền.) Thử đăng nhập 5 tài khoản OK, đã xoá phiên thử.

## 3m. Giao vận nội bộ (21/12/2026, anh duyệt "aukle" — `supabase-schema-vh-giao-van.sql`, `index.html`)
- Jaycie: "có cả trường hợp nhân sự nội bộ của mình đi giao trực tiếp cho khách … tách thêm 1 mục giao vận để nắm lịch".
- Bước 06: hãng **"Nội bộ giao (nhân sự shop)"** (mã cũ `tugiao`) → hiện ô **Người đi giao** (chọn nhân sự, bắt buộc), **Hẹn giao lúc**, **Xe / ghi chú chuyến giao**; ẩn Mã vận đơn + Dự kiến lấy hàng.
  Lưu trong `vh_don.ct.dat_vc` (nguoi_giao, hen_giao, ghi_giao) — không thêm bảng / cột. Bước 07: ô "Người đi giao nhận hàng" (mặc định người giao).
  24/12 (anh: "nội bộ giao thì xem thông tin nào k cần lọc đi"): chọn Nội bộ giao thì ẩn và KHÔNG lưu Cước đặt, Thanh toán cho hãng, Bên chịu phí; ẩn khung Vận đơn đính kèm (đã có ảnh thì vẫn hiện), khối trạng thái hãng ở 07. Giữ COD. Hộp Thêm / Sửa / Thay vận đơn cũng vậy.
- Menu mới **Giao vận nội bộ** (`#/gv`, menu trái + đáy điện thoại): thư mục cơ sở (số = chuyến chưa giao xong), thẻ Tất cả · Chưa hẹn giờ · Quá giờ hẹn · Chờ xuất đi (≤06) · Đang đi giao (07) · Đã giao (08),
  thời gian Hôm nay / Ngày mai / 7 ngày tới / 7 ngày qua / Tuỳ chọn, lọc Người đi giao. Danh sách nhóm theo ngày hẹn (giờ hẹn · mã + trạng thái · khách · địa chỉ · ghi chú · người giao · kiện · thu hộ).
  Đơn chưa giao xong mà chưa hẹn giờ / quá hẹn LUÔN hiện trên cùng. RPC `vh_giao_lich` (tối đa 62 ngày, 300 dòng; vai "xem" không thấy địa chỉ / thu hộ).

## 3n. Xoá phiếu (21/12/2026 — `supabase-schema-vh-xoa-don.sql`, `index.html`)
- Anh: "cho nút xóa phiếu cho chính người tạo vs acc admin nhé". Nút **Xoá phiếu** cuối cột các bước của phiếu; chỉ hiện cho tài khoản Quản trị hoặc tài khoản có tên = người đề xuất.
- Máy chủ (`vh_xoa_don`) kiểm lại: Quản trị, hoặc đúng tài khoản đã tạo phiếu (`nguoi_id` dòng nhật ký đầu = `tk:<nick>`). **Vào bằng mã chung không xoá được** (không biết ai tạo). Đơn MẪU không xoá.
- Xoá = chép phiếu + nhật ký + danh sách ảnh/video vào bảng `vh_don_xoa` (RLS, không ai đọc qua API) rồi xoá khỏi `vh_don/vh_buoc/vh_tep`. File ảnh/video trong bucket GIỮ; vận đơn giữ; Kiot không đụng.
  Khôi phục: lệnh SQL ở cuối file schema (đã thử chạy được trong giao dịch huỷ).
- Phiếu tạo bằng mã chung (vd DH002916, người tạo "Nhân sự") → chỉ Quản trị xoá được.
- Cảnh báo "quá N ngày chưa gửi" nay tính từ lúc **đề xuất vào app** (`len_luc`), không từ ngày đơn Kiot (`supabase-schema-vh-canh-de-xuat.sql`: `vh__loc`, `vh_don_ct`) — DH002916 (Kiot 17/10, đề xuất 21/12) trước báo "quá 65 ngày".

## 3o. Đợt 22/12 — cột ngày, đóng nhiều người, kích thước kiện, Lịch Chạy Đơn, nối hoa hồng (22/12/2026 — `supabase-schema-vh-gantt.sql`, `supabase-schema-vh-lich.sql`, `index.html`)
- Anh gửi ảnh danh sách việc 22/12: cột trang chủ (ngày khách cần nhận, ngày bàn giao vận chuyển, bỏ ảnh/video) · link đóng hàng với hoa hồng · đóng hàng chọn nhiều người · tóm tắt vị trí nhân sự · đóng hàng thiếu kích thước · mẫu bảng kê chuẩn · sản phẩm điều chuyển ở nhật ký 02 → 03 · sơ đồ Gantt.
- **Cột "Khách cần nhận"** = `ct.yc.ngay_can`, nhập ở hộp Đề xuất đơn hoặc bước 01; quá ngày mà chưa giao → đỏ "quá hẹn khách" (chỉ hiện ở danh sách, CHƯA vào chuông / Cần chú ý).
  **Cột "Bàn giao VC"** = lúc bàn giao thật (`vh__ngay_bg`: lần đầu sang 07 sau lần cuối ở 01–06); chưa bàn giao thì hiện "dự kiến" (dự kiến lấy hàng / hẹn giao nội bộ). Bỏ cột Ảnh/video (ảnh vẫn trong phiếu).
- **Hộp Đề xuất đơn** (`supabase-schema-vh-de-xuat-yc.sql`, `vh_len_don` + `p_yc`): CHỈ thêm ô "Khách cần nhận ngày" (không bắt buộc), bấm chọn đơn là tạo luôn. Máy chủ còn nhận `p_yc` nhưng trang không dùng.
- **Nút Xoá phiếu** chuyển từ cuối phiếu lên đầu phiếu, cạnh mã đơn (anh: "nút xoá đâu"); quyền giữ như mục 3n.
- **Bước 05**: người đóng = nhiều người, chọn hoặc gõ (`ct.dong.nguoi_dong` "A, B"); bỏ trống thì hỏi lại. Kích thước kiện `ct.dong.kich_thuoc` = [{sl, d, r, c (cm), kg}], mỗi dòng 1 cỡ, không bắt buộc; hiện lại ở bước 06 cho kế toán đặt VC.
- **Chức danh viết tắt** trong ô chọn (`vtChuc`: QL Kho, NV BH, GS CH, Giao vận, KT…); trang Danh sách nhân sự vẫn ghi đủ.
- **Hàng thiếu** khai ở 02 ("Thiếu: …") hiện ở bước 03 "Hàng cần điều chuyển" và ở dòng 03 trong nhật ký (chưa tới 03 thì vẫn ở dòng 02). Chỉ đổi chỗ hiển thị, dữ liệu giữ nguyên.
- **Lịch Chạy Đơn** (`#/lich`, RPC `vh_lich`, `supabase-schema-vh-lich.sql`) — thay sơ đồ Gantt làm sáng 22/12 (em hiểu sai ý). Lịch tháng như iPhone, mỗi ô ghi đơn + việc cần làm; bấm ngày → danh sách đơn hôm đó.
  Đơn nằm ở ngày hẹn của việc kế tiếp: 01–04 = sớm nhất (dự kiến đóng xong, yêu cầu xuất, khách cần) · 05–06 = dự kiến lấy hàng / hẹn giao, không có thì yêu cầu xuất / khách cần · 07 = khách cần / hãng dự kiến giao · hãng đã giao = hôm nay · xong = ngày xong (mờ).
  Quá hạn → dồn vào ô hôm nay, đỏ. Không có ngày nào → KHÔNG hiện (anh 22/12: "phần này chỉ là view hiển thị thôi, có lịch thì mới hiện"). Xem thử cách trình bày bằng dữ liệu giả: `#/lich-mau` (chỉ trên trình duyệt, không trong menu; anh duyệt xong thì gỡ hàm `lichMau`). Không gồm đơn mẫu + đơn huỷ.
- **Hoa hồng**: view `vh_dong_hang_kt` (chỉ postgres / service_role đọc): ma_dh, hoa_don[] (mã HĐ Kiot), chi_nhanh, noi_dong, buoc, so_kien, nguoi_dong[], nguoi_giao[] (chỉ khi nội bộ giao), dong_luc, ban_giao_luc.
  App Kế toán vẫn đang tính theo ghi chú Kiot — **phiên Kế toán phải tự đổi sang đọc view này** (repo khác, em không sửa).

## 3p. Cài lên màn hình chính — PWA (22/12/2026 — `manifest.json`, `sw.js`, `icon-*.png`, `index.html`)
- Lưu vào màn hình chính thì mở toàn màn hình. Nút "Thêm vào màn hình chính" là của trình duyệt; từ 28/12 có thêm thanh "Cài app" (`caiBar`) + nút trong mục Tài khoản: chỉ trình duyệt điện thoại, đã đăng nhập, chưa mở từ app đã cài. Android mở hộp cài của Chrome; iPhone / trình duyệt trong Zalo, Facebook hiện cách làm. Bấm ✕ thì thanh ẩn hẳn trên máy đó.
- `sw.js` chỉ lưu khung app (trang, icon, logo); không lưu dữ liệu đơn / khách / ảnh. Có mạng luôn lấy bản mới; mất mạng, quá 6 giây máy chủ chưa trả lời, hoặc quá 15 giây chưa tải xong mới dùng bản đã lưu.
- Đổi danh sách tệp lưu trong `sw.js` thì tăng số ở `KHO` (đang là `vh-khung-2`). Tiền tố bắt buộc `vh-khung-` vì tên miền dùng chung với app khác.
- **Icon điện thoại = hình hộp đơn hàng** (29/12, bản vẽ gốc `icon-hop.svg`, xuất ra `icon-hop-180/192/512.png` + `favicon-hop.svg` cho tab trình duyệt). Logo THT trong app (đăng nhập, đầu trang, menu) GIỮ nguyên. Đổi icon lần sau: đặt TÊN TỆP MỚI thì máy Android đã cài mới nhận ra; iPhone phải xoá app khỏi màn hình chính rồi thêm lại. Icon cũ (`icon-180/192/512.png`, `icon-maskable-512.png`, `favicon.svg`) còn để đó cho máy chưa cập nhật, xoá được sau 01/2027.
- Dùng khi mất mạng: mục 3aa. Thông báo đẩy: mục 3t.

## 3q. Bảng 12 cột, khoá bước 03–04, Báo cáo cuối ngày (23/12/2026 — `supabase-schema-vh-12cot.sql`, `index.html`)
- **Bảng Quản lý đơn hàng = đúng 12 cột ảnh anh gửi**: Mã đơn · Mã vận đơn + hãng · Ngày bàn giao · Khách + SĐT · Phường/Xã – Tỉnh · NVKD – cơ sở · Kiện + kg · Trạng thái + vị trí gần nhất · Thời gian VC · Cước + bên chịu · COD + đối soát · Thao tác (Xem, Tra cứu, In, Báo lỗi).
  Bỏ cột STT, Loại, Tổng tiền; Ngày tạo thành dòng nhỏ dưới mã đơn, loại đơn thành nhãn dưới mã. "Khách cần nhận" nằm trong cột Thời gian VC. Đơn 01 thì ô Tra cứu là nút Tiếp nhận. Khung 601–1099px trượt ngang; điện thoại thành thẻ, ô trống tự ẩn.
  Số liệu thêm: `vh__cot_them`. **SĐT che sẵn ở máy chủ (09xxx675)**, lấy `kiot_customers` rồi hoá đơn Kiot. Cước / cân / COD lấy hãng báo trước, chưa có thì lấy số kho / kế toán khai.
  **Đối soát COD** theo `payment_status` Nhất Tín: Chưa thu → Chờ đối soát (đã giao) → Đã đối soát + ngày. Vận đơn đã giao có COD được hỏi lại 1 lần / ngày trong 45 ngày. Hãng khác + nội bộ giao không có tin này nên dừng ở "Chờ đối soát".
- **Bước 03–04 chỉ Quản lý / Quản trị** (`vh__xem_dc`, đặt trong `vh__vai_ip`): Kinh doanh, Thủ kho, Kế toán, mã chung thấy đơn ở 02 rồi tới 05; máy chủ che trạng thái, phiếu, nhật ký, ảnh và chặn ghi. Đơn chờ điều chuyển thì ô 05 của họ ghi "Chờ Quản lý chuyển hàng về".
  Ô tick "Cần điều chuyển" ở bước 02 mọi vai vẫn thấy. Muốn mở thêm vai: sửa `t.vai in ('qt', 'nv')` trong `vh__vai_ip` + `vh__them_tep_sv` + `xemDc` ở index.html.
- **Báo cáo cuối ngày** (`#/bc`, RPC `vh_bao_cao`, chỉ Quản lý / Quản trị; điện thoại mở từ nút Tài khoản): theo cơ sở, trạng thái, nhân sự, danh sách đơn chưa bàn giao; chọn ngày nào cũng được, có In. Tính từ nhật ký, không phải nhập gì. Đơn nhiều người đóng: mỗi người đều được tính đơn đó.
- **Vá phân quyền 23/12 chiều** (`supabase-schema-vh-va-quyen.sql`, chạy SAU 12cot): đơn đang chờ điều chuyển (03, hoặc 02 có tick) thì vai khác không ghi được bước 05 trở đi; đơn đang ở 03–04 không kéo về 01 được; không gỡ được ảnh 03–04; phiếu TRF không hiện "cho đơn DH…" với họ. Ngoại lệ giữ nguyên: gắn vận đơn hãng đã lấy hàng (`vh_vd_gan`) vẫn đẩy đơn sang 07.
- **Mã chung = quyền Thủ kho** (không thấy 03–04, báo cáo). Đã bỏ nút "Đổi tên người cập nhật"; mã chung vẫn hỏi tên 1 lần khi ghi lần đầu trên máy.

## 3r. Phương án 3 — theo tài liệu "SHIDAI-IT-PA3" (23/12/2026 — `supabase-schema-vh-pa3-1/2/3.sql` chạy đúng thứ tự, SAU 12cot + va-quyen; `index.html`)
Thay mục 3q ở chỗ nào khác nhau. Trừ: **ngày tạo đơn vẫn là lúc đề xuất vào app (`vh_don.len_luc`)**, không phải ngày tạo gốc Kiot.
- **Trang Đơn hàng**: thanh đầu xanh than, 8 thẻ bước + thẻ Cần chú ý, 1 hàng lọc, thanh ngày (đơn · chờ đóng · chờ giao xe · chưa xuất đủ · quá hạn · Tỷ lệ xuất kho; bấm = lọc), bảng 13 cột đúng px tài liệu (dính tiêu đề + 3 cột đầu). Menu trái ẩn ở trang này, mở bằng ☰.
  RPC `vh_bang` (thay `vh_ds` cho trang này), `vh_don_them` (việc, kiện, vận đơn, lần giao, cảnh báo, sổ sửa), `vh_viec` (vận đơn, cước, COD, phân công, xử lý cảnh báo, chuyển việc, mốc, ghi chú báo cáo), `vh_bc` (báo cáo).
- **Kiện / vận đơn**: `vh_kien` (mã `<đơn>-K01` cố định), `vh_van_don`, `vh_kien_vd` (1 kiện 1 vận đơn hiệu lực, khoá ở CSDL), `vh_giao` (từng lần giao). 08 chỉ chốt khi kho giao đủ + khách nhận đủ nguyên vẹn; thiếu / hỏng / sai → "Lưu, giữ đơn mở".
- **Cước / COD**: cước đặt ≠ cước thực tế → cảnh báo lệch, Kế toán ghi kết quả. Hãng báo đã trả COD vẫn chỉ là "chờ đối soát"; Kế toán nhập thu, khấu trừ, thực nhận, mã giao dịch khớp mới "đã đối soát"; lệch thì bắt buộc người + hạn.
- **Cảnh báo** `vh_canh_so`, quét `vh-canh-quet` 5 phút / lần; mốc + giờ làm việc + ngày nghỉ sửa ở menu "Mốc cảnh báo" (Quản trị). Mặc định T2–T7 8:00–17:30, nghỉ 12:00–13:30 (tài liệu không cho giờ).
- **Quyền kiểm ở máy chủ**: KD 01, 08 · Kho 02, 03, 04, 05, 07 · Kế toán 04, 06, cước, COD · Quản lý mọi bước. **03–04 nay Kho + Kế toán thấy** (theo tài liệu); KD + mã chung vẫn không thấy. Mã chung = quyền Kho. Nhân sự bán hàng / CSKH có vai Kho được làm cả phần KD. Báo cáo: Quản lý / Quản trị.
  Sổ sửa cũ → mới: `vh_so_sua`. Khoá tài khoản / cho nghỉ thì hỏi chuyển việc đang mở trước.
- **Quy ước tính**: "đang soạn" = đã có ảnh / video đóng; "tạm dừng" = có phát sinh chưa xử lý và chưa bàn giao; đơn MẪU ghim đầu, không tính số. Cần chú ý lấy mọi ngày tạo và ghi rõ phạm vi.
- Mã sàn dài (DHSPE_…) hiện 2 dòng cho đủ mã. Lớp CSS `cam` là màn hình camera — KHÔNG dùng làm lớp màu chữ (dùng `chu-cam`).
- Sao lưu trước khi cài: `vh_don_bk_1223`, `vh_buoc_bk_1223`, `vh_vd_bk_1223` (xoá sau khi chạy ổn ~2 tuần).

## 3s. Cửa hàng tự đóng + tự vận chuyển (24/12/2026 — thông báo Ban Giám đốc, `supabase-schema-vh-tu-vc.sql` chạy SAU pa3-1/2/3, `index.html`)
- **Yêu cầu BGĐ**: đơn cửa hàng (Tổng kho SHIDAI, Chánh Tâm, Hiền Thuỷ) tự đóng + tự chở, rút còn 4 công đoạn nhưng giữ đủ 8 bước và lịch sử từng công đoạn. "Kiểm thử cả hai luồng và trình BGĐ duyệt trước khi triển khai chính thức".
- **Công tắc** `vh_cau_hinh` k=`tu_vc` (chưa có dòng = TẮT): tắt thì chỉ Quản trị thấy và chọn được; bật ở menu "Mốc cảnh báo" → "Mở cho cửa hàng". RPC `vh_tvc`.
- **Cách vận chuyển** `ct.yc.pt`: `hang` | `nhaxe` | `giao`, chọn khi "Cửa hàng tự đóng" ở hộp Đề xuất đơn hoặc bước 01. Đặt vận chuyển rồi thì không đổi được (Quản lý đưa về 01).
- **PA01 gửi nhà xe**: 01 KD → 05 cửa hàng đóng → 06–07 nhân viên đi gửi (1 biểu mẫu, nút XÁC NHẬN ĐÃ GỬI NHÀ XE, app tự cấp mã NB…) → 08 KD. Gửi thiếu kiện thì gửi tiếp được; đủ kiện mới chốt 08.
- **PA02 giao thẳng**: 01 KD → 05–06 cửa hàng chuẩn bị + phân công → 07 XÁC NHẬN XUẤT PHÁT → 08 XÁC NHẬN KẾT QUẢ GIAO HÀNG (giao đủ / một phần / không được + tiền). Một phần / không được = mở phát sinh, giao lại được; tiền cộng dồn từng lần ở `ct.thu`, Kế toán đối soát ở vận đơn như cũ. Trạng thái tiền mới `con_no` = Khách còn nợ.
- **02–04**: tự bỏ; cửa hàng bấm "Thiếu hàng, cần điều chuyển về trước" thì 02–04 hiện lại.
- **Quyền (máy chủ kiểm)**: phân công = nhân viên đúng cơ sở (không phải giao vận); gửi nhà xe = nhân viên đúng cơ sở kể cả giao vận; xuất phát + kết quả = đúng người được phân công; Quản lý / Quản trị làm hết.
- **Em tự đặt, BGĐ chưa nói rõ**: ảnh bắt buộc khi gửi nhà xe và khi khách nhận hàng (không giao được thì không cần); phải có SĐT nhà xe hoặc biển số; phải chọn bên chịu cước, shop chịu thì phải có số cước; phải có giờ hẹn giao; đơn nhà xe kiểu cũ cũng nằm trong tab Gửi nhà xe.
- **Giao vận nội bộ** (công tắc mở mới đổi): 3 tab + 6 màu theo quy chuẩn BGĐ, RPC `vh_tvc_lich`; chưa mở thì vẫn lịch cũ `vh_giao_lich`. Báo cáo cuối ngày có khối "Cửa hàng tự vận chuyển" + 1 câu trong bản chép Zalo.
- **Góp ý Thinh Ho 25/12** (`supabase-schema-vh-tvc-gop-y.sql`, chạy SAU tu-vc; thay chỗ nào khác các dòng trên):
  - Gửi chành xe: thẻ **03–04 Điều chuyển hàng** luôn hiện khi chưa đóng hàng (nút "Cần điều chuyển hàng về"), đóng xong mà không cần thì ẩn. Kinh doanh vẫn không thấy. Đơn giao trực tiếp giữ dòng "Thiếu hàng, cần điều chuyển về trước".
  - Ô chọn người đóng (mọi loại đơn) / người gửi / người đi giao: chia theo cơ sở (`nsOptCs`), cơ sở của đơn lên đầu, bỏ Kế toán, BP Sales nằm cuối. Người đóng vẫn gõ được tên ngoài ("Gõ tên khác…").
  - **Người gửi hàng**: `ct.dong.nguoi_gui` khai ở 05 (không bắt buộc), chốt lại ở 06–07 `ct.dat_vc.nguoi_gui` → phụ trách việc gửi, lịch giao vận, người bàn giao kiện.
  - Thẻ bước 06 bỏ chữ "Kế toán", chỉ ghi "Đặt vận chuyển"; quyền làm bước 06 KHÔNG đổi (Kế toán, Quản lý).
  - 07 giao trực tiếp có ảnh lúc xuất phát (thiếu thì hỏi lại, không chặn). 08: ảnh + thanh toán hiện sẵn: tiền mặt / chuyển khoản / chưa thanh toán / trả trước, có ngày giờ (`thu.luc_tt`, `thu.hen_ck_gio`).
    Lúc phân công không ghi số cần thu thì người giao ghi số tiền ở 08, số đó thành số cần thu (`thu.khai` = 1) để Kế toán đối soát.

## 3t. Thông báo đẩy ra điện thoại (28/12/2026 — `supabase-schema-vh-thong-bao.sql`, Edge `tb_gui`, `sw.js`, `index.html`, `scripts/dat-khoa-day.js`)
- **Yêu cầu Thinh Ho 28/12 (8 ý)**: báo khi phân công; bộ phận sau được báo khi bộ phận trước xong; chạy cả khi khoá máy / thoát app; bấm vào mở thẳng đơn; nhắc trước hạn + quá hạn; đã đọc / chưa đọc; chống trùng; thử thật iPhone + Android.
  Nguyên tắc: chỉ gửi đúng người phải xử lý. Lúc đào tạo 100% nhân sự phải bật và thử trên máy mình.
- **Ai nhận**: có người được giao → chỉ người đó. Chưa giao → bộ phận ở nơi giữ hàng: cửa hàng tự đóng = cửa hàng của đơn, "Kho đóng" = kho Shidai, có người phụ trách kho = đơn vị của người đó. Giao vận chỉ nhận việc bàn giao / đi giao. Kinh doanh = người bán trên Kiot, không khớp tài khoản thì bộ phận bán của cơ sở.
  Người tự bấm không nhận. `admin` không thuộc cơ sở nào → chỉ nhận khi được giao đích danh.
- **4 loại**: Bạn được giao · Việc mới · Sắp đến hạn (trước 30 phút; việc ngắn 7–10 phút) · Quá hạn / Cần xử lý (người phụ trách; việc kho thêm quản lý cơ sở; ngoài giờ làm thì đợi tới giờ làm). Trùng: `unique (nick, khoa)` + thẻ trên máy.
- Nội dung chỉ có mã đơn, cơ sở, việc, hạn; KHÔNG tên khách / SĐT / địa chỉ / tiền. Lỗi thông báo không chặn việc ghi đơn. Giữ 60 ngày.
- Bảng `vh_day` (máy đã bật), `vh_tb` (thông báo), `vh_tb_moc` (đơn đã báo tới đâu); trigger `vh_tb_don`, `vh_tb_canh` chạy cuối giao dịch; lịch `vh-tb-quet` 5 phút. Khoá VAPID ở `vh-keys.local.txt` + secret `VH_VAPID`: KHÔNG tạo lại, đổi khoá là mọi máy phải bật lại.
- **CHỈ điện thoại** (anh 28/12: "thông báo chỉ áp cho đt, k áp vào chrome"): trình duyệt máy tính không hỏi quyền, không đăng ký, bỏ luôn kiểu báo góc màn hình có từ 15/12; máy tính chỉ còn chuông trong trang. Máy chủ chặn máy tính đăng ký.
- Vào app trên điện thoại là hỏi bật thông báo luôn (anh 28/12: "giống các app mới down về"): hộp của app → bấm Bật → hộp xin quyền của máy. Để sau = mai hỏi lại.
- Chuông 2 thẻ: "Việc của tôi" (đọc / chưa đọc theo tài khoản, mở đơn = đã đọc) và "Cảnh báo" (chung). Ai đã bật: xem ở Quản lý nhân sự (mục 3v). iPhone: phải cài app ra màn hình chính (iOS 16.4 trở lên) mới bật được. Đăng xuất thì máy thôi nhận.

- **Máy nào chưa bật được thì tự báo lý do** (28/12): RPC `vh_day_bao` → bảng `vh_day_tt`, mỗi tài khoản 1 dòng: `cai` (chưa cài app / mở bằng Safari, Zalo), `chan` (đã bấm chặn), `chua`, `loi` (kèm lỗi). Hiện ở Quản lý nhân sự. iPhone mở bằng Safari: hộp hỏi có nút "Cách làm".

## 3aa. Dùng khi mất mạng (29/12/2026 — `supabase-schema-vh-ngoai-tuyen-2912.sql`, `index.html` khối "Dùng khi mất mạng", Edge `gan`)
- **Yêu cầu anh 29/12**: "xài bộ nhớ máy và hoạt động tạm thời offline… báo là đang ngoại tuyến nhưng vẫn cho thao tác, khi kết nối lại thì tự đẩy dữ liệu thay vì nhập lại".
- Làm được khi mất mạng: mở danh sách + đơn đã tải lúc còn mạng (điện thoại tự tải sẵn 12 đơn đầu danh sách), tìm trong đó, ảnh / video mọi bước, xác nhận 02, 05, 07 (kể cả giao tiếp kiện còn lại), 08. Việc khác cần mạng.
- Máy: IndexedDB `vh-ngoai` (`nho` bản lưu, `cho` việc chờ, `tep` ruột ảnh). Anh chốt 29/12: GIỮ SĐT + địa chỉ khách trong bản lưu ("cứ để ngta xem bt"). Bản lưu tách theo tài khoản, đăng xuất là xoá, quá 7 ngày tự xoá; việc chờ gửi thì giữ lại tới khi đúng tài khoản đó đăng nhập.
- Máy chủ: mọi lần bấm 02 / 05 / 07 / 08 (cả lúc có mạng) đi qua `vh_gui_cho`, mỗi lần bấm 1 mã (`vh_gui`, giữ 60 ngày) nên gửi lại không ghi trùng. Đơn đã đổi bước → `xung_dot`, không ghi đè, app báo đỏ. Hãng tự báo tiến độ (07 → đang giao) không tính là xung đột. Giờ ghi = giờ máy chủ trừ số giây đã chờ (không tin đồng hồ máy), nhật ký có dòng "Bấm lúc mất mạng, gửi lên …".
- Máy chủ bận (502–504, quá giờ) cũng dùng bản lưu + hàng chờ, nghỉ 1 phút mới tải lại để không dồn thêm.

- **Gửi ảnh / video ngầm (30/12, anh: "up lên nhanh nhất, hiển thị sau, tránh gián đoạn bước thao tác")**: có mạng thì ảnh / video cũng vào hàng chờ này rồi gửi ngầm, 2 làn: ảnh + xác nhận bước (3 tệp 1 lúc) đi trước, video đi sau. Bước không đợi video, trừ khi đơn chỉ có video mà máy chủ đòi ảnh / video (`sauVideo`).
  Nén video bằng bộ mã hoá của máy (`thu-vien/mediabunny-1.66.8.min.mjs`, giấy phép MPL-2.0, ghim phiên bản, đã đối chiếu mã băm npm): 720p, 25 hình / giây, ~1,2 Mbit/s, giữ tiếng; không được thì dùng cách phát lại cũ, vẫn không được thì gửi bản gốc. Gửi từng khúc 6 MB (TUS, link ký `/upload/resumable/sign`), kho không nhận thì gửi 1 lượt như cũ.

## 3u. Hướng dẫn sử dụng (28/12/2026)
- **Trong app**: trang `#/hd` (điện thoại: bấm tên mình → Hướng dẫn; máy tính: menu trái, nhóm Tài khoản, anh chốt 28/12). 26 bài chia 6 nhóm, tự lọc theo bộ phận đang đăng nhập, có ô tìm. KHÔNG có danh sách tài khoản (anh chốt 28/12).
- **Một nguồn chữ duy nhất**: `hd/noi-dung.json` + ảnh `hd/anh/*.webp`, dùng cho cả trang trong app lẫn bộ in A5. Đổi chức năng → sửa chữ ở đây, chụp lại ảnh, in lại.
- Chụp lại: `scripts/huong-dan/chup.js [tên ảnh…]` (danh sách ở `man.js`, dữ liệu giả ở `gia.js`, KHÔNG dùng đơn thật). Hình vẽ: `in-a5.js --anh`. In: `in-a5.js <thư mục>` ra 2 PDF + 3 PNG → chép vào `Desktop\Huong dan app Van hanh don`.

## 3v. Quản lý nhân sự (28/12/2026 — `supabase-schema-vh-quan-ly-ns.sql`, `index.html`)
- Anh: gộp tài khoản + danh sách nhân sự + thiết bị thông báo vào 1 chỗ, **chỉ admin (Quản trị) có**. Menu trái / menu tên mình → "Quản lý nhân sự". Thay cho 2 mục "Tài khoản & mã chung", "Danh sách nhân sự" và nút "Ai đã bật" ở chuông (Quản lý không còn xem được ai đã bật).
- Mỗi người 1 dòng, ghép nhân sự với tài khoản theo TÊN. 3 thẻ: Đang làm · Chưa bật báo · Đã nghỉ. Sửa = 1 form, lưu 1 lần bằng `vh_nguoi_luu` (lỗi 1 phần thì không ghi phần nào; chặn trùng tên, trùng tên đăng nhập). Bỏ tích Đang làm = khoá tài khoản, hỏi chuyển việc đang mở trước.
- **Ghi nhận thiết bị**: bấm Bật là ghi ngay; danh sách đang mở tự tải lại 10 giây / lượt. Người dùng tắt quyền trong Cài đặt máy → ghi nhận sửa lại khi họ mở app; gỡ app → sửa khi gửi lần kế mà hãng báo hỏng (404 / 410). Đổi mật khẩu hoặc khoá tài khoản → trigger `vh_day_go` gỡ mọi máy, máy còn đăng nhập mở app là tự nối lại. "Gửi được" = Apple / Google đã nhận, không chắc người đó đã xem.
- **Phân biệt máy**: form Sửa ghi đời máy + phiên bản, lần mở app gần nhất, nhãn "Máy này" (`vh_day.mota`, `mo_luc`). iPhone không cho web biết tên máy nên chỉ đoán nhóm đời theo cỡ màn hình; Android đọc được mã máy.
- Đổi tên người thì đơn cũ vẫn giữ tên cũ (việc giao theo tên). Mã chung đang tắt nên bỏ khỏi màn hình; nếu lỡ bật lại thì hiện nút Tắt.

## 3w. Phân quyền đúng người, đúng cơ sở (28/12/2026 — `supabase-schema-vh-phan-quyen.sql`)
- **Câu chuẩn (anh):** mỗi nhân viên chỉ được báo và chỉ bấm được việc của mình, không bị việc bộ phận khác làm phân tâm; Quản lý theo dõi được toàn bộ.
- **1 luật chung** `vh__chan(nick, đơn, bộ phận, phần việc)` → null = làm được, có chữ = lý do. Mọi hàm ghi (`vh_cap_nhat`, `vh_viec`, `vh_tvc_viec`, `vh_vd_gan`, `vh_len_don`, `vh_len_nb`, tải ảnh) đều đi qua; thêm hàm ghi mới thì gọi `vh__can(...)`.
  Thứ tự: Quản lý làm hết → đúng bộ phận → đã giao đích danh nhân viên nào thì chỉ người đó → chưa giao thì cả bộ phận ở cơ sở của đơn. Kho theo NƠI GIỮ HÀNG, Kinh doanh theo cơ sở bán, Kế toán mọi cơ sở. Giao vận chỉ phần bàn giao / đi giao hoặc đơn được phân công.
- ~~Người bán trên Kiot = chủ bước 01, 08~~ → từ 28/12 chiều là NGƯỜI ĐỀ XUẤT ĐƠN (mục 3x).
- **30/12 — mở quyền theo VỊ TRÍ** (`supabase-schema-vh-mo-quyen-3012.sql`, chạy sau mọi file 29/12; thay câu bước 06 chốt 28/12):
  - **Bước 06**: nhân viên kho / cửa hàng ở nơi giữ hàng + Kế toán + Quản lý. Gồm thêm / sửa / thay mã vận đơn, ảnh vận đơn. Đơn có người phụ trách kho (`nhan.ql`, `pt.kho`) là nhân viên thì chỉ người đó; người đóng hàng ghi ở bước 02 không khoá bước 06.
  - **Bước 05**: thêm giao vận ở nơi giữ hàng (Cường, Duy). Giao vận vẫn không làm 02, 03, 04, 06 trừ khi được giao tên.
  - **Ai làm được bước 06 thì làm trọn phần tiền** (`supabase-schema-vh-mo-tien-3012.sql`, anh chốt cùng ngày): cước thực tế, huỷ vận đơn, lệch cước, đối soát COD, 2 cảnh báo lệch. Thông báo đẩy bước 06 vẫn chỉ gửi Kế toán + Quản lý nơi giữ hàng; đơn hiện trong "Việc của tôi" của người làm được.
- **02/01/2027 — Bước 07** (`supabase-schema-vh-anh-kho-0201.sql`, chạy sau mo-tien-3012): ngoài người phụ trách ở bước 02 và Quản lý, làm trọn bước 07 còn có (1) người ghi ở ô "Bàn giao" của bước 07, (2) người được phân công ở bước 02, tính từ lúc đơn đã bàn giao. TRƯỚC khi bàn giao vẫn như cũ. Không đổi người nhận thông báo.
- **Sự cố**: ai cũng báo được; bấm xong / ghi đè chỉ người được giao xử lý hoặc Quản lý.
- **Trang Đơn hàng của nhân viên** mở ra là "Việc của tôi" (mọi ngày tạo, trễ nhất lên đầu, không bày số đếm / bộ lọc); "Tất cả đơn" xem hết. Gõ tìm thì tìm trong mọi đơn. Thẻ Cảnh báo ở chuông: nhân viên chỉ thấy cái mình phải xử lý.
- XEM thì chưa khoá: bấm "Tất cả đơn" vẫn thấy mọi cơ sở, tiền, COD (anh chốt 15/12).

## 3x. 25 góp ý 28/12 chiều (`supabase-schema-vh-gop-y-2812.sql` chạy SAU phan-quyen, Edge `kiot_moi`, `index.html`)
- **Quyền**: ai cũng xem đủ 8 bước; bước không phải của mình có ổ khoá. Bước 01, 08 = người ĐỀ XUẤT đơn (`vh_don.len_boi`; không có / là Quản lý thì tới người bán). Đơn cửa hàng tự đóng: người đề xuất làm được cả bước kho của đơn đó. Ai được phân công tên thì làm được việc đó. Kinh doanh = nhân viên cửa hàng.
- **02** nhãn "Quản lý kho/cửa hàng"; phân công đóng hàng → 05 lấy sẵn + báo "Bạn được giao".
- **03** 2 ô: `dc.xu_ly` người xử lý (phụ trách chính, qua lấy hàng; được báo, làm được 03 + 04) · `dc.ben_nhan` bên nhận điều chuyển (cửa hàng chuẩn bị hàng cho người đó, lấy sẵn nơi xuất của phiếu Kiot). Bên nhận hiện chỉ ghi tên, CHƯA gửi thông báo cho cửa hàng đó.
- **04** phải tích `dc_xong.da_nhan`. **05** đơn cửa hàng tự đóng: đủ ảnh / video, số kiện, người đóng, kích thước + cân nặng mới qua bước. Bỏ ô Người kiểm.
- **06** bỏ "Bên chịu phí cuối cùng"; hãng có API + có mã vận đơn thì khoá hãng, mã, thanh toán, cước thực tế, giờ khách nhận (COD, cước đặt, dự kiến lấy vẫn sửa được). **07** tách tên tài xế, bưu cục, SĐT.
- **08** hãng báo đã giao → đơn TỰ sang Khách nhận đủ (`nhan_hang.tu_dong`), vẫn để việc "Xác nhận" cho người đề xuất; thiếu / hỏng thì bấm "Khách nhận thiếu / hỏng", đơn mở lại và hãng báo lại cũng không tự chốt nữa.
- **Báo vấn đề**: 1 nút "Báo phát sinh vấn đề" ở cuối đơn như cũ, có ô chọn "Bước gặp vấn đề" (các bước của đơn đó, chọn sẵn bước đang làm; `van_de.buoc`). Thử đặt nút ở từng bước rồi anh cho bỏ. Phiếu tự vẽ lại thì giữ nguyên ô đang gõ.
- **Đơn Kiot mới**: Edge `kiot_moi` CHỈ ĐỌC Kiot (gõ đủ mã = hỏi đúng đơn đó; mở hộp đề xuất = đơn đổi 40 phút gần đây, cách ≥ 15 giây), giữ tạm ở `vh_kiot_don` (không có SĐT); đọc đơn qua `vh__ko()` = `kiot_orders` + đơn tạm.
- **Thông báo**: nút "Đã xử lý" ẩn thông báo / cảnh báo với riêng người bấm (`vh_tb.an_luc`, `vh_tb_an`), không đóng việc của đơn. Nút phụ này không thay cho làm việc.
- **Hồ sơ của tôi**: ảnh đại diện (`vh_tk_anh`), đổi tên (tên cũ giữ ở `ten_cu`, đơn đang có đổi theo). App Kế toán đọc `vh_dong_hang_kt` theo TÊN người đóng → đổi tên thì hoa hồng kỳ chưa chốt theo tên mới.
- **Ảnh / video**: video từ thư viện > 6 MB tự nén (720p, lâu bằng độ dài video, tối đa 5 phút; không nén được thì gửi bản gốc). Máy tính: nút Dán ảnh + Ctrl+V. Bước 01 bỏ ảnh / video.

## 3y. Báo đúng người, đúng lúc (28/12/2026 — `supabase-schema-vh-bao-dung-nguoi-2812.sql`, chạy SAU gop-y-2812)
- **Câu chuẩn (anh):** "trừ quản lý, ai việc nào làm đúng phần đấy, không bị overload thông tin. Và thông báo cover được phần họ cần làm kịp lúc để chuyển tới luôn".
- **1 luật cho cả thông báo lẫn "Việc của tôi"**: giao đích danh → chỉ người đó; chưa giao (hoặc mới ghi tên Quản lý) → cả bộ phận ở cơ sở của đơn. Quản lý cơ sở luôn được báo. Người vừa bấm không tự báo mình. QUYỀN bấm (`vh__chan`) có thể rộng hơn "Việc của tôi" (vd người đề xuất đơn cửa hàng tự đóng).
- Ai được báo: 01→ kho của đơn (Tiếp nhận) · 02→ người đóng được phân công, chưa phân công thì cả kho; cần điều chuyển thì báo "Lập phiếu" cho kho, người đóng CHỜ hàng về mới được báo · 03→ người xử lý + cửa hàng ở ô Bên nhận ("Chuẩn bị hàng điều chuyển") · 04→ người đóng · 05→ Kế toán + Quản lý kho · 06→ kho / người được giao đi giao · 07→ không ai (hãng tự theo dõi, sự cố mới báo Kế toán) · hãng báo giao xong→ người đề xuất.
- Nhắc trước hạn 30 phút; quá hạn báo 1 lần cho người đang giữ việc + Quản lý. Bài thử: đi hết 8 bước cho 6 loại đơn, so người được báo với "Việc của tôi" ở từng bước.

## 3z. 5 việc 29/12 (`supabase-schema-vh-gop-y-2912.sql` chạy SAU gop-y-2812, Edge `vh-api`, `index.html`)
- **Nguyên + Oanh làm chung** (`vh_tk.nhom` = 'sales-si'): cùng nhóm + cùng vai thì làm được việc của nhau (`vh__cung_ten`, `vh__cung_nick`). Nhật ký vẫn ghi đúng tên người bấm. Thông báo vẫn gửi người đề xuất. XOÁ phiếu vẫn chỉ người tạo / Quản trị. Thêm cặp khác: đặt cùng `nhom`.
- **Bước bị khoá** ghi rõ "Đơn này giao cho …" (`vh_don_them` trả `duoc_ly`). DH003341: 28/12 chỉ phân công Duy nên nhân viên khác bị khoá; 11:59 Hào thêm Uân, 13:46 Uân đóng xong. Luật giữ nguyên: đã giao đích danh thì chỉ người đó hoặc Quản lý.
- Người ở mỗi bước (`lanBuoc`): bỏ qua dòng sửa thông tin bước khác (trước: Oanh sửa bước 01 lúc đơn ở 02 thì phiếu ghi "Tiếp nhận: Oanh").
- **Điều chuyển nội bộ: thời gian cần lấy hàng** `ct.yc.can_lay`: chọn lúc đề xuất hoặc sửa ở bước 01 (người đề xuất, Quản lý). Hiện ở bước 01, 02, phiếu in. Chưa có "Dự kiến hoàn thành" thì lấy làm hạn soạn; cũng là hạn bàn giao chuyển đi.
- **Đề xuất bằng hoá đơn HD…**: chỉ hoá đơn không có đơn đặt hàng, 90 ngày gần đây; hoá đơn có DH thì ra đơn DH đó. Sửa hoá đơn trên Kiot = huỷ mã cũ + sinh mã .01 .02 → app giữ mã GỐC, nội dung theo bản mới nhất (`vh_ko.ma_kiot`).
- **Nhanh**: `vh_ko` = bản sao có chỉ mục của đơn + hoá đơn Kiot, mọi hàm đọc qua `vh__ko()`. Edge `kiot_cron` hỏi thẳng Kiot 30 giây / lần (6h–22h VN, đêm 15 phút): đơn + hoá đơn + phiếu chuyển. Dự phòng: `vh-ko-dong-bo` chép từ bảng app khác mỗi phút. Bản đọc từ Kiot sau thắng (`synced_at`).
  3 app cùng hỏi Kiot về đơn + hoá đơn: Kế toán phút 02, 17, 32, 47; MKT phút 05, 20, 35, 50 (mỗi bên 15 phút / lần) → app này nghỉ đúng 2 phút đó (`vh__kiot_ne`), lúc ấy đơn về chậm nhất khoảng 1,5 phút; gõ đủ mã vẫn ra ngay. Phiếu chuyển hàng chỉ app này hỏi.
  **Kho chung với app MKT (anh 29/12: "xài chung đi"; Kế toán tự túc, không đọc kho này):** bảng `vh_kiot_goc` (khoá `loai` 'don' / 'hd' + `id`): `du_lieu` = nguyên bản Kiot trả (bỏ SĐT người nhận), `sua_kiot`, `kenh_id`, `kenh_ten`, `doc_luc` (lúc đọc), `doi_luc` (lúc nội dung đổi). Giữ 7 ngày. Chỉ service_role đọc.
  Bên đọc: lấy `doi_luc >= mốc lần trước − 10 phút`; `vh_kiot_moc` k='don' cũ hơn 20 phút, hoặc mốc lần trước cũ hơn k='goc_tu' (kho đủ từ lúc này) / 6 ngày → tự hỏi Kiot như cũ. Mốc 'don' chỉ nhích khi đọc hết + ghi xong cả đơn lẫn hoá đơn. Xoá / dựng lại kho thì đặt lại 'goc_tu'. App MKT vẫn tự hỏi khách, danh mục hàng, quét toàn bộ 7h + 22h, so khớp.
  `vh__ko_dong_bo` không chép ngược mã app này vừa đọc trong 1 giờ. Nạp lại: gọi `kiot_cron` kèm `lui_gio` (tối đa 24).
  Trang hỏi `vh_nhip` 10 giây / lần, có đổi mới tải lại; đang gõ / mở hộp / tải ảnh / xem video thì để yên. Mở đơn: phiếu hiện trước, ảnh điền sau.
  Muốn tức thì hơn nữa: webhook Kiot, nhưng phải GHI 1 đăng ký sang Kiot → cần anh cho phép.

## 4. ĐANG CHỜ ANH
- **Thông báo bước 06 (30/12)**: có gửi thêm cho nhân viên kho / cửa hàng vừa được mở quyền không? Hiện chỉ Kế toán + Quản lý.
- **Ẩn hẳn tiền / COD / đơn cơ sở khác với nhân viên** khi bấm "Tất cả đơn": chưa làm, chờ anh.
- **Máy chủ Supabase dùng chung quá tải (28/12)**: đang ở gói Micro (1 GB) cho mọi app; 10:16 sập 1 lần. Chờ anh: (a) nhờ phiên Kế toán giảm số báo cáo gọi cùng lúc; (b) có nâng gói máy chủ không (tốn thêm tiền hằng tháng, mọi app gián đoạn ngắn lúc nâng).
- **Góp ý Thinh Ho 25/12**: ảnh thứ 2 bị cắt cuối, dưới "Tiếp đến là mục Giao Trực tiếp cho khách" còn 1 tin chưa đọc được. BP Sales có bỏ khỏi ô chọn người đóng / đi giao không (mới bỏ Kế toán)?
- **Luồng cửa hàng tự vận chuyển (mục 3s, 24/12)**: đang TẮT, chờ BGĐ xem thử bằng tài khoản Quản trị và duyệt → bật ở Mốc cảnh báo. Chánh Tâm chưa có ai chức danh Nhân viên giao vận: ai đi giao?
- **Tem kiện (24/12)**: cuộn tem kho dùng khổ nào? Đang để 100×150 mm; mẫu Thinh Ho gửi gần vuông, không ghi khổ.
- **PA3: giờ làm việc** để tính hạn nội bộ đang đặt T2–T7 8:00–17:30, nghỉ trưa 12:00–13:30. Đúng giờ kho chưa?
- **Báo cáo cuối ngày**: có cần tự gửi đi (email / Zalo) không, hay mở app xem là đủ?
- **Mẫu bảng kê chuẩn**: anh 22/12 "note lại phần này chưa làm, t gửi mẫu lại sau" — chờ anh gửi mẫu.
- **Hoa hồng đóng gói**: anh mở phiên app Kế toán, bảo đọc view `vh_dong_hang_kt` (mục 3o). Phiếu test đã xoá 22/12, view đang trống chờ đơn thật.
- **SĐT khách cho người đi giao nội bộ**: lịch giao chưa có SĐT khách (app chưa đọc SĐT ở đâu). Anh đồng ý thì em đọc SĐT từ đơn Kiot, chỉ hiện cho tài khoản đăng nhập (không hiện cho mã chung / link công khai).
- **SĐT khách trên phiếu yêu cầu xuất kho**: mẫu Kiot có SĐT người nhận, app CHƯA in (app chưa hiện SĐT khách ở đâu cả). Anh muốn in thì em đọc thêm SĐT (kiot_customers / API Kiot).
- 5 vận đơn Viettel Post chưa gắn đơn vẫn "Chưa rõ cơ sở" (VTP không gửi địa chỉ người gửi, chỉ mã kho `kho_vtp` 16300996) — gắn đơn là tự vào đúng cơ sở.
0. **Tài khoản API Nhất Tín của HIỀN THUỶ** (anh tạo 17/12, Nhất Tín ĐANG DUYỆT) — lưu `NT_HT_USER` / `NT_HT_PASS` trong vh-keys.local.txt. TK đang chạy (`NT_USER/PASS`) là Shidai.
   Duyệt xong anh báo → em: thử đăng nhập; API tra theo mã trả được cả vận đơn shop khác nên 1 TK tra đủ, nhưng **webhook phải cài thêm trên TK Hiền Thuỷ** (khachhang.ntlogistics.vn, cùng URL + mã bí mật như Shidai) để vận đơn Hiền Thuỷ tự về.
1. **Webhook Nhất Tín: anh ĐÃ CÀI 14/12** — chờ vận đơn thật đầu tiên đẩy về để soát (có cả đơn tạo trên web / bưu cục không). (Cách cài: anh tự cài vì cần đăng nhập + dán mã bí mật) trên khachhang.ntlogistics.vn → menu trái "Cấu hình tài khoản" → tab "Cấu hình Webhook" (ô URL, Token, Phương thức, nút "Lưu cấu hình"): URL `https://bcrpxfvvjsjpvbksqzls.supabase.co/functions/v1/vh-api`,
   phương thức POST, header Authorization = dòng `NT_WEBHOOK_TOKEN` trong `vh-keys.local.txt` (máy anh). Cài xong báo em soát vận đơn đầu tiên đẩy về.
   Nhất Tín đã nối API (14/12). Đơn Nhất Tín đầu tiên kho khai thật → báo em để soát trạng thái khớp web Nhất Tín.
   **GHN + Viettel Post đã tự cập nhật (17/12, mục 3h)** — chờ: (a) 1 mã vận đơn GHN THẬT để soát trạng thái khớp web GHN (app chưa có đơn GHN nào);
   (b) đơn Viettel Post thật đầu tiên đổi trạng thái → soát webhook về đúng (đơn tạo trên web / gửi bưu cục có đẩy không). Shop còn gửi hãng nào khác không?
2. ~~Tạo tài khoản~~ ĐÃ TẠO 21/12 (mục 3l, file `vh-tk.local.txt`). Anh gửi file cho HR phát riêng từng người (Jaycie nhờ 22/12); mọi người vào được rồi thì tắt mã chung (anh quyết lúc nào).
3. 29 vận đơn Nhất Tín 2026 (COD 401.696.060đ) không có hoá đơn Kiot nào cùng số tiền — hàng gửi đi có lên hoá đơn Kiot không, hay COD gồm nhiều đơn /
   cộng phí ship / khách cọc ngoài Kiot? Danh sách: trang Vận đơn → chip "Chưa gắn đơn". 16 vận đơn có gợi ý: mở từng vận đơn ở đó, bấm Gắn nếu đúng.

## 5. ĐANG NỢ
- **Bước 07, 08 (02/01)**: chưa thử điện thoại thật (Uân mở DH003363 thêm ảnh; người đề xuất ghi chú bước 08). Bộ hướng dẫn in A5 chưa in lại theo ảnh mới.
- **Tra trạng thái chỉ bằng mã vận đơn (anh hỏi 31/12)**: GHN chỉ cho tra API bằng token đúng tài khoản tạo đơn; Nhất Tín tra được bằng mã (đang chạy); Viettel Post chỉ có webhook. Hướng thay thế: 17TRACK (dịch vụ tổng hợp, API chính thức, danh sách hãng có GHN 100593, Viettel Post 100611, Nhất Tín 100911, J&T VN 100456, SPX VN 100538; KHÔNG thấy GHTK). Tài khoản mới được 200 mã miễn phí 1 lần, 1 mã trừ 1 lượt, tự hỏi hãng 6–12 tiếng / lần, có webhook. Riêng GHN bắt buộc kèm 4 SỐ CUỐI điện thoại (`phone_number_last_4`, chưa rõ của người gửi hay người nhận); Viettel Post, Nhất Tín không đòi. CHƯA thử mã thật; mã vận đơn sẽ gửi sang bên thứ ba. Chờ anh: đưa token GHN đúng tài khoản, hoặc đồng ý thử 17TRACK.
- **GHN (31/12)**: đã sửa, xem mục 3h. Chưa kiểm: nút "Cập nhật từ hãng" bấm thật trên trang; chưa rõ vì sao `vh-api` ở Singapore gọi GHN bị hết giờ. Chờ anh: tiền thu hộ tài khoản GHN Chánh Tâm về ngân hàng nào; đổi mật khẩu tài khoản đó (đã gửi qua ảnh).
- **Đơn cửa hàng tự đóng không ghi ngày xuất thì không bao giờ bị nhắc trễ (soát 31/12)**: `vh__tinh` bỏ cảnh báo chưa tiếp nhận cho loại này, còn hạn đóng chỉ lấy từ dự kiến / ngày xuất, không lấy "Khách cần nhận". Đang nằm ở bước 01: HD061225 (từ 29/12), DH003356 (từ 30/12), HD061733 (31/12). Chờ anh chốt mốc nhắc.
- **Thông báo chưa tới máy (soát 31/12)**: cả 3 Kế toán (Vân Anh, Hằng, Mến) chưa bật máy nào; thêm Ngọc, Diệp (đã bấm chặn), Uân (đã cho quyền nhưng máy chưa đăng ký).
- **Gửi video ngầm (30/12, Nguyễn Tấn Hào)**: soát 31/12 (anh hỏi hạ hết video xuống HD + tự nén: đã có sẵn, 720p ~1,2 Mbit/s, không sửa mã). Gửi từng khúc chạy thật tốt trên Samsung + Windows. Samsung nhiều khả năng đã nén được (suy từ cỡ tệp + khoảng nghỉ giữa các video, chưa mở tệp xem độ phân giải). DH003278 có 3 video trên máy chủ, cái cuối lên 17:41 ngày 30/12. CHƯA kiểm: iPhone. DH003357 có vẻ bị gửi trùng 2 cặp (#192 / #219, #220 / #221), chưa xoá, chờ anh.
- **Mở quyền 30/12**: chưa có Trang / Diệp / Cường bấm thật; bản in A5 (`Huong dan app Van hanh don`, in 28/12) còn ghi quyền cũ ở bài "Ai thấy gì" và bước 06, chưa xuất lại.
- **Icon hình hộp (29/12)**: chưa thấy trên điện thoại thật; chưa kiểm được máy Android đã cài tự đổi icon sau bao lâu.
- **Kho gửi nhà xe (29/12, Nguyễn Tấn Hào):** chưa có đơn thật nào bấm xong bước 07 kiểu mới (đơn đầu: DH003341), chưa thử điện thoại thật.
- **Ảnh bàn giao bắt buộc (29/12, Đỗ Hoàng)**: CHỜ ANH QUYẾT có áp cho phiếu điều chuyển nội bộ (TRF, bước Bàn giao chuyển đi) không; hiện chưa áp. Hãng tự báo đã lấy hàng thì bước 07 vẫn tự xong không cần ảnh. Luồng cửa hàng tự giao (`xuat_phat`, chưa có đơn thật) vẫn chỉ hỏi lại. DH003327 bàn giao 15:35 29/12 trước khi có luật, chưa có ảnh. Chưa thử điện thoại thật.
- **Dùng khi mất mạng (mục 3aa, 29/12)**: chưa thử điện thoại thật (tắt mạng thật, tắt app rồi mở lại, iPhone), chưa có việc thật nào gửi lại qua `vh_gui`. Android cũng chỉ tự gửi khi app đang mở (chưa làm gửi nền).
- **Kho chung Kiot, chưa kiểm được:** đơn có địa chỉ giao hàng (orderDelivery) và đơn cũ đổi kênh bán mà Kiot không đổi ngày sửa; gặp đơn thật thì so lại.
- **Mục 3z (29/12)**: chưa thử điện thoại thật; chưa có đơn HOÁ ĐƠN thật nào đi hết 01→08. Vận đơn hãng đẩy về CHƯA tự ghép theo hoá đơn, mã vận đơn trong ghi chú hoá đơn bán lẻ cũng chưa tự kéo (mới làm cho hoá đơn có DH): gắn tay ở bước 06.
- Khi chạy `supabase-schema-vh-bao-dung-nguoi-2812.sql` (mục 3y): hàm mới `vh__dung_nguoi` phải dùng `vh__cung_ten` / `vh__cung_nick`, không thì "Việc của tôi" mất phần làm chung Nguyên + Oanh.
- Khoá lịch của app Kế toán (`x-kt-cron`) đang ghi thẳng trong `cron.job`, 29/12 bị in ra phiên làm việc này lúc em xem lịch → phiên Kế toán đổi khoá, cất vào Vault. Xem lịch thì chỉ đọc `jobname`, `schedule`, không đọc `command`.
- Đăng ký vào quy ước Supabase (29/12): bảng `vh_ko`, cột `vh_tk.nhom`, hàm `vh_nhip`, `vh__ko_ghi_sv`, `vh__ko_dong_bo`, lịch `vh-ko-dong-bo`; đã bỏ bảng `vh_kiot_don`. App đọc thêm `kiot_invoices`.
- Dọn bản sao lưu lúc xoá dữ liệu 28/12 khi chạy ổn ~2 tuần (sau 11/01/2027, hỏi anh trước): 13 bảng `vh_*_bk_2812` + 7 ảnh / video cũ (14 MB) trong kho `vh-don`.
- **Thông báo + "Việc của tôi" đúng người (mục 3y)**: `supabase-schema-vh-bao-dung-nguoi-2812.sql` đã viết, thử đạt trong giao dịch huỷ, **CHƯA chạy lên CSDL thật**. Chạy xong thì thêm vào bài Hướng dẫn b03 câu "cửa hàng ở ô Bên nhận được báo ngay".
- Chưa kiểm (mục 3x): nén video + chọn ảnh hồ sơ trên iPhone / Android thật; đơn thật được hãng báo giao xong rồi tự hoàn thành.
- Đăng ký vào quy ước Supabase (28/12): bảng `vh_tk_anh`, `vh_tb_an`; hàm `vh_ho_so`, `vh_tb_xong`, `vh__ko`.
- **Thông báo đẩy (mục 3t)**: iPhone thật ĐÃ nhận được (28/12), CHƯA thử Android thật. Cần 1 Android bật rồi bấm "Gửi thử"; xem Quản lý nhân sự → "Chưa bật báo" tới khi về 0. iPhone anh Hải: đăng ký 11:56 28/12, gửi thử và anh xác nhận ĐÃ HIỆN trên máy. Còn thiếu Android thật.
- Đăng ký vào quy ước Supabase (28/12): bảng `vh_day`, `vh_day_tt`, `vh_tb`, `vh_tb_moc`, lịch `vh-tb-quet`, secret `VH_VAPID`.
- Giao diện điện thoại mới + nút Cài app (28/12): chưa thử iPhone / Android thật.
- Góp ý Thinh Ho 25/12 (mục 3s): mới thử bằng đơn giả lập và chạy thử máy chủ rồi huỷ; chưa thử điện thoại thật, chưa có đơn thật đi hết.
- Đăng ký vào quy ước Supabase (25/12): không có bảng / hàm mới, chỉ thêm khoá trong `vh_don.ct`.
- Luồng cửa hàng tự vận chuyển (mục 3s): chưa có đơn thật nào đi hết, chưa thử điện thoại thật (chụp ảnh Timemark, tải ảnh qua 4G).
- Đăng ký vào quy ước Supabase (24/12): hàm `vh_tvc`, `vh_tvc_viec`, `vh_tvc_lich`, trigger `vh_tvc_truoc` trên `vh_don`.
- Tem kiện mẫu mới (24/12): chưa in giấy thật, chưa thử máy quét thật.
- PA3 (mục 3r) CHƯA soát trên đơn thật đi hết luồng (đơn thật đầu tiên DH003046 vào 23/12 17:17, theo dõi tới 08), chưa thử điện thoại thật, chưa in giấy thật; số trung bình ở thẻ "Hiệu quả công việc" chưa kiểm được với dữ liệu thật.
- Đăng ký vào quy ước Supabase (23/12): bảng `vh_van_don`, `vh_kien`, `vh_kien_vd`, `vh_giao`, `vh_canh_so`, `vh_so_sua`, `vh_cau_hinh`, `vh_bc_ghi`; hàm `vh_bang`, `vh_don_them`, `vh_viec`, `vh_bc`; lịch `vh-canh-quet`.
- Đăng ký vào quy ước Supabase (23/12): hàm `vh_bao_cao`; app đọc thêm `kiot_customers` (SĐT, địa chỉ).
- Đăng ký vào quy ước Supabase (22/12): hàm `vh_lich`, view `vh_dong_hang_kt` (app Kế toán đọc).
- Giao vận nội bộ (mục 3m): CHƯA có đơn thật nào chọn "Nội bộ giao" — đợi chuyến đầu tiên rồi soát lịch; chưa thử trên điện thoại thật.
- Báo Sales chọn 1 đơn thật để đóng thử (Jaycie nhờ) — việc của anh / Sales, app sẵn sàng.
- Đợt 2 Jaycie (mục 3k): phiếu yêu cầu xuất kho CHƯA in thử trên máy in thật; CHƯA chụp thử bằng Chrome của anh (extension mất kết nối — em chụp bằng Chrome ẩn hồ sơ tạm, đã xoá).
- 6 đề xuất Jaycie (mục 3j) CHƯA thử trên đơn thật: chờ phiếu chuyển hàng / đơn cửa hàng đầu tiên đi hết luồng; tem chưa in thử trên máy in tem thật (khổ 100×150) — chưa kiểm máy quét đọc được mã vạch.
- Đăng ký thêm vào quy ước Supabase (21/12): bảng `vh_kiot_chuyen`, `vh_kiot_moc`, cột `vh_don.loai/len_luc/len_boi/mau`, lịch `vh-kiot-chuyen`, secret `VH_KIOT_CLIENT_ID/SECRET/RETAILER`, hàm `vh_tim_chuyen`, `vh_len_nb`, `vh_tim_kiot`, `vh_len_don`, `vh__kiot_chuyen_ghi_sv`, `vh__kiot_moc_sv`, `vh__goi_kiot`.
- **21/12 anh: "giao diện đơn hàng t cần nó trông y hệt như này, k đc nhỏ hơn"** (ảnh trang chi tiết vận đơn Nhất Tín: người gửi → người nhận + ảnh thùng hàng · Thông tin thanh toán | Thông tin dịch vụ & hàng hoá · bảng Hành trình đơn hàng, chữ to, khung rộng) — CHƯA LÀM.
- **19/12 anh: "ảnh video up lên cho thành khuôn nhỏ, chất lượng thấp nhưng đủ nhìn, nhẹ cho đỡ lag, chứ k để chữ"** — đã làm phần trên trang (ảnh nhẹ hơn, ô ảnh nhỏ lúc tải, ô video hiện khung hình). CHƯA: cột "Ảnh/video" ở danh sách đơn vẫn là chữ "4 ảnh · 1 video" — muốn thành ảnh nhỏ phải sửa `vh_ds` (trả 3 đường dẫn ảnh đầu) + ký link → chờ anh xác nhận đúng ý chưa.
- Chuông cảnh báo: anh nói "các vấn đề trong luồng ChatGPT nó nêu rồi" — repo chưa lưu nguyên văn luồng đó; chuông đang dùng bộ cảnh báo hiện có. Anh dán lại phần vấn đề trong luồng ChatGPT thì em bổ sung loại còn thiếu. Báo khi trang đóng (Web Push) để sau.
- Đăng ký tiền tố `vh_` vào QUY-UOC-DUNG-CHUNG-SUPABASE.md (repo mkt-sale-app — phiên MKT làm): bảng `vh_don/buoc/tep/ma/sai`, bucket `vh-don`,
  bảng `vh_vd/hd_quet/tk/phien`, Edge `vh-api`, lịch pg_cron `vh-xoa-video-90n` (2h40 sáng VN), secret Vault `vh_cron_key`. Đọc `kiot_orders` qua hàm security definer (bảng này từ nay chỉ `authenticated` đọc — đã kiểm 09/12, không lộ cho anon).
- Đăng ký thêm vào quy ước Supabase: lịch `vh-keo-nhattin` (nay hỏi cả GHN), secret `VH_NT_USER/PASS`, `VH_NT_WEBHOOK`, `VH_GHN_TOKEN`, `VH_VTP_WEBHOOK`; bảng `vh_nhan_su` + hàm `vh_ns_ds`, `vh_ns_luu` (17/12).
- Dung lượng: theo dõi bucket `vh-don` (gói Pro 100 GB chung). Ước 1 đơn ~1 MB ảnh + 10–40 MB video; video tự xoá sau 90 ngày.
- Thử trên điện thoại thật (chụp / quay, tải video lớn qua 4G).
- Để sau (anh chưa chốt làm, 15/12): mã kiện riêng + in tem 100×150, Zalo OA báo khách, quy trình 10 bước / khu tập kết, thao tác ghi sang Nhất Tín (in đơn, yêu cầu hoàn, huỷ).
- Luồng 8 bước CHƯA ai bấm thật trên đơn thật — đợi đơn thật đầu tiên đi hết 01→08 rồi soát nhật ký, định vị ảnh trên điện thoại thật (quyền vị trí trình duyệt).

## 6. ĐÃ CHỐT
- **30/12 anh: huỷ vận đơn, cước thực tế, đối soát COD "cho nhân sự được phép xử lý luôn phần này nhé, chứ ai lại unlock 1 phần"** → mở quyền 1 bước thì mở trọn mọi thao tác của bước đó.
- **30/12 anh (kèm tin Hào, Đỗ Hoàng, Út Phạm xin mở quyền Trang, Cường, Diệp): "vị trí nào tương tự open ra để tránh xử lý từng case 1"** → xin quyền cho 1 người thì mở cho cả vị trí tương tự, không gắn theo tên (mục 3w).
- **29/12 anh: icon app trên điện thoại đổi thành hình hộp đơn hàng, màu vẫn theo logo công ty; chọn mẫu 1** (hộp nắp vàng, mặt xanh lá + xanh dương, băng dính, nền xanh lá đậm).
- **29/12 bước 07 đổi ô theo hãng chọn ở bước 06** (Nguyễn Tấn Hào báo DH003341; anh chốt: "bước 7 nó linh hoạt theo option chọn của b6"). GIỮ bước 06 để chọn Nhà xe / chành xe. Chọn Nhà xe / chành xe → bước 07 ghi Nhà xe, SĐT nhà xe, Cước vận chuyển, Giờ dự kiến nhận hàng; hãng khác → tài xế, bưu cục, SĐT; Nội bộ giao → người đi giao. Bắt buộc: tên nhà xe; cửa hàng trả cước thì phải có số cước (em tự đặt). Hàm `vh__nx`, `supabase-schema-vh-nha-xe-2912.sql`; số liệu cất ở `ct.dat_vc`.
- **29/12 anh: app này + MKT xài chung 1 lượt hỏi Kiot; Kế toán TỰ TÚC** ("vì nó phức tạp") → Kế toán vẫn tự hỏi Kiot như cũ, giữ né phút `vh__kiot_ne`. App MKT đọc `vh_kiot_goc` từ 14:20 ngày 29/12 (mkt-sale-app dfbfbba). Đổi tên cột / nghĩa `doc_luc`, `doi_luc`, 2 mốc `vh_kiot_moc` phải báo app MKT trước.
- **29/12 anh: Kiot "có dùng trùng với bên nào không thì gộp vào, tránh 2 bên đều hỏi 1 lúc"** → né phút của MKT + Kế toán (mục 3z). **"Oanh vs Nguyên… không note vào update à"** → bản update để copy ghi cả việc anh giao bằng chữ mà nhân sự cần biết, không chỉ ý trong ảnh.
- **29/12 anh: "nối các thao tác của account nguyên và oanh vs nhau nhé, 2 người có thể sửa của nhau luôn"** · **"mở range cả hóa đơn nữa thay vì chỉ đơn hàng"** · **"muốn phản hồi nhanh nhất có thể, tránh đợi 15p mới có đơn update từ kiot sang"** → mục 3z.
- **28/12 anh: "xóa hết data đi nhé, bắt đầu chạy từ bây giờ… clear hết các dữ liệu người nhập vào app, t cho mn làm từ bây giờ"** → từ 28/12 chiều là dữ liệu THẬT, không xoá / không thử trên đơn thật nữa.
- **28/12 anh: "báo cáo vấn đề cho về chỗ cũ đi, thêm bước gặp vấn đề, để chọn các bước trong cái đơn đấy"** → thay ý 14 trong 25 góp ý (nút ở từng bước).
- **28/12 anh: thẻ chuông "Việc của tôi" và "Cảnh báo" ok, bên trong "dễ nhìn dễ nắm thông tin, k cho các thông tin k cần thiết vào"** → chỉ hiện việc còn phải làm, mỗi đơn 1 dòng.
- **28/12 anh: "trừ quản lý, ai việc nào làm đúng phần đấy, không bị overload thông tin… thông báo cover được phần họ cần làm kịp lúc"** → mục 3y.
- **28/12 chiều – trả lời 4 câu (mục 3x), thay các chốt cũ:** (1) bước 03 chỉ "người xử lý và bên nhận điều chuyển"; (2) bước 08 "vừa tự hoàn thành đơn, vừa để lại 1 phần cho sale xử lý như cũ" (thay: phải có người bấm mới xong); (3) mọi đơn cửa hàng tự đóng phải điền đủ mới qua bước 05; (4) Kinh doanh xem hết 8 bước, làm 01 + 08 đơn mình đề xuất, thêm bước kho của đơn cửa hàng tự đóng và việc được phân công (thay: Kinh doanh không thấy 03–04, chỉ Kinh doanh làm 01 + 08). Bỏ Người kiểm hàng, bỏ Bên chịu phí cuối cùng.
- **28/12 anh: "phần nào k rõ hỏi lại chứ k hiểu k sửa bừa"** → góp ý mơ hồ thì hỏi trước khi làm.
- **28/12 — Bước 06 Đặt vận chuyển: Quản lý kho hoặc Kế toán** (thay câu "là kinh doanh, loại hết kế toán" anh nhắn ngay trước đó).
- **28/12 — Phân quyền:** nhân viên chỉ được báo, chỉ bấm được việc của mình; Quản lý theo dõi toàn bộ (mục 3w).
- **28/12 — Vai "Thủ kho" gọi là "Nhân viên"** (mã vai vẫn là `kho`, quyền không đổi). Ô ký "NV Thủ Kho" trên phiếu in giữ nguyên theo mẫu.
- **28/12 — `admin` dùng chung 3 người**: anh Hải, Jaycie, Thịnh. Đã xoá tài khoản riêng `jaycie` theo lời anh. Nhiều máy cùng nhận thông báo `admin` là bình thường; nhật ký chỉ ghi "Admin", không tách được ai bấm.
- **28/12 — Menu trái mở ra thì nội dung lùi vào cho cân, không che** (trang Đơn hàng).
- **28/12 — Nhân sự, tài khoản, thiết bị thông báo gộp vào "Quản lý nhân sự", chỉ Quản trị có** (mục 3v).
- **28/12 — Hướng dẫn có trong app**, chia theo chức năng cho dễ đọc, không kèm danh sách tài khoản (mục 3u).
- **28/12 — Thông báo đẩy chỉ áp cho điện thoại**, không áp vào Chrome máy tính (mục 3t).
- **28/12 — PC + điện thoại:** Đổi nội dung / chức năng thì làm CẢ PC lẫn điện thoại, không hỏi lại; chỉ cách bày là khác, tự cân đối cho hợp từng bên (anh 28/12). Việc chỉ chỉnh cách bày trên điện thoại thì không được làm đổi giao diện PC.
- **28/12 — Giao diện điện thoại:** không có chỗ nào phải kéo ngang; thử theo khung web app iPhone 14 (390px); sửa điện thoại không được đổi giao diện web PC. Cỡ chữ chỉ dùng 17/16/15/13/12/11; ô cùng hàng bằng nhau, nhãn 1 dòng.
- **25/12/2026 Thinh Ho (anh gửi 4 ảnh)**: gửi chành xe thêm bước điều chuyển, người đóng hàng chia theo cơ sở + bỏ Kế toán, thêm người gửi hàng, mục 6 "Kế toán đặt vận chuyển" → "Đặt vận chuyển"; giao trực tiếp: người giao chia 3 cơ sở + bỏ Kế toán, ảnh ở mục 7 và 8, khách trả tiền mặt / chuyển khoản / chưa thanh toán có giờ phút → mục 3s.
- **23/12/2026 Thinh Ho (anh gửi ảnh, khoanh 9 thẻ bước): "Cột màu hiển thị rộng hơn 1 chút để nhìn dễ dàng hơn"** → vạch màu trên thẻ 4px → 11px, số và chữ to hơn; điện thoại thẻ rộng hơn để đủ tên bước.
- **23/12/2026 Thinh Ho (anh gửi ảnh): "Chỉnh thêm hiển thị rõ cột và hàng bằng nét nữa là hoàn chỉnh"** → bảng 13 cột có nét kẻ dọc + ngang, nét đậm hơn sau cột Mã đơn (hết phần cố định). Điện thoại dạng thẻ giữ nguyên.
- **23/12/2026 anh: "tắt mã chung đi"** → xoá mã trong `vh_ma`, gỡ nút "Vào bằng mã chung" ở màn đăng nhập; từ nay chỉ vào bằng tài khoản riêng. Mọi chỗ ghi "mã chung" ở các mục trên là chuyện cũ. `supabase-schema-vh-tat-ma-chung.sql`: mã đã tắt thì mã cũ bị từ chối mà không tính lượt sai (kẻo tab cũ tự gọi lại làm khoá 15 phút cả mạng của kho). Bật lại: đặt mã ở menu Tài khoản & mã chung + thêm lại nút.
- **23/12/2026 anh gửi ảnh mẫu Phương án 3 + PDF "SHIDAI-IT-PA3": "trừ phần ngày tạo đơn vẫn theo rule cũ ra, làm theo các yêu cầu này, làm đúng yêu cầu"** → làm đúng tài liệu (mục 3r), thay bảng 12 cột và chốt "03–04 chỉ Quản lý".
- **23/12/2026 anh: nút "Đổi tên người cập nhật" → "cái này tác dụng gì đây, bỏ đi"** → đã bỏ ở menu trái + menu điện thoại.
- **23/12/2026 anh gửi ảnh "Cấu trúc 12 cột chính": "ở mục Quản lý đơn hàng, anh cần chi tiết theo nội dung này luôn"** → bảng đúng 12 cột đó (mục 3q).
- **23/12/2026 anh gửi ảnh tin Thinh Ho: "Phân quyền cho Quản lý mới nhìn được Bước 3 và B4. Kinh doanh chỉ có nhìn được bước 2 và đến bước 5" · "Báo cáo cuối ngày: tự động tổng hợp theo từng cơ sở, từng nhân sự, từng trạng thái để quản lý kho giảm thao tác thủ công"** → mục 3q.
- **22/12/2026 anh: THT175 tên đúng là Nguyễn Văn Uân** (không phải Đỗ Văn Văn / Đỗ Văn Uân) → đã sửa danh sách nhân sự, tài khoản, đơn MẪU, file tài khoản.
- **22/12/2026 anh: "gỡ hết đi trừ mẫu"** → xoá mọi phiếu test, giữ đơn MẪU DH003212.
- **22/12/2026 anh: "khách cần nhận thôi, k cần yêu cầu xuất ngày … m cứ tự ý thêm vào thế, cái hãng cước cod n là bước khác mà"** → hộp Đề xuất chỉ có ngày khách cần nhận; hãng / cước / COD thuộc bước 06. Không tự ý thêm ô.
- **22/12/2026 anh: "thông tin cần bổ sung cho hết thêm vào bước 1 khi tạo đi" · "k tạo thêm nút linh tinh cho rối"** → KHÔNG thêm nút tắt ngoài danh sách / lịch.
- **22/12/2026 anh: "gantt hiểu sai ý t rồi, trình bày thành lịch như lịch iphone, 1 ô có đơn nào đơn nào, để biết hôm nào cần xử lý đơn nào" · "cho cái tên gì hay hay"** → bỏ Gantt, thay bằng **Lịch Chạy Đơn**.
- **22/12/2026 anh:** hoa hồng → "Kế toán đọc từ app này" · chức danh → "Viết tắt chức danh" · hàng thiếu khai ở bước 2 thì trong nhật ký nằm ở bước 3.
- **21/12/2026 anh: "Quán Trữ là Shidai, Lương Khánh Thiện là Chánh Tâm, Phan Bội Châu là Hiền Thủy"** → vận đơn chưa gắn đơn xếp cơ sở theo địa chỉ người gửi (`vh__cs_dia_chi`); đã gắn đơn thì theo chi nhánh Kiot của đơn (ưu tiên).
  Sau khi áp: Tổng kho 51 · Chánh Tâm 22 · chưa rõ 5 (đều Viettel Post).
- **21/12/2026 anh: "sao lại app mkt, m là app vận đơn riêng mà, chủ động lấy api của kiot muốn gì tự xử lý luôn" · "t cho phép"** → app này được TỰ GỌI API Kiot (chỉ ĐỌC, không ghi / sửa gì trên Kiot),
  không phụ thuộc app MKT/Sale. Phiếu điều chuyển nội bộ = phiếu chuyển hàng Kiot (TRF…), không tạo tay. **"làm hết đi, và thêm cả cột STT nhé"** → làm cả 6 đề xuất Jaycie (mục 3j).
- **21/12/2026 anh: "sửa lại màu sắc cho dễ nhìn toàn bộ app, k cần theo logo nữa"** → bỏ chốt 14/12 "màu theo logo": màu chính xanh dương #1d5fd6 (nút chính, mục menu đang chọn, chữ mã đơn), menu trái + thanh đầu điện thoại xanh than #111c33,
  nền xám xanh nhạt #f3f5f9, các nền / viền xanh lá nhạt đổi sang xám trung tính. Màu trạng thái giữ nguyên; vàng chỉ còn ở "bước đang làm". Logo giữ nguyên.
- **21/12/2026 anh: "chuyển hết về dạng popup như này, trình bày rộng ra thay vì chia nửa màn hình"** (ảnh phiếu chi app Kế toán) → BỎ chia đôi (chốt 14/12 "đừng để popup" hết hiệu lực):
  máy tính bấm đơn / vận đơn = popup rộng gần kín màn (tối đa 1480px), nền tối, bấm nền / Esc / ✕ đóng; danh sách luôn cả màn. Điện thoại giữ như cũ (mở đơn thay danh sách).
- **21/12/2026 anh: "gắn cái mẫu ấy lên đầu vĩnh viễn, miễn nhiễm mọi thứ luôn đi, để làm mẫu, bôi khung nó đỏ vào và gắn tag mẫu nữa"** → đơn mẫu DH003212 (`vh_don.mau`) luôn đầu trang 1, lọt mọi bộ lọc / tìm / ngày;
  không tính số đếm, cơ sở, chuông, bảng kê; chỉ xem (máy chủ chặn sửa bước / thêm / gỡ ảnh). Viền đỏ + nhãn MẪU đỏ ở dòng và phiếu.
- **21/12/2026 anh: "clear lại hết phần dữ liệu đơn hàng kéo từ kiot nhé, k hiển thị về auto nữa, mà kéo mã các thứ về để đó. Xong sale muốn lên đơn nào, thì lên app nhập mã, chọn để m gắn tt đơn hàng vào trong bước 1" · "làm đơn nào thì đẩy đơn đấy" · "clear là clear phần quản lý đơn hàng, vận đơn tự nối thì đúng r" · "phải có nút đề xuất đơn hàng mới để tạo luồng" · "bỏ cái nút dán mã vận đơn đi"**
  → trang Quản lý đơn hàng chỉ hiện đơn đã **Đề xuất** (có dòng `vh_don`); đơn Kiot không tự vào nữa. Nút vàng "+ Đề xuất đơn hàng mới" → gõ mã DH / tên khách → chọn đơn Kiot → đơn vào bước 01.
  Vận đơn vẫn tự nối với mã DH như cũ (ghi chú hoá đơn, ghép Nhất Tín, gắn tay) nhưng đơn chưa đề xuất thì CHỈ nối `vh_vd`, không tạo đơn; đề xuất sau thì vận đơn đã nối tự kéo vào (đơn nhảy sang 07 + trạng thái hãng).
  Bỏ nút "Dán mã vận đơn" ở trang Đơn hàng (dán mã vẫn còn ở trang Vận đơn → "+ Thêm mã vận đơn").
- **19/12/2026 anh: "tối ưu cho t theo hướng có thể xài cho đt web, focus nhiều vào tối ưu cho đt hơn"** → BỎ chốt 17/12 bên dưới: từ nay sửa giao diện phải tính điện thoại (< 1000px) trước. Bỏ mọi chữ "quét mã" trên giao diện (anh: "làm hiểu lầm").
- (cũ, đã bỏ 19/12) **17/12/2026 anh: "chưa cần tối ưu trên đt đâu, mất time" · "cái đt để dựng app sau"** → giao diện chỉ tối ưu cho MÁY TÍNH; điện thoại để sau, sẽ dựng app riêng. Không bỏ công sửa giao diện điện thoại trên web nữa (trừ khi vỡ hẳn).
- **16/12/2026 anh: "phần trạng thái này để các trạng thái chính, bỏ hãng đã giao, khách nhận đủ, chưa bàn giao VC, vấn đề" + "toàn bộ màu sắc nút filter để full màu luôn"** → dải nút trang Đơn hàng còn Tất cả · Cần chú ý · Đang vận chuyển · Hoàn · Huỷ; mọi nút lọc (cả trang Vận đơn) tô kín màu.
- **15/12/2026 anh: "auke xác nhận làm đi, phần zalo bỏ qua"** → làm luồng 8 bước theo bộ tin nhắn nhóm "THT - Hệ Thống" ("Đây bộ tin nhắn a cần sử dụng"; 🟡01 Yêu cầu xuất ·
  🔵02 Tiếp nhận · 🟤03 Yêu cầu điều chuyển · ⚪04 Hoàn tất điều chuyển · 🟠05 Đã đóng · 🚛06 Đặt vận chuyển · 🟢07 Bàn giao VC · 🟣08 Khách nhận đủ · 🔴 Phát sinh vấn đề),
  màu theo mẫu, vai Kinh doanh / Kế toán, ảnh kèm định vị (mục 3g). KHÔNG gửi tin Zalo. Anh hỏi chữ to hơn Nhất Tín + "nó rộng hơn mình" → chữ gọn, khung rộng (mục 3g).
  "luồng này làm xong, tầm 30p hãn push lên".
- **15/12/2026 chiều anh: "xem được hết nhé, cứ mở hết ra t xử lý sau"** → mọi vai xem hết dữ liệu (mục 3f). **"chia cột chia hàng chuẩn ra cho dễ nhìn" + "xem tham khảo thằng này"** (ảnh web Nhất Tín)
  → bảng kẻ ô. **"cột bên trái auto ẩn đi, để phần lộ ra bé thôi"** → menu trái tự thu.
- **15/12/2026 anh duyệt đề xuất A–E ("auke nhé, triển đi") + "thêm bước xác nhận của kho trước khi đóng hàng" + "giao diện xem trình bày giống Nhất Tín"** → mục 3f.
  Câu em hỏi anh chưa trả lời, em làm theo đề xuất: LƯU tên + địa chỉ người nhận nhưng chỉ Quản lý / Quản trị xem; tiền / phí chỉ Quản lý trở lên; mã kiện + tem, Zalo OA để sau.
- **14/12/2026 tối anh: "thêm bộ lọc từng cơ sở nữa"** → ô "Cơ sở" đầu hàng Bộ lọc trang Đơn hàng (cơ sở = chi nhánh Kiot `branch_name`: Tổng kho sỉ Shidai / Đồ Thờ Chánh Tâm / Đồ thờ Hiền Thủy). `vh_ds` thêm `p_cs` (`supabase-schema-vh-cs.sql`).
- **14/12/2026 tối anh gửi ảnh trang quản lý đơn GHN: "giao diện về nang như này đi"** → khung menu trái + thanh tìm + bảng (mục 3). Nút "Dán mã vận đơn"
  lên thanh trên, hiện ở mọi chip (trước chỉ ở chip "Chưa gửi").
- **14/12/2026 tối anh: "cái việc kho cần thiết gì đâu nhỉ" → "bỏ đi"** → bỏ trang Việc kho. Đóng / gửi làm trên phiếu đơn; ghép vận đơn ở trang Vận đơn
  → "Chưa gắn đơn"; dán mã hàng loạt (mọi hãng) chuyển về Đơn hàng → chip "Chưa gửi". Bỏ luôn tick nhiều đơn → "Đã đóng" (mỗi đơn đóng xác nhận trên phiếu,
  kèm ảnh; khai mã vận đơn là đơn sang Đã gửi luôn).
- **14/12/2026 anh: "click vào đơn mở ra luôn bên cạnh phải, chia đôi màn hình, 1 bên đơn tổng 1 bên quá trình xử lý", "làm animation cho mượt, kiểu nó mọc ra, đừng để popup"**
  → xem / xử lý đơn không dùng popup, không chuyển trang (mục 3). Hộp nổi chỉ còn cho câu hỏi xác nhận, xem ảnh, dán danh sách, tài khoản.
- **14/12/2026 anh: "xử lý lại hud, dễ nhìn, màu hài hoà, màu kiểu logo Tân Hưng Thịnh"** → thay luật cũ "trắng / xám, màu chỉ điểm xuyết": thanh đầu xanh lá
  đậm #0f4d2c + viền / chữ vàng #f2c230, logo THT (vòng tròn xanh, viền vàng, kim cương vàng–cam, tam giác xanh lá + xanh dương) ở thanh đầu / màn đăng nhập /
  favicon; nút chính + chip chọn xanh lá đậm; nền trang xám ngả xanh. Nhãn bước: Đã đóng xanh dương · Đã gửi vàng · Đang giao cam · Đã giao xanh lá. Vẫn không emoji.
- **14/12/2026 anh: "tạo acc admin, full quyền", "xoá nick cũ", "app nào ra app đấy, không xài chung acc"** → app có tài khoản riêng (mục 3),
  bỏ đăng nhập bằng tài khoản app MKT. "Nick cũ" = tên gõ tay lưu trên trình duyệt anh (không có tài khoản nào trên máy chủ) → đăng nhập admin là xoá.
- **14/12/2026 anh: "dựng luồng vận hành để đồng bộ, tiện nhất theo dõi; giao diện hơi khó, xử lý lại"** — mục tiêu vẫn là tin gốc (mục 1). Làm lại: mục 3.
- **14/12/2026 anh: "theo đơn đặt hàng thôi, tất nhiên rồi; thông tin gì Kiot cũng có thể sử dụng"** → app chỉ theo đơn đặt hàng (DH), không theo hoá đơn bán thẳng;
  được dùng mọi dữ liệu Kiot (chỉ đọc) — vd mã vận đơn + người đóng hàng trong ghi chú hoá đơn. Anh chốt webhook Nhất Tín (cách 1), đã cài.
- **09/12/2026:** repo `hh-vibecode/van-hanh-don` public + GitHub Pages; mọi đơn đặt hàng Kiot từ 09/12, mọi chi nhánh
  (ô "Chỉ đơn có địa chỉ giao" để lọc đơn lấy tại quầy); hãng: Viettel Post, Nhất Tín, GHTK, GHN, J&T, VNPost, SPX, Nhà xe, Shop tự giao, Khác.
- **09/12/2026 anh: "app này web mở public, cho mã đơn giản thôi để mn đều vào xem được"; anh dùng tài khoản** → bỏ cách
  "chỉ tài khoản mới thao tác", thay bằng mã XEM / mã KHO (mục 3). Tài khoản app MKT vẫn dùng được (anh / quản lý).
- **09/12/2026 anh: "nếu được thì không API là tốt nhất"** → không được vì phải vượt captcha (mục 3b); đi API bằng tài khoản của shop.

- **09/12/2026 anh: "mã là [mã chung], mã dùng chung hết cho nhân sự, để kiểm soát đơn thôi, không có kho hay gì cả, 1 vị trí chung"** →
  bỏ mã XEM, 1 mã chung = quyền cũ của mã KHO (SQL `supabase-schema-vh-1ma.sql`). Mã không ghi vào repo (repo public).
- **09/12/2026 anh: "90 ngày auke đấy"** → video tự xoá khi quá 90 ngày (pg_cron `vh-xoa-video-90n` 19:40 UTC = 2h40 sáng VN, gọi Edge `vh-api`
  việc `don_video`, khoá Vault `vh_cron_key`). Ảnh GIỮ (nhẹ). Đơn ghi nhật ký "Tự xoá N video quá 90 ngày" (vh_buoc.buoc = 'tep').

## 7. NHẬT KÝ
- **02/01/2027** — 2 tin nhắn nhóm (ảnh): (a) "Tổng Kho Sỉ Đồ Thờ Shidai" xin ô Ghi chú ở bước 08: thêm `ct.nhan_hang.ghi_chu` (tối đa 1.000 chữ), lưu ở mọi nút kể cả Hoàn hàng, hiện trong bước 08 và Hoạt động. (b) Nguyễn Tấn Hào, DH003363: bàn giao xong kho không thêm được ảnh bước 07, mở quyền (mục 3w, `supabase-schema-vh-anh-kho-0201.sql`), nút chụp ảnh hiện thẳng ở bước 07 đã xong. So quyền trước / sau 3.196 ca đơn thật 7 ngày: không ai mất quyền; bấm ghi thử trong giao dịch huỷ + giao diện 390 / 1440 dữ liệu giả: đạt. Chụp lại 3 ảnh hướng dẫn bước 08; `chup.js` chạy được trên Mac.
- **31/12/2026** — Anh đưa token GHN Chánh Tâm: nối tài khoản thứ 2, sửa lỗi GHN không lấy được trạng thái (mục 3h). 4 đơn thật đã có trạng thái: DH003339, DH003345 giao xong nên tự hoàn thành; DH003352, DH003354 đang giao; hết cảnh báo đỏ sai. Lúc đầu em đoán sai là do vùng Singapore chặn mọi lượt gọi.
- **30/12/2026 tối** — Nguyễn Tấn Hào (ảnh 17:35): video hơn 1 phút tải mãi không lên. Làm gửi ngầm, nén nhanh, gửi tiếp chỗ dở, ảnh đi trước (mục 3aa, `index.html`, `sw.js`, `thu-vien/`). Thử Chrome + máy chủ giả lập 6 tình huống (nén, kho từ chối gửi khúc, máy không nén được + rớt mạng, tắt trang giữa chừng, bước cần video + bỏ video đang gửi, việc kiểu cũ đang kẹt): đạt; 23 MB → 3,4 MB trong 2 giây trên máy tính.
- **30/12/2026** — Mở trọn phần tiền của vận đơn cho người làm bước 06 (mục 3w). Bấm ghi thử 13 ca trong giao dịch huỷ: đạt; giao diện 390 / 1440 dữ liệu giả: đạt.
- **30/12/2026** — Mở quyền bước 06 cho nhân viên kho / cửa hàng, bước 05 cho giao vận (mục 3w), sửa bài Hướng dẫn. So quyền trước / sau của mọi nhân viên trên mọi đơn thật: không ai mất quyền; bấm ghi thử 17 ca trong giao dịch huỷ: đạt; giao diện 390 / 1440 dữ liệu giả: đạt.
- **29/12/2026 16:58** — Đổi icon app sang hình hộp đơn hàng (mục 3p) + 3 ảnh Hướng dẫn có icon. Thử Chrome trên máy: nâng từ bản cũ lên bản mới đạt, cài được, không thiếu tệp.
- **29/12/2026 15:00** — Bước 06 chọn Nhà xe / chành xe → bước 07 đổi sang 4 ô nhà xe. (Bản 14:53 em hiểu sai, bỏ luôn bước 06; đã trả lại.)
- **29/12/2026 14:15** — Dựng kho chung đơn + hoá đơn Kiot `vh_kiot_goc`, so 24 giờ: 18 đơn + 42 hoá đơn khớp bảng app MKT và Kế toán. Nhắn hai phiên kia chuyển sang đọc kho chung.
- **29/12/2026 14:10** — Hỏi Kiot né phút của app Kế toán và MKT.
- **29/12/2026 ~14:00** — 5 việc (mục 3z): Nguyên + Oanh làm chung · lý do khoá bước 05 (Hào) · thời gian cần lấy hàng điều chuyển, đề xuất bằng hoá đơn (Đỗ Hoàng) · Kiot 30 giây / lần, trang tự cập nhật 10 giây. Thử CSDL trong giao dịch huỷ, giao diện 1440 / 390 dữ liệu giả.
- **29/12/2026** — Làm phần dùng khi mất mạng (mục 3aa) + bài Hướng dẫn "Khi mất mạng". Thử máy chủ trong giao dịch huỷ (gửi lại không trùng, đổi bước không ghi đè, giờ đúng lúc bấm); thử app dữ liệu giả 390 / 1280: mất mạng, tải lại trang, có mạng lại, mất câu trả lời giữa chừng, trùng việc, máy chủ bận, đăng xuất: đạt. Tự sửa khi thử: mở phiếu lúc mất mạng chậm 6 giây; phiếu không tự làm mới vì lớp màu `.cam` trùng tên khung camera (`#cam`).
- **29/12/2026** — Đỗ Hoàng (ảnh 15:43): bước 07 bắt buộc có ẢNH mới xác nhận được (`supabase-schema-vh-anh-ban-giao-2912.sql`, `index.html`); trước chỉ hỏi "Vẫn xác nhận?". Áp đơn gửi khách qua hãng, nội bộ giao, nhà xe; video không thay ảnh; giao tiếp kiện còn lại phải có ảnh mới; dán mã Nhất Tín kèm mã DH cũng phải có ảnh trước. Thử trong giao dịch huỷ 3 kiểu gửi + TRF, giao diện 390 / 1280: đạt.
- **29/12/2026** — Anh: viết hướng dẫn làm app điện thoại giống app này cho bên Kế toán tham khảo → `Desktop\Huong dan lam app dien thoai - App Ke toan.md` (ngoài repo, không ghi vào repo Kế toán). Đoạn `sw.js` mẫu đã thử 8 tình huống bằng Chrome giả; phát hiện `sw.js` của app mình đợi tải xong cả trang mới tính là có mạng (hàm `trang`), 4G yếu có thể mở bản cũ: đã sửa cùng ngày (máy chủ đã trả lời thì đợi thêm tới 15 giây; thử mạng tốt, chậm, đứt giữa chừng, mất mạng, lên từ `sw.js` cũ: đạt; chưa thử điện thoại thật).
- **28/12/2026 16:55** — Menu trái ở Vận đơn, Giao vận, Lịch, Báo cáo, Hướng dẫn: rê chuột mở ra thì trang lùi sang phải, không che (lần trước em mới sửa trang Đơn hàng). Đo 1024 / 1366 / 1900.
- **28/12/2026 ~16:50** — Xoá dữ liệu mọi người nhập (`supabase-schema-vh-chay-that-2812.sql`): 20 đơn / phiếu + nhật ký, kiện, bàn giao, ảnh, thông báo, cảnh báo, sổ sửa. Giữ đơn mẫu DH003212, 81 vận đơn hãng đẩy về, 17 tài khoản, nhân sự, máy đã bật thông báo. Sao lưu ở `vh_*_bk_2812`.
- **28/12/2026 16:40** — Báo vấn đề về lại 1 nút cuối đơn, thêm ô "Bước gặp vấn đề" (mục 3x). Thử 360 / 390 / 1440 dữ liệu giả; chụp lại ảnh Hướng dẫn.
- **28/12/2026 16:35** — Khung chuông: giữ 2 thẻ "Việc của tôi" / "Cảnh báo" (anh: ok), sắp lại bên trong cho dễ nắm: mỗi đơn 1 dòng (gộp việc mới + sắp hạn + quá hạn), 3 nhóm Quá hạn / Sắp đến hạn / Cần làm, bên phải là hạn hoặc trễ bao lâu. Không hiện nữa: việc đã xong, thử thông báo, "Theo dõi vận đơn", dòng "Máy này đang nhận thông báo", "N cảnh báo đang mở"; Gửi thử / Đọc hết / Tắt tiếng dời xuống cuối. Số đỏ đếm theo đơn. Thử 360 / 390 / 1440 dữ liệu giả.
- **28/12/2026 16:20** — Mục 3x lên thật: SQL, Edge, web. Soát lại thông báo theo lời anh, thấy sai: bước 07 và bước 05 chưa phân công chỉ báo Quản lý; bên nhận điều chuyển không được báo; Kế toán bị báo thừa "Theo dõi vận đơn"; người đóng bị báo khi hàng chưa về; việc đã giao người này vẫn nằm trong "Việc của tôi" của người khác. Đã viết bản sửa (mục 3y).
- **28/12/2026 chiều** — 25 góp ý (mục 3x). Kiểm: máy chủ chạy thử từng vai trong giao dịch huỷ; giao diện 360 / 390 / 1440px dữ liệu giả, không tràn ngang, không lỗi; nén video thử 7,2 → 3,5 MB; dán ảnh; chụp lại ảnh Hướng dẫn. Lúc đầu em tự đoán ý ở bước 03 và 08, anh nhắc hỏi lại nên đã hỏi rồi sửa. Công cụ chụp ảnh hướng dẫn trước không giả làm điện thoại → lộ nút chỉ có trên máy tính, đã sửa.
- **28/12/2026** — Bài "Cài app": tách rõ Android cách 1 (nút Cài app trong app) và cách 2 (menu Chrome), trước gộp chung nên anh tưởng chỉ có 1 cách. Anh: tờ in A5 KHÔNG xài nữa → từ nay chỉ cập nhật Hướng dẫn trong app, không in lại; bản in trên Desktop là bản cũ.
- **28/12/2026** — Anh hỏi ảnh hướng dẫn chuẩn hết chưa: soát cả 42 ảnh với lời ghi. Chụp lại toàn bộ theo giao diện mới; dời số khoanh che chữ (4 ảnh); sửa câu "Không thấy nút xác nhận"; in lại 2 PDF.
- **28/12/2026** — Anh hỏi phân quyền đã đúng câu chuẩn chưa: CHƯA, mới chặn theo bộ phận (em lỡ nói đã chặn từng người). Sửa theo mục 3w. Kiểm: chạy thử từng vai trên đơn thật trong giao dịch huỷ (đổi bước, phân công, sự cố, lên đơn, ảnh, thông báo, bảng của 17 tài khoản); giao diện 390 + 1440px bằng dữ liệu giả. Chưa đăng nhập thật bằng tài khoản nhân viên.
- **28/12/2026** — Hướng dẫn thêm bài "Ai thấy gì, làm gì" (phân quyền Quản lý / nhân viên), bản in chi tiết 21 trang. Đang đúng theo máy chủ: nhân viên chỉ bấm + chỉ được báo việc của mình; nhưng VẪN XEM ĐƯỢC mọi đơn, mọi cơ sở, tiền, COD (anh chốt 15/12 "mở hết ra").
- **28/12/2026** — Đổi tên vai Thủ kho → Nhân viên. Tờ danh sách tài khoản dựng lại bằng `scripts/huong-dan/danh-sach-tk.js` (lấy từ CSDL, đổi người thì chạy lại).
- **28/12/2026** — Xoá tài khoản `jaycie` (chưa đăng nhập lần nào, không giữ đơn); còn 17 tài khoản. Quản lý nhân sự thêm đời máy, lần mở app, nhãn "Máy này" để phân biệt 2 iPhone (mục 3v).
- **28/12/2026** — Anh (ảnh 12:49): mở menu trái ở trang Đơn hàng thì trang phải lùi sang phải cho cân → đẩy nội dung, không che; ☰ để mở / đóng, nhớ trên máy. Thử 1024 / 1366 / 1915. Anh hỏi ghi nhận thiết bị có chuẩn không → sửa các chỗ ghi nhận sai (mục 3v).
- **28/12/2026** — Gộp thành Quản lý nhân sự (mục 3v). Bỏ bài "Xem ai chưa bật thông báo" khỏi hướng dẫn, bộ in chi tiết còn 20 trang. Kiểm: 9 ca lưu trên máy chủ trong giao dịch rồi huỷ; giao diện 360 / 390 / 1366 không tràn; vai Quản lý không thấy mục này.
- **28/12/2026** — Anh (ảnh 11:59): menu trái ở trang Đơn hàng mở ra không tự thu → em hiểu nhầm thành tự thu menu khi rê chuột ra; đã bỏ, xem dòng 12:49 phía trên.
- **28/12/2026** — Trang Hướng dẫn trong app + thêm phần thông báo vào bộ in A5 (tổng quan 3 trang, chi tiết 21 trang) (mục 3u). Kiểm: 26 bài ở 360 / 390 / 1366 không tràn, không lỗi. Anh vướng bật thông báo vì mở bằng Safari mà app im lặng → thêm hộp chỉ cách làm và máy tự báo lý do.
- **28/12/2026** — Thinh Ho (ảnh 11:15): kiểm chức năng thông báo điện thoại. Trước đó app chỉ có chuông khi đang mở, gửi chung cho mọi người → làm thông báo đẩy (mục 3t). Kiểm: đi đủ vòng đời đơn trên máy chủ trong giao dịch rồi huỷ (đúng người, không trùng, nhắc hạn, quá hạn, sự cố); mã hoá giải ra đúng; gửi thật CSDL → Edge → Google → Chrome, cả khi đã đóng app; giao diện 360 / 390 / 1366 không tràn.
- **28/12/2026** — Anh: "oanh bùi cũng là tk kinh doanh", hỏi lại anh chốt **chuyển hẳn sang Kinh doanh** → `tht172` từ Quản trị về Kinh doanh (thay chốt 25/12; có dòng trong `vh_so_sua`), in lại danh sách tài khoản. Quản trị còn đúng 1 tài khoản `admin`. Máy chủ dùng chung sập thêm lần nữa 10:30–10:34; 10:41:10 có lệnh tắt chủ động (chưa rõ ai bấm), chạy lại 10:42:52, vẫn gói Micro. Đã nhắn phiên App kế toán 2 tin về giảm tải.
- **28/12/2026** — Trang Đơn hàng báo "canceling statement due to statement timeout": máy chủ Supabase dùng chung (gói Micro 1 GB) quá tải từ 10:13, sập rồi tự khởi động lại 10:16, còn nghẽn tới 10:24; hầu hết lượt hỏng là báo cáo app Kế toán (`kt_ds`, `kt_bao_cao`, `kt_doi_soat`…), app này dính 2 lượt `vh_bang` (câu chính chạy lại chỉ 41 ms). Sửa phía trang: `rpc()` tự thử lại 2 lần (hàm ghi chỉ thử lại khi máy chủ chắc chắn đã huỷ), báo tiếng Việt + nút Thử lại (`loiTai`), ẩn hàng lọc trống khi chưa tải được. Thử 8 kiểu hỏng bằng máy chủ giả. Nhật ký Supabase nay đọc ở `/analytics/endpoints/logs` (đường `logs.all` đã bị gỡ).
- **28/12/2026** — Hướng dẫn chi tiết 18 trang có hình (chụp app thật chạy dữ liệu giả) + chuyển bộ tổng quan sang khổ A5 (Thinh Ho nhắn "in cho nhỏ gọn"): `Desktop\Huong dan app Van hanh don\In A5 - ….pdf`, bỏ bản A4; không đưa vào repo (có danh sách nhân sự). Vừa làm vừa soát lỗi, đã sửa: (1) điện thoại từ 23/12 mọi hộp nhập (Phân công, Ghi xử lý, Đối soát COD, lệch cước, sửa / thêm / huỷ vận đơn, Mốc cảnh báo) chỉ hiện màn tối vì `.hop.rong` dính luật ẩn `.rong` → **đừng đặt lớp `rong` / `hep` cho hộp nào cần hiện ở cả hai bên**; (2) hộp chọn ngày tràn lề máy 360px; (3) nút ✕ ở Kế hoạch ca sau, nút Chép quá nhỏ; (4) ô tick xô lệch, nút Lưu dính sát ô nhập trong hộp. Đã thử 21 luồng ghi / in / phân quyền × 2 cỡ màn bằng máy chủ giả; CHƯA thử với máy chủ thật và máy iPhone / Android thật.
- **28/12/2026** — Anh: tách danh sách tài khoản ra khỏi hướng dẫn → để riêng ở `Desktop\Danh sach tai khoan app Van hanh don`; thư mục hướng dẫn không còn tên / tài khoản nhân sự (tổng quan còn 2 trang).
- **28/12/2026** — Thinh Ho (ảnh Zalo): làm 3 tờ A4 trực quan (cài app iPhone / Android; hướng dẫn Ban quản lý; danh sách tài khoản KHÔNG có mật khẩu), PNG + PDF ở `Desktop\Huong dan app Van hanh don` trên máy anh, không đưa vào repo vì có danh sách nhân sự. Anh dặn: gọn, trực quan, không dài dòng. Hình điện thoại là hình vẽ minh hoạ, không phải ảnh chụp app.
- **28/12/2026** — Điện thoại: ẩn đơn mẫu ghim đầu danh sách, thay bằng nút "Xem mẫu" cạnh Bộ lọc (mở thẳng phiếu mẫu); ô ngày rút gọn "22/12 – 28/12". Sau đó anh chốt PC cũng vậy: bỏ dòng mẫu khỏi bảng, nút "Xem mẫu" cạnh "+ Đề xuất đơn mới".
- **28/12/2026** — Điện thoại: cân đối các hàng ô (nhãn 1 dòng, ô bằng nhau; nhãn ngắn chỉ trên điện thoại qua `dtNgan`), đưa chữ về 6 cỡ chuẩn 17/16/15/13/12/11 (trước 15 cỡ), ô nhập 16px để iPhone không tự phóng to. Đo 390 + 360px; PC 1440 so 6 màn trùng điểm ảnh.
- **28/12/2026** — Điện thoại: BỎ mọi chỗ kéo ngang (anh: "nhiều cái phải kéo ngang lắm"; chuẩn = web app mở từ màn hình chính iPhone 14, 390px; không được tác động giao diện web PC). Thẻ bước lưới 3×3, tab cơ sở chia đều, nhãn trạng thái xếp lưới, đầu phiếu nhãn xuống dòng, bảng Báo cáo cuối ngày thành thẻ (`data-l`), nút Xoá phiếu xuống cạnh "Báo phát sinh vấn đề". Dò tự động 19 màn ở 390px: không còn khung cuộn ngang; PC 1440 so ảnh 8 màn trước / sau giống. CHƯA thử iPhone thật.
- **28/12/2026** — Điện thoại thoáng hơn (khối CSS cuối `index.html`, chỉ ≤ 999px) + nút Cài app (mục 3p). Thẻ đơn bỏ Ngày tạo / Bàn giao / Cước và nút "Xem" (bấm thẻ để mở); nút Đề xuất lên thanh đầu, Báo cáo cuối ngày vào mục Tài khoản; nhãn trạng thái 1 hàng vuốt ngang; thanh đầu phiếu 153 → 77px. Thử Chrome ẩn 390 + 360px với dữ liệu thật đọc trong giao dịch huỷ. CHƯA thử máy thật.
- **25/12/2026** — Làm góp ý Thinh Ho cho 2 luồng cửa hàng tự vận chuyển (mục 3s). Kiểm: máy chủ chạy thử trên DH002337 + DHSPE_2210234H5G23DE trong 1 giao dịch rồi huỷ (thanh toán, chặn sai, cộng dồn, người gửi, điều chuyển, quyền tải ảnh); trang thử Chromium ẩn 1160px + 390px bằng đơn giả lập. Sửa kèm: chữ tên bộ phận tràn khỏi thẻ bước.
- **25/12/2026** — Anh: "nâng nick anh Thịnh và chị Oanh cũng lên quản trị luôn" → `tht172` (Oanh) từ Kinh doanh lên Quản trị, sửa thẳng `vh_tk` (có dòng trong `vh_so_sua`). Trang nhớ vai lúc đăng nhập nên phải đăng xuất, vào lại mới hiện menu quản trị. Thịnh chưa làm được: không có tài khoản (mục 4).
- **24/12/2026** — Làm luồng cửa hàng tự đóng + tự vận chuyển theo thông báo BGĐ (mục 3s), cài máy chủ với công tắc TẮT. Kiểm: 2 luồng chạy trên máy chủ thật trong giao dịch rồi huỷ (sai cơ sở, sai người, thiếu ảnh, thu quá số, bấm lại đều bị chặn); web thử bằng Chrome ẩn 1600 + 390px với dữ liệu chụp từng chặng; so bản cũ / mới trên đơn đang có: chỉ khác 1 dòng bộ lọc tiền. Tự sửa khi thử: nhãn lịch giao bị xám, chữ giờ đè nội dung, ô Người đi giao hiện nhầm mục, nhãn bước tràn thẻ.
- **24/12/2026** — Giao vận nội bộ: đơn đã xong / hoàn mà không có giờ hẹn bị rơi khỏi lịch (anh thử DH000675) → xếp vào ngày xong. Lỗi có từ lúc làm mục 3m.
- **24/12/2026** — Bước 06 Nội bộ giao: bỏ các ô chỉ dành cho hãng (mục 3m). Thử Chrome ẩn với đơn giả lập, chặn mạng: ô hiện + dữ liệu gửi đúng cho Nội bộ giao và Nhất Tín.
- **24/12/2026** — Tem dán thùng làm lại theo ảnh mẫu Thinh Ho. Thử: xuất PDF 100×150 bằng Chrome ẩn, 3 kiểu đơn (thường 4 kiện, mã sàn dài 12 kiện, điều chuyển), đọc lại mã vạch 17/17 đúng ở độ nét 203 dpi. Dữ liệu thử là giả lập, không ghi đơn thật.
- **23/12/2026 17:25** — Tắt mã chung. Thử: mã cũ bị từ chối cả xem lẫn ghi, không tăng lượt sai; 5 vai tài khoản vẫn vào được; máy còn nhớ mã cũ tự hiện ô đăng nhập.
- **23/12/2026 17:30** — Mục 3r (Phương án 3). Thử: 58/58 bài kiểm máy chủ + số thanh ngày khớp tài liệu trong giao dịch tự huỷ; chạy trang bằng Chrome ẩn 1726 / 1366 / 390px, 5 vai, 13 gói gửi từ nút bấm chạy lại trên hàm thật đều được; 606 đơn bảng ~0,4 giây. **Đã cài CSDL + lên web 17:20**, dữ liệu trước / sau giống hệt (2 đơn, 12 nhật ký, 79 vận đơn). Đơn thật đầu tiên DH003046 vào lúc 17:17, đang ở bước 02. Lỗi tự bắt và sửa: báo cáo tính đơn chưa giao là "giao đủ"; lớp chữ `cam` trùng màn hình camera làm đen trang.
- **23/12/2026 14:30** — Anh hỏi báo cáo ở đâu (nick admin, máy đang vào mã chung). Sửa lỗi: đổi từ mã chung sang tài khoản ở trang khác trang đơn thì menu vẫn ẩn Báo cáo (nhớ `dcMC` của người trước).
- **23/12/2026 chiều** — Rà phân quyền 5 vai trên máy chủ thật (giao dịch tự huỷ): thấy 3 chỗ hở của mục 3q, đã vá + thử lại đạt. Bỏ nút "Đổi tên người cập nhật".
- **23/12/2026** — Mục 3q. Thử: giao dịch huỷ (12 đơn Kiot qua đủ các bước, 3 tài khoản tạm; vai khác bị chặn 03–04, báo vấn đề không kéo đơn 03 về 02), chụp + bấm nút bằng Chrome ẩn 1600 / 1366 / 390px trên dữ liệu đó. Không ghi đơn thật nào; ảnh, hồ sơ, dữ liệu tạm đã xoá.
- **22/12/2026** — Xoá 7 phiếu test để chạy thật (DH003306, DH003299, DH003286, DH002916, DH000998, TRF002643, TRF002640), bản sao ở `vh_don_xoa`; còn mỗi đơn MẪU DH003212. Đổi 7 mật khẩu tài khoản vì Claude lỡ in ra phiên làm việc; sửa tên tht25, tht175; đối chiếu 17/17 mật khẩu trong file khớp máy chủ.
- **22/12/2026** — PWA (mục 3p). Thử bằng Chrome ẩn trên máy: cài được, tải lại lấy bản mới, mất mạng vẫn mở app. CHƯA thử iPhone / Android thật.
- **22/12/2026** — Lịch Chạy Đơn thay Gantt. Thử: cách tính ngày trong giao dịch huỷ, chụp 1600 + 390px (ngày hẹn giả lập trong trình duyệt), nút Xếp lịch chặn trước khi gửi. CHƯA thử điện thoại thật; 6 đơn đang có đều chưa có ngày nên lịch thật còn trống.
- **22/12/2026** — Đợt mục 3o. Thử: ghi thật trong giao dịch huỷ (đề xuất có ngày cần, đóng 2 người + kích thước, view Kế toán, gọi kiểu cũ 4 tham số), chụp 1600 / 1366 / 1120 / 390px bằng Chrome ẩn (ngày khách cần giả lập trong trình duyệt), nút Lưu bước 05 chặn trước khi gửi.
  Lỗi tự bắt trước khi lên: đầu bảng Gantt trùng tên lớp `.dau` với thanh đầu trang → cột ngày lệch + nền đen trên điện thoại. CHƯA thử trên điện thoại thật.
- **21/12/2026** — Nút Xoá phiếu (mục 3n) + cảnh báo chưa gửi tính từ lúc đề xuất. **Lỗi tự bắt trước khi lên:** bản đầu `vh_xoa_don` dùng `if not (...)` — vào bằng mã chung biểu thức ra NULL nên KHÔNG chặn
  → ai có mã chung cũng xoá được; sửa bằng `coalesce(..., false)` rồi mới thử mã chung (bị chặn đúng). Chưa phiếu nào bị xoá (`vh_don_xoa` = 0 dòng).
  Thử: giao dịch huỷ (người khác bị chặn · người tạo xoá được · đơn mẫu bị chặn · khôi phục đủ); nút: mã chung không thấy, admin thấy (phiên admin thử 10 phút, đã xoá ngay). CHƯA bấm xoá thật phiếu nào.
  **Lỗi sổ việc:** lần ghi mục 3m em làm mất dòng tiêu đề "## 4. ĐANG CHỜ ANH" (nội dung còn, dính vào 3m) — đã thêm lại.
- **21/12/2026** — Giao vận nội bộ (mục 3m). Thử: mượn tạm đơn test DH003306 gán "Nội bộ giao" + Vũ Mạnh Cường + hẹn 22/12 09:30 để chụp lịch (~3 phút, khoảng 14:4x giờ VN),
  rồi trả lại đúng như cũ (bước 05, không hãng, bỏ mục 06). **Lỗi quy trình:** lúc đó đơn đang có người dùng thử (14:30 Admin gắn phiếu TRF002640) — lẽ ra phải thử trên dữ liệu giả riêng. Bước 06 thử đổi hãng trên trang, KHÔNG lưu.
- **21/12/2026** — Đợt 3 Jaycie (mục 3l): trang Đơn hàng mở ra = Đang treo (01–04), thanh thẻ đúng 8 bước + Cần chú ý riêng, thư mục cơ sở đếm đơn treo, đơn 01–06 không bị khoảng ngày che.
  Lỗi tự bắt khi thử: bản đầu làm đơn MẪU mất khi chọn khoảng ngày cũ → đã sửa. Tạo 17 tài khoản (mật khẩu chỉ trong `vh-tk.local.txt`). Chụp 1600 + 390px (Chrome ẩn, đã xoá).
- **21/12/2026** — Phiếu yêu cầu xuất kho: anh bảo bỏ ô chữ "SHIDAI" rồi "nhầm, thay logo này vào" → đầu phiếu dùng ảnh logo anh gửi (`logo-shidai.png`, 137×56 — ảnh nhỏ, in ra hơi mờ; có file logo nét hơn thì gửi em thay). Mọi phiếu (cả Chánh Tâm / Hiền Thủy) dùng chung logo này như mẫu Kiot.
- **21/12/2026** — Phiếu yêu cầu xuất kho theo đúng mẫu Kiot anh gửi (ảnh phiếu DH003288): logo cơ sở, Mã phiếu, Ngày chuyển, Người gửi (NVKD) / Kênh bán / Ghi chú đơn Kiot | Người nhận + địa chỉ,
  bảng STT · Mã · Hình ảnh · Tên · ĐVT · SL Đặt · SL chuyển · Thực nhận, dòng "Hàng nhận nguyên đai nguyên kiện…", 6 ô ký (Bên Nhận · NV Giao Vận · QL Kho · NV Thủ Kho · NV Soạn Hàng · NV Lập Phiếu).
  Ảnh + ĐVT: hàm mới `vh_in_phieu` đọc `kt_kiot_hang` (app kế toán) rồi `sp_hang` — CHỈ ĐỌC (`supabase-schema-vh-in-phieu.sql`). Ghi chú đơn: Edge `vh-api` việc mới `kiot_don` (GET /orders/code, chỉ đọc, chỉ trả ghi chú + kênh).
  Kiểm: kiot_don DH003288 ra đúng ghi chú như ảnh mẫu; chụp phiếu DH003306 + TRF002643 (Chrome ẩn, đã xoá). CHƯA in trên máy in thật. Phiếu nội bộ dùng cùng mẫu (Người gửi = cơ sở xuất, Người nhận = cơ sở đến).
- **21/12/2026** — Đợt 2 Jaycie (mục 3k): thư mục cơ sở (đơn + vận đơn), đề xuất theo cơ sở, Ngày tạo có năm, cột Loại, in phiếu yêu cầu xuất kho trên app, thẻ số liệu dạng mũi tên.
  Kiểm: RPC qua REST bằng mã chung (vận đơn Chánh Tâm 4 / Tổng kho 19 / chưa rõ 55; tìm DH0033 lọc Hiền Thủy chỉ ra DH003305; phiếu chuyển xuất từ Chánh Tâm 3); chụp Chrome ẩn 1600 / 1300 / 390px: danh sách, Vận đơn, hộp đề xuất, phiếu in DH003306.
  Em làm sai rồi tự sửa: chữ "Điều chuyển nội bộ" tràn cột Loại → cho xuống dòng; công cụ chụp chạy 2 bản cùng cổng bị treo → đã tắt đúng tiến trình của em, xoá hồ sơ tạm. Link Kiot CHƯA kiểm lại được (Chrome extension mất kết nối) — đã bỏ theo phản ánh Jaycie.
- **21/12/2026** — Sửa nút "Có bản mới · Tải lại" (anh: "chưa thấy gì"): lỗi của em — mốc so sánh lấy ETag máy chủ lúc mở trang, nên trang mở từ bộ nhớ đệm (Pages giữ 10 phút) mà máy chủ đã có bản mới thì không bao giờ hiện.
  Nay so mã chương trình của trang đang chạy với mã trên máy chủ (HEAD 3 phút / lần, ETag đổi mới tải cả trang để so).
  Anh gửi mẫu → đổi nút trên thanh đầu thành thanh nổi giữa đáy màn "Đã có bản cập nhật mới (dd/mm hh:mm)" + nút trắng "Tải lại" (giờ = lúc GitHub đăng bản mới, giờ VN; không đánh số phiên bản tay).
- **21/12/2026** — 6 đề xuất Jaycie + STT (mục 3j). Kiểm: SQL chạy thử trong giao dịch tự huỷ (đề xuất TRF002641, gắn cho DH003306, ghi 02 → 05 → 07, phiếu đơn trả đủ hàng / trạng thái Kiot, lọc loại nb, đề xuất đơn cửa hàng tự đóng,
  Kiot báo Đã nhận → tự sang 08 "Kiot (tự động)"); nút Tải lại từ Kiot (lần 2 trong 1 phút bị bỏ qua đúng); chụp 1600 + 390px: danh sách cột Ngày, hộp 2 thẻ, phiếu mẫu, phiếu nội bộ / cửa hàng / điều chuyển (giả lập trong trình duyệt, không ghi dữ liệu), trang in tem + danh sách hàng.
  Em làm sai rồi tự sửa: ngày đặt ở cột Ngày + ngày đóng trên tem lúc đầu ra dạng 2026-12-07T01:44… → đổi sang dd/mm; ô Loại đơn trên điện thoại lúc đầu nằm ngoài "Bộ lọc ▼".
  Lúc đầu em nói phiếu chuyển hàng phải chờ app MKT đồng bộ — anh sửa: app này tự lấy API Kiot.
- **21/12/2026** — Popup rộng thay chia đôi (chỉ CSS + nghe bấm nền / Esc; giữ nguyên `datBen`, `#ben`). Chữ trong popup to hơn (14.5px, mã đơn 21px). Em làm sai rồi tự sửa: lớp nền mờ dần bằng opacity làm trình duyệt không vẽ nội dung lúc chụp thử → đổi sang ẩn / hiện thẳng.
  Bỏ luật thu menu trái khi mở đơn (màn 1000–1499px). Kiểm 1600px: phiếu đơn DH003306, vận đơn CP17686604105, bấm nền → đóng.
- **21/12/2026** — Ghim đơn mẫu (`supabase-schema-vh-mau-ghim.sql`: cột `vh_don.mau`; sửa `vh__loc`, `vh_ds`, `vh_chuong`, `vh_bang_ke`, `vh_cap_nhat`, `vh_don_ct`, `vh__them_tep_sv`, `vh__xoa_tep_sv`). Kiểm: lọc năm 2020 + chữ tìm vô nghĩa vẫn ra đơn mẫu, số đếm 0, trang 2 không lặp, sửa bị chặn, phiếu mẫu 0 nút sửa; 1400 + 390px.
- **21/12/2026** — Nút "Có bản mới · Tải lại" (anh: "cho nút hiện có bản mới đề xuất f5 nhé"): trang hỏi GitHub Pages ETag (HEAD, 3 phút / lần + khi quay lại tab), khác lúc mở → nút vàng nháy cạnh chuông, bấm = F5.
  Pages để cache 10 phút (max-age=600) nên nút có thể hiện chậm tới ~10 phút sau khi đẩy. Máy đang mở bản cũ phải F5 tay 1 lần để có nút này.
- **21/12/2026** — Đơn mẫu (anh: "tạo cho t 1 cái quản lý đơn hàng mẫu điền đủ tất cả các bước"): **DH003212** (đơn Kiot thật, vận đơn Nhất Tín thật CP17686604105 đã giao) đủ 01 → 08 có điều chuyển,
  ghi trực tiếp `vh_don` + 11 dòng `vh_buoc` (`supabase-schema-vh-don-mau.sql`, nguoi_id 'mau'). Người làm / mã DC00125 / cước 185.000 / giờ các bước là SỐ LIỆU MẪU; không có ảnh / video. Lệnh xoá ghi ở đầu file.
- **21/12/2026** — Đơn hàng: bỏ tự hiện đơn Kiot, thêm "+ Đề xuất đơn hàng mới" (`supabase-schema-vh-len-don.sql`: cột `vh_don.len_luc/len_boi`, hàm mới `vh_tim_kiot`, `vh_len_don`; sửa `vh__loc`, `vh_cap_nhat` (chỉ ghi đơn đã đề xuất), `vh_don_ct` (cờ `chua_len`), `vh__vd_gan`, `vh__quet_ghi_chu_hd` (đơn chưa đề xuất → kq `chua_len`, chỉ nối vận đơn)).
  Lọc ngày ở trang đơn hàng tính theo NGÀY ĐỀ XUẤT (len_luc), không theo ngày đặt Kiot (anh 21/12 không thấy đơn mẫu đặt 07/12 ở "7 ngày").
  **Xoá sạch** 26 đơn + 54 dòng nhật ký cũ của trang đơn hàng (0 ảnh / video); sao lưu ở `vh_don_bk_1221`, `vh_buoc_bk_1221` (RLS bật, anon / authenticated không đọc được). 23 vận đơn vẫn nối mã DH. Mở đơn chưa đề xuất (từ trang Vận đơn) → thẻ "Chưa đề xuất" + nút đề xuất.
  Thẻ số liệu (cả 2 trang) đổi thành thẻ nhỏ tô kín màu (anh: "nhỏ thôi, theo dạng thẻ, kín màu cả ô"). Kiểm: hàm trong giao dịch hoàn tác (đề xuất DH003059 → 01 + kéo vận đơn CP17391842480 → Đã giao; đề xuất lại → "đã có"), giao diện 1400 + 390px.
- **19/12/2026** — Chọn hàng từ đơn làm lại (anh gửi ảnh 5 tượng bày sẵn: "lúc gõ hẵng gợi ý"): bỏ danh sách bày sẵn; gõ thẳng vào ô ghi chú (02) / hàng – SL (03), chữ sau dấu phẩy cuối là chữ tìm
  (không dấu, đủ các chữ là khớp, không cần liền nhau) → tối đa 6 gợi ý dưới ô; chạm / Enter = điền "MÃ Tên rút gọn ~40 ký tự… xSL, "; món đã chọn không gợi ý lại; gõ ghi chú tự do (không khớp hàng) thì không hiện gì.
  2 ô này nới 200 → 1000 ký tự (máy chủ không giới hạn ghi_chu). Em làm sai rồi tự sửa: lần đầu so cả cụm liền nhau nên "xanh 19" không ra. Kiểm dữ liệu giả 390 + 1440px.
- **19/12/2026** — Ẩn bước không cần (anh: "nhận diện các tình huống, bước nào không cần thiết phải hiện thì chủ động hide đi"): đơn không điều chuyển → không vẽ 03 + 04 (02 đã ghi "Điều chuyển: Không"; bấm Sửa ở 02 tích "Cần điều chuyển" thì 03–04 hiện lại);
  đơn huỷ → chỉ còn 01 "Đã huỷ trên Kiot"; bước đã xong mà không có ảnh thì bỏ dòng "Chưa có ảnh / video". Áp dụng cả máy tính lẫn điện thoại. Kiểm dữ liệu giả 1440 + 390px.
- **19/12/2026** — Tối ưu điện thoại + camera trong trang + chọn hàng từ đơn + ảnh nhẹ (chỉ `index.html`, không đổi SQL / Edge).
  Điện thoại (< 1000px): thanh đầu gọn ("In bảng kê" vào menu Tài khoản, nút "Dán mã" / "+ Thêm mã" ngắn); thẻ số liệu thành 1 hàng trượt ngang; bộ lọc Đơn hàng thu gọn (Thời gian + nút "Bộ lọc" có số bộ lọc đang bật);
  thẻ đơn có nút "Tiếp nhận" to; mở đơn thì ẩn thanh xanh, thanh mã đơn dính đỉnh màn; phiếu: bước đã xong / chưa tới thu 1 dòng (chạm mở), bước đang làm luôn mở; bảng hành trình vận đơn gọn (không trượt ngang).
  Sửa lỗi cũ: trang Vận đơn khung ≤ 600px 6 thẻ mỗi thẻ 1 hàng. Ảnh / video: 3 nút to Chụp ảnh · Quay video · Thư viện; Chụp / Quay mở **camera ngay trong trang** (trình duyệt hỏi quyền camera; chụp liên tiếp, quay ≤ 2 phút 720p ~1,2 Mbit/s,
  xem lại / bỏ từng tấm, "Tải lên (n)" 1 lượt; không cho phép / máy không hỗ trợ → nút "Camera của máy" như cũ). Ảnh nén 1280px chất 0,7 (trước 1600px / 0,8). Lúc tải: ô ảnh nhỏ từng tệp + thanh %. Ô video trong lưới hiện khung hình đầu.
  Bước 02 (ghi chú thiếu hàng) + 03 (hàng – số lượng): ô chọn hàng từ danh sách hàng bước 01 (chạm chọn, sửa số lượng, > 6 mặt thì gõ mã / tên không dấu để lọc, Enter chọn khi còn 1 kết quả) → tự điền "Thiếu: MÃ Tên xSL, …"; ô chữ vẫn sửa tay được.
  Kiểm: Chrome ẩn trên Mac, dữ liệu GIẢ (máy Mac không có khoá / mã chung), camera giả của Chrome: 390px danh sách / bộ lọc / phiếu / chọn hàng / camera chụp 2 + quay 3s / tải lên (giả) / Vận đơn / chi tiết vận đơn; 1440px chia đôi vẫn như cũ. Không lỗi JS.
  CHƯA: điện thoại thật (iPhone Safari / Android Chrome: quyền camera, quay mp4 / webm, khung hình video trong lưới — iPhone có thể vẫn hiện ô đen ▶), chưa tải tệp thật lên máy chủ, chưa bấm Lưu trên đơn thật.
- **17/12/2026** — Danh sách nhân sự để chọn + thu gọn danh sách hàng > 4 mặt (mục 3i). Thử trên Edge ẩn 1440px bằng mã chung, đơn thật DH003173 (7 mặt) + DH003291 (14 mặt): thu gọn / mở đúng, 16 nhân sự tải được, chọn nhiều người thêm / bỏ đúng, màn Danh sách nhân sự + Sửa hiện đúng, không lỗi JS. KHÔNG bấm Lưu trên đơn thật, CHƯA thử lưu nhân sự bằng tài khoản Quản trị, CHƯA thử ô gõ bước 05 trên trình duyệt (chỉ kiểm cú pháp). Em làm sai rồi sửa: nút sửa ký hiệu ✏ hiện thành vạch đen → đổi chữ "Sửa". Đã xoá hồ sơ + ảnh.
- **17/12/2026** — Tối ưu giao diện máy tính (anh: "tối ưu lại giao diện 1 lượt"): Đơn hàng + Vận đơn gộp thẻ số liệu và dải nút thành 1 hàng thẻ (Đơn: Tổng · Cần chú ý · Chưa bàn giao VC · Đang vận chuyển · Khách đã nhận đủ; Phát sinh vấn đề / Hoàn / Huỷ vào ô Giai đoạn. Vận đơn: Tổng · Cần chú ý · Chưa gắn đơn · Chờ lấy · Đang xử lý · Giao thành công; Hoàn / Huỷ vào ô Trạng thái hãng). Bảng vận đơn: bỏ cột Người gửi khi khung < 1600px (gần như luôn là shop), hành trình + người nhận tối đa 2 dòng. Chia đôi màn: 6 thẻ Vận đơn xếp 3 + 3 (trước bị 3 + 2 + 1). Chụp kiểm 1440px bằng dữ liệu thật (Edge ẩn, đã xoá ảnh + hồ sơ), không lỗi JS. Điện thoại KHÔNG sửa (anh chốt).
- **17/12/2026** — Trang Vận đơn gọn lại (anh: "nhiều quá rối quá"): giữ 4 thẻ số liệu; dải nút còn Tất cả · Cần chú ý · Chưa gắn đơn · Hoàn · Huỷ; trạng thái chi tiết (chờ lấy, đang vận chuyển, đang giao, sự cố, hãng chưa thấy, đã giao) sang ô chọn "Trạng thái hãng" ở hàng Bộ lọc — như trang Đơn hàng. Chưa chụp màn hình.
- **17/12/2026** — GHN + Viettel Post tự cập nhật trạng thái (mục 3h): SQL `supabase-schema-vh-hang.sql` (bỏ khoá cứng nhattin, mã chung theo bộ Nhất Tín), Edge `vh-api` (GHN tra theo mã, webhook VTP), trang Vận đơn nhiều hãng, cài webhook VTP. Thử bằng gói / mã giả rồi xoá. CHƯA thử đơn thật của 2 hãng, CHƯA chụp màn hình trang.
- **17/12/2026** — Thử API Viettel Post (`scripts/vtp-thu.js`, POST partner.viettelpost.vn/v2/user/Login) bằng TK Hiền Thuỷ: sai tên / mật khẩu (thử 2 lần rồi dừng). GHN: trang đăng nhập có Cloudflare Turnstile → không tự đăng nhập, chờ Token API (mục 4). Đã đóng Edge ẩn + xoá hồ sơ tạm.
- **17/12/2026** — Thử `VTP_TOKEN` anh gửi: listInventory báo thẻ không hợp lệ (giống thẻ bịa); listService trả OK cả khi không có thẻ nên không dùng để kiểm. Em làm sai: chạy lại `vtp-thu.js` nên thử mật khẩu VTP lần 3 (vẫn sai) → đã sửa script, có thẻ thì không thử mật khẩu.
- **17/12/2026** — GHN: token Shidai nối API được (4 cửa hàng, `scripts/ghn-thu.js`), chưa có mã GHN thật để thử tra.
- **17/12/2026** — Đọc tài liệu partner2.viettelpost.vn: token "Quản lý token" phải đổi qua `/v2/user/LoginVTP` → nối API Viettel Post được (5 kho). Không có API tra theo mã vận đơn, trạng thái chỉ về qua webhook. Đã xoá file tải về.
- **16/12/2026** — Ô COD (01 Yêu cầu xuất + 06 Đặt vận chuyển) tự chấm hàng nghìn khi gõ (5.000.000), giữ đúng vị trí con trỏ khi chèn / xoá giữa số, lưu vẫn là số. Thử trên Chrome ẩn: gõ từng số, dán "12.345.678abc", "0005", chèn giữa số — đúng. CHƯA thử trên điện thoại thật. Ô Cước (đ) giữ nguyên (anh chỉ nói COD).
- **16/12/2026** — Dải nút trạng thái trang Đơn hàng bỏ Vấn đề · Chưa bàn giao VC · Hãng đã giao · Khách nhận đủ (vẫn lọc được bằng thẻ số liệu phía trên + ô Giai đoạn), còn Tất cả · Cần chú ý · Đang vận chuyển · Hoàn · Huỷ. Mọi nút lọc `.tab-tt` (Đơn hàng + Vận đơn) tô kín màu trạng thái, số trong ô trắng; nút đang chọn = vòng viền ngoài cùng màu. Em làm sai rồi tự sửa: lần đầu nút chọn bị luật cũ `.chip.chon` đè thành xanh đậm. Chụp trang thử (chỉ dải nút, Chrome ẩn) — CHƯA chụp trên dữ liệu thật / điện thoại.
- **15/12/2026 tối** — Bộ lọc giai đoạn tách riêng (anh: "filter giai đoạn để ở 1 dropdown riêng, còn bt chỉ có các trạng thái chính"). Dải nút còn: Tất cả · Cần chú ý · Vấn đề · Chưa bàn giao VC · Đang vận chuyển · Hãng đã giao · Khách nhận đủ · Hoàn · Huỷ. Ô "Giai đoạn" (Bộ lọc, có số đơn): 01 Yêu cầu xuất · 02 Tiếp nhận · 03–04 Điều chuyển · 05 Đã đóng · 06 Đặt VC · 07 Bàn giao VC · Đang vận chuyển (hãng) · Hãng đã giao · 08 Khách nhận đủ. Cùng 1 bộ lọc (chọn bên này thì bên kia về Tất cả), không đổi SQL. Chụp 1440 / 1366 chia đôi / 1920 / 390px + thử chọn "05 Đã đóng" ra đúng 1 đơn; không lỗi JS. Trang Vận đơn Nhất Tín giữ nguyên dải nút.
- **15/12/2026 tối** — Chuông cảnh báo (anh: "cảnh báo phải có chuông, để cảnh báo tới quản lý khi có vấn đề"). Hàm `vh_chuong` (`supabase-schema-vh-chuong.sql`, chỉ đọc): mọi cảnh báo đang mở — đơn 30 ngày + vận đơn Nhất Tín chưa gắn đơn, kèm lúc phát sinh. Trang: chuông trên thanh đầu, số đỏ = cảnh báo máy này chưa xem; bấm mở khung nhóm theo loại (Vấn đề → Sự cố → Thiếu kiện → Quá hẹn → Trễ hẹn → Đứng im → Chưa lấy → Chưa gửi), bấm dòng mở đơn / vận đơn. Hỏi 2 phút / lần; cảnh báo MỚI → chuông rung + kêu "ting" (tắt được) + thông báo trình duyệt (bấm "Bật" để cho phép). Thử thật bằng mã chung: 46 cảnh báo (39 chưa gửi, 5 quá hẹn, 1 sự cố, 1 chưa lấy) khớp số soát tay; chụp 1440 + 390px, không lỗi JS. CHƯA: thông báo khi trang ĐÓNG (cần Web Push / Zalo OA); iPhone chỉ có thông báo khi thêm app ra màn hình chính; chưa thử tiếng + thông báo trên máy thật (Edge ẩn không phát tiếng).
- **15/12/2026** — Cân lại tỉ lệ toàn trang (anh: "không để xuống dòng 1 chữ, không để phần bị che khuất / cắt"). Chữ xuống dòng chia đều (text-wrap pretty / balance), bỏ cắt "…" tên khách / Sale (xuống dòng đủ chữ), thêm nấc cột 901–1100px (chia đôi màn 1920: bỏ STT; trang Vận đơn bỏ STT · Dịch vụ · HTTT → COD + Tra cứu không bị cắt), dải chip trạng thái xuống hàng + tự chia đều hàng (hết chip lẻ), 5 thẻ số liệu không rơi lẻ (3+2 / 1+2+2), bộ lọc khung hẹp lưới 4 ô, phiếu đơn cột bước 196px + khung phải < 1080px thì "Hoạt động" xuống dưới, tên Sale không bẻ đôi. Sửa kèm lỗi cũ: nút "In bảng kê" trên điện thoại chữ trắng nền trắng. Em làm hỏng rồi tự sửa: `text-wrap:balance` (viết tắt) đè mất nowrap của chip → dùng `text-wrap-style`. Chụp Edge ẩn dữ liệu thật (mã chung, chỉ đọc) 1920 / 1600 / 1440 / 1366 / 390px + máy đo chữ cắt / chữ lẻ / tràn: hết lỗi. Điện thoại vẫn giữ dải chip trượt ngang (xếp hàng sẽ chiếm 4–5 hàng). Ảnh + hồ sơ tạm đã xoá.
- **15/12/2026** — Ô tìm (thanh trên): kính lúp đè lên chữ gợi ý trên máy tính do `input[type=search]{padding:6px 9px}` (bản máy tính) ghi đè `padding-left` của `.tim-o input`. Sửa: tăng độ ưu tiên `.tim-o input[type=search]`, giữ dáng cũ (cao 34px, bo 7px).
- **15/12/2026 chiều** — Luồng 8 bước (mục 3g). Chạy `supabase-schema-vh-8buoc.sql` (thêm cột / bước / hàm, chỉ cộng thêm — bản web cũ vẫn chạy trong lúc chờ), triển khai lại `vh-api`
  (giai_doan mới + định vị). Thử thật trên 1 đơn CŨ (DH002707, đặt 16/09) bằng tài khoản thử vai Kinh doanh: đi 01→02 (có điều chuyển)→03→04→05 (3 kiện)→06→mở vấn đề→đóng vấn đề
  →07→lưu lại bước 06→08: đúng bước, ct ghép đúng, nhật ký 11 dòng; trễ hẹn bật khi quá dự kiến; chip Vấn đề đếm đúng; chặn bước sai + vấn đề thiếu nội dung. Chụp Edge ẩn 1440px
  (chia đôi) + 492px. Sau đó xoá hết dấu vết đơn đó (vh_don / vh_buoc = 0) + tài khoản / phiên thử + ảnh + hồ sơ tạm.
  Lỗi gặp + đã sửa: script thử đọc sai trường đăng nhập + khoảng ngày > 400 (ghi dở 2 dòng, đã xoá trước khi chạy lại); nhãn "01 Yêu cầu xuất hàng" dài đè sang cột Khách
  khi chia đôi → rút nhãn + cho xuống dòng; em đặt nhầm nhãn "Ghi chú Kiot" cho ghi chú của app → "Ghi chú gần nhất"; chụp Edge dùng lại 1 hồ sơ → ra ảnh cũ (dùng hồ sơ mới mỗi lần).
  CHƯA: tải ảnh thật + định vị (cần điện thoại thật, Edge ẩn không chụp / không có GPS); Nhất Tín ở bước 06 (đơn thử dùng hãng "Khác" để không gọi Nhất Tín); điện thoại thật.
  Lưu ý: ghi chú lúc "Đã xử lý xong" vấn đề cũng thành "Ghi chú gần nhất" của đơn (như ghi chú các bước khác).
- **15/12/2026 chiều** — Mở xem hết cho mọi vai (`supabase-schema-vh-mo-xem.sql`, chạy 2 lần được; vh_vd_ds thêm người gửi + nội dung hàng), bảng kẻ ô kiểu Nhất Tín, menu trái tự thu.
  Chụp Edge ẩn dữ liệu thật vai Thủ kho (tài khoản thử, đã xoá): 1440 / 1366px trang Vận đơn, chia đôi Đơn hàng, khung 390px. Lỗi gặp + đã sửa: kiểu ô mới đè luật ẩn cột → khi chia đôi hiện đủ cột
  vỡ bảng (thêm !important); đầu cột "HTTT" dính "Tiền thu hộ"; 1366px tràn cột Thao tác (nới mốc ẩn cột). Menu bung khi rê chuột chỉ chụp ép (Edge ẩn không rê chuột được) — CHƯA thử chuột thật.
- **15/12/2026** — Đợt sửa mục 3f. Chạy `supabase-schema-vh-dot2.sql` (lần 1 lỗi "function vh__vc_ghi_sv already exists" do em viết `create function` → sửa `create or replace`, chạy lại được;
  file chạy lại nhiều lần không hỏng). Triển khai `vh-api` (lưu nt, bỏ SĐT). Kéo bù 72/73 vận đơn: 307 kiện; kiểm 0 dòng có "phone", 0 dòng còn histories.
  Kiểm quyền bằng tài khoản thử tạm (vai Quản lý) + mã chung: Thủ kho không có tên / địa chỉ / COD / phí ở vh_vd_ds, vh_vd_ct, vh_don_ct, vh_bang_ke; Quản lý có; không ai có SĐT.
  anon chỉ gọi được 14 hàm trang, hàm nội bộ đã thu quyền. Chụp Edge ẩn với dữ liệu THẬT (đăng nhập tài khoản thử, chỉ đọc) 1440px + khung 390px cả 2 vai, bảng kê ngày 08/12.
  Lỗi gặp + đã sửa: khung thanh toán / dịch vụ 2 cột trong ô chia đôi làm số tiền xuống dòng ("270.06 / 5"); nhãn cảnh báo đè sang cột Khách khi chia đôi; bảng hành trình
  trong phiếu tràn ngang → gộp tỉnh + quận 1 cột; nhãn "Sự cố · Sự cố" lặp; bảng kê hiện "chưa ghi" dù hãng báo số kiện; nút chép dùng ký tự lạ → chữ "Chép";
  lỗi ghép mã do Git Bash đổi "//" đầu dòng thành "/" (2 chỗ chú thích, đã sửa trước khi chạy).
  Tài khoản thử, phiên, ảnh chụp, hồ sơ trình duyệt tạm đã xoá. CHƯA: bấm ghi thật (Nhận đơn / số kiện / Đã đóng) — không muốn đổi đơn thật; chưa thử điện thoại thật; chưa in giấy thật.
- **14/12/2026 tối** — Bộ lọc cơ sở (mục 6). Chạy `supabase-schema-vh-cs.sql` (vh_ds thêm p_cs, trả số đơn từng cơ sở). Gọi thật bằng mã chung 15/11–14/12: tất cả 55 = Shidai 40 + Chánh Tâm 11 + Hiền Thủy 4; lọc Chánh Tâm ra đúng 11 đơn, số trên dải trạng thái theo cơ sở; cơ sở lạ → 0. Trang Vận đơn Nhất Tín CHƯA lọc theo cơ sở (vận đơn chưa gắn đơn không biết cơ sở). CHƯA chụp thử giao diện.
- **14/12/2026 tối** — Khung app kiểu trang quản lý đơn GHN (mục 3). Chụp thử bằng Edge ẩn + dữ liệu giả (không gọi máy chủ thật): 1440px danh sách /
  mở đơn / trang Vận đơn, 1920px mở đơn, 390px (khung nhúng — Edge ẩn không chụp hẹp hơn 492px) danh sách / phiếu. Lỗi gặp + đã sửa: chia đôi ở 1440px cột tiền
  bị tràn; chữ "sự cố" trên dòng đơn không đỏ. CHƯA thử trên điện thoại thật, chưa bấm thử ghi thật (logic ghi giữ như cũ). Ảnh + hồ sơ tạm đã xoá.
- **14/12/2026 tối** — Bỏ trang Việc kho (mục 6). Link cũ `#/kho` tự về Đơn hàng. Kiểm cú pháp JS được; CHƯA mở thử trên trình duyệt.
- **14/12/2026 tối** — Chia đôi màn hình, khung xử lý mọc ra bên phải (mục 3). Thử bằng Edge ẩn + dữ liệu giả (không gọi máy chủ thật): 1920 / 1366 / 1000 / 390px,
  mở / đổi / đóng đơn, xác nhận đóng từ cả 2 bên, bấm nhanh 2 đơn, mở link thẳng, đăng xuất. CHƯA bấm ghi trên đơn thật, chưa thử điện thoại thật.
- **14/12/2026 tối** — Trang đơn thành phiếu 5 bước + đổi màu theo logo Tân Hưng Thịnh (mục 3, mục 6). Chụp thử 390px / 1280px: đơn chờ đóng, đang giao, đã giao.
  CHƯA thử trên điện thoại thật, chưa thử bấm thật các nút (xác nhận đóng / gửi) — logic gọi máy chủ giữ như cũ.
- **14/12/2026 chiều** — Nhập 72 vận đơn Nhất Tín 2026 từ file COD của anh; nới khung ghép (−30/+7 ngày, COD lệch ≤ 0,5%). Kết quả mục 3e. Plugin "Odometer" hiện trên
  Claude Code là plugin đồng bộ từ tài khoản Claude (email marketing) lúc 10:18 — không phải app này, em không cài; gỡ hẳn phải gỡ trên tài khoản claude.ai.
- **14/12/2026** — Tài khoản riêng của app + admin; bỏ tài khoản MKT. Giao diện làm lại 3 trang (Đơn hàng / Việc kho / Vận đơn). Ghép vận đơn ↔ đơn DH tự động
  (mục 3e): 7/8 vận đơn thật tự gắn đúng → 7 đơn DH thật đã sang Đang giao / Đã giao (ghi "Ghép tự động (Nhất Tín)"). Kiểm: đăng nhập đúng / sai, vh_ds bằng thẻ
  phiên, Edge vd_ghep, chụp 4 trang khổ 380px (đã xoá ảnh + hồ sơ tạm, xoá phiên thử). CHƯA thử trên điện thoại thật; chưa thử tài khoản vai Thủ kho / Quản lý qua trang.
- **14/12/2026** — Anh: "điền mã vận đơn vào note được không" → làm quét ghi chú hoá đơn Kiot (mục 3d). Thử thật: tạo hoá đơn giả CHỈ trong phiên thử (bảng tạm, không ghi bảng Kiot)
  gắn DH003273 (đơn thật) → đơn sang Đã gửi VC Nhất Tín + nhật ký đúng + vận đơn nguồn kiot; chạy lần 2 không làm lại. DH003273 bị đổi bước khoảng 1 phút rồi em xoá
  (vh_don / vh_buoc / vh_vd / vh_hd_quet = 0). Trang Nhất Tín chỉ hiện vận đơn Nhất Tín (SPX không lọt vào).
- **14/12/2026** — Anh: "kéo các đơn đã có từ trước tới giờ năm 2026". Không API liệt kê → nhập từ Excel xuất trên web Nhất Tín: ô dán nhận 3.000 mã,
  hỏi Nhất Tín theo lô 40 (Edge vd_keo_lo, 3 song song) có thanh tiến độ; mã tham chiếu trùng mã DH Kiot → tự gắn đơn (chỉ xem). Vận đơn đứng im > 30 ngày thôi hỏi.
  Thử 25 mã (1 thật + 24 giả): 1 giây, đúng nhóm; đã xoá. Lỗi gặp + đã sửa: dấu đô-la đôi trong SQL bị JS thay thành 1 dấu khi ghép → SQL lỗi cú pháp, chạy lại được.
  Kiot có SĐT khách cho 1.236 / 1.508 đơn 2026 (kiot_customers.phone qua customer_code) → đề xuất ghép vận đơn ↔ đơn Kiot theo SĐT + ngày + tiền COD (chờ anh).
- **14/12/2026** — Anh đã cài webhook trên portal Nhất Tín (em chép mã bí mật vào clipboard cho anh, không in ra). Lúc cài Nhất Tín chưa gọi sang lần nào
  (nhật ký Edge chỉ có lượt em thử + 1 lượt mở bằng trình duyệt 09:39 bị 403). Thêm: gọi thử đúng mã không kèm vận đơn → 200; cột vh_vd.wh_luc / wh_so (lần nhận webhook).
  Kiểm: `select ma_van_don, nguon, wh_so, wh_luc from vh_vd where wh_so > 0`. Thử giả 2 lần → wh_so = 2, đã xoá.
- **14/12/2026** — Anh hỏi "chưa kéo đơn Nhất Tín vào à" + "giao diện theo dõi các đơn đang được Nhất Tín xử lý". Dò: không có API liệt kê, tra theo mã DH lẫn đơn shop khác.
  Làm trang Nhất Tín + bảng vh_vd + webhook (`supabase-schema-vh-vd.sql`, `vh-api`, secret VH_NT_WEBHOOK). Thử thật: dán mã có thật → trạng thái + 9 mốc + tỉnh nhận;
  mã giả → "chưa thấy"; dán trùng không tạo dòng; webhook đúng mã nhận, sai mã 401; kho khai mã đã có webhook → đơn nhận luôn trạng thái; mã truy cập sai bị chặn.
  Giao diện chụp bằng Edge ẩn với dữ liệu thật vừa thử (360px + máy tính). Dữ liệu thử đã xoá (vh_don / vh_vd / vh_buoc / vh_tep = 0); ảnh + hồ sơ tạm đã xoá.
- **14/12/2026** — Anh: "làm luồng demo, giao diện hoàn chỉnh" rồi nhắn tiếp "Nhất Tín xác nhận API rồi, kết nối luôn, chạy luồng real" → bỏ demo, làm luồng thật.
  Chạy `supabase-schema-vh-vc.sql` (bước dang_giao, cột vc_*, hàm vh__vc_*, lịch vh-keo-nhattin), cài secret, triển khai `vh-api`, giao diện mới.
  Thử thật bằng 2 dòng thử (ZZTEST1 gắn 1 vận đơn Nhất Tín có thật của bên khác, ZZTEST2 mã không tồn tại): lịch kéo → ZZTEST1 tự "Đã giao", 9 mốc hành trình,
  giờ VN đúng; ZZTEST2 báo "Nhất Tín chưa thấy mã", giữ bước. Mã sai 403, khoá lịch sai 403, bấm lại trong 1 phút bị bỏ qua.
  Lỗi gặp + đã sửa: kéo tay từ trang hết giờ 8/8 lần (vùng Edge mặc định bị Nhất Tín chặn) → ép vùng Singapore; thêm giới hạn chờ 15 giây.
  Giao diện kiểm bằng ảnh chụp Edge ẩn với dữ liệu giả đúng khuôn (màn 360px); vh_ds / vh_don_ct mới gọi thật bằng mã chung (chỉ đọc) chạy đúng.
  Dữ liệu thử đã xoá (vh_don / vh_buoc / vh_tep = 0); ảnh chụp + hồ sơ trình duyệt tạm đã xoá.
- **09/12/2026** — Lập thư mục repo `van-hanh-don` (CLAUDE.md, VIEC.md, .gitignore, git init). Kiểm Kiot: 0 mã vận đơn trên 839 hoá đơn T11–T12.
  Dò trang tra cứu Nhất Tín / Viettel Post: có captcha / chống bot → không cào, đi đường API đối tác.
- **09/12/2026** — Anh "triển khai đi". Viết bản 1 (đăng nhập bằng tài khoản). Bước chép khoá từ repo MKT bị hệ thống chặn → dừng hỏi anh.
- **09/12/2026** — Anh cho mượn khoá MKT + đổi sang mã đơn giản. Tạo `vh-keys.local.txt`. Chạy `supabase-schema-vh.sql`, triển khai Edge `vh-api`,
  đặt mã XEM / KHO (`scripts/dat-ma.js`). Thử bằng khoá công khai: không mã / sai mã → không thấy gì; mã XEM xem được, không ghi được,
  không tải / gỡ ảnh được; mã KHO tải ảnh → gắn đơn → mã XEM xem ảnh → gỡ được. Dữ liệu thử đã xoá sạch (vh_tep / vh_don / bucket = 0).
  Lưu ý: ảnh đã gỡ vẫn mở được bằng link ký cũ tới khi link hết hạn (≤ 6 tiếng, do đệm CDN). Tạo repo + Pages, kiểm giao diện bằng dữ liệu giả trên trình duyệt (danh sách, chi tiết, vai Kho), sửa dạng giờ "09/12 10:20".
- **09/12/2026** — Gỡ tài khoản thừa "x-access-token" khỏi Git Credential Manager (do em đẩy mã bằng URL chứa token → VS Code hỏi chọn tài khoản).
- **09/12/2026** — Làm tự xoá video quá 90 ngày. Thử thật: tải 1 video + 1 ảnh thử, lùi ngày 91 hôm, gọi lịch → xoá đúng 1 video (tệp + dòng),
  ảnh còn nguyên, khoá sai bị chặn 403. Dữ liệu thử đã dọn (vh_tep / vh_buoc / bucket = 0).
- **09/12/2026** — Gộp về 1 mã chung: chạy `supabase-schema-vh-1ma.sql`, `dat-ma.js` (xoá mã XEM), triển khai lại Edge `vh-api` (nhật ký ghi tên người,
  bỏ chữ "Kho ·"), trang: ô mã nhận chữ, bỏ nhãn Kho / Xem, nút "Mã chung". Thử bằng khoá công khai: mã chung (cả viết hoa, có dấu cách) vào được,
  mã sai bị chặn, Edge mã sai 403, khoá công khai gọi đổi mã bị từ chối. Chưa thử ghi (cập nhật bước) bằng mã chung để khỏi ghi đơn thật.
- **09/12/2026** — Lưu tài khoản API Nhất Tín (từ ảnh anh chép, ảnh đã xoá). Thử: máy chủ thật `apiws` đăng nhập ĐƯỢC (thẻ 24h, refresh 7 ngày),
  sandbox báo lỗi E003 (tài khoản là của môi trường thật). Gọi `/v3/bill/tracking` mã giả → success, data rỗng → API tra đã dùng được dù "chờ duyệt".
- **09/12/2026** — Đọc lại docs.ntlogistics.vn (13 trang): có sandbox `apisandbox.ntlogistics.vn` (portal bodev.ntlogistics.vn), token có
  `refresh_token` (`POST /v1/auth/refresh-token`), webhook cài trên portal, xác thực bằng token mình tự đặt trong header Authorization,
  payload `bill_no / status_id / status_name / status_time`. Tài liệu KHÔNG ghi: liên hệ xin tài khoản, phí, giới hạn gọi, tra đơn không tạo qua API được không.
