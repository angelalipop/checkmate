import 'dart:convert';
import 'package:dart_frog/dart_frog.dart';
import 'package:postgres/postgres.dart';
import 'package:server/database.dart';
import 'package:server/teachers/teacher_identity.dart';

const _read = '''
SELECT u.name, u.first_name, u.middle_name, u.last_name, u.sti_email,
       u.email, u.sti_branch, u.department, u.registered_name_corrected_at IS NULL,
       (SELECT string_agg(DISTINCT c.school_year, ', ' ORDER BY c.school_year)
        FROM classes c WHERE c.teacher_id = u.id AND btrim(c.school_year) <> '')
, u.is_test_account, u.teacher_id_no
FROM users u
WHERE u.id = @id AND u.role = 'teacher' AND u.is_active AND NOT u.must_change_password
''';

// PostgreSQL rechecks this predicate after a concurrent writer commits.
const _write = '''
UPDATE users SET name = @full, first_name = @first, middle_name = NULLIF(@middle, ''),
  last_name = @last, registered_name_corrected_at = NOW(), updated_at = NOW()
WHERE id = @id AND role = 'teacher' AND is_active AND NOT must_change_password
  AND registered_name_corrected_at IS NULL AND name = @previous
  AND btrim(regexp_replace(name, '[[:space:]]+', ' ', 'g')) <> @full
RETURNING name
''';

Response _reply(int code, Map<String, String> data) => Response.json(
  statusCode: code,
  body: data,
  headers: const {'Cache-Control': 'no-store'},
);

Future<Response> onRequest(RequestContext context) async {
  final req = context.request;
  final id = context.read<Map<String, dynamic>>()['userId'];
  if (id is! int || id <= 0) return _reply(401, {'message': 'Sign in again.'});
  if (req.method != HttpMethod.get && req.method != HttpMethod.put) {
    return _reply(405, {'message': 'Use GET or PUT.'});
  }
  try {
    if (req.method == HttpMethod.put) {
      final body = jsonDecode(await req.body());
      const keys = ['first', 'middle', 'last', 'previous'];
      Response invalid() =>
          _reply(400, {'message': 'Check the registered name and spelling.'});
      if (body is! Map<String, dynamic> ||
          body.length != keys.length ||
          keys.any((k) => body[k] is! String)) {
        return invalid();
      }
      final args = <String, dynamic>{'id': id, 'previous': body['previous']};
      final parts = <String>[];
      for (final key in keys.take(3)) {
        final part = TeacherIdentity.normalizeName(body[key] as String);
        final error = TeacherIdentity.nameError(
          part,
          label: key,
          isRequired: key != 'middle',
          minLetters: key == 'middle' ? 1 : 2,
        );
        if (error != null) return invalid();
        if (part.isNotEmpty) parts.add(part);
        args[key] = part;
      }
      args['full'] = parts.join(' ');
      if (parts.join(' ').length > 150) return invalid();
      final changed = await Database.pool.execute(
        Sql.named(_write),
        parameters: args,
      );
      if (changed.isEmpty) {
        return _reply(409, {
          'message':
              'Name unchanged, already corrected or updated elsewhere. Reload your account.',
        });
      }
    }
    final rows = await Database.pool.execute(
      Sql.named(_read),
      parameters: {'id': id},
    );
    if (rows.isEmpty) {
      return _reply(403, {'message': 'Active teacher account required.'});
    }
    final row = rows.single;
    const fields = [
      'name',
      'first',
      'middle',
      'last',
      'sti_email',
      'email',
      'sti_branch',
      'department',
      'can_edit',
      'years',
      'is_test_account', 'teacher_id_no',
    ];
    return _reply(200, {
      for (var i = 0; i < fields.length; i++)
        fields[i]: row[i]?.toString() ?? '',
    });
  } on FormatException {
    return _reply(400, {'message': 'Invalid profile input.'});
  } catch (_) {
    return _reply(500, {
      'message': 'Could not confirm your profile. Reload before trying again.',
    });
  }
}
