import 'package:checkmate/services/teacher_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CSV from Excel supports a BOM, CRLF and quoted departments', () {
    final rows=parseTeachers('\uFEFFSTI Email,Department\r\nJuan.Cruz@malolos.sti.edu.ph,"Arts, Science"\r\n');
    expect(rows.single.department,'Arts, Science');
    expect(rows.single.validEmail,isTrue);
    expect(rows.single.first,'Juan');
    expect(rows.single.last,'Cruz');
  });
  test('Preserve a manually spaced given name while fixing a typo', () {
    final row=TeacherDraft('mariaclara.santos@malolos.sti.edu.ph','IT');
    expect(row.validEmail,isTrue);
    row.first='Maria Clara';
    row.firstEdited=true;
    row.email='mariaclara.santiago@malolos.sti.edu.ph';
    row.suggest();
    expect(row.first,'Maria Clara');
    expect(row.last,'Santiago');
  });
  test('Reject student, external and legacy addresses', () {
    for(final email in ['cruz.123456@malolos.sti.edu.ph','juan.cruz@example.org','cruz.20260001@sti.checkmate.com']){
      expect(TeacherDraft(email,'IT').validEmail,isFalse);
    }
  });
  test('Reject bad headers, incomplete quotes and mismatched columns', () {
    for(final input in ['Name,Email\nOne,Two','$teacherCsvHeader\n"bad,IT','$teacherCsvHeader\na,b,c']){
      expect(()=>parseTeachers(input),throwsFormatException);
    }
  });
}
