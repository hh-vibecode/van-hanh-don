// Đọc vh-keys.local.txt (gitignore) dạng "TEN=giá trị". KHÔNG BAO GIỜ in giá trị khoá. Monsieur Claude 09/12/2026
// Cần: SUPABASE_ACCESS_TOKEN (sbp_..., chạy SQL qua Management API), GITHUB_TOKEN (tạo repo + bật Pages + push).
const fs = require('fs'), path = require('path');
function docKhoa() {
  const k = {};
  for (const d of fs.readFileSync(path.join(__dirname, '..', 'vh-keys.local.txt'), 'utf8').split(/\r?\n/)) {
    const m = d.match(/^\s*([A-Z][A-Z0-9_]+)\s*[=:]\s*(.+?)\s*$/);
    if (m && !(m[1] in k)) k[m[1]] = m[2].replace(/^["']|["']$/g, '');
  }
  return k;
}
module.exports = { docKhoa };
if (require.main === module) {   // tự soát: chỉ in TÊN + độ dài
  const k = docKhoa();
  for (const t of ['SUPABASE_ACCESS_TOKEN', 'GITHUB_TOKEN']) console.log(t.padEnd(22), k[t] ? `có, dài ${k[t].length}` : 'THIẾU');
}
