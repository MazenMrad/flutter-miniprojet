# Project Report — Assiduité (School Attendance Management)

> A Flutter app to manage student attendance in a school.
> Students declare, teachers validate, the director supervises.
> Backend: Supabase (PostgreSQL + Auth + Row Level Security).

---

## Table of contents

1. [The idea (concept)](#1-the-idea-concept)
2. [Actors and roles](#2-actors-and-roles)
3. [Use case diagram](#3-use-case-diagram)
4. [Business rules](#4-business-rules)
5. [Conceptual architecture](#5-conceptual-architecture)
6. [Folder structure](#6-folder-structure)
7. [Class diagram](#7-class-diagram)
8. [Database (ER diagram)](#8-database-er-diagram)
9. [State diagrams (life cycles)](#9-state-diagrams-life-cycles)
10. [Sequence diagrams (main flows)](#10-sequence-diagrams-main-flows)
11. [Security](#11-security)
12. [Screens and navigation](#12-screens-and-navigation)
13. [Demo mode vs Supabase mode](#13-demo-mode-vs-supabase-mode)
14. [Tests and CI](#14-tests-and-ci)
15. [How to run](#15-how-to-run)
16. [Glossary (French → English)](#16-glossary-french--english)
17. [Limits and ideas](#17-limits-and-ideas)

---

## 1. The idea (concept)

In many schools, attendance is on paper. It is slow, and it is easy to lose or change.
This app makes attendance **central, traceable and fair**:

- The **student** says if they are present, absent or late for a class session.
- The **teacher** checks this declaration and validates or rejects it.
- If a student thinks a validated absence is wrong, they can **contest it** (a "claim").
- The teacher answers the claim, or sends it to the **director** (escalation).
- The director has the **final word**, sees **statistics**, changes the **school rules**
  and reads the **audit log** (the history of every change).

Main ideas:

| Idea | What it means in the app |
|---|---|
| Self-declaration | The student declares first. The teacher only checks. |
| Validation | Nothing counts until a teacher approves it. |
| Claims with escalation | Two levels: teacher, then director. |
| Configurable rules | Max absences, late threshold, claim delay are stored in the database. |
| Traceability | Every insert/update is written to `audit_log` by a database trigger. |
| Security in the database | The database (RLS) decides who can read/write. The app UI is not trusted alone. |

---

## 2. Actors and roles

There are 3 roles (`AppRole` in `lib/models/enums.dart`):

| Role | French label | Main job |
|---|---|---|
| `student` | Étudiant | Declare own attendance, see own history, contest an absence |
| `teacher` | Enseignant | Validate/reject/correct declarations of **own** sessions, decide claims (first level) |
| `director` | Directeur | See everything, decide escalated claims (final), edit rules, read full audit log |

The role comes from the Supabase JWT (`app_metadata.role`), **not** from the `profiles` table.
Why? Because the user can edit `user_metadata`, but not `app_metadata`. So the role is safe.

---

## 3. Use case diagram

Mermaid has no real "use case" diagram, so this is drawn as a flowchart.
Rounded boxes are use cases.

```mermaid
flowchart LR
    S((Student))
    T((Teacher))
    D((Director))

    subgraph System["Assiduité app"]
        UC0([Log in / Log out])
        UC1([See timetable])
        UC2([Declare attendance<br/>present / absent / late / excused])
        UC3([See own attendance history & stats])
        UC4([Contest a validated absence])
        UC5([Validate / reject a declaration])
        UC6([Mark or correct a student's attendance])
        UC7([Decide a claim: accept / reject / escalate])
        UC8([Decide an escalated claim - final])
        UC9([See global statistics & alerts])
        UC10([Edit institution rules])
        UC11([Read audit log])
    end

    S --- UC0
    S --- UC1
    S --- UC2
    S --- UC3
    S --- UC4
    S --- UC11

    T --- UC0
    T --- UC1
    T --- UC5
    T --- UC6
    T --- UC7
    T --- UC11

    D --- UC0
    D --- UC1
    D --- UC5
    D --- UC8
    D --- UC9
    D --- UC10
    D --- UC11
```

Notes:

- "Read audit log": student and teacher see **only their own actions**. The director sees **all**.
- The director sees the attendance roster of a session in **read-only** mode, but can validate from the "Validation" tab.
- The director can also decide a claim directly while it is still `pending`.

### Use case details (short)

| Use case | Actor | Pre-condition | Result |
|---|---|---|---|
| Declare attendance | Student | Enrolled in the session's class; record not yet validated | Record with `validation = pending` |
| Validate | Teacher (own session) / Director | Record exists | `approved` or `rejected`, `validated_by` set by DB |
| Contest absence | Student | Record is `absent` + `approved`, no claim yet, within `claim_delay_days` | Claim with status `pending` |
| Decide claim (teacher) | Teacher | Claim is `pending`, session is theirs | `teacher_approved` / `teacher_rejected` / `escalated` |
| Decide claim (director) | Director | Claim is `pending` or `escalated` | `director_approved` / `director_rejected` |
| Edit rules | Director | — | New value + audit entry |

---

## 4. Business rules

The rules live in the table `institution_rules` (key/value). Default values come from `supabase/seed.sql`:

| Key | Default | Meaning |
|---|---|---|
| `max_absences` | 4 | Above this number, the student is shown in an alert (director screen) |
| `late_threshold_minutes` | 15 | A late arrival **longer** than this counts as an absence |
| `claim_delay_days` | 7 | Max number of days after the session to contest an absence |

Other rules in the code and the database:

1. **One record per student per session** (`unique (session_id, student_id)`).
2. **A student can edit only while `pending`.** After validation, it is locked for them.
3. **A teacher can correct** a record of their own sessions, even after validation.
4. **Only an approved absence can be contested** (trigger `check_claim_allowed`).
5. **One claim per record** (unique index `claims_one_per_record`).
6. **Claim reason**: 5 to 2000 characters.
7. **An accepted claim excuses the absence**: the trigger `apply_claim_decision` sets the record status to `excused`.
8. **A final director decision can never be changed** (RLS policy only allows updates on `pending`/`escalated`).

### "Effective absence" (used for alerts)

From `AttendanceProvider.isEffectiveAbsence`:

```
effective absence =
    validation == approved
AND ( status == absent
      OR (status == late AND lateMinutes > late_threshold_minutes) )
```

A student is in the alert list when `effective absences > max_absences`.

---

## 5. Conceptual architecture

The app uses a **layered architecture** with the **Repository pattern** and **Provider** (state management).

```mermaid
flowchart TB
    subgraph UI["Presentation layer — lib/screens, lib/widgets"]
        Login[LoginScreen]
        Shell[AppShell<br/>tabs by role]
        Screens[StudentHome · TeacherHome · DirectorHome<br/>Timetable · SessionDetail · Claims · Rules · Audit]
        Widgets[StatusChip · LateMinutesDialog · Theme · InfoTile]
    end

    subgraph State["State layer — lib/providers (ChangeNotifier)"]
        AuthP[AuthProvider<br/>who is logged in]
        AttP[AttendanceProvider<br/>all data + actions + rules logic]
    end

    subgraph Domain["Domain layer — lib/models"]
        Models[Profile · ClassSession · AttendanceRecord · Claim<br/>AuditEntry · InstitutionRule · AttendanceStats · Enrollment]
        Enums[AppRole · AttendanceStatus · ValidationStatus<br/>ClaimStatus · SessionStatus]
        AuditSum[AuditSummary<br/>human-readable audit]
    end

    subgraph Data["Data layer — lib/services"]
        Repo{{AttendanceRepository<br/>abstract interface}}
        SupaRepo[SupabaseAttendanceRepository]
        DemoRepo[DemoAttendanceRepository<br/>in memory]
    end

    subgraph Backend["Supabase (cloud)"]
        Auth[Supabase Auth<br/>JWT + app_metadata.role]
        PG[(PostgreSQL<br/>tables + RLS + triggers)]
    end

    UI -->|context.watch / read| State
    State --> Repo
    State --> Models
    UI --> Models
    Repo -.implements.-> SupaRepo
    Repo -.implements.-> DemoRepo
    SupaRepo -->|supabase_flutter| Auth
    SupaRepo -->|PostgREST| PG
    AuthP -->|signInWithPassword| Auth
```

### How the layers talk

1. `main.dart` reads `AppConfig`. It creates **one** repository:
   - Supabase mode → `SupabaseAttendanceRepository`
   - Demo mode (`--dart-define=DEMO=true`) → `DemoAttendanceRepository`
2. The repository is given to both providers (`MultiProvider`).
3. `Root` widget: if no user → `LoginScreen`; if user → `AppShell`.
4. When a user logs in, `AttendanceProvider.load(user)` runs **10 queries in parallel** (`Future.wait`).
5. Screens read data with `context.watch<AttendanceProvider>()`.
6. Every action (`declare`, `validate`, `submitClaim`, `decideClaim`, `updateRule`) goes through `_action(...)`:
   call repository → set `notice` or `error` → reload data → `notifyListeners()`.
7. `AppShell` listens to the provider and shows a green/red **SnackBar** for `notice`/`error`.

### Design patterns used

| Pattern | Where | Why |
|---|---|---|
| Repository | `AttendanceRepository` | Hide where data comes from (Supabase or memory) |
| Strategy / Dependency injection | `main.dart` chooses the repo | Same app, two backends; tests use the demo repo |
| Observer | `ChangeNotifier` + `Provider` | UI rebuilds when data changes |
| Factory constructor | `fromMap` on every model | Convert database rows (JSON) to Dart objects |
| Immutable objects + `copyWith` | models | Safe updates, no hidden changes |
| Defense in depth | RLS + triggers + app checks | Rules are checked in the UI **and** in the database |

---

## 6. Folder structure

```
lib/
├── main.dart                     # entry point, chooses repository, MultiProvider, Root
├── config.dart                   # Supabase URL/key, DEMO flag
├── models/
│   ├── enums.dart                # roles and statuses (+ French labels, DB conversion)
│   ├── domain.dart               # data classes (Profile, ClassSession, AttendanceRecord, Claim…)
│   └── audit_summary.dart        # turns raw audit JSON into readable text
├── providers/
│   ├── auth_provider.dart        # login, logout, restore session, role from JWT
│   └── attendance_provider.dart  # loads all data, actions, business rules helpers
├── services/
│   ├── attendance_repository.dart  # abstract interface + RepositoryException
│   ├── supabase_repository.dart    # real backend
│   └── demo_repository.dart        # in-memory fake data, same rules as the DB
├── screens/
│   ├── login_screen.dart
│   ├── app_shell.dart            # header + bottom NavigationBar, tabs depend on role
│   ├── student_home.dart         # "Mon assiduité"
│   ├── teacher_home.dart         # "Validation des présences"
│   ├── director_home.dart        # "Supervision" (stats, alerts)
│   ├── timetable_screen.dart     # "Emploi du temps" (sessions by day)
│   ├── session_detail_screen.dart# declare (student) or roster (teacher/director)
│   ├── claims_screen.dart        # "Réclamations"
│   ├── rules_screen.dart         # "Règlement intérieur" (director)
│   └── audit_screen.dart         # "Journal d'audit"
└── widgets/
    ├── theme.dart                # AppColors, AppTheme
    ├── status_chip.dart          # StatusChip, SectionTitle, EmptyState
    ├── late_minutes_dialog.dart  # asks "how many minutes late?"
    └── info_tile.dart

supabase/
├── migrations/                   # SQL schema, apply in order
│   ├── 202611240001_initial_schema.sql   # tables, enums, RLS, audit trigger
│   ├── 202611240002_late_minutes.sql     # late_minutes column
│   ├── 202611300001_review_fixes.sql     # claim rules, auto-excuse, safe audit
│   └── 202611300002_integrity_rules.sql  # one claim/record, claim delay, stamp validation
├── seed.sql                      # demo data
└── refresh_demo_dates.sql        # moves seed sessions to today (before a demo)

test/
├── workflow_test.dart            # business rules (with demo repository)
├── widget_test.dart              # UI: login, no overflow on small phones
└── audit_summary_test.dart       # audit text formatting
```

---

## 7. Class diagram

### 7.1 Domain model

```mermaid
classDiagram
    direction LR

    class Profile {
        +String id
        +String fullName
        +AppRole role
        +String? classId  «deprecated»
        +fromMap(map) Profile
        +toMap() Map
    }
    class SchoolClass {
        +String id
        +String name
        +String? level
    }
    class Enrollment {
        +String studentId
        +String classId
    }
    class SubjectInfo {
        +String id
        +String name
        +String? code
        +String teacherId
    }
    class ClassSession {
        +String id
        +String subjectId
        +String classId
        +String teacherId
        +DateTime startsAt
        +DateTime endsAt
        +String? room
        +SessionStatus status
        +timeLabel String
    }
    class AttendanceRecord {
        +String id
        +String sessionId
        +String studentId
        +AttendanceStatus status
        +String source
        +String? declaredBy
        +DateTime declaredAt
        +ValidationStatus validation
        +String? validatedBy
        +DateTime? validatedAt
        +String? note
        +int? lateMinutes
        +copyWith() AttendanceRecord
    }
    class Claim {
        +String id
        +String recordId
        +String studentId
        +String reason
        +ClaimStatus status
        +DateTime createdAt
        +String? decidedBy
        +DateTime? decidedAt
        +String? decisionNote
        +copyWith() Claim
    }
    class AuditEntry {
        +String id
        +String entityType
        +String entityId
        +String action
        +String? actorId
        +Map details
        +DateTime createdAt
    }
    class InstitutionRule {
        +String key
        +String value
        +String? description
    }
    class AttendanceStats {
        +int totalRecords
        +int present
        +int absent
        +int late
        +int excused
        +int pendingValidation
        +int pendingClaims
        +int escalatedClaims
        +int studentCount
        +rate double
        +fromMaps(records, claims) AttendanceStats
    }
    class AuditSummary {
        +String title
        +List~String~ subject
        +List~AuditChange~ changes
        +of(entry, profileName, sessionLabel) AuditSummary
    }
    class AuditChange {
        +String label
        +String before
        +String after
    }

    Profile "1" -- "0..*" Enrollment : student
    SchoolClass "1" -- "0..*" Enrollment
    Profile "1" -- "0..*" SubjectInfo : teaches
    SubjectInfo "1" -- "0..*" ClassSession
    SchoolClass "1" -- "0..*" ClassSession
    ClassSession "1" -- "0..*" AttendanceRecord
    Profile "1" -- "0..*" AttendanceRecord : student
    AttendanceRecord "1" -- "0..1" Claim
    AuditSummary ..> AuditEntry : reads
    AuditSummary *-- AuditChange
    AttendanceStats ..> AttendanceRecord : computed from
    AttendanceStats ..> Claim : computed from
```

### 7.2 Enums

```mermaid
classDiagram
    class AppRole {
        <<enumeration>>
        student
        teacher
        director
    }
    class AttendanceStatus {
        <<enumeration>>
        present
        absent
        late
        excused
    }
    class ValidationStatus {
        <<enumeration>>
        pending
        approved
        rejected
    }
    class ClaimStatus {
        <<enumeration>>
        pending
        teacherApproved
        teacherRejected
        escalated
        directorApproved
        directorRejected
        +dbValue String
    }
    class SessionStatus {
        <<enumeration>>
        scheduled
        open
        closed
    }
```

Each enum has `from(value)` (DB text → enum) and `label` (French text for the UI).
`ClaimStatus` converts `camelCase` ↔ `snake_case` (`teacherApproved` ↔ `teacher_approved`).

### 7.3 Services and providers

```mermaid
classDiagram
    direction TB

    class AttendanceRepository {
        <<interface>>
        +getClasses() Future
        +getSubjects() Future
        +getProfiles() Future
        +getEnrollments() Future
        +getSessions(user) Future
        +getRecordsForStudent(id) Future
        +getAllRecords() Future
        +getRecordsForSession(id) Future
        +getClaims(user, status) Future
        +declareAttendance(user, sessionId, studentId, status, lateMinutes) Future
        +validateAttendance(user, recordId, validation) Future
        +submitClaim(user, recordId, reason) Future
        +decideClaim(user, claimId, status, note) Future
        +getAuditLog(user) Future
        +getRules() Future
        +updateRule(user, key, value) Future
        +getStats(user) Future
    }
    class SupabaseAttendanceRepository {
        -SupabaseClient _client
        -_guard(body) Future
        -_userId String
    }
    class DemoAttendanceRepository {
        -List _classes, _profiles, _sessions ...
        -_seed()
        -_log(type, id, action, user)
    }
    class RepositoryException {
        +String message
    }
    class AuthProvider {
        +AttendanceRepository repository
        -Profile? _user
        +isAuthenticated bool
        +isDemo bool
        +restoreSession() Future
        +signIn(email, password, demoRole) Future
        +signOut() Future
        +resolveProfile(id, email, roleClaim, profiles)$ Profile
    }
    class AttendanceProvider {
        -AttendanceRepository _repository
        +sessions, records, claims, rules, audit, stats
        +load(user) Future
        +refresh() Future
        +declare(...) Future~bool~
        +validate(...) Future~bool~
        +submitClaim(...) Future~bool~
        +decideClaim(...) Future~bool~
        +updateRule(...) Future~bool~
        +isEffectiveAbsence(record) bool
        +studentsOverAbsenceLimit() List
        +studentsInClass(classId) List
        +pendingRecords List
        +actionableClaims List
    }
    class ChangeNotifier {
        <<Flutter>>
    }

    AttendanceRepository <|.. SupabaseAttendanceRepository
    AttendanceRepository <|.. DemoAttendanceRepository
    ChangeNotifier <|-- AuthProvider
    ChangeNotifier <|-- AttendanceProvider
    AuthProvider --> AttendanceRepository
    AttendanceProvider --> AttendanceRepository
    AttendanceRepository ..> RepositoryException : throws
```

---

## 8. Database (ER diagram)

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "id"
    SCHOOL_CLASSES ||--o{ ENROLLMENTS : has
    PROFILES ||--o{ ENROLLMENTS : "student"
    PROFILES ||--o{ SUBJECTS : "teaches"
    SUBJECTS ||--o{ SESSIONS : "is taught in"
    SCHOOL_CLASSES ||--o{ SESSIONS : "attends"
    PROFILES ||--o{ SESSIONS : "teacher"
    SESSIONS ||--o{ ATTENDANCE_RECORDS : "has"
    PROFILES ||--o{ ATTENDANCE_RECORDS : "student"
    ATTENDANCE_RECORDS ||--o| CLAIMS : "contested by"
    PROFILES ||--o{ CLAIMS : "student"
    PROFILES ||--o{ INSTITUTION_RULES : "updated_by"

    PROFILES {
        uuid id PK
        text full_name
        app_role role
        uuid class_id "deprecated"
    }
    SCHOOL_CLASSES {
        uuid id PK
        text name
        text level
    }
    ENROLLMENTS {
        uuid student_id PK
        uuid class_id PK
    }
    SUBJECTS {
        uuid id PK
        text name
        text code UK
        uuid teacher_id FK
    }
    SESSIONS {
        uuid id PK
        uuid subject_id FK
        uuid class_id FK
        uuid teacher_id FK
        timestamptz starts_at
        timestamptz ends_at
        text room
        session_status status
    }
    ATTENDANCE_RECORDS {
        uuid id PK
        uuid session_id FK
        uuid student_id FK
        attendance_status status
        text source "student or teacher"
        uuid declared_by FK
        timestamptz declared_at
        validation_status validation
        uuid validated_by FK
        timestamptz validated_at
        text note
        int late_minutes "0..1440"
    }
    CLAIMS {
        uuid id PK
        uuid record_id FK "unique"
        uuid student_id FK
        text reason "5..2000 chars"
        claim_status status
        timestamptz created_at
        uuid decided_by FK
        timestamptz decided_at
        text decision_note
    }
    AUDIT_LOG {
        bigint id PK
        text entity_type
        text entity_id
        text action "INSERT or UPDATE"
        uuid actor_id
        jsonb details "old and new row"
        timestamptz created_at
    }
    INSTITUTION_RULES {
        text key PK
        text value
        text description
        uuid updated_by FK
        timestamptz updated_at
    }
```

### Database functions and triggers

| Function | Trigger on | When | What it does |
|---|---|---|---|
| `current_app_role()` | — (used in RLS) | — | Reads `role` from the JWT `app_metadata` |
| `audit_write()` | `attendance_records`, `claims`, `institution_rules` | after insert/update | Writes `{old, new}` JSON to `audit_log` (security definer) |
| `stamp_validation()` | `attendance_records` | before insert/update | Sets `validated_by = auth.uid()` and `validated_at = now()` — nobody can fake it |
| `check_claim_allowed()` | `claims` | before insert | Refuses if not an approved absence, or if the delay is over |
| `apply_claim_decision()` | `claims` | after update of status | If accepted → record becomes `excused` |

---

## 9. State diagrams (life cycles)

### 9.1 Attendance record

```mermaid
stateDiagram-v2
    [*] --> Pending : student declares<br/>(or teacher marks)
    Pending --> Pending : student changes status<br/>(still allowed)
    Pending --> Approved : teacher/director validates
    Pending --> Rejected : teacher/director rejects
    Approved --> Approved : teacher corrects status
    Rejected --> Approved : teacher changes decision
    Approved --> Excused : claim accepted<br/>(trigger apply_claim_decision)
    Approved --> [*]
    Excused --> [*]

    note right of Approved
        Locked for the student.
        If status = absent → can be contested.
    end note
```

### 9.2 Claim (réclamation)

```mermaid
stateDiagram-v2
    [*] --> pending : student contests<br/>(approved absence, within delay)

    pending --> teacher_approved : teacher accepts
    pending --> teacher_rejected : teacher rejects
    pending --> escalated : teacher escalates
    pending --> director_approved : director accepts
    pending --> director_rejected : director rejects

    escalated --> director_approved : director accepts
    escalated --> director_rejected : director rejects

    teacher_approved --> [*]
    teacher_rejected --> [*]
    director_approved --> [*]
    director_rejected --> [*]

    note right of director_approved
        Final. Nobody can change it.
        "approved" states turn the
        absence into "excused".
    end note
```

---

## 10. Sequence diagrams (main flows)

### 10.1 Login (Supabase mode)

```mermaid
sequenceDiagram
    actor U as User
    participant L as LoginScreen
    participant A as AuthProvider
    participant SA as Supabase Auth
    participant R as Repository
    participant AP as AttendanceProvider
    participant Root

    U->>L: email + password
    L->>A: signIn(email, password)
    A->>SA: signInWithPassword()
    SA-->>A: user + JWT (app_metadata.role)
    A->>R: getProfiles()
    R-->>A: profiles
    A->>A: resolveProfile() — role from JWT
    alt no valid role
        A->>SA: signOut()
        A-->>L: error "Aucun rôle attribué…"
    else ok
        A-->>Root: notifyListeners()
        Root->>AP: load(user)
        AP->>R: 10 queries in parallel (Future.wait)
        R-->>AP: classes, sessions, records, claims, rules, audit, stats…
        Root-->>U: AppShell (tabs for the role)
    end
```

### 10.2 Declare and validate attendance

```mermaid
sequenceDiagram
    actor S as Student
    actor T as Teacher
    participant UI as SessionDetailScreen / TeacherHome
    participant AP as AttendanceProvider
    participant R as SupabaseRepository
    participant DB as PostgreSQL (RLS + triggers)

    S->>UI: choose "Retard"
    UI->>UI: showLateMinutesDialog() → 20 min
    UI->>AP: declare(status=late, lateMinutes=20)
    AP->>R: declareAttendance()
    R->>DB: select existing record
    alt no record
        R->>DB: insert (validation = pending)
    else record pending
        R->>DB: update status
    end
    DB->>DB: RLS check (enrolled? own record?)
    DB->>DB: stamp_validation + audit_write
    DB-->>R: row
    AP->>AP: notice "Déclaration enregistrée." + refresh()

    T->>UI: "Valider" on pending record
    UI->>AP: validate(recordId, approved)
    AP->>R: validateAttendance()
    R->>DB: update validation = approved
    DB->>DB: RLS (teacher owns session?)<br/>stamp_validation sets validated_by = teacher
    DB->>DB: audit_write {old, new}
    DB-->>R: row
    AP-->>UI: refresh + green SnackBar
```

### 10.3 Claim with escalation

```mermaid
sequenceDiagram
    actor S as Student
    actor T as Teacher
    actor D as Director
    participant AP as AttendanceProvider
    participant DB as PostgreSQL

    S->>AP: submitClaim(recordId, reason)
    AP->>AP: check delay ≤ claim_delay_days
    AP->>DB: insert claim
    DB->>DB: check_claim_allowed()<br/>(approved absence? delay ok?)
    DB->>DB: unique index: one claim per record
    DB-->>AP: claim (pending)

    T->>AP: decideClaim(status = escalated, note)
    AP->>DB: update claim
    DB->>DB: RLS: status was pending, teacher owns session
    DB-->>AP: claim (escalated)

    D->>AP: decideClaim(status = director_approved, note)
    AP->>DB: update claim
    DB->>DB: RLS: director, status pending/escalated
    DB->>DB: apply_claim_decision()<br/>record.status = excused
    DB->>DB: audit_write (claim + record)
    DB-->>AP: claim (director_approved)
    Note over S,DB: The absence no longer counts toward max_absences.
```

---

## 11. Security

Security is in the **database**, not only in the app. Even if someone calls the API directly, the rules still apply.

### 11.1 Authentication

- Supabase Auth (email + password).
- The **publishable key** in `lib/config.dart` is public by design. Data is protected by RLS.
- Never put the `service_role` key in the app.

### 11.2 Authorization — Row Level Security (RLS)

RLS is enabled on **all** tables.

| Table | Read (select) | Write |
|---|---|---|
| `school_classes`, `subjects`, `sessions`, `institution_rules`, `profiles` | all logged-in users | rules: director only (update); profiles: owner or director |
| `enrollments` | own rows; teacher: classes they teach; director: all | — |
| `attendance_records` | own (student); own sessions (teacher); all (director) | **insert**: student for self, enrolled, `pending` only; teacher/director for enrolled students of their session. **update**: student only while `pending`; teacher on own sessions; director all |
| `claims` | own (student); own sessions (teacher); all (director) | **insert**: student, own record, `pending`. **update**: teacher only if `pending` → teacher statuses; director only if `pending`/`escalated` → director statuses |
| `audit_log` | own actions; director all | **nobody** (only triggers write) |

### 11.3 Column-level grants

`UPDATE` is granted only on business columns. Example: a teacher **cannot** change `student_id` or `session_id` of a record.

```sql
grant update (status, validation, validated_by, validated_at, note, late_minutes)
  on public.attendance_records to authenticated;
grant update (status, decided_by, decided_at, decision_note) on public.claims to authenticated;
grant update (value, updated_by, updated_at) on public.institution_rules to authenticated;
```

### 11.4 Anti-fake protections

- `validated_by` is always overwritten by the DB with `auth.uid()` (`stamp_validation`).
- `decided_by` must equal `auth.uid()` (RLS `with check`).
- `audit_log` cannot be written by users. `audit_write()` is `security definer`.
- After a role change, the user must log in again (the JWT carries the role).

---

## 12. Screens and navigation

`AppShell` shows a header (name, role, mode, logout) and a bottom `NavigationBar`.
The tabs depend on the role:

| Student | Teacher | Director |
|---|---|---|
| Accueil (`StudentHomeScreen`) | Validation (`TeacherHomeScreen`) | Supervision (`DirectorHomeScreen`) |
| Emploi du temps | Emploi du temps | Emploi du temps |
| Réclamations | Réclamations | Validation |
| Audit | Audit | Réclamations |
| | | Règles (`RulesScreen`) |
| | | Audit |

```mermaid
flowchart LR
    Login[LoginScreen] -->|signIn ok| Shell[AppShell]
    Shell --> Home[Home tab<br/>by role]
    Shell --> TT[TimetableScreen]
    Shell --> CL[ClaimsScreen]
    Shell --> AU[AuditScreen]
    Shell --> RU[RulesScreen<br/>director]
    TT -->|tap a session| SD[SessionDetailScreen]
    Home -->|tap a record| SD
    SD -->|student| Declare[Choose status<br/>+ late minutes dialog<br/>+ contest button]
    SD -->|teacher| Roster[Class roster<br/>mark / validate / reject]
    SD -->|director| RO[Roster read-only]
    AU -->|tap entry| Dlg[Detail dialog<br/>AuditSummary changes]
    Shell -->|Déconnexion| Login
```

What each screen shows:

- **StudentHome** — attendance rate, counts, history with filter, alert if over `max_absences`.
- **TeacherHome** — list of pending declarations of own sessions, validate/reject buttons.
- **DirectorHome** — metric cards, bars (present/absent/late/excused), students over the limit, claim counters.
- **Timetable** — sessions of a selected day.
- **SessionDetail** — student: declare + contest; teacher: full roster from `enrollments`.
- **Claims** — list of claims; actions depend on role (accept / reject / escalate).
- **Rules** — director edits the values.
- **Audit** — history, shown as readable French text by `AuditSummary` (e.g. "Validation : En attente → Validé").

---

## 13. Demo mode vs Supabase mode

| | Supabase mode (default) | Demo mode (`--dart-define=DEMO=true`) |
|---|---|---|
| Repository | `SupabaseAttendanceRepository` | `DemoAttendanceRepository` |
| Data | Cloud PostgreSQL | In memory, reset on restart |
| Login | Real email/password | Choose a profile, password `demo1234` (min 6 chars) |
| Rules check | RLS + triggers | Same rules re-coded in Dart |
| Used by tests | No | Yes |

Demo data: classes "2nde A", "1ère B"; students Lina Benali, Karim Sassi, Nour Gharbi;
teachers Mme Chatbouri, M. Ferjani; director M. Directeur.

The demo repository copies the database rules on purpose (comments say "Same rules as …sql").
So the tests check the same behaviour as the real backend.

---

## 14. Tests and CI

### Tests (`flutter test`)

| File | What it checks |
|---|---|
| `workflow_test.dart` | Enum ↔ DB values; declare → pending; student cannot edit validated; teacher validates + director decides escalated claim; accepted claim → excused; rejected claim keeps absence; final decision cannot be changed; only approved absence can be contested; one claim per record; class members from enrollments; every write audited; role from `app_metadata`; account without role refused; absence limit alert; student stats |
| `widget_test.dart` | Demo login opens student dashboard; no overflow on small phone for every role and every screen |
| `audit_summary_test.dart` | Audit text: validation, correction, new declaration, claims/rules titles, old row format |

### CI (`.github/workflows/ci.yml`)

On every push to `master` and every pull request:

1. `flutter pub get`
2. `dart format --set-exit-if-changed` (format check)
3. `flutter analyze`
4. `flutter test`
5. `flutter build web --release`

---

## 15. How to run

```bash
flutter pub get

# Supabase mode
flutter run -d chrome

# Demo mode (no backend)
flutter run -d chrome --dart-define=DEMO=true

# Other Supabase project
flutter run -d chrome --dart-define=SUPABASE_URL=https://<ref>.supabase.co --dart-define=SUPABASE_KEY=<publishable-key>
```

Database setup:

1. Run the 4 migrations in order (SQL Editor).
2. (Optional) run `supabase/seed.sql`.
3. Before a demo, run `supabase/refresh_demo_dates.sql` (moves seed sessions to today).
4. Give each user a role in `app_metadata`:

```sql
update auth.users
set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"role":"teacher"}'::jsonb
where email = 'teacher@demo.school';
```

5. Add a row in `profiles`, and for students a row in `enrollments`.

---

## 16. Glossary (French → English)

| French (UI / code) | English |
|---|---|
| Assiduité | Attendance |
| Séance | Class session |
| Émargement | Attendance sheet / roster |
| Emploi du temps | Timetable |
| Déclaration | Declaration (attendance record) |
| Retard | Late |
| Excusé | Excused |
| En attente | Pending |
| Validé / Rejeté | Approved / Rejected |
| Réclamation | Claim (contest) |
| Escalader / Transmis au directeur | Escalate / Sent to the director |
| Règlement intérieur | School rules |
| Journal d'audit | Audit log |
| Supervision | Overview dashboard |

---

## 17. Limits and ideas

Things a reviewer may ask about:

- **Session status** (`scheduled/open/closed`) is shown, but it does not block declarations.
- **Audit log** in Supabase mode loads only the last 200 entries.
- **Stats** are computed in the app from all visible records. For a big school, a SQL view or RPC would be faster.
- **Claim delay** is checked twice: in the app (`AttendanceProvider.submitClaim`) and in the DB (`check_claim_allowed`). The DB check is the real one.
- **`profiles.class_id`** is deprecated. Class membership comes only from `enrollments`.
- **Demo repository** logs a re-declaration as `INSERT` (the DB logs it as `UPDATE`).
- **No real-time**: data reloads after each action or on pull-to-refresh. Supabase Realtime could push changes live.
- **No push notifications** for "your claim was decided" or "you passed the absence limit".
