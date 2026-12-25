-- IDs of the same player, venue or court in other apps: {"playo": "..."}.
alter table public.users  add column external_ids jsonb not null default '{}' check (jsonb_typeof(external_ids) = 'object');
alter table public.venues add column external_ids jsonb not null default '{}' check (jsonb_typeof(external_ids) = 'object');
alter table public.courts add column external_ids jsonb not null default '{}' check (jsonb_typeof(external_ids) = 'object');

-- one record per ID of an app; add an index like these for each new app
create unique index users_playo_id_idx  on public.users  ((external_ids ->> 'playo')) where external_ids ? 'playo';
create unique index venues_playo_id_idx on public.venues ((external_ids ->> 'playo')) where external_ids ? 'playo';
create unique index courts_playo_id_idx on public.courts ((external_ids ->> 'playo')) where external_ids ? 'playo';
