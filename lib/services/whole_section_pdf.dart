import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
// The PDF package exposes catalog entries but does not re-export PdfArray.
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/array.dart' show PdfArray;

typedef _Record = Map<String, dynamic>;
typedef _Column = ({
  String period,
  String category,
  _Record? assessment,
  double width,
});

List<_Record> _records(Object? value) => value is List
    ? [for (final e in value.whereType<Map>()) Map<String, dynamic>.from(e)]
    : [];
Map _map(Object? value) => value is Map ? value : const {};
String _format(Object? n) {
  if (n is! num || !n.isFinite) return '—';
  if (n == n.roundToDouble()) return n.toInt().toString();
  return n
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String _percent(Object? n, {bool grade = false}) => n is num && n.isFinite
    ? '${n.toStringAsFixed(2)}%'
    : grade
    ? 'INC'
    : '—';

const _ink = PdfColor.fromInt(0xff111c33);
const _muted = PdfColor.fromInt(0xff64748b);
const _line = PdfColor.fromInt(0xffd9e1eb);
const _header = PdfColor.fromInt(0xffe2e8f0);
const _light = PdfColor.fromInt(0xfff8fafc);
const _white = PdfColors.white;
const _categories = {'pt': 'PT / LAB', 'quiz': 'QUIZZES', 'exam': 'EXAM'};

// Same two-decimal cutoffs as the CheckMate period grade email.
int? _mark(Object? value) {
  if (value is! num || !value.isFinite || value < 0 || value > 100.0000001)
    return null;
  return (value * 100 + 1e-9).round().clamp(0, 10000);
}

String _equivalent(int? n) => switch (n) {
  null => '—',
  >= 9750 => '1.00',
  >= 9450 => '1.25',
  >= 9150 => '1.50',
  >= 8650 => '1.75',
  >= 8150 => '2.00',
  >= 7600 => '2.25',
  >= 7050 => '2.50',
  >= 6500 => '2.75',
  >= 5950 => '3.00',
  _ => '5.00',
};

String _display(int? n) => n == null ? 'INC' : (n / 100).toStringAsFixed(2);
const _red = PdfColor.fromInt(0xffb42333);
const _blue = PdfColor.fromInt(0xff244cb0);
const _green = PdfColor.fromInt(0xff096749);
const _amber = PdfColor.fromInt(0xff8b530d);
PdfColor _eqColor(int? n) => n == null
    ? _muted
    : n < 5950
    ? _red
    : n >= 8650
    ? _blue
    : _ink;

typedef _Summary = ({Set<String> review, int? finalMark, bool pending});
_Summary _summarize(_Record s, Map<Object?, String> eligible, Map weights) {
  final grading = _map(s['grading']);
  final review = <String>{};
  for (final cell in _records(s['cells'])) {
    final p = eligible[cell['exam_id']];
    if (p != null && cell['status'] == 'needs_review') review.add(p);
  }
  final pending = review.any((p) => weights[p] != 0);
  final incomplete =
      grading['requires_classification'] == true || grading['status'] == 'INC';
  return (
    review: review,
    pending: pending,
    finalMark: pending || incomplete ? null : _mark(grading['final_grade']),
  );
}

/// Full-width section grade report. Pagination is by student only.
/// Uses the saved category percentages and period grades without recomputation.
Future<Uint8List> wholeSectionPdf({
  required _Record book,
  bool summary = false,
  required String title,
  required String section,
  required Map<String, String> periods,
  Uint8List? fontRegular,
  Uint8List? fontBold,
}) async {
  final pdf = PdfDocument();
  PdfInfo(
    pdf,
    title: 'Whole-section grade report - $title',
    creator: 'CheckMate',
  );
  final regular = fontRegular == null
      ? PdfFont.helvetica(pdf)
      : PdfTtfFont(pdf, ByteData.sublistView(fontRegular));
  final bold = fontBold == null
      ? (fontRegular == null ? PdfFont.helveticaBold(pdf) : regular)
      : PdfTtfFont(pdf, ByteData.sublistView(fontBold));
  final assessments = _records(book['assessments']);
  final students = _records(book['students']);
  final weights = _map(book['preferences']);
  String weight(String key) =>
      weights[key] is num ? '${_format(weights[key])}%' : '—';
  final columns = <_Column>[];
  final groups = <({String label, double left, double width, PdfColor fill})>[];
  final bands = <({String label, double left, double width})>[];
  const margin = 26.0, noWidth = 106.0;
  const top = 115.0;
  final bandH = summary ? 36.0 : 38.0;
  const categoryH = 38.0, labelH = 48.0;
  final rowH = summary ? 37.0 : 48.0;
  final headH = bandH + (summary ? 32.0 : categoryH + labelH);
  final eligible = {
    for (final a in assessments)
      if (a['grade_eligible'] == true && a['grading_period'] is String)
        a['id']: a['grading_period'] as String,
  };
  final summaries = summary
      ? [for (final s in students) _summarize(s, eligible, weights)]
      : <_Summary>[];
  final marks = summaries.map((s) => s.finalMark).whereType<int>().toList()
    ..sort((a, b) => b.compareTo(a));
  final ranks = <int, int>{};
  for (final (i, n) in marks.indexed) {
    ranks.putIfAbsent(n, () => i + 1);
  }

  const start = margin + noWidth;
  var x = start;
  // Preserve the preview's order, including drafts and unclassified work.
  if (!summary)
    for (final p in periods.entries) {
      final begin = x;
      final items = assessments
          .where((a) => a['grading_period'] == p.key)
          .toList();
      for (final key in [..._categories.keys, 'unknown']) {
        final selected = items.where(
          (a) => key == 'unknown'
              ? !_categories.containsKey(a['grading_category'])
              : a['grading_category'] == key,
        );
        final left = x;
        for (final a in selected) {
          columns.add((
            period: p.key,
            category: key,
            assessment: a,
            width: 54.0,
          ));
          x += 54;
        }
        if (key != 'unknown') {
          columns.add((
            period: p.key,
            category: key,
            assessment: null,
            width: 64.0,
          ));
          x += 64;
        }
        if (x == left) continue;
        final name = _categories[key];
        final split = x - left < 110 ? '\n' : ' · ';
        final label = name == null
            ? 'Unassigned\ncategory'
            : '$name$split${weight(key)}';
        groups.add((
          label: label,
          left: left,
          width: x - left,
          fill: key == 'pt' || key == 'exam' ? _header : _light,
        ));
      }
      columns.add((
        period: p.key,
        category: 'grade',
        assessment: null,
        width: 68.0,
      ));
      x += 68;
      bands.add((
        label: '${p.value.toUpperCase()} · ${weight(p.key)}',
        left: begin,
        width: x - begin,
      ));
    }
  const rankW = 60.0, idW = 126.0, gradeW = 90.0, eqW = 66.0;
  const groupW = gradeW + eqW;
  const finalW = 100.0, finalEqW = 72.0, remarksW = 108.0;
  final fullWidth = summary
      ? 2 * margin +
            rankW +
            idW +
            periods.length * groupW +
            finalW +
            finalEqW +
            remarksW
      : x + margin;
  // Keep even unusually wide reports within the standard PDF page-size limit.
  final scale = math.min(1.0, 14400.0 / fullWidth);
  const perPage = 15;
  final pages = math.max(1, (students.length / perPage).ceil());
  final height =
      top + headH + rowH * math.max(6, math.min(perPage, students.length)) + 68;
  final format = PdfPageFormat(fullWidth * scale, height * scale);
  pdf.catalog.params['/PageLayout'] = const PdfName('/SinglePage');
  final hasMissingPeriod = assessments.any(
    (a) => !periods.containsKey(a['grading_period']),
  );
  for (var index = 0; index < pages; index++) {
    final page = PdfPage(pdf, pageFormat: format);
    if (index == 0) {
      pdf.catalog.params['/OpenAction'] = PdfArray([
        page.ref(),
        const PdfName('/Fit'),
      ]);
    }
    final canvas = page.getGraphics();
    void fill(double left, double y, double width, double h, PdfColor color) {
      canvas
        ..setFillColor(color)
        ..drawRect(
          left * scale,
          (height - y - h) * scale,
          width * scale,
          h * scale,
        )
        ..fillPath();
    }

    void text(
      String value,
      double left,
      double center,
      double width,
      double size, {
      bool strong = false,
      bool alignLeft = false,
      PdfColor color = _ink,
    }) {
      final f = strong ? bold : regular;
      if (fontRegular == null)
        value = value
            .replaceAll('—', '-')
            .replaceAll(RegExp(r'[^\x00-\xff]'), '?');
      final lines = value.split('\n');
      for (final (i, raw) in lines.indexed) {
        final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (line.isEmpty) continue;
        final extent = f.stringMetrics(line).advanceWidth;
        final fontSize = math.min(size, width / math.max(0.001, extent));
        final dx = alignLeft ? 0.0 : (width - extent * fontSize) / 2;
        final baseline =
            center +
            (i - (lines.length - 1) / 2) * size * 1.24 +
            fontSize * .34;
        canvas
          ..setFillColor(color)
          ..drawString(
            f,
            fontSize * scale,
            line,
            (left + dx) * scale,
            (height - baseline) * scale,
          );
      }
    }

    void cell(
      String label,
      double left,
      double y,
      double width,
      double h,
      PdfColor background, {
      bool strong = false,
      bool alignLeft = false,
      PdfColor color = _ink,
      double size = 12.2,
    }) {
      fill(left, y, width - .7, h - .7, background);
      text(
        label,
        left + 4,
        y + h / 2,
        width - 8,
        size,
        strong: strong,
        alignLeft: alignLeft,
        color: color,
      );
    }

    text(
      summary
          ? 'WHOLE-SECTION GRADE REPORT   /   SUMMARY'
          : 'WHOLE-SECTION GRADE REPORT   /   EXPANDED',
      margin,
      26,
      fullWidth - 2 * margin,
      13,
      alignLeft: true,
      color: _muted,
    );
    text(
      title,
      margin,
      56,
      fullWidth - 2 * margin,
      25,
      strong: true,
      alignLeft: true,
    );
    text(
      section,
      margin,
      86,
      fullWidth - 2 * margin,
      14,
      alignLeft: true,
      color: _muted,
    );
    final rows = students.skip(index * perPage).take(perPage);
    fill(
      margin - .7,
      top - .7,
      fullWidth - 2 * margin + .7,
      headH + rowH * rows.length + .7,
      _line,
    );
    if (summary) {
      const accent = PdfColor.fromInt(0xff23395a);
      const resultFill = PdfColor.fromInt(0xffeaf1fb);
      const rankFill = PdfColor.fromInt(0xffe1ecfb);
      var left = margin;
      void head(String label, double w, {bool identity = false}) {
        cell(
          label,
          left,
          top,
          w,
          headH,
          identity ? _header : _ink,
          color: identity ? _ink : _white,
          strong: true,
          size: 13,
        );
        left += w;
      }

      head('Rank', rankW, identity: true);
      head('Student No.', idW, identity: true);
      for (final (i, p) in periods.entries.indexed) {
        cell(
          '${p.value.toUpperCase()} · ${weight(p.key)}',
          left,
          top,
          groupW,
          bandH,
          i.isEven ? _ink : accent,
          strong: true,
          color: _white,
          size: 12.5,
        );
        cell(
          'Grade',
          left,
          top + bandH,
          gradeW,
          headH - bandH,
          _header,
          strong: true,
          size: 12,
        );
        cell(
          'EQV',
          left + gradeW,
          top + bandH,
          eqW,
          headH - bandH,
          _light,
          strong: true,
          size: 12,
        );
        left += groupW;
      }
      head('Final grade', finalW);
      head('EQV', finalEqW);
      head('Remarks', remarksW);
      assert((left + margin - fullWidth).abs() < .01);
      for (final (i, student) in rows.indexed) {
        final pos = index * perPage + i;
        final result = summaries[pos];
        final finalMark = result.finalMark;
        final grading = _map(student['grading']);
        final base = i.isEven ? _white : _light;
        final y = top + headH + i * rowH;
        var offset = margin;
        void value(
          String label,
          double w, {
          bool strong = false,
          PdfColor color = _ink,
          PdfColor? bg,
        }) {
          cell(
            label,
            offset,
            y,
            w,
            rowH,
            bg ?? base,
            strong: strong,
            color: color,
            size: 13.5,
          );
          offset += w;
        }

        value('${ranks[finalMark] ?? '—'}', rankW, strong: true, bg: rankFill);
        value('${student['student_number'] ?? ''}', idW, strong: true);
        for (final p in periods.keys) {
          final mark = _mark(_map(grading[p])['grade']);
          final pending = result.review.contains(p);
          value(
            pending ? 'Review' : _display(mark),
            gradeW,
            color: pending
                ? _amber
                : mark == null
                ? _muted
                : _ink,
          );
          value(
            pending ? '—' : _equivalent(mark),
            eqW,
            strong: true,
            color: pending ? _muted : _eqColor(mark),
          );
        }
        value(
          result.pending ? '—' : _display(finalMark),
          finalW,
          strong: true,
          bg: resultFill,
        );
        value(
          _equivalent(finalMark),
          finalEqW,
          strong: true,
          color: _eqColor(finalMark),
          bg: resultFill,
        );
        final pass = finalMark != null && finalMark >= 5950;
        value(
          result.pending
              ? 'Review'
              : finalMark == null
              ? 'INC'
              : pass
              ? 'Passed'
              : 'Failed',
          remarksW,
          strong: true,
          color: finalMark == null
              ? _amber
              : pass
              ? _green
              : _red,
          bg: finalMark == null
              ? const PdfColor.fromInt(0xfffff5df)
              : pass
              ? const PdfColor.fromInt(0xffe7f7ef)
              : const PdfColor.fromInt(0xffffeded),
        );
      }
    } else {
      // Only the student number identifies each row in a section PDF.
      cell('Student No.', margin, top, noWidth, headH, _header, strong: true);
      for (final b in bands) {
        cell(
          b.label,
          b.left,
          top,
          b.width,
          bandH,
          _ink,
          strong: true,
          color: _white,
          size: 12,
        );
      }
      for (final g in groups) {
        cell(
          g.label,
          g.left,
          top + bandH,
          g.width,
          categoryH,
          g.fill,
          strong: true,
          size: 10.6,
        );
      }
      var left = start;
      for (final col in columns) {
        final a = col.assessment;
        if (col.category == 'grade') {
          cell(
            'Grade',
            left,
            top + bandH,
            col.width,
            categoryH + labelH,
            _header,
            strong: true,
          );
        } else {
          final draft = a != null && a['grade_eligible'] != true ? '*' : '';
          final label = a == null
              ? 'Total %'
              : '${a['column_label'] ?? a['title'] ?? ''}$draft\n/${_format(a['total_points'])}';
          cell(
            label,
            left,
            top + bandH + categoryH,
            col.width,
            labelH,
            col.category == 'quiz' || col.category == 'unknown'
                ? _light
                : _header,
            strong: true,
          );
        }
        left += col.width;
      }
      var y = top + headH;
      for (final (i, student) in rows.indexed) {
        final base = i.isEven ? _white : _light;
        cell(
          '${student['student_number'] ?? ''}',
          margin,
          y,
          noWidth,
          rowH,
          base,
          alignLeft: true,
        );
        final entries = {
          for (final item in _records(student['cells'])) item['exam_id']: item,
        };
        final grading = _map(student['grading']);
        left = start;
        for (final col in columns) {
          final a = col.assessment;
          final period = _map(grading[col.period]);
          final isGrade = col.category == 'grade';
          String label;
          if (a != null) {
            final entry = entries[a['id']];
            final score = entry?['score'];
            final max = entry?['max_score'];
            if (score is num) {
              label = _format(score);
              if (max is num && max != a['total_points'])
                label += '/${_format(max)}';
              if (entry?['status'] == 'needs_review') label += ' R';
            } else {
              label = switch (entry?['status']) {
                'absent' => 'Absent',
                'needs_review' => 'Review',
                _ => '—',
              };
            }
          } else if (isGrade) {
            label = _percent(period['grade'], grade: true);
          } else {
            label = _percent(
              _map(_map(period['categories'])[col.category])['percentage'],
            );
          }
          cell(label, left, y, col.width, rowH, base, strong: isGrade);
          left += col.width;
        }
        y += rowH;
      }
    }
    if (students.isEmpty)
      text(
        'No students are enrolled in this section.',
        margin,
        top + headH + 35,
        fullWidth - 2 * margin,
        14,
        color: _muted,
      );
    text(
      summary
          ? 'EQV = grade equivalent. INC = incomplete. Only recorded final grades are ranked across the section. Ties share a rank.'
          : 'Missing scores appear as —. Zero is a recorded score. * Draft assessments are excluded from grades. R means review is pending. INC means incomplete.',
      margin,
      height - 39,
      fullWidth - 2 * margin - 135,
      11.5,
      color: _muted,
      alignLeft: true,
    );
    if (summary || hasMissingPeriod)
      text(
        summary ? 'Review indicates a pending score. Passing starts at 59.50.' : 'Assessments without a recognized grading period are outside this table.',
        margin,
        height - 19,
        fullWidth - 2 * margin - 135,
        11.5,
        color: _muted,
        alignLeft: true,
      );
    text(
      'Page ${index + 1} of $pages',
      fullWidth - margin - 105,
      height - 39,
      105,
      12,
      strong: true,
      color: _muted,
    );
  }
  return pdf.save();
}
