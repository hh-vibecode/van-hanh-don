// Đẩy tài khoản API Nhất Tín (NT_USER / NT_PASS trong vh-keys.local.txt) vào secret Edge Function: VH_NT_USER / VH_NT_PASS.
// KHÔNG in giá trị. Monsieur Claude 14/12/2026
const { docKhoa } = require('./khoa');
const REF = 'bcrpxfvvjsjpvbksqzls';
(async () => {
  const k = docKhoa();
  if (!k.NT_USER || !k.NT_PASS) throw new Error('Thiếu NT_USER / NT_PASS');
  const r = await fetch(`https://api.supabase.com/v1/projects/${REF}/secrets`, { method: 'POST',
    headers: { Authorization: 'Bearer ' + k.SUPABASE_ACCESS_TOKEN, 'Content-Type': 'application/json' },
    body: JSON.stringify([{ name: 'VH_NT_USER', value: k.NT_USER }, { name: 'VH_NT_PASS', value: k.NT_PASS }]) });
  console.log('Cài secret VH_NT_USER / VH_NT_PASS:', r.status, r.ok ? 'xong' : (await r.text()).slice(0, 200));
  if (!r.ok) process.exit(1);
})().catch(e => { console.error(e.message); process.exit(1); });
