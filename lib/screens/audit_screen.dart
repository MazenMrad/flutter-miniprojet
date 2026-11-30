import 'package:absence_management/models/audit_summary.dart';
import 'package:absence_management/models/domain.dart';
import 'package:absence_management/providers/attendance_provider.dart';
import 'package:absence_management/widgets/status_chip.dart';
import 'package:absence_management/widgets/theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AttendanceProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Journal d’audit')),
      body: RefreshIndicator(
        onRefresh: data.refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            const Text(
              'Chaque déclaration, validation et décision est tracée.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            if (data.loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (data.audit.isEmpty)
              const EmptyState(
                'Aucune opération enregistrée.',
                icon: Icons.history_toggle_off,
              )
            else
              ...data.audit.map((entry) {
                final summary = _summary(data, entry);
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                      child: Icon(
                        _icon(entry.action),
                        color: AppColors.primary,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      summary.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      [
                        _actor(data, entry),
                        '${formatDate(entry.createdAt)} ${formatTime(entry.createdAt)}',
                        if (summary.changes.isNotEmpty)
                          summary.changes
                              .map((c) => '${c.label} : ${c.after}')
                              .join(', '),
                      ].join('  •  '),
                    ),
                    onTap: () => _showDetail(context, data, entry, summary),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  AuditSummary _summary(AttendanceProvider data, AuditEntry entry) =>
      AuditSummary.of(
        entry,
        profileName: data.profileName,
        sessionLabel: (id) {
          final session = data.sessions.where((s) => s.id == id).firstOrNull;
          if (session == null) return 'Séance';
          return '${data.subjectName(session.subjectId)}, '
              '${formatDate(session.startsAt)} ${session.timeLabel}';
        },
      );

  /// Rows written from the SQL editor or seed scripts have no signed-in user.
  String _actor(AttendanceProvider data, AuditEntry entry) =>
      entry.actorId == null ? 'Système' : data.profileName(entry.actorId!);

  void _showDetail(
    BuildContext context,
    AttendanceProvider data,
    AuditEntry entry,
    AuditSummary summary,
  ) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(summary.title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final line in summary.subject)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(line),
                ),
              Text(
                'Par : ${_actor(data, entry)}, le '
                '${formatDate(entry.createdAt)} à ${formatTime(entry.createdAt)}',
                style: const TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              if (summary.changes.isEmpty)
                const Text('Aucun changement détaillé.')
              else
                for (final change in summary.changes) _ChangeRow(change),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  IconData _icon(String action) => switch (action) {
    'INSERT' => Icons.add_circle_outline,
    'UPDATE' => Icons.edit_outlined,
    'DELETE' => Icons.delete_outline,
    _ => Icons.info_outline,
  };
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow(this.change);

  final AuditChange change;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            change.label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: change.before,
                  style: const TextStyle(color: AppColors.muted),
                ),
                const TextSpan(text: '  →  '),
                TextSpan(
                  text: change.after,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
