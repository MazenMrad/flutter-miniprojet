-- Larger demo dataset. Run AFTER seed.sql, on a dev/demo project only.
--
-- Adds 2 classes, 5 teachers, 5 subjects and 37 students (10 per class),
-- a 4-week timetable (2 past weeks, this week, next week; Mon-Fri, 3 slots),
-- attendance for every past session, and claims at every workflow step.
-- Same password as seed.sql. Running it twice changes nothing.
--
-- Dates are relative to the first seed.sql session, so
-- refresh_demo_dates.sql moves this data together with it.
-- Generated ids start with 66666666-0000 (sessions), 77777777-0000
-- (records) and 88888888-0000 (claims).

do $$
declare
  v_base date := coalesce(
    (select starts_at::date from public.sessions
     where id = '66666666-6666-6666-6666-666666666661'),
    current_date);
  v_monday date;
  v_password constant text := 'demo1234';
  v_director constant uuid := '44444444-4444-4444-4444-444444444441';
  -- Classes, in timetable order: 2nde A, 2nde B, 1ère B, Terminale C.
  c_2a constant uuid := '11111111-1111-1111-1111-111111111111';
  c_2b constant uuid := '11111111-1111-1111-1111-111111111113';
  c_1b constant uuid := '11111111-1111-1111-1111-111111111112';
  c_tc constant uuid := '11111111-1111-1111-1111-111111111114';
begin
  if exists (select 1 from public.sessions where id::text like '66666666-0000-%') then
    raise notice 'seed_more.sql: data already loaded, nothing to do.';
    return;
  end if;

  perform setseed(0.42); -- same "random" data every time
  v_monday := v_base - (extract(isodow from v_base)::int - 1);

  -- Bulk history is not audited; the audit log keeps real actions only.
  alter table public.attendance_records disable trigger attendance_records_audit;
  alter table public.claims disable trigger claims_audit;

  -- Classes --------------------------------------------------------------
  insert into public.school_classes (id, name, level) values
    (c_2b, '2nde B', 'Lycée'),
    (c_tc, 'Terminale C', 'Lycée')
  on conflict (id) do nothing;

  -- Accounts -------------------------------------------------------------
  create temp table new_people on commit drop as
  select * from (values
    ('33333333-3333-3333-3333-333333333333', 'teacher3@demo.school', 'teacher', 'Mme Trabelsi', null::uuid),
    ('33333333-3333-3333-3333-333333333334', 'teacher4@demo.school', 'teacher', 'M. Hammami', null),
    ('33333333-3333-3333-3333-333333333335', 'teacher5@demo.school', 'teacher', 'Mme Jebali', null),
    ('33333333-3333-3333-3333-333333333336', 'teacher6@demo.school', 'teacher', 'M. Bouazizi', null),
    ('33333333-3333-3333-3333-333333333337', 'teacher7@demo.school', 'teacher', 'Mme Mansouri', null)
  ) as t (id, email, app_role, full_name, class_id);

  insert into new_people
  select
    '22222222-2222-2222-2222-' || (222222222220 + num)::text,
    'student' || num || '@demo.school',
    'student',
    first || ' ' || last,
    case
      when num <= 11 then c_2a   -- 2nde A: Lina, Karim + 8
      when num <= 21 then c_2b   -- 2nde B: 10
      when num <= 30 then c_1b   -- 1ère B: Nour + 9
      else c_tc                  -- Terminale C: 10
    end
  from unnest(
    array['Yassine','Amira','Mehdi','Salma','Omar','Ines','Hamza','Rania','Aziz',
          'Mariem','Skander','Eya','Firas','Nada','Ayoub','Sarra','Wassim','Malek',
          'Youssef','Chaima','Bilel','Hiba','Rayen','Oumayma','Khalil','Yasmine',
          'Anis','Asma','Ghassen','Emna','Achref','Fatma','Mohamed','Dorra','Zied',
          'Ons','Hedi'],
    array['Ayari','Ben Salah','Chaouch','Dridi','Ferchichi','Guesmi','Haddad',
          'Jlassi','Karray','Laabidi','Mabrouk','Nasri','Ouertani','Riahi','Saidi',
          'Tlili','Zouari','Khelifi','Brahmi','Hamdi','Jaziri','Mejri','Rezgui',
          'Sfaxi','Toumi','Zaier','Abidi','Baccar','Chebbi','Daoud','Essid',
          'Fourati','Gharsalli','Hajji','Kammoun','Lahmar','Masmoudi']
  ) with ordinality as n (first, last, i)
  cross join lateral (select (i + 3)::int as num) x;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change
  )
  select
    '00000000-0000-0000-0000-000000000000', p.id::uuid, 'authenticated', 'authenticated',
    p.email, crypt(v_password, gen_salt('bf')), now(),
    jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'), 'role', p.app_role),
    jsonb_build_object('name', p.full_name), now(), now(), '', '', '', ''
  from new_people p
  on conflict (id) do nothing;

  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  select u.id::text, u.id,
    jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true),
    'email', now(), now(), now()
  from auth.users u
  where u.email like '%@demo.school'
  on conflict (provider_id, provider) do nothing;

  insert into public.profiles (id, full_name, role, class_id)
  select p.id::uuid, p.full_name, p.app_role::public.app_role, p.class_id
  from new_people p
  on conflict (id) do nothing;

  insert into public.enrollments (student_id, class_id)
  select p.id::uuid, p.class_id from new_people p where p.app_role = 'student'
  on conflict do nothing;

  -- Subjects: one teacher each (Mme Chatbouri keeps Math + Français) -----
  insert into public.subjects (id, name, code, teacher_id) values
    ('55555555-5555-5555-5555-555555555554', 'Anglais', 'ANG', '33333333-3333-3333-3333-333333333333'),
    ('55555555-5555-5555-5555-555555555555', 'Histoire-Géographie', 'HG', '33333333-3333-3333-3333-333333333334'),
    ('55555555-5555-5555-5555-555555555556', 'SVT', 'SVT', '33333333-3333-3333-3333-333333333335'),
    ('55555555-5555-5555-5555-555555555557', 'Informatique', 'INFO', '33333333-3333-3333-3333-333333333336'),
    ('55555555-5555-5555-5555-555555555558', 'Arabe', 'AR', '33333333-3333-3333-3333-333333333337')
  on conflict (id) do nothing;

  -- Timetable --------------------------------------------------------------
  -- At one slot the 4 classes get subjects s, s+2, s+4, s+6 (mod 8): all
  -- different, so no teacher is in two rooms at once (Math=0 and Français=1
  -- never meet, which keeps Mme Chatbouri free).
  insert into public.sessions (id, subject_id, class_id, teacher_id, starts_at, ends_at, room, status)
  select
    ('66666666-0000-4000-8000-' || lpad(g.k::text, 12, '0'))::uuid,
    sub.id, cl.id, sub.teacher_id, g.st, g.st + interval '2 hours',
    case sub.code when 'PHY' then 'Labo 2' when 'SVT' then 'Labo 1' when 'INFO' then 'Salle info' else cl.room end,
    case
      when g.st + interval '2 hours' < now() then 'closed'
      when g.st <= now() then 'open'
      else 'scheduled'
    end::public.session_status
  from (
    select
      ((w + 2) * 5 + d) * 12 + s * 4 + c + 1 as k,
      c,
      (d * 3 + s + 2 * c) % 8 as subject_idx,
      (v_monday + (w * 7 + d))
        + (array[interval '8 hours', interval '10 hours', interval '14 hours'])[s + 1] as st
    from generate_series(-2, 1) w, generate_series(0, 4) d,
         generate_series(0, 2) s, generate_series(0, 3) c
  ) g
  join (values
    (0, '55555555-5555-5555-5555-555555555551'::uuid),
    (1, '55555555-5555-5555-5555-555555555552'), (2, '55555555-5555-5555-5555-555555555553'),
    (3, '55555555-5555-5555-5555-555555555554'), (4, '55555555-5555-5555-5555-555555555555'),
    (5, '55555555-5555-5555-5555-555555555556'), (6, '55555555-5555-5555-5555-555555555557'),
    (7, '55555555-5555-5555-5555-555555555558')
  ) as si (idx, id) on si.idx = g.subject_idx
  join public.subjects sub on sub.id = si.id
  join (values (0, c_2a, 'A12'), (1, c_2b, 'A14'), (2, c_1b, 'B04'), (3, c_tc, 'B07'))
    as cl (idx, id, room) on cl.idx = g.c
  where not exists (   -- keep the 4 sessions from seed.sql
    select 1 from public.sessions x where x.class_id = cl.id and x.starts_at = g.st
  )
  on conflict (id) do nothing;

  -- The 4 seed.sql sessions do not follow the pattern above: a generated
  -- session that clashes with one of them (same teacher, same time) gets the
  -- first subject whose teacher is free at that time.
  update public.sessions g
  set (subject_id, teacher_id) = (
    select sub.id, sub.teacher_id
    from public.subjects sub
    where not exists (
      select 1 from public.sessions o
      where o.starts_at = g.starts_at and o.teacher_id = sub.teacher_id
    )
    order by sub.code
    limit 1
  )
  where g.id::text like '66666666-0000-%'
    and exists (
      select 1 from public.sessions s
      where s.id::text like '66666666-6666-%'
        and s.starts_at = g.starts_at and s.teacher_id = g.teacher_id
    );

  -- Attendance for every past session -----------------------------------
  -- ~85% present, 6% late, 2% excused, 7% absent; 2 students skip a lot
  -- (Ines Guesmi, 2nde A, and Hiba Mejri, 1ère B) to trigger the alert.
  insert into public.attendance_records (
    id, session_id, student_id, status, source, declared_by, declared_at,
    validation, validated_by, validated_at, late_minutes
  )
  select
    ('77777777-0000-4000-8000-' || lpad(row_number() over (order by x.session_id, x.student_id)::text, 12, '0'))::uuid,
    x.session_id, x.student_id, x.status::public.attendance_status, x.source,
    case x.source when 'student' then x.student_id else x.teacher_id end,
    x.starts_at + case x.source when 'student' then x.r4 * interval '90 minutes' else interval '2 hours' end,
    x.validation::public.validation_status,
    case when x.validation = 'approved' then x.teacher_id end,
    case when x.validation = 'approved' then x.starts_at + interval '3 hours' end,
    case when x.status = 'late' then 5 + floor(x.r5 * 40)::int end
  from (
    select
      s.id as session_id, e.student_id, s.teacher_id, s.starts_at, rr.r4, rr.r5,
      case
        when rr.r1 < rr.p_abs then 'absent'
        when rr.r1 < rr.p_abs + 0.06 then 'late'
        when rr.r1 < rr.p_abs + 0.08 then 'excused'
        else 'present'
      end as status,
      case when rr.r2 < 0.8 then 'student' else 'teacher' end as source,
      case
        when s.starts_at < now() - interval '2 days' then case when rr.r3 < 0.97 then 'approved' else 'pending' end
        else case when rr.r3 < 0.5 then 'approved' else 'pending' end
      end as validation
    from public.sessions s
    join public.enrollments e on e.class_id = s.class_id
    cross join lateral (
      select random() as r1, random() as r2, random() as r3, random() as r4, random() as r5,
        case when e.student_id in ('22222222-2222-2222-2222-222222222229',
                                   '22222222-2222-2222-2222-222222222245')
          then 0.30 else 0.07 end as p_abs
    ) rr
    where s.id::text like '66666666-0000-%'
      and s.starts_at < now()
  ) x
  on conflict do nothing;

  -- Claims on recent approved absences, then decisions -------------------
  -- Inserted as "pending" (the claim checks run), then decided with an
  -- UPDATE so apply_claim_decision() excuses the accepted absences.
  insert into public.claims (id, record_id, student_id, reason, status, created_at)
  select
    ('88888888-0000-4000-8000-' || lpad(c.rn::text, 12, '0'))::uuid,
    c.record_id, c.student_id,
    (array['Rendez-vous médical, certificat joint.',
           'J’étais malade (fièvre), justificatif des parents.',
           'Grève des transports ce matin-là.',
           'J’étais présent, il doit y avoir une erreur.',
           'Décès dans la famille.',
           'Convocation à l’administration à la même heure.',
           'Compétition sportive scolaire (UGSS).',
           'Problème familial urgent.'])[1 + c.rn % 8],
    'pending',
    least(now(), c.starts_at + interval '1 day')
  from (
    select r.id as record_id, r.student_id, s.starts_at,
      row_number() over (order by s.starts_at desc, r.id) as rn
    from public.attendance_records r
    join public.sessions s on s.id = r.session_id
    where r.id::text like '77777777-0000-%'
      and r.status = 'absent' and r.validation = 'approved'
      and s.starts_at > now() - interval '6 days'
  ) c
  where c.rn <= 24
  on conflict do nothing;

  update public.claims cl
  set status = d.status::public.claim_status,
      decided_by = case when d.status like 'director%' then v_director else s.teacher_id end,
      decided_at = least(now(), cl.created_at + interval '1 day'),
      decision_note = d.note
  from public.attendance_records r
  join public.sessions s on s.id = r.session_id,
  (values
    (2, 'escalated', 'Justificatif à vérifier par la direction.'),
    (3, 'teacher_approved', 'Certificat médical accepté.'),
    (4, 'teacher_rejected', 'Aucun justificatif fourni.'),
    (5, 'escalated', 'Cas à trancher par le directeur.'),
    (6, 'director_approved', 'Justificatif validé par la direction.'),
    (7, 'director_rejected', 'Absence non justifiée.')
  ) as d (slot, status, note)
  where cl.id::text like '88888888-0000-%'
    and r.id = cl.record_id
    and right(cl.id::text, 12)::int % 8 = d.slot;   -- slots 0 and 1 stay pending

  alter table public.attendance_records enable trigger attendance_records_audit;
  alter table public.claims enable trigger claims_audit;
end $$;
