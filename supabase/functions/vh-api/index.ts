// vh-api — ảnh / video của app Vận hành đơn (bucket riêng tư vh-don). Monsieur Claude 09/12/2026
// Người vào bằng mã (không có thẻ phiên Supabase) nên trang không tự ký link được → hàm này kiểm mã / tài khoản rồi:
//   ky   : ký link XEM (6 tiếng) cho danh sách tệp          — mã XEM / KHO / tài khoản
//   tai  : cấp link TẢI LÊN 1 lần cho 1 tệp mới (đường dẫn do máy chủ đặt) — mã KHO / tài khoản
//   gan  : gắn tệp vừa tải vào đơn (vh__them_tep_sv)       — mã KHO / tài khoản
//   xoa  : gỡ tệp (trong 30 phút, quản trị thì lúc nào cũng được) — mã KHO / tài khoản
//   vc_keo : kéo trạng thái Nhất Tín cho 1 đơn / 1 vận đơn · vd_them : dán mã vận đơn Nhất Tín — mã KHO / tài khoản
//   vc_cron : lịch mỗi giờ (khoá Vault) · webhook Nhất Tín (bill_no + status_id, header Authorization = VH_NT_WEBHOOK) — 14/12/2026
// Sai mã đếm theo IP (vh__vai_ip): 10 lần / 15 phút → khoá. verify_jwt = false (khách không có JWT).
const SB = Deno.env.get('SUPABASE_URL')!, SK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const B = 'vh-don';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info, x-region' };
const traJ = (o: unknown, st = 200) => new Response(JSON.stringify(o), { status: st, headers: { ...CORS, 'Content-Type': 'application/json' } });
const hSK = { apikey: SK, Authorization: 'Bearer ' + SK, 'Content-Type': 'application/json' };
async function rpc(fn: string, args: unknown) {
  const r = await fetch(`${SB}/rest/v1/rpc/${fn}`, { method: 'POST', headers: hSK, body: JSON.stringify(args) });
  const t = await r.text(); if (!r.ok) { let m = t; try { m = JSON.parse(t).message || t; } catch (_) { /* giữ */ } throw new Error(m); }
  return t ? JSON.parse(t) : null;
}
type Vai = { vai: 'nv' | 'kho' | 'xem'; ten: string; id: string; quanTri: boolean };
async function layVai(req: Request, ma: string, ten: string): Promise<Vai | string> {
  // Chỉ tài khoản của app (thẻ phiên 'tk.…', supabase-schema-vh-tk.sql) hoặc mã chung. KHÔNG nhận tài khoản app MKT (anh chốt 14/12).
  const ip = (req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || req.headers.get('cf-connecting-ip') || '?';
  if (ma.startsWith('tk.')) {
    const p = await rpc('vh__phien_sv', { p_ma: ma, p_ip: ip });
    if (p?.vai === 'khoa') return 'Nhập sai quá nhiều lần — thử lại sau 15 phút';
    if (p?.vai !== 'nv' && p?.vai !== 'kho') return 'Phiên đăng nhập hết hạn — đăng nhập lại';
    return { vai: p.vai, ten: p.ten || 'Tài khoản', id: p.id || 'tk', quanTri: !!p.qt };
  }
  const v = await rpc('vh__vai_ip', { p_ma: ma || '', p_ip: ip });
  if (v === 'khoa') return 'Nhập sai mã quá nhiều lần — thử lại sau 15 phút';
  if (v !== 'xem' && v !== 'kho') return 'Sai mã truy cập';
  return { vai: v, ten: String(ten || '').trim().slice(0, 40) || 'Nhân sự', id: v, quanTri: false };
}
// ── Nhất Tín (API đối tác bằng tài khoản của shop: secret VH_NT_USER / VH_NT_PASS). Monsieur Claude 14/12/2026 ──
// Tra: GET /v3/bill/tracking?bill_code= — API khớp cả mã tham chiếu nên trả cả vận đơn của người khác
// → CHỈ nhận dòng có bill_code KHỚP ĐÚNG. Lưu trạng thái + lịch sử + thông tin vận đơn (vh_vd.nt, bỏ SĐT — đợt 2, 15/12/2026).
// Máy chủ Nhất Tín chỉ nhận kết nối từ vùng Singapore (thử 14/12: ap-southeast-1 được; ap-northeast-1, us-east-1 hết giờ)
// → trang + lịch gọi vh-api kèm header x-region: ap-southeast-1.
const NT = 'https://apiws.ntlogistics.vn';
let ntThe = '', ntHan = 0;
async function ntDangNhap(): Promise<string> {
  if (ntThe && Date.now() < ntHan) return ntThe;
  const u = Deno.env.get('VH_NT_USER'), p = Deno.env.get('VH_NT_PASS');
  if (!u || !p) throw new Error('Chưa cài tài khoản API Nhất Tín');
  const r = await fetch(NT + '/v1/auth/sign-in', { method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: u, password: p }), signal: AbortSignal.timeout(15000) });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j?.data?.jwt_token) throw new Error('Đăng nhập API Nhất Tín lỗi ' + r.status);
  ntThe = j.data.jwt_token; ntHan = Date.now() + 20 * 3600e3;   // thẻ sống 24h, dùng 20h cho chắc
  return ntThe;
}
// "dd/mm/yyyy HH:mm" (giờ VN) → ISO
const ntGio = (s: string) => { const m = String(s || '').match(/^(\d{2})\/(\d{2})\/(\d{4})\s+(\d{2}):(\d{2})/);
  return m ? `${m[3]}-${m[2]}-${m[1]}T${m[4]}:${m[5]}:00+07:00` : null; };
// "yyyy-mm-dd HH:mm:ss.S" (giờ VN) → ISO
const ntNgay = (s: string) => { const m = String(s || '').match(/^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})/);
  return m ? `${m[1]}T${m[2]}+07:00` : null; };
// ── Ghép vận đơn ↔ đơn đặt hàng Kiot (supabase-schema-vh-ghep.sql). Nhất Tín che SĐT, shop không điền mã tham chiếu → chấm điểm:
// COD = tổng đơn / tổng HĐ / tổng − cọc +50 (lệch ≤ 0,5% do làm tròn: +35) · ngày HĐ so ngày lấy 0 / 1 / 2–3 / 4–7 ngày +25 / +20 / +10 / +5
// (dò HĐ trong [lấy − 30, lấy + 7] ngày) · cùng tỉnh +15, khác −10
// · tên người nhận giống tên khách +10..+20 · đơn đã có mã vận đơn khác −40 · đơn đã giao / huỷ trên app −30.
// Tự gắn: COD > 0, điểm ≥ 75, hơn ứng viên thứ 2 ≥ 25. Tên người nhận chỉ dùng tại đây, không lưu.
const boDau = (s: unknown) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase()
  .replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();
const tinh = (s: unknown) => boDau(String(s || '').split(' - ')[0]).replace(/^(tp|thanh pho|tinh)\s+/, '').replace(/^hcm$/, 'ho chi minh');
function giongTen(a: unknown, b: unknown) {
  const ta = boDau(a).split(' ').filter(x => x.length > 1), tb = new Set(boDau(b).split(' ').filter(x => x.length > 1));
  if (!ta.length || !tb.size) return 0;
  return ta.filter(x => tb.has(x)).length / Math.max(ta.length, tb.size);
}
async function ghep(mvd: string, b: any) {
  const cod = Math.round(Number(b?.cod_amt) || 0), lay = String(b?.date_pickup || '').slice(0, 10);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(lay)) return null;
  const uv: any[] = await rpc('vh__vd_ung_vien_sv', { p_cod: cod, p_lay: lay });
  const tN = tinh(b.receiver_province), ngayLay = Date.parse(lay + 'T00:00:00Z');
  const ds = uv.map(u => {
    let d = 0; const ly: string[] = [];
    if (cod > 0) {
      const lt = Math.round(Number(u.lech) || 0);
      if (lt > 0) { d += 35; ly.push('COD ≈ tổng (lệch ' + lt.toLocaleString('vi-VN') + 'đ)'); }
      else if (cod === Math.round(u.tong_dh)) { d += 50; ly.push('COD = tổng đơn'); }
      else if (cod === Math.round(u.tong_hd)) { d += 50; ly.push('COD = tổng hoá đơn'); }
      else if (cod === Math.round(u.tong_dh - u.coc)) { d += 50; ly.push('COD = tổng − cọc'); }
      else { d += 45; ly.push('COD = còn phải thu HĐ'); }
    }
    const lech = Math.abs(Math.round((Date.parse(u.ngay_hd + 'T00:00:00Z') - ngayLay) / 864e5));
    if (lech === 0) { d += 25; ly.push('HĐ cùng ngày lấy hàng'); } else if (lech === 1) { d += 20; ly.push('HĐ lệch 1 ngày'); }
    else if (lech <= 3) { d += 10; ly.push('HĐ lệch ' + lech + ' ngày'); } else if (lech <= 7) { d += 5; ly.push('HĐ cách ' + lech + ' ngày'); }
    else ly.push('HĐ cách ' + lech + ' ngày');
    const tK = tinh(u.kv);
    if (tN && tK) { if (tN === tK || tN.includes(tK) || tK.includes(tN)) { d += 15; ly.push('cùng tỉnh'); } else { d -= 10; ly.push('khác tỉnh'); } }
    const g = giongTen(b.receiver_name, u.khach);
    if (g >= 0.6) { d += 20; ly.push('tên khớp'); } else if (g >= 0.3) { d += 10; ly.push('tên gần khớp'); }
    if (u.mvd_cu && u.mvd_cu !== mvd) { d -= 40; ly.push('đơn đã có mã ' + u.mvd_cu); }
    if (['da_giao', 'huy'].includes(u.buoc)) { d -= 30; ly.push('đơn đã ' + (u.buoc === 'huy' ? 'huỷ' : 'giao')); }
    return { dh: u.dh, hd: u.hd, ngay_hd: u.ngay_hd, diem: d, ly_do: ly };
  }).sort((x, y) => y.diem - x.diem).slice(0, 5);
  const [a, c] = ds;
  const gan = cod > 0 && a && a.diem >= 75 && a.diem - (c?.diem ?? 0) >= 25 ? a.dh : null;
  const lyDo = gan ? `Ghép tự động vận đơn ${mvd} (${a.diem} điểm: ${a.ly_do.join(', ')}; HĐ ${a.hd})` : null;
  return rpc('vh__vd_ghep_sv', { p_mvd: mvd, p_goi_y: ds, p_gan: gan, p_ly_do: lyDo });
}
async function ntKeo(mvd: string, epGhep = false): Promise<{ ma_van_don: string; buoc?: string | null; tt?: string; loi?: string; ghep?: unknown }> {
  const tra = async (lai: boolean): Promise<any> => {
    const the = await ntDangNhap();
    const r = await fetch(NT + '/v3/bill/tracking?bill_code=' + encodeURIComponent(mvd), { headers: { Authorization: 'Bearer ' + the }, signal: AbortSignal.timeout(15000) });
    if (r.status === 401 && !lai) { ntThe = ''; return tra(true); }
    if (!r.ok) throw new Error('Nhất Tín trả lỗi ' + r.status);
    return r.json();
  };
  let loi: string | null = null, b: any = null;
  try {
    const j = await tra(false);
    b = (Array.isArray(j?.data) ? j.data : []).find((x: any) => String(x?.bill_code || '').trim().toUpperCase() === mvd.toUpperCase()) || null;
    if (!b) loi = 'Nhất Tín chưa thấy mã vận đơn này';
  } catch (e) {
    const m = String((e as Error).message || e);
    loi = /timed out|timeout|abort|connect|network|dns/i.test(m) ? 'Không kết nối được máy chủ Nhất Tín — sẽ thử lại lượt sau' : m.slice(0, 200);
  }
  const ls = b ? (Array.isArray(b.histories) ? b.histories : []).map((h: any) => ({
      luc: ntGio(h.loc_time), tt: String(h.operation || '').trim().slice(0, 200), ma: String(h.log_status || ''),
      tinh: String(h.city || '').trim(), quan: String(h.district || '').trim(),
      noi: [h.district, h.city].map((x: unknown) => String(x || '').trim()).filter(Boolean).join(', ') }))
    .filter((h: any) => h.luc).sort((x: any, y: any) => x.luc < y.luc ? -1 : x.luc > y.luc ? 1 : 0) : [];
  // Thông tin vận đơn (anh 15/12: "collect toàn bộ thông tin đơn từ nền tảng vận chuyển"): giữ mọi trường trừ SĐT + hành trình
  // (hành trình đã ở vc_ls). Tên / địa chỉ / chữ ký người nhận + tiền: chỉ vai Quản trị / Quản lý xem (vh__nt_xem trong SQL).
  let nt: Record<string, unknown> | null = null;
  if (b) {
    nt = {};
    for (const [k, x] of Object.entries(b)) {
      if (/phone|^histories$/i.test(k) || x === null || x === undefined) continue;
      nt[k] = typeof x === 'string' ? x.trim().slice(0, 500) : x;
    }
  }
  const kq = await rpc('vh__vc_ghi_sv', { p_ma_van_don: mvd, p_tt_id: b ? Number(b.bill_status_id) || null : null,
    p_tt: b ? String(b.bill_status_desc || '').trim() : null, p_du_kien: b ? ntNgay(b.date_expected) : null, p_ls: b ? ls : null, p_loi: loi,
    p_tinh_nhan: b ? String(b.receiver_province || '').trim() : null, p_ngay_lay: b ? ntNgay(b.date_pickup) : null,
    p_ref: b ? String(b.ref_code || '').trim() : null, p_luc: null, p_nt: nt });
  let gh: unknown;
  if (b && (kq?.can_ghep || epGhep)) gh = await ghep(mvd, b).catch(e => ({ loi: String((e as Error).message || e).slice(0, 160) }));
  return { ma_van_don: mvd, buoc: kq?.buoc, tt: b ? b.bill_status_desc : undefined, loi: loi || undefined, ghep: gh };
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
    // Webhook Nhất Tín (cài trên khachhang.ntlogistics.vn): header Authorization = mã bí mật VH_NT_WEBHOOK; gói tin có bill_no + status_id.
    const bmWh = Deno.env.get('VH_NT_WEBHOOK') || '';
    const tokWh = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '').trim();
    // Nhất Tín gọi thử (đúng mã bí mật, không kèm vận đơn) → trả OK.
    if (bmWh && tokWh === bmWh && b.bill_no === undefined) return traJ({ success: true });
    if (b.bill_no !== undefined && b.status_id !== undefined) {
      if (!bmWh || tokWh !== bmWh) return traJ({ loi: 'Sai mã webhook' }, 401);
      const mvd = String(b.bill_no || '').trim().toUpperCase();
      if (!/^[A-Z0-9-]{4,40}$/.test(mvd)) return traJ({ loi: 'Mã vận đơn không hợp lệ' }, 400);
      await rpc('vh__vd_webhook_sv', { p_ma_van_don: mvd, p_ref: String(b.ref_code || '') });
      const t = Number(b.status_time);
      await rpc('vh__vc_ghi_sv', { p_ma_van_don: mvd, p_tt_id: Number(b.status_id) || null, p_tt: String(b.status_name || '').trim() || null,
        p_du_kien: ntNgay(b.expected_at), p_ls: null, p_loi: null, p_tinh_nhan: null, p_ngay_lay: null, p_ref: String(b.ref_code || ''),
        p_luc: t ? new Date((t > 1e12 ? t : t * 1000)).toISOString() : null });
      return traJ({ success: true });
    }
    // Lịch pg_cron 'vh-keo-nhattin' (mỗi giờ): kéo trạng thái các đơn Nhất Tín đang trên đường. 4 vận đơn / lượt song song.
    if (b.viec === 'vc_cron') {
      const khoa = await rpc('vh__khoa_cron', {});
      if (!khoa || b.khoa !== khoa) return traJ({ loi: 'Sai khoá lịch chạy' }, 403);
      const ds: { ma_van_don: string }[] = await rpc('vh__vc_can_keo_sv', { p_lay: 300 });
      const kq: any[] = [];
      for (let i = 0; i < ds.length; i += 4) kq.push(...await Promise.all(ds.slice(i, i + 4).map(x => ntKeo(x.ma_van_don))));
      return traJ({ da_keo: kq.length, loi: kq.filter(x => x.loi).length });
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

    // Nút "Cập nhật từ hãng" trên trang / ngay sau khi khai mã vận đơn: kéo 1 đơn (cách lần trước ≥ 1 phút).
    if (b.viec === 'vc_keo') {   // theo mã DH (trang đơn) hoặc mã vận đơn (trang Nhất Tín)
      const maDh = String(b.ma_dh || '').toUpperCase().trim(), mvd = String(b.ma_van_don || '').toUpperCase().trim();
      if (maDh ? !MA_DH.test(maDh) : !/^[A-Z0-9-]{4,40}$/.test(mvd)) return traJ({ loi: 'Mã không hợp lệ' }, 400);
      const ds: { ma_van_don: string }[] = await rpc('vh__vc_can_keo_sv', maDh ? { p_ma_dh: maDh, p_lay: 1 } : { p_ma_van_don: mvd, p_lay: 1 });
      if (!ds.length) return traJ({ bo_qua: true });
      return traJ(await ntKeo(ds[0].ma_van_don));
    }
    // Trang vận đơn: "Tìm lại đơn Kiot" — hỏi lại Nhất Tín rồi chấm điểm ghép (vận đơn chưa gắn đơn).
    if (b.viec === 'vd_ghep') {
      const mvd = String(b.ma_van_don || '').toUpperCase().trim();
      if (!/^[A-Z0-9-]{4,40}$/.test(mvd)) return traJ({ loi: 'Mã không hợp lệ' }, 400);
      return traJ(await ntKeo(mvd, true));
    }
    // Trang Nhất Tín: dán mã vận đơn (≤ 100 / lần) → thêm vào theo dõi rồi hỏi hãng ngay.
    if (b.viec === 'vd_them') {
      const ds = [...new Set((Array.isArray(b.ds) ? b.ds : []).map((x: unknown) => String(x || '').trim().toUpperCase()).filter(Boolean))] as string[];
      if (!ds.length) return traJ({ loi: 'Chưa có mã nào' }, 400);
      if (ds.length > 3000) return traJ({ loi: 'Tối đa 3.000 mã / lần' }, 400);
      const sai = ds.filter(m => !/^[A-Z0-9-]{4,40}$/.test(m));
      if (sai.length) return traJ({ loi: 'Mã không hợp lệ: ' + sai.slice(0, 5).join(', ') }, 400);
      const moi: string[] = await rpc('vh__vd_them_sv', { p_ds: ds, p_nguoi: v.ten });
      const kq: any[] = [];
      // ≤ 20 mã: hỏi Nhất Tín luôn. Nhiều hơn: trang tự gọi vd_keo_lo từng lô 40 mã (có thanh tiến độ).
      if (moi.length <= 20) for (let i = 0; i < moi.length; i += 4) kq.push(...await Promise.all(moi.slice(i, i + 4).map(m => ntKeo(m))));
      return traJ({ them: moi.length, da_co: ds.length - moi.length, moi: moi.length > 20 ? moi : [], chua_thay: kq.filter(x => x.loi).map(x => x.ma_van_don) });
    }
    // Hỏi Nhất Tín 1 lô ≤ 40 vận đơn đang theo dõi (3 mã song song — không dồn dập máy chủ Nhất Tín).
    if (b.viec === 'vd_keo_lo') {
      const ds = (Array.isArray(b.ds) ? b.ds : []).map((x: unknown) => String(x || '').trim().toUpperCase()).filter((m: string) => /^[A-Z0-9-]{4,40}$/.test(m)).slice(0, 40);
      const co: string[] = ds.length ? await rpc('vh__vd_loc_sv', { p_ds: ds }) : [];
      const kq: any[] = [];
      for (let i = 0; i < co.length; i += 3) kq.push(...await Promise.all(co.slice(i, i + 3).map(m => ntKeo(m))));
      return traJ({ da_hoi: kq.length, chua_thay: kq.filter(x => x.loi).map(x => x.ma_van_don) });
    }

    if (b.viec === 'tai') {
      const maDh = String(b.ma_dh || '').toUpperCase().trim(), gd = String(b.giai_doan || '');
      const duoi = String(b.duoi || '').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 5) || 'bin';
      if (!MA_DH.test(maDh)) return traJ({ loi: 'Mã đơn không hợp lệ' }, 400);
      // giai đoạn = bước có ảnh của luồng 8 bước (15/12): yc · dieu_chuyen · dc_xong · dong · dat_vc · gui · nhan · van_de · khac
      if (!['dong', 'gui', 'khac', 'yc', 'dieu_chuyen', 'dc_xong', 'dat_vc', 'nhan', 'van_de'].includes(gd)) return traJ({ loi: 'Giai đoạn không hợp lệ' }, 400);
      const path = `${maDh}/${gd}-${gioVN()}-${crypto.randomUUID().slice(0, 8)}.${duoi}`;
      const r = await fetch(`${SB}/storage/v1/object/upload/sign/${B}/${path}`, { method: 'POST', headers: hSK, body: '{}' });
      const j = await r.json().catch(() => ({}));
      if (!r.ok || !j.url) return traJ({ loi: 'Không cấp được link tải lên: ' + JSON.stringify(j).slice(0, 160) }, 500);
      return traJ({ path, url: SB + '/storage/v1' + j.url });
    }
    if (b.viec === 'gan') {
      const id = await rpc('vh__them_tep_sv', { p_ma_dh: String(b.ma_dh || ''), p_giai_doan: String(b.giai_doan || ''),
        p_kieu: b.kieu === 'video' ? 'video' : 'anh', p_duong_dan: String(b.path || ''), p_kich_thuoc: Number(b.kich_thuoc) || null,
        p_nguoi: v.ten, p_nguoi_id: v.id,
        // định vị lúc chụp (nếu máy cho phép) — SQL kiểm khoảng hợp lệ
        p_vi_do: Number.isFinite(Number(b.vi_do)) && b.vi_do !== null ? Number(b.vi_do) : null,
        p_kinh_do: Number.isFinite(Number(b.kinh_do)) && b.kinh_do !== null ? Number(b.kinh_do) : null });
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
