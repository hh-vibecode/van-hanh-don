// Service worker app Vận hành đơn (PWA, anh 22/12/2026). Monsieur Claude
// CHỈ lưu khung app (trang + icon + logo) để mở nhanh / mở được khi mất mạng. KHÔNG đụng tới gọi Supabase, ảnh / video, link ký: dữ liệu đơn + khách không nằm lại trên máy.
// Trang: hỏi mạng trước (luôn là bản mới nhất), mất mạng hoặc quá 6 giây mới dùng bản đã lưu.
// Tên miền hh-vibecode.github.io dùng chung nhiều app → chỉ xoá cache tên bắt đầu bằng "vh-khung-".
const KHO = 'vh-khung-1';
const GOC = new URL('./', self.location).href;
const TINH = ['manifest.json', 'favicon.svg', 'logo-shidai.png', 'icon-192.png', 'icon-512.png', 'icon-180.png'].map(x => GOC + x);

self.addEventListener('install', e => e.waitUntil((async () => {
  const c = await caches.open(KHO);
  await c.addAll([GOC, ...TINH].map(u => new Request(u, { cache: 'reload' })));
  await self.skipWaiting();
})()));

self.addEventListener('activate', e => e.waitUntil((async () => {
  for (const k of await caches.keys()) if (k.startsWith('vh-khung-') && k !== KHO) await caches.delete(k);
  await self.clients.claim();
})()));

async function trang() {
  const c = await caches.open(KHO);
  const mang = fetch(GOC, { cache: 'no-cache' }).then(async r => { if (r.ok) await c.put(GOC, r.clone()); return r; });
  mang.catch(() => {});
  const cham = new Promise(r => setTimeout(r, 6000, null));
  const r = await Promise.race([mang, cham]).catch(() => null);
  if (r && r.ok) return r;
  return (await c.match(GOC)) || r || mang;
}

self.addEventListener('fetch', e => {
  const q = e.request, u = q.url.split(/[?#]/)[0];
  if (q.method !== 'GET') return;
  if (q.mode === 'navigate' && (u === GOC || u === GOC + 'index.html')) return e.respondWith(trang());
  if (TINH.includes(u)) e.respondWith((async () => {
    const c = await caches.open(KHO);
    try { const r = await fetch(q); if (r.ok) await c.put(u, r.clone()); return r; } catch (loi) { const l = await c.match(u); if (l) return l; throw loi; }
  })());
});
