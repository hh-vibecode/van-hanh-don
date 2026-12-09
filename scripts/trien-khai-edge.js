// Triển khai Edge Function supabase/functions/<tên> (chỉ tên vh-...). Dùng: trien-khai-edge.js vh-api. Không in khoá. Monsieur Claude 09/12/2026
const fs = require('fs'), path = require('path');
const { docKhoa } = require('./khoa');
const REF = 'bcrpxfvvjsjpvbksqzls', ten = process.argv[2];
if (!/^vh-[a-z0-9-]+$/.test(ten || '')) { console.error('Tên Edge phải dạng vh-...'); process.exit(1); }
(async () => {
  const fd = new FormData();
  fd.append('metadata', JSON.stringify({ entrypoint_path: 'index.ts', name: ten, verify_jwt: false }));
  fd.append('file', new Blob([fs.readFileSync(path.join(__dirname, '..', 'supabase', 'functions', ten, 'index.ts'))], { type: 'application/typescript' }), 'index.ts');
  const d = await fetch(`https://api.supabase.com/v1/projects/${REF}/functions/deploy?slug=${ten}`,
    { method: 'POST', headers: { Authorization: 'Bearer ' + docKhoa().SUPABASE_ACCESS_TOKEN }, body: fd });
  console.log('deploy ' + ten + ':', d.status, d.ok ? '' : (await d.text()).slice(0, 300));
  if (!d.ok) process.exit(1);
})().catch(e => { console.error(e.message); process.exit(1); });
