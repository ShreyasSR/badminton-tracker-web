-- Open session creation, overlap warning and Playo links. Rolled back; expect TESTS_PASSED.
create or replace function pg_temp.fails(q text, code text) returns boolean language plpgsql as $$
begin execute q; return false; exception when others then return sqlerrm = code; end $$;
do $$
declare
  hp text := extensions.crypt('passcode1', extensions.gen_salt('bf'));
  p1 uuid; p2 uuid; p3 uuid; t1 text; t2 text; g jsonb; r jsonb; sid uuid; game jsonb; mid uuid;
  ts timestamptz := date_trunc('minute', now()) + interval '1 day';
begin
  insert into public.users (username, display_name, passcode_hash, role) values ('pl_1','PL One',hp,'player'),('pl_2','PL Two',hp,'player'),('pl_3','PL Three',hp,'player');
  select id into p1 from public.users where username='pl_1'; select id into p2 from public.users where username='pl_2'; select id into p3 from public.users where username='pl_3';
  t1 := public.login('pl_1','passcode1')->>'token'; t2 := public.login('pl_2','passcode1')->>'token';

  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts, ts + interval '2 hours', 'PL Arena', 'Court 9');
  sid := (g->'session'->>'id')::uuid;
  assert (g->'session'->>'is_upcoming')::boolean, 'a player can schedule';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L)', t1, 'x', array[p1,p2]::uuid[], now() - interval '1 day'), 'forbidden'), 'no past sessions for players';
  assert pg_temp.fails(format('select public.delete_session(%L,%L)', t1, sid), 'forbidden'), 'players cannot delete';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,%s)', t2, sid, 'x', g->'session'->>'version'), 'forbidden'), 'another player cannot edit';
  g := public.update_session(t1, sid, 'Mine', (g->'session'->>'version')::int);

  assert jsonb_array_length(public.find_overlaps(t2, 'pl arena', 'court 9', ts + interval '1 hour', ts + interval '3 hours')) = 1, 'overlap found';
  assert jsonb_array_length(public.find_overlaps(t2, 'PL Arena', '', ts, ts + interval '1 hour')) = 1, 'no court given: still warns';
  assert public.find_overlaps(t2, 'PL Arena', 'Court 8', ts, ts + interval '1 hour') = '[]'::jsonb, 'other court';
  assert public.find_overlaps(t2, 'PL Arena', 'Court 9', ts + interval '2 hours', ts + interval '3 hours') = '[]'::jsonb, 'back to back is no overlap';

  game := jsonb_build_object('id', 'aaaaaaaa-0000', 'venue', jsonb_build_object('id','bbbbbbbb-0000','name','PL Arena','location','12.5,77.5'),
    'courts', jsonb_build_array(jsonb_build_object('id','99','name','Court 9','type','Wooden')),
    'players', jsonb_build_array(jsonb_build_object('id','1111-a','name','One'), jsonb_build_object('id','3333-c','name','Three'), jsonb_build_object('id','2222-b','name','Two')));
  r := public.playo_resolve(t1, game);
  assert r->>'our_venue' = 'PL Arena' and r->'courts'->0->>'our_name' = 'Court 9' and r->>'existing' is null and r->'players'->0->>'user_id' is null, 'nothing linked yet: ' || r::text;
  assert pg_temp.fails(format('select public.save_playo(%L,%L,%L)', t2, sid, game), 'forbidden'), 'only the owner links';
  assert pg_temp.fails(format('select public.save_playo(%L,%L,%L)', t1, sid, game), 'playo_unread'), 'the server must have read the game';
  assert not has_function_privilege('anon', 'public.playo_record(text,jsonb)', 'execute'), 'only the function records reads';
  perform public.playo_record(t1, game); perform public.playo_record(t2, game);
  assert pg_temp.fails(format('select public.save_playo(%L,%L,%L)', t1, sid, game), 'playo_not_in_game'), 'must say who you are';
  perform public.save_playo(t1, sid, game, jsonb_build_array(jsonb_build_object('playo','1111-a','user_id',p1), jsonb_build_object('playo','3333-c','user_id',p3)));
  assert (select external_ids->>'playo' = '1111-a' from public.users where id = p1), 'player linked';
  assert (select not external_ids ? 'playo' from public.users where id = p3), 'someone not in the session is not linked';
  assert (select external_ids->>'playo' = 'bbbbbbbb-0000' and location = '12.5,77.5' from public.venues where name = 'PL Arena'), 'venue linked';
  assert (select c.external_ids->>'playo' = '99' and t.name = 'Wooden' from public.courts c join public.court_types t on t.id = c.court_type_id where c.name = 'Court 9'), 'court linked';
  perform public.save_playo(t1, sid, game, jsonb_build_array(jsonb_build_object('playo','9999-z','user_id',p1)));
  assert (select external_ids->>'playo' = '1111-a' from public.users where id = p1), 'an existing link is never replaced';
  r := public.playo_resolve(t2, game);
  assert (r->>'existing')::uuid = sid and (r->'players'->0->>'user_id')::uuid = p1, 'known next time';
  assert (public.get_session(sid, t1)->'session'->>'playo')::boolean and not (public.get_session(sid, null)->'session') ? 'playo', 'flag only for logged in';

  -- refresh: p1 left on Playo and has no matches; p2 was added by hand and is untouched
  r := public.playo_resolve(t1, jsonb_set(game, '{players}', jsonb_build_array(jsonb_build_object('id','3333-c','name','Three'))), sid);
  assert jsonb_array_length(r->'left') = 1 and (r->'left'->0->>'user_id')::uuid = p1 and not (r->'left'->0->>'played')::boolean and jsonb_array_length(r->'current') = 2, 'left: ' || r::text;
  assert pg_temp.fails(format('select public.playo_resolve(%L, null, %L)', t2, sid), 'forbidden'), 'others cannot refresh';
  assert public.playo_resolve(t1, null, sid)->>'game' = 'aaaaaaaa-0000', 'stored game';
  -- confirm, reject and unlink ----------------------------------------------------------------
  assert (public.whoami(t1)->'playo'->>'confirmed')::boolean, 'linking yourself needs no confirmation';
  perform public.save_playo(t1, sid, game, jsonb_build_array(jsonb_build_object('playo','2222-b','user_id',p2)));
  assert not (public.whoami(t2)->'playo'->>'confirmed')::boolean, 'a link made by someone else waits for its owner';
  assert (public.answer_link(t2, 'playo', true)->'playo'->>'confirmed')::boolean, 'accepted';
  assert public.answer_link(t2, 'playo', false)->>'playo' is null, 'removed';
  perform public.save_playo(t1, sid, game, jsonb_build_array(jsonb_build_object('playo','2222-b','user_id',p2)));
  assert (select not external_ids ? 'playo' from public.users where id = p2), 'a rejected link is not made again by others';
  r := public.playo_resolve(t1, jsonb_set(game, '{players}', jsonb_build_array(jsonb_build_object('id','2222-b','name','Two'))));
  assert r->'players'->0->'rejected_by' ? p2::text, 'the import knows who said no';
  g := public.create_session(t2, 'Own', array[p1,p2]::uuid[]);
  perform public.playo_record(t2, jsonb_set(game, '{id}', '"dddd"'));
  perform public.save_playo(t2, (g->'session'->>'id')::uuid, jsonb_set(game, '{id}', '"dddd"'), jsonb_build_array(jsonb_build_object('playo','2222-b','user_id',p2)));
  assert (public.whoami(t2)->'playo'->>'confirmed')::boolean, 'the owner can link it again';
  assert pg_temp.fails(format('select public.unlink_user_link(%L,%L,%L)', t1, p2, 'playo'), 'forbidden'), 'only the super admin unlinks others';
  insert into public.users (username, display_name, passcode_hash, role) values ('pl_sa','PL Root',hp,'super_admin');
  assert public.unlink_user_link(public.login('pl_sa','passcode1')->>'token', p2, 'playo')->>'playo' is null, 'super admin unlinks';
  -- several courts; the venue and the booked courts of a linked session are fixed -------------
  g := public.get_session(sid, t1);
  assert (g->'session'->'courts'->0->>'locked')::boolean, 'booked court is fixed';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,%s,null,%L)', t1, sid, 'Mine', g->'session'->>'version', 'Elsewhere'), 'venue_locked'), 'venue fixed';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,%s,p_courts=>%L::jsonb)', t1, sid, 'Mine', g->'session'->>'version', '[]'), 'court_locked'), 'court fixed';
  g := public.update_session(t1, sid, 'Mine', (g->'session'->>'version')::int, p_courts => '[{"name":"Court 9","type":"Wooden"},{"name":"Court 10"},{"name":"court 10"}]');
  assert jsonb_array_length(g->'session'->'courts') = 2 and not (g->'session'->'courts'->1->>'locked')::boolean, 'a court is added, once';
  g := public.update_session(t1, sid, 'Mine', (g->'session'->>'version')::int, p_courts => '[{"name":"Court 9","type":"Wooden"}]');
  assert jsonb_array_length(g->'session'->'courts') = 1, 'an added court can go again';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,p_venue=>%L,p_courts=>(select jsonb_agg(jsonb_build_object(%L, %L || n)) from generate_series(1,21) n))', t1, '', array[p1,p2]::uuid[], 'PL Arena', 'name', 'C'), 'invalid_input'), 'at most 20';
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts + interval '3 days', ts + interval '3 days 1 hour', p_venue => 'PL Arena', p_courts => (select jsonb_agg(jsonb_build_object('name', 'C' || n)) from generate_series(1,20) n));
  assert jsonb_array_length(g->'session'->'courts') = 20, 'twenty';
  assert jsonb_array_length(public.find_overlaps(t2, 'PL Arena', 'C20', ts + interval '3 days', ts + interval '3 days 1 hour')) = 1, 'any shared court warns';
  delete from public.courts where name ~ '^C[0-9]|^Court 10';
  -- linking: one game, one session
  assert pg_temp.fails(format('select public.save_playo(%L,%L,%L)', t1, g->'session'->>'id', game), 'invalid_input'), 'game already linked';
  r := public.playo_resolve(t1, jsonb_set(jsonb_set(game, '{id}', '"cccc"'), '{venue}', '{"id":"zz","name":"Other Place"}'), (g->'session'->>'id')::uuid);
  assert (r->>'venue_differs')::boolean and not (r->>'linked')::boolean and jsonb_array_length(r->'members') = 2, 'link check: ' || r::text;
  r := public.playo_resolve(t1, jsonb_set(game, '{id}', '"cccc"'), (g->'session'->>'id')::uuid);
  assert not (r->>'venue_differs')::boolean, 'same venue';

  -- the same court name with another type is another court ------------------------------------
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts, ts + interval '2 hours', 'PL Arena', 'court 9', 'Synthetic');
  assert g->'session'->>'court_type' = 'Synthetic' and (select count(*) from public.courts c join public.venues v on v.id = c.venue_id where v.name = 'PL Arena') = 2, 'two courts 9';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L,%L,%L,%L)', t1, '', array[p1,p2]::uuid[], ts, ts + interval '1 hour', 'PL Arena', 'Court 9'), 'invalid_input'), 'which one?';
  assert jsonb_array_length(public.find_overlaps(t2, 'PL Arena', 'Court 9', ts, ts + interval '1 hour', 'Wooden')) = 1
     and jsonb_array_length(public.find_overlaps(t2, 'PL Arena', 'Court 9', ts, ts + interval '1 hour', 'Synthetic')) = 1
     and jsonb_array_length(public.find_overlaps(t2, 'PL Arena', 'Court 9', ts, ts + interval '1 hour')) = 2, 'warning per type';
  r := public.playo_resolve(t1, jsonb_set(game, '{courts}', '[{"id":"100","name":"Court 9","type":"Synthetic"}]'));
  assert r->'courts'->0->>'our_type' = 'Synthetic', 'matched by type: ' || r::text;
  assert public.playo_resolve(t1, game)->'courts'->0->>'our_type' = 'Wooden', 'matched by id';
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts, ts + interval '1 hour', 'PL Arena', 'Court 3');
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts, ts + interval '1 hour', 'PL Arena', 'Court 3', 'Wooden');
  assert (select count(*) from public.courts where name = 'Court 3') = 1 and g->'session'->>'court_type' = 'Wooden', 'an untyped court takes the type';
  insert into public.users (username, display_name, passcode_hash, role) values ('pl_ad','PL Admin',hp,'admin');
  r := public.list_venues(public.login('pl_ad','passcode1')->>'token');
  assert pg_temp.fails(format('select public.save_court(%L, null, %L, %L)', public.login('pl_ad','passcode1')->>'token',
    (select id from public.venues where name = 'PL Arena'), 'Court 9'), 'invalid_input'), 'no untyped twin of a typed court';
  -- spellings of one court ---------------------------------------------------------------------
  assert (select bool_and(public.app_court_key(x) = '5') from unnest(array['Court 5','court no. 5','C5','5','Wooden Court 5','Court #05','court5']) x), 'one key';
  assert public.app_court_key('Court A') = public.app_court_key('a') and public.app_court_key('Court 15') <> '5', 'other keys';
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts + interval '5 days', ts + interval '5 days 1 hour', p_venue => 'PL Arena', p_courts => '[{"name":"Wooden 5"},{"name":"c5"}]');
  assert jsonb_array_length(g->'session'->'courts') = 1 and g->'session'->'courts'->0->>'name' = 'Court 5', 'merged: ' || (g->'session'->'courts')::text;
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts + interval '6 days', ts + interval '6 days 1 hour', p_venue => 'PL Arena', p_courts => '[{"name":"5","type":"Wooden"}]');
  assert (select count(*) from public.courts where public.app_court_key(name) = '5') = 1, 'still one court';

  -- only people in the game, and the host can move it ------------------------------------------
  declare
    t3 text := public.login('pl_3','passcode1')->>'token';
    hg jsonb := jsonb_build_object('id','hhhh','venue',jsonb_build_object('id','v','name','PL Arena'),'courts','[]'::jsonb,
                  'players', jsonb_build_array(jsonb_build_object('id','1111-a','name','One','host',false), jsonb_build_object('id','7777-h','name','Host','host',true)));
    a uuid; b uuid;
  begin
    a := (public.create_session(t1, 'squat', array[p1,p2]::uuid[])->'session'->>'id')::uuid;
    b := (public.create_session(t3, 'host', array[p1,p3]::uuid[])->'session'->>'id')::uuid;
    perform public.playo_record(t1, hg); perform public.playo_record(t3, hg); perform public.playo_record(t2, jsonb_set(hg, '{id}', '"iiii"'));
    assert pg_temp.fails(format('select public.save_playo(%L,%L,%L)', t2, g->'session'->>'id', hg), 'forbidden'), 'not an organiser';
    perform public.save_playo(t1, a, hg);
    assert pg_temp.fails(format('select public.save_playo(%L,%L,%L,%L,true)', t3, b, hg, '[]'), 'playo_not_in_game'), 'not in the game';
    assert (public.playo_resolve(t3, hg)->>'can_take')::boolean, 'may be the host';
    assert pg_temp.fails(format('select public.save_playo(%L,%L,%L,%L)', t3, b, hg, jsonb_build_array(jsonb_build_object('playo','7777-h','user_id',p3))), 'invalid_input'), 'moving is asked for';
    perform public.save_playo(t3, b, hg, jsonb_build_array(jsonb_build_object('playo','7777-h','user_id',p3)), true);
    assert (select not external_ids ? 'playo' from public.sessions where id = a) and (select external_ids->>'playo' = 'hhhh' from public.sessions where id = b), 'moved to the host';
    assert exists (select 1 from public.session_history where session_id = a and action = 'playo_unlinked'), 'recorded';
    assert not (public.playo_resolve(t1, hg)->>'can_take')::boolean, 'cannot be taken back from the host';
    assert pg_temp.fails(format('select public.save_playo(%L,%L,%L,%L,true)', t1, a, hg, '[]'), 'invalid_input'), 'host keeps it';
  end;

  raise exception 'TESTS_PASSED';
end $$;
