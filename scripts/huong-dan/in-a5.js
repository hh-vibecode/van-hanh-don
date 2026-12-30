// Làm bản in A5 từ hd/noi-dung.json + hd/anh (cùng nguồn với trang Hướng dẫn trong app). Chạy: in-a5.js <thư mục ra>. Ra 2 PDF + 3 PNG; ve-anh: in-a5.js --anh → vẽ lại hình minh hoạ hd/anh/{ip,ad}*.webp, tbkhoa.webp. Monsieur Claude 28/12/2026
const fs=require('fs'),path=require('path'),os=require('os'),{spawn}=require('child_process');const G=path.join(__dirname,'../..'),H=JSON.parse(fs.readFileSync(G+'/hd/noi-dung.json','utf8')),T=require('./tong.js'),B=H.bai;
const ic='data:image/png;base64,'+fs.readFileSync(G+'/icon-hop-192.png').toString('base64'),U='file:///'+G.replace(/\\/g,'/')+'/hd/anh/';
const M={kd:['Kinh doanh','#b45309','#fef3c7'],kho:['Kho','#1d4ed8','#dbeafe'],kt:['Kế toán','#15803d','#dcfce7'],ql:['Quản lý','#7c3aed','#ede9fe'],all:['Mọi người','#374151','#e5e7eb']};
const cot=p=>`<div class="cot"><h2>${p.ten}</h2><div class="dt"><img src="${U}${p.anh}.webp"></div><ol>${p.y.map(x=>`<li>${x}</li>`).join('')}</ol></div>`;
const pc=p=>`<div class="pc"><h2>${p.ten}</h2><div class="kh"><img src="${U}${p.anh}.webp"></div><ol>${p.y.map(x=>`<li>${x}</li>`).join('')}</ol></div>`;
const hoi=ds=>`<div class="hoi">${ds.map(([a,b])=>`<div><b>${a}</b><span>${b}</span></div>`).join('')}</div>`,luu=x=>x?`<div class="luu">${x}</div>`:'';
const hai=(...p)=>`<div class="hai">${p.map(cot).join('')}</div>`,P=(k,i)=>B[k].phan[i||0];
// [tiêu đề, bộ phận, bài có trong trang, nội dung]
const TR=[
 ['Đăng nhập, màn hình chính',['all'],['vao'],hai(P('vao'),P('vao',1))+luu(B.vao.luu)],
 ['Ai thấy gì, làm gì',['all'],['quyen'],`<p class="mo">${B.quyen.mo}</p><table class="doi">${[B.quyen.doi.cot,...B.quyen.doi.dong].map((r,i)=>`<tr>${r.map(x=>i?`<td>${x}</td>`:`<th>${x}</th>`).join('')}</tr>`).join('')}</table><h2 class="to">Nhân viên làm bước nào</h2><div class="gon">`+hoi(B.quyen.hoi)+`</div>`+luu(B.quyen.luu)],
 ['Đọc một đơn, xem thông báo',['all'],['don','tb-nhan'],hai(P('don'),P('tb-nhan',1))+luu(B['tb-nhan'].luu)],
 ['Bật thông báo trên điện thoại',['all'],['tb-bat'],hai(P('tb-bat'),P('tb-bat',1))+luu(B['tb-bat'].luu)+`<div class="bang">${B['tb-nhan'].bang.map(([a,b])=>`<div><b>${a}</b><span>${b}</span></div>`).join('')}</div>`],
 ['Không nhận được thông báo',['all'],['tb-loi'],hoi(B['tb-loi'].hoi)],
 ['Bước 01: Yêu cầu xuất',['kd'],['b01'],hai(P('b01'),P('b01',1))+luu(B.b01.luu)],
 ['Bước 02 và 03',['kho'],['b02','b03'],hai({...P('b02'),ten:'Bước 02: Tiếp nhận'},{...P('b03'),ten:'Bước 03: Điều chuyển'})+luu(B.b02.luu)],
 ['Bước 03 và 04',['kho','kt'],['b04','b03'],hai({...P('b03',1),ten:'Bước 03: Gắn phiếu Kiot'},{...P('b04'),ten:'Bước 04: Hàng đã về'})],
 ['Bước 05: Đóng hàng',['kho'],['b05'],hai(P('b05'),P('b05',1))+luu(B.b05.luu)],
 ['Bước 06: Đặt vận chuyển',['ql','kho','kt'],['b06'],hai(P('b06'),P('b06',1))+luu(B.b06.luu)],
 ['Bước 07: Bàn giao vận chuyển',['kho'],['b07','bangke'],hai(P('b07'),P('bangke'))+luu(B.bangke.luu)],
 ['Bước 08: Khách nhận hàng',['kd'],['b08'],hai(P('b08'),P('b08',1))+luu(B.b08.luu)],
 ['Khi đơn có vấn đề',['all'],['vande'],hai(P('vande'),P('vande',1))+luu(B.vande.luu)],
 ['Cước và tiền thu hộ',['kho','kt'],['cuoc'],hai(P('cuoc'),P('cuoc',1))+luu(B.cuoc.luu)],
 ['Vận đơn, Giao vận',['ql','kho','kt'],['vandon','giaovan'],hai(P('vandon'),P('giaovan'))],
 ['Lịch, menu cá nhân',['all'],['lich','menu'],hai(P('lich'),P('menu'))],
 ['Quản lý: xử lý đơn trễ',['ql'],['tre'],hai(P('tre'),P('tre',1))+luu(B.tre.luu)],
 ['Quản lý: báo cáo cuối ngày',['ql'],['baocao'],hai(P('baocao'),P('baocao',1))+luu(B.baocao.luu)],
 ['Dùng trên máy tính, hỏi nhanh',['all'],['may'],''],
];
TR.pop();TR.push(['Dùng trên máy tính',['all'],['may'],pc(P('may'))+pc(P('may',1))],['Hỏi nhanh',['all'],['hoi'],hoi(B.hoi.hoi)]);
const so=k=>TR.findIndex(t=>t[2][0]===k||t[2].includes(k))+2,cua=v=>{const n=TR.map((t,i)=>t[1].includes(v)?i+2:0).filter(Boolean),o=[];for(const x of n){const c=o[o.length-1];if(c&&c[1]===x-1)c[1]=x;else o.push([x,x]);}return o.map(([a,b])=>a===b?a:b===a+1?a+', '+b:a+' đến '+b).join(', ');};
const dau=`<h2 class="to">Một đơn đi qua 8 bước</h2><div class="bs">${H.nhom.find(n=>n.bai.includes('b01')).bai.map(k=>{const b=B[k],v=b.vai[0];return `<div style="background:${M[v][2]};border-color:${M[v][1]}"><b style="color:${M[v][1]}">${b.so}</b><p><strong>${b.ten}</strong><span>${b.tom}</span></p><em>${M[v][0]}</em><u>trang ${so(k)}</u></div>`;}).join('')}</div>
<h2 class="to">Bạn làm ở đâu, xem trang nào</h2><div class="ai">${['kd','kho','kt','ql','all'].map(v=>`<div style="border-color:${M[v][1]}"><b style="color:${M[v][1]}">${M[v][0]}</b><span>Trang ${cua(v)}</span></div>`).join('')}</div>
<div class="luu"><b>Mỗi hình có số đỏ.</b> Làm theo thứ tự 1, 2, 3 là xong bước. Xem ngay trong app: bấm tên mình, chọn <b>Hướng dẫn</b>.</div>`;
const css=fs.readFileSync(__dirname+'/a5.css','utf8'),ct=[['Hướng dẫn dùng app',['all'],[],dau],...TR].map(([t,v,,n],i)=>`<section><div class="dau"><img src="${ic}"><h1>${t}</h1><div class="vai">${v.map(x=>`<i style="background:${M[x][1]}">${M[x][0]}</i>`).join('')}</div></div>${n}<div class="chan"><span>App Vận hành đơn</span><b>${i+1}</b></div></section>`).join('');
const chitiet=`<!DOCTYPE html><html lang="vi"><meta charset="utf-8"><title>Hướng dẫn chi tiết app Vận hành đơn</title><style>${css}</style><body>${ct}</body></html>`,tong=T.W('Hướng dẫn app Vận hành đơn',T.t1+T.t2+T.t4);
const DO=`(()=>{const o=[];document.querySelectorAll('section').forEach((s,i)=>{const r=s.getBoundingClientRect(),c=s.querySelector('.chan,.xong');let m=0;for(const e of s.children)if(e!==c)m=Math.max(m,e.getBoundingClientRect().bottom);const con=Math.round(((c?c.getBoundingClientRect().top:r.bottom)-m)/.704);if(con<6)o.push('trang '+(i+1)+' CHAM CHAN '+con);s.querySelectorAll('*').forEach(e=>{if(e.scrollWidth>e.clientWidth+2&&e.clientWidth&&getComputedStyle(e).display!='inline')o.push('trang '+(i+1)+' TRAN '+e.className+' '+e.textContent.slice(0,30))});s.querySelectorAll('img').forEach(x=>{if(!x.naturalWidth)o.push('THIEU ANH '+x.src.slice(-20))})});return o.join('\\n')||'khong tran'})()`;
(async()=>{const anh=process.argv[2]==='--anh',O=anh?G+'/hd/anh':path.resolve(process.argv[2]||'.'),W=fs.mkdtempSync(path.join(os.tmpdir(),'in-a5-'));
const c=spawn('C:/Program Files/Google/Chrome/Application/chrome.exe',['--headless=new','--remote-debugging-port=0','--user-data-dir='+W+'/hs','--no-first-run','--hide-scrollbars','--allow-file-access-from-files','about:blank'],{stdio:['ignore','ignore','pipe']});
try{const u=await new Promise(r=>{let b='';c.stderr.on('data',d=>{b+=d;const m=b.match(/ws:\/\/\S+/);if(m)r(m[0]);});}),cong=new URL(u).port;
const mo=async(ten,html,rong,cao,sc)=>{fs.writeFileSync(`${W}/${ten}.html`,html);const tg=await(await fetch(`http://127.0.0.1:${cong}/json/new?about:blank`,{method:'PUT'})).json(),w=new WebSocket(tg.webSocketDebuggerUrl);await new Promise(r=>w.onopen=r);let id=0;const p={};w.onmessage=e=>{const m=JSON.parse(e.data);if(p[m.id])p[m.id](m.result||m);};const g=(m,a={})=>new Promise(r=>{p[++id]=r;w.send(JSON.stringify({id,method:m,params:a}));});
 await g('Page.enable');await g('Emulation.setDeviceMetricsOverride',{width:rong,height:cao,deviceScaleFactor:sc,mobile:false});await g('Page.navigate',{url:'file:///'+W.replace(/\\/g,'/')+'/'+ten+'.html'});await new Promise(r=>setTimeout(r,1500));
 const js=async x=>(await g('Runtime.evaluate',{expression:x,awaitPromise:true,returnByValue:true})).result?.value;for(let i=0;i<60&&!await js("[...document.images].every(i=>i.complete)");i++)await new Promise(r=>setTimeout(r,100));return{g,js};};
if(anh){const hinh=async(html,ten)=>{const t=await mo('v'+ten[0],html.replace('<body>','<body style="--z:1">'),794,1122,2);const r=JSON.parse(await t.js("JSON.stringify([...document.querySelectorAll('.dt')].map(e=>{const r=e.getBoundingClientRect();return[r.left,r.top,r.width,r.height]}))"));await t.g('Emulation.setDefaultBackgroundColorOverride',{color:{r:0,g:0,b:0,a:0}});await t.js("document.body.style.background='transparent';1");
 for(let i=0;i<ten.length;i++){if(!ten[i])continue;const [x,y,width,height]=r[i],d=await t.g('Page.captureScreenshot',{format:'webp',quality:88,clip:{x,y,width,height,scale:1}});fs.writeFileSync(`${O}/${ten[i]}.webp`,Buffer.from(d.data,'base64'));}};
 await hinh(T.W('x',T.t1),['ip1','ip2','ip3']);await hinh(T.W('x',T.hinhAd),['ad1','ad2','ad3']);await hinh(T.W('x',T.t4),[0,0,'tbkhoa']);console.log('da ve hinh');return;}
const pdf=async(ten,html,ra)=>{const t=await mo(ten,html,794,1122,1);await t.js("(async()=>{for(const i of document.images){if(!i.src.endsWith('.webp'))continue;const c=document.createElement('canvas');c.width=i.naturalWidth;c.height=i.naturalHeight;c.getContext('2d').drawImage(i,0,0);const u=c.toDataURL('image/jpeg',.86);await new Promise(r=>{i.onload=r;i.src=u})}return 1})()");console.log(ra+':',await t.js(DO));const r=await t.g('Page.printToPDF',{preferCSSPageSize:true,printBackground:true,displayHeaderFooter:false});fs.writeFileSync(path.join(O,ra),Buffer.from(r.data,'base64'));console.log('  so trang',(Buffer.from(r.data,'base64').toString('latin1').match(/\/Type \/Page\b(?!s)/g)||[]).length);};
const png=async(ten,html,ra)=>{const t=await mo(ten,html.replace('<body>','<body style="--z:1">'),794,1122,2);const r=await t.g('Page.captureScreenshot',{format:'png'});fs.writeFileSync(path.join(O,ra),Buffer.from(r.data,'base64'));};
await Promise.all([pdf('ct',chitiet,`In A5 - Huong dan chi tiet (${TR.length+1} trang).pdf`),pdf('tg',tong,'In A5 - Tong quan (3 trang).pdf'),png('p1',T.W('x',T.t1),'1 - Cai app.png'),png('p2',T.W('x',T.t2),'2 - Huong dan Ban quan ly.png'),png('p3',T.W('x',T.t4),'3 - Bat thong bao.png')]);
if(process.argv[3]==='--xem'){const n=TR.length+1;for(let k=0;k*8<n;k++){const t=await mo('x'+k,chitiet.replace('<body>',`<body><style>body{display:grid;grid-template-columns:repeat(4,559px);gap:8px;background:#777}section{background:#fff}section:nth-of-type(-n+${k*8}),section:nth-of-type(n+${k*8+9}){display:none}</style>`),2260,1600,1);const r=await t.g('Page.captureScreenshot',{format:'png'});fs.writeFileSync(path.join(O,`xem${k}.png`),Buffer.from(r.data,'base64'));}}
}catch(e){console.error('LOI',e.stack);process.exitCode=1;}finally{c.kill();await new Promise(r=>setTimeout(r,800));fs.rmSync(W,{recursive:true,force:true,maxRetries:5,retryDelay:300});process.exit(process.exitCode||0);}})();
