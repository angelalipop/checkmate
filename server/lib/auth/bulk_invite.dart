import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:postgres/postgres.dart';
import 'package:server/auth/password.dart';
import 'package:server/database.dart';
import 'package:server/email/resend_service.dart';
import 'package:server/teachers/teacher_service.dart';

class BulkInvite {
  // Called only by admin-only routes after account creation or confirmation.
  static Future<bool> send(int id, String email) async {
    if (!ResendService.shared.configured) return false;
    final temp = TeacherService.generatePassword(length: 20);
    final rng = Random.secure();
    final attempt = base64Url.encode(
      List.generate(24, (_) => rng.nextInt(256)),
    );
    final params = {'id': id, 'attempt': attempt};
    try {
      final issued = await Database.pool.execute(
        Sql.named('''
UPDATE users SET password_hash=@hash, bulk_until=now()+interval '30 minutes',
 bulk_status='sending',bulk_message=NULL,bulk_attempt=@attempt,bulk_checked=now(),
 setup_digest=NULL,setup_sent_at=NULL,recovery_hash=NULL
WHERE id=@id AND sti_email=@email AND role='teacher' AND NOT is_test_account
 AND is_active AND must_change_password
 AND (bulk_attempt IS NULL OR bulk_until<=now()+interval '29 minutes')
RETURNING id
'''),
        parameters: {...params, 'hash': Password.hash(temp), 'email': email},
      );
      if (issued.isEmpty) return false;
      final message = await ResendService.shared.send(
        to: email,
        subject: 'Activate your CheckMate account',
        text:
            'Sign in to CheckMate with your STI email $email.\n'
            'Temporary password: $temp\n'
            'It expires in 30 minutes. Choose a new CheckMate password on first sign-in. '
            'Do not use your Outlook password. If unexpected, contact your school administrator.',
      );
      final changes = await Database.pool.execute(
        Sql.named('''
UPDATE users SET bulk_message=@message,bulk_status='submitted'
WHERE id=@id AND bulk_attempt=@attempt RETURNING id
'''),
        parameters: {...params, 'message': message},
      );
      return changes.isNotEmpty;
    } catch (_) {
      try {
        await Database.pool.execute(
          Sql.named('''
UPDATE users SET bulk_status='failed',bulk_until='epoch',bulk_attempt=NULL
WHERE id=@id AND bulk_attempt=@attempt
'''),
          parameters: params,
        );
      } catch (_) {
        stderr.writeln('CheckMate could not update invitation status.');
      }
      return false;
    }
  }

  // One due message per directory refresh. Never expose the provider's email body.
  static Future<void> checkNext() async {
    if (!ResendService.shared.configured) return;
    try {
      final found = await Database.pool.execute(
        Sql.named('''
UPDATE users SET bulk_checked=now() WHERE id=(
 SELECT id FROM users WHERE bulk_message IS NOT NULL AND must_change_password
 AND is_active AND NOT is_test_account AND role='teacher'
 AND bulk_status IN ('submitted','delayed','unconfirmed')
 AND bulk_checked < now()-interval '30 seconds'
 AND bulk_until > now()-interval '24 hours'
 ORDER BY bulk_checked LIMIT 1 FOR UPDATE SKIP LOCKED)
RETURNING id,bulk_message
'''),
      );
      if (found.isEmpty) return;
      final message = found.first[1]! as String;
      final state = await ResendService.shared.deliveryStatus(message);
      await Database.pool.execute(
        Sql.named('''
UPDATE users SET bulk_status=@state,
 bulk_until=CASE WHEN @state='failed' THEN 'epoch'::timestamptz ELSE bulk_until END
WHERE id=@id AND bulk_message=@message AND must_change_password
'''),
        parameters: {'state': state, 'id': found.first[0], 'message': message},
      );
    } catch (_) {
      stderr.writeln('CheckMate invitation status temporarily unavailable.');
    }
  }
}
