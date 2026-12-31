import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:checkmate/screens/period_email_dialog.dart';
import 'package:checkmate/theme/cm_theme.dart';

void main() {
  for (final width in [320.0, 390.0, 1200.0]) {
    testWidgets('Select, preview and explicitly confirm a section at $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 760);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final test = width == 390;
      final calls = <String>[];
      const recipients = [
        (id: 3, name: 'TEST, MIRA', number: '00003'),
        (id: 4, name: 'SAMPLE, ERIC', number: '00004'),
      ];
      await t.pumpWidget(
        MaterialApp(
          theme: width == 320 ? CmTheme.dark : CmTheme.light,
          home: Scaffold(
            body: PeriodEmailDialog(
              section: 'CITE1008 · BSIT31B',
              initial: 'prelims',
              periods: const {
                'prelims': 'Prelims',
                'midterm': 'Midterm',
                'pre_finals': 'Pre-Finals',
                'finals': 'Finals',
              },
              students: recipients,
              request: (p, id, all, ticket) async {
                calls.add('$p $id $all $ticket');
                final n = test || !all ? 1 : 2;
                return {
                  'all_students': all,
                  'test_mode': test,
                  'eligible': n,
                  'total_students': n,
                  'grading_period': p,
                  'destination': 'm•••@example.test',
                  'grade_summary': '60.86 · GWA 3.00 · Fair · Passed',
                  if (ticket == null) ...{
                    'preview_id': 'approved',
                    'cards': [
                      for (final r in recipients.take(n))
                        {
                          if (!test) 'student_id': r.id,
                          'name': test ? 'Sample student' : r.name,
                          'destination': 'm•••@example.test',
                          'course': 'CITE1008',
                          'groups': [
                            {
                              'heading': 'PT / LAB · 30%',
                              'points': '18.00',
                              'rows': [
                                ['—', '30', '18'],
                              ],
                            },
                          ],
                          'grade': '60.86',
                          'equivalent': '3.00',
                          'status': 'Passed',
                          'rank': 1,
                          'remark': 'Fair',
                        },
                    ],
                  } else
                    'sent': n,
                };
              },
            ),
          ),
        ),
      );
      Future<void> click(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      expect(calls, isEmpty);
      expect(find.text('Whole section'), findsNothing);
      await click(find.text('TEST, MIRA'));
      expect(calls.single, 'prelims 3 false null');
      await click(find.text('Preview email'));
      expect(find.text('60.86'), findsOneWidget);
      await click(find.text('Back'));
      await click(find.byType(Checkbox));
      expect(find.text('Student'), findsNothing);
      expect(calls.last, 'prelims null true null');
      await click(find.byType(DropdownButtonFormField<String>));
      await click(find.text('Midterm').last);
      expect(calls.last, 'midterm null true null');
      await click(find.byType(Checkbox));
      expect(calls.last, 'midterm 3 false null');
      await click(find.byType(Checkbox));
      await click(find.text('Review emails'));
      expect(calls.every((v) => v.endsWith('null')), true);
      if (!test) {
        await click(find.byType(DropdownButtonFormField<int>));
        await click(find.textContaining('SAMPLE, ERIC').last);
        expect(find.textContaining('Hello SAMPLE, ERIC'), findsOneWidget);
      }
      await click(find.text(test ? 'Send test email' : 'Send 2 emails'));
      expect(calls.last, 'midterm null true approved');
      expect(find.text('Email summary'), findsOneWidget);
    });
  }
}
