-- App Vận hành đơn — danh sách nhân sự để CHỌN thay vì gõ tên ở các ô người của phiếu. Monsieur Claude 17/12/2026
-- Anh 16/12: "Chỉ cần chọn nhân sự" · "Ưu tiên nhân sự chỉ cần chọn thay vì viết". Anh 17/12 gửi ảnh "DANH SÁCH NHÂN VIÊN": "Tất cả khối vận hành và kế toán".
-- Nguồn: bảng riêng của app (vh_nhan_su) — bảng nhân sự app kế toán kt_nhan_su đang trống. Quản trị thêm / sửa / ngừng ở menu ☰ → Nhân sự.
-- Tên đọc từ ảnh (độ phân giải thấp), đối chiếu tên Sale trên Kiot (kiot_orders.sold_by_name) + tài khoản app kế toán (kt_nguoi_dung):
--   sửa theo Kiot: "Trịnh Lê Vân Ngọc", "Lê Thị Hòa"; theo app kế toán: "Hoàng Thuý Hằng". Còn lại theo ảnh — sai thì quản trị sửa trên trang.

create table if not exists vh_nhan_su (
  id         serial primary key,
  ma         text unique,                 -- mã nhân viên THTxx
  ten        text not null,
  don_vi     text,                        -- Kho Shidai · Hiền Thủy · Chánh Tâm · BP Sales · Phòng Kế toán …
  chuc_danh  text,
  khoi       text,                        -- Vận hành · Kế toán
  dang_lam   boolean not null default true,
  thu_tu     int not null default 100,
  sua_luc    timestamptz not null default now(),
  sua_boi    text
);
alter table vh_nhan_su enable row level security;
revoke all on vh_nhan_su from anon, authenticated;

insert into vh_nhan_su (ma, ten, don_vi, chuc_danh, khoi, thu_tu, sua_boi) values
  ('THT25',  'Nguyễn Tân Hảo',            'Kho Shidai',    'Quản lý Kho',              'Vận hành', 10, 'Monsieur Claude (ảnh 17/12)'),
  ('THT139', 'Nguyễn Quang Duy',          'Kho Shidai',    'Giao vận kho',             'Vận hành', 11, 'Monsieur Claude (ảnh 17/12)'),
  ('THT144', 'Nguyễn Thị Thu Trang',      'Kho Shidai',    'Admin kho',                'Vận hành', 12, 'Monsieur Claude (ảnh 17/12)'),
  ('THT175', 'Nguyễn Văn Uân',                'Kho Shidai',    'Nhân viên kho',            'Vận hành', 13, 'Monsieur Claude (ảnh 17/12)'),
  ('THT26',  'Đỗ Xuân Hoàng',             'Hiền Thủy',     'Quản lý Cửa hàng',         'Vận hành', 20, 'Monsieur Claude (ảnh 17/12)'),
  ('THT31',  'Vũ Hoàng Xuân',             'Hiền Thủy',     'Giám sát Cửa hàng',        'Vận hành', 21, 'Monsieur Claude (ảnh 17/12)'),
  ('THT120', 'Lê Thị Hòa',                'Hiền Thủy',     'Nhân viên Bán hàng',       'Vận hành', 22, 'Monsieur Claude (ảnh 17/12)'),
  ('THT140', 'Vũ Mạnh Cường',             'Hiền Thủy',     'Nhân viên giao vận',       'Vận hành', 23, 'Monsieur Claude (ảnh 17/12)'),
  ('THT6',   'Phạm Thị Lệ',               'Chánh Tâm',     'Quản lý Cửa hàng',         'Vận hành', 30, 'Monsieur Claude (ảnh 17/12)'),
  ('THT17',  'Đinh Thị Ngọc Diệp',        'Chánh Tâm',     'Nhân viên Bán hàng',       'Vận hành', 31, 'Monsieur Claude (ảnh 17/12)'),
  ('THT166', 'Trịnh Lê Vân Ngọc',         'Chánh Tâm',     'Nhân viên SO Lẻ',          'Vận hành', 32, 'Monsieur Claude (ảnh 17/12)'),
  ('THT173', 'Nguyễn Trung Khánh Nguyên', 'BP Sales',      'Nhân viên SO Sỉ',          'Vận hành', 40, 'Monsieur Claude (ảnh 17/12)'),
  ('THT172', 'Bùi Thị Kim Oanh',          'BP Sales',      'Chăm sóc khách hàng sỉ',   'Vận hành', 41, 'Monsieur Claude (ảnh 17/12)'),
  ('THT142', 'Nguyễn Thị Vân Anh',        'Phòng Kế toán', 'Kế toán viên',             'Kế toán',  50, 'Monsieur Claude (ảnh 17/12)'),
  ('THT177', 'Hoàng Thuý Hằng',           'Phòng Kế toán', 'Admin kế toán',            'Kế toán',  51, 'Monsieur Claude (ảnh 17/12)'),
  ('THT178', 'Phạm Thị Mến',              'Phòng Kế toán', 'Admin kế toán',            'Kế toán',  52, 'Monsieur Claude (ảnh 17/12)')
on conflict (ma) do nothing;

-- Đọc danh sách (mọi vai đã vào app — để đổ vào ô chọn). p_het = true: cả người đã ngừng (trang quản trị).
create or replace function vh_ns_ds(p_ma text, p_het boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma);
begin
  if v is null or v = 'khoa' then return vh__loi_vai(v, p_ma); end if;
  return jsonb_build_object('vai', v, 'ns', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'ma', ma, 'ten', ten, 'don_vi', don_vi,
      'chuc_danh', chuc_danh, 'khoi', khoi, 'dang_lam', dang_lam) order by thu_tu, ten)
    from vh_nhan_su where dang_lam or (p_het and vh__qt())), '[]'));
end $$;

-- Thêm / sửa / ngừng (chỉ Quản trị). p_id null = thêm mới.
create or replace function vh_ns_luu(p_ma text, p_id int, p_ma_nv text, p_ten text, p_don_vi text, p_chuc_danh text, p_khoi text, p_dang_lam boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v text := vh__vai(p_ma); t text := left(trim(coalesce(p_ten, '')), 60); m text := nullif(upper(left(trim(coalesce(p_ma_nv, '')), 20)), '');
  kq int;
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  if length(t) < 2 then return jsonb_build_object('loi', 'Nhập họ tên'); end if;
  if m is not null and exists (select 1 from vh_nhan_su where ma = m and id is distinct from p_id) then
    return jsonb_build_object('loi', 'Mã ' || m || ' đã có người khác'); end if;
  if p_id is null then
    insert into vh_nhan_su (ma, ten, don_vi, chuc_danh, khoi, dang_lam, thu_tu, sua_boi)
    values (m, t, nullif(left(trim(coalesce(p_don_vi, '')), 60), ''), nullif(left(trim(coalesce(p_chuc_danh, '')), 60), ''),
            nullif(left(trim(coalesce(p_khoi, '')), 30), ''), coalesce(p_dang_lam, true),
            coalesce((select max(thu_tu) + 1 from vh_nhan_su), 100), vh__ten())
    returning id into kq;
  else
    update vh_nhan_su set ma = m, ten = t, don_vi = nullif(left(trim(coalesce(p_don_vi, '')), 60), ''),
      chuc_danh = nullif(left(trim(coalesce(p_chuc_danh, '')), 60), ''), khoi = nullif(left(trim(coalesce(p_khoi, '')), 30), ''),
      dang_lam = coalesce(p_dang_lam, dang_lam), sua_luc = now(), sua_boi = vh__ten()
    where id = p_id returning id into kq;
    if kq is null then return jsonb_build_object('loi', 'Không thấy nhân sự'); end if;
  end if;
  return jsonb_build_object('id', kq);
end $$;

revoke all on function vh_ns_ds(text, boolean) from public, anon, authenticated;
revoke all on function vh_ns_luu(text, int, text, text, text, text, text, boolean) from public, anon, authenticated;
grant execute on function vh_ns_ds(text, boolean) to anon, authenticated;
grant execute on function vh_ns_luu(text, int, text, text, text, text, text, boolean) to anon, authenticated;
notify pgrst, 'reload schema';
