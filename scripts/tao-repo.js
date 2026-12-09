// Tạo repo hh-vibecode/van-hanh-don (public — GitHub Pages miễn phí cần public), đẩy nhánh main, bật Pages từ gốc main.
// Chạy lại được (repo / Pages có rồi thì bỏ qua). Không in khoá. Monsieur Claude 09/12/2026
const { execFileSync } = require('child_process'), path = require('path');
const { docKhoa } = require('./khoa');
const OWNER = 'hh-vibecode', REPO = 'van-hanh-don', TOK = docKhoa().GITHUB_TOKEN;
const gh = async (method, url, body) => {
  const r = await fetch('https://api.github.com' + url, { method, body: body ? JSON.stringify(body) : undefined,
    headers: { Authorization: 'Bearer ' + TOK, Accept: 'application/vnd.github+json', 'User-Agent': 'van-hanh-don-deploy', 'Content-Type': 'application/json' } });
  const t = await r.text(); return { st: r.status, j: t ? JSON.parse(t) : null };
};
(async () => {
  let r = await gh('GET', `/repos/${OWNER}/${REPO}`);
  if (r.st === 404) {
    r = await gh('POST', `/orgs/${OWNER}/repos`, { name: REPO, private: false, description: 'Vận hành đơn: kho đóng hàng → vận chuyển → khách', has_wiki: false });
    if (r.st === 404 || r.st === 422 && /not.*org/i.test(JSON.stringify(r.j))) r = await gh('POST', '/user/repos', { name: REPO, private: false });
    console.log('tạo repo:', r.st, r.st < 300 ? r.j.html_url : JSON.stringify(r.j).slice(0, 300));
    if (r.st >= 300) process.exit(1);
  } else console.log('repo đã có:', r.st);
  // đẩy main: khoá đi qua header, TẮT credential helper cho lệnh này. KHÔNG để token / tên "x-access-token" trong URL:
  // 09/12 làm vậy → Git Credential Manager lưu thêm tài khoản "x-access-token" → VS Code hỏi anh chọn tài khoản mỗi lần đồng bộ.
  const goc = path.join(__dirname, '..');
  const basic = Buffer.from('x-access-token:' + TOK).toString('base64');
  execFileSync('git', ['-C', goc, '-c', 'credential.helper=', '-c', `http.https://github.com/.extraheader=Authorization: Basic ${basic}`,
    'push', `https://github.com/${OWNER}/${REPO}.git`, 'main:main'], { stdio: ['ignore', 'ignore', 'pipe'], env: { ...process.env, GCM_INTERACTIVE: 'never', GIT_TERMINAL_PROMPT: '0' } });
  console.log('đã đẩy main');
  r = await gh('GET', `/repos/${OWNER}/${REPO}/pages`);
  if (r.st === 404) {
    r = await gh('POST', `/repos/${OWNER}/${REPO}/pages`, { source: { branch: 'main', path: '/' } });
    console.log('bật Pages:', r.st, r.j && (r.j.html_url || JSON.stringify(r.j).slice(0, 200)));
  } else console.log('Pages đã bật:', r.j && r.j.html_url);
})().catch(e => { console.error(String(e.message || e).split(TOK || '§').join('***')); process.exit(1); });
