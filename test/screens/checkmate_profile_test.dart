import 'package:checkmate/screens/teacher_profile_hub.dart';
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(WidgetTester tester, double width, {bool dark = false}) async {
    await tester.binding.setSurfaceSize(Size(width, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: dark ? CmTheme.dark : CmTheme.light,
      home: Scaffold(body: Align(
        alignment: Alignment.bottomLeft,
        child: Builder(builder: (context) => TextButton(
          child: const Text('Teacher menu'),
          onPressed: () async {
            final start = await showTeacherMenu(context, 'Alex Test', null);
            if (!context.mounted || start == null) return;
            await Navigator.push<bool>(context, MaterialPageRoute<bool>(
              builder: (_) => TeacherProfileHub(name: 'Alex Test', start: start),
            ));
          },
        )),
      )),
    ));
    await tester.tap(find.text('Teacher menu'));
    await tester.pumpAndSettle();
    expect(find.text('Log out'), findsOneWidget);
    expect(find.byType(TeacherProfileHub), findsNothing);
  }

  testWidgets('Desktop settings search and return', (tester) async {
    await open(tester, 1180);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Display name'), findsOneWidget);
    expect(find.text('Homepage'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'theme');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance').first);
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsOneWidget);
    await tester.tap(find.text('Back to app'));
    await tester.pumpAndSettle();
    expect(find.text('Teacher menu'), findsOneWidget);
  });

  testWidgets('Mobile profile, preferences and back navigation', (tester) async {
    await open(tester, 375, dark: true);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Display name'), findsOneWidget);
    expect(find.text('Homepage'), findsNothing);
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    final bg = button.style!.backgroundColor!.resolve({})!;
    final fg = button.style!.foregroundColor!.resolve({})!;
    expect((bg.computeLuminance() + 0.05) / (fg.computeLuminance() + 0.05),
        greaterThanOrEqualTo(4.5));
    await tester.tap(find.byTooltip('All settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grading preferences'));
    await tester.pump();
    expect(find.text('Choose a subject and section. Changes apply only to that scorebook.'), findsOneWidget);
    expect(find.text('Passing rate (%)'), findsNothing);
    await tester.tap(find.byTooltip('All settings'));
    await tester.pumpAndSettle();
    expect(find.text('Search settings'), findsOneWidget);
    await tester.tap(find.text('Back to app'));
    await tester.pumpAndSettle();
    expect(find.text('Teacher menu'), findsOneWidget);
  });
}