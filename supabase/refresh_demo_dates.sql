-- Moves the seed data (supabase/seed.sql) so its first session day is today.
-- Hours stay the same; only the day changes. Safe to run many times:
-- if the data is already on today, nothing changes.
--
-- Run it in the Supabase SQL Editor on the day of a demo/presentation, so the
-- timetable for "today" is not empty and the claim delay is not over.
-- It only touches the seed rows (ids starting with 6666…, 7777…, 8888…).

with shift as (
  select make_interval(days => current_date - min(starts_at::date)) as delta
  from public.sessions
  where id::text like '66666666-%'
),
moved_sessions as (
  update public.sessions s
  set starts_at = s.starts_at + shift.delta,
      ends_at = s.ends_at + shift.delta
  from shift
  where s.id::text like '66666666-%'
    and shift.delta <> interval '0'
  returning s.id
),
moved_records as (
  update public.attendance_records r
  set declared_at = r.declared_at + shift.delta,
      validated_at = r.validated_at + shift.delta
  from shift
  where r.id::text like '77777777-%'
    and shift.delta <> interval '0'
  returning r.id
),
moved_claims as (
  update public.claims c
  set created_at = c.created_at + shift.delta,
      decided_at = c.decided_at + shift.delta
  from shift
  where c.id::text like '88888888-%'
    and shift.delta <> interval '0'
  returning c.id
)
select
  (select delta from shift) as moved_by,
  (select count(*) from moved_sessions) as sessions,
  (select count(*) from moved_records) as records,
  (select count(*) from moved_claims) as claims;
