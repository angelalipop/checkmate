import 'dart:convert';
import 'package:server/my_subjects/grading_calculator.dart';

const periodNames = {
  'prelims': 'Prelims',
  'midterm': 'Midterm',
  'pre_finals': 'Pre-Finals',
  'finals': 'Finals',
};

/// Compare the two-decimal grade shown on the scorebook to inclusive cutoffs.
int? gradeHundredths(Object? value) {
  if (value is! num || !value.isFinite || value < 0 || value > 100.0000001)
    return null;
  return (value * 100 + 1e-9).round().clamp(0, 10000);
}

(String, String) gradeBand(int hundredths) => switch (hundredths) {
  >= 9750 => ('1.00', 'Excellent'),
  >= 9450 => ('1.25', 'Very Good'),
  >= 9150 => ('1.50', 'Very Good'),
  >= 8650 => ('1.75', 'Very Good'),
  >= 8150 => ('2.00', 'Satisfactory'),
  >= 7600 => ('2.25', 'Satisfactory'),
  >= 7050 => ('2.50', 'Satisfactory'),
  >= 6500 => ('2.75', 'Fair'),
  >= 5950 => ('3.00', 'Fair'),
  _ => ('5.00', 'Failed'),
};
String _esc(Object? value) => const HtmlEscape().convert('${value ?? ''}');
String _num(Object? n) =>
    n is! num ? '—' : n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
String _fixed(Object? n) => n is num ? n.toStringAsFixed(2) : '—';
Map _map(Object? value) => value is Map ? value : const {};
List<Map> _rows(Object? value) =>
    value is List ? value.whereType<Map>().toList() : [];

class PeriodGradeCard {
  const PeriodGradeCard(
    this.subject,
    this.text,
    this.html,
    this.summary,
    this.preview,
  );
  final Map<String, dynamic> preview;
  final String subject, text, html, summary;

  /// Demonstrations are independent of the real student's name, class and grades.
  factory PeriodGradeCard.sample(String period) {
    final missing = period == 'pre_finals' || period == 'finals';
    final fail = period == 'midterm';
    final items = <Map<String, dynamic>>[], cells = <Map<String, dynamic>>[];
    void add(String type, int max, int score) {
      final id = items.length + 1;
      items.add({
        'id': id,
        'assessment_type': type,
        'grading_category': GradingCalculator.category(type),
        'grading_period': period,
        'grade_eligible': true,
        'total_points': max,
        'creation_mode': 'manual',
      });
      cells.add({
        'exam_id': id,
        'max_score': max,
        'score': score,
        'status': 'completed',
      });
    }

    if (!missing) {
      if (fail) {
        for (final n in [10, 10, 10, 100]) {
          add('performance_task', n, 0);
        }
      } else {
        add('performance_task', 30, 18);
      }
      add('quiz', 10, fail ? 5 : 10);
      add(fail ? 'midterm' : 'prelim', 70, fail ? 20 : 32);
    }
    const weights = GradingCalculator.defaults;
    final grading = GradingCalculator.student(items, cells, weights);
    return _render(
      period,
      'Sample subject',
      'Test student',
      items,
      {for (final c in cells) c['exam_id']: c},
      weights,
      grading[period] as Map,
      missing
          ? null
          : fail
          ? 37
          : 20,
      {},
      true,
    );
  }

  /// Null means the student has provisional results or unresolved classifications.
  static PeriodGradeCard? fromBook({
    required Map<String, dynamic> book,
    required int studentId,
    required String period,
    required String course,
    required Map<int, String> completedDates,
  }) {
    final all = _rows(
      book['assessments'],
    ).where((a) => a['grade_eligible'] == true);
    final items = all.where((a) => a['grading_period'] == period).toList();
    if (all.any((a) => a['grading_period'] == null) ||
        items.any(
          (a) =>
              !GradingCalculator.categories.contains(a['grading_category']) ||
              a['requires_classification'] == true,
        ))
      return null;
    final roster = _rows(book['students']);
    final student = roster.where((e) => e['id'] == studentId).firstOrNull;
    if (student == null) return null;
    Map<Object?, Map> cellsFor(Map s) => {
      for (final c in _rows(s['cells'])) c['exam_id']: c,
    };
    bool pending(Map<Object?, Map> cells) {
      for (final a in items) {
        final c = cells[a['id']];
        if (c == null) continue;
        if (c['status'] == 'needs_review') return true;
        if (c['score'] != null && c['status'] != 'completed') return true;
        if (a['creation_mode'] != 'manual' &&
            c['is_manual_override'] != true &&
            c['attempt_id'] != null &&
            !completedDates.containsKey(c['attempt_id']))
          return true;
      }
      return false;
    }

    final cells = cellsFor(student);
    if (pending(cells)) return null;
    Map grades(Map s) => _map(_map(s['grading'])[period]);
    final mark = gradeHundredths(grades(student)['grade']);
    int? rank;
    if (mark != null) {
      rank =
          1 +
          roster.where((other) {
            final n = gradeHundredths(grades(other)['grade']);
            return n != null && n > mark && !pending(cellsFor(other));
          }).length;
    }
    final name = '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'
        .trim();
    return _render(
      period,
      course,
      name.isEmpty ? 'Student' : name,
      items,
      cells,
      _map(book['preferences']),
      grades(student),
      rank,
      completedDates,
      false,
    );
  }

  static PeriodGradeCard _render(
    String period,
    String course,
    String name,
    List<Map> items,
    Map<Object?, Map> cells,
    Map weights,
    Map grading,
    int? rank,
    Map<int, String> dates,
    bool test,
  ) {
    final label = periodNames[period]!;
    final mark = gradeHundredths(grading['grade']);
    final grade = mark == null ? '—' : (mark / 100).toStringAsFixed(2);
    final (gwa, remark) = mark == null
        ? ('INC', 'Incomplete')
        : gradeBand(mark);
    final status = mark == null
        ? 'INC'
        : mark >= 5950
        ? 'Passed'
        : 'Failed';
    final summary = mark == null
        ? 'INC · Incomplete. Missing scores are shown as dashes.'
        : '$grade · GWA $gwa · $remark${status == 'Passed' ? ' · Passed' : ''}';
    final title = '${test ? '[TEST] ' : ''}$course · $label grade report';
    final lead = test
        ? 'Sample grades only. No student data is included.'
        : 'Here is your individual grade report.';
    final text = StringBuffer('Hello $name,\n$lead\n$title\n');
    const table =
        'width:100%;table-layout:fixed;border-collapse:collapse;text-align:center;font:14px/1.3 Arial,sans-serif;color:#0d2944;border:2px solid #0d2944';
    String cell(
      Object? value, {
      String bg = '#ffffff',
      String fg = '#0d2944',
      bool bold = false,
      int span = 1,
      int rows = 1,
    }) =>
        '<td colspan="$span" rowspan="$rows" style="border:1px solid #0d2944;padding:5px 1px;background-color:$bg;color:$fg;font-weight:${bold ? 700 : 400};overflow-wrap:anywhere">${_esc(value)}</td>';
    String band(String v) =>
        '<tr>${cell(v, bg: '#e7e9ec', bold: true, span: 4)}</tr>';
    final html = StringBuffer(
      '''<!doctype html><html><body style="margin:0;background:#fff;font:15px/1.45 Arial,sans-serif;color:#111c33"><div style="margin:12px auto;padding:10px;max-width:390px">
    <strong>CheckMate</strong><p>Hello ${_esc(name)},<br>$lead</p><p>${_esc(course)}</p>
    <table style="$table"><tr><th colspan="4" style="background:#0d2944;color:white;font-size:16px;padding:9px">${label.toUpperCase()}</th></tr>
    <tr>${cell('Date')}${cell('No. of items')}${cell('Raw score')}${cell('%')}</tr>''',
    );
    const groups = {
      'pt': ('PT / LAB', '#bedaf4'),
      'quiz': ('QUIZZES', '#d1fbd7'),
      'exam': ('EXAM', '#fffca2'),
    };
    final groupsView = <Map<String, dynamic>>[];
    for (final group in groups.entries) {
      final k = group.key;
      final (caption, fill) = group.value;
      final heading = '$caption · ${_num(weights[k])}%';
      final category = _map(_map(grading['categories'])[k]);
      final points = category['percentage'] == null
          ? '—'
          : _fixed(category['contribution']);
      final rowsView = <List<String>>[];
      groupsView.add({'heading': heading, 'points': points, 'rows': rowsView});
      html.write(band(heading));
      text.writeln('$heading | Weighted points $points');
      final entries = items.where((a) => a['grading_category'] == k).toList();
      final n = entries.isEmpty ? 1 : entries.length;
      final total = k != 'exam' || n > 1;
      num maxSum = 0, rawSum = 0;
      bool complete = entries.isNotEmpty;
      for (int j = 0; j < n; j++) {
        final a = entries.isEmpty ? null : entries[j];
        final c = cells[a?['id']];
        final max = c?['max_score'] ?? a?['total_points'];
        final score = c?['score'];
        final date = c?['is_manual_override'] == true
            ? '—'
            : dates[c?['attempt_id']] ?? '—';
        if (max is num) maxSum += max;
        if (score is num) {
          rawSum += score;
        } else {
          complete = false;
        }
        rowsView.add([date, _num(max), _num(score)]);
        text.writeln('$date  ${_num(score)} / ${_num(max)}');
        html.write(
          '<tr>${cell(date)}${cell(_num(max), bg: fill)}${cell(_num(score), bg: fill, bold: true)}',
        );
        if (j == 0)
          html.write(cell(points, bold: true, rows: n + (total ? 1 : 0)));
        html.write('</tr>');
      }
      if (total)
        rowsView.add([
          'Total',
          entries.isEmpty ? '—' : _num(maxSum),
          complete ? _num(rawSum) : '—',
        ]);
      if (total)
        html.write(
          '<tr>${cell('Total', bold: true)}${cell(entries.isEmpty ? '—' : _num(maxSum), bold: true)}${cell(complete ? _num(rawSum) : '—', bold: true)}</tr>',
        );
    }
    final bg = mark == null
        ? '#fbd8a5'
        : status == 'Passed'
        ? '#41842d'
        : '#cf2534';
    const note =
        'A dash means no recorded value. The last column shows weighted points. Dates are shown when a scan completion date is available.';
    text.write(
      'Rank ${rank ?? '—'} | Equivalent $gwa | Grade $grade | $status | $remark\n$note',
    );
    html.write(
      '''${band('100%')}</table>
   <table style="$table;margin-top:10px"><tr>${cell('RANK')}${cell('EQUIVALENT', span: 2)}${cell('GRADE')}</tr>
   <tr>${cell(rank ?? '—', bg: '#e1e3e6', bold: true)}${cell(gwa, bg: '#e1e3e6', bold: true, span: 2)}${cell(grade, bg: '#e1e3e6', bold: true)}</tr>
   <tr>${cell(status, span: 4, bg: bg, fg: mark == null ? '#111c33' : '#ffffff', bold: true)}</tr></table>
   <p><b>Remarks</b> · $remark</p><p style="color:#53657a;font-size:12px">$note</p></div></body></html>''',
    );
    return PeriodGradeCard(title, text.toString(), html.toString(), summary, {
      'name': name,
      'course': course,
      'rank': rank,
      'grade': grade,
      'equivalent': gwa,
      'status': status,
      'remark': remark,
      'groups': groupsView,
    });
  }
}
