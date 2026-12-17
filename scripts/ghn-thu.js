// Thử API GHN bằng Token API (GHN_TOKEN trong vh-keys.local.txt — TK Shidai / công ty). KHÔNG in token / SĐT / địa chỉ. Monsieur Claude 17/12/2026
// Dùng: ghn-thu.js [mã_vận_đơn ...] → liệt kê cửa hàng + tra từng mã (shipping-order/detail).
const { docKhoa } = require('./khoa');
const HOST = 'https://online-gateway.ghn.vn/shiip/public-api';
(async () => {
  const T = docKhoa().GHN_TOKEN;
  if (!T) throw new Error('Thiếu GHN_TOKEN');
  const goi = async (duong, body, them = {}) => {
    const r = await fetch(HOST + duong, { method: 'POST', body: JSON.stringify(body || {}), headers: { 'Content-Type': 'application/json', Token: T, ...them } });
    return { http: r.status, ...(await r.json().catch(() => ({}))) };
  };
  const s = await goi('/v2/shop/all', { offset: 0, limit: 50, client_phone: '' });
  const shops = (s.data && s.data.shops) || [];
  console.log('Cửa hàng: HTTP', s.http, '| code', s.code, '| message', s.message, '|', shops.length, 'cửa hàng');
  for (const x of shops) console.log('  -', x._id, x.name, '| trạng thái', x.status);
  for (const ma of process.argv.slice(2)) {
    const t = await goi('/v2/shipping-order/detail', { order_code: ma }, shops[0] ? { ShopId: String(shops[0]._id) } : {});
    const d = t.data || {};
    console.log('\n' + ma, '| HTTP', t.http, '| code', t.code, '| message', t.message, '| trạng thái', d.status, '| khoá:', Object.keys(d).join(','));
    for (const l of (d.log || []).slice(-5)) console.log('   -', l.updated_date, l.status);
  }
})().catch(e => { console.error('Lỗi:', e.message); process.exit(1); });
