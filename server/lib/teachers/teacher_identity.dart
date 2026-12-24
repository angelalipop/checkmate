import 'package:server/teachers/teacher_exception.dart';

/// Teacher names, IDs and departments. The administrator supplies the login.
class TeacherIdentity {
  TeacherIdentity._({
    required this.teacherIdNo,
    required this.firstName,
    required this.middleName,
    required this.lastName,
    required this.fullName,
    required this.department,
  });

  final String teacherIdNo;
  final String firstName;
  final String middleName;
  final String lastName;
  final String fullName;
  final String department;

  static const departments = <String>[
    'IT Department',
    'Business Administration Department',
    'Hospitality and Tourism Management Department',
    'Engineering Department',
    'General Education Department',
  ];

  static const _letter = 'A-Za-zÀ-ÖØ-öø-ÿĀ-ſ';
  static final _nameChars = RegExp("^[$_letter][$_letter .'’-]*\$");
  static final _lettersOnly = RegExp('[^$_letter]');
  static final _teacherId = RegExp(r'^(?:CM-\d{4}-\d{4}|\d{3,20})$');
  static String collapse(String raw) =>
      raw.trim().replaceAll(RegExp(r'\s+'), ' ');

  static String titleCase(String input) {
    final out = StringBuffer();
    var startOfWord = true;

    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);

      if (" -'’.".contains(ch)) {
        out.write(ch);
        startOfWord = true;
      } else {
        out.write(startOfWord ? ch.toUpperCase() : ch.toLowerCase());
        startOfWord = false;
      }
    }

    return out.toString();
  }

  static String normalizeName(String raw) => titleCase(collapse(raw));

  static String? nameError(
    String raw, {
    required String label,
    required bool isRequired,
    int minLetters = 2,
  }) {
    final v = collapse(raw);

    if (v.isEmpty) return isRequired ? '$label is required.' : null;

    if (v.length > 50) return '$label must be 50 characters or fewer.';

    if (RegExp('[0-9]').hasMatch(v)) {
      return '$label cannot contain numbers.';
    }

    if (!_nameChars.hasMatch(v)) {
      return '$label can only contain letters, spaces, hyphens (-), '
          "apostrophes (') and periods (.).";
    }

    if (RegExp(r"[.'’-]{2,}|(^|\s)[-'’]|[-'’](\s|$)").hasMatch(v)) {
      return '$label has misplaced punctuation.';
    }

    if (v.replaceAll(_lettersOnly, '').length < minLetters) {
      return minLetters > 1
          ? '$label is too short.'
          : '$label must contain a letter.';
    }

    return null;
  }

  static String? teacherIdError(String raw) {
    final v = raw.trim();

    if (v.isEmpty) return 'Teacher ID No. is required.';

    if (!_teacherId.hasMatch(v)) {
      return 'Teacher ID must be CM-YYYY-NNNN (legacy numeric IDs are accepted).';
    }

    return null;
  }

  static String? matchDepartment(String raw) {
    final v = collapse(raw).toLowerCase();

    for (final d in departments) {
      if (d.toLowerCase() == v) return d;
    }

    return null;
  }

  static TeacherIdentity validate({
    required String teacherIdNo,
    required String firstName,
    required String middleName,
    required String lastName,
    required String department,
  }) {
    final idError = teacherIdError(teacherIdNo);
    if (idError != null) throw TeacherException(idError);

    final firstError = nameError(
      firstName,
      label: 'First name',
      isRequired: true,
    );
    if (firstError != null) throw TeacherException(firstError);

    final middleError = nameError(
      middleName,
      label: 'Middle name',
      isRequired: false,
      minLetters: 1,
    );
    if (middleError != null) throw TeacherException(middleError);

    final lastError = nameError(lastName, label: 'Last name', isRequired: true);
    if (lastError != null) throw TeacherException(lastError);

    final dept = matchDepartment(department);
    if (dept == null) {
      throw TeacherException('Please choose a department from the list.');
    }

    final first = normalizeName(firstName);
    final middle = normalizeName(middleName);
    final last = normalizeName(lastName);
    final id = teacherIdNo.trim();

    return TeacherIdentity._(
      teacherIdNo: id,
      firstName: first,
      middleName: middle,
      lastName: last,
      fullName: [first, middle, last].where((p) => p.isNotEmpty).join(' '),
      department: dept,
    );
  }
}
