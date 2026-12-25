-- Sample data for the local preview: two sessions running from now for 2 hours (local stack only).
-- Does nothing if the preview's super admin already has a running session, so your own data is kept.
-- four more players to try things with (passcode uitest-pass; removed and re-added by test runs)
insert into public.users (username, display_name, passcode_hash, role)
select u, d, extensions.crypt('uitest-pass', extensions.gen_salt('bf')), 'player'
from (values ('zz_ui_s1', 'Asha'), ('zz_ui_s2', 'Bharat'), ('zz_ui_s3', 'Chitra'), ('zz_ui_s4', 'Dev')) v(u, d)
where exists (select 1 from public.users where username = 'zz_ui_root')
  and not exists (select 1 from public.users x where x.username = v.u);

-- preview logins use a six-digit passcode, like real accounts (test runs reset them to uitest-pass and back)
update public.users set passcode_hash = extensions.crypt('482913', extensions.gen_salt('bf')) where username like 'zz\_ui%';

do $$
declare
  v_me uuid := (select id from public.users where username = 'zz_ui_root');
  v_venue uuid;
  v_court uuid;
  v_session uuid;
  v_match uuid;
  r record;
begin
  if v_me is null then return; end if;
  if exists (select 1 from public.sessions where created_by = v_me and status = 'open' and expires_at > now()) then
    -- keep the sessions as they are; only add the extra players to the big group if they are missing
    for r in select id from public.sessions where created_by = v_me and status = 'open' and expires_at > now() and title in ('Five players', 'Nine players') loop
      with added as (
        insert into public.session_players (session_id, user_id, display_name)
        select r.id, u.id, u.display_name from public.users u
        where u.username like 'zz\_ui\_s_' and not exists (select 1 from public.session_players p where p.session_id = r.id and p.user_id = u.id)
        returning user_id, display_name)
      insert into public.session_presence (session_id, user_id, display_name, start_at, created_by, updated_by)
      select r.id, a.user_id, a.display_name, now(), v_me, v_me from added a;
      update public.sessions set title = 'Nine players' where id = r.id;
    end loop;
    return;
  end if;
  v_venue := public.app_venue_id('Preview Arena', v_me);
  v_court := public.app_court_id(v_venue, 'Court 1', v_me);
  for r in select * from (values
      (array['zz_ui_root', 'zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3'], ''),
      (array['zz_ui_root', 'zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4', 'zz_ui_s1', 'zz_ui_s2', 'zz_ui_s3', 'zz_ui_s4'], 'Nine players')) as t(names, title)
  loop
    insert into public.sessions (title, venue_id, created_by, version, starts_at, ends_at, expires_at)
    values (r.title, v_venue, v_me, 0, now(), now() + interval '2 hours', now() + interval '2 hours 30 minutes')
    returning id into v_session;
    insert into public.session_courts (session_id, court_id) values (v_session, v_court);
    insert into public.session_players (session_id, user_id, display_name)
    select v_session, u.id, u.display_name from public.users u where u.username = any (r.names);
    insert into public.session_presence (session_id, user_id, display_name, start_at, created_by, updated_by)
    select v_session, p.user_id, p.display_name, now(), v_me, v_me from public.session_players p where p.session_id = v_session;
    insert into public.matches (session_id, score_a, score_b, status, created_by, updated_by)
    values (v_session, 21, 17, 'completed', v_me, v_me) returning id into v_match;
    perform public.app_set_match_players(v_match, v_session,
      array(select id from public.users where username in ('zz_ui_root', 'zz_ui_p1')),
      array(select id from public.users where username in ('zz_ui_p2', 'zz_ui_p3')));
    perform public.app_write_version(v_session, 'session_created', v_me, jsonb_build_object('after', jsonb_build_object('title', r.title)));
  end loop;
end $$;
