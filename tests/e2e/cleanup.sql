-- removes the temporary zz_ui_* users and everything they created (local stack)
delete from public.sessions where created_by in (select id from public.users where username like 'zz\_ui\_%') or created_by is null;
delete from public.venues where created_by in (select id from public.users where username like 'zz\_ui\_%') or created_by is null;
delete from public.users where username like 'zz\_ui\_%';
delete from public.login_attempts where username like 'zz\_ui\_%';
delete from public.login_sessions where user_id not in (select id from public.users);
delete from public.voice_log where user_id is null;
delete from public.voice_usage where user_id not in (select id from public.users);
