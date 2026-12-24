import 'dart:convert';
import 'dart:io' show HttpClient, Platform;
import 'dart:math';
import 'package:dart_frog/dart_frog.dart';
import 'package:postgres/postgres.dart';
import 'package:server/auth/password.dart';
import 'package:server/database.dart';

// Uses the parent /teacher-profile middleware. Never accept a destination
// or user ID from Flutter.
const _account = '''
SELECT sti_email FROM users WHERE id = @id AND role = 'teacher'
 AND is_active AND NOT must_change_password
''';
const _issue = '''
UPDATE users SET recovery_hash = @hash, recovery_sent_at = NOW(),
 recovery_attempts = 0,
 recovery_count = CASE WHEN recovery_window > NOW() - interval '1 hour'
   THEN recovery_count + 1 ELSE 1 END,
 recovery_window = CASE WHEN recovery_window > NOW() - interval '1 hour'
   THEN recovery_window ELSE NOW() END
WHERE id = @id AND role = 'teacher' AND is_active AND NOT must_change_password
 AND sti_email = @email
 AND (recovery_sent_at IS NULL OR recovery_sent_at <= NOW() - interval '1 minute')
 AND (recovery_window IS NULL OR recovery_window <= NOW() - interval '1 hour' OR recovery_count < 5)
RETURNING id
''';
// Commit the attempt before checking the code, even for a wrong guess.
const _attempt = '''
UPDATE users SET recovery_attempts = recovery_attempts + 1
WHERE id = @id AND role = 'teacher' AND is_active AND NOT must_change_password
 AND recovery_hash IS NOT NULL AND recovery_attempts < 5
 AND recovery_sent_at > NOW() - interval '10 minutes'
RETURNING recovery_hash, password_hash
''';
const _finish = '''
UPDATE users SET password_hash = @next, recovery_hash = NULL, updated_at = NOW()
WHERE id = @id AND role = 'teacher' AND is_active AND NOT must_change_password
 AND recovery_hash = @hash AND recovery_sent_at > NOW() - interval '10 minutes'
RETURNING id
''';

Response _reply(int status, String message) => Response.json(
  statusCode: status,
  headers: const {'Cache-Control': 'no-store'},
  body: {'message': message},
);

Future<void> _send(String key, String from, String email, String code) async {
  final client = HttpClient();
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
          'subject': 'CheckMate password reset',
          'text':
              'Your CheckMate code is $code. It expires in 10 minutes. '
              'Do not share it. If you did not request this code, contact your administrator.',
        }),
      ),
    );
    final response = await request.close();
    await response.drain<void>();
    if (response.statusCode != 200) throw StateError('Delivery failed');
  }

  try {
    await deliver().timeout(const Duration(seconds: 12));
  } finally {
    client.close(force: true);
  }
}

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return _reply(405, 'Use POST.');
  }
  final id = context.read<Map<String, dynamic>>()['userId'];
  if (id is! int || id <= 0) return _reply(401, 'Sign in again.');
  try {
    final body = jsonDecode(await context.request.body());
    if (body is! Map<String, dynamic>) return _reply(400, 'Invalid request.');
    if (body['action'] == 'send' && body.length == 1) {
      final rows = await Database.pool.execute(
        Sql.named(_account),
        parameters: {'id': id},
      );
      if (rows.isEmpty) return _reply(403, 'Active teacher account required.');
      final email = rows.first[0] as String?;
      final env = Platform.environment;
      final key = env['RESEND_API_KEY'] ?? '';
      final from = env['CHECKMATE_MAIL_FROM'] ?? '';
      final domains = (env['CHECKMATE_STI_DOMAINS'] ?? '')
          .toLowerCase()
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);
      if (key.isEmpty || from.isEmpty || domains.isEmpty) {
        return _reply(
          503,
          'Email recovery is unavailable. Contact your administrator.',
        );
      }
      if (email == null ||
          !RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+$').hasMatch(email) ||
          !domains.contains(email.split('@').last.toLowerCase())) {
        return _reply(
          409,
          'Ask your administrator to check your registered STI email.',
        );
      }
      final code = Random.secure()
          .nextInt(100000000)
          .toString()
          .padLeft(8, '0');
      final hash = Password.hash(code);
      final issued = await Database.pool.execute(
        Sql.named(_issue),
        parameters: {'id': id, 'email': email, 'hash': hash},
      );
      if (issued.isEmpty) {
        return _reply(
          429,
          'Wait one minute between requests. Limit of five per hour.',
        );
      }
      try {
        await _send(key, from, email, code);
      } catch (_) {
        await Database.pool.execute(
          Sql.named(
            'UPDATE users SET recovery_hash = NULL WHERE id = @id AND recovery_hash = @hash',
          ),
          parameters: {'id': id, 'hash': hash},
        );
        return _reply(
          503,
          'Email delivery failed. Try again later or contact your administrator.',
        );
      }
      return _reply(200, 'Check your STI email for the code.');
    }
    final code = body['code'];
    final next = body['new_password'];
    if (body['action'] != 'reset' ||
        body.length != 3 ||
        code is! String ||
        !RegExp(r'^[0-9]{8}$').hasMatch(code) ||
        next is! String ||
        next.trim().length < 8 ||
        next.length > 128) {
      return _reply(
        400,
        'Enter the eight-digit code and a password of 8 to 128 characters.',
      );
    }
    final rows = await Database.pool.execute(
      Sql.named(_attempt),
      parameters: {'id': id},
    );
    Response rejected() => _reply(
      400,
      'Invalid or expired code. Request another after five failed attempts.',
    );
    if (rows.isEmpty) return rejected();
    final hash = rows.first[0]! as String;
    if (!Password.verify(code, hash)) return rejected();
    if (Password.verify(next, rows.first[1]! as String)) {
      return _reply(400, 'Choose a different password.');
    }
    final changed = await Database.pool.execute(
      Sql.named(_finish),
      parameters: {'id': id, 'hash': hash, 'next': Password.hash(next)},
    );
    if (changed.isEmpty) return rejected();
    return _reply(200, 'Password reset.');
  } on FormatException {
    return _reply(400, 'Invalid request.');
  } catch (_) {
    return _reply(
      500,
      'Could not confirm recovery. Contact your administrator.',
    );
  }
}
