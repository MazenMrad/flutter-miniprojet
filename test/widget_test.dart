import 'package:absence_management/main.dart';
import 'package:absence_management/models/enums.dart';
import 'package:absence_management/services/demo_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('demo login opens the student dashboard', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(AbsenceApp(repository: DemoAttendanceRepository()));
    await tester.pumpAndSettle();

    expect(find.text('Assiduité'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);

    await _login(tester, AppRole.student);

    expect(find.text('Mon assiduité'), findsOneWidget);
    expect(find.text('Emploi du temps'), findsWidgets);
  });

  testWidgets('timetable fits a small phone screen without overflow', (
    WidgetTester tester,
  ) async {
    _smallPhone(tester);
    await tester.pumpWidget(AbsenceApp(repository: DemoAttendanceRepository()));
    await tester.pumpAndSettle();
    await _login(tester, AppRole.teacher);

    await tester.tap(
      find.widgetWithText(NavigationDestination, 'Emploi du temps'),
    );
    await tester.pumpAndSettle();

    // Today's demo sessions are listed, and the selected day still shows its
    // number (no checkmark hiding it).
    expect(find.text('Mathématiques'), findsWidgets);
    expect(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is ChoiceChip && w.selected),
        matching: find.text('${DateTime.now().day}'),
      ),
      findsOneWidget,
    );
  });

  // Every tab of every role on a small phone: any overflow fails the test.
  const tabsByRole = {
    AppRole.student: ['Accueil', 'Emploi du temps', 'Réclamations', 'Audit'],
    AppRole.teacher: ['Validation', 'Emploi du temps', 'Réclamations', 'Audit'],
    AppRole.director: [
      'Supervision',
      'Emploi du temps',
      'Validation',
      'Réclamations',
      'Règles',
      'Audit',
    ],
  };

  for (final MapEntry(key: role, value: tabs) in tabsByRole.entries) {
    testWidgets('${role.name}: every screen fits a small phone', (
      tester,
    ) async {
      _smallPhone(tester);
      await tester.pumpWidget(
        AbsenceApp(repository: DemoAttendanceRepository()),
      );
      await tester.pumpAndSettle();
      await _login(tester, role);

      for (final tab in tabs) {
        await tester.tap(find.widgetWithText(NavigationDestination, tab));
        await tester.pumpAndSettle();
      }

      // Also open a session detail page from the timetable.
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'Emploi du temps'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mathématiques').first);
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
    });
  }
}

/// Logs in like a user does in demo mode: pick the profile, type the password.
Future<void> _login(WidgetTester tester, AppRole role) async {
  if (role != AppRole.student) {
    await tester.tap(find.byType(DropdownButtonFormField<AppRole>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(role.label).last);
    await tester.pumpAndSettle();
  }
  await tester.enterText(
    find.byType(TextFormField).at(0),
    '${role == AppRole.director ? 'director' : role.name}@demo.school',
  );
  await tester.enterText(find.byType(TextFormField).at(1), 'demo1234');
  await tester.tap(find.text('Se connecter'));
  await tester.pumpAndSettle();
}

void _smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
