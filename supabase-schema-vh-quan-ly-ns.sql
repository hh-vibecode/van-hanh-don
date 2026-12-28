-- Quản lý nhân sự (anh 28/12/2026): nhân sự + tài khoản + thiết bị nhận thông báo gộp 1 chỗ, CHỈ Quản trị. Chạy sau vh-tk, vh-nhan-su, vh-thong-bao.
create or replace function vh_tk_ds(p_ma text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma);
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  return jsonb_build_object('tk', coalesce((select jsonb_agg(jsonb_build_object('nick', t.nick, 'ten', t.ten, 'vai', t.vai, 'khoa', t.khoa, 'tao_luc', t.tao_luc, 'vao_luc', t.vao_luc, 'tao_boi', t.tao_boi,
      'ds_may', (select jsonb_agg(jsonb_build_object('may', y.may, 'bat', y.tao_luc, 'nhan', y.ok_luc, 'loi', y.loi > 0, 'mota', y.mota, 'mo', y.mo_luc, 'duoi', right(y.endpoint, 10)) order by y.id) from vh_day y where y.nick = t.nick),
      'tt', z.tt, 'tt_nd', z.nd, 'tt_luc', z.luc) order by t.vai, t.nick) from vh_tk t left join vh_day_tt z on z.nick = t.nick), '[]'),
    'ma_chung', (select jsonb_build_object('doi_luc', doi_luc, 'doi_boi', doi_boi) from vh_ma where vai = 'kho'));
end $$;

-- Lưu 1 người: nhân sự và tài khoản trong cùng 1 lần, lỗi 1 phần thì không ghi phần nào. Tên 2 bên luôn khớp (việc giao theo tên).
create or replace function vh_nguoi_luu(p_ma text, p_ten text, p_ns jsonb default null, p_tk jsonb default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v text := vh__vai(p_ma); t text := left(trim(coalesce(p_ten, '')), 40); k jsonb; n text := lower(trim(coalesce(p_tk->>'nick', ''))); i int := (p_ns->>'id')::int;
begin
  if not vh__qt() then return jsonb_build_object('loi', 'Chỉ quản trị'); end if;
  if p_ns is null and p_tk is null then return jsonb_build_object('loi', 'Chưa có gì để lưu'); end if;
  if p_ns is not null and exists (select 1 from vh_nhan_su where lower(ten) = lower(t) and id is distinct from i) then return jsonb_build_object('loi', 'Đã có nhân sự tên ' || t); end if;
  if p_tk is not null and (p_tk->>'moi')::boolean and exists (select 1 from vh_tk where nick = n) then return jsonb_build_object('loi', 'Tên đăng nhập ' || n || ' đã có người dùng'); end if;
  begin
    if p_ns is not null then
      k := vh_ns_luu(p_ma, i, p_ns->>'ma', t, p_ns->>'don_vi', p_ns->>'chuc_danh', p_ns->>'khoi', (p_ns->>'dang_lam')::boolean);
      if k ? 'loi' then raise exception using errcode = 'VH001', message = k->>'loi'; end if;
    end if;
    if p_tk is not null then
      k := vh_tk_luu(p_ma, n, t, p_tk->>'vai', p_tk->>'mk', coalesce((p_tk->>'khoa')::boolean, false));
      if k ? 'loi' then raise exception using errcode = 'VH001', message = k->>'loi'; end if;
    end if;
  exception when sqlstate 'VH001' then return jsonb_build_object('loi', sqlerrm);
  end;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function vh_nguoi_luu(text, text, jsonb, jsonb) from public; grant execute on function vh_nguoi_luu(text, text, jsonb, jsonb) to anon, authenticated;
drop function if exists vh_tb_ai(text);

-- Đổi / đặt lại mật khẩu, khoá tài khoản: mọi máy thôi nhận thông báo (phiên đăng nhập đã xoá thì thông báo cũng phải dừng). Máy của chính người đó vào lại app là tự nối lại.
create or replace function vh__day_go_tg() returns trigger language plpgsql security definer set search_path to 'public' as $$ begin delete from vh_day where nick = new.nick; return null; end $$;
drop trigger if exists vh_day_go on vh_tk;
create trigger vh_day_go after update of mk_hash, khoa on vh_tk for each row when (old.mk_hash is distinct from new.mk_hash or (new.khoa and not old.khoa)) execute function vh__day_go_tg();
revoke all on function vh__day_go_tg() from public, anon, authenticated;
