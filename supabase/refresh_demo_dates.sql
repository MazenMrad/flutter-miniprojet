-- Moves the demo data (seed.sql + seed_more.sql) forward by whole weeks so
-- that its "current week" is this week again. Weekdays and hours stay the
-- same (a Monday 08:00 session stays on a Monday at 08:00).
--
-- Run it in the Supabase SQL Editor before a demo/presentation, so the
-- timetable for today is not empty and recent claims are still in time.
-- Safe to run many times: within the same week, nothing changes.
-- It only touches demo rows (ids starting with 6666…, 7777…, 8888…), and
-- takes the first seed.sql session as its reference point.

with shift as (
  select make_interval(days => 7 * ((current_date - starts_at::date) / 7)) as delta
  from public.sessions
  where id = '66666666-6666-6666-6666-666666666661'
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
