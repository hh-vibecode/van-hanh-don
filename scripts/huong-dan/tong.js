// Tờ tổng quan A5 (3 trang: cài app · Ban quản lý · bật thông báo). Hình vẽ minh hoạ, không phải ảnh chụp. Không chứa tên / tài khoản nhân sự. Monsieur Claude 28/12/2026
const fs=require('fs'),ic='data:image/png;base64,'+fs.readFileSync(require('path').join(__dirname,'../../icon-hop-192.png')).toString('base64');
const LINK='hh-vibecode.github.io/van-hanh-don';
const share=(c='#1d5fd6',s=22)=>`<svg width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 15V3M8 7l4-4 4 4M7 11H5v10h14V11h-2"/></svg>`;
const cong=`<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#111827" stroke-width="2"><rect x="3" y="3" width="18" height="18" rx="4"/><path d="M12 8v8M8 12h8"/></svg>`;
const xam=n=>Array.from({length:n},(_,i)=>`<i class="x" style="width:${[92,70,84,60,78][i%5]}%"></i>`).join('');
const dt=(than,cls='')=>`<div class="dt ${cls}"><div class="mh">${than}</div></div>`;
const buoc=(n,chu,hinh)=>`<div class="b"><div class="so"><b>${n}</b><span>${chu}</span></div>${hinh}</div>`;
const dau=t=>`<div class="dau"><img src="${ic}"><div><small>APP VẬN HÀNH ĐƠN</small><h1>${t}</h1></div></div>`;
const bar=`<div class="cb"><span>Đưa app ra màn hình chính</span><em class="bam">Cài app</em></div>`;
const top_=`<div class="tt">Quản lý đơn hàng</div>`;
const AD=[dt(`${top_}${bar}<div class="nd">${xam(5)}</div>`),
 dt(`<div class="mo2"></div><div class="hopc"><div class="ap" style="margin:0 0 10px"><img src="${ic}"><span>Cài đặt ứng dụng</span></div><div style="text-align:right"><span style="color:#6b7280;margin-right:12px">Huỷ</span><em class="vong nho">Cài đặt</em></div></div>`),
 dt(`<div class="chr"><span>${LINK.slice(0,14)}…</span><em class="vong nho">⋮</em></div><div class="tam tren"><p>Thẻ mới</p><p>Dấu trang</p><p class="bam2">Thêm vào màn hình chính</p><p>Cài đặt</p></div>`)];   // 3 hình Android, dùng chung cho tờ in và ảnh trong app
const t1=`<section>${dau('Cài app lên điện thoại')}
<div class="mo1"><b>Trước tiên</b> mở link và đăng nhập<span class="lk">${LINK}</span></div>
<h2><u style="background:#111827">iPhone</u> mở bằng Safari</h2><div class="hang">
${buoc(1,'Bấm nút Chia sẻ',dt(`${top_}<div class="nd">${xam(5)}</div><div class="day sf"><s>‹</s><s>›</s><em class="vong">${share()}</em><s>▢</s><s>⋯</s></div>`))}
${buoc(2,'Chọn Thêm vào MH chính',dt(`<div class="mo2"></div><div class="tam"><p>Sao chép</p><p>Thêm dấu trang</p><p class="bam2">Thêm vào MH chính ${cong}</p><p>Tìm trong trang</p></div>`))}
${buoc(3,'Bấm Thêm',dt(`<div class="ios"><span>Huỷ</span><b>MH chính</b><em class="vong nho">Thêm</em></div><div class="ap"><img src="${ic}"><span>Vận hành đơn</span></div><div class="nd">${xam(2)}</div>`))}
</div><div class="nho1">Không thấy nút Chia sẻ thì bấm ⋯ trước.</div>
<h2><u style="background:#15803d">Android</u> mở bằng Chrome, chọn 1 trong 2 cách</h2><div class="hang bon hc">
<div class="ck">Cách 1: bấm nút trong app</div><div class="ck">Cách 2: dùng menu Chrome</div>
${buoc(1,'Bấm Cài app',AD[0])}${buoc(2,'Bấm Cài đặt',AD[1])}${buoc(1,'Bấm ⋮, chọn dòng khung đỏ',AD[2])}${buoc(2,'Bấm Cài đặt',AD[1])}
</div>
<div class="xong"><img src="${ic}"><span><b>Xong!</b> Từ lần sau bấm biểu tượng này để mở app. Đăng nhập lại 1 lần, app hỏi bật thông báo thì bấm Bật.</span></div></section>`;
const KD=['Kinh doanh','#b45309','#fef3c7'],KH=['Kho','#1d4ed8','#dbeafe'],KT=['Kế toán','#15803d','#dcfce7'];
const B=[['01','Yêu cầu xuất',KD,'Đưa đơn vào app'],['02','Tiếp nhận',KH,'Chọn người đóng'],['03','Điều chuyển',KH,'Chỉ khi thiếu hàng'],['04','Đã điều chuyển',KH,'Kho, Kế toán báo'],['05','Đóng hàng',KH,'Chụp ảnh, quay video'],['06','Đặt vận chuyển',KT,'QL kho, Kế toán đặt'],['07','Bàn giao VC',KH,'Giao xe, chụp ảnh'],['08','Khách nhận đủ',KD,'Xác nhận với khách']];
const nut=(s,t)=>`<div class="nb"><svg viewBox="0 0 24 24">${s}</svg><b>${t[0]}</b><span>${t[1]}</span></div>`;
const t2=`<section>${dau('Hướng dẫn cho Ban quản lý')}
<h2>Một đơn đi qua 8 bước</h2><div class="chu">${[KD,KH,KT].map(k=>`<span><i style="background:${k[1]}"></i>${k[0]}</span>`).join('')}</div>
<div class="tam8">${B.map(([n,t,k,m])=>`<div style="background:${k[2]};border-color:${k[1]}"><b style="color:${k[1]}">${n}</b><strong>${t}</strong><span>${m}</span></div>`).join('')}</div>
<h2>Quản lý làm 4 việc mỗi ngày</h2><div class="hang bon">
${buoc(1,'Bấm Cần chú ý',dt(`${top_}<div class="oo"><div>02 Tiếp nhận<b>4</b></div><div>05 Đóng hàng<b>6</b></div><div>07 Bàn giao<b>3</b></div><div class="do vong4">Cần chú ý<b>2</b></div></div>`))}
${buoc(2,'Mở đơn, xem tắc ở đâu',dt(`<div class="tt">DH00xxxx</div><div class="cot"><p class="ok">✓ 01 Yêu cầu xuất</p><p class="ok">✓ 02 Tiếp nhận</p><p class="dg">● 05 Đóng hàng</p><p>○ 06 Đặt vận chuyển</p><p>○ 07 Bàn giao VC</p><p>○ 08 Khách nhận đủ</p></div>`))}
${buoc(3,'Bấm Phân công',dt(`<div class="tt">DH00xxxx</div><div class="viec"><span>Việc tiếp theo</span><b>Đóng hàng</b><span>Phụ trách: chưa có</span><em class="bam vong4">Phân công</em></div><div class="nd">${xam(3)}</div>`))}
${buoc(4,'Cuối ngày bấm Chốt ca',dt(`<div class="tt">Báo cáo cuối ngày</div><div class="nd">${xam(3)}</div><div class="cuoi"><em class="trg">Chốt ca</em><em class="bam">Sao chép gửi Zalo</em></div>`))}
</div>
<h2>Các nút dưới màn hình điện thoại</h2><div class="nbs">
${nut('<path d="M5 4h14v16H5zM8 9h8M8 13h8"/>',['Đơn hàng','Tất cả đơn'])}${nut('<path d="M2 6h12v10H2zM14 10h4l4 3v3h-8z"/><circle cx="7" cy="18" r="2"/><circle cx="17" cy="18" r="2"/>',['Vận đơn','Hàng đang ở đâu'])}${nut('<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',['Giao vận','Lịch giao nội bộ'])}${nut('<path d="M4 5h16v15H4zM4 10h16M8 3v4M16 3v4"/>',['Lịch','Lịch chạy đơn'])}${nut('<circle cx="12" cy="8" r="4"/><path d="M4 21c0-5 4-7 8-7s8 2 8 7"/>',['Tên mình','Báo cáo, mật khẩu'])}</div>
<div class="luu"><b>Cần nhớ</b><span>Đóng hàng và giao xe nhớ chụp ảnh hoặc quay video.</span><span>Mở báo cáo: bấm tên mình ở góc phải dưới. Máy tính: ở menu trái.</span><span>Khách nhận thiếu, hỏng: bấm “Lưu, giữ đơn mở”, chưa chốt bước 08.</span><span>Xem ai chưa bật thông báo: bấm chuông, chọn Ai đã bật.</span><span>Quên mật khẩu: báo Quản trị đặt lại.</span></div></section>`;
const tbao=(td,nd,k='')=>`<div class="tbk ${k}"><img src="${ic}"><div><b>${td}</b><span>${nd}</span></div></div>`;
const chuong='<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"><path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.6 2H4.4z"/><path d="M10 20.6a2.1 2.1 0 0 0 4 0"/></svg>';
const kho=(...x)=>`<div class="khoa"><small>Thứ Hai, 28 tháng 12</small><strong>14:05</strong>${x.join('')}</div>`;
const t4=`<section>${dau('Bật thông báo trên điện thoại')}
<div class="mo1"><b>iPhone</b> phải cài app trước, rồi mở từ biểu tượng ngoài màn hình chính</div>
<h2>Bật 1 lần</h2><div class="hang">
${buoc(1,'Mở app, đăng nhập, bấm Bật',dt(`<div class="mo2"></div><div class="hopc"><b style="font-size:16px">Bật thông báo?</b><p style="margin:6px 0 11px;line-height:1.35">Báo ngay khi có việc giao cho mình.</p><em class="bam vong4" style="display:block">Bật</em><em class="trg" style="display:block;margin-top:9px;border:1px solid #d1d5db">Để sau</em></div>`,'thap'))}
${buoc(2,'Máy hỏi thì bấm Cho phép',dt(`<div class="mo2"></div><div class="hopc" style="text-align:center"><b style="font-size:15px;line-height:1.3;display:block">Vận hành đơn muốn gửi thông báo</b><div class="cp"><span>Không</span><em class="vong4">Cho phép</em></div></div>`,'thap'))}
${buoc(3,'Có việc máy báo, bấm để mở đơn',dt(kho(tbao('Bạn được giao: Đóng hàng','DH00xxxx · Hạn 15:30','vong4')),'thap'))}
</div>
<h2>Thử máy mình</h2><div class="hang">
${buoc(1,'Bấm chuông',dt(`<div class="tt" style="display:flex;justify-content:space-between;align-items:center">Đơn hàng<em class="ch vong4">${chuong}</em></div><div class="nd">${xam(4)}</div>`,'lun'))}
${buoc(2,'Bấm Gửi thử',dt(`${top_}<div class="cb"><span>Máy này đang nhận thông báo</span><em class="trg vong4" style="white-space:nowrap;font-size:13px">Gửi thử</em></div><div class="nd">${xam(2)}</div>`,'lun'))}
${buoc(3,'Khoá màn hình, đợi vài giây',dt(kho(tbao('Thử thông báo','Máy này nhận được thông báo')),'lun'))}
</div>
<div class="luu"><b>App báo khi nào</b><span><em>Bạn được giao:</em> có người phân công việc cho mình.</span><span><em>Việc mới:</em> bước trước làm xong, tới lượt mình.</span><span><em>Sắp đến hạn:</em> báo trước 30 phút, việc gấp 7 đến 10 phút.</span><span><em>Quá hạn, Cần xử lý:</em> việc bị trễ hoặc đơn có sự cố.</span></div>
<div class="nho1">Lỡ bấm Không: vào Cài đặt điện thoại, Thông báo, Vận hành đơn, bật lên.</div></section>`;
const css=`.ck{grid-column:span 2;font-weight:700;font-size:17px;color:#15803d;border-bottom:2px solid #15803d;padding-bottom:4px}.hang.hc .dt{height:236px}.hc .chr span{white-space:nowrap;font-size:11.5px;padding:4px 7px}.hc .hopc{top:50px}.hc .hopc .ap{padding:4px 0;gap:8px}.hc .hopc .ap img{width:36px}.dt.thap{height:262px}.dt.lun{height:196px}.luu em{font-weight:700}.khoa{position:absolute;inset:0;background:linear-gradient(170deg,#23406e,#0f1a30);color:#fff;text-align:center;padding:16px 8px}.khoa small{font-size:13px;opacity:.85}.khoa strong{display:block;font-size:38px;line-height:1.1;margin-bottom:12px;font-weight:600}.tbk{display:flex;gap:9px;align-items:center;background:#fffffff2;color:#111827;border-radius:13px;padding:9px;text-align:left;margin-top:8px}.tbk img{width:32px;border-radius:8px}.tbk b{display:block;font-size:13px;line-height:1.25}.tbk span{font-size:12px;color:#4b5563;line-height:1.25;display:block}.cp{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin-top:14px;align-items:center;color:#6b7280}.cp em{color:#1d5fd6;font-weight:700;border-radius:8px;padding:6px 2px}.ch{border-radius:9px;padding:3px 5px;display:grid}@page{size:148mm 210mm;margin:0}*{box-sizing:border-box;margin:0}body{font-family:"Segoe UI",sans-serif;color:#111827;-webkit-print-color-adjust:exact;background:#fff}
section{zoom:var(--z,.704);width:794px;height:1122px;padding:30px 36px;overflow:hidden;page-break-after:always;position:relative}section:last-child{page-break-after:auto}
em,i,u,s{font-style:normal;text-decoration:none}.dau{display:flex;gap:16px;align-items:center;background:#111c33;color:#fff;border-radius:16px;padding:14px 20px}.dau img{width:56px;border-radius:13px}.dau small{letter-spacing:1.5px;opacity:.75;font-weight:600}h1{font-size:30px;line-height:1.15}
h2{font-size:21px;margin:22px 0 12px}h2 u{color:#fff;border-radius:8px;padding:2px 12px;margin-right:4px}
.mo1{margin-top:12px;font-size:17px;background:#eef4ff;border-radius:12px;padding:11px 16px}.lk{float:right;color:#1d5fd6;font-weight:700}
.hang{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:18px}.bon{grid-template-columns:repeat(4,minmax(0,1fr));gap:12px}.so{display:flex;gap:9px;align-items:center;margin-bottom:9px;font-weight:700;font-size:16px;line-height:1.2;min-height:40px}.so b{flex:none;width:32px;height:32px;border-radius:50%;background:#1d5fd6;color:#fff;display:grid;place-items:center;font-size:17px}.bon .so{font-size:15px}
.dt{border:6px solid #1f2937;border-radius:26px;height:285px;background:#1f2937}.mh{background:#f3f5f9;height:100%;border-radius:19px;overflow:hidden;position:relative;font-size:14.5px}.bon .dt{height:262px}.bon .mh{font-size:13.5px}
.tt{background:#111c33;color:#fff;padding:11px 12px;font-weight:700}.nd{padding:12px}.x{display:block;height:10px;background:#d8dee9;border-radius:5px;margin-bottom:11px}
.day{position:absolute;bottom:0;left:0;right:0;height:52px;background:#fff;border-top:1px solid #d1d5db;display:flex;justify-content:space-around;align-items:center;color:#9ca3af;font-size:20px}.vong{border:3px solid #e11d48;border-radius:50%;width:42px;height:42px;display:grid;place-items:center;background:#fff}.vong.nho{display:inline-grid;width:auto;height:auto;min-width:32px;border-radius:9px;padding:3px 9px;color:#1d5fd6;font-weight:700}
.mo2{position:absolute;inset:0;background:#9aa3b2}.tam{position:absolute;left:8px;right:8px;bottom:8px;background:#fff;border-radius:14px}.tam p{padding:11px 11px;border-bottom:1px solid #e5e7eb;color:#6b7280;display:flex;justify-content:space-between;align-items:center}.tam p:last-child{border:0}.tam .bam2{color:#111827;font-weight:700;outline:3px solid #e11d48;border-radius:9px}.tam.tren{bottom:auto;top:46px;left:14px;box-shadow:0 3px 12px #0003}
.ios,.chr{display:flex;justify-content:space-between;align-items:center;background:#fff;padding:9px 11px;border-bottom:1px solid #e5e7eb}.ios span{color:#1d5fd6}.chr span{background:#eef0f4;border-radius:12px;padding:4px 10px;color:#6b7280}
.ap{display:flex;align-items:center;gap:10px;background:#fff;margin:14px 10px;border-radius:12px;padding:10px;font-weight:700}.ap img{width:42px;border-radius:10px}.hopc{position:absolute;left:10px;right:10px;top:62px;background:#fff;border-radius:16px;padding:12px}
.cb{display:flex;align-items:center;gap:6px;background:#fff;margin:9px;border-radius:10px;padding:9px 8px;font-size:12.5px;line-height:1.25}.bam{background:#1d5fd6;color:#fff;border-radius:8px;padding:7px 10px;font-weight:700;white-space:nowrap;text-align:center}.cb .bam{outline:3px solid #e11d48}
.nho1{margin-top:9px;color:#4b5563;font-size:16px}.xong{position:absolute;left:36px;right:36px;bottom:32px;display:flex;gap:14px;align-items:center;background:#dcfce7;border-radius:12px;padding:11px 16px;font-size:16px}.xong img{width:40px;border-radius:10px}
.chu{float:right;margin-top:-38px;display:flex;gap:16px;font-size:16px;font-weight:600}.chu i{display:inline-block;width:12px;height:12px;border-radius:3px;margin-right:6px}
.tam8{display:grid;grid-template-columns:repeat(4,1fr);gap:11px}.tam8 div{border-left:5px solid;border-radius:10px;padding:9px 11px}.tam8 b{font-size:21px;display:block;line-height:1.1}.tam8 strong{display:block;font-size:16px}.tam8 span{font-size:15px;color:#374151}
.oo{display:grid;gap:9px;padding:11px 9px 0}.oo div{background:#fff;border-radius:8px;padding:8px;font-size:13px;white-space:nowrap;display:flex;justify-content:space-between}.oo b{font-size:14px}.oo .do{background:#fee2e2;color:#b91c1c}.vong4{outline:3px solid #e11d48}
.cot{padding:10px}.cot p{padding:5px 6px;color:#6b7280}.cot .ok{color:#15803d}.cot .dg{background:#ffedd5;color:#c2410c;font-weight:700;border-radius:7px;outline:3px solid #e11d48}
.viec{background:#fff;margin:10px;border-radius:10px;padding:10px;display:grid;gap:5px}.viec b{font-size:15px}.viec span{color:#6b7280;font-size:13px}.viec .bam{margin-top:4px}.cuoi{position:absolute;left:10px;right:10px;bottom:12px;display:grid;gap:9px}.cuoi em{outline:3px solid #e11d48}.trg{background:#fff;border-radius:8px;padding:7px;text-align:center;font-weight:700}
.nbs{display:grid;grid-template-columns:repeat(5,1fr);border:1px solid #d1d5db;border-radius:14px;padding:11px 4px}.nb{text-align:center}.nb svg{width:28px;fill:none;stroke:#1d5fd6;stroke-width:2;display:block;margin:0 auto 3px}.nb b{display:block;font-size:17px}.nb span{font-size:15px;color:#4b5563}
.luu{margin-top:13px;background:#fff7e0;border-radius:12px;padding:11px 16px;font-size:16.5px;line-height:1.55}.luu b,.luu span{display:block}.luu span:before{content:"• "}
table{width:100%;border-collapse:collapse;margin-top:10px;font-size:15.5px;line-height:1.25}th{text-align:left;font-size:15px;color:#4b5563;padding:5px 10px}td{padding:3.5px 8px;border-bottom:1px solid #e5e7eb}.nh td{color:#fff;font-weight:700;padding:3px 10px;border:0}.g{text-align:center;color:#6b7280;width:44px}.nk{font-weight:700;color:#1d5fd6;font-size:16px}
.q{display:grid;grid-template-columns:repeat(5,1fr);gap:8px;margin-top:12px}.q div{background:#f3f5f9;border-radius:10px;padding:8px 9px;font-size:14.5px;line-height:1.3}.q b{display:block;font-size:16px}`;
const W=(t,b)=>`<!DOCTYPE html><html lang="vi"><meta charset="utf-8"><title>${t}</title><style>${css}</style><body>${b}</body></html>`;
module.exports={t1,t2,t4,W,css,hinhAd:`<section><div class="hang">${AD.map((x,i)=>buoc(i+1,'x',x)).join('')}</div></section>`};
