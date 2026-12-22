import 'dart:async';
import 'dart:math';

import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/academic_api_service.dart';
import '../services/api_service.dart';
import '../services/auth_storage.dart';

// =============================================================
// Teachers — built on the same patterns as students_screen
// (search field, cards, chips, popup actions, dialogs, empty states).
// Every action calls the backend; nothing is mocked.
// =============================================================

// ---------- Teacher record helpers (tolerant of API field names) ----------

int? _tId(Map<String, dynamic> t) => int.tryParse(t['id']?.toString() ?? '');

String _tRawName(Map<String, dynamic> t) =>
    (t['name'] ?? t['full_name'] ?? '').toString().trim();

String _tName(Map<String, dynamic> t) {
  final n = _tRawName(t);
  return n.isEmpty ? 'Unnamed Teacher' : n;
}

String _tEmail(Map<String, dynamic> t) => (t['email'] ?? '').toString().trim();

String _tUsername(Map<String, dynamic> t) =>
    (t['username'] ?? '').toString().trim();

String _tFirst(Map<String, dynamic> t) =>
    (t['first_name'] ?? '').toString().trim();

String _tMiddle(Map<String, dynamic> t) =>
    (t['middle_name'] ?? '').toString().trim();

String _tLast(Map<String, dynamic> t) =>
    (t['last_name'] ?? '').toString().trim();

String _tTeacherId(Map<String, dynamic> t) =>
    (t['teacher_id_no'] ?? '').toString().trim();

String _tDepartment(Map<String, dynamic> t) =>
    (t['department'] ?? '').toString().trim();

bool _tActive(Map<String, dynamic> t) {
  final v = t['is_active'] ?? t['active'];
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v != null) {
    final s = v.toString().toLowerCase();
    return s == 'true' || s == '1' || s == 'active';
  }
  final status = t['status']?.toString().toLowerCase();
  if (status != null) return status == 'active';
  return true;
}

// ---------- Teaching assignments (Subject + Section) ----------

/// One section a teacher teaches for a subject.
class _Sec {
  const _Sec({
    required this.section,
    this.schoolYear = '',
    this.semester = '',
    this.yearLevel,
    this.programCode = '',
    this.programLevel = '',
  });

  final String section;
  final String schoolYear;
  final String semester;
  final int? yearLevel;

  /// Program / strand the section belongs to (from the Sections catalog).
  final String programCode;
  final String programLevel;

  String get key => '${section.toLowerCase()}|$schoolYear|$semester';
}

/// A subject plus the sections the teacher teaches it in (across programs).
/// [subjectId] is the subjects row classes use; it can be null for a subject
/// just picked from Academic Management ([academicSubjectId]) that has no
/// such row yet. The server settles it when the assignment is saved.
class _SubjectAssignment {
  _SubjectAssignment({
    this.subjectId,
    this.academicSubjectId,
    required this.subjectName,
    Map<String, _Sec>? sections,
  }) : sections = sections ?? <String, _Sec>{};

  final int? subjectId;
  final int? academicSubjectId;
  final String subjectName;
  final Map<String, _Sec> sections;

  String get key => subjectId != null ? 's$subjectId' : 'a$academicSubjectId';
}

List<_SubjectAssignment> _tAssignments(Map<String, dynamic> t) {
  final out = <_SubjectAssignment>[];
  final raw = t['assignments'];
  if (raw is! List) return out;

  for (final a in raw) {
    if (a is! Map) continue;

    final subjectId = int.tryParse(a['subject_id']?.toString() ?? '');
    if (subjectId == null) continue;

    final item = _SubjectAssignment(
      subjectId: subjectId,
      academicSubjectId: int.tryParse(
        a['academic_subject_id']?.toString() ?? '',
      ),
      subjectName: (a['subject_name'] ?? 'Subject').toString(),
    );

    final classes = a['classes'];
    if (classes is List) {
      for (final c in classes) {
        if (c is! Map) continue;

        final sec = _Sec(
          section: (c['section'] ?? '').toString(),
          schoolYear: (c['school_year'] ?? '').toString(),
          semester: (c['semester'] ?? '').toString(),
          yearLevel: int.tryParse(c['year_level']?.toString() ?? ''),
          programCode: (c['program_code'] ?? '').toString(),
          programLevel: (c['program_level'] ?? '').toString(),
        );

        if (sec.section.isNotEmpty) item.sections[sec.key] = sec;
      }
    }

    if (item.sections.isNotEmpty) out.add(item);
  }

  return out;
}

List<Map<String, dynamic>> _assignmentPayload(List<_SubjectAssignment> list) =>
    [
      for (final a in list)
        for (final s in a.sections.values)
          {
            if (a.subjectId != null) 'subject_id': a.subjectId,
            if (a.academicSubjectId != null)
              'academic_subject_id': a.academicSubjectId,
            'section': s.section,
            'school_year': s.schoolYear,
            'semester': s.semester,
          },
    ];

Set<String> _assignmentKeys(List<_SubjectAssignment> list) => {
  for (final a in list)
    for (final s in a.sections.values) '${a.key}|${s.key}',
};

bool _assignmentsChanged(
  List<_SubjectAssignment> before,
  List<_SubjectAssignment> after,
) {
  final a = _assignmentKeys(before);
  final b = _assignmentKeys(after);
  return a.length != b.length || !a.containsAll(b);
}

String _assignmentSearchText(Map<String, dynamic> t) => [
  for (final a in _tAssignments(t)) ...[
    a.subjectName,
    ...a.sections.values.map((s) => s.section),
  ],
].join(' ').toLowerCase();

String _yearLabel(int? y, {bool shs = false}) {
  if (shs && y != null) return 'Grade ${y + 10}';
  switch (y) {
    case null:
      return 'Other';
    case 1:
      return '1st Year';
    case 2:
      return '2nd Year';
    case 3:
      return '3rd Year';
    default:
      return '${y}th Year';
  }
}

String _clean(Object e) => e.toString().replaceFirst('Exception: ', '');

/// Mirror of the server's name / email rules (teacher_identity.dart),
/// used for instant feedback. The server re-checks everything on save.
class _Identity {
  _Identity._();

  static const emailDomain = 'sti.checkmate.com';

  // Latin letters (accents allowed), spaces, hyphens, apostrophes, periods.
  static const _letter = 'A-Za-zÀ-ÖØ-öø-ÿĀ-ſ';
  static final _nameChars = RegExp("^[$_letter][$_letter .'’-]*\$");
  static final _lettersOnly = RegExp('[^$_letter]');
  static final _teacherId = RegExp(r'^(?:CM-\d{4}-\d{4}|\d{3,20})$');

  static const _fold = <String, String>{
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ā': 'a',
    'ă': 'a',
    'ą': 'a',
    'æ': 'ae',
    'ç': 'c',
    'ć': 'c',
    'č': 'c',
    'ď': 'd',
    'đ': 'd',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ē': 'e',
    'ę': 'e',
    'ě': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ī': 'i',
    'ł': 'l',
    'ñ': 'n',
    'ń': 'n',
    'ň': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ō': 'o',
    'œ': 'oe',
    'ř': 'r',
    'ś': 's',
    'š': 's',
    'ş': 's',
    'ß': 'ss',
    'ť': 't',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ū': 'u',
    'ů': 'u',
    'ý': 'y',
    'ÿ': 'y',
    'ź': 'z',
    'ż': 'z',
    'ž': 'z',
  };

  // ------------------------------------------------------------------
  // Name helpers
  // ------------------------------------------------------------------

  /// Trims and collapses repeated whitespace.
  static String collapse(String raw) =>
      raw.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// "juan miguel dela cruz" -> "Juan Miguel Dela Cruz";
  /// "o'brien-REYES" -> "O'Brien-Reyes".
  static String titleCase(String input) {
    final out = StringBuffer();
    var startOfWord = true;

    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);

      if (' -\'’.'.contains(ch)) {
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

  /// Returns an error message, or null when the name is acceptable.
  static String? nameError(
    String raw, {
    required String label,
    required bool isRequired,
    int minLetters = 2,
  }) {
    final v = collapse(raw);

    if (v.isEmpty) return isRequired ? '$label is required.' : null;

    if (v.length > 50) return '$label must be 50 characters or fewer.';

    if (RegExp(r'[0-9]').hasMatch(v)) {
      return '$label cannot contain numbers.';
    }

    if (!_nameChars.hasMatch(v)) {
      return '$label can only contain letters, spaces, hyphens (-), '
          "apostrophes (') and periods (.).";
    }

    if (RegExp("[.'’-]{2,}|(^|\\s)[-'’]|[-'’](\\s|\$)").hasMatch(v)) {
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

  // ------------------------------------------------------------------
  // Email
  // ------------------------------------------------------------------

  /// Lowercase a-z / 0-9 only; accents are folded (ñ -> n); everything
  /// else (spaces, hyphens, apostrophes, periods) is dropped.
  static String slug(String input) {
    final out = StringBuffer();

    for (final rune in input.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      final code = rune;

      final isLower = code >= 0x61 && code <= 0x7A;
      final isDigit = code >= 0x30 && code <= 0x39;

      if (isLower || isDigit) {
        out.write(ch);
      } else {
        final folded = _fold[ch];
        if (folded != null) out.write(folded);
      }
    }

    return out.toString();
  }

  /// surname.numericid@sti.checkmate.com
  /// The first and middle names are not included in the email.
  /// Returns null if a usable email cannot be generated.
  static String? buildEmail({
    required String firstName,
    required String middleName,
    required String lastName,
    required String teacherIdNo,
  }) {
    final surname = slug(lastName);
    final rawId = teacherIdNo.trim();

    final numericId = rawId.startsWith('CM-')
        ? rawId.substring(3).replaceAll('-', '')
        : rawId;

    if (surname.isEmpty || numericId.isEmpty) return null;

    return '$surname.$numericId@$emailDomain';
  }
}

// ---------- Shared form styling (same look as the Students dialogs) ----------

InputDecoration _fieldDecoration({String? errorText}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );

  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: CmTheme.activeSurface,
    errorText: errorText,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: border(CmTheme.activeLine),
    enabledBorder: border(CmTheme.activeLine),
    focusedBorder: border(CmTheme.activeInk, 1.5),
    errorBorder: border(CmTheme.redDanger),
    focusedErrorBorder: border(CmTheme.redDanger, 1.5),
  );
}

Widget _labeled(String label, Widget field) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: CmTheme.activeMuted,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      field,
    ],
  );
}

ButtonStyle get _primaryButtonStyle => FilledButton.styleFrom(
  backgroundColor: CmTheme.navy,
  disabledBackgroundColor: CmTheme.activeMuted,
  disabledForegroundColor: CmTheme.surfaceWhite,
  minimumSize: const Size.fromHeight(50),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

ButtonStyle get _secondaryButtonStyle => OutlinedButton.styleFrom(
  foregroundColor: CmTheme.activeInk,
  backgroundColor: CmTheme.activePage,
  side: BorderSide(color: CmTheme.activeLine),
  minimumSize: const Size.fromHeight(50),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

Widget _dialogShell({required Widget child}) {
  return Dialog(
    backgroundColor: CmTheme.activeSurface,
    surfaceTintColor: CmTheme.transparent,
    insetPadding: const EdgeInsets.all(24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: child,
      ),
    ),
  );
}

Widget _dialogHeader(String title, VoidCallback? onClose) {
  return Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: CmTheme.activeInk,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Close',
        icon: const Icon(Icons.close, size: 20),
        onPressed: onClose,
      ),
    ],
  );
}

Widget _spinner() => const SizedBox(
  width: 20,
  height: 20,
  child: CircularProgressIndicator(strokeWidth: 2, color: CmTheme.surfaceWhite),
);

// =============================================================
// SCREEN
// =============================================================

class TeachersScreen extends StatefulWidget {
  const TeachersScreen({super.key});

  @override
  State<TeachersScreen> createState() => _TeachersScreenState();
}

class _TeachersScreenState extends State<TeachersScreen> {
  List<Map<String, dynamic>> _teachers = [];
  List<Map<String, dynamic>> _subjects = [];
  List<String> _departments = [];
  Timer? _refreshTimer;
  bool _refreshing = false;
  int _revision = 0;

  Future<void> _refreshDirectory() async {
    if (!mounted || _loading || _refreshing || _busy.isNotEmpty ||
        ModalRoute.of(context)?.isCurrent == false || !TickerMode.of(context)) return;
    _refreshing = true;
    final revision = _revision;
    try {
      final next = await ApiService.getTeachers(await _token());
      if (!mounted || revision != _revision) return;
      setState(() => _teachers = next);
    } catch (_) {
      // Preserve the last successful list during a transient network failure.
    } finally {
      _refreshing = false;
    }
  }


  final _searchController = TextEditingController();
  String _query = '';

  bool _loading = true;
  String? _error;

  /// Teacher ids with a request in flight (prevents duplicate actions).
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) => _refreshDirectory());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await AuthStorage.getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Your session has expired. Please log in again.');
    }
    return token;
  }

  Future<void> _load({bool silent = false}) async {
    ++_revision;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final token = await _token();

      final (teachers, subjects, departments) = await (
        ApiService.getTeachers(token),
        ApiService.getSubjects(token),
        ApiService.getTeacherDepartments(token),
      ).wait;

      if (!mounted) return;

      setState(() {
        ++_revision;
        _teachers = teachers;
        _subjects = subjects;
        _departments = departments;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;

      if (silent && _teachers.isNotEmpty) {
        _snack(_clean(e), error: true);
        return;
      }

      setState(() {
        _error = _clean(e);
        _loading = false;
      });
    }
  }

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      CmTheme.feedbackSnackBar(
        message,
        color: error ? CmTheme.redDanger : CmTheme.emeraldSuccess,
      ),
    );
  }

  // ---------- lookups ----------

  bool _matches(Map<String, dynamic> t) {
    if (_query.isEmpty) return true;

    return _tName(t).toLowerCase().contains(_query) ||
        _tFirst(t).toLowerCase().contains(_query) ||
        _tMiddle(t).toLowerCase().contains(_query) ||
        _tLast(t).toLowerCase().contains(_query) ||
        _tTeacherId(t).toLowerCase().contains(_query) ||
        _tEmail(t).toLowerCase().contains(_query) ||
        (t['sti_email'] ?? '').toString().toLowerCase().contains(_query) ||
        (t['sti_branch'] ?? '').toString().toLowerCase().contains(_query) ||
        _tUsername(t).toLowerCase().contains(_query) ||
        _tDepartment(t).toLowerCase().contains(_query) ||
        _assignmentSearchText(t).contains(_query);
  }

  // =========================
  // ADD
  // =========================

  Future<void> _showAddDialog() async {
    _Credentials? creds;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TeacherFormDialog(
        teachers: _teachers,
        subjects: _subjects,
        departments: _departments,
        onSubmit: (input) async {
          final token = await _token();

          final created = await ApiService.createTeacher(
            token: token,
            firstName: input.firstName,
            middleName: input.middleName,
            lastName: input.lastName,
            department: input.department,
            stiEmail: input.stiEmail,
            stiBranch: input.branch,
            temporaryPassword: input.password!,
            assignments: _assignmentPayload(input.assignments),
          );

          creds = _Credentials(
            name: _tName(created),
            username: _tEmail(created).isEmpty ? input.email : _tEmail(created),
            password: input.password!,
          );
        },
      ),
    );

    if (ok != true || creds == null) return;

    await _load(silent: true);
    if (!mounted) return;

    await _showCredentials(creds!, title: 'Teacher account created');

  }

  // =========================
  // EDIT
  // =========================

  Future<void> _showEditDialog(Map<String, dynamic> teacher) async {
    final id = _tId(teacher);
    if (id == null || _busy.contains(id)) return;

    final before = _tAssignments(teacher);
    final oldEmail = _tEmail(teacher);
    String? newEmail;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TeacherFormDialog(
        teachers: _teachers,
        subjects: _subjects,
        departments: _departments,
        teacher: teacher,
        onSubmit: (input) async {
          final token = await _token();

          // Profile, status and assignments are saved in ONE server
          // transaction, so a conflict saves nothing. The server regenerates
          // the institutional email when a name part changed.
          final updated = await ApiService.updateTeacher(
            token: token,
            teacherId: id,
            firstName: input.firstName,
            middleName: input.middleName,
            lastName: input.lastName,
            department: input.department,
            stiEmail: input.stiEmail,
            stiBranch: input.branch,
            expectedName: _tRawName(teacher),
            isActive: input.isActive != _tActive(teacher)
                ? input.isActive
                : null,
            assignments: _assignmentsChanged(before, input.assignments)
                ? _assignmentPayload(input.assignments)
                : null,
          );

          newEmail = _tEmail(updated);
        },
      ),
    );

    if (ok != true) return;

    await _load(silent: true);
    if (!mounted) return;

    final changed =
        newEmail != null &&
        newEmail!.isNotEmpty &&
        newEmail!.toLowerCase() != oldEmail.toLowerCase();

    _snack(
      changed
          ? 'Teacher updated. Login email is now $newEmail.'
          : 'Teacher updated.',
    );
  }

  // =========================
  // ASSIGN SECTIONS
  // =========================

  Future<void> _showAssignDialog(Map<String, dynamic> teacher) async {
    final id = _tId(teacher);
    if (id == null || _busy.contains(id)) return;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AssignSectionsDialog(
        teacherName: _tName(teacher),
        teacherId: id,
        subjects: _subjects,
        initial: _tAssignments(teacher),
        onSave: (list) async {
          final token = await _token();
          await ApiService.setTeacherAssignments(
            token: token,
            teacherId: id,
            assignments: _assignmentPayload(list),
          );
        },
      ),
    );

    if (ok != true) return;

    await _load(silent: true);
    if (!mounted) return;
    _snack('Assignments updated.');
  }

  // =========================
  // RESET PASSWORD
  // =========================

  Future<void> _resetPassword(Map<String, dynamic> teacher) async {
    final id = _tId(teacher);
    if (id == null || _busy.contains(id)) return;

    final confirmed = await _confirm(
      title: 'Reset password?',
      message:
          'A new temporary password will replace ${_tName(teacher)}\'s '
          'current password. They must change it the next time they sign in.',
      confirmLabel: 'Reset Password',
    );
    if (confirmed != true) return;

    setState(() => _busy.add(id));

    try {
      final token = await _token();
      final password = await ApiService.resetTeacherPassword(
        token: token,
        teacherId: id,
      );

      if (!mounted) return;

      setState(() => _busy.remove(id));

      await _showCredentials(
        _Credentials(
          name: _tName(teacher),
          username: _tEmail(teacher).isEmpty
              ? _tUsername(teacher)
              : _tEmail(teacher),
          password: password,
        ),
        title: 'Password reset',
      );

      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy.remove(id));
      _snack(_clean(e), error: true);
    }
  }

  // =========================
  // ENABLE / DISABLE
  // =========================

  Future<void> _toggleActive(Map<String, dynamic> teacher) async {
    final id = _tId(teacher);
    if (id == null || _busy.contains(id)) return;

    final enable = !_tActive(teacher);

    if (!enable) {
      final confirmed = await _confirm(
        title: 'Disable ${_tName(teacher)}?',
        message:
            'They will no longer be able to sign in or use CheckMate '
            'until the account is enabled again.',
        confirmLabel: 'Disable',
      );
      if (confirmed != true) return;
    }

    setState(() => _busy.add(id));

    try {
      final token = await _token();
      await ApiService.setTeacherActive(
        token: token,
        teacherId: id,
        active: enable,
      );

      if (!mounted) return;
      setState(() => _busy.remove(id));
      _snack(enable ? 'Account enabled.' : 'Account disabled.');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy.remove(id));
      _snack(_clean(e), error: true);
    }
  }

  // =========================
  // DELETE
  // =========================

  Future<void> _delete(Map<String, dynamic> teacher) async {
    final id = _tId(teacher);
    if (id == null || _busy.contains(id)) return;

    final released = _tAssignments(teacher)
        .fold<int>(0, (n, a) => n + a.sections.length);

    final confirmed = await _confirm(
      title: 'Delete ${_tName(teacher)}?',
      message: released == 0
          ? 'This permanently deletes the teacher account. This cannot be '
                'undone.'
          : 'This permanently deletes the teacher account. Its $released '
                'section assignment${released == 1 ? '' : 's'} will be '
                'released so another teacher can take them. The sections, '
                'students and exams are kept. This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true) return;

    setState(() => _busy.add(id));

    try {
      final token = await _token();
      await ApiService.deleteTeacher(token: token, teacherId: id);

      if (!mounted) return;
      setState(() => _busy.remove(id));
      _snack('Teacher deleted.');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy.remove(id));
      _snack(_clean(e), error: true);
    }
  }

  // =========================
  // DIALOG HELPERS
  // =========================

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: CmTheme.activeSurface,
        surfaceTintColor: CmTheme.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(message, style: TextStyle(color: CmTheme.activeMuted)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: CmTheme.activeInk),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: destructive ? CmTheme.redDanger : CmTheme.navy,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _showCredentials(_Credentials creds, {required String title}) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CredentialsDialog(creds: creds, title: title),
    );
  }

  void _onAction(String action, Map<String, dynamic> teacher) {
    switch (action) {
      case 'edit':
        _showEditDialog(teacher);
      case 'sections':
        _showAssignDialog(teacher);
      case 'reset':
        _resetPassword(teacher);
      case 'toggle':
        _toggleActive(teacher);
      case 'delete':
        _delete(teacher);
    }
  }

  // =========================
  // BUILD
  // =========================

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Refresh context-free styles on theme changes.
    return Scaffold(
      appBar: AppBar(title: const Text('Teachers')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        backgroundColor: CmTheme.navy,
        foregroundColor: CmTheme.surfaceWhite,
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Add Teacher'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: CmTheme.raisedPanelShadow,
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Search teachers...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                  filled: true,
                  fillColor: CmTheme.cardSurface(context),
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: CmTheme.hairline(context)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: CmTheme.hairline(context)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: CmTheme.primaryInk(context),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(onRefresh: _load, child: _buildBody()),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: CmTheme.redDanger),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final visible = _teachers.where(_matches).toList();

    if (visible.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 100),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                children: [
                  Icon(
                    _teachers.isEmpty ? Icons.people_outline : Icons.search_off,
                    size: 56,
                    color: _teachers.isEmpty ? null : CmTheme.activeMuted,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No teachers found',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  if (_teachers.isEmpty) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Add a teacher account to get started.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _showAddDialog,
                      icon: const Icon(Icons.add),
                      label: const Text('Add Teacher'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      itemCount: visible.length,
      itemBuilder: (context, index) => _teacherCard(visible[index]),
    );
  }

  Widget _chip(String text, {Color? color, Color? background}) {
    final fg = color ?? CmTheme.activeMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background ?? CmTheme.activeMuted.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  Widget _teacherCard(Map<String, dynamic> teacher) {
    final id = _tId(teacher);
    final busy = id != null && _busy.contains(id);
    final active = _tActive(teacher);
    final name = _tName(teacher);
    final email = _tEmail(teacher);
    final assignments = _tAssignments(teacher);

    final teacherNo = _tTeacherId(teacher);
    final department = _tDepartment(teacher);
    final branch = (teacher['sti_branch'] ?? '').toString();
    final sti = (teacher['sti_email'] ?? '').toString();
    final incomplete = teacherNo.isEmpty || department.isEmpty || branch.isEmpty || sti.isEmpty;

    final meta = [
      if (teacherNo.isNotEmpty) 'ID $teacherNo',
      if (department.isNotEmpty) department,
      if (branch.isNotEmpty) branch,
    ].join('  •  ');

    return Card(
      elevation: 0,
      color: CmTheme.activeSurface,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: CmTheme.activeLine),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: busy ? null : () => _showEditDialog(teacher),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: CmTheme.navy.withValues(alpha: 0.07),
                foregroundColor: CmTheme.activeInk,
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : '?',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: CmTheme.activeInk,
                          ),
                        ),
                        active
                            ? _chip(
                                'Active',
                                color: CmTheme.activeInk,
                                background: CmTheme.emeraldSuccess.withValues(
                                  alpha: 0.14,
                                ),
                              )
                            : _chip('Disabled'),
                        if (teacher['name_corrected'] == true) _chip('Name corrected'),
                        if (incomplete)
                          _chip(
                            'Profile incomplete',
                            color: CmTheme.activeInk,
                            background: CmTheme.amberWarning.withValues(
                              alpha: 0.16,
                            ),
                          ),
                      ],
                    ),
                    if (email.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          email,
                          style: TextStyle(color: CmTheme.activeMuted),
                        ),
                      ),
                    if (sti.isNotEmpty) Text(sti, style: TextStyle(color: CmTheme.activeMuted)),
                    if (meta.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          meta,
                          style: TextStyle(
                            color: CmTheme.activeMuted,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (assignments.isEmpty)
                      Text(
                        'No assignments yet',
                        style: TextStyle(
                          color: CmTheme.activeMuted,
                          fontSize: 12,
                        ),
                      )
                    else
                      for (final a in assignments)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                a.subjectName,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: CmTheme.activeInk,
                                ),
                              ),
                              for (final sec
                                  in (a.sections.values.toList()..sort(
                                    (x, y) => x.section.compareTo(y.section),
                                  )))
                                _chip(
                                  sec.section,
                                  color: CmTheme.activeInk,
                                  background: CmTheme.navy.withValues(
                                    alpha: 0.07,
                                  ),
                                ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                PopupMenuButton<String>(
                  tooltip: 'Actions',
                  onSelected: (action) => _onAction(action, teacher),
                  itemBuilder: (_) => [
                    _menuItem('edit', Icons.edit_outlined, 'Edit'),
                    _menuItem(
                      'sections',
                      Icons.class_outlined,
                      'Assign Sections',
                    ),
                    _menuItem('reset', Icons.lock_reset, 'Reset Password'),
                    _menuItem(
                      'toggle',
                      active
                          ? Icons.block_outlined
                          : Icons.check_circle_outline,
                      active ? 'Disable Account' : 'Enable Account',
                    ),
                    _menuItem(
                      'delete',
                      Icons.delete_outline,
                      'Delete',
                      danger: true,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    bool danger = false,
  }) {
    final color = danger ? CmTheme.redDanger : CmTheme.activeInk;
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(color: color)),
        ],
      ),
    );
  }
}

// =============================================================
// ADD / EDIT FORM
// =============================================================

class _TeacherInput {
  _TeacherInput({
    required this.firstName,
    required this.middleName,
    required this.lastName,
    required this.email,
    required this.stiEmail,
    required this.branch,
    required this.department,
    required this.assignments,
    required this.isActive,
    this.password,
  });

  final String firstName;
  final String middleName;
  final String lastName;
  final String email; // generated; shown to the admin, regenerated server-side
  final String stiEmail, branch;
  final String department;
  final List<_SubjectAssignment> assignments;
  final bool isActive;
  final String? password; // only set when creating
}

class _TeacherFormDialog extends StatefulWidget {
  const _TeacherFormDialog({
    required this.teachers,
    required this.subjects,
    required this.departments,
    required this.onSubmit,
    this.teacher,
  });

  final List<Map<String, dynamic>> teachers;
  final List<Map<String, dynamic>> subjects;
  final List<String> departments;
  final Map<String, dynamic>? teacher;
  final Future<void> Function(_TeacherInput input) onSubmit;

  @override
  State<_TeacherFormDialog> createState() => _TeacherFormDialogState();
}

class _TeacherFormDialogState extends State<_TeacherFormDialog> {
  final _sti = TextEditingController();
  final _branch = TextEditingController(text: 'STI College-Malolos');
  final _teacherNo = TextEditingController();
  final _first = TextEditingController();
  final _middle = TextEditingController();
  final _last = TextEditingController();
  final _password = TextEditingController();

  final _editorKey = GlobalKey<_AssignmentEditorState>();

  String? _department;
  bool _active = true;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.teacher != null;
  int? get _editId => widget.teacher == null ? null : _tId(widget.teacher!);

  /// An account created before Teacher IDs / split names existed.
  bool get _legacy =>
      _isEdit &&
      (_tTeacherId(widget.teacher!).isEmpty ||
          _tFirst(widget.teacher!).isEmpty);

  @override
  void initState() {
    super.initState();

    final t = widget.teacher;
    if (t != null) {
      _sti.text = (t['sti_email'] ?? '').toString();
      _branch.text = (t['sti_branch'] ?? '').toString();
      _teacherNo.text = _tTeacherId(t);
      _first.text = _tFirst(t);
      _middle.text = _tMiddle(t);
      _last.text = _tLast(t);
      _active = _tActive(t);

      final dept = _tDepartment(t);
      _department = widget.departments.contains(dept) ? dept : null;
    }
  }

  @override
  void dispose() {
    _sti.dispose();
    _branch.dispose();
    _teacherNo.dispose();
    _first.dispose();
    _middle.dispose();
    _last.dispose();
    _password.dispose();
    super.dispose();
  }

  // ---------- validation ----------

  String? _teacherNoError(String raw) {
    if (!_isEdit) return null;
    if (raw.trim().isEmpty) return null; // Legacy profile gets ID on save.
    final base = _Identity.teacherIdError(raw);
    if (base != null) return base;

    final v = raw.trim().toLowerCase();
    final taken = widget.teachers.any(
      (t) => _tId(t) != _editId && _tTeacherId(t).toLowerCase() == v,
    );

    return taken
        ? 'This Teacher ID No. already belongs to another teacher.'
        : null;
  }

  String? _firstError(String raw) =>
      _Identity.nameError(raw, label: 'First name', isRequired: true);

  String? _middleError(String raw) => _Identity.nameError(
    raw,
    label: 'Middle name',
    isRequired: false,
    minLetters: 1,
  );

  String? _lastError(String raw) =>
      _Identity.nameError(raw, label: 'Last name', isRequired: true);

  String? _passwordError(String raw) {
    if (_isEdit) return null;
    if (raw.isEmpty) return 'Temporary password is required.';
    if (raw.length < 8) return 'Use at least 8 characters.';
    return null;
  }

  String? _generatedEmail() {
    if (!_isEdit || _teacherNo.text.trim().isEmpty) return null;
    if (_teacherNoError(_teacherNo.text) != null ||
        _firstError(_first.text) != null ||
        _middleError(_middle.text) != null ||
        _lastError(_last.text) != null) {
      return null;
    }

    final t = widget.teacher;
    if (t != null && _first.text.trim() == _tFirst(t) &&
        _middle.text.trim() == _tMiddle(t) && _last.text.trim() == _tLast(t)) {
      return _tEmail(t);
    }
    final email = _Identity.buildEmail(
      firstName: _Identity.normalizeName(_first.text),
      middleName: _Identity.normalizeName(_middle.text),
      lastName: _Identity.normalizeName(_last.text),
      teacherIdNo: _teacherNo.text,
    );

    if (email == null || email.split('@').first.length > 64) return null;

    return email;
  }

  String? _emailError(String? email) {
    if (email == null) return null;

    final taken = widget.teachers.any(
      (t) =>
          _tId(t) != _editId &&
          (_tEmail(t).toLowerCase() == email ||
              _tUsername(t).toLowerCase() == email),
    );

    return taken
        ? 'The generated email is already used by another account.'
        : null;
  }

  // ---------- helpers ----------

  static String _generatePassword() {
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghijkmnopqrstuvwxyz';
    const digits = '23456789';
    const symbols = '!@#\$%&*?';
    final all = upper + lower + digits + symbols;
    final rnd = Random.secure();

    String pick(String s) => s[rnd.nextInt(s.length)];

    final chars = [
      pick(upper),
      pick(lower),
      pick(digits),
      pick(symbols),
      for (var i = 0; i < 8; i++) pick(all),
    ]..shuffle(rnd);

    return chars.join();
  }

  /// Name fields tidy themselves (capitalisation, spaces) when you leave them.
  Widget _nameField(TextEditingController controller, String? error) {
    return Focus(
      onFocusChange: (hasFocus) {
        if (!hasFocus) {
          setState(() {
            controller.text = _Identity.normalizeName(controller.text);
          });
        }
      },
      child: TextField(
        controller: controller,
        enabled: !_saving,
        textCapitalization: TextCapitalization.words,
        inputFormatters: [LengthLimitingTextInputFormatter(60)],
        onChanged: (_) => setState(() {}),
        decoration: _fieldDecoration(
          errorText: controller.text.trim().isEmpty ? null : error,
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_saving) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      // Sections ticked but not yet added with "Add assignment" are
      // included, so nothing the admin selected is silently dropped.
      final editor = _editorKey.currentState;
      editor?.commitStaged();

      await widget.onSubmit(
        _TeacherInput(
          firstName: _Identity.normalizeName(_first.text),
          middleName: _Identity.normalizeName(_middle.text),
          lastName: _Identity.normalizeName(_last.text),
          email: _isEdit ? (_generatedEmail() ?? '') : '',
          stiEmail: _sti.text.trim(),
          branch: _branch.text.trim(),
          department: _department!,
          assignments: editor?.assignments ?? const [],
          isActive: _active,
          password: _isEdit ? null : _password.text,
        ),
      );

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _clean(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Refresh context-free styles on theme changes.
    final firstError = _firstError(_first.text);
    final middleError = _middleError(_middle.text);
    final lastError = _lastError(_last.text);
    final passwordError = _passwordError(_password.text);

    final email = _generatedEmail();
    final emailError = _emailError(email);


    final oldEmail = _isEdit ? _tEmail(widget.teacher!).toLowerCase() : '';
    final emailWillChange =
        _isEdit && email != null && oldEmail.isNotEmpty && email != oldEmail;

    final sti = _sti.text.trim();
    final validSti = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(sti) &&
        !sti.toLowerCase().endsWith('@sti.checkmate.com') &&
        sti.toLowerCase() != email?.toLowerCase();
    final valid =
        validSti && _branch.text.trim().isNotEmpty &&
        firstError == null &&
        middleError == null &&
        lastError == null &&
        (_isEdit
            ? (_teacherNo.text.trim().isEmpty ||
                  (email != null && emailError == null))
            : true) &&
        _department != null &&
        passwordError == null;

    return _dialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _dialogHeader(
            _isEdit ? 'Edit Teacher' : 'Add Teacher',
            _saving ? null : () => Navigator.pop(context, false),
          ),
          if (_legacy) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: CmTheme.hairline(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'This account (${_tName(widget.teacher!)}) was created before '
                'Teacher IDs and separate name fields existed. Enter the '
                'details below to complete the profile. Saving will change '
                'the login email to the generated institutional address.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: CmTheme.primaryInk(context),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          _labeled(
            'Teacher ID No. (automatic)',
            InputDecorator(
              decoration: _fieldDecoration(),
              child: Text(
                _isEdit
                    ? (_teacherNo.text.isEmpty
                          ? 'Assigned when profile is saved'
                          : _teacherNo.text)
                    : 'Generated when the account is created',
                style: TextStyle(color: CmTheme.mutedInk(context)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _labeled('First Name', _nameField(_first, firstError)),
          const SizedBox(height: 14),
          _labeled('Middle Name (optional)', _nameField(_middle, middleError)),
          const SizedBox(height: 14),
          _labeled('Last Name', _nameField(_last, lastError)),
          const SizedBox(height: 14),
          _labeled(
            'STI Email',
            TextField(controller: _sti, enabled: !_saving, maxLength: 254,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              decoration: _fieldDecoration(errorText: sti.isEmpty || validSti ? null :
                'Enter a separate STI email address.').copyWith(counterText: '')),
          ),
          const SizedBox(height: 14),
          _labeled('STI Branch',
            TextField(controller: _branch, enabled: !_saving, maxLength: 120,
              onChanged: (_) => setState(() {}),
              decoration: _fieldDecoration().copyWith(counterText: ''))),
          const SizedBox(height: 14),
          _labeled(
            'CheckMate Email (generated)',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: CmTheme.pageBackground(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: emailError == null
                          ? CmTheme.hairline(context)
                          : CmTheme.redDanger,
                    ),
                  ),
                  child: SelectableText(
                    email ??
                        (_isEdit
                            ? 'Complete the teacher profile to generate email'
                            : 'Generated automatically when the account is created'),
                    style: TextStyle(
                      color: email == null
                          ? CmTheme.mutedInk(context)
                          : CmTheme.primaryInk(context),
                      fontWeight: email == null
                          ? FontWeight.w400
                          : FontWeight.w600,
                    ),
                  ),
                ),
                if (emailError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      emailError,
                      style: const TextStyle(
                        color: CmTheme.redDanger,
                        fontSize: 12,
                      ),
                    ),
                  )
                else if (emailWillChange)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      'The login email will change from '
                      '${_tEmail(widget.teacher!)}. Tell the teacher.',
                      style: TextStyle(
                        color: CmTheme.primaryInk(context),
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _labeled(
            'Department',
            widget.departments.isEmpty
                ? Text(
                    'No departments available.',
                    style: TextStyle(color: CmTheme.mutedInk(context)),
                  )
                : DropdownButtonFormField<String>(
                    initialValue: _department,
                    isExpanded: true,
                    decoration: _fieldDecoration(),
                    hint: const Text('Choose a department'),
                    items: [
                      for (final d in widget.departments)
                        DropdownMenuItem<String>(
                          value: d,
                          child: Text(d, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _department = value),
                  ),
          ),
          const SizedBox(height: 14),
          _AssignmentEditor(
            key: _editorKey,
            subjects: widget.subjects,
            initial: _isEdit ? _tAssignments(widget.teacher!) : const [],
            teacherId: _editId,
            enabled: !_saving,
          ),
          if (!_isEdit) ...[
            const SizedBox(height: 14),
            _labeled(
              'Temporary Password',
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _password,
                      enabled: !_saving,
                      onChanged: (_) => setState(() {}),
                      decoration: _fieldDecoration(
                        errorText: _password.text.trim().isEmpty
                            ? null
                            : passwordError,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CmTheme.primaryInk(context),
                        side: BorderSide(color: CmTheme.hairline(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _saving
                          ? null
                          : () => setState(
                              () => _password.text = _generatePassword(),
                            ),
                      icon: const Icon(Icons.autorenew, size: 18),
                      label: const Text('Generate'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_isEdit) ...[
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _active,
              onChanged: _saving ? null : (v) => setState(() => _active = v),
              title: const Text('Account active'),
              subtitle: Text(
                _active
                    ? 'The teacher can sign in.'
                    : 'Disabled: the teacher cannot sign in or use the app.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: CmTheme.mutedInk(context),
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: CmTheme.redDanger),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: _secondaryButtonStyle,
                  onPressed: _saving
                      ? null
                      : () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: _primaryButtonStyle,
                  onPressed: valid && !_saving ? _submit : null,
                  child: _saving
                      ? _spinner()
                      : Text(
                          _isEdit ? 'Save Changes' : 'Create Teacher',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================
// SECTION ASSIGNMENTS (Subject + Section)
// =============================================================

class _AssignmentEditor extends StatefulWidget {
  const _AssignmentEditor({
    super.key,
    required this.subjects,
    required this.initial,
    this.teacherId,
    this.enabled = true,
  });

  /// Kept for the existing call sites. Subjects now come from Academic
  /// Management, per program.
  final List<Map<String, dynamic>> subjects;
  final List<_SubjectAssignment> initial;

  /// The teacher being edited (null when creating). Sections owned by this
  /// teacher stay selectable; sections owned by anyone else are disabled.
  final int? teacherId;
  final bool enabled;

  @override
  State<_AssignmentEditor> createState() => _AssignmentEditorState();
}

class _AssignmentEditorState extends State<_AssignmentEditor> {
  // Everything the teacher teaches, across all programs. The filters below
  // only narrow what can be picked next; they never change this set and
  // never touch the teacher's home department.
  late final Map<String, _SubjectAssignment> _draft = {
    for (final a in widget.initial)
      a.key: _SubjectAssignment(
        subjectId: a.subjectId,
        academicSubjectId: a.academicSubjectId,
        subjectName: a.subjectName,
        sections: {...a.sections},
      ),
  };

  // Filters: Department -> Program/Strand -> Subject -> Sections.
  List<Map<String, dynamic>> _programs = [];
  bool _loadingPrograms = true;
  String? _programsError;
  String? _filterDepartment;
  int? _programId;

  /// Year level chosen before the subject (the curriculum year it is taught).
  int? _yearLevel;

  List<Map<String, dynamic>> _programSubjects = [];
  bool _loadingSubjects = false;
  String? _subjectsError;

  /// academic_subjects.id of the chosen subject.
  int? _subjectId;

  /// School year of a finalized elective (null for a regular subject).
  String? _subjectSchoolYear;
  int _dropdownResets = 0;
  List<Map<String, dynamic>> _options = [];
  final Set<String> _staged = {};
  bool _loadingOptions = false;
  String? _optionsError;
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    _loadPrograms();
  }

  /// The full set to save (call [commitStaged] first).
  List<_SubjectAssignment> get assignments => _draft.values.toList();

  static int? _int(Object? v) => int.tryParse(v?.toString() ?? '');

  Future<String> _token() async {
    final token = await AuthStorage.getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Your session has expired. Please log in again.');
    }
    return token;
  }

  // ----- programs / departments (Academic Management) -----

  Future<void> _loadPrograms() async {
    setState(() {
      _loadingPrograms = true;
      _programsError = null;
    });

    try {
      final programs = await AcademicApi.programs(await _token());
      if (!mounted) return;
      setState(() {
        _programs = programs;
        _loadingPrograms = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _programsError = _clean(e);
        _loadingPrograms = false;
      });
    }
  }

  String _departmentOf(Map<String, dynamic> p) {
    if (p['level'] == 'shs') return 'Senior High School';
    final d = (p['department'] ?? '').toString().trim();
    return d.isEmpty ? 'College' : d;
  }

  List<String> get _departments =>
      {for (final p in _programs) _departmentOf(p)}.toList()..sort((a, b) {
        if (a == b) return 0;
        if (a == 'Senior High School') return 1;
        if (b == 'Senior High School') return -1;
        return a.compareTo(b);
      });

  List<Map<String, dynamic>> get _departmentPrograms =>
      _programs.where((p) => _departmentOf(p) == _filterDepartment).toList()
        ..sort(
          (a, b) => (a['code'] ?? '').toString().compareTo(
            (b['code'] ?? '').toString(),
          ),
        );

  Map<String, dynamic>? get _program {
    for (final p in _programs) {
      if (_int(p['id']) == _programId) return p;
    }
    return null;
  }

  bool get _programIsShs => _program?['level'] == 'shs';

  /// Year levels of the chosen program that have subjects.
  List<int> get _years => {
    for (final s in _programSubjects)
      if (_int(s['year_level']) != null) _int(s['year_level'])!,
  }.toList()..sort();

  /// Subjects taught in the chosen year level (one entry per subject).
  List<Map<String, dynamic>> get _yearSubjects {
    final seen = <String>{};
    return [
      for (final s in _programSubjects)
        if (_int(s['year_level']) == _yearLevel &&
            _int(s['id']) != null &&
            seen.add(_rowKey(s)))
          s,
    ];
  }

  /// A subject row is its subject + the school year its elective was
  /// finalized for (empty for a regular subject).
  String _rowKey(Map<String, dynamic> s) =>
      '${_int(s['id'])}|${(s['school_year'] ?? '').toString()}';

  Map<String, dynamic>? get _subject {
    for (final s in _yearSubjects) {
      if (_int(s['id']) == _subjectId &&
          (s['school_year'] ?? '').toString() == (_subjectSchoolYear ?? '')) {
        return s;
      }
    }
    return null;
  }

  String _termLabel(int? term) => term == 1
      ? '1st Sem'
      : (term == 2 ? '2nd Sem' : (term == null ? '' : 'Term $term'));

  /// Draft key of the chosen subject: its subjects row when it has one (so it
  /// merges with what the teacher already teaches), else the academic id.
  String? get _subjectDraftKey {
    final s = _subject;
    if (s == null) return null;
    final legacy = _int(s['legacy_subject_id']);
    return legacy != null ? 's$legacy' : 'a${_int(s['id'])}';
  }

  String _optKey(Map<String, dynamic> o) =>
      '${(o['section'] ?? '').toString().toLowerCase()}|'
      '${(o['school_year'] ?? '').toString()}|'
      '${(o['semester'] ?? '').toString()}';

  bool _ownedByOther(Map<String, dynamic> o) {
    final owner = int.tryParse(o['teacher_id']?.toString() ?? '');
    return owner != null && owner != widget.teacherId;
  }

  bool get _stagedChanged {
    final key = _subjectDraftKey;
    if (key == null) return false;
    final current = _draft[key]?.sections.keys.toSet() ?? <String>{};
    return current.length != _staged.length || !current.containsAll(_staged);
  }

  void _clearPick() {
    _requestSeq++;
    _yearLevel = null;
    _subjectId = null;
    _subjectSchoolYear = null;
    _programSubjects = [];
    _subjectsError = null;
    _loadingSubjects = false;
    _options = [];
    _optionsError = null;
    _loadingOptions = false;
    _staged.clear();
    _dropdownResets++;
  }

  // Changing a filter resets only the unsaved picks below it.
  void _pickDepartment(String? value) {
    setState(() {
      _filterDepartment = value;
      _programId = null;
      _clearPick();
    });
  }

  Future<void> _pickProgram(int? id) async {
    setState(() {
      _programId = id;
      _clearPick();
    });
    if (id != null) await _loadSubjects(id);
  }

  Future<void> _loadSubjects(int programId) async {
    final seq = ++_requestSeq;
    setState(() {
      _loadingSubjects = true;
      _subjectsError = null;
    });

    try {
      final rows = await ApiService.getProgramSubjects(
        await _token(),
        programId,
      );
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _programSubjects = rows;
        _loadingSubjects = false;
      });
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _subjectsError = _clean(e);
        _loadingSubjects = false;
      });
    }
  }

  // Changing the year level resets the unsaved subject and section picks.
  void _pickYear(int? year) {
    setState(() {
      _requestSeq++;
      _yearLevel = year;
      _subjectId = null;
      _subjectSchoolYear = null;
      _options = [];
      _optionsError = null;
      _loadingOptions = false;
      _staged.clear();
      _dropdownResets++;
    });
  }

  Future<void> _showFinalizeElectiveDialog(String name) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Elective not finalized'),
        content: Text(
          '"$name" is an elective slot and no elective has been finalized '
          'for it yet.\n\nOpen Academic Management, go to the Subjects tab '
          'and finalize an elective for this slot and school year. Then come '
          'back here to assign it.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            style: FilledButton.styleFrom(backgroundColor: CmTheme.navy),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickSubject(String? rowKey) async {
    Map<String, dynamic>? row;
    if (rowKey != null) {
      for (final s in _yearSubjects) {
        if (_rowKey(s) == rowKey) row = s;
      }
    }

    // An elective slot with nothing finalized cannot be assigned yet.
    if (row != null && row['needs_finalization'] == true) {
      setState(() => _dropdownResets++);
      await _showFinalizeElectiveDialog(
        (row['name'] ?? 'This subject').toString(),
      );
      return;
    }

    final id = row == null ? null : _int(row['id']);
    final sy = (row?['school_year'] ?? '').toString();

    setState(() {
      _requestSeq++;
      _subjectId = id;
      _subjectSchoolYear = sy.isEmpty ? null : sy;
      _options = [];
      _optionsError = null;
      _staged.clear();
      final key = _subjectDraftKey;
      if (key != null) _staged.addAll(_draft[key]?.sections.keys ?? []);
    });

    if (id != null) await _loadOptions();
  }

  Future<void> _loadOptions() async {
    final subjectId = _subjectId;
    final programId = _programId;
    if (subjectId == null || programId == null) return;

    final seq = ++_requestSeq;

    setState(() {
      _loadingOptions = true;
      _optionsError = null;
    });

    try {
      final rows = await ApiService.getProgramTeachingOptions(
        await _token(),
        academicSubjectId: subjectId,
        programId: programId,
        // Only the sections of the year and semester the subject is taught.
        yearLevel: _yearLevel,
        term: _int(_subject?['term']),
        // A finalized elective only applies to its school year's sections.
        schoolYear: _subjectSchoolYear,
      );

      if (!mounted || seq != _requestSeq) return;

      setState(() {
        _options = rows;
        _loadingOptions = false;
      });
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;

      setState(() {
        _optionsError = _clean(e);
        _loadingOptions = false;
      });
    }
  }

  void _commit() {
    final id = _subjectId;
    final subject = _subject;
    final key = _subjectDraftKey;
    if (id == null || subject == null || key == null) return;

    final existing = _draft[key];

    if (_staged.isEmpty) {
      _draft.remove(key);
    } else {
      final sections = <String, _Sec>{};

      for (final o in _options) {
        final secKey = _optKey(o);
        if (!_staged.contains(secKey)) continue;

        sections[secKey] = _Sec(
          section: (o['section'] ?? '').toString(),
          schoolYear: (o['school_year'] ?? '').toString(),
          semester: (o['semester'] ?? '').toString(),
          yearLevel: int.tryParse(o['year_level']?.toString() ?? ''),
          programCode: (o['program_code'] ?? '').toString(),
          programLevel: (o['program_level'] ?? '').toString(),
        );
      }

      // Sections of other programs stay staged but are not listed here:
      // keep them exactly as they were saved.
      for (final secKey in _staged) {
        final prev = existing?.sections[secKey];
        if (prev != null) sections.putIfAbsent(secKey, () => prev);
      }

      _draft[key] = _SubjectAssignment(
        subjectId: _int(subject['legacy_subject_id']),
        academicSubjectId: id,
        subjectName: (subject['name'] ?? existing?.subjectName ?? 'Subject')
            .toString(),
        sections: sections,
      );
    }

    _subjectId = null;
    _subjectSchoolYear = null;
    _options = [];
    _staged.clear();
    _dropdownResets++;
  }

  /// Called by the parent right before saving.
  void commitStaged() {
    if (_subjectId != null && _stagedChanged) setState(_commit);
  }

  void _remove(String draftKey, String sectionKey) {
    setState(() {
      final a = _draft[draftKey];
      if (a == null) return;

      a.sections.remove(sectionKey);
      if (a.sections.isEmpty) _draft.remove(draftKey);
      if (_subjectDraftKey == draftKey) _staged.remove(sectionKey);
    });
  }

  BoxDecoration get _cardDecoration => BoxDecoration(
    color: CmTheme.activeSurface,
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: CmTheme.activeLine),
  );

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Refresh context-free styles on theme changes.
    final enabled = widget.enabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _labeled('Assignment Department', _departmentFilter(enabled)),
        if (_filterDepartment != null) ...[
          const SizedBox(height: 14),
          _labeled('Program / Strand', _programFilter(enabled)),
        ],
        const SizedBox(height: 14),
        if (_programId != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _cardDecoration,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Section Assignments',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: CmTheme.primaryInk(context),
                  ),
                ),
                const SizedBox(height: 12),
                _subjectArea(enabled),
                if (_subjectId != null) ...[
                  const SizedBox(height: 14),
                  _sectionsArea(enabled),
                ],
                const SizedBox(height: 14),
                _assignedList(enabled),
              ],
            ),
          )
        else if (_draft.isNotEmpty)
          // Saved assignments stay visible whatever the filters are.
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _cardDecoration,
            child: _assignedList(enabled),
          )
        else
          Text(
            'Choose a department and a program or strand to assign '
            'sections.',
            style: TextStyle(fontSize: 12.5, color: CmTheme.mutedInk(context)),
          ),
      ],
    );
  }

  Widget _departmentFilter(bool enabled) {
    if (_loadingPrograms) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    if (_programsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _programsError!,
            style: const TextStyle(color: CmTheme.redDanger),
          ),
          TextButton(onPressed: _loadPrograms, child: const Text('Retry')),
        ],
      );
    }

    return DropdownButtonFormField<String>(
      key: ValueKey('dept-$_dropdownResets-$_filterDepartment'),
      initialValue: _filterDepartment,
      isExpanded: true,
      decoration: _fieldDecoration(),
      hint: const Text('Choose a department'),
      items: [
        for (final d in _departments)
          DropdownMenuItem<String>(
            value: d,
            child: Text(d, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: enabled ? _pickDepartment : null,
    );
  }

  Widget _programFilter(bool enabled) {
    return DropdownButtonFormField<int>(
      key: ValueKey('program-$_filterDepartment-$_programId'),
      initialValue: _programId,
      isExpanded: true,
      decoration: _fieldDecoration(),
      hint: const Text('Choose a program or strand'),
      items: [
        for (final p in _departmentPrograms)
          if (_int(p['id']) != null)
            DropdownMenuItem<int>(
              value: _int(p['id']),
              child: Text(
                '${p['code'] ?? ''} - ${p['name'] ?? ''}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
      onChanged: enabled ? _pickProgram : null,
    );
  }

  Widget _subjectArea(bool enabled) {
    if (_loadingSubjects) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_subjectsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _subjectsError!,
            style: const TextStyle(color: CmTheme.redDanger),
          ),
          TextButton(
            onPressed: () => _loadSubjects(_programId!),
            child: const Text('Retry'),
          ),
        ],
      );
    }

    if (_programSubjects.isEmpty) {
      return Text(
        'This program has no published curriculum subjects yet. Add them in '
        'Academic Management first.',
        style: TextStyle(color: CmTheme.activeMuted),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _labeled(
          'Year Level',
          DropdownButtonFormField<int>(
            key: ValueKey('year-$_programId-$_dropdownResets-$_yearLevel'),
            initialValue: _yearLevel,
            isExpanded: true,
            decoration: _fieldDecoration(),
            hint: const Text('Choose a year level'),
            items: [
              for (final y in _years)
                DropdownMenuItem<int>(
                  value: y,
                  child: Text(_yearLabel(y, shs: _programIsShs)),
                ),
            ],
            onChanged: enabled ? _pickYear : null,
          ),
        ),
        if (_yearLevel != null) ...[
          const SizedBox(height: 14),
          _labeled(
            'Subject',
            DropdownButtonFormField<String>(
              key: ValueKey(
                'subject-$_programId-$_yearLevel-$_dropdownResets-$_subjectId',
              ),
              initialValue: _subjectId == null
                  ? null
                  : '$_subjectId|${_subjectSchoolYear ?? ''}',
              isExpanded: true,
              decoration: _fieldDecoration(),
              hint: const Text('Choose a subject'),
              items: [
                for (final s in _yearSubjects)
                  DropdownMenuItem<String>(
                    value: _rowKey(s),
                    child: Text(
                      [
                        (s['code'] ?? '').toString().isEmpty
                            ? (s['name'] ?? '').toString()
                            : '${s['name']} (${s['code']})',
                        _termLabel(_int(s['term'])),
                        if ((s['school_year'] ?? '').toString().isNotEmpty)
                          (s['school_year']).toString(),
                        if (s['needs_finalization'] == true)
                          'not finalized yet',
                      ].where((p) => p.isNotEmpty).join(' · '),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: enabled ? _pickSubject : null,
            ),
          ),
        ],
      ],
    );
  }

  Widget _sectionsArea(bool enabled) {
    if (_loadingOptions) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_optionsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _optionsError!,
            style: const TextStyle(color: CmTheme.redDanger),
          ),
          TextButton(onPressed: _loadOptions, child: const Text('Retry')),
        ],
      );
    }

    if (_options.isEmpty) {
      return Text(
        'No sections exist for this year level and semester yet. Add them '
        'in the Sections screen first.',
        style: TextStyle(color: CmTheme.activeMuted),
      );
    }

    final groups = <int?, List<Map<String, dynamic>>>{};
    for (final o in _options) {
      groups
          .putIfAbsent(
            int.tryParse(o['year_level']?.toString() ?? ''),
            () => [],
          )
          .add(o);
    }

    final years = groups.keys.toList()
      ..sort((a, b) {
        if (a == null) return 1;
        if (b == null) return -1;
        return a.compareTo(b);
      });

    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - 8) / 2;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sections',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: CmTheme.activeInk,
              ),
            ),
            for (final y in years) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(
                  _yearLabel(y, shs: _programIsShs),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: CmTheme.activeMuted,
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final o in groups[y]!)
                    SizedBox(width: itemWidth, child: _sectionTile(o, enabled)),
                ],
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: CmTheme.activeInk,
                side: BorderSide(color: CmTheme.activeLine),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: enabled && _stagedChanged
                  ? () => setState(_commit)
                  : null,
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                _draft.containsKey(_subjectDraftKey)
                    ? 'Update assignment'
                    : 'Add assignment',
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _sectionTile(Map<String, dynamic> o, bool enabled) {
    final key = _optKey(o);
    final blocked = _ownedByOther(o);
    final owner = (o['teacher_name'] ?? 'another teacher').toString();

    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      activeColor: CmTheme.navy,
      value: !blocked && _staged.contains(key),
      onChanged: (!enabled || blocked)
          ? null
          : (on) => setState(() {
              on == true ? _staged.add(key) : _staged.remove(key);
            }),
      title: Text(
        (o['section'] ?? '').toString(),
        style: TextStyle(
          fontSize: 14,
          color: blocked
              ? CmTheme.activeMuted.withValues(alpha: 0.6)
              : CmTheme.activeInk,
        ),
      ),
      subtitle: blocked
          ? Text(
              'Assigned to $owner',
              style: TextStyle(fontSize: 11.5, color: CmTheme.activeMuted),
            )
          : null,
    );
  }

  /// Every saved + staged assignment, whatever the current filters are,
  /// grouped Program/Strand -> Subject -> Sections.
  Widget _assignedList(bool enabled) {
    if (_draft.isEmpty) {
      return Text(
        'No assignments yet. Choose a subject, tick its sections, then '
        'press "Add assignment".',
        style: TextStyle(fontSize: 12.5, color: CmTheme.activeMuted),
      );
    }

    // (program label, subject assignment, that program's sections)
    final rows = <(String, _SubjectAssignment, List<MapEntry<String, _Sec>>)>[];
    for (final a in _draft.values) {
      final byProgram = <String, List<MapEntry<String, _Sec>>>{};
      for (final e in a.sections.entries) {
        final label = e.value.programCode.isEmpty
            ? 'Other'
            : e.value.programCode;
        byProgram.putIfAbsent(label, () => []).add(e);
      }
      for (final p in byProgram.entries) {
        rows.add((p.key, a, p.value));
      }
    }
    rows.sort((x, y) {
      if (x.$1 == 'Other' && y.$1 != 'Other') return 1;
      if (y.$1 == 'Other' && x.$1 != 'Other') return -1;
      final byProgram = x.$1.compareTo(y.$1);
      return byProgram != 0
          ? byProgram
          : x.$2.subjectName.compareTo(y.$2.subjectName);
    });

    final children = <Widget>[];
    String? lastProgram;
    for (final (program, a, entries) in rows) {
      if (program != lastProgram) {
        lastProgram = program;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(
              program,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: CmTheme.activeMuted,
              ),
            ),
          ),
        );
      }

      entries.sort((x, y) {
        final byYear = (x.value.yearLevel ?? 99).compareTo(
          y.value.yearLevel ?? 99,
        );
        return byYear != 0
            ? byYear
            : x.value.section.compareTo(y.value.section);
      });

      children.add(
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: CmTheme.activePage,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                a.subjectName,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: CmTheme.activeInk,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final e in entries)
                    InputChip(
                      label: Text(e.value.section),
                      labelStyle: const TextStyle(fontSize: 12.5),
                      backgroundColor: CmTheme.activeSurface,
                      side: BorderSide(color: CmTheme.activeLine),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onDeleted: enabled ? () => _remove(a.key, e.key) : null,
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Assigned to this teacher',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: CmTheme.activeInk,
          ),
        ),
        const SizedBox(height: 8),
        ...children,
      ],
    );
  }
}

class _AssignSectionsDialog extends StatefulWidget {
  const _AssignSectionsDialog({
    required this.teacherName,
    required this.teacherId,
    required this.subjects,
    required this.initial,
    required this.onSave,
  });

  final String teacherName;
  final int teacherId;
  final List<Map<String, dynamic>> subjects;
  final List<_SubjectAssignment> initial;
  final Future<void> Function(List<_SubjectAssignment> list) onSave;

  @override
  State<_AssignSectionsDialog> createState() => _AssignSectionsDialogState();
}

class _AssignSectionsDialogState extends State<_AssignSectionsDialog> {
  final _editorKey = GlobalKey<_AssignmentEditorState>();
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final editor = _editorKey.currentState;
      editor?.commitStaged();

      await widget.onSave(editor?.assignments ?? const []);

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _clean(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Refresh context-free styles on theme changes.
    return _dialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _dialogHeader(
            'Assign Sections',
            _saving ? null : () => Navigator.pop(context, false),
          ),
          Text(
            widget.teacherName,
            style: TextStyle(color: CmTheme.mutedInk(context)),
          ),
          const SizedBox(height: 12),
          _AssignmentEditor(
            key: _editorKey,
            subjects: widget.subjects,
            initial: widget.initial,
            teacherId: widget.teacherId,
            enabled: !_saving,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: CmTheme.redDanger),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: _secondaryButtonStyle,
                  onPressed: _saving
                      ? null
                      : () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: _primaryButtonStyle,
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? _spinner()
                      : const Text(
                          'Save',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================
// ONE-TIME CREDENTIALS
// =============================================================

class _Credentials {
  const _Credentials({
    required this.name,
    required this.username,
    required this.password,
  });

  final String name;
  final String username;
  final String password;
}

class _CredentialsDialog extends StatefulWidget {
  const _CredentialsDialog({required this.creds, required this.title});

  final _Credentials creds;
  final String title;

  @override
  State<_CredentialsDialog> createState() => _CredentialsDialogState();
}

class _CredentialsDialogState extends State<_CredentialsDialog> {
  bool _copied = false;

  Future<void> _copy() async {
    final c = widget.creds;
    await Clipboard.setData(
      ClipboardData(
        text: 'Login: ${c.username}\nTemporary password: ${c.password}',
      ),
    );
    if (!mounted) return;
    setState(() => _copied = true);
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: CmTheme.activeMuted),
          ),
          const SizedBox(height: 4),
          SelectableText(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: CmTheme.activeInk,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Refresh context-free styles on theme changes.
    final c = widget.creds;

    return _dialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: CmTheme.primaryInk(context),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: CmTheme.pageBackground(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: CmTheme.hairline(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row('Teacher', c.name),
                _row('Login (email)', c.username.isEmpty ? '—' : c.username),
                _row('Temporary password', c.password),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Copy this now. The password will not be shown again, and the '
            'teacher must change it on first sign-in.',
            style: TextStyle(fontSize: 13, color: CmTheme.mutedInk(context)),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: _secondaryButtonStyle,
                  onPressed: _copy,
                  icon: Icon(
                    _copied ? Icons.check : Icons.copy_outlined,
                    size: 18,
                  ),
                  label: Text(_copied ? 'Copied' : 'Copy'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: _primaryButtonStyle,
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Done',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
