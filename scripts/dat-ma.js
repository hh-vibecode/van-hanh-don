// Đặt mã truy cập XEM / KHO ngẫu nhiên 6 số, lưu vh-ma.local.txt (gitignore), ghi băm vào vh_ma. Không in mã. Monsieur Claude 09/12/2026
// Dùng: dat-ma.js            (đặt cả 2)  |  dat-ma.js kho   (chỉ đổi mã kho). Anh cũng đổi được trong app (đăng nhập tài khoản quản trị).
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { sql } = require('./sql');
const F = path.join(__dirname, '..', 'vh-ma.local.txt');
(async () => {
  const cu = fs.existsSync(F) ? Object.fromEntries(fs.readFileSync(F, 'utf8').split(/\r?\n/).map(l => l.match(/^MA_(XEM|KHO)=(\S+)/)).filter(Boolean).map(m => [m[1].toLowerCase(), m[2]])) : {};
  const vai = process.argv[2] ? [process.argv[2]] : ['xem', 'kho'];
  const moi = { ...cu };
  for (const v of vai) { do { moi[v] = String(crypto.randomInt(100000, 1000000)); } while (vai.length > 1 && moi.xem === moi.kho); }
  for (const v of vai) {
    const h = crypto.createHash('sha256').update(moi[v]).digest('hex');
    await sql(`insert into public.vh_ma (vai, ma_hash, doi_luc, doi_boi) values ('${v}', '${h}', now(), 'Claude (dat-ma.js)')
               on conflict (vai) do update set ma_hash = excluded.ma_hash, doi_luc = now(), doi_boi = excluded.doi_boi`);
  }
  fs.writeFileSync(F, `# Mã vào app Vận hành đơn (https://hh-vibecode.github.io/van-hanh-don/) — đặt ${new Date().toISOString()}\n` +
    `MA_XEM=${moi.xem || ''}\nMA_KHO=${moi.kho || ''}\n`);
  console.log('đã đặt mã:', vai.join(', '), '→ vh-ma.local.txt');
})().catch(e => { console.error(e.message); process.exit(1); });
