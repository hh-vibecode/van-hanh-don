// Đẩy khoá hãng VC vào secret Edge Function (KHÔNG in giá trị). Monsieur Claude 17/12/2026
//   GHN_TOKEN (Token API GHN, TK Shidai)            → VH_GHN_TOKEN
//   GHN_CT_TOKEN (Token API GHN, TK Chánh Tâm)       → VH_GHN_CT_TOKEN  (31/12/2026)
//   VTP_WEBHOOK_SECRET (chưa có thì tạo ngẫu nhiên)  → VH_VTP_WEBHOOK  (dán vào ô SECRET cấu hình webhook trên partner.viettelpost.vn)
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { docKhoa } = require('./khoa');
const REF = 'bcrpxfvvjsjpvbksqzls', F = path.join(__dirname, '..', 'vh-keys.local.txt');
(async () => {
  let k = docKhoa();
  if (!k.GHN_TOKEN) throw new Error('Thiếu GHN_TOKEN');
  if (!k.VTP_WEBHOOK_SECRET) {
    const t = crypto.randomBytes(24).toString('hex');
    fs.appendFileSync(F, `${fs.readFileSync(F, 'utf8').endsWith('\n') ? '' : '\n'}# Mã bí mật webhook Viettel Post (ô SECRET trên partner.viettelpost.vn)\nVTP_WEBHOOK_SECRET=${t}\n`);
    k = docKhoa(); console.log('Đã tạo VTP_WEBHOOK_SECRET mới trong vh-keys.local.txt');
  }
  const r = await fetch(`https://api.supabase.com/v1/projects/${REF}/secrets`, { method: 'POST',
    headers: { Authorization: 'Bearer ' + k.SUPABASE_ACCESS_TOKEN, 'Content-Type': 'application/json' },
    body: JSON.stringify([{ name: 'VH_GHN_TOKEN', value: k.GHN_TOKEN }, ...(k.GHN_CT_TOKEN ? [{ name: 'VH_GHN_CT_TOKEN', value: k.GHN_CT_TOKEN }] : []), { name: 'VH_VTP_WEBHOOK', value: k.VTP_WEBHOOK_SECRET }]) });
  console.log('Cài secret VH_GHN_TOKEN / VH_GHN_CT_TOKEN / VH_VTP_WEBHOOK:', r.status, r.ok ? 'xong' : (await r.text()).slice(0, 200));
  if (!r.ok) process.exit(1);
})().catch(e => { console.error(e.message); process.exit(1); });
