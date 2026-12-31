import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'package:checkmate/screens/teacher_analytics_panel.dart';
import 'package:checkmate/services/teacher_analytics.dart';
import 'package:checkmate/services/teacher_analytics_excel.dart';
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const classes = <AnalyticsJson>[
  {
    'id': 1,
    'section': 'BSIT31B',
    'subject': {
      'id': 10,
      'code': 'CITE1008',
      'name': 'Application Development and Emerging Technologies',
    },
  },
  {
    'id': 2,
    'section': 'BSIT31A',
    'subject': {
      'id': 10,
      'code': 'CITE1008',
      'name': 'Application Development and Emerging Technologies',
    },
  },
  {
    'id': 3,
    'section': 'BSIT32A',
    'subject': {
      'id': 11,
      'code': 'INTE1024',
      'name': 'Event-Driven Programming',
    },
  },
];
const exams = <AnalyticsJson>[
  {
    'id': 9,
    'class_id': 1,
    'class_ids': [1, 2],
    'title': 'Midterm Examination',
  },
  {'id': 8, 'class_id': 1, 'title': 'Manual', 'creation_mode': 'manual'},
  {'id': 7, 'class_id': 3, 'title': 'Final Examination'},
];
AnalyticsJson paper(int id, int group, int score, {bool details = true}) => {
  'student_id': id,
  'student': {'class_id': group},
  'score': score,
  'max_score': 100,
  'status': 'completed',
  'answers': <AnalyticsJson>[
    if (details)
      for (int i = 1; i < 9; i++)
        {
          'question_id': i,
          'question_number': i,
          'section_name': 'Part I',
          'question_text':
              'Question $i with some extra content to check wrapping',
          'correct_answer': 'A',
          'recognized_answer': id == 1 ? 'B' : 'A',
          'is_correct': id != 1,
          'verification_status': 'verified',
        },
  ],
};
final sample = <int, List<AnalyticsJson>>{
  9: [paper(1, 1, 80), paper(2, 2, 90)],
  7: [paper(3, 3, 40)],
  8: [paper(4, 1, 100)],
};

Future<void> mount(
  WidgetTester t,
  double width, {
  bool dark = false,
  double scale = 1,
  Map<int, List<AnalyticsJson>>? data,
  Future<void> Function()? reload,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 1200);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: dark ? CmTheme.dark : CmTheme.light,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 1200),
            textScaler: TextScaler.linear(scale),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: TeacherAnalyticsPanel(
              classes: classes,
              exams: exams,
              attemptsByExam: data ?? sample,
              onRefresh: reload ?? () async {},
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f.first);
  await t.pumpAndSettle();
  await t.tap(f.first);
  await t.pumpAndSettle();
}

void main() {
  for (final width in <double>[320, 390, 600, 752, 900, 1150]) {
    testWidgets('Responsive layout $width', (t) async {
      await mount(
        t,
        width,
        dark: width == 390 || width == 900,
        scale: width == 320 ? 1.25 : 1,
      );
      expect(find.text('70%'), findsOneWidget);
      expect(find.text('Score distribution'), findsOneWidget);
      expect(find.text('Item difficulty'), findsOneWidget);
      expect(t.takeException(), isNull);
      if (width < 752) {
        await tap(t, find.text('Item difficulty'));
      }
      expect(find.text('Questions'), findsOneWidget);
      await tap(t, find.text('View all'));
      await tap(t, find.text('Q1'));
      expect(find.text('Common incorrect answers'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'Desktop filters use assigned classes and clear dependent selections',
    (t) async {
      int calls = 0;
      await mount(
        t,
        1140,
        reload: () async {
          calls++;
        },
      );
      await tap(t, find.byType(DropdownButton<int>).at(1));
      await tap(t, find.text('CITE1008 · BSIT31A').last);
      expect(find.text('90%'), findsWidgets);
      expect(
        find.text('No incorrect responses among the scored items.'),
        findsOneWidget,
      );
      await tap(t, find.byTooltip('Reset filters'));
      expect(find.text('70%'), findsOneWidget);
      await tap(t, find.byTooltip('Refresh analytics'));
      expect(calls, 1);
    },
  );
  testWidgets('Mobile filters apply only on confirmation', (t) async {
    await mount(t, 390, dark: true);
    await tap(t, find.text('All examinations'));
    await tap(t, find.byType(DropdownButton<int>).first);
    await tap(t, find.text('INTE1024 · Event-Driven Programming').last);
    await tap(t, find.text('Apply filters'));
    expect(find.text('40%'), findsWidgets);
    await tap(t, find.text('All examinations'));
    await tap(t, find.text('Reset'));
    await tap(t, find.byTooltip('Close'));
    expect(find.text('40%'), findsWidgets);
  });
  testWidgets('Empty and score-only cases', (t) async {
    await mount(t, 1110, data: {});
    expect(find.textContaining('No completed scanned'), findsOneWidget);
    await mount(
      t,
      1110,
      data: {
        9: [paper(1, 1, 60, details: false)],
      },
    );
    expect(
      find.textContaining('no finalized question responses'),
      findsOneWidget,
    );
  });
  Map<String, XmlDocument> workbook(Map<int, List<AnalyticsJson>> data) {
    final summary = TeacherAnalyticsSummary.fromAttempts(
      examTitles: {9: 'Midterm'},
      classIds: {1},
      attemptsByExam: data,
    );
    final bytes = teacherAnalyticsExcel(
      summary,
      subject: '=formula & <CITE> ñ\u0002',
      section: 'A, "B"',
      examination: 'Midterm',
    );
    final zip = ZipDecoder().decodeBytes(bytes, verify: true);
    return {
      for (final file in zip.files)
        file.name: XmlDocument.parse(utf8.decode(file.content)),
    };
  }

  XmlElement cell(XmlDocument sheet, String ref) =>
      sheet.findAllElements('c').singleWhere((e) => e.getAttribute('r') == ref);
  double number(XmlDocument sheet, String ref) =>
      double.parse(cell(sheet, ref).findElements('v').single.innerText);
  test(
    'Excel exports selected numbers, filterable details and literal labels',
    () {
      final parts = workbook(sample);
      expect(
        parts['xl/workbook.xml']!
            .findAllElements('sheet')
            .map((e) => e.getAttribute('name')),
        ['Summary', 'Questions'],
      );
      final s = parts['xl/worksheets/sheet1.xml']!,
          q = parts['xl/worksheets/sheet2.xml']!;
      expect(cell(s, 'C5').innerText, '=formula & <CITE> ñ');
      expect(cell(s, 'C5').findElements('f'), isEmpty);
      expect(cell(s, 'C6').innerText, 'A, "B"');
      expect(number(s, 'B11'), 0.8);
      expect(number(s, 'G11'), 1);
      expect(number(s, 'H11'), 8);
      expect(number(s, 'G17'), 8);
      expect(
        cell(s, 'G17').findElements('f').single.innerText,
        r'COUNTIF(Questions!D$6:D$13,F17)',
      );
      expect(
        q.findAllElements('autoFilter').single.getAttribute('ref'),
        'B5:N13',
      );
      expect(number(q, 'E6'), 1.0);
      expect(number(q, 'H6'), 1);
      expect(number(q, 'M6'), 9);
      expect(cell(q, 'J6').innerText, 'A');
      expect(q.toXmlString(), isNot(contains('Final Examination')));
    },
  );
  test('Excel handles score-only scans without reporting zero error rate', () {
    final parts = workbook({
      9: [paper(1, 1, 60, details: false)],
    });
    final s = parts['xl/worksheets/sheet1.xml']!,
        q = parts['xl/worksheets/sheet2.xml']!;
    expect(number(s, 'B11'), 0.6);
    expect(number(s, 'H11'), 0);
    expect(cell(s, 'F11').innerText, 'n.a.');
    expect(q.findAllElements('autoFilter'), isEmpty);
    expect(q.toXmlString(), contains('No finalized question responses'));
  });
}
