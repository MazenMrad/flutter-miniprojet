import 'package:absence_management/models/audit_summary.dart';
import 'package:absence_management/models/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String names(String id) => switch (id) {
    '22222222-2222-2222-2222-222222222221' => 'Lina Benali',
    '33333333-3333-3333-3333-333333333331' => 'Mme Chatbouri',
    _ => 'Inconnu',
  };
  String sessions(String id) => 'Mathématiques, 30 nov. 2026 08:00 – 10:00';

  AuditSummary summarize(
    String type,
    String action,
    Map<String, dynamic> details,
  ) => AuditSummary.of(
    AuditEntry(
      id: '1',
      entityType: type,
      entityId: 'x',
      action: action,
      details: details,
      createdAt: DateTime(2026, 11, 30, 23, 17),
    ),
    profileName: names,
    sessionLabel: sessions,
  );

  // Same row as in the audit dialog screenshot (teacher validates Lina).
  const before = {
    'id': '77777777-7777-7777-7777-777777777771',
    'note': null,
    'source': 'student',
    'status': 'present',
    'session_id': '66666666-6666-6666-6666-666666666661',
    'student_id': '22222222-2222-2222-2222-222222222221',
    'validation': 'pending',
    'late_minutes': null,
    'validated_at': null,
    'validated_by': null,
  };
  final after = {
    ...before,
    'validation': 'approved',
    'validated_at': '2026-11-30T22:17:10.806+00:00',
    'validated_by': '33333333-3333-3333-3333-333333333331',
  };

  test('a validation shows only the validation change, with names', () {
    final s = summarize('attendance_records', 'UPDATE', {
      'old': before,
      'new': after,
    });
    expect(s.title, 'Validation de présence');
    expect(s.subject, [
      'Mathématiques, 30 nov. 2026 08:00 – 10:00',
      'Étudiant : Lina Benali',
    ]);
    expect(s.changes, hasLength(1));
    expect(s.changes.single.label, 'Validation');
    expect(s.changes.single.before, 'En attente');
    expect(s.changes.single.after, 'Validé');
  });

  test('a status change is a correction', () {
    final s = summarize('attendance_records', 'UPDATE', {
      'old': {...after},
      'new': {...after, 'status': 'excused', 'note': 'Réclamation acceptée'},
    });
    expect(s.title, 'Correction de présence');
    expect(s.changes.map((c) => '${c.label}: ${c.before} → ${c.after}'), [
      'Statut: Présent → Excusé',
      'Note: — → Réclamation acceptée',
    ]);
  });

  test('a new declaration lists its values', () {
    final s = summarize('attendance_records', 'INSERT', {
      'new': {...before, 'status': 'late', 'late_minutes': 20},
    });
    expect(s.title, 'Déclaration de présence');
    expect(s.changes.map((c) => '${c.label}: ${c.after}'), [
      'Statut: Retard',
      'Validation: En attente',
      'Retard: 20 min',
    ]);
  });

  test('claims and rules get their own titles', () {
    final claim = summarize('claims', 'UPDATE', {
      'old': {'status': 'escalated', 'student_id': before['student_id']},
      'new': {
        'status': 'director_approved',
        'student_id': before['student_id'],
        'decision_note': 'Certificat accepté',
      },
    });
    expect(claim.title, 'Décision sur une réclamation');
    expect(claim.changes.first.after, 'Accepté par le directeur');

    final rule = summarize('institution_rules', 'UPDATE', {
      'old': {'key': 'max_absences', 'value': '4'},
      'new': {
        'key': 'max_absences',
        'value': '5',
        'description': 'Absences tolérées par trimestre',
      },
    });
    expect(rule.title, 'Règle modifiée');
    expect(rule.changes.single.before, '4');
    expect(rule.changes.single.after, '5');
  });

  test('older flat rows and empty demo rows still work', () {
    final flat = summarize('attendance_records', 'INSERT', {...before});
    expect(flat.title, 'Déclaration de présence');
    expect(flat.subject.last, 'Étudiant : Lina Benali');

    final demo = summarize('claim', 'INSERT', const {});
    expect(demo.title, 'Réclamation déposée');
    expect(demo.changes, isEmpty);
  });
}
