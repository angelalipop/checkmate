import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'teacher_import.dart';

/// CheckMate's two-column teacher workbook. Only the Teachers tab is imported.
abstract final class TeacherExcel {
  static const mime =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  static const _ss =
      'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const _pkg =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  static const _type =
      'application/vnd.openxmlformats-officedocument.spreadsheetml';
  static const _max = 501;

  static List<String> options(Iterable<String> input) {
    final map = <String, String>{};
    for (final item in input) {
      final name = item.trim();
      if (name.isNotEmpty) map.putIfAbsent(name.toLowerCase(), () => name);
    }
    if (map.isEmpty)
      throw const FormatException(
        'No departments available. Refresh Teachers and try again.',
      );
    return map.values.toList();
  }

  static String _cell(String ref, String value, [int style = 0]) =>
      '<c r="$ref" s="$style" t="inlineStr"><is><t>${const HtmlEscape().convert(value)}</t></is></c>';

  static Uint8List build(Iterable<String> input) {
    final names = options(input);
    final zip = Archive();
    void add(String path, String xml) =>
        zip.addFile(ArchiveFile.bytes(path, utf8.encode(xml.trim())));
    add(
      '[Content_Types].xml',
      '''<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="$_type.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="$_type.styles+xml"/>
${[for (var i = 1; i <= 3; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="$_type.worksheet+xml"/>'].join()}
</Types>''',
    );
    add(
      '_rels/.rels',
      '<Relationships xmlns="$_pkg"><Relationship Id="rId1" Type="$_rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    );
    add(
      'xl/_rels/workbook.xml.rels',
      '''<Relationships xmlns="$_pkg">
${[for (var i = 1; i <= 3; i++) '<Relationship Id="rId$i" Type="$_rel/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}
<Relationship Id="rId4" Type="$_rel/styles" Target="styles.xml"/></Relationships>''',
    );
    add(
      'xl/workbook.xml',
      '''<workbook xmlns="$_ss" xmlns:r="$_rel"><sheets>
<sheet name="Teachers" sheetId="1" r:id="rId1"/>
<sheet name="Instructions" sheetId="2" r:id="rId2"/>
<sheet name="Departments" sheetId="3" state="hidden" r:id="rId3"/>
</sheets><definedNames><definedName name="TeacherDepartments">Departments!\$A\$1:\$A\$${names.length}</definedName></definedNames></workbook>''',
    );
    add(
      'xl/styles.xml',
      '''<styleSheet xmlns="$_ss">
<fonts count="3">
<font><sz val="11"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><color rgb="FF1E293B"/><name val="Calibri"/></font></fonts>
<fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF1E293B"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFEAF1FA"/></patternFill></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="5">
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center" indent="1" horizontal="left"/></xf>
<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
<xf numFmtId="0" fontId="2" fillId="3" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center" horizontal="left" indent="1"/></xf>
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1" horizontal="left" indent="1"/></xf>
</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>''',
    );
    add('xl/worksheets/sheet1.xml', '''<worksheet xmlns="$_ss">
<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/><selection pane="bottomLeft" activeCell="A2" sqref="A2"/></sheetView></sheetViews>
<cols><col min="1" max="1" width="52" style="2" customWidth="1"/><col min="2" max="2" width="42" style="2" customWidth="1"/></cols>
<sheetData><row r="1" ht="23" customHeight="1">${_cell('A1', 'STI Email', 1)}${_cell('B1', 'Department', 1)}</row></sheetData>
<dataValidations count="2">
<dataValidation type="textLength" operator="lessThanOrEqual" allowBlank="1" showInputMessage="1" promptTitle="STI teacher email" prompt="Enter the full @malolos.sti.edu.ph address. See Instructions for examples." sqref="A2:A$_max"><formula1>254</formula1></dataValidation>
<dataValidation type="list" allowBlank="1" showDropDown="0" showInputMessage="1" promptTitle="Department" prompt="Choose a department from the dropdown." showErrorMessage="1" errorStyle="stop" errorTitle="Unknown department" error="Select a department from the list or download a new template." sqref="B2:B$_max"><formula1>TeacherDepartments</formula1></dataValidation>
</dataValidations></worksheet>''');
    const guide = [
      ['CheckMate', 'Bulk create teachers at STI College-Malolos'],
      [
        '1. Start in A2',
        'On Teachers, use one row per teacher through row 501. Keep the sheet name, headers and column order unchanged.',
      ],
      [
        '2. STI Email',
        'Copy the full address from the faculty roster. Use one unique teacher email per row. Student numbers and personal addresses are invalid.',
      ],
      [
        'Email examples',
        'juan.cruz@malolos.sti.edu.ph or mariaclara.santos@malolos.sti.edu.ph. Use the address issued by STI.',
      ],
      [
        '3. Department',
        'Click the cell in column B and select a department. If a department is missing, refresh CheckMate and download a new template.',
      ],
      [
        '4. Save',
        'Paste values only. Leave unused rows blank. Save as an Excel Workbook (.xlsx) under 1 MB.',
      ],
      [
        '5. Upload',
        'In Bulk create teachers, choose Step 2 and upload this workbook. CheckMate reads only the Teachers sheet.',
      ],
      [
        '6. Review',
        'Check each email, department and suggested name. Add missing spaces in names such as Maria Clara or De la Cruz before sending invitations.',
      ],
    ];
    add(
      'xl/worksheets/sheet2.xml',
      '''<worksheet xmlns="$_ss"><sheetViews><sheetView workbookViewId="0" showGridLines="0"/></sheetViews>
<cols><col min="1" max="1" width="24" customWidth="1"/><col min="2" max="2" width="78" customWidth="1"/></cols><sheetData>
${[for (var i = 0; i < guide.length; i++) '<row r="${i + 1}" ht="${i == 0 ? 28 : 54}" customHeight="1">${_cell("A${i + 1}", guide[i][0], i == 0 ? 1 : 3)}${_cell("B${i + 1}", guide[i][1], i == 0 ? 1 : 4)}</row>'].join()}
</sheetData></worksheet>''',
    );
    add('xl/worksheets/sheet3.xml', '''<worksheet xmlns="$_ss"><sheetData>
${[for (var i = 0; i < names.length; i++) '<row r="${i + 1}">${_cell("A${i + 1}", names[i])}</row>'].join()}
</sheetData></worksheet>''');
    return ZipEncoder().encodeBytes(zip);
  }

  static List<TeacherDraft> parse(Uint8List bytes) {
    if (bytes.length > 1000000)
      throw const FormatException('Use an Excel file under 1 MB.');
    try {
      return _read(bytes);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        'Cannot read this workbook. Save a fresh template as .xlsx and try again.',
      );
    }
  }

  static List<TeacherDraft> _read(Uint8List bytes) {
    final zip = ZipDecoder().decodeBytes(bytes);
    if (zip.length > 150 || zip.fold<int>(0, (n, f) => n + f.size) > 12000000) {
      throw const FormatException(
        'Use a clean CheckMate workbook without extra content.',
      );
    }
    XmlDocument doc(String path) {
      final file = zip.findFile(path);
      if (file == null || file.size > 4000000)
        throw const FormatException('Use a CheckMate teacher workbook.');
      final source = utf8.decode(file.content);
      if (source.contains('<!DOCTYPE'))
        throw const FormatException('Unsupported workbook XML.');
      return XmlDocument.parse(source);
    }

    Iterable<XmlElement> tags(XmlNode node, String tag) => node.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == tag);
    final sheets = tags(
      doc('xl/workbook.xml'),
      'sheet',
    ).where((s) => s.getAttribute('name') == 'Teachers');
    if (sheets.length != 1)
      throw const FormatException('Keep the Teachers sheet name from Step 1.');
    final id = sheets.single.attributes
        .singleWhere((a) => a.name.local == 'id')
        .value;
    final rel = tags(
      doc('xl/_rels/workbook.xml.rels'),
      'Relationship',
    ).singleWhere((e) => e.getAttribute('Id') == id);
    final path = Uri.parse('file:///xl/workbook.xml')
        .resolve(rel.getAttribute('Target')!)
        .path
        .substring(1);
    if (!path.startsWith('xl/worksheets/'))
      throw const FormatException('Invalid Teachers sheet.');
    String rich(XmlElement e) => tags(e, 't').map((t) => t.innerText).join();
    const strings = 'xl/sharedStrings.xml';
    final shared = zip.findFile(strings) == null
        ? <String>[]
        : tags(doc(strings), 'si').map(rich).toList();
    final cells = <String, String>{};
    final refPattern = RegExp(r'^([A-Z]+)([1-9][0-9]*)$');
    final data = tags(doc(path), 'sheetData').single;
    for (final c in tags(data, 'c')) {
      final ref = c.getAttribute('r') ?? '';
      final m = refPattern.firstMatch(ref);
      if (m == null || cells.containsKey(ref))
        throw const FormatException(
          'Invalid cell reference. Use the Step 1 template.',
        );
      if (tags(c, 'f').isNotEmpty || c.getAttribute('t') == 'e') {
        throw FormatException(
          'Check $ref. Paste values only and remove formulas or Excel errors.',
        );
      }
      final raw = tags(c, 'v').firstOrNull?.innerText ?? '';
      final value = switch (c.getAttribute('t')) {
        'inlineStr' => rich(c),
        's' => shared[int.parse(raw)],
        _ => raw,
      };
      if (value.trim().isEmpty) continue;
      if (!const ['A', 'B'].contains(m[1]) || int.parse(m[2]!) > _max) {
        throw FormatException(
          'Unexpected value in $ref. Use columns A and B and up to 500 teachers.',
        );
      }
      cells[ref] = value.trim();
    }
    if (cells['A1']?.toLowerCase() != 'sti email' ||
        cells['B1']?.toLowerCase() != 'department') {
      throw const FormatException('Keep STI Email in A1 and Department in B1.');
    }
    final rows = <TeacherDraft>[];
    for (var i = 2; i <= _max; i++) {
      final email = cells['A$i'] ?? '';
      final dept = cells['B$i'] ?? '';
      if (email.isNotEmpty || dept.isNotEmpty)
        rows.add(TeacherDraft(email, dept));
    }
    if (rows.isEmpty)
      throw const FormatException(
        'Enter at least one teacher on the Teachers sheet starting in row 2.',
      );
    return rows;
  }
}
