-- users whose names are spoken in the voice test clips (local stack only)
insert into public.users (username, display_name, passcode_hash, role)
select u, d, extensions.crypt('uitest-pass', extensions.gen_salt('bf')), r from (values
  ('zz_ui_vadmin','ZZ Voice Admin','admin'), ('zz_ui_vroot','ZZ Voice Root','super_admin'), ('zz_ui_vplayer','ZZ Voice Player','player'),
  ('zz_ui_va','Anish','player'), ('zz_ui_vb','Naveen','player'), ('zz_ui_vc','Shreyas','player'), ('zz_ui_vd','Yeshwanth','player')) v(u,d,r);
