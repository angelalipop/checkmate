import 'package:postgres/postgres.dart';
import 'package:server/teachers/teacher_exception.dart';

/// The subjects row (what classes point at) for an Academic Management
/// subject. An existing row is reused (already linked, else the same code,
/// else the same name); a row is created only when none exists, so no
/// duplicate subject is made. With [create] false nothing is written.
Future<int?> legacySubjectFor(
  Session session,
  int academicSubjectId, {
  required bool create,
}) async {
  final acad = await session.execute(
    Sql.named('''
      SELECT code, name FROM academic_subjects
      WHERE id = @id AND is_deleted = FALSE
    '''),
    parameters: {'id': academicSubjectId},
  );

  if (acad.isEmpty) {
    throw TeacherException('The selected subject does not exist.');
  }

  final code = acad.first[0] as String?;
  final name = acad.first[1]! as String;

  final found = await session.execute(
    Sql.named('''
      SELECT id FROM subjects
      WHERE academic_subject_id = @a
         OR (
           academic_subject_id IS NULL
           AND (
             (@code::text IS NOT NULL AND LOWER(code) = LOWER(@code::text))
             OR LOWER(name) = LOWER(@name)
           )
         )
      ORDER BY (academic_subject_id IS NOT NULL) DESC, id
      LIMIT 1
    '''),
    parameters: {'a': academicSubjectId, 'code': code, 'name': name},
  );

  if (found.isNotEmpty) {
    final id = found.first[0]! as int;
    if (create) {
      await session.execute(
        Sql.named('''
          UPDATE subjects SET academic_subject_id = @a
          WHERE id = @id AND academic_subject_id IS NULL
        '''),
        parameters: {'a': academicSubjectId, 'id': id},
      );
    }
    return id;
  }

  if (!create) return null;

  final inserted = await session.execute(
    Sql.named('''
      INSERT INTO subjects (name, code, academic_subject_id)
      VALUES (@name, @code, @a)
      RETURNING id
    '''),
    parameters: {
      'name': name.length > 150 ? name.substring(0, 150) : name,
      'code': code,
      'a': academicSubjectId,
    },
  );

  return inserted.first[0]! as int;
}
