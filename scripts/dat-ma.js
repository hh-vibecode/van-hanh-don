// Đặt MÃ CHUNG (1 mã cho mọi nhân sự — anh chốt 09/12/2026). Ghi băm vào vh_ma (vai 'kho'), xoá mã XEM cũ. Không in mã. Monsieur Claude
// Dùng: dat-ma.js          → lấy MA_CHUNG trong vh-ma.local.txt (gitignore); chưa có thì tạo ngẫu nhiên 6 số và ghi vào tệp.
// Anh cũng đổi được trong app (tài khoản quản trị → nút "Mã chung").
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { sql } = require('./sql');
const F = path.join(__dirname, '..', 'vh-ma.local.txt');
(async () => {
  const m = fs.existsSync(F) && fs.readFileSync(F, 'utf8').match(/^MA_CHUNG=(\S+)/m);
  const ma = (m ? m[1] : String(crypto.randomInt(100000, 1000000))).trim().toLowerCase();
  if (!/^[a-z0-9]{4,}$/.test(ma)) throw new Error('MA_CHUNG chỉ chữ / số, ≥ 4 ký tự');
  const h = crypto.createHash('sha256').update(ma).digest('hex');
  await sql(`delete from public.vh_ma where vai = 'xem';
             insert into public.vh_ma (vai, ma_hash, doi_luc, doi_boi) values ('kho', '${h}', now(), 'Claude (dat-ma.js)')
             on conflict (vai) do update set ma_hash = excluded.ma_hash, doi_luc = now(), doi_boi = excluded.doi_boi`);
  if (!m) fs.writeFileSync(F, `# Mã chung vào app Vận hành đơn (https://hh-vibecode.github.io/van-hanh-don/)\nMA_CHUNG=${ma}\n`);
  console.log('đã đặt mã chung (vh-ma.local.txt), đã xoá mã XEM');
})().catch(e => { console.error(e.message); process.exit(1); });
