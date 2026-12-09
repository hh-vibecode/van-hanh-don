// vh-api — ảnh / video của app Vận hành đơn (bucket riêng tư vh-don). Monsieur Claude 09/12/2026
// Người vào bằng mã (không có thẻ phiên Supabase) nên trang không tự ký link được → hàm này kiểm mã / tài khoản rồi:
//   ky   : ký link XEM (6 tiếng) cho danh sách tệp          — mã XEM / KHO / tài khoản
//   tai  : cấp link TẢI LÊN 1 lần cho 1 tệp mới (đường dẫn do máy chủ đặt) — mã KHO / tài khoản
//   gan  : gắn tệp vừa tải vào đơn (vh__them_tep_sv)       — mã KHO / tài khoản
//   xoa  : gỡ tệp (trong 30 phút, quản trị thì lúc nào cũng được) — mã KHO / tài khoản
// Sai mã đếm theo IP (vh__vai_ip): 10 lần / 15 phút → khoá. verify_jwt = false (khách không có JWT).
const SB = Deno.env.get('SUPABASE_URL')!, SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const B = 'vh-don';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info' };
const traJ = (o: unknown, st = 200) => new Response(JSON.stringify(o), { status: st, headers: { ...CORS, 'Content-Type': 'application/json' } });
const hSK = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
async function rpc(fn: string, args: unknown) {
  const r = await fetch(`${SB}/rest/v1/rpc/${fn}`, { method: 'POST', headers: hSK, body: JSON.stringify(args) });
  const t = await r.text(); if (!r.ok) { let m = t; try { m = JSON.parse(t).message || t; } catch (_) { /* giữ */ } throw new Error(m); }
  return t ? JSON.parse(t) : null;
}
type Vai = { vai: 'nv' | 'kho' | 'xem'; ten: string; id: string; quanTri: boolean };
async function layVai(req: Request, ma: string, ten: string): Promise<Vai | string> {
  const tok = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  if (tok.split('.').length === 3) {   // thẻ phiên tài khoản app MKT? (khoá anon cũng là JWT → /auth/v1/user trả lỗi → xuống kiểm mã)
    const r = await fetch(`${SB}/auth/v1/user`, { headers: { apikey: SK, Authorization: 'Bearer ' + tok } });
    if (r.ok) {
      const u = await r.json(), m = u?.app_metadata || {};
      if (m.app_user_id) {
        const q: string[] = Array.isArray(m.permissions) ? m.permissions : [];
        return { vai: 'nv', ten: m.name || m.username || 'Tài khoản', id: String(m.app_user_id),
          quanTri: m.position === 'supreme' || q.includes('*') || q.includes('settings') };
      }
    }
  }
  const ip = (req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || req.headers.get('cf-connecting-ip') || '?';
  const v = await rpc('vh__vai_ip', { p_ma: ma || '', p_ip: ip });
  if (v === 'khoa') return 'Nhập sai mã quá nhiều lần — thử lại sau 15 phút';
  if (v !== 'xem' && v !== 'kho') return 'Sai mã truy cập';
  return { vai: v, ten: 'Kho' + (ten ? ' · ' + String(ten).trim().slice(0, 40) : ''), id: v, quanTri: false };
}
const MA_DH = /^[A-Z0-9_.-]{2,40}$/;
const gioVN = () => new Date(Date.now() + 7 * 3600e3).toISOString().replace(/[-:T]/g, '').slice(0, 14);

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: CORS });
  try {
    const b = await req.json().catch(() => ({}));
    // Lịch pg_cron 'vh-xoa-video-90n' (2h40 sáng VN): xoá video quá 90 ngày. Chỉ chạy khi khoá khớp Vault 'vh_cron_key'.
    if (b.viec === 'don_video') {
      const khoa = await rpc('vh__khoa_cron', {});
      if (!khoa || b.khoa !== khoa) return traJ({ loi: 'Sai khoá lịch chạy' }, 403);
      let tong = 0;
      for (let lan = 0; lan < 10; lan++) {   // tối đa 2.000 video / đêm
        const ds: { id: number; duong_dan: string }[] = await rpc('vh__video_het_han', { p_ngay: 90, p_lay: 200 });
        if (!ds.length) break;
        const r = await fetch(`${SB}/storage/v1/object/${B}`, { method: 'DELETE', headers: hSK, body: JSON.stringify({ prefixes: ds.map(x => x.duong_dan) }) });
        if (!r.ok) return traJ({ loi: 'Xoá tệp lỗi ' + r.status + ': ' + (await r.text()).slice(0, 160), da_xoa: tong }, 500);
        tong += await rpc('vh__xoa_video_sv', { p_ids: ds.map(x => x.id), p_ngay: 90 });
      }
      return traJ({ da_xoa: tong });
    }
    const v = await layVai(req, String(b.ma || ''), String(b.ten || ''));
    if (typeof v === 'string') return traJ({ loi: v, can_ma: true }, 403);
    const ghi = v.vai === 'kho' || v.vai === 'nv';

    if (b.viec === 'ky') {
      const paths = (Array.isArray(b.paths) ? b.paths : []).filter((p: unknown) => typeof p === 'string' && /^[A-Z0-9_.-]{2,40}\/[\w.-]{1,80}$/.test(p as string)).slice(0, 200);
      if (!paths.length) return traJ({ ds: [] });
      const r = await fetch(`${SB}/storage/v1/object/sign/${B}`, { method: 'POST', headers: hSK, body: JSON.stringify({ expiresIn: 6 * 3600, paths }) });
      const j = await r.json();
      if (!r.ok) return traJ({ loi: 'Không ký được link: ' + JSON.stringify(j).slice(0, 160) }, 500);
      return traJ({ ds: (j as any[]).filter(x => x.signedURL).map(x => ({ path: x.path, url: SB + '/storage/v1' + x.signedURL })) });
    }
    if (!ghi) return traJ({ loi: 'Mã XEM không tải / gỡ ảnh được — cần mã KHO' }, 403);

    if (b.viec === 'tai') {
      const maDh = String(b.ma_dh || '').toUpperCase().trim(), gd = String(b.giai_doan || '');
      const duoi = String(b.duoi || '').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 5) || 'bin';
      if (!MA_DH.test(maDh)) return traJ({ loi: 'Mã đơn không hợp lệ' }, 400);
      if (!['dong', 'gui', 'khac'].includes(gd)) return traJ({ loi: 'Giai đoạn không hợp lệ' }, 400);
      const path = `${maDh}/${gd}-${gioVN()}-${crypto.randomUUID().slice(0, 8)}.${duoi}`;
      const r = await fetch(`${SB}/storage/v1/object/upload/sign/${B}/${path}`, { method: 'POST', headers: hSK, body: '{}' });
      const j = await r.json().catch(() => ({}));
      if (!r.ok || !j.url) return traJ({ loi: 'Không cấp được link tải lên: ' + JSON.stringify(j).slice(0, 160) }, 500);
      return traJ({ path, url: SB + '/storage/v1' + j.url });
    }
    if (b.viec === 'gan') {
      const id = await rpc('vh__them_tep_sv', { p_ma_dh: String(b.ma_dh || ''), p_giai_doan: String(b.giai_doan || ''),
        p_kieu: b.kieu === 'video' ? 'video' : 'anh', p_duong_dan: String(b.path || ''), p_kich_thuoc: Number(b.kich_thuoc) || null,
        p_nguoi: v.ten, p_nguoi_id: v.id });
      return traJ({ id });
    }
    if (b.viec === 'xoa') {
      const path = await rpc('vh__xoa_tep_sv', { p_id: Number(b.id), p_quan_tri: v.quanTri, p_nguoi: v.ten, p_nguoi_id: v.id });
      await fetch(`${SB}/storage/v1/object/${B}`, { method: 'DELETE', headers: hSK, body: JSON.stringify({ prefixes: [path] }) });
      return traJ({ ok: true });
    }
    return traJ({ loi: 'Việc không hợp lệ' }, 400);
  } catch (e) {
    return traJ({ loi: String((e as Error).message || e).slice(0, 200) }, 400);
  }
});
