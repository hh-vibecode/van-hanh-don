// Thử API Nhất Tín bằng tài khoản của shop (NT_USER / NT_PASS trong vh-keys.local.txt). KHÔNG in khoá / thẻ. Monsieur Claude 14/12/2026
// Dùng: nt-thu.js [mã_vận_đơn ...]   → đăng nhập, tra từng mã, in trạng thái + lịch sử (che SĐT / địa chỉ người nhận).
const { docKhoa } = require('./khoa');
const HOST = 'https://apiws.ntlogistics.vn';
(async () => {
  const k = docKhoa();
  if (!k.NT_USER || !k.NT_PASS) throw new Error('Thiếu NT_USER / NT_PASS trong vh-keys.local.txt');
  const r = await fetch(HOST + '/v1/auth/sign-in', { method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: k.NT_USER, password: k.NT_PASS }) });
  const j = await r.json().catch(() => ({}));
  const d = j.data || {};
  console.log('Đăng nhập:', r.status, j.success, '| hạn thẻ', d.token_expires_in, '| hạn refresh', d.refresh_expires_in, '| có thẻ:', !!d.jwt_token);
  if (!d.jwt_token) { console.log('Phản hồi:', JSON.stringify(j).slice(0, 300)); return; }
  for (const ma of process.argv.slice(2)) {
    const t = await fetch(HOST + '/v3/bill/tracking?bill_code=' + encodeURIComponent(ma), { headers: { Authorization: 'Bearer ' + d.jwt_token } });
    const x = await t.json().catch(() => ({}));
    const ds = Array.isArray(x.data) ? x.data : [];
    console.log(`\n${ma}: HTTP ${t.status} success=${x.success} message=${x.message} | ${ds.length} vận đơn`);
    for (const b of ds) {
      console.log(' ', b.bill_code, '| tt', b.bill_status_id, b.bill_status_desc, '| ref', b.ref_code, '| lấy', b.date_pickup, '| dự kiến', b.date_expected, '| giao', b.date_delivery,
        '| tỉnh nhận', b.receiver_province);
      console.log('  khoá:', Object.keys(b).join(','));
      for (const h of b.histories || []) console.log('   -', h.loc_time, h.log_status, h.operationID, h.operation, '|', h.city, h.district);
    }
    if (!ds.length) console.log('  phản hồi:', JSON.stringify(x).slice(0, 300));
  }
})().catch(e => { console.error('Lỗi:', e.message); process.exit(1); });
