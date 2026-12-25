-- Session organisers and one-to-one links to other apps. Rolled back; expect TESTS_PASSED.
create or replace function pg_temp.fails(q text, code text) returns boolean language plpgsql as $$
begin execute q; return false; exception when others then return sqlerrm = code or sqlstate = code; end $$;
do $$
declare
  hp text := extensions.crypt('passcode1', extensions.gen_salt('bf'));
  p1 uuid; p2 uuid; p3 uuid; p4 uuid; t1 text; t2 text; t3 text; g jsonb; sid uuid;
  set_org constant text := 'select public.set_session_organiser(%L,%L,%L,%L)';
begin
  insert into public.users (username, display_name, passcode_hash, role) values
    ('ad_1','AD One',hp,'player'),('ad_2','AD Two',hp,'player'),('ad_3','AD Three',hp,'player'),('ad_4','AD Four',hp,'admin');
  select id into p1 from public.users where username='ad_1'; select id into p2 from public.users where username='ad_2';
  select id into p3 from public.users where username='ad_3'; select id into p4 from public.users where username='ad_4';
  t1 := public.login('ad_1','passcode1')->>'token'; t2 := public.login('ad_2','passcode1')->>'token'; t3 := public.login('ad_3','passcode1')->>'token';
  g := public.create_session(t1, 'Adm', array[p1,p2,p3]::uuid[]);
  sid := (g->'session'->>'id')::uuid;
  assert jsonb_array_length(g->'session'->'organisers') = 1 and (g->'session'->'organisers'->0->>'owner')::boolean, 'creator is the first organiser';
  assert pg_temp.fails(format(set_org, t2, sid, p2, true), 'forbidden'), 'a player cannot promote himself';
  assert pg_temp.fails(format(set_org, t1, sid, p4, true), 'invalid_input'), 'only players of the session';
  assert pg_temp.fails(format(set_org, t1, sid, p1, false), 'last_organiser'), 'creator cannot leave alone';
  g := public.set_session_organiser(t1, sid, p2, true);
  assert jsonb_array_length(g->'session'->'organisers') = 2, 'second organiser';
  g := public.close_session(t2, sid, (g->'session'->>'version')::int);
  assert g->'session'->>'status' = 'closed', 'a co-organiser has the rights, though only a player account';
  assert pg_temp.fails(format(set_org, t2, sid, p1, false), 'forbidden'), 'nobody else removes the creator';
  assert pg_temp.fails(format(set_org, t2, sid, p3, true), 'forbidden'), 'co-organisers do not add while the creator is in';
  perform public.set_session_organiser(t1, sid, p3, true);
  assert pg_temp.fails(format(set_org, t2, sid, p3, false), 'forbidden'), 'co-organisers do not remove each other';
  perform public.set_session_organiser(t3, sid, p3, false);
  perform public.set_session_organiser(t1, sid, p1, false);
  g := public.set_session_organiser(t2, sid, p3, true);
  assert jsonb_array_length(g->'session'->'organisers') = 2 and not (g->'session'->'organisers'->0->>'owner')::boolean, 'after the creator left, a co-organiser can add';
  assert pg_temp.fails(format(set_org, t1, sid, p1, true), 'forbidden'), 'who left cannot return alone';
  assert (select count(*) from public.session_history where session_id = sid and action in ('organiser_added','organiser_removed')) = 5, 'logged';

  -- removed from the players: no longer an admin (the creator stays)
  g := public.create_session(t1, 'Adm2', array[p1,p2,p3]::uuid[]);
  sid := (g->'session'->>'id')::uuid;
  perform public.set_session_organiser(t1, sid, p2, true);
  g := public.set_session_players(t1, sid, array[p3, p4]::uuid[], (public.get_session(sid, t1)->'session'->>'version')::int);
  assert jsonb_array_length(g->'session'->'organisers') = 1 and (g->'session'->'organisers'->0->>'user_id')::uuid = p1, 'co-organiser dropped, creator kept';

  update public.users set external_ids = '{"playo":"same-id"}' where id = p1;
  assert pg_temp.fails(format('update public.users set external_ids = %L where id = %L', '{"playo":"same-id"}', p2), '23505'), 'one Playo ID, one user';
  raise exception 'TESTS_PASSED';
end $$;
