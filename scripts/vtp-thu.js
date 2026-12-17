// Thử API Viettel Post bằng tài khoản của shop (vh-keys.local.txt: VTP_TOKEN, hoặc VTP_USER / VTP_PASS). KHÔNG in khoá / thẻ / SĐT. Monsieur Claude 17/12/2026
// Thẻ thật của API partner là JWT (eyJ...). Thẻ sai / hết hạn → listInventory báo "Account have logged in on another machine!" (giống hệt thẻ bịa).
const { docKhoa } = require('./khoa');
const HOST = 'https://partner.viettelpost.vn';
(async () => {
  const k = docKhoa();
  let token = k.VTP_TOKEN;
  if (!token && k.VTP_USER && k.VTP_PASS) {   // chỉ thử mật khẩu khi chưa có thẻ (sai nhiều lần dễ khoá TK)
    const r = await fetch(HOST + '/v2/user/Login', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ USERNAME: k.VTP_USER, PASSWORD: k.VTP_PASS }) });
    const j = await r.json().catch(() => ({}));
    const d = j.data || {};
    console.log('Đăng nhập mật khẩu:', r.status, '| error', j.error, '| message', j.message, '| có thẻ:', !!d.token);
    if (d.token) token = d.token;
  }
  if (!token) return console.log('Không có thẻ để thử.');
  console.log('Thẻ dạng JWT:', /^eyJ/.test(token), '| dài', token.length);
  const t = await fetch(HOST + '/v2/user/listInventory', { headers: { Token: token } });
  const x = await t.json().catch(() => ({}));
  const ds = Array.isArray(x.data) ? x.data : [];
  console.log('Kho hàng:', t.status, '| status', x.status, '| error', x.error, '| message', x.message, '|', ds.length, 'kho');
  for (const w of ds) console.log('  -', w.groupaddressId, w.name, '| tỉnh', w.provinceId);
})().catch(e => { console.error('Lỗi:', e.message); process.exit(1); });
