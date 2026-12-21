-- App Vận hành đơn — Xoá phiếu đơn (anh 21/12/2026: "cho nút xóa phiếu cho chính người tạo vs acc admin nhé"). Monsieur Claude.
-- Ai xoá được: tài khoản Quản trị (vai qt) HOẶC chính tài khoản đã đề xuất phiếu (nguoi_id của dòng nhật ký đầu tiên = 'tk:<nick>').
--   Vào bằng mã chung thì KHÔNG xoá được (mã chung không phân biệt được ai là người tạo). Đơn MẪU không xoá ở đây.
-- Xoá = chép nguyên phiếu (vh_don + nhật ký vh_buoc + danh sách ảnh/video vh_tep) vào vh_don_xoa rồi mới xoá 3 bảng → khôi phục được.
--   File ảnh / video trong bucket vh-don GIỮ NGUYÊN (không xoá) để khôi phục được; vận đơn (vh_vd) giữ nguyên, đề xuất lại mã đơn thì tự nối lại.
--   KHÔNG đụng gì trên Kiot.
-- Khôi phục (quản trị chạy SQL): xem cuối file.

create table if not exists public.vh_don_xoa (
  id bigint generated always as identity primary key,
  ma_dh text not null,
  du_lieu jsonb not null,          -- {don, buoc[], tep[]}
  ly_do text,
  xoa_boi text,
  xoa_id text,
  xoa_luc timestamptz not null default now()
);
alter table public.vh_don_xoa enable row level security;
revoke all on public.vh_don_xoa from anon, authenticated;

create or replace function public.vh_xoa_don(p_ma text, p_ma_dh text, p_ly_do text default '') returns jsonb
language plpgsql security definer set search_path = public as $function$
declare v text := vh__vai(p_ma); toi text := nullif(current_setting('vh.id', true), ''); d vh_don; tao text;
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  if v not in ('kho', 'nv') then return jsonb_build_object('loi', 'Không có quyền xoá'); end if;
  select * into d from vh_don where ma_dh = upper(trim(coalesce(p_ma_dh, ''))) for update;
  if d.ma_dh is null then return jsonb_build_object('loi', 'Không thấy phiếu'); end if;
  if d.mau then return jsonb_build_object('loi', 'Đơn mẫu không xoá ở đây'); end if;
  select b.nguoi_id into tao from vh_buoc b where b.ma_dh = d.ma_dh order by b.luc, b.id limit 1;
  -- coalesce: mã chung có toi = null → biểu thức ra NULL, "if not NULL" KHÔNG chặn → phải ép về false.
  if not coalesce(vh__qt() or (toi like 'tk:%' and toi is not distinct from tao), false) then
    return jsonb_build_object('loi', 'Chỉ người tạo phiếu (đăng nhập bằng tài khoản) hoặc Quản trị mới xoá được');
  end if;
  insert into vh_don_xoa (ma_dh, du_lieu, ly_do, xoa_boi, xoa_id)
  values (d.ma_dh, jsonb_build_object('don', to_jsonb(d),
            'buoc', coalesce((select jsonb_agg(to_jsonb(b) order by b.luc, b.id) from vh_buoc b where b.ma_dh = d.ma_dh), '[]'),
            'tep', coalesce((select jsonb_agg(to_jsonb(t) order by t.luc, t.id) from vh_tep t where t.ma_dh = d.ma_dh), '[]')),
          left(nullif(trim(p_ly_do), ''), 300), vh__ten(), toi);
  delete from vh_tep where ma_dh = d.ma_dh;
  delete from vh_buoc where ma_dh = d.ma_dh;
  delete from vh_don where ma_dh = d.ma_dh;
  return jsonb_build_object('ok', true);
end $function$;
revoke all on function public.vh_xoa_don(text, text, text) from public;
grant execute on function public.vh_xoa_don(text, text, text) to anon, authenticated;
notify pgrst, 'reload schema';

-- Khôi phục 1 phiếu (thay <MA>; chỉ khi mã đó chưa được đề xuất lại):
-- with x as (select du_lieu from vh_don_xoa where ma_dh = '<MA>' order by xoa_luc desc limit 1)
-- , a as (insert into vh_don select * from jsonb_populate_record(null::vh_don, (select du_lieu->'don' from x)) returning 1)
-- , b as (insert into vh_buoc select * from jsonb_populate_recordset(null::vh_buoc, (select du_lieu->'buoc' from x)) returning 1)
-- insert into vh_tep select * from jsonb_populate_recordset(null::vh_tep, (select du_lieu->'tep' from x));
