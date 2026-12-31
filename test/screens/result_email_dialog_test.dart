import 'dart:async';

import 'package:checkmate/screens/result_email_dialog.dart';
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const quiz = {7: 'Prelims · Q1 · Programming basics'};
  const response = {
    'exam_id': 7,
    'test_mode': false,
    'eligible': 2,
    'total_students': 4,
    'skipped_no_email': 1,
    'skipped_duplicate': 1,
    'preview_id': 'reviewed',
  };
  Future<void> show(
    WidgetTester t,
    Future<Map<String, dynamic>> Function(int, String?) fn, {
    String? student,
    bool dark = false,
    Map<int, String> list = quiz,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        theme: dark ? CmTheme.dark : CmTheme.light,
        home: Scaffold(
          body: ResultEmailDialog(
            section: 'INTE1024 · BSIT31A',
            assessments: list,
            student: student,
            request: fn,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'section preview, skips, explicit confirmation and double tap guard',
    (t) async {
      final calls = <String?>[];
      final delivery = Completer<Map<String, dynamic>>();
      await show(t, (exam, ticket) async {
        expect(exam, 7);
        calls.add(ticket);
        if (ticket == null) return response;
        return delivery.future;
      });
      expect(calls, [null]);
      expect(find.text('2 of 4 ready to send'), findsOneWidget);
      expect(find.text('Already sent or in progress'), findsOneWidget);
      final button = find.text('Send 2 emails');
      await t.ensureVisible(button);
      await t.tap(button);
      await t.tap(button);
      await t.pump();
      expect(calls, [null, 'reviewed']);
      delivery.complete({...response, 'sent': 1, 'needs_review': 1});
      await t.pumpAndSettle();
      expect(find.text('1 of 2 accepted by Resend'), findsOneWidget);
      expect(
        find.text('Check delivery in Resend before retrying'),
        findsOneWidget,
      );
      expect(button, findsNothing);
    },
  );
  testWidgets('narrow dark preview for one student labels the test send', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 510));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await show(
      t,
      (exam, ticket) async => {
        ...response,
        'test_mode': true,
        'destination': 'a•••@example.org',
        'eligible': 1,
        'total_students': 1,
        'skipped_duplicate': 0,
        'skipped_no_email': 0,
      },
      student: 'Sample student',
      dark: true,
    );
    expect(find.text('Sample student'), findsOneWidget);
    expect(find.text('Whole section'), findsNothing);
    expect(find.text('Send test email'), findsOneWidget);
    expect(find.textContaining('8/10'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('refresh after error makes another preview only', (t) async {
    var attempts = 0;
    await show(t, (exam, ticket) async {
      expect(ticket, isNull);
      if (++attempts == 1) throw Exception('Preview expired.');
      return {...response, 'eligible': 0};
    });
    await t.tap(find.text('Refresh preview'));
    await t.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('No results ready to send'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('Send email'),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });
  testWidgets('choose assessment before preview', (t) async {
    var calls = 0;
    await show(t, (exam, ticket) async {
      calls++;
      return response;
    }, list: {...quiz, 8: 'Another assessment'});
    expect(calls, 0);
    await t.tap(find.byType(DropdownButtonFormField<int>));
    await t.pumpAndSettle();
    await t.tap(find.text(quiz[7]!).last);
    await t.pumpAndSettle();
    expect(calls, 1);
  });
}
