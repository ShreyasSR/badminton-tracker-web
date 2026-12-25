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
    'court', jsonb_build_object('id','99','name','Court 9','type','Wooden'),
    'players', jsonb_build_array(jsonb_build_object('id','1111-a','name','One'), jsonb_build_object('id','3333-c','name','Three')));
  r := public.playo_resolve(t1, game);
  assert r->>'our_venue' = 'PL Arena' and r->>'our_court' = 'Court 9' and r->>'existing' is null and r->'players'->0->>'user_id' is null, 'nothing linked yet: ' || r::text;
  assert pg_temp.fails(format('select public.save_playo(%L,%L,%L)', t2, sid, game), 'forbidden'), 'only the owner links';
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
  perform public.save_playo(t2, (g->'session'->>'id')::uuid, game, jsonb_build_array(jsonb_build_object('playo','2222-b','user_id',p2)));
  assert (public.whoami(t2)->'playo'->>'confirmed')::boolean, 'the owner can link it again';
  assert pg_temp.fails(format('select public.unlink_user_link(%L,%L,%L)', t1, p2, 'playo'), 'forbidden'), 'only the super admin unlinks others';
  insert into public.users (username, display_name, passcode_hash, role) values ('pl_sa','PL Root',hp,'super_admin');
  assert public.unlink_user_link(public.login('pl_sa','passcode1')->>'token', p2, 'playo')->>'playo' is null, 'super admin unlinks';
  -- the same court name with another type is another court ------------------------------------
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts, ts + interval '2 hours', 'PL Arena', 'court 9', 'Synthetic');
  assert g->'session'->>'court_type' = 'Synthetic' and (select count(*) from public.courts c join public.venues v on v.id = c.venue_id where v.name = 'PL Arena') = 2, 'two courts 9';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L,%L,%L,%L)', t1, '', array[p1,p2]::uuid[], ts, ts + interval '1 hour', 'PL Arena', 'Court 9'), 'invalid_input'), 'which one?';
  assert jsonb_array_length(public.find_overlaps(t2, 'PL Arena', 'Court 9', ts, ts + interval '1 hour', 'Wooden')) = 1
     and jsonb_array_length(public.find_overlaps(t2, 'PL Arena', 'Court 9', ts, ts + interval '1 hour', 'Synthetic')) = 1
     and jsonb_array_length(public.find_overlaps(t2, 'PL Arena', 'Court 9', ts, ts + interval '1 hour')) = 2, 'warning per type';
  r := public.playo_resolve(t1, jsonb_set(game, '{court}', '{"id":"100","name":"Court 9","type":"Synthetic"}'));
  assert r->>'our_court_type' = 'Synthetic', 'matched by type: ' || r::text;
  assert public.playo_resolve(t1, game)->>'our_court_type' = 'Wooden', 'matched by id';
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts, ts + interval '1 hour', 'PL Arena', 'Court 3');
  g := public.create_session(t1, '', array[p1,p2]::uuid[], ts, ts + interval '1 hour', 'PL Arena', 'Court 3', 'Wooden');
  assert (select count(*) from public.courts where name = 'Court 3') = 1 and g->'session'->>'court_type' = 'Wooden', 'an untyped court takes the type';
  insert into public.users (username, display_name, passcode_hash, role) values ('pl_ad','PL Admin',hp,'admin');
  r := public.list_venues(public.login('pl_ad','passcode1')->>'token');
  assert pg_temp.fails(format('select public.save_court(%L, null, %L, %L)', public.login('pl_ad','passcode1')->>'token',
    (select id from public.venues where name = 'PL Arena'), 'Court 9'), 'invalid_input'), 'no untyped twin of a typed court';
  raise exception 'TESTS_PASSED';
end $$;
