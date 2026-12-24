-- temporary users for the browser tests, passcode "uitest-pass" (local stack only)
insert into public.users (username, display_name, passcode_hash, role)
select u, d, extensions.crypt('uitest-pass', extensions.gen_salt('bf')), r from (values
  ('zz_ui_admin', 'ZZ Admin', 'admin'),
  ('zz_ui_root',  'ZZ Root',  'super_admin'),
  ('zz_ui_p1', 'ZZ One',   'player'),
  ('zz_ui_p2', 'ZZ Two',   'player'),
  ('zz_ui_p3', 'ZZ Three', 'player'),
  ('zz_ui_p4', 'ZZ Four',  'player'),
  ('zz_ui_p5', 'ZZ Five',  'player')) v(u, d, r);
