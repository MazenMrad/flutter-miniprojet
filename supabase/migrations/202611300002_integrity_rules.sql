-- Integrity rules checked by the database, not only by the Flutter app.

-- 1. Claims: one claim per record, only on an approved absence, and only
--    within claim_delay_days after the session (same rule as the app).
create unique index claims_one_per_record on public.claims (record_id);

create or replace function public.check_claim_allowed()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_status public.attendance_status;
  v_validation public.validation_status;
  v_starts_at timestamptz;
  v_delay int;
begin
  select ar.status, ar.validation, s.starts_at
    into v_status, v_validation, v_starts_at
  from public.attendance_records ar
  join public.sessions s on s.id = ar.session_id
  where ar.id = new.record_id;

  if v_status is distinct from 'absent' or v_validation is distinct from 'approved' then
    raise exception 'Seule une absence validée peut être contestée.'
      using errcode = 'check_violation';
  end if;

  select case when value ~ '^-?\d+$' then value::int end into v_delay
  from public.institution_rules
  where key = 'claim_delay_days';
  v_delay := coalesce(v_delay, 7);

  -- Whole days, like DateTime.difference(...).inDays in the app.
  if extract(day from now() - v_starts_at) > v_delay then
    raise exception 'Délai de réclamation dépassé (% jours maximum).', v_delay
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

revoke all on function public.check_claim_allowed() from public, anon, authenticated;

create trigger claims_check_allowed
before insert on public.claims
for each row execute function public.check_claim_allowed();

-- 2. validated_by / validated_at are always set by the database to the
--    signed-in user, so nobody can sign a validation with someone else's id.
create or replace function public.stamp_validation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null then
    return new; -- SQL editor / seed scripts keep their explicit values
  end if;

  if tg_op = 'INSERT' then
    if new.validation = 'pending' then
      new.validated_by := null;
      new.validated_at := null;
    else
      new.validated_by := auth.uid();
      new.validated_at := now();
    end if;
  elsif new.validation is distinct from old.validation
     or new.validated_by is distinct from old.validated_by
     or new.validated_at is distinct from old.validated_at then
    new.validated_by := auth.uid();
    new.validated_at := now();
  end if;

  return new;
end;
$$;

revoke all on function public.stamp_validation() from public, anon, authenticated;

create trigger attendance_records_stamp_validation
before insert or update on public.attendance_records
for each row execute function public.stamp_validation();

-- 3. Class membership comes only from public.enrollments.
comment on column public.profiles.class_id is
  'Deprecated: class membership is stored in public.enrollments.';

create policy "Teachers read enrollments of their classes" on public.enrollments
for select to authenticated
using (
  exists (
    select 1 from public.sessions s
    where s.class_id = enrollments.class_id
      and s.teacher_id = (select auth.uid())
  )
);

-- A teacher or the director can only record attendance for a student who is
-- enrolled in the session's class.
drop policy "Teachers and director record attendance" on public.attendance_records;
create policy "Teachers and director record attendance" on public.attendance_records
for insert to authenticated
with check (
  public.current_app_role() in ('teacher', 'director')
  and declared_by = (select auth.uid())
  and exists (
    select 1 from public.sessions s
    join public.enrollments e on e.class_id = s.class_id
    where s.id = session_id
      and e.student_id = attendance_records.student_id
      and (s.teacher_id = (select auth.uid()) or public.current_app_role() = 'director')
  )
);
