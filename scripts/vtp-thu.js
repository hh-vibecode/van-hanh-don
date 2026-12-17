// Thử API Viettel Post bằng tài khoản của shop (VTP_USER / VTP_PASS trong vh-keys.local.txt). KHÔNG in khoá / thẻ / SĐT. Monsieur Claude 17/12/2026
const { docKhoa } = require('./khoa');
const HOST = 'https://partner.viettelpost.vn';
(async () => {
  const k = docKhoa();
  if (!k.VTP_USER || !k.VTP_PASS) throw new Error('Thiếu VTP_USER / VTP_PASS');
  const r = await fetch(HOST + '/v2/user/Login', { method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ USERNAME: k.VTP_USER, PASSWORD: k.VTP_PASS }) });
  const j = await r.json().catch(() => ({}));
  const d = j.data || {};
  console.log('Đăng nhập:', r.status, '| error', j.error, '| message', j.message, '| có thẻ:', !!d.token, '| khoá data:', Object.keys(d).join(','));
  if (d.expired) console.log('Hạn thẻ:', new Date(d.expired).toISOString());
  if (!d.token) { console.log('Phản hồi:', JSON.stringify(j).slice(0, 300)); return; }
  const t = await fetch(HOST + '/v2/user/listInventory', { headers: { Token: d.token } });
  const x = await t.json().catch(() => ({}));
  const ds = Array.isArray(x.data) ? x.data : [];
  console.log('Kho hàng:', t.status, '| error', x.error, '|', ds.length, 'kho');
  for (const w of ds) console.log('  -', w.groupaddressId, w.name, '|', w.provinceId, w.districtId);
})().catch(e => { console.error('Lỗi:', e.message); process.exit(1); });
