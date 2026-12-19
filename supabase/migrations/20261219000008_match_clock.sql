-- Order matches by real insertion time even within one transaction.
alter table public.matches alter column created_at set default clock_timestamp();
alter table public.matches alter column updated_at set default clock_timestamp();
