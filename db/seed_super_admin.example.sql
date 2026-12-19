-- Copy to db/seed_super_admin.local.sql (gitignored), fill in the two values, then run:
--   supabase db query --remote -f db/seed_super_admin.local.sql
do $$
declare
  v_username text := 'CHANGE_ME';
  v_name     text := 'CHANGE_ME';
  v_passcode text := 'CHANGE_ME';
begin
  if v_username = 'CHANGE_ME' or v_passcode = 'CHANGE_ME' or v_name = 'CHANGE_ME' then
    raise exception 'Edit the placeholders first';
  end if;
  if length(v_passcode) < 6 then
    raise exception 'Passcode must be at least 6 characters';
  end if;
  if exists (select 1 from public.users where role = 'super_admin') then
    raise exception 'A super admin already exists';
  end if;
  insert into public.users (username, display_name, passcode_hash, role)
  values (v_username, v_name, extensions.crypt(v_passcode, extensions.gen_salt('bf')), 'super_admin');
end $$;
