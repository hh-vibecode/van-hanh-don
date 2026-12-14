// Đẩy tài khoản API Nhất Tín (NT_USER / NT_PASS trong vh-keys.local.txt) vào secret Edge Function: VH_NT_USER / VH_NT_PASS,
// và mã bí mật webhook NT_WEBHOOK_TOKEN (chưa có thì tạo ngẫu nhiên, ghi thêm vào vh-keys.local.txt) → VH_NT_WEBHOOK.
// KHÔNG in giá trị. Monsieur Claude 14/12/2026
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { docKhoa } = require('./khoa');
const REF = 'bcrpxfvvjsjpvbksqzls', F = path.join(__dirname, '..', 'vh-keys.local.txt');
(async () => {
  let k = docKhoa();
  if (!k.NT_USER || !k.NT_PASS) throw new Error('Thiếu NT_USER / NT_PASS');
  if (!k.NT_WEBHOOK_TOKEN) {
    const t = crypto.randomBytes(24).toString('hex');
    fs.appendFileSync(F, `${fs.readFileSync(F, 'utf8').endsWith('\n') ? '' : '\n'}# Mã bí mật webhook Nhất Tín: dán vào ô Header Authorization trên khachhang.ntlogistics.vn\nNT_WEBHOOK_TOKEN=${t}\n`);
    k = docKhoa(); console.log('Đã tạo NT_WEBHOOK_TOKEN mới trong vh-keys.local.txt');
  }
  const r = await fetch(`https://api.supabase.com/v1/projects/${REF}/secrets`, { method: 'POST',
    headers: { Authorization: 'Bearer ' + k.SUPABASE_ACCESS_TOKEN, 'Content-Type': 'application/json' },
    body: JSON.stringify([{ name: 'VH_NT_USER', value: k.NT_USER }, { name: 'VH_NT_PASS', value: k.NT_PASS },
                          { name: 'VH_NT_WEBHOOK', value: k.NT_WEBHOOK_TOKEN }]) });
  console.log('Cài secret VH_NT_USER / VH_NT_PASS / VH_NT_WEBHOOK:', r.status, r.ok ? 'xong' : (await r.text()).slice(0, 200));
  if (!r.ok) process.exit(1);
})().catch(e => { console.error(e.message); process.exit(1); });
