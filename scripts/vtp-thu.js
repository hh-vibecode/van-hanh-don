// Thử API Viettel Post bằng tài khoản của shop. KHÔNG in khoá / thẻ / SĐT. Monsieur Claude 17/12/2026
// VTP_TOKEN = token tạo ở viettelpost.vn → Cấu hình tài khoản → Quản lý token (Sao chép, xác thực OTP)
//   → đổi qua POST partner.viettelpost.vn/v2/user/LoginVTP {"token": ...} → thẻ partner (JWT) → header "Token".
// (Theo tài liệu partner2.viettelpost.vn/document/token-secret-parameters. Không có VTP_TOKEN thì thử VTP_USER / VTP_PASS qua /v2/user/Login.)
const { docKhoa } = require('./khoa');
const HOST = 'https://partner.viettelpost.vn';
const goi = async (duong, body, token) => {
  const r = await fetch(HOST + duong, { method: body ? 'POST' : 'GET', body: body && JSON.stringify(body),
    headers: { 'Content-Type': 'application/json', ...(token ? { Token: token } : {}) } });
  return r.json().catch(() => ({}));
};
(async () => {
  const k = docKhoa();
  let j;
  if (k.VTP_TOKEN) j = await goi('/v2/user/LoginVTP', { token: k.VTP_TOKEN });
  else if (k.VTP_USER && k.VTP_PASS) j = await goi('/v2/user/Login', { USERNAME: k.VTP_USER, PASSWORD: k.VTP_PASS });
  else return console.log('Thiếu VTP_TOKEN / VTP_USER+VTP_PASS');
  const d = j.data || {};
  console.log('Lấy thẻ partner:', '| status', j.status, '| error', j.error, '| message', j.message, '| có thẻ:', !!d.token,
    '| khoá data:', Object.keys(d).join(','), d.expired ? '| hạn ' + new Date(d.expired).toISOString() : '');
  if (!d.token) return;
  const x = await goi('/v2/user/listInventory', null, d.token);
  const ds = Array.isArray(x.data) ? x.data : [];
  console.log('Kho hàng:', '| status', x.status, '| error', x.error, '| message', x.message, '|', ds.length, 'kho');
  for (const w of ds) console.log('  -', w.groupaddressId, w.name, '| tỉnh', w.provinceId);
  for (const ma of process.argv.slice(2)) {   // thử tra 1 vận đơn (đường đoán, chưa có trong tài liệu)
    const t = await goi('/v2/order/getOrderInfoByOrderNumber?orderNumber=' + encodeURIComponent(ma), null, d.token);
    console.log('\n' + ma, '| status', t.status, '| error', t.error, '| message', t.message, '| khoá:', t.data ? Object.keys(t.data).join(',') : '-');
  }
})().catch(e => { console.error('Lỗi:', e.message); process.exit(1); });
