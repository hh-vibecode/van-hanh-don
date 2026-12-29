// Tờ "Danh sách tài khoản nhân sự" A5 (PDF + PNG), lấy thẳng từ CSDL, KHÔNG có mật khẩu. Chạy: danh-sach-tk.js <thư mục>
// Kết quả có tên nhân sự → chỉ để máy anh (Desktop\Danh sach tai khoan app Van hanh don), KHÔNG đưa vào repo. Monsieur Claude 28/12/2026
const fs=require('fs'),os=require('os'),path=require('path'),{spawn}=require('child_process'),{sql}=require('../sql.js'),T=require('./tong.js');
const O=path.resolve(process.argv[2]||'.'),ic='data:image/png;base64,'+fs.readFileSync(path.join(__dirname,'../../icon-hop-192.png')).toString('base64'),e=x=>String(x??'').replace(/&/g,'&amp;').replace(/</g,'&lt;');
const VAI={nv:'Quản lý',kho:'Nhân viên',kd:'Kinh doanh',kt:'Kế toán'},MAU=['#1d4ed8','#0f766e','#7c3aed','#b45309','#15803d','#374151'];
(async()=>{const ds=await sql("select t.ten, t.nick, t.vai, n.don_vi dv, n.chuc_danh cd from vh_tk t join vh_nhan_su n on n.ten = t.ten where n.dang_lam and not t.khoa order by n.thu_tu, t.ten");
const nhom=[...new Set(ds.map(x=>x.dv))];let i=0;
const than=nhom.map((g,k)=>{const v=ds.filter(x=>x.dv===g);return `<tr class="nh"><td colspan="5" style="background:${MAU[k%MAU.length]}">${e(g)} (${v.length})</td></tr>`+v.map(x=>`<tr><td class="g">${++i}</td><td><b>${e(x.ten)}</b></td><td>${e(x.cd)}</td><td class="nk">${e(x.nick)}</td><td>${VAI[x.vai]||'Quản trị'}</td></tr>`).join('');}).join('');
const html=T.W('Danh sách tài khoản',`<section><div class="dau"><img src="${ic}"><div><small>APP VẬN HÀNH ĐƠN</small><h1>Danh sách tài khoản nhân sự</h1></div></div>
<div class="mo1">Đăng nhập tại<span class="lk">hh-vibecode.github.io/van-hanh-don</span></div>
<table><tr><th>STT</th><th>Họ tên</th><th>Chức danh</th><th>Đăng nhập</th><th>Quyền</th></tr>${than}</table>
<div class="q" style="grid-template-columns:repeat(4,1fr)"><div><b>Kinh doanh</b>Bước 01, 08</div><div><b>Nhân viên</b>Bước 02 đến 05, 07. Bán hàng thêm 01, 08</div><div><b>Kế toán</b>Bước 04, 06, cước, COD</div><div><b>Quản lý</b>Mọi bước, báo cáo</div></div>
<div class="luu"><b>Mật khẩu</b><span>Gửi riêng từng người. Muốn đổi: bấm tên mình, chọn Đổi mật khẩu.</span></div></section>`);
const W=fs.mkdtempSync(path.join(os.tmpdir(),'ds-tk-')),c=spawn('C:/Program Files/Google/Chrome/Application/chrome.exe',['--headless=new','--remote-debugging-port=0','--user-data-dir='+W+'/hs','--no-first-run','--hide-scrollbars','about:blank'],{stdio:['ignore','ignore','pipe']});
try{const u=await new Promise(r=>{let b='';c.stderr.on('data',d=>{b+=d;const m=b.match(/ws:\/\/\S+/);if(m)r(m[0]);});}),cong=new URL(u).port;
const mo=async(ten,h,sc)=>{fs.writeFileSync(`${W}/${ten}.html`,h);const tg=await(await fetch(`http://127.0.0.1:${cong}/json/new?about:blank`,{method:'PUT'})).json(),w=new WebSocket(tg.webSocketDebuggerUrl);await new Promise(r=>w.onopen=r);let id=0;const p={};w.onmessage=m=>{m=JSON.parse(m.data);if(p[m.id])p[m.id](m.result||m);};const g=(m,a={})=>new Promise(r=>{p[++id]=r;w.send(JSON.stringify({id,method:m,params:a}));});
 await g('Page.enable');await g('Emulation.setDeviceMetricsOverride',{width:794,height:1122,deviceScaleFactor:sc,mobile:false});await g('Page.navigate',{url:'file:///'+W.replace(/\\/g,'/')+`/${ten}.html`});await new Promise(r=>setTimeout(r,1200));return g;};
const a=await mo('a',html,1),pdf=Buffer.from((await a('Page.printToPDF',{preferCSSPageSize:true,printBackground:true})).data,'base64');
const b=await mo('b',html.replace('<body>','<body style="--z:1">'),2),day=(await b('Runtime.evaluate',{expression:"Math.round(document.querySelector('.luu').getBoundingClientRect().bottom)+' '+(document.documentElement.scrollWidth>innerWidth)",returnByValue:true})).result.value,png=await b('Page.captureScreenshot',{format:'png'});
fs.writeFileSync(path.join(O,'In A5 - Danh sach tai khoan.pdf'),pdf);fs.writeFileSync(path.join(O,'Danh sach tai khoan.png'),Buffer.from(png.data,'base64'));
console.log(ds.length+' nguoi, so trang',(pdf.toString('latin1').match(/\/Type\s*\/Page\b/g)||[]).length,'| day/1122, tran ngang:',day);
}catch(x){console.error('LOI',x.stack);process.exitCode=1;}finally{c.kill();await new Promise(r=>setTimeout(r,800));fs.rmSync(W,{recursive:true,force:true,maxRetries:5,retryDelay:300});process.exit(process.exitCode||0);}})();
