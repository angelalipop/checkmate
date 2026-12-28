import 'package:checkmate/services/curriculum_file_parser.dart';
import 'package:checkmate/services/curriculum_template.dart';
import 'package:checkmate/services/school_period.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('The SHS guide imports three terms for both grade levels', () {
    final parsed = CurriculumFileParser.parse(
      CurriculumTemplate.buildXlsx(shs: true),
      CurriculumTemplate.fileNameFor(shs: true),
      shs: true,
    );
    expect(parsed.problems, isEmpty);
    for (final grade in [1, 2]) {
      final terms = parsed.rows
          .where((r) => r['year_level'] == grade)
          .map((r) => r['term'])
          .toSet();
      expect(terms, {1, 2, 3});
    }
  });
  test('The College guide still uses two semesters', () {
    final parsed = CurriculumFileParser.parse(
      CurriculumTemplate.buildXlsx(),
      CurriculumTemplate.fileNameFor(shs: false),
    );
    expect(parsed.problems, isEmpty);
    expect(parsed.rows.map((r) => r['term']).toSet(), {1, 2});
  });
  test('Same year is valid and reversed or skipped years are invalid', () {
    expect(SchoolPeriod.validYear('2026-2026'), isTrue);
    expect(SchoolPeriod.validYear('2026-2027'), isTrue);
    expect(SchoolPeriod.validYear('2026-2025'), isFalse);
    expect(SchoolPeriod.validYear('2026-2028'), isFalse);
  });
  test('SHS and College can start and lock independently', () {
    addTearDown(SchoolPeriod.clear);
    SchoolPeriod.accept({
      'year': '2026-2026',
      'level': 'shs',
      'term': 3,
      'today': '2026-02-01',
      'years': <Map<String, dynamic>>[
        {
          'school_year': '2026-2026',
          'open1': '2026-01-03',
          'close1': '2026-01-31',
          'start1': '2026-02-10',
          'end1': '2026-07-07',
          'shs_start1': '2026-01-29',
          'shs_end1': '2026-04-30',
          'shs_start3': '2026-09-01',
          'shs_end3': '2026-12-09',
        },
      ],
      'unconfigured': <String>[],
    });
    expect(SchoolPeriod.lockedFor(false), isFalse);
    expect(SchoolPeriod.lockedFor(true), isTrue);
    expect(SchoolPeriod.forProgram(false), 1);
    expect(SchoolPeriod.forProgram(true), 3);
    expect(SchoolPeriod.scheduled('2026-2026', false, 3), isFalse);
    expect(SchoolPeriod.active('2026-2026', 1, shs: true), isTrue);
    expect(SchoolPeriod.active('2026-2026', 1, shs: false), isFalse);
  });
}
