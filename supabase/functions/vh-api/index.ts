// vh-api — ảnh / video của app Vận hành đơn (bucket riêng tư vh-don). Monsieur Claude 09/12/2026
// Người vào bằng mã (không có thẻ phiên Supabase) nên trang không tự ký link được → hàm này kiểm mã / tài khoản rồi:
//   ky   : ký link XEM (6 tiếng) cho danh sách tệp          — mã XEM / KHO / tài khoản
//   tai  : cấp link TẢI LÊN 1 lần cho 1 tệp mới (đường dẫn do máy chủ đặt) — mã KHO / tài khoản
//   gan  : gắn tệp vừa tải vào đơn (vh__them_tep_sv)       — mã KHO / tài khoản
//   xoa  : gỡ tệp (trong 30 phút, quản trị thì lúc nào cũng được) — mã KHO / tài khoản
//   vc_keo : kéo trạng thái Nhất Tín cho 1 đơn / 1 vận đơn · vd_them : dán mã vận đơn Nhất Tín — mã KHO / tài khoản
//   vc_cron : lịch mỗi giờ (khoá Vault) · webhook Nhất Tín (bill_no + status_id, header Authorization = VH_NT_WEBHOOK) — 14/12/2026
//   17/12/2026: + GHN (tra theo mã, secret VH_GHN_TOKEN) · + webhook Viettel Post ({DATA, TOKEN}, TOKEN = VH_VTP_WEBHOOK)
//   21/12/2026: + kiot_cron (lịch 15 phút) / kiot_chuyen (nút trên trang): đọc phiếu chuyển hàng Kiot — CHỈ ĐỌC (anh cho phép 21/12), secret VH_KIOT_*
//   29/12/2026: kiot_cron chạy 30 giây / lần: đơn đặt hàng + HOÁ ĐƠN + phiếu chuyển vừa tạo / sửa → vh_ko (CHỈ ĐỌC Kiot, không lưu SĐT). kiot_moi: hỏi ngay lúc mở hộp đề xuất / gõ mã DH, HD
//   21/12/2026: + kiot_don: đọc ghi chú 1 đơn đặt hàng Kiot để in phiếu yêu cầu xuất kho (CHỈ ĐỌC)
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

// ── GHN + Viettel Post (17/12/2026, supabase-schema-vh-hang.sql) ──
// vc_tt_id dùng BỘ MÃ NHẤT TÍN làm mã chung (2 chờ lấy · 3 đã lấy · 15 đang vận chuyển · 13 đang giao · 7 không phát được ·
// 11 sự cố · 4 đã giao · 9 đang hoàn · 10 hoàn xong · 6 huỷ) → màu, cảnh báo, tự chuyển bước dùng chung. vc_tt = chữ của hãng.
// nt: tên khoá kiểu Nhất Tín (receiver_name, cod_amt, weight kg, date_pickup "yyyy-mm-dd HH:mm:ss" giờ VN…), mã gốc ở hang_tt. KHÔNG lưu SĐT.
const isoVN = (s: unknown) => { const t = Date.parse(String(s || '')); if (!s || isNaN(t)) return null;
  return new Date(t + 7 * 3600e3).toISOString().replace('T', ' ').slice(0, 19); };   // → "yyyy-mm-dd HH:mm:ss" giờ VN
const sach = (o: Record<string, unknown>) => Object.fromEntries(Object.entries(o).filter(([, x]) => x !== null && x !== undefined && x !== ''));

// GHN — API chính thức. POST /v2/shipping-order/detail {order_code}. Token chỉ tra được vận đơn của ĐÚNG tài khoản tạo đơn
// → thử lần lượt: TK Shidai (secret VH_GHN_TOKEN), TK Chánh Tâm (VH_GHN_CT_TOKEN, 31/12/2026). Thêm tài khoản: thêm secret vào GHN_KHOA.
const GHN_KHOA = ['VH_GHN_TOKEN', 'VH_GHN_CT_TOKEN'];
const GHN = 'https://online-gateway.ghn.vn/shiip/public-api';
const GHN_TT: Record<string, [number, string]> = {
  ready_to_pick: [2, 'Chờ lấy hàng'], picking: [2, 'Đang lấy hàng'], money_collect_picking: [2, 'Đang tương tác với người gửi'],
  picked: [3, 'Đã lấy hàng'], storing: [15, 'Hàng đang nằm ở kho'], transporting: [15, 'Đang luân chuyển hàng'], sorting: [15, 'Đang phân loại hàng'],
  delivering: [13, 'Nhân viên đang giao hàng'], money_collect_delivering: [13, 'Nhân viên đang tương tác với người nhận'],
  delivered: [4, 'Giao hàng thành công'], delivery_fail: [7, 'Giao hàng thất bại'],
  waiting_to_return: [9, 'Chờ xác nhận giao lại / trả hàng'], return: [9, 'Trả hàng'], return_transporting: [9, 'Đang luân chuyển hàng trả'],
  return_sorting: [9, 'Đang phân loại hàng trả'], returning: [9, 'Đang trả hàng'], return_fail: [11, 'Trả hàng thất bại'], returned: [10, 'Trả hàng thành công'],
  cancel: [6, 'Huỷ đơn'], exception: [11, 'Đơn hàng ngoại lệ'], damage: [11, 'Hàng bị hư hỏng'], lost: [11, 'Hàng bị thất lạc'] };
const GHN_NOTE: Record<string, string> = { CHOTHUHANG: 'Cho thử hàng', CHOXEMHANGKHONGTHU: 'Cho xem hàng, không cho thử', KHONGCHOXEMHANG: 'Không cho xem hàng' };
async function ghnGoi(duong: string, body: unknown, get = false, khoa = 'VH_GHN_TOKEN') {
  const t = Deno.env.get(khoa); if (!t) throw new Error('Chưa cài Token API GHN');
  const r = await fetch(GHN + duong, { method: get ? 'GET' : 'POST', body: get ? undefined : JSON.stringify(body || {}),
    headers: { 'Content-Type': 'application/json', Token: t }, signal: AbortSignal.timeout(8000) });
  return { http: r.status, ...(await r.json().catch(() => ({}))) } as any;
}
// Quận → tỉnh (GHN chỉ trả mã quận người nhận). Giữ trong bộ nhớ của lượt chạy Edge.
let ghnQuan: Map<number, { quan: string; tinh: string }> | null = null;
async function ghnNoi(id: unknown) {
  if (!ghnQuan) {
    try {
      const [p, d] = await Promise.all([ghnGoi('/master-data/province', null, true), ghnGoi('/master-data/district', null, true)]);
      const tinh = new Map<number, string>((p.data || []).map((x: any) => [Number(x.ProvinceID), String(x.ProvinceName || '')]));
      ghnQuan = new Map((d.data || []).map((x: any) => [Number(x.DistrictID), { quan: String(x.DistrictName || ''), tinh: tinh.get(Number(x.ProvinceID)) || '' }]));
    } catch (_) { return null; }
  }
  return ghnQuan.get(Number(id)) || null;
}
// Tra 1 mã qua các tài khoản GHN; mỗi lượt gọi hết giờ / rớt mạng thì gọi lại 1 lần. Trả câu trả lời đầu tiên có vận đơn; không có thì ưu tiên lỗi "không thuộc tài khoản".
async function ghnTra(mvd: string) {
  let kq: any = null, hong: unknown = null;
  for (const k of GHN_KHOA.filter(x => Deno.env.get(x))) {
    try {
      const goi = () => ghnGoi('/v2/shipping-order/detail', { order_code: mvd }, false, k), t0 = Date.now();
      const j = await goi().catch(e => { console.error('GHN rớt', mvd, k, Date.now() - t0 + 'ms', e?.name, String(e?.message || e).slice(0, 200), String(e?.cause || '').slice(0, 200)); return goi(); });
      if (j.code === 200 && j.data) return j;
      if (!kq || /not belong/i.test(String(j.message || ''))) kq = j;
    } catch (e) { hong = e; }
  }
  if (hong) throw hong;   // còn tài khoản chưa hỏi được thì chưa kết luận là không thấy
  if (!kq) throw new Error('Chưa cài Token API GHN');
  return kq;
}
async function ghnKeo(mvd: string, epGhep = false) {
  let loi: string | null = null, b: any = null;
  try {
    const j = await ghnTra(mvd);
    if (j.code === 200 && j.data && String(j.data.order_code || '').toUpperCase() === mvd.toUpperCase()) b = j.data;
    else if (/không tồn tại|not found|not exist/i.test(String(j.message || ''))) loi = 'GHN chưa thấy mã vận đơn này';
    else if (/not belong/i.test(String(j.message || ''))) loi = 'Vận đơn tạo bằng tài khoản GHN khác, app chưa nối tài khoản này';
    else loi = 'GHN trả lỗi ' + (j.code || j.http) + (j.message ? ': ' + String(j.message).slice(0, 120) : '');
  } catch (e) {
    const m = String((e as Error).message || e);
    loi = /timed out|timeout|abort|connect|network|dns/i.test(m) ? 'Không kết nối được máy chủ GHN — sẽ thử lại lượt sau' : m.slice(0, 200);
  }
  if (!b) { const kq = await rpc('vh__vc_ghi_sv', { p_ma_van_don: mvd, p_tt_id: null, p_tt: null, p_du_kien: null, p_ls: null, p_loi: loi }); return { ma_van_don: mvd, buoc: kq?.buoc, loi: loi || undefined }; }
  const tt = GHN_TT[String(b.status)] || [15, String(b.status || '')];
  const noi = await ghnNoi(b.to_district_id);
  const ls = (Array.isArray(b.log) ? b.log : []).map((h: any) => { const x = GHN_TT[String(h.status)];
      return { luc: h.updated_date ? new Date(h.updated_date).toISOString() : null, tt: x ? x[1] : String(h.status || ''), ma: String(h.status || ''), tinh: '', quan: '', noi: '' }; })
    .filter((h: any) => h.luc).sort((x: any, y: any) => x.luc < y.luc ? -1 : x.luc > y.luc ? 1 : 0);
  const kg = (g: unknown) => Number(g) > 0 ? Math.round(Number(g)) / 1000 : null;
  const nt = sach({ hang_tt: b.status, shop_id: b.shop_id, client_order_code: b.client_order_code,
    sender_name: b.from_name, sender_address: b.from_address,
    receiver_name: b.to_name, receiver_address: b.to_address, receiver_district: noi?.quan, receiver_province: noi?.tinh,
    cod_amt: Number(b.cod_amount) || 0, insurance_value: b.insurance_value,
    weight: kg(b.weight), dimension_weight: kg(b.converted_weight), length: b.length, width: b.width, height: b.height,
    service: b.service_type_id === 5 ? 'Hàng nặng' : b.service_type_id === 2 ? 'Hàng nhẹ' : b.service_type_id ? 'Dịch vụ ' + b.service_type_id : null,
    pay_method: b.payment_type_id === 1 ? 'Người gửi trả cước' : b.payment_type_id === 2 ? 'Người nhận trả cước' : null,
    note: [GHN_NOTE[b.required_note] || b.required_note, b.note].filter(Boolean).join(' · '),
    cargo_content: b.content, description: (Array.isArray(b.items) ? b.items : []).map((x: any) => `${x.name || ''}${x.quantity ? ' × ' + x.quantity : ''}`).filter(Boolean).join('; ').slice(0, 500),
    date_pickup: isoVN(b.pickup_time), date_expected: isoVN(b.leadtime), date_delivery: tt[0] === 4 ? isoVN(b.finish_date || b.updated_date) : null });
  const kq = await rpc('vh__vc_ghi_sv', { p_ma_van_don: mvd, p_tt_id: tt[0], p_tt: tt[1], p_du_kien: b.leadtime ? new Date(b.leadtime).toISOString() : null,
    p_ls: ls, p_loi: null, p_tinh_nhan: noi?.tinh || null, p_ngay_lay: b.pickup_time ? new Date(b.pickup_time).toISOString() : null,
    p_ref: String(b.client_order_code || ''), p_luc: null, p_nt: nt });
  let gh: unknown;
  if (kq?.can_ghep || epGhep) gh = await ghep(mvd, nt).catch(e => ({ loi: String((e as Error).message || e).slice(0, 160) }));
  return { ma_van_don: mvd, buoc: kq?.buoc, tt: tt[1], ghep: gh };
}

// Viettel Post — KHÔNG có API tra theo mã (tài liệu partner2.viettelpost.vn): trạng thái về qua webhook cài ở partner.viettelpost.vn
// (TK Hiền Thuỷ) → Cấu hình webhook: URL = vh-api, SECRET = secret VH_VTP_WEBHOOK (VTP gửi lại trong gói tin, khoá TOKEN).
// Gói: {DATA: {ORDER_NUMBER, ORDER_REFERENCE, ORDER_STATUSDATE "dd/mm/yyyy HH:mm:ss", ORDER_STATUS, STATUS_NAME, LOCATION_CURRENTLY, NOTE,
//   MONEY_COLLECTION, MONEY_FEECOD, MONEY_TOTALFEE, MONEY_TOTAL, MONEY_TOTALVAT, PRODUCT_WEIGHT (g), ORDER_SERVICE, ORDER_PAYMENT,
//   EXPECTED_DELIVERY(_DATE), RECEIVER_FULLNAME, ORDER_NOTE, EMPLOYEE_NAME, IS_RETURNING, POD.IMAGES, REASON_CODE, GROUPADDRESS_ID}, TOKEN}.
// VTP đòi trả lời < 1 giây → trả ngay, ghi ở nền (EdgeRuntime.waitUntil). Mỗi gói = 1 mốc → gộp vào hành trình (p_ls_them).
const VTP_HUY = [101, 107, 201, 503], VTP_THANH_TOAN: Record<number, string> = { 1: 'Không thu hộ', 2: 'Thu hộ tiền hàng + cước', 3: 'Thu hộ tiền hàng', 4: 'Thu hộ tiền cước' };
function vtpMa(s: number): number {
  if (VTP_HUY.includes(s)) return 6;
  if (s === 501) return 4;
  if (s === 504) return 10;
  if ([502, 505, 515].includes(s)) return 9;
  if ([506, 507].includes(s)) return 7;
  if ([500, 508, 550].includes(s)) return 13;
  if (s === 105) return 3;
  if (s < 105) return 2;      // -100 / -108 / 100 / 102 / 103 / 104: chờ lấy
  return 15;                  // 200–499, 509…: đang vận chuyển
}
const vtpGio = (s: unknown) => { const m = String(s || '').match(/^(\d{2})\/(\d{2})\/(\d{4})\s+(\d{2}):(\d{2})(?::(\d{2}))?/);
  return m ? `${m[3]}-${m[2]}-${m[1]}T${m[4]}:${m[5]}:${m[6] || '00'}+07:00` : null; };
async function vtpNhan(D: any) {
  const mvd = String(D.ORDER_NUMBER || '').trim().toUpperCase(), s = Number(D.ORDER_STATUS);
  const luc = vtpGio(D.ORDER_STATUSDATE) || new Date().toISOString();
  const ma = vtpMa(s), noiDu = String(D.LOCATION_CURRENTLY || D.LOCALION_CURRENTLY || '');
  // "BDG, HBBDDA, Bưu cục Thắng Lợi - BDG - Bình Dương, 0335…, 824603, PHƯỜNG …" → chỉ lấy tên bưu cục + tỉnh (bỏ SĐT bưu cục)
  const p = noiDu.split(', '), buuCuc = p[2] || '', tinh = buuCuc.split(' - ').slice(-1)[0] || '';
  const ttChu = String(D.STATUS_NAME || '').trim() || 'Mã ' + s;
  await rpc('vh__vd_webhook_sv', { p_ma_van_don: mvd, p_ref: String(D.ORDER_REFERENCE || ''), p_hang: 'viettelpost' });
  const anh = (Array.isArray(D?.POD?.IMAGES) ? D.POD.IMAGES : []).map((x: any) => String(x?.URL || x?.url || x || '')).filter((x: string) => /^https:\/\//.test(x)).slice(0, 10);
  const nt = sach({ hang_tt: s, kho_vtp: D.GROUPADDRESS_ID || null, receiver_name: D.RECEIVER_FULLNAME,
    cod_amt: Number(D.MONEY_COLLECTION) || 0, cod_fee: D.MONEY_FEECOD, main_fee: D.MONEY_TOTALFEE, vat: D.MONEY_TOTALVAT, total_fee: D.MONEY_TOTAL,
    weight: Number(D.PRODUCT_WEIGHT) > 0 ? Number(D.PRODUCT_WEIGHT) / 1000 : null,
    service: [D.ORDER_SERVICE, D.ORDER_SERVICE_ADD].filter(Boolean).join(' + '), pay_method: VTP_THANH_TOAN[Number(D.ORDER_PAYMENT)] || D.ORDER_PAYMENT,
    note: D.ORDER_NOTE, chi_tieu: D.EXPECTED_DELIVERY, buu_ta: D.EMPLOYEE_NAME, dang_hoan: D.IS_RETURNING || null, ly_do_that_bai: D.REASON_CODE,
    anh_giao: anh.length ? anh : null, date_delivery: ma === 4 ? luc.replace('T', ' ').slice(0, 19) : null });
  const duKien = vtpGio(D.EXPECTED_DELIVERY_DATE);
  const kq = await rpc('vh__vc_ghi_sv', { p_ma_van_don: mvd, p_tt_id: ma, p_tt: ttChu, p_du_kien: duKien, p_ls: null, p_loi: null,
    p_tinh_nhan: null, p_ngay_lay: [105, 200].includes(s) ? luc : null, p_ref: String(D.ORDER_REFERENCE || ''), p_luc: luc, p_nt: nt,
    p_ls_them: { luc: new Date(luc).toISOString(), tt: (ttChu + (D.NOTE && D.NOTE !== ttChu ? ' — ' + String(D.NOTE).trim() : '')).slice(0, 200), ma: String(s),
                 tinh, quan: '', noi: buuCuc } });
  if (kq?.can_ghep && Number(D.MONEY_COLLECTION) > 0) {
    const r = await fetch(`${SB}/rest/v1/vh_vd?select=ngay_lay&ma_van_don=eq.${encodeURIComponent(mvd)}`, { headers: hSK }).then(x => x.json()).catch(() => []);
    const lay = r?.[0]?.ngay_lay ? isoVN(r[0].ngay_lay) : null;
    if (lay) await ghep(mvd, { ...nt, date_pickup: lay }).catch(() => null);
  }
}

// GHN phải gọi từ vùng Seoul: vh-api chạy ở Singapore (vùng Nhất Tín bắt buộc) gọi GHN luôn hết giờ, Seoul thì được ngay
// (đo 31/12/2026; chưa rõ vì sao, hàm khác ở Singapore vẫn gọi được). Đang ở vùng khác thì vh-api tự gọi lại chính nó ở Seoul, việc 'ghn_mot' + khoá Vault.
const VUNG_GHN = 'ap-northeast-2';
async function ghnVung(mvd: string, epGhep: boolean): Promise<any> {
  if (Deno.env.get('SB_REGION') === VUNG_GHN) return ghnKeo(mvd, epGhep);
  try {
    const r = await fetch(`${SB}/functions/v1/vh-api`, { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-region': VUNG_GHN },
      body: JSON.stringify({ viec: 'ghn_mot', khoa: await rpc('vh__khoa_cron', {}), ma_van_don: mvd, ep_ghep: epGhep }), signal: AbortSignal.timeout(60000) });
    const j = await r.json();
    if (r.ok) return j;
    throw new Error(String(j?.loi || r.status));
  } catch (e) { console.error('GHN chuyển vùng lỗi', mvd, String((e as Error).message || e).slice(0, 200)); return { ma_van_don: mvd, loi: 'Không kết nối được máy chủ GHN — sẽ thử lại lượt sau' }; }
}

// Hỏi hãng theo mã — chọn API theo hãng của vận đơn. Viettel Post không hỏi được (chỉ webhook).
async function keo(mvd: string, hang: string, epGhep = false): Promise<any> {
  if (hang === 'ghn') return ghnVung(mvd, epGhep);
  if (hang === 'nhattin' || !hang) return ntKeo(mvd, epGhep);
  return { ma_van_don: mvd, loi: 'Viettel Post không có API tra theo mã — trạng thái tự về khi hãng đẩy sang' };
}
async function hangCua(ds: string[]): Promise<Map<string, any>> {
  if (!ds.length) return new Map();
  const r = await fetch(`${SB}/rest/v1/vh_vd?select=ma_van_don,hang_vc,ngay_lay,nt&ma_van_don=in.(${ds.map(m => encodeURIComponent(m)).join(',')})`, { headers: hSK });
  const j = r.ok ? await r.json() : [];
  return new Map((j as any[]).map(x => [x.ma_van_don, x]));
}

const MA_DH = /^[A-Z0-9_.-]{2,40}$/;
// ── Kiot API (CHỈ ĐỌC — không bao giờ gọi POST/PUT/DELETE sang Kiot). Monsieur Claude 21/12/2026 ──
let kvThe = '', kvHan = 0;
async function kvDangNhap() {
  if (!kvThe || Date.now() > kvHan) {
    const id = Deno.env.get('VH_KIOT_CLIENT_ID'), sec = Deno.env.get('VH_KIOT_CLIENT_SECRET');
    if (!id || !sec) throw new Error('Chưa cài khoá API Kiot');
    const r = await fetch('https://id.kiotviet.vn/connect/token', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ scopes: 'PublicApi.Access', grant_type: 'client_credentials', client_id: id, client_secret: sec }), signal: AbortSignal.timeout(15000) });
    const j = await r.json().catch(() => ({}));
    if (!r.ok || !j.access_token) throw new Error('Đăng nhập API Kiot lỗi ' + r.status);
    kvThe = j.access_token; kvHan = Date.now() + (Number(j.expires_in) || 3600) * 900;
  }
}
async function kvGet(duong: string) {
  await kvDangNhap();
  const r = await fetch('https://public.kiotapi.com/' + duong, { method: 'GET', headers: { Retailer: Deno.env.get('VH_KIOT_RETAILER') || '', Authorization: 'Bearer ' + kvThe },
    signal: AbortSignal.timeout(30000) });
  if (!r.ok) throw new Error('API Kiot ' + duong.split('?')[0] + ' lỗi ' + r.status);
  return await r.json();
}
// giờ Kiot "2026-12-20T13:30:00.0030000" (giờ VN, không múi) → ISO
const kvGio = (s: unknown) => { const m = String(s || '').match(/^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?)/); return m ? `${m[1]}T${m[2]}+07:00` : null; };
// Đơn đặt hàng / hoá đơn Kiot → đúng tên cột vh_ko (bỏ SĐT). synced_at = lúc đọc: bản đọc sau thắng (vh__ko_ghi_sv)
const kvDon = (o: any, luc: string, k?: { id: number, ten: string | null }) => ({ sale_channel: k?.ten || null, sale_channel_id: k?.ten ? k.id : null, code: String(o.code || '').toUpperCase(), nguon: 'don', ma_kiot: String(o.code || '').toUpperCase(), id: o.id, purchase_date: kvGio(o.purchaseDate), branch_name: o.branchName || null, sold_by_name: o.soldByName || null,
  customer_code: o.customerCode || null, customer_name: o.customerName || null, total: o.total ?? null, total_payment: o.totalPayment ?? null, status: o.status ?? null, status_value: o.statusValue || null,
  giao_dia_chi: o.orderDelivery?.address || null, giao_khu_vuc: o.orderDelivery?.locationName || null, items: (o.orderDetails || []).map((h: any) => ({ code: h.productCode, name: h.productName, qty: h.quantity, price: h.price })),
  modified_date: kvGio(o.modifiedDate), created_date: kvGio(o.createdDate), synced_at: luc });
// Hoá đơn: sửa trên Kiot = huỷ mã cũ, sinh mã .01 .02 → code là mã GỐC. Trạng thái quy về cách ghi của đơn (cùng cách với vh__ko_dong_bo): 1 xong → 3 · 2 huỷ → 4 · 3 đang xử lý → 1 · 5 không giao được → 2
const kvHd = (o: any, luc: string, k?: { id: number, ten: string | null }) => { const ma = String(o.code || '').toUpperCase(); return { sale_channel: k?.ten || null, sale_channel_id: k?.ten ? k.id : null, code: ma.split('.')[0], nguon: 'hd', ma_kiot: ma, id: o.id, purchase_date: kvGio(o.purchaseDate), branch_name: o.branchName || null, sold_by_name: o.soldByName || null,
  customer_code: o.customerCode || null, customer_name: o.customerName || null, total: o.total ?? null, total_payment: o.totalPayment ?? null, status: ({ 1: 3, 2: 4, 3: 1 } as any)[o.status] ?? 2, status_value: o.statusValue || null,
  giao_dia_chi: o.invoiceDelivery?.address || null, giao_khu_vuc: o.invoiceDelivery?.locationName || null,
  items: (o.invoiceDetails || []).map((h: any) => ({ code: h.productCode, name: h.productName, qty: h.quantity, price: h.discount && h.quantity ? Math.round(h.subTotal / h.quantity) : h.price })),
  modified_date: kvGio(o.modifiedDate) || kvGio(o.purchaseDate), created_date: kvGio(o.createdDate), synced_at: luc }; };
// Mọi đơn + hoá đơn đổi từ mốc lần trước (lùi 3 phút cho chắc, tối đa 1 ngày). Hoá đơn có đơn đặt hàng thì bỏ: đã theo dõi bằng mã DH.
// Mỗi lượt cất nguyên bản vào vh_kiot_goc cho app MKT + Kế toán dùng chung (29/12). luiGio: chỉ để nạp lại, tối đa 24.
let kvKenh: Record<string, string> = {}, kvKenhLuc = 0;   // tên kênh bán: nhớ 6 giờ
async function dongBoDon(luiGio = 0) {
  const luc = new Date().toISOString(), moc: string | null = await rpc('vh__ko_moc_sv', {});
  const tu = luiGio ? Date.now() - Math.min(luiGio, 24) * 3600e3 : Math.max(moc ? Date.parse(moc) - 3 * 60e3 : 0, Date.now() - 864e5), tuVN = encodeURIComponent(new Date(tu + 7 * 3600e3).toISOString().slice(0, 19));
  const lay = async (duong: string) => { const ds: any[] = []; for (let i = 0; i < 10000; i += 100) { const a = (await kvGet(`${duong}&pageSize=100&currentItem=${i}&orderBy=id&orderDirection=Asc&lastModifiedFrom=${tuVN}`)).data || []; ds.push(...a); if (a.length < 100) return ds; } throw new Error('Kiot trả quá 10.000 phiếu, chưa đọc hết'); };   // chưa đọc hết thì báo lỗi, không nhích mốc
  const [don, hd] = await Promise.all([lay('orders?includeOrderDelivery=true'), lay('invoices?includeInvoiceDelivery=true')]);
  const D = don.filter(x => x.id && x.code), H = hd.filter(x => x.id && x.code);
  if ((D.length || H.length) && Date.now() - kvKenhLuc > 6 * 3600e3) { const m: Record<string, string> = { 0: 'Bán trực tiếp' }; for (const x of (await kvGet('salechannel?pageSize=100')).data || []) m[String(x.id)] = x.name; kvKenh = m; kvKenhLuc = Date.now(); }
  // danh sách đơn có SaleChannelId (thử 29/12: khớp bản chi tiết 18/18 đơn), hoá đơn có saleChannelId; không có = 0 = Bán trực tiếp
  const kenh = (x: any) => { const id = x.SaleChannelId ?? x.saleChannelId ?? 0; return { id, ten: x.SaleChannelName || x.saleChannelName || kvKenh[String(id)] || null }; };
  const sua = (x: any) => kvGio(x.modifiedDate) || kvGio(x.createdDate) || kvGio(x.purchaseDate);
  const n = await rpc('vh__ko_ghi_sv', { p_ds: D.map(x => kvDon(x, luc, kenh(x))).concat(H.filter(x => !x.orderCode).map(x => kvHd(x, luc, kenh(x))) as any) }) as number;
  const goc = (loai: string, x: any) => { const d = { ...x }; for (const g of ['orderDelivery', 'invoiceDelivery']) if (d[g]) { d[g] = { ...d[g] }; delete d[g].contactNumber; }
    const k = kenh(x); return { loai, id: x.id, ma: String(x.code), sua_kiot: sua(x), kenh_id: k.id, kenh_ten: k.ten, du_lieu: d, doc_luc: luc }; };
  const G = D.map(x => goc('don', x)).concat(H.map(x => goc('hd', x)));
  for (let i = 0; i < G.length; i += 200) await rpc('vh__kiot_goc_ghi_sv', { p_ds: G.slice(i, i + 200) });
  await rpc('vh__ko_ghi_sv', { p_ds: [], p_moc: luc });   // mốc chỉ tiến khi cả hai chỗ đã ghi xong
  return n;
}
// ma = hỏi đúng 1 mã (DH… hoặc HD…); không có = mọi thứ vừa đổi. Hoá đơn có đơn đặt hàng → lấy đơn đó, trả theo_don để trang tìm theo mã DH.
async function donKiotMoi(ma: string) {
  if (!ma) { const moc: string | null = await rpc('vh__ko_moc_sv', {}); return moc && Date.now() - Date.parse(moc) < 5e3 ? { moi: 0, bo_qua: true } : { moi: await dongBoDon() }; }
  const luc = new Date().toISOString();
  let don = ma, theo: string | undefined;
  if (ma.startsWith('HD')) {
    const o = await kvGet('invoices/code/' + encodeURIComponent(ma)); if (!o?.id) return { moi: 0 };
    if (!o.orderCode) return { moi: await rpc('vh__ko_ghi_sv', { p_ds: [kvHd(o, luc)] }) as number };
    don = theo = String(o.orderCode).toUpperCase();
  }
  const o = await kvGet('orders/code/' + encodeURIComponent(don) + '?includeOrderDelivery=true');
  return { moi: o?.id ? await rpc('vh__ko_ghi_sv', { p_ds: [kvDon(o, luc)] }) as number : 0, theo_don: theo };
}
let kvCn: Record<string, string> = {}, kvCnLuc = 0;   // tên chi nhánh: nhớ 6 giờ
// Đồng bộ phiếu chuyển hàng đổi từ mốc lần trước (lùi 15 phút cho chắc); lần đầu lấy 60 ngày.
async function dongBoChuyen() {
  const batDau = new Date().toISOString();
  const moc: string | null = await rpc('vh__kiot_moc_sv', {});
  const tu = moc ? Date.parse(moc) - 15 * 60e3 : Date.now() - 60 * 864e5;
  const tuVN = new Date(tu + 7 * 3600e3).toISOString().slice(0, 19);
  if (Date.now() - kvCnLuc > 6 * 3600e3) { const m: Record<string, string> = {}; for (const x of (await kvGet('branches?pageSize=100')).data || []) m[String(x.id)] = x.branchName; kvCn = m; kvCnLuc = Date.now(); }
  const cn = kvCn;
  let n = 0;
  for (let i = 0; i < 5000; i += 100) {
    const j = await kvGet(`transfers?pageSize=100&currentItem=${i}&lastModifiedFrom=${encodeURIComponent(tuVN)}&orderBy=id&orderDirection=Asc`);
    const ds = (j.data || []).map((x: any) => ({ id: x.id, ma: String(x.code || '').toUpperCase(), tu: cn[String(x.fromBranchId)] || null, den: cn[String(x.toBranchId)] || null,
      tt: x.status, ghi_chu: String(x.description || '').slice(0, 500), ngay_chuyen: kvGio(x.dispatchedDate), ngay_nhan: kvGio(x.receivedDate),
      hang: (x.transferDetails || []).map((h: any) => ({ productCode: h.productCode, productName: h.productName, sendQuantity: h.sendQuantity, receiveQuantity: h.receiveQuantity })) }))
      .filter((x: any) => x.id && x.ma);
    if (ds.length) n += await rpc('vh__kiot_chuyen_ghi_sv', { p_ds: ds, p_moc: null });
    if ((j.data || []).length < 100) break;
  }
  await rpc('vh__kiot_chuyen_ghi_sv', { p_ds: [], p_moc: batDau });
  return n;
}
// ── Thông báo đẩy (28/12/2026): Web Push chuẩn RFC 8291 + VAPID, viết bằng WebCrypto có sẵn, không cài gói. Khoá: secret VH_VAPID (scripts/dat-khoa-day.js) ──
/* DAY-DAU */
const b64u = (b: any) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const tuB64u = (s: any) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c: any) => c.charCodeAt(0));
const noiB = (...a: any[]) => { const r = new Uint8Array(a.reduce((n, x) => n + x.length, 0)); let i = 0; for (const x of a) { r.set(x, i); i += x.length; } return r; };
const chuB = (s: any) => new TextEncoder().encode(s);
const hkdf = async (salt: any, ikm: any, info: any, n: any) => new Uint8Array(await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info }, await crypto.subtle.importKey('raw', ikm, 'HKDF', false, ['deriveBits']), n * 8));
async function goiDay(p256dh: any, auth: any, noiDung: any) {   // nội dung mã hoá riêng cho từng máy: Google / Apple chuyển hộ nhưng không đọc được
  const ua = tuB64u(p256dh), cap: any = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
  const ta = new Uint8Array(await crypto.subtle.exportKey('raw', cap.publicKey)), salt = crypto.getRandomValues(new Uint8Array(16));
  const chung = new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: await crypto.subtle.importKey('raw', ua, { name: 'ECDH', namedCurve: 'P-256' }, false, []) }, cap.privateKey, 256));
  const ikm = await hkdf(tuB64u(auth), chung, noiB(chuB('WebPush: info\0'), ua, ta), 32);
  const key = await hkdf(salt, ikm, chuB('Content-Encoding: aes128gcm\0'), 16), iv = await hkdf(salt, ikm, chuB('Content-Encoding: nonce\0'), 12);
  const ma = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await crypto.subtle.importKey('raw', key, 'AES-GCM', false, ['encrypt']), noiB(chuB(noiDung), new Uint8Array([2]))));
  return noiB(salt, new Uint8Array([0, 0, 16, 0, ta.length]), ta, ma);
}
async function theDay(endpoint: any, vapid: any) {
  const [x, y, d] = vapid.split('.'), k = await crypto.subtle.importKey('jwk', { kty: 'EC', crv: 'P-256', x, y, d }, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const dau = b64u(chuB(JSON.stringify({ typ: 'JWT', alg: 'ES256' }))) + '.' + b64u(chuB(JSON.stringify({ aud: new URL(endpoint).origin, exp: Math.floor(Date.now() / 1000) + 12 * 3600, sub: 'https://hh-vibecode.github.io/van-hanh-don/' })));
  return `vapid t=${dau}.${b64u(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, k, chuB(dau)))}, k=${b64u(noiB(new Uint8Array([4]), tuB64u(x), tuB64u(y)))}`;
}
/* DAY-CUOI */
async function guiDay() {
  const vapid = Deno.env.get('VH_VAPID') || ''; if (!vapid) throw new Error('Chưa có khoá VH_VAPID');
  const ds: any[] = await rpc('vh__tb_lay_sv', {}); const the: any = {}, kq: any = { tb: [], duoc: [], loi: [], chet: [] };
  for (let i = 0; i < ds.length; i += 10) await Promise.all(ds.slice(i, i + 10).map(async t => {
    if (t.loai === 'thu') await new Promise(x => setTimeout(x, 6000));   // gửi thử: chờ người bấm kịp khoá màn hình
    let duoc = 0; const loi: string[] = [];
    await Promise.all(t.may.map(async (m: any) => {
      try {
        const goc = new URL(m.e).origin; the[goc] ||= theDay(m.e, vapid);
        const r = await fetch(m.e, { method: 'POST', signal: AbortSignal.timeout(10000), body: await goiDay(m.p, m.a, JSON.stringify({ td: t.td, nd: t.nd, ma: t.ma_dh, khoa: t.khoa, chua: t.chua })),
          headers: { Authorization: await the[goc], 'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream', Urgency: 'high', TTL: t.loai === 'thu' ? '600' : t.loai === 'sap' ? '3600' : '86400' } });
        if (r.ok) { duoc++; kq.duoc.push(m.id); }
        else { const nd = r.status + ' ' + (await r.text()).slice(0, 120); loi.push(nd); if (r.status === 404 || r.status === 410) kq.chet.push(m.id); else kq.loi.push({ id: m.id, nd }); }
      } catch (e) { const nd = String((e as Error).message || e).slice(0, 120); loi.push(nd); kq.loi.push({ id: m.id, nd }); }
    }));
    kq.tb.push({ id: t.id, duoc, kq: !t.may.length ? 'chua_bat' : duoc ? 'da_gui' : loi.join('; ') });
  }));
  if (ds.length) await rpc('vh__tb_xong_sv', { p: kq });
  return { tb: ds.length, may: kq.duoc.length, loi: kq.loi.length, go: kq.chet.length };
}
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
    // Webhook Viettel Post (gói {DATA, TOKEN}, TOKEN = secret VH_VTP_WEBHOOK). Trả lời ngay (VTP đòi < 1 giây), ghi ở nền.
    if (b && typeof b.DATA === 'object' && b.DATA && 'TOKEN' in b) {
      const bm = Deno.env.get('VH_VTP_WEBHOOK') || '';
      if (!bm || String(b.TOKEN || '') !== bm) return traJ({ status: 401, error: true, message: 'Sai mã webhook' }, 401);
      const mvd = String(b.DATA.ORDER_NUMBER || '').trim().toUpperCase();
      // Nút "Kiểm tra kết nối" trên partner gửi gói mẫu mã 123456789101112 → chỉ trả OK, không ghi.
      if (mvd === '123456789101112' || !/^[A-Z0-9-]{4,40}$/.test(mvd)) return traJ({ status: 200, error: false, message: 'OK' });
      const viec = vtpNhan(b.DATA).catch(e => console.error('vtp webhook', mvd, String((e as Error).message || e)));
      const ER = (globalThis as any).EdgeRuntime;
      if (ER?.waitUntil) ER.waitUntil(viec); else await viec;
      return traJ({ status: 200, error: false, message: 'OK' });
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
      const ds: { ma_van_don: string; hang_vc: string }[] = await rpc('vh__vc_can_keo_sv', { p_lay: 300 });
      const kq: any[] = [];
      for (let i = 0; i < ds.length; i += 4) kq.push(...await Promise.all(ds.slice(i, i + 4).map(x => keo(x.ma_van_don, x.hang_vc))));
      return traJ({ da_keo: kq.length, loi: kq.filter(x => x.loi).length });
    }
    // Tra 1 vận đơn GHN ở vùng Seoul — chỉ ghnVung() gọi, không chuyển vùng lần nữa.
    if (b.viec === 'ghn_mot') {
      const khoa = await rpc('vh__khoa_cron', {});
      if (!khoa || b.khoa !== khoa) return traJ({ loi: 'Sai khoá lịch chạy' }, 403);
      const mvd = String(b.ma_van_don || '').toUpperCase().trim();
      if (!/^[A-Z0-9-]{4,40}$/.test(mvd)) return traJ({ loi: 'Mã không hợp lệ' }, 400);
      return traJ(await ghnKeo(mvd, b.ep_ghep === true));
    }
    // Có thông báo mới (trigger vh_tb_don / lịch 'vh-tb-quet'): đẩy ra điện thoại.
    if (b.viec === 'tb_gui') {
      const khoa = await rpc('vh__khoa_cron', {});
      if (!khoa || b.khoa !== khoa) return traJ({ loi: 'Sai khoá lịch chạy' }, 403);
      return traJ(await guiDay());
    }
    // Lịch pg_cron 'vh-kiot-chuyen' (30 giây, 6h–22h giờ VN): đơn, hoá đơn, phiếu chuyển hàng vừa đổi trên Kiot. Phần này hỏng không kéo phần kia hỏng.
    if (b.viec === 'kiot_cron') {
      const khoa = await rpc('vh__khoa_cron', {});
      if (!khoa || b.khoa !== khoa) return traJ({ loi: 'Sai khoá lịch chạy' }, 403);
      await kvDangNhap();
      const [d, c] = await Promise.allSettled([dongBoDon(Number(b.lui_gio) || 0), dongBoChuyen()]), loi = [d, c].filter(x => x.status === 'rejected').map((x: any) => String(x.reason?.message || x.reason));
      return traJ({ don: d.status === 'fulfilled' ? d.value : null, da_ghi: c.status === 'fulfilled' ? c.value : null, ...(loi.length ? { loi: loi.join(' · ') } : {}) }, loi.length ? 500 : 200);
    }
    const v = await layVai(req, String(b.ma || ''), String(b.ten || ''));
    if (typeof v === 'string') return traJ({ loi: v, can_ma: true }, 403);
    const ghi = v.vai === 'kho' || v.vai === 'nv';
    // Nút "Tải lại từ Kiot" ở hộp đề xuất phiếu điều chuyển: lần gần nhất < 10 giây thì thôi.
    if (b.viec === 'kiot_chuyen') {
      if (!ghi) return traJ({ loi: 'Không có quyền' }, 403);
      const moc: string | null = await rpc('vh__kiot_moc_sv', {});
      if (moc && Date.now() - Date.parse(moc) < 10e3) return traJ({ bo_qua: true });
      return traJ({ da_ghi: await dongBoChuyen() });
    }
    // Mở hộp đề xuất / tìm mã chưa thấy: lấy thẳng đơn vừa tạo trên Kiot (CHỈ ĐỌC). Chỉ trả số đơn mới, trang tự tìm lại qua vh_tim_kiot.
    if (b.viec === 'kiot_moi') {
      if (!ghi) return traJ({ loi: 'Không có quyền' }, 403);
      const ma = String(b.ma_dh || '').trim().toUpperCase();
      if (ma && !/^(DH|HD)[A-Z]{0,4}_?[A-Z0-9._]{3,24}$/.test(ma)) return traJ({ loi: 'Mã đơn không hợp lệ' }, 400);
      try { return traJ(await donKiotMoi(ma)); }
      catch (e) { const m = String((e as Error).message || e); return ma && /lỗi (404|420|400)/.test(m) ? traJ({ moi: 0 }) : traJ({ loi: m }); }
    }
    // In phiếu yêu cầu xuất kho (mẫu Kiot, 21/12): đọc GHI CHÚ đơn đặt hàng trên Kiot (CHỈ ĐỌC). Chỉ trả ghi chú + kênh bán, không trả SĐT / địa chỉ.
    if (b.viec === 'kiot_don') {
      if (!ghi) return traJ({ loi: 'Không có quyền' }, 403);
      const ma = String(b.ma_dh || '').trim().toUpperCase();
      if (!/^(DH\d{3,12}|HD[A-Z_]{0,6}\d{3,14}(_\d+)?)$/.test(ma)) return traJ({ loi: 'Mã đơn không hợp lệ' }, 400);
      try {
        let duong = 'orders/code/' + encodeURIComponent(ma);
        if (ma.startsWith('HD')) { const k = await (await fetch(`${SB}/rest/v1/vh_ko?select=ma_kiot&code=eq.${encodeURIComponent(ma)}`, { headers: hSK })).json(); duong = 'invoices/code/' + encodeURIComponent(k?.[0]?.ma_kiot || ma); }
        const o = await kvGet(duong);
        return traJ({ ghi_chu: String(o?.description || '').trim(), kenh: o?.saleChannelName || null });
      } catch (e) { return traJ({ loi: String((e as Error).message || e) }); }
    }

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
      const ds: { ma_van_don: string; hang_vc: string }[] = await rpc('vh__vc_can_keo_sv', maDh ? { p_ma_dh: maDh, p_lay: 1 } : { p_ma_van_don: mvd, p_lay: 1 });
      if (!ds.length) return traJ({ bo_qua: true });
      return traJ(await keo(ds[0].ma_van_don, ds[0].hang_vc));
    }
    // Trang vận đơn: "Tìm lại đơn Kiot" — hỏi lại hãng rồi chấm điểm ghép (vận đơn chưa gắn đơn). Viettel Post: chấm trên dữ liệu webhook đã lưu.
    if (b.viec === 'vd_ghep') {
      const mvd = String(b.ma_van_don || '').toUpperCase().trim();
      if (!/^[A-Z0-9-]{4,40}$/.test(mvd)) return traJ({ loi: 'Mã không hợp lệ' }, 400);
      const x = (await hangCua([mvd])).get(mvd);
      if (x?.hang_vc === 'viettelpost') {
        const lay = x.ngay_lay ? isoVN(x.ngay_lay) : null;
        if (!x.nt || !lay) return traJ({ ma_van_don: mvd, loi: 'Viettel Post chưa báo ngày lấy hàng — chưa dò được' });
        return traJ({ ma_van_don: mvd, ghep: await ghep(mvd, { ...x.nt, date_pickup: lay }) });
      }
      return traJ(await keo(mvd, x?.hang_vc || 'nhattin', true));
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
      const hg = await hangCua(co), keoDuoc = co.filter(m => hg.get(m)?.hang_vc !== 'viettelpost');
      const kq: any[] = [];
      for (let i = 0; i < keoDuoc.length; i += 3) kq.push(...await Promise.all(keoDuoc.slice(i, i + 3).map(m => keo(m, hg.get(m)?.hang_vc || 'nhattin'))));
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
        p_kinh_do: Number.isFinite(Number(b.kinh_do)) && b.kinh_do !== null ? Number(b.kinh_do) : null,
        p_tre: Number(b.tre) > 0 ? Math.round(Number(b.tre)) : 0 });   // giây đã chờ trong máy lúc mất mạng → ghi đúng giờ chụp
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
