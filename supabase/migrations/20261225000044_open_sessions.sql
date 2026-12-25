-- Every role may create sessions; players manage the ones they created. Warn about overlapping sessions.
insert into public.role_permissions (role, permission, scope) values
  ('player', 'add_sessions', 'all'),
  ('player', 'schedule_sessions', 'all'),
  ('admin',  'schedule_sessions', 'all'),
  ('player', 'edit_sessions', 'own'),
  ('player', 'close_sessions', 'own'),
  ('player', 'manage_presence', 'own'),
  ('player', 'view_sessions', 'own'),
  ('player', 'view_history', 'own'),
  ('player', 'add_matches', 'own'),
  ('player', 'edit_matches', 'own'),
  ('player', 'score_matches', 'own'),
  ('player', 'delete_matches', 'own')
on conflict do nothing;

-- Sessions at the same venue (and court, when both have one) whose times overlap. A warning only.
create or replace function public.find_overlaps(p_token text, p_venue text, p_court text default null,
                                                p_starts_at timestamptz default null, p_ends_at timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_start timestamptz := coalesce(p_starts_at, now());
  v_end timestamptz := coalesce(p_ends_at, coalesce(p_starts_at, now()) + interval '2 hours');
  v_court text := lower(public.app_clean_name(p_court));
begin
  if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'ends_at', s.ends_at, 'venue', v.name, 'court', c.name,
             'created_by_name', u.display_name,
             'can_open', public.app_can(v_me, 'view_sessions', s.id) or (s.status = 'open' and s.expires_at > now() and not s.backdated))
             order by s.starts_at)
    from public.sessions s
    join public.venues v on v.id = s.venue_id
    left join public.courts c on c.id = s.court_id
    left join public.users u on u.id = s.created_by
    where public.app_venue_key(v.name) = public.app_venue_key(public.app_clean_name(p_venue))
      and (v_court = '' or c.name is null or lower(c.name) = v_court)
      -- closed before it began means cancelled; closed early ends then
      and not (s.status = 'closed' and s.closed_at <= s.starts_at)
      and s.starts_at < v_end
      and (case when s.status = 'closed' then least(s.closed_at, s.ends_at) else s.ends_at end) > v_start
  ), '[]'::jsonb);
end $$;
grant execute on function public.find_overlaps(text, text, text, timestamptz, timestamptz) to anon, authenticated;
notify pgrst, 'reload schema';
