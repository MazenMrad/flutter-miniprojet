import 'package:absence_management/models/domain.dart';
import 'package:absence_management/models/enums.dart';

/// One field that changed: "Validation : En attente → Validé".
class AuditChange {
  final String label;
  final String before;
  final String after;

  const AuditChange({
    required this.label,
    required this.before,
    required this.after,
  });
}

/// A human-readable version of an [AuditEntry], built from the raw
/// `details` JSON written by the `audit_write()` trigger.
class AuditSummary {
  final String title;

  /// Context lines, e.g. "Mathématiques, 30 nov. 2026 08:00 – 10:00".
  final List<String> subject;

  /// Only the fields that matter and that actually changed.
  final List<AuditChange> changes;

  const AuditSummary({
    required this.title,
    this.subject = const [],
    this.changes = const [],
  });

  /// [profileName] and [sessionLabel] turn ids into names for display.
  factory AuditSummary.of(
    AuditEntry entry, {
    required String Function(String id) profileName,
    required String Function(String id) sessionLabel,
  }) {
    final details = entry.details;
    // Current trigger format is {new: {...}, old: {...}}; older rows stored
    // the row itself. The demo repository stores nothing.
    final newRow = _map(details['new']) ?? (details.isEmpty ? null : details);
    final oldRow = _map(details['old']);
    final isUpdate = entry.action == 'UPDATE';

    List<AuditChange> changesFor(Map<String, String Function(Object?)> fields) {
      if (newRow == null) return const [];
      final result = <AuditChange>[];
      fields.forEach((key, format) {
        final after = newRow[key];
        final before = oldRow?[key];
        if (isUpdate && before == after) return;
        if (!isUpdate && after == null) return;
        result.add(
          AuditChange(
            label: _labels[key] ?? key,
            before: isUpdate ? format(before) : '—',
            after: format(after),
          ),
        );
      });
      return result;
    }

    final type = entry.entityType;
    if (type.startsWith('attendance')) {
      final changes = changesFor(_recordFields);
      final changed = changes.map((c) => c.label).toSet();
      final title = !isUpdate
          ? 'Déclaration de présence'
          : changed.contains(_labels['validation'])
          ? 'Validation de présence'
          : changed.contains(_labels['status'])
          ? 'Correction de présence'
          : 'Modification de présence';
      return AuditSummary(
        title: title,
        subject: [
          if (newRow?['session_id'] case final String id) sessionLabel(id),
          if (newRow?['student_id'] case final String id)
            'Étudiant : ${profileName(id)}',
        ],
        changes: changes,
      );
    }

    if (type.startsWith('claim')) {
      return AuditSummary(
        title: isUpdate
            ? 'Décision sur une réclamation'
            : 'Réclamation déposée',
        subject: [
          if (newRow?['student_id'] case final String id)
            'Étudiant : ${profileName(id)}',
          if (!isUpdate)
            if (newRow?['reason'] case final String reason) 'Motif : $reason',
        ],
        changes: changesFor(_claimFields),
      );
    }

    if (type.startsWith('institution_rule')) {
      return AuditSummary(
        title: isUpdate ? 'Règle modifiée' : 'Règle créée',
        subject: [
          if (newRow?['description'] case final String d) d,
          if (newRow == null) entry.entityId,
        ],
        changes: changesFor(_ruleFields),
      );
    }

    return AuditSummary(title: '${entry.action} • ${entry.entityType}');
  }

  static Map<String, dynamic>? _map(Object? value) =>
      value is Map ? value.cast<String, dynamic>() : null;

  static String _text(Object? v) =>
      v == null || v.toString().isEmpty ? '—' : v.toString();

  static const _labels = {
    'status': 'Statut',
    'validation': 'Validation',
    'late_minutes': 'Retard',
    'note': 'Note',
    'decision_note': 'Motif de la décision',
    'value': 'Valeur',
  };

  static final _recordFields = <String, String Function(Object?)>{
    'status': (v) => v == null ? '—' : AttendanceStatus.from(v).label,
    'validation': (v) => v == null ? '—' : ValidationStatus.from(v).label,
    'late_minutes': (v) => v == null ? '—' : '$v min',
    'note': _text,
  };

  static final _claimFields = <String, String Function(Object?)>{
    'status': (v) => v == null ? '—' : ClaimStatus.from(v).label,
    'decision_note': _text,
  };

  static final _ruleFields = <String, String Function(Object?)>{'value': _text};
}
