// Service worker app Vận hành đơn (PWA, anh 22/12/2026). Monsieur Claude
// CHỈ lưu khung app (trang + icon + logo) để mở nhanh / mở được khi mất mạng. KHÔNG đụng tới gọi Supabase, ảnh / video, link ký: dữ liệu đơn + khách không nằm lại trên máy.
// Trang: hỏi mạng trước (luôn là bản mới nhất), mất mạng, quá 6 giây chưa trả lời hoặc quá 15 giây chưa tải xong mới dùng bản đã lưu.
// Tên miền hh-vibecode.github.io dùng chung nhiều app → chỉ xoá cache tên bắt đầu bằng "vh-khung-".
const KHO = 'vh-khung-2';
const GOC = new URL('./', self.location).href;
const TINH = ['manifest.json', 'favicon-hop.svg', 'logo-shidai.png', 'icon-hop-192.png', 'icon-hop-512.png', 'icon-hop-180.png'].map(x => GOC + x);

self.addEventListener('install', e => e.waitUntil((async () => {
  const c = await caches.open(KHO);
  await c.addAll([GOC, ...TINH].map(u => new Request(u, { cache: 'reload' })));
  await self.skipWaiting();
})()));

self.addEventListener('activate', e => e.waitUntil((async () => {
  for (const k of await caches.keys()) if (k.startsWith('vh-khung-') && k !== KHO) await caches.delete(k);
  await self.clients.claim();
})()));

// 29/12: máy chủ đã trả lời mà trang chưa tải xong (4G yếu) thì đợi thêm tới 15 giây, trước đây cứ quá 6 giây là mở bản cũ. Bản mới vẫn tải nốt ở nền để lần mở sau dùng.
const doi = ms => new Promise(r => setTimeout(r, ms));
function trang(e) {
  let daTraLoi = false;
  const mang = fetch(GOC, { cache: 'no-cache' }).then(async r => {
    daTraLoi = true; if (!r.ok) return r;
    const luu = r.clone(); await r.clone().arrayBuffer();   // đứt giữa chừng thì lỗi ở đây → dùng bản đã lưu, không đưa trang tải dở
    await caches.open(KHO).then(c => c.put(GOC, luu)).catch(() => {});   // máy đầy bộ nhớ: không lưu được vẫn mở trang
    return r;
  });
  e.waitUntil(mang.catch(() => {}));
  return (async () => {
    const het = doi(6000).then(() => daTraLoi ? doi(9000) : 0).then(() => null);
    const r = await Promise.race([mang, het]).catch(() => null);
    if (r && r.ok) return r;
    return (await caches.match(GOC, { cacheName: KHO })) || r || mang;
  })();
}

self.addEventListener('fetch', e => {
  const q = e.request, u = q.url.split(/[?#]/)[0];
  if (q.method !== 'GET') return;
  if (q.mode === 'navigate' && (u === GOC || u === GOC + 'index.html')) return e.respondWith(trang(e));
  if (u.startsWith(GOC + 'thu-vien/')) return e.respondWith((async () => {   // thư viện nén video (30/12): tên tệp có số phiên bản, tải 1 lần rồi dùng bản đã lưu
    const c = await caches.open(KHO), l = await c.match(u); if (l) return l;
    const r = await fetch(q); if (r.ok) await c.put(u, r.clone()).catch(() => {}); return r;
  })());
  if (TINH.includes(u)) e.respondWith((async () => {
    const c = await caches.open(KHO);
    try { const r = await fetch(q); if (r.ok) await c.put(u, r.clone()); return r; } catch (loi) { const l = await c.match(u); if (l) return l; throw loi; }
  })());
});

// ── Thông báo đẩy (28/12/2026) ── nội dung chỉ có mã đơn + việc + hạn, không có thông tin khách.
self.addEventListener('push', e => e.waitUntil((async () => {
  let d = {}; try { d = e.data.json(); } catch (_) { /* gói rỗng */ }
  await self.registration.showNotification(d.td || 'Vận hành đơn', { body: d.nd || '', tag: d.khoa || 'vh', icon: GOC + 'icon-hop-192.png', data: { ma: d.ma || '' } });
  if (self.navigator.setAppBadge && d.chua) await self.navigator.setAppBadge(d.chua).catch(() => {});
  for (const c of await self.clients.matchAll({ type: 'window' })) c.postMessage({ vh: 'tb' });
})()));
// Bấm thông báo: đưa app đang mở lên (hoặc mở mới) và vào thẳng đơn
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const ma = (e.notification.data || {}).ma, hash = ma ? '#/don/' + encodeURIComponent(ma) : '';
  e.waitUntil((async () => {
    const c = (await self.clients.matchAll({ type: 'window' })).find(x => x.url.startsWith(GOC));
    if (c) { await c.focus().catch(() => {}); c.postMessage({ vh: 'mo', hash }); } else await self.clients.openWindow(GOC + hash);
  })());
});
