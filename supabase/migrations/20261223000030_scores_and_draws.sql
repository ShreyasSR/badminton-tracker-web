-- Scores 0..30; level completed matches are draws (not 0-0); standings report draws.

CREATE OR REPLACE FUNCTION public.app_validate_match(p_session_id uuid, p_a uuid[], p_b uuid[], p_sa integer, p_sb integer, p_status text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_all uuid[];
begin
  if p_status is null or p_status not in ('scheduled', 'live', 'completed') then
    raise exception 'invalid_input' using detail = 'status';
  end if;
  if p_a is null or p_b is null
     or cardinality(p_a) not between 1 and 2 or cardinality(p_b) not between 1 and 2 then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  v_all := p_a || p_b;
  if (select count(distinct x) from unnest(v_all) x) <> cardinality(v_all) or null = any(v_all) then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  if (select count(*) from public.session_players where session_id = p_session_id and user_id = any(v_all)) <> cardinality(v_all) then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  if p_sa is null or p_sb is null or p_sa < 0 or p_sb < 0 or p_sa > 30 or p_sb > 30
     or (p_status = 'completed' and p_sa = 0 and p_sb = 0) then
    raise exception 'invalid_input' using detail = 'scores';
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.set_match_status(p_token text, p_match_id uuid, p_status text, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_session uuid;
  m public.matches;
  v_before jsonb;
  g public.sessions;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  v_session := m.session_id;
  g := public.app_session_for_write(v_me, v_session, 'edit_matches', p_expected_version);
  if p_status is null or p_status not in ('scheduled', 'live', 'completed') then
    raise exception 'invalid_input' using detail = 'status';
  end if;
  if p_status = 'completed' and m.score_a = 0 and m.score_b = 0 then
    raise exception 'invalid_input' using detail = 'scores';
  end if;
  if p_status <> m.status then
    v_before := public.app_match_json(p_match_id);
    update public.matches set status = p_status where id = p_match_id;
    perform public.app_write_version(v_session, 'match_edited', v_me,
      jsonb_build_object('before', v_before, 'after', public.app_match_json(p_match_id)));
  end if;
  return public.app_session_payload(v_session);
end $function$;

CREATE OR REPLACE FUNCTION public.adjust_score(p_token text, p_match_id uuid, p_side text, p_delta integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  m public.matches;
  g public.sessions;
  r record;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  select * into g from public.sessions where id = m.session_id;
  if not public.app_can(v_me, 'score_matches', m.session_id) then raise exception 'forbidden'; end if;
  if p_side is null or p_side not in ('a', 'b') then raise exception 'invalid_input' using detail = 'side'; end if;
  if p_delta is null or p_delta not in (-1, 1) then raise exception 'invalid_input' using detail = 'delta'; end if;
  if not public.app_bypasses_window(v_me) then
    if g.status = 'closed' then raise exception 'session_closed'; end if;
    if g.starts_at > now() then raise exception 'not_started'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if m.status <> 'live' then raise exception 'invalid_input' using detail = 'match_not_live'; end if;

  update public.matches set
    score_a = case when p_side = 'a' then greatest(0, least(30, score_a + p_delta)) else score_a end,
    score_b = case when p_side = 'b' then greatest(0, least(30, score_b + p_delta)) else score_b end
  where id = p_match_id and status = 'live'
  returning score_a, score_b into r;
  if r.score_a is null then raise exception 'invalid_input' using detail = 'match_not_live'; end if;
  return jsonb_build_object('score_a', r.score_a, 'score_b', r.score_b);
end $function$;

CREATE OR REPLACE FUNCTION public.app_standings(p_snapshot jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions'
AS $function$
  with rows as (
    select coalesce(e->>'user_id', 'n:' || (e->>'name')) as k, e->>'name' as nm,
           case when t.team = 'A' then (m->>'score_a')::int else (m->>'score_b')::int end as pf,
           case when t.team = 'A' then (m->>'score_b')::int else (m->>'score_a')::int end as pa
    from jsonb_array_elements(p_snapshot->'matches') m
    cross join lateral (values ('A'), ('B')) as t(team)
    cross join lateral jsonb_array_elements(case when t.team = 'A' then m->'team_a' else m->'team_b' end) e
    where coalesce(m->>'status', 'completed') = 'completed'
  ), agg as (
    select k, max(nm) as nm, count(*)::int as played, (count(*) filter (where pf > pa))::int as won,
           (count(*) filter (where pf = pa))::int as drawn,
           sum(pf)::int as pf, sum(pa)::int as pa
    from rows group by k
  ), allp as (
    select coalesce(p->>'user_id', 'n:' || (p->>'name')) as k, p->>'name' as nm
    from jsonb_array_elements(p_snapshot->'players') p
  ), merged as (
    select coalesce(ap.k, a.k) as k, coalesce(ap.nm, a.nm) as nm,
           coalesce(a.played, 0) as played, coalesce(a.won, 0) as won, coalesce(a.drawn, 0) as drawn,
           coalesce(a.pf, 0) as pf, coalesce(a.pa, 0) as pa
    from allp ap full join agg a on a.k = ap.k
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', case when k like 'n:%' then null else k end,
           'name', nm, 'played', played, 'won', won, 'drawn', drawn, 'lost', played - won - drawn,
           'points_for', pf, 'points_against', pa, 'diff', pf - pa)
         order by won desc,
                  (case when played > 0 then won::numeric / played else 0 end) desc,
                  (pf - pa) desc, played desc, nm), '[]'::jsonb)
  from merged;
$function$;
