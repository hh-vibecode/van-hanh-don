// Khoá gửi thông báo đẩy (VAPID, P-256): chưa có thì tạo, lưu vh-keys.local.txt, đặt secret Edge VH_VAPID. Chỉ in khoá CÔNG KHAI (dán vào VAPID trong index.html). Monsieur Claude 28/12/2026
// KHÔNG tạo lại khoá khi đang dùng: đổi khoá = mọi máy phải bật lại thông báo.
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { docKhoa } = require('./khoa');
const REF = 'bcrpxfvvjsjpvbksqzls', F = path.join(__dirname, '..', 'vh-keys.local.txt');
(async () => {
  let k = docKhoa();
  if (!k.VAPID_X) {
    const j = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' }).privateKey.export({ format: 'jwk' });
    fs.appendFileSync(F, `${fs.readFileSync(F, 'utf8').endsWith('\n') ? '' : '\n'}# Khoá gửi thông báo đẩy app Vận hành đơn (VAPID)\nVAPID_X=${j.x}\nVAPID_Y=${j.y}\nVAPID_D=${j.d}\n`);
    k = docKhoa(); console.log('Đã tạo khoá mới trong vh-keys.local.txt');
  }
  const r = await fetch(`https://api.supabase.com/v1/projects/${REF}/secrets`, { method: 'POST', headers: { Authorization: 'Bearer ' + k.SUPABASE_ACCESS_TOKEN, 'Content-Type': 'application/json' },
    body: JSON.stringify([{ name: 'VH_VAPID', value: [k.VAPID_X, k.VAPID_Y, k.VAPID_D].join('.') }]) });
  console.log('Cài secret VH_VAPID:', r.status, r.ok ? 'xong' : (await r.text()).slice(0, 200)); if (!r.ok) process.exit(1);
  console.log('Khoá công khai:', Buffer.concat([Buffer.from([4]), Buffer.from(k.VAPID_X, 'base64url'), Buffer.from(k.VAPID_Y, 'base64url')]).toString('base64url'));
})().catch(e => { console.error(e.message); process.exit(1); });
