import 'dart:async';

import 'package:checkmate/screens/answer_sheet_upload_screen.dart';
import 'package:checkmate/services/omr_processor.dart';
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Item = ({String answer, String? key, double confidence});
typedef _Part = ({String name, String type, List<_Item> items});

const _longName =
    'DE LA CRUZ, ALEXANDER CHRISTOPHER EMILIANO VALENTINO SANTIAGO';
const _roster = <Map<String, dynamic>>[
  {
    'id': 7,
    'name': _longName,
    'student_number': '0000000007',
    'section': 'TEST-A',
  },
];

_Item _item(String answer, {String? key, double confidence = 0.95}) =>
    (answer: answer, key: key, confidence: confidence);

_Part _part(List<_Item> items, {String type = 'multiple_choice'}) => (
  name: switch (type) {
    'true_false' => 'Part II: True or False',
    'identification' => 'Part III: Identification',
    _ => 'Part I: Multiple Choice',
  },
  type: type,
  items: items,
);

Future<void> _openReview(
  WidgetTester tester,
  List<_Part> parts, {
  Size size = const Size(1024, 860),
  bool dark = false,
  double textScale = 1,
  String? lockedSection,
  List<Map<String, dynamic>> roster = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetViewInsets);

  final sections = [
    for (final part in parts)
      <String, dynamic>{
        'section_name': part.name,
        'question_type': part.type,
        'question_count': part.items.length,
        'default_points': 1,
        'questions': [
          for (final (index, item) in part.items.indexed)
            {
              'question_number': index + 1,
              'points': 1,
              'correct_answer': ?item.key,
            },
        ],
      },
  ];
  final result = OMRProcessingResult(
    sections: [
      for (final part in parts)
        OMRSectionResult(
          sectionName: part.name,
          sectionType: part.type,
          questionCount: part.items.length,
          answers: [
            for (final (index, item) in part.items.indexed)
              OMRAnswer(
                questionNumber: index + 1,
                answer: item.answer,
                confidence: item.confidence,
              ),
          ],
        ),
    ],
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: CmTheme.light,
      darkTheme: CmTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: AnswerSheetUploadScreen.inline(
          examId: null,
          exam: {
            'title': 'Practice Assessment',
            'subject_code': 'TEST100',
            'subject_name':
                'Application Development and Emerging Technologies for '
                'Collaborative and Accessible Information Systems',
            'selected_section': ?lockedSection,
          },
          sections: sections,
          students: roster,
          entryBuilder: (_, _) => const SizedBox.shrink(),
          scannerCardBuilder: (_) => const SizedBox.shrink(),
          onBusyChanged: null,
          cameraAvailable: false,
          useWideStatusLayout: false,
          enabled: true,
          onViewInMySubjects: null,
        ),
      ),
    ),
  );
  final state = tester.state<State<AnswerSheetUploadScreen>>(
    find.byType(AnswerSheetUploadScreen),
  );
  // Enter through the scan-result handoff with the real dialog and scoring code.
  unawaited(AnswerSheetUploadScreen.openVerificationForTesting(state, result));
  await tester.pumpAndSettle();
}

Finder get _bodyScroll => find
    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
    .first;

Finder _circle(String option) => find.ancestor(
  of: find.text(option),
  matching: find.byWidgetPredicate(
    (widget) => widget is Material && widget.shape is CircleBorder,
  ),
);

Finder _bubbleButton(String option) =>
    find.ancestor(of: _circle(option), matching: find.byType(TextButton));

Finder get _confirm =>
    find.widgetWithText(FilledButton, 'Confirm & Record Score');

bool _canConfirm(WidgetTester tester) =>
    tester.widget<FilledButton>(_confirm).onPressed != null;

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    180,
    scrollable: _bodyScroll,
    maxScrolls: 70,
  );
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  final cancel = find.widgetWithText(TextButton, 'Cancel');
  await tester.ensureVisible(cancel);
  await tester.pumpAndSettle();
  await tester.tap(cancel);
  await tester.pumpAndSettle();
  expect(find.text('Live Verified Score'), findsNothing);
}

void _expectBubble(
  WidgetTester tester,
  String option, {
  required Color fill,
  required Color stroke,
  double? strokeWidth,
  Color? ink,
}) {
  final circle = _circle(option);
  expect(circle, findsOneWidget);
  final material = tester.widget<Material>(circle);
  final border = material.shape! as CircleBorder;
  expect(material.color, fill);
  expect(border.side.color, stroke);
  if (strokeWidth != null) expect(border.side.width, strokeWidth);
  final letterStyle = tester.widget<Text>(find.text(option)).style!;
  if (ink != null) {
    expect(letterStyle.color, ink);
  }
  expect(letterStyle.fontSize, 12);
  expect(letterStyle.fontWeight, FontWeight.w700);
  expect(tester.getSize(circle), const Size.square(32));
  expect(tester.getSize(_bubbleButton(option)), const Size.square(48));
}

void main() {
  testWidgets('multiple-choice cards are about 80 logical pixels tall', (
    tester,
  ) async {
    await _openReview(tester, [
      _part([_item('B', key: 'B'), _item('C', key: 'C')]),
    ]);
    final firstQuestion = find.text('Q1');
    final secondQuestion = find.text('Q2');
    await _reveal(tester, secondQuestion);

    final rowPitch =
        tester.getTopLeft(secondQuestion).dy -
        tester.getTopLeft(firstQuestion).dy;
    expect(rowPitch - CmTheme.spaceSm, closeTo(80, 5));
    expect(find.text('Answer Key: B'), findsOneWidget);
    expect(find.text('Answer Key: C'), findsOneWidget);
    await _close(tester);
  });

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('wrong, key, correct and deselected bubbles in $mode mode', (
      tester,
    ) async {
      await _openReview(tester, [
        _part([_item('A', key: ' b ')]),
      ], dark: dark);
      await _reveal(tester, _circle('A'));
      final surface = dark ? CmTheme.surfaceDark : CmTheme.surfaceWhite;
      final neutralStroke = dark
          ? CmTheme.hairlineDividerDark
          : CmTheme.hairlineDivider;
      expect(find.text('95% Confident'), findsOneWidget);
      expect(_canConfirm(tester), isTrue);
      expect(find.text('0 / 1'), findsOneWidget);
      _expectBubble(
        tester,
        'A',
        fill: CmTheme.redDanger,
        stroke: CmTheme.redDanger,
        ink: CmTheme.verificationIncorrectFillInk,
      );
      _expectBubble(
        tester,
        'B',
        fill: surface,
        stroke: CmTheme.emeraldSuccess,
        strokeWidth: 3,
        ink: dark ? CmTheme.emeraldSuccess : CmTheme.successInk,
      );
      _expectBubble(tester, 'C', fill: surface, stroke: neutralStroke);
      _expectBubble(tester, 'D', fill: surface, stroke: neutralStroke);

      final bTarget = tester.getRect(_bubbleButton('B'));
      await tester.tapAt(bTarget.centerLeft + const Offset(4, 0));
      await tester.pumpAndSettle();
      _expectBubble(
        tester,
        'B',
        fill: CmTheme.emeraldSuccess,
        stroke: CmTheme.emeraldSuccess,
        ink: CmTheme.verificationCorrectFillInk,
      );
      _expectBubble(tester, 'A', fill: surface, stroke: neutralStroke);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);

      await tester.tap(_circle('B'));
      await tester.pumpAndSettle();
      _expectBubble(
        tester,
        'B',
        fill: surface,
        stroke: CmTheme.emeraldSuccess,
        strokeWidth: 3,
      );
      expect(find.text('0 / 1'), findsOneWidget);
      expect(_canConfirm(tester), isTrue);
      await _close(tester);
    });
  }

  testWidgets('a correct low-confidence mark requires review', (tester) async {
    await _openReview(tester, [
      _part([_item('B', key: 'B', confidence: 0.79)]),
    ]);
    await _reveal(tester, _circle('B'));
    _expectBubble(
      tester,
      'B',
      fill: CmTheme.emeraldSuccess,
      stroke: CmTheme.emeraldSuccess,
    );
    expect(find.textContaining('1 bubble detection(s)'), findsOneWidget);
    expect(_canConfirm(tester), isFalse);
    expect(find.text('1 / 1'), findsOneWidget);

    await tester.tap(_circle('A'));
    await tester.pumpAndSettle();
    expect(find.textContaining('bubble detection(s)'), findsNothing);
    expect(find.text('Verified'), findsOneWidget);
    expect(_canConfirm(tester), isTrue);
    expect(find.text('0 / 1'), findsOneWidget);
    _expectBubble(
      tester,
      'A',
      fill: CmTheme.redDanger,
      stroke: CmTheme.redDanger,
    );
    await _close(tester);
  });

  for (final (detected, key, selected, expected) in [
    (' t ', 'TRUE', 'T', 'T'),
    (' false ', 'F', 'F', 'F'),
    ('TRUE', ' false ', 'T', 'F'),
    (' F ', 'T', 'F', 'T'),
  ]) {
    testWidgets('true/false compares "$detected" with "$key"', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _openReview(tester, [
          _part([_item(detected, key: key)], type: 'true_false'),
        ]);
        await _reveal(tester, _circle(selected));
        final color = selected == expected
            ? CmTheme.emeraldSuccess
            : CmTheme.redDanger;
        _expectBubble(tester, selected, fill: color, stroke: color);
        if (selected != expected) {
          _expectBubble(
            tester,
            expected,
            fill: CmTheme.surfaceWhite,
            stroke: CmTheme.emeraldSuccess,
            strokeWidth: 3,
          );
        }
        expect(find.bySemanticsLabel('True'), findsOneWidget);
        expect(find.bySemanticsLabel('False'), findsOneWidget);
        expect(find.text('T (True)'), findsNothing);
        await _close(tester);
      } finally {
        semantics.dispose();
      }
    });
  }

  for (final key in [null, 'Unknown']) {
    testWidgets('a $key answer key leaves a neutral selection', (tester) async {
      await _openReview(tester, [
        _part([_item(' D ', key: key)]),
      ]);
      await _reveal(tester, _circle('D'));
      _expectBubble(
        tester,
        'D',
        fill: CmTheme.mutedFieldFill,
        stroke: CmTheme.navy,
      );
      _expectBubble(
        tester,
        'A',
        fill: CmTheme.surfaceWhite,
        stroke: CmTheme.hairlineDivider,
      );
      await _close(tester);
    });
  }

  for (final (detected, needsReview) in [
    ('Unanswered', false),
    (' Ambiguous ', true),
    ('Multiple', true),
    ('OCR Pending', true),
    ('', false),
  ]) {
    testWidgets('"$detected" leaves every bubble unfilled', (tester) async {
      await _openReview(tester, [
        _part([_item(detected, key: 'C', confidence: 0)]),
      ]);
      await _reveal(tester, _circle('C'));
      for (final opt in ['A', 'B', 'D']) {
        _expectBubble(
          tester,
          opt,
          fill: CmTheme.surfaceWhite,
          stroke: CmTheme.hairlineDivider,
        );
      }
      _expectBubble(
        tester,
        'C',
        fill: CmTheme.surfaceWhite,
        stroke: CmTheme.emeraldSuccess,
        strokeWidth: 3,
      );
      expect(_canConfirm(tester), !needsReview);
      await _close(tester);
    });
  }

  testWidgets('a loaded roster requires a match even with all marks reviewed', (
    tester,
  ) async {
    await _openReview(
      tester,
      [
        _part([_item('A', key: 'B')]),
      ],
      roster: [..._roster, ..._roster],
    );
    expect(_canConfirm(tester), isFalse);

    final roster = find.byType(DropdownButtonFormField<int>);
    await _reveal(tester, roster);
    expect(
      tester.widget<DropdownButtonFormField<int>>(roster).onChanged,
      isNotNull,
    );
    await tester.tap(roster);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(_longName).hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.text('Matched in Section'), findsOneWidget);
    expect(_canConfirm(tester), isTrue);
    expect(find.text('0 / 1'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('an empty locked section blocks confirmation', (tester) async {
    await _openReview(tester, [
      _part([_item('A', key: 'A')]),
    ], lockedSection: 'TEST-A');
    final sectionField = find.byWidgetPredicate(
      (widget) => widget is EditableText && widget.controller.text == 'TEST-A',
    );
    await _reveal(tester, sectionField);
    expect(tester.widget<EditableText>(sectionField).readOnly, isTrue);
    expect(find.byType(DropdownButtonFormField<int>), findsNothing);
    expect(_canConfirm(tester), isFalse);
    await _close(tester);
  });

  testWidgets(
    'identification review still uppercases edits and updates score',
    (tester) async {
      await _openReview(tester, [
        _part([
          _item('OCR Pending', key: 'FLUTTER', confidence: 0),
        ], type: 'identification'),
      ]);
      final input = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'TYPE ANSWER IN CAPITAL LETTERS',
      );
      await _reveal(tester, input);
      expect(_canConfirm(tester), isFalse);
      await tester.enterText(input, 'flutter');
      await tester.pumpAndSettle();
      expect(find.text('FLUTTER'), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(_canConfirm(tester), isTrue);
      await _close(tester);
    },
  );

  testWidgets(
    'desktop header moves into the scroll body when the keyboard opens',
    (tester) async {
      await _openReview(tester, [
        _part([
          _item('OCR Pending', key: 'FLUTTER', confidence: 0),
        ], type: 'identification'),
      ]);
      final heading = find.text('Verify Student Answers & Scanning Details');
      final inlineHeading = find.descendant(
        of: find.byType(ListView),
        matching: heading,
      );
      final name = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'SURNAME, FIRST NAME',
      );
      expect(heading, findsOneWidget);
      expect(inlineHeading, findsNothing);
      await _reveal(tester, name);
      await tester.tap(name);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 360);
      await tester.pumpAndSettle();

      final editor = find.descendant(
        of: name,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
      expect(name.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(_confirm).dy, lessThanOrEqualTo(500));
      expect(tester.takeException(), isNull);

      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(inlineHeading, findsNothing);
      await _close(tester);
    },
  );

  for (final width in [360.0, 390.0, 640.0, 860.0, 1024.0]) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets(
        '$width px $mode review scrolls with larger type and keyboard',
        (tester) async {
          const height = 780.0;
          const keyboardHeight = 326.0;
          await _openReview(
            tester,
            [
              _part(List.generate(24, (_) => _item('A', key: 'B'))),
              _part([_item('TRUE', key: 'F')], type: 'true_false'),
              _part([
                _item('OCR Pending', key: 'FLUTTER', confidence: 0),
              ], type: 'identification'),
            ],
            size: Size(width, height),
            textScale: 2,
            dark: dark,
            lockedSection: 'TEST-A',
            roster: _roster,
          );
          expect(
            width < 640 ? find.byType(BottomSheet) : find.byType(Dialog),
            findsOneWidget,
          );
          final roster = find.byType(DropdownButtonFormField<int>);
          await _reveal(tester, roster);
          await tester.tap(roster);
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining(_longName).hitTestable().last);
          await tester.pumpAndSettle();

          await _reveal(tester, find.text('Part II: True or False'));
          final input = find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.hintText == 'TYPE ANSWER IN CAPITAL LETTERS',
          );
          await _reveal(tester, input);
          await tester.tap(input);
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding(
            bottom: keyboardHeight,
          );
          await tester.pumpAndSettle();

          final editable = find.descendant(
            of: input,
            matching: find.byType(EditableText),
          );
          expect(
            tester.widget<EditableText>(editable).focusNode.hasFocus,
            isTrue,
          );
          expect(tester.getCenter(input).dy, lessThan(height - keyboardHeight));
          expect(
            tester.getBottomRight(_confirm).dy,
            lessThanOrEqualTo(height - keyboardHeight),
          );
          expect(input.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          await _close(tester);
        },
      );
    }
  }
}
