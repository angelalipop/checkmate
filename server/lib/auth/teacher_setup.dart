import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:postgres/postgres.dart';
import 'package:server/auth/password.dart';
import 'package:server/database.dart';

class TeacherSetup {
  static const _issue = '''
UPDATE users SET setup_digest=sha256(convert_to(@secret, 'UTF8')), setup_sent_at=now()
WHERE id=@id AND role='teacher' AND NOT is_test_account AND is_active
AND (setup_sent_at IS NULL OR setup_sent_at <= now()-interval '1 minute')
RETURNING sti_email, must_change_password
''';

  static const _use = '''
UPDATE users SET password_hash=@hash, must_change_password=false,
 setup_digest=NULL, recovery_hash=NULL, updated_at=now()
WHERE setup_digest=sha256(convert_to(@secret, 'UTF8'))
 AND role='teacher' AND NOT is_test_account AND is_active AND setup_sent_at > now()-interval '30 minutes'
RETURNING id
''';

  static Future<bool> complete(String secret, String password) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(secret) ||
        password.trim().length < 8 ||
        password.length > 128) {
      return false;
    }
    final params = {'secret': secret};
    final found = await Database.pool.execute(
      Sql.named('''
SELECT password_hash FROM users
WHERE setup_digest=sha256(convert_to(@secret, 'UTF8'))
 AND role='teacher' AND NOT is_test_account AND is_active AND setup_sent_at > now()-interval '30 minutes'
'''),
      parameters: params,
    );
    if (found.isEmpty || Password.verify(password, found.first[0]! as String)) {
      return false;
    }
    final changed = await Database.pool.execute(
      Sql.named(_use),
      parameters: {...params, 'hash': Password.hash(password)},
    );
    return changed.length == 1;
  }

  // Called only by admin routes, after the teacher transaction commits.
  static Future<bool> send(int id) async {
    final env = Platform.environment;
    final key = env['RESEND_API_KEY'] ?? '';
    final from = env['CHECKMATE_MAIL_FROM'] ?? '';
    final base = Uri.tryParse(env['CHECKMATE_PUBLIC_API_URL'] ?? '');
    if (key.isEmpty ||
        from.isEmpty ||
        base == null ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.scheme != 'https' &&
            !(base.scheme == 'http' &&
                const ['localhost', '127.0.0.1'].contains(base.host)))) {
      return false;
    }
    final random = Random.secure();
    final secret = base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final params = {'id': id, 'secret': secret};
    final client = HttpClient();
    try {
      final rows = await Database.pool.execute(
        Sql.named(_issue),
        parameters: params,
      );
      if (rows.isEmpty) return false;
      final email = rows.first[0]! as String;
      final title = rows.first[1] == true
          ? 'Activate your CheckMate teacher account'
          : 'Reset your CheckMate password';
      final link = base.replace(
        pathSegments: [
          ...base.pathSegments.where((p) => p.isNotEmpty),
          'auth',
          'teacher_setup',
        ],
        fragment: secret,
      );
      Future<void> deliver() async {
        final request = await client.postUrl(
          Uri.https('api.resend.com', '/emails'),
        );
        request.followRedirects = false;
        request.headers.set('Authorization', 'Bearer $key');
        request.headers.set('Content-Type', 'application/json');
        request.add(
          utf8.encode(
            jsonEncode({
              'from': from,
              'to': [email],
              'subject': title,
              'text':
                  '$title\n\nTeacher login: $email\n\n'
                  'Choose your CheckMate password within 30 minutes:\n$link\n\n'
                  'Keep this link private. If unexpected, contact your administrator.',
            }),
          ),
        );
        final response = await request.close();
        await response.drain<void>();
        if (response.statusCode != 200) throw StateError('Mail rejected');
      }

      await deliver().timeout(const Duration(seconds: 12));
      return true;
    } catch (_) {
      try {
        await Database.pool.execute(
          Sql.named('''
UPDATE users SET setup_digest=NULL, setup_sent_at=NULL
WHERE id=@id AND setup_digest=sha256(convert_to(@secret, 'UTF8'))
'''),
          parameters: params,
        );
      } catch (_) {
        stderr.writeln('CheckMate setup cleanup failed.');
      }
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
