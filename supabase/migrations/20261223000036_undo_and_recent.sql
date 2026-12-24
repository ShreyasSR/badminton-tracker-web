-- Undo a match deletion (same match, rebuilt from history) and the players of the caller's latest sessions.

create or replace function public.restore_match(p_token text, p_match_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_session uuid;
  m jsonb;
  g public.sessions;
begin
  select h.session_id, h.changes->'before' into v_session, m
    from public.session_history h
   where h.action = 'match_deleted' and h.changes->'before'->>'id' = p_match_id::text
   order by h.version desc limit 1;
  if v_session is null or exists (select 1 from public.matches where id = p_match_id) then raise exception 'not_found'; end if;
  g := public.app_session_for_write(v_me, v_session, 'delete_matches', p_expected_version);

  insert into public.matches (id, session_id, score_a, score_b, status, created_by, created_at, updated_by, updated_at)
  values (p_match_id, v_session, (m->>'score_a')::int, (m->>'score_b')::int, m->>'status',
          v_me, (m->>'created_at')::timestamptz, v_me, (m->>'updated_at')::timestamptz);
  insert into public.match_players (match_id, slot, user_id, display_name, team)
  select p_match_id, (t.base + e.ord)::smallint, u.id, e.p->>'name', t.team
  from (values ('A', 0, 'team_a'), ('B', 2, 'team_b')) t(team, base, key)
  cross join lateral jsonb_array_elements(m->t.key) with ordinality as e(p, ord)
  left join public.users u on u.id = (e.p->>'user_id')::uuid;

  perform public.app_write_version(v_session, 'match_added', v_me,
    jsonb_build_object('after', public.app_match_json(p_match_id), 'restored', true));
  return public.app_session_payload(v_session);
end $$;
grant execute on function public.restore_match(text, uuid, int) to anon, authenticated;

create or replace function public.recent_players(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  return (
    with mine as (
      select s.id, row_number() over (order by s.starts_at desc, s.id) as n
      from public.sessions s
      where s.created_by = v_me or exists (select 1 from public.session_players p where p.session_id = s.id and p.user_id = v_me)
      order by s.starts_at desc, s.id limit 10
    ),
    seen as (
      select u.id, u.username, u.display_name, min(mine.n) as n, count(*) as times
      from mine join public.session_players p on p.session_id = mine.id
      join public.users u on u.id = p.user_id and u.active
      group by u.id
    )
    select jsonb_build_object(
      'last', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'username', u.username, 'display_name', u.display_name) order by lower(u.display_name))
                          from public.session_players p join public.users u on u.id = p.user_id and u.active
                         where p.session_id = (select id from mine where n = 1)), '[]'::jsonb),
      'recent', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'username', x.username, 'display_name', x.display_name))
                            from (select * from seen order by n, times desc, lower(display_name) limit 12) x), '[]'::jsonb)));
end $$;
grant execute on function public.recent_players(text) to anon, authenticated;
