import 'package:server/academic/academic_exception.dart';

/// A school year may finish in its starting year or the following year.
String validatedSchoolYear(Object? value) {
  final text = value?.toString().trim() ?? '';
  if (RegExp(r'^[1-9][0-9]{3}-[0-9]{4}$').hasMatch(text)) {
    final first = int.parse(text.substring(0, 4));
    final last = int.parse(text.substring(5));
    if (last == first || last == first + 1) return text;
  }
  throw AcademicException(
    'Choose a school year such as 2026-2026 or 2026-2027.',
  );
}
