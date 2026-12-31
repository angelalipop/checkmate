import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'teacher_analytics.dart';

/// A self-contained XLSX report. Only aggregates and the exam key are exported.
/// Cell formulas below use fixed references; all labels are inline strings.
Uint8List teacherAnalyticsExcel(
  TeacherAnalyticsSummary summary, {
  required String subject,
  required String section,
  required String examination,
}) {
  final zip = Archive();
  void part(String name, String xml) =>
      zip.addFile(ArchiveFile.bytes(name, utf8.encode(xml.trim())));
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const pkg = 'http://schemas.openxmlformats.org/package/2006/relationships';
  const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  part('[Content_Types].xml', '''
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="$mime.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="$mime.styles+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$mime.worksheet+xml"/>
<Override PartName="/xl/worksheets/sheet2.xml" ContentType="$mime.worksheet+xml"/>
</Types>''');
  part(
    '_rels/.rels',
    '<Relationships xmlns="$pkg"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  part('xl/workbook.xml', '''
<workbook xmlns="$_ns" xmlns:r="$rel">
<sheets><sheet name="Summary" sheetId="1" r:id="rId1"/><sheet name="Questions" sheetId="2" r:id="rId2"/></sheets>
<definedNames><definedName name="_xlnm.Print_Titles" localSheetId="1">Questions!\$1:\$5</definedName></definedNames>
<calcPr calcMode="auto" fullCalcOnLoad="1"/></workbook>''');
  part('xl/_rels/workbook.xml.rels', '''
<Relationships xmlns="$pkg">
<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="$rel/worksheet" Target="worksheets/sheet2.xml"/>
<Relationship Id="rId3" Type="$rel/styles" Target="styles.xml"/>
</Relationships>''');
  part('xl/styles.xml', _styles);
  final s = _Sheet([
    2.832,
    22,
    15,
    15,
    3,
    22,
    15,
    15,
  ], 'CheckMate Smart Analytics  /  Report');
  final q = _Sheet([
    2.832,
    10,
    53,
    16,
    16,
    13,
    13,
    11,
    18,
    10,
    29,
    21,
    14,
    17,
  ], 'CheckMate Smart Analytics  /  Item analysis');
  final n = summary.items.length;
  if (n > 1048571) throw StateError('Too many items. Select a narrower scope.');
  final end = n + 5;
  q.merge('C3:N3');
  q.row(3, [
    _text('B3', 'Questions', 5),
    _text(
      'C3',
      n == 0 ? 'No finalized question responses for this selection.' : 'Missed includes unanswered questions. Error rate is the share of responses marked incorrect.',
      6,
    ),
  ]);
  q.row(
    5,
    _headers('B', 5, [
      'Item',
      'Question',
      'Difficulty',
      'Error rate',
      'Correct',
      'Missed',
      'Total',
      'Unanswered',
      'Key',
      'Examination',
      'Exam part',
      'Exam ID',
      'Question ID',
    ]),
    20,
  );
  for (int j = 0; j < n; j++) {
    final item = summary.items[j];
    final i = j + 6;
    final normal = j.isEven ? 11 : 20;
    final difficulty = switch (item.difficulty) {
      'Easy' => 32,
      'Moderate' => 28,
      _ => 18,
    };
    q.row(
      i,
      [
        _number('B$i', item.number, j.isEven ? 13 : 22),
        _text('C$i', item.question, normal),
        _text('D$i', item.difficulty, difficulty),
        _number(
          'E$i',
          item.incorrect / item.total,
          j.isEven ? 34 : 35,
          'IFERROR(G$i/H$i,"n.a.")',
        ),
        _number('F$i', item.correct, normal),
        _number('G$i', item.incorrect, normal),
        _number('H$i', item.total, normal, 'SUM(F$i:G$i)'),
        _number('I$i', item.unanswered, normal),
        _text('J$i', item.correctAnswer, j.isEven ? 15 : 24),
        _text('K$i', item.examTitle, normal),
        _text('L$i', item.section, normal),
        _number('M$i', item.examId, normal),
        _number('N$i', item.questionId, normal),
      ],
      _height([
        (item.question, 48),
        (item.examTitle, 24),
        (item.section, 17),
        (item.correctAnswer, 8),
      ], 32),
    );
  }
  s.row(3, [_text('B3', 'Summary', 5)]);
  for (final (i, label, value) in [
    (5, 'Subject', subject),
    (6, 'Section', section),
    (7, 'Examination', examination),
  ]) {
    s.merge('C$i:H$i');
    s.row(i, [
      _text('B$i', label, 36),
      _text('C$i', value, 11),
    ], _height([(value, 74)], 17));
  }
  s.row(9, [_text('B9', 'Score summary', 5)]);
  s.row(10, [
    ..._headers('B', 10, ['Average score', 'Highest', 'Lowest']),
    ..._headers('F', 10, ['Peak error rate', 'Attempts', 'Questions']),
  ], 18);
  s.row(11, [
    _number('B11', summary.average == null ? null : summary.average! / 100, 41),
    _number('C11', summary.highest == null ? null : summary.highest! / 100, 41),
    _number('D11', summary.lowest == null ? null : summary.lowest! / 100, 41),
    if (n > 0)
      _number(
        'F11',
        summary.items.first.missedRate / 100,
        41,
        'MAX(Questions!E6:E$end)',
      )
    else
      _text('F11', 'n.a.', 40),
    _number('G11', summary.checked, 40, 'C20'),
    _number('H11', n, 40, 'G18'),
  ], 20);
  s.row(13, [
    _text('B13', 'Score distribution', 5),
    _text('F13', 'Question difficulty', 5),
  ]);
  s.row(14, [
    ..._headers('B', 14, ['Score range', 'Attempts', 'Share']),
    ..._headers('F', 14, ['Level', 'Questions', 'Share']),
  ], 18);
  final levels = [
    ('Easy', summary.easy, 44),
    ('Moderate', summary.moderate, 47),
    ('Difficult', summary.difficult, 50),
  ];
  for (final (j, bin) in summary.buckets.entries.indexed) {
    final i = 15 + j, style = j.isEven ? 19 : 2;
    final row = [
      _text('B$i', '${bin.key}%', style),
      _number('C$i', bin.value, style),
      if (summary.checked > 0)
        _number(
          'D$i',
          bin.value / summary.checked,
          j.isEven ? 52 : 53,
          'IFERROR(C$i/C\$20,"n.a.")',
        ),
    ];
    if (j < 3) {
      final (name, count, fill) = levels[j];
      row.addAll([
        _text('F$i', name, fill),
        _number(
          'G$i',
          count,
          2,
          n == 0 ? null : 'COUNTIF(Questions!D\$6:D\$$end,F$i)',
        ),
        if (n > 0) _number('H$i', count / n, 53, 'IFERROR(G$i/G\$18,"n.a.")'),
      ]);
    } else if (j == 3) {
      row.addAll([
        _text('F18', 'Total', 51),
        _number('G18', n, 51, 'SUM(G15:G17)'),
        if (n > 0) _number('H18', 1, 54, 'SUM(H15:H17)'),
      ]);
    }
    s.row(i, row, 17);
  }
  s.row(20, [
    _text('B20', 'Total', 51),
    _number('C20', summary.checked, 51, 'SUM(C15:C19)'),
    if (summary.checked > 0) _number('D20', 1, 54, 'SUM(D15:D19)'),
  ], 17);
  s.row(21, [_text('B21', 'Reading the report', 5)], 20);
  s.merge('B22:H22');
  s.row(22, [
    _text(
      'B22',
      'Easy means at least 80% correct. Moderate means 40% to under 80%. Difficult means below 40%.',
      6,
    ),
  ]);
  part('xl/worksheets/sheet1.xml', s.xml());
  part('xl/worksheets/sheet2.xml', q.xml(filter: n == 0 ? null : 'B5:N$end'));
  return ZipEncoder().encodeBytes(zip);
}

int _height(List<(String, int)> fields, int minimum) {
  var height = minimum;
  for (final (text, width) in fields) {
    final lines = text
        .split('\n')
        .fold<int>(
          0,
          (n, line) => n + ((line.length + width - 1) ~/ width).clamp(1, 28),
        );
    if (lines * 15 + 2 > height) height = lines * 15 + 2;
  }
  return height.clamp(14, 405);
}

List<String> _headers(String start, int row, List<String> labels) => [
  for (final (i, label) in labels.indexed)
    _text('${String.fromCharCode(start.codeUnitAt(0) + i)}$row', label, 9),
];
String _text(String ref, String value, int style) {
  var clean = value.replaceAll(
    RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'),
    '',
  );
  if (clean.length > 32767) clean = '${clean.substring(0, 32766)}…';
  clean = clean.replaceAllMapped(
    RegExp(r'_x[0-9a-fA-F]{4}_'),
    (m) => '_x005F_${m[0]!.substring(1)}',
  );
  final escaped = const HtmlEscape(HtmlEscapeMode.element).convert(clean);
  return '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">$escaped</t></is></c>';
}

String _number(String ref, num? value, int style, [String? formula]) {
  if (value == null || !value.isFinite) return '<c r="$ref" s="$style"/>';
  final f = formula == null ? '' : '<f>$formula</f>';
  return '<c r="$ref" s="$style">$f<v>$value</v></c>';
}

const _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

class _Sheet {
  final List<num> widths;
  final _rows = StringBuffer(), _merges = <String>[];
  _Sheet(this.widths, String title) {
    merge('B2:${String.fromCharCode(64 + widths.length)}2');
    row(2, [
      _text('B2', title, 4),
      for (int k = 3; k <= widths.length; k++)
        '<c r="${String.fromCharCode(64 + k)}2" s="4"/>',
    ], 24);
  }
  void merge(String range) => _merges.add('<mergeCell ref="$range"/>');
  void row(int i, List<String> cells, [int height = 14]) => _rows.write(
    '<row r="$i" ht="$height" customHeight="1">${cells.join()}</row>',
  );
  String xml({String? filter}) {
    final cols = [
      for (final (i, w) in widths.indexed)
        '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>',
    ].join();
    final pane = filter == null
        ? ''
        : '<pane ySplit="5" topLeftCell="A6" activePane="bottomLeft" state="frozen"/>';
    final auto = filter == null ? '' : '<autoFilter ref="$filter"/>';
    return '''<worksheet xmlns="$_ns">
 <sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>
 <sheetViews><sheetView showGridLines="0" workbookViewId="0">$pane</sheetView></sheetViews>
 <cols>$cols</cols><sheetData>$_rows</sheetData>$auto
 <mergeCells count="${_merges.length}">${_merges.join()}</mergeCells>
 <pageMargins left="0.25" right="0.25" top="0.5" bottom="0.5" header="0.2" footer="0.2"/>
 <pageSetup orientation="landscape" fitToWidth="1" fitToHeight="0"/>
 </worksheet>''';
  }
}

// Static style table from the CheckMate report template. No exam content.
const _styles = r'''<?xml version='1.0' encoding='UTF-8'?>
<x:styleSheet xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><x:numFmts count="1"><x:numFmt numFmtId="200" formatCode="0.0%"/></x:numFmts><x:fonts count="12"><x:font><x:sz val="11"/><x:name val="Helvetica Neue"/></x:font><x:font><x:sz val="10"/><x:color rgb="FF111C33"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="14"/><x:color rgb="FF111C33"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="10"/><x:color rgb="FF08765F"/><x:name val="Helvetica Neue"/></x:font><x:font><x:sz val="10"/><x:color rgb="FF53647B"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="10"/><x:color rgb="FFFFFFFF"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="10"/><x:color rgb="FF111C33"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="10"/><x:color rgb="FFB42343"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="10"/><x:color rgb="FF935509"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="10"/><x:color rgb="FF047857"/><x:name val="Helvetica Neue"/></x:font><x:font><x:b/><x:sz val="10"/><x:color rgb="FF53647B"/><x:name val="Helvetica Neue"/></x:font><x:font><x:sz val="10"/><x:color rgb="FFBAC8D3"/><x:name val="Helvetica Neue"/></x:font></x:fonts><x:fills count="9"><x:fill><x:patternFill patternType="none"/></x:fill><x:fill><x:patternFill patternType="gray125"/></x:fill><x:fill><x:patternFill patternType="solid"><x:fgColor rgb="FF111C33"/></x:patternFill></x:fill><x:fill><x:patternFill patternType="solid"><x:fgColor rgb="FFFFFFFF"/></x:patternFill></x:fill><x:fill><x:patternFill patternType="solid"><x:fgColor rgb="FFFDE7EC"/></x:patternFill></x:fill><x:fill><x:patternFill patternType="solid"><x:fgColor rgb="FFF4F7FA"/></x:patternFill></x:fill><x:fill><x:patternFill patternType="solid"><x:fgColor rgb="FFFFF4D9"/></x:patternFill></x:fill><x:fill><x:patternFill patternType="solid"><x:fgColor rgb="FFDDF5EC"/></x:patternFill></x:fill><x:fill><x:patternFill patternType="solid"><x:fgColor rgb="FFEEF4F9"/></x:patternFill></x:fill></x:fills><x:borders count="2"><x:border><x:left/><x:right/><x:top/><x:bottom/><x:diagonal/></x:border><x:border><x:left/><x:right/><x:top/><x:bottom style="thin"><x:color rgb="FF859AB1"/></x:bottom><x:diagonal/></x:border></x:borders><x:cellStyleXfs count="1">
<x:xf numFmtId="0" fontId="0" fillId="0" borderId="0" applyAlignment="1"><x:alignment vertical="center"/></x:xf></x:cellStyleXfs><x:cellXfs count="55">
<x:xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="4" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="5" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="5" fillId="2" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="5" fillId="2" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="3" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="3" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="6" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="7" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="7" fillId="4" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="7" fillId="4" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="3" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="3" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="1" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="6" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="7" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="8" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="8" fillId="6" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="8" fillId="6" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="8" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="9" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="9" fillId="7" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="9" fillId="7" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="9" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="200" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="200" fontId="1" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center" wrapText="1"/></x:xf>
<x:xf numFmtId="0" fontId="10" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="11" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="6" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="6" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="6" fillId="8" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center"/></x:xf>
<x:xf numFmtId="200" fontId="6" fillId="8" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="9" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="9" fillId="7" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="9" fillId="7" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="8" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="8" fillId="6" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="8" fillId="6" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="7" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="7" fillId="4" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="7" fillId="4" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment horizontal="center" vertical="center"/></x:xf>
<x:xf numFmtId="0" fontId="6" fillId="8" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="200" fontId="1" fillId="5" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="200" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf>
<x:xf numFmtId="200" fontId="6" fillId="8" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><x:alignment vertical="center"/></x:xf></x:cellXfs><x:cellStyles count="1"><x:cellStyle name="Normal" xfId="0"/></x:cellStyles></x:styleSheet>''';
