// Khoá API Kiot (CHỈ ĐỌC) cho app Vận hành đơn — anh Hải cho phép 21/12/2026 ("chủ động lấy api của kiot … t cho phép").
// Chép KIOT_CLIENT_ID / KIOT_CLIENT_SECRET / KIOT_RETAILER từ file khoá app MKT trên máy anh (../mkt-sale-app/supabase-keys.local.txt)
// sang vh-keys.local.txt (nếu chưa có) và secret Edge Function riêng của app: VH_KIOT_CLIENT_ID / VH_KIOT_CLIENT_SECRET / VH_KIOT_RETAILER.
// KHÔNG in giá trị. Monsieur Claude
const fs = require('fs'), path = require('path');
const { docKhoa } = require('./khoa');
const REF = 'bcrpxfvvjsjpvbksqzls', F = path.join(__dirname, '..', 'vh-keys.local.txt');
const MKT = path.join(__dirname, '..', '..', 'mkt-sale-app', 'supabase-keys.local.txt');
const doc = f => Object.fromEntries(fs.readFileSync(f, 'utf8').split(/\r?\n/).map(l => l.match(/^\s*([A-Z_]+)\s*[=:]\s*(.*?)\s*$/)).filter(Boolean).map(m => [m[1], m[2]]));
(async () => {
  let k = docKhoa();
  if (!k.KIOT_CLIENT_ID || !k.KIOT_CLIENT_SECRET || !k.KIOT_RETAILER) {
    const m = doc(MKT);
    if (!m.KIOT_CLIENT_ID || !m.KIOT_CLIENT_SECRET || !m.KIOT_RETAILER) throw new Error('File khoá MKT thiếu KIOT_*');
    fs.appendFileSync(F, `${fs.readFileSync(F, 'utf8').endsWith('\n') ? '' : '\n'}# Kiot API (chỉ đọc) — chép từ app MKT 21/12/2026\nKIOT_CLIENT_ID=${m.KIOT_CLIENT_ID}\nKIOT_CLIENT_SECRET=${m.KIOT_CLIENT_SECRET}\nKIOT_RETAILER=${m.KIOT_RETAILER}\n`);
    k = docKhoa(); console.log('Đã chép khoá Kiot vào vh-keys.local.txt');
  }
  if (process.argv[2] === '--chi-may') return;
  const r = await fetch(`https://api.supabase.com/v1/projects/${REF}/secrets`, { method: 'POST',
    headers: { Authorization: 'Bearer ' + k.SUPABASE_ACCESS_TOKEN, 'Content-Type': 'application/json' },
    body: JSON.stringify([{ name: 'VH_KIOT_CLIENT_ID', value: k.KIOT_CLIENT_ID }, { name: 'VH_KIOT_CLIENT_SECRET', value: k.KIOT_CLIENT_SECRET },
                          { name: 'VH_KIOT_RETAILER', value: k.KIOT_RETAILER }]) });
  console.log('Cài secret VH_KIOT_*:', r.status, r.ok ? 'xong' : (await r.text()).slice(0, 200));
  if (!r.ok) process.exit(1);
})().catch(e => { console.error(e.message); process.exit(1); });
