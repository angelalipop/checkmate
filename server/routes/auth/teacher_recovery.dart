import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient, Platform, stderr;
import 'dart:math';
import 'package:dart_frog/dart_frog.dart';
import 'package:postgres/postgres.dart';
import 'package:server/auth/password.dart';
import 'package:server/database.dart';

// Only the stored STI address may receive a code. Migration 014 makes
// the normalized teacher address unique and cancels codes on account changes.
const _account = '''
SELECT id, sti_email FROM users
WHERE lower(btrim(sti_email)) = lower(@email) AND role = 'teacher' AND NOT is_test_account
 AND is_active AND NOT must_change_password
 AND (recovery_sent_at IS NULL OR recovery_sent_at <= NOW() - interval '1 minute')
 AND (recovery_window IS NULL OR recovery_window <= NOW() - interval '1 hour' OR recovery_count < 5)
''';
const _issue = '''
UPDATE users SET recovery_hash = @hash, recovery_sent_at = NOW(),
 recovery_attempts = 0,
 recovery_count = CASE WHEN recovery_window > NOW() - interval '1 hour'
   THEN recovery_count + 1 ELSE 1 END,
 recovery_window = CASE WHEN recovery_window > NOW() - interval '1 hour'
   THEN recovery_window ELSE NOW() END
WHERE lower(btrim(sti_email)) = lower(@email) AND role = 'teacher' AND NOT is_test_account AND is_active AND NOT must_change_password
 AND id = @id
 AND (recovery_sent_at IS NULL OR recovery_sent_at <= NOW() - interval '1 minute')
 AND (recovery_window IS NULL OR recovery_window <= NOW() - interval '1 hour' OR recovery_count < 5)
RETURNING id
''';
// Commit the attempt before checking the code, even for a wrong guess.
const _attempt = '''
UPDATE users SET recovery_attempts = recovery_attempts + 1
WHERE lower(btrim(sti_email)) = lower(@email) AND role = 'teacher' AND NOT is_test_account AND is_active AND NOT must_change_password
 AND recovery_hash IS NOT NULL AND recovery_attempts < 5
 AND recovery_sent_at > NOW() - interval '10 minutes'
RETURNING recovery_hash, password_hash, id
''';
const _finish = '''
UPDATE users SET password_hash = @next, recovery_hash = NULL, updated_at = NOW()
WHERE id = @id AND role = 'teacher' AND NOT is_test_account AND is_active AND NOT must_change_password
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

// Bound background mail work per server isolate. Do not expose account
// eligibility, cooldown or mail provider latency in the public response.
int _pending = 0;
Future<void> _deliver(String address, String key, String from, bool allowed) async {
  _pending++;
  try {
    if (!allowed && !await _cmLocalTeacher(address)) return;
    final rows = await Database.pool.execute(
      Sql.named(_account),
      parameters: {'email': address},
    );
    if (rows.length != 1) return;
    final id = rows.first[0];
    final email = (rows.first[1]! as String).trim();
    final code = Random.secure().nextInt(100000000).toString().padLeft(8, '0');
    final hash = Password.hash(code);
    final issued = await Database.pool.execute(
      Sql.named(_issue),
      parameters: {'id': id, 'email': email, 'hash': hash},
    );
    if (issued.length != 1) return;
    try {
      await _send(key, from, email, code);
    } catch (_) {
      await Database.pool.execute(
        Sql.named(
          'UPDATE users SET recovery_hash = NULL WHERE id = @id AND recovery_hash = @hash',
        ),
        parameters: {'id': id, 'hash': hash},
      );
      throw StateError('Delivery failed');
    }
  } catch (_) {
    stderr.writeln(
      'Teacher recovery delivery failed. Check database and mail configuration.',
    );
  } finally {
    _pending--;
  }
}

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return _reply(405, 'Use POST.');
  }
  try {
    final raw = await context.request.body();
    if (raw.length > 2048) return _reply(400, 'Invalid request.');
    final body = jsonDecode(raw);
    if (body is! Map<String, dynamic> || body['email'] is! String) {
      return _reply(400, 'Invalid request.');
    }
    final email = (body['email'] as String).trim().toLowerCase();
    if (email.length > 254 ||
        !RegExp(r'^[a-z0-9._%+-]+@[a-z0-9.-]+$').hasMatch(email)) {
      return _reply(400, 'Enter your registered STI email.');
    }
    final env = Platform.environment;
    final domains = (env['CHECKMATE_STI_DOMAINS'] ?? '')
        .toLowerCase()
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    final allowed = domains.contains(email.split('@').last);
    if (body['action'] == 'send' && body.length == 2) {
      final key = env['RESEND_API_KEY'] ?? '';
      final from = env['CHECKMATE_MAIL_FROM'] ?? '';
      if (key.isEmpty || from.isEmpty || domains.isEmpty || _pending >= 16) {
        return _reply(
          503,
          'Recovery unavailable. Try later or contact your administrator.',
        );
      }
      if (allowed || email.endsWith('@gmail.com')) {
        unawaited(_deliver(email, key, from, allowed));
      }
      return _reply(
        200,
        'If eligible, you will receive a code at your STI email.',
      );
    }
    final code = body['code'];
    final next = body['new_password'];
    if (body['action'] != 'reset' ||
        body.length != 4 ||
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
    Response rejected() => _reply(
      400,
      'Invalid or expired code. Check your email or request a new code.',
    );
    if (!allowed && !await _cmLocalTeacher(email)) return rejected();
    final rows = await Database.pool.execute(
      Sql.named(_attempt),
      parameters: {'email': email},
    );
    if (rows.length != 1) return rejected();
    final id = rows.first[2];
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

// Only the local one-teacher fixture may use an off-campus Gmail inbox.
// No user-supplied destination is substituted for the stored email.
Future<bool> _cmLocalTeacher(String address) async {
  if (!address.endsWith('@gmail.com')) return false;
  final origin = Uri.tryParse(Platform.environment['CHECKMATE_PUBLIC_API_URL'] ?? '');
  if (origin == null || !const ['http','https'].contains(origin.scheme) ||
      !const ['localhost','127.0.0.1','::1'].contains(origin.host) ||
      origin.userInfo.isNotEmpty) return false;
  final rows = await Database.pool.execute(Sql.named('''
    SELECT 1 FROM public.users u
    JOIN pg_catalog.pg_constraint c ON c.conrelid = 'public.users'::regclass
    WHERE c.conname = 'cm_local_resend_teacher' AND c.contype='c'
      AND c.convalidated AND c.conislocal
      AND u.role='teacher' AND u.is_active AND NOT u.is_test_account
      AND NOT u.must_change_password AND u.id > 3
      AND u.email = @address AND u.sti_email=u.email AND u.username=u.email
      AND obj_description(c.oid,'pg_constraint') =
        ('cm-local-v1:' || u.id::text || ':' || u.teacher_id_no || ':' ||
          encode(sha256(convert_to(u.email,'UTF8')), 'hex'))
  '''), parameters: {'address': address});
  return rows.length == 1;
}

