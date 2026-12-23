-- A completed match may be level (draw), but not 0-0.
alter table public.matches drop constraint matches_completed_no_tie;
alter table public.matches add constraint matches_completed_not_blank
  check (status <> 'completed' or score_a > 0 or score_b > 0);
