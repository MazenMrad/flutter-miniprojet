-- Review fixes: claim decision rules, accepted claims and audit integrity.

-- 1. A teacher decides only pending claims; the director decides pending or
--    escalated ones. A final director decision can no longer be overwritten.
drop policy "Teachers decide first level claims" on public.claims;
create policy "Teachers decide first level claims" on public.claims
for update to authenticated
using (
  status = 'pending'
  and exists (
    select 1 from public.attendance_records ar
    join public.sessions s on s.id = ar.session_id
    where ar.id = record_id and s.teacher_id = (select auth.uid())
  )
)
with check (
  status in ('teacher_approved', 'teacher_rejected', 'escalated')
  and decided_by = (select auth.uid())
);

drop policy "Director decides final claims" on public.claims;
create policy "Director decides final claims" on public.claims
for update to authenticated
using (
  public.current_app_role() = 'director'
  and status in ('pending', 'escalated')
)
with check (
  status in ('director_approved', 'director_rejected')
  and decided_by = (select auth.uid())
);

-- 2. An accepted claim excuses the contested absence, so it no longer counts
--    toward max_absences.
create or replace function public.apply_claim_decision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status in ('teacher_approved', 'director_approved')
     and old.status is distinct from new.status then
    update public.attendance_records
    set status = 'excused',
        note = coalesce(new.decision_note, 'Réclamation acceptée')
    where id = new.record_id;
  end if;
  return new;
end;
$$;

revoke all on function public.apply_claim_decision() from public, anon, authenticated;

create trigger claims_apply_decision
after update of status on public.claims
for each row execute function public.apply_claim_decision();

-- 3. The audit log is written only by triggers (users can no longer insert
--    fake entries) and updates keep the previous values.
create or replace function public.audit_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.audit_log (entity_type, entity_id, action, actor_id, details)
  values (
    tg_table_name,
    coalesce(to_jsonb(new) ->> 'id', to_jsonb(new) ->> 'key'),
    tg_op,
    auth.uid(),
    case
      when tg_op = 'UPDATE' then jsonb_build_object('old', to_jsonb(old), 'new', to_jsonb(new))
      else jsonb_build_object('new', to_jsonb(new))
    end
  );
  return new;
end;
$$;

revoke all on function public.audit_write() from public, anon, authenticated;

drop policy "Write own audit entries" on public.audit_log;
revoke insert on public.audit_log from authenticated;
