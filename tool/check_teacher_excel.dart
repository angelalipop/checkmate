import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../lib/services/teacher_excel.dart';

void main() {
  final bytes = TeacherExcel.build([
    'IT Department',
    'Arts, Science & Math',
    'IT Department',
  ]);
  final source = ZipDecoder().decodeBytes(bytes);
  String xml(String path) => utf8.decode(source.findFile(path)!.content);
  void check(bool value) {
    if (!value) throw StateError('Workbook check failed');
  }

  check(xml('xl/workbook.xml').contains(r'Departments!$A$1:$A$2'));
  check(xml('xl/worksheets/sheet1.xml').contains('B2:B501'));
  check(xml('xl/worksheets/sheet3.xml').contains('Arts, Science &amp; Math'));
  Uint8List fill(String rows) {
    final zip = Archive();
    for (final f in source) {
      final raw = xml(f.name);
      zip.addFile(
        ArchiveFile.bytes(
          f.name,
          utf8.encode(
            f.name == 'xl/worksheets/sheet1.xml'
                ? raw.replaceFirst('</sheetData>', '$rows</sheetData>')
                : raw,
          ),
        ),
      );
    }
    zip.addFile(
      ArchiveFile.bytes(
        'xl/sharedStrings.xml',
        utf8.encode('<sst><si><t>Arts, Science &amp; Math</t></si></sst>'),
      ),
    );
    return ZipEncoder().encodeBytes(zip);
  }

  final result = TeacherExcel.parse(
    fill(
      '''<row r="2"><c r="A2" t="inlineStr"><is><t> Juan.Cruz@malolos.sti.edu.ph </t></is></c><c r="B2" t="s"><v>0</v></c></row>
  <row r="4"><c r="B4" t="s"><v>0</v></c></row>
  <row r="501"><c r="A501" t="inlineStr"><is><t>reyes.123456@malolos.sti.edu.ph</t></is></c></row>''',
    ),
  );
  check(
    result.length == 3 &&
        result.first.validEmail &&
        result.first.first == 'Juan' &&
        result.first.last == 'Cruz',
  );
  check(result.first.department == 'Arts, Science & Math');
  check(
    result[1].email.isEmpty &&
        result[1].department.isNotEmpty &&
        !result.last.validEmail,
  );
  for (final data in [
    bytes,
    fill('<row r="2"><c r="A2"><f>1+1</f></c></row>'),
    fill('<row r="502"><c r="A502"><v>1</v></c></row>'),
    fill('<row r="3"><c r="C3"><v>1</v></c></row>'),
  ]) {
    try {
      TeacherExcel.parse(data);
      throw StateError('Unexpected acceptance');
    } on FormatException {
      continue;
    }
  }
  print('Teacher workbook checks passed.');
}
