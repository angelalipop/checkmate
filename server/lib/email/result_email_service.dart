import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:postgres/postgres.dart';
import 'package:server/database.dart';
import 'package:server/email/resend_service.dart';
import 'package:server/my_subjects/my_subjects_service.dart';

import 'package:server/email/period_grade_card.dart';

part 'period_delivery.dart';

class ResultEmailException implements Exception {
  ResultEmailException(this.message, {this.statusCode = 400});
  final String message;
  final int statusCode;
}

class ResultRequest {
  const ResultRequest({required int examId, this.studentId, this.ticket})
    : examId = examId,
      period = null;
  const ResultRequest._period(this.period, this.studentId, this.ticket)
    : examId = null;
  final int? examId;
  final String? period;
  final int? studentId;
  final String? ticket;

  // A missing student ID must never silently expand a request to the class.
  factory ResultRequest.parse(Object? body) {
    if (body is! Map<String, dynamic> ||
        body.keys.any(
          (k) => !const {
            'action',
            'scope',
            'assessment_id',
            'grading_period',
            'all_students',
            'student_id',
            'preview_id',
          }.contains(k),
        )) {
      throw ResultEmailException('Invalid email request.');
    }
    final exam = body['assessment_id'],
        student = body['student_id'],
        ticket = body['preview_id'];
    final period = body['grading_period'];
    final batch =
        body['scope'] == 'section' &&
        body['all_students'] == true &&
        body.containsKey('grading_period');
    if (body.containsKey('all_students') && !batch) {
      throw ResultEmailException('Choose a section and grading period.');
    }
    if (body.containsKey('grading_period')) {
      if (period is! String ||
          !periodNames.containsKey(period) ||
          (!batch && body['scope'] != 'student') ||
          body.containsKey('assessment_id')) {
        throw ResultEmailException('Choose recipients and one grading period.');
      }
    } else if (exam is! int || exam <= 0)
      throw ResultEmailException('Choose one assessment.');
    if (body['scope'] == 'student') {
      if (student is! int || student <= 0)
        throw ResultEmailException('Choose one student.');
    } else if (body['scope'] != 'section' || body.containsKey('student_id')) {
      throw ResultEmailException('Choose the recipient scope again.');
    }
    if (body['action'] == 'send') {
      if (ticket is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(ticket)) {
        throw ResultEmailException('Review the recipients before sending.');
      }
    } else if (body['action'] != 'preview' || body.containsKey('preview_id')) {
      throw ResultEmailException('Preview this assessment first.');
    }
    if (period is String)
      return ResultRequest._period(period, student as int?, ticket as String?);
    return ResultRequest(
      examId: exam as int,
      studentId: student as int?,
      ticket: ticket as String?,
    );
  }
}

class _Recipient {
  const _Recipient(
    this.id,
    this.email,
    this.name,
    this.number,
    this.score,
    this.maximum,
    this.attempt,
  );
  final int id;
  final int? attempt;
  final String email, name, number;
  final num score, maximum;
  List<Object?> get snapshot => [
    id,
    email,
    name,
    number,
    score,
    maximum,
    attempt,
  ];
}

class ResultEmailService {
  static final _school = RegExp(
    r'^[a-zA-Z0-9._%+\-]+@malolos\.sti\.edu\.ph$',
    caseSensitive: false,
  );
  static final _inbox = RegExp(
    r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$',
  );
  static String _masked(String address) {
    final parts = address.split('@');
    return '${parts.first[0]}•••@${parts.last}';
  }

  static Future<Map<String, dynamic>> sendExamResults({
    required int actorId,
    required bool isAdmin,
    required int classId,
    required ResultRequest request,
    http.Client? client,
  }) async {
    final studentId = request.studentId;
    // Prefer the running container over any stale local dotenv file.
    String? setting(String name) => Platform.environment[name] ?? env[name];
    final from = ResendService.shared.sender;
    if (!ResendService.shared.configured)
      throw ResultEmailException(
        'Result email needs a configured sender and Resend key. Contact your administrator.',
        statusCode: 503,
      );

    // Only an explicit false enables live mail. Do not use a test inbox for teacher mail.
    final testMode =
        Platform.environment['RESEND_TEST_MODE']?.trim().toLowerCase() !=
        'false';
    if (!testMode &&
        RegExp(
          r'@resend\.dev(?:>|\s|$)',
          caseSensitive: false,
        ).hasMatch(from)) {
      throw ResultEmailException(
        'The resend.dev sender is for testing. Set a verified sender domain before emailing students.',
        statusCode: 503,
      );
    }
    final testId = int.tryParse(
      setting('RESEND_TEST_STUDENT_ID')?.trim() ?? '',
    );
    final inbox = setting('RESEND_TEST_TO_EMAIL')?.trim() ?? '';
    if (testMode &&
        (testId == null ||
            testId <= 0 ||
            inbox.length > 255 ||
            !_inbox.hasMatch(inbox))) {
      throw ResultEmailException(
        'Test mode is on. Ask your administrator to set a test student and inbox. No emails were sent.',
        statusCode: 503,
      );
    }
    final logs = testMode ? 'public.email_test_logs' : 'public.email_logs';
    final classes = await Database.pool.execute(
      Sql.named('SELECT teacher_id FROM classes WHERE id=@class_id'),
      parameters: {'class_id': classId},
    );
    if (classes.isEmpty)
      throw ResultEmailException('Class not found.', statusCode: 404);
    final owner = classes.first[0] as int?;
    if (owner == null || (!isAdmin && owner != actorId))
      throw ResultEmailException(
        'You are not assigned to this class.',
        statusCode: 403,
      );
    final book = await MySubjectsService.scorebook(owner, classId);
    if (request.period != null) {
      return _periodDelivery(
        actorId: actorId,
        owner: owner,
        classId: classId,
        request: request,
        book: book,
        test: testMode,
        testId: testId,
        inbox: inbox,
        from: from,
        client: client,
      );
    }
    final examId = request.examId!;
    final exam = (book['assessments'] as List)
        .cast<Map>()
        .where((a) => a['id'] == examId)
        .firstOrNull;
    if (exam == null)
      throw ResultEmailException(
        'Assessment not assigned to this class.',
        statusCode: 404,
      );
    if (exam['grade_eligible'] != true ||
        exam['requires_classification'] == true) {
      throw ResultEmailException(
        'Only published or graded manual assessments can be emailed.',
        statusCode: 409,
      );
    }
    final title = exam['title']?.toString() ?? 'Assessment';
    final roster = (book['students'] as List).cast<Map>();
    if (studentId != null && !roster.any((r) => r['id'] == studentId)) {
      throw ResultEmailException(
        'Student not in this section.',
        statusCode: 404,
      );
    }
    if (testMode &&
        (!roster.any((r) => r['id'] == testId) ||
            (studentId != null && studentId != testId))) {
      throw ResultEmailException(
        'Test mode only allows the configured student in their own section.',
        statusCode: 409,
      );
    }
    final filter = testMode ? testId : studentId;
    final rows = await Database.pool.execute(
      Sql.named('''
      SELECT s.id,s.email,l.status,
        coalesce(l.last_attempt_at,l.created_at) < now()-interval '30 minutes' AS stale,
        (SELECT count(*) FROM students o WHERE o.class_id=s.class_id
         AND lower(trim(o.email))=lower(trim(s.email))) AS copies
      FROM students s LEFT JOIN $logs l ON l.student_id=s.id AND l.exam_id=@exam
      WHERE s.class_id=@class ORDER BY s.id
    '''),
      parameters: {'class': classId, 'exam': examId},
    );
    // A processing scan can already have a numeric score in the scorebook.
    final completed = (await Database.pool.execute(
      Sql.named("""
        SELECT a.id FROM exam_attempts a WHERE a.exam_id=@exam AND a.status='completed'
          AND NOT EXISTS (SELECT 1 FROM student_answers sa
           WHERE sa.attempt_id=a.id AND sa.verification_status='needs_review')
      """),
      parameters: {'exam': examId},
    )).map((row) => row[0]).toSet();
    final addresses = {for (final row in rows) row[0] as int: row};
    final eligible = <_Recipient>[];
    final stale = <int>[];
    final info = <String, int>{
      'total_students': 0,
      'skipped_no_email': 0,
      'skipped_not_final': 0,
      'skipped_duplicate': 0,
      'skipped_needs_review': 0,
      'skipped_changed': 0,
      'failed': 0,
      'sent': 0,
      'needs_review': 0,
      'not_attempted': 0,
    };
    void inc(String k) => info[k] = info[k]! + 1;
    for (final student in roster) {
      final id = student['id'] as int;
      if (filter != null && id != filter) continue;
      inc('total_students');
      final row = addresses[id];
      if (row == null) {
        inc('skipped_changed');
        continue;
      }
      final status = row[2];
      if (status == 'needs_review' || (status == 'pending' && row[3] == true)) {
        inc('skipped_needs_review');
        if (status == 'pending') stale.add(id);
        continue;
      }
      if (status != null && status != 'failed') {
        inc('skipped_duplicate');
        continue;
      }
      final address = testMode ? inbox : (row[1]?.toString().trim() ?? '');
      if (!testMode &&
          (address.length > 255 || !_school.hasMatch(address) || row[4] != 1)) {
        inc('skipped_no_email');
        continue;
      }
      final cell = (student['cells'] as List)
          .cast<Map>()
          .where((c) => c['exam_id'] == examId)
          .firstOrNull;
      final score = cell?['score'], max = cell?['max_score'];
      final scan =
          exam['creation_mode'] != 'manual' &&
          cell?['is_manual_override'] != true;
      if (cell?['status'] != 'completed' ||
          (scan && !completed.contains(cell?['attempt_id'])) ||
          score is! num ||
          !score.isFinite ||
          score < 0 ||
          max is! num ||
          !max.isFinite ||
          max <= 0) {
        inc('skipped_not_final');
        continue;
      }
      final name =
          '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.trim();
      eligible.add(
        _Recipient(
          id,
          address,
          name,
          student['student_number']?.toString() ?? '',
          score,
          max,
          scan ? cell!['attempt_id'] as int? : null,
        ),
      );
    }
    // Retire stale pending claims even when no other recipient is eligible.
    if (stale.isNotEmpty) {
      await Database.pool.execute(
        Sql.named('''
        UPDATE $logs SET status='needs_review',error_message='Check provider status before retrying.'
        WHERE status='pending' AND exam_id=@exam AND student_id=ANY(@ids)
        AND coalesce(last_attempt_at,created_at)<now()-interval '30 minutes'
      '''),
        parameters: {
          'exam': examId,
          'ids': TypedValue(Type.bigIntegerArray, stale),
        },
      );
    }
    eligible.sort((a, b) => a.id.compareTo(b.id));
    final summary = <String, dynamic>{
      'exam_id': examId,
      'exam_title': title,
      'test_mode': testMode,
      'eligible': eligible.length,
      'stale_pending_reviewed': stale.length,
      if (testMode || eligible.length == 1)
        'destination': testMode
            ? _masked(inbox)
            : _masked(eligible.single.email),
    };
    final snapshot = jsonEncode([
      classId,
      owner,
      examId,
      studentId,
      title,
      testMode,
      from,
      for (final r in eligible) r.snapshot,
    ]);
    final ticket = request.ticket;
    if (ticket == null) {
      if (eligible.isNotEmpty) {
        final random = Random.secure();
        final id = base64Url.encode(
          List.generate(24, (_) => random.nextInt(256)),
        );
        await Database.pool.execute(
          Sql.named('''
          WITH expired AS (DELETE FROM public.result_email_previews WHERE expires_at<=now())
          INSERT INTO public.result_email_previews(ticket,actor_id,snapshot)
          VALUES(@id,@actor,sha256(convert_to(@snapshot,'UTF8')))
        '''),
          parameters: {'id': id, 'actor': actorId, 'snapshot': snapshot},
        );
        summary['preview_id'] = id;
      }
      return {...summary, ...info};
    }
    // Only a single matching confirmation can consume this preview.
    final confirmed = await Database.pool.execute(
      Sql.named('''
      DELETE FROM public.result_email_previews WHERE ticket=@id AND actor_id=@actor
      AND expires_at>now() AND snapshot=sha256(convert_to(@snapshot,'UTF8')) RETURNING ticket
    '''),
      parameters: {'id': ticket, 'actor': actorId, 'snapshot': snapshot},
    );
    if (confirmed.isEmpty || eligible.isEmpty) {
      throw ResultEmailException(
        'This preview expired, changed or was already used. Review the latest counts.',
        statusCode: 409,
      );
    }
    for (var index = 0; index < eligible.length; index++) {
      final r = eligible[index];
      if (index > 0)
        await Future<void>.delayed(const Duration(milliseconds: 550));
      // Never hold a DB transaction during a network request. A concurrent
      // worker can claim a student only after a definite failure.
      final claimed = await Database.pool.execute(
        Sql.named('''
        INSERT INTO $logs(student_id,exam_id,recipient_email,status,last_attempt_at)
        SELECT s.id,e.id,CAST(@email AS text),'pending',now()
        FROM students s JOIN classes c ON c.id=s.class_id JOIN exams e ON e.id=@exam
        WHERE s.id=@sid AND c.id=@class AND c.teacher_id=@owner
         AND (e.status='published' OR e.creation_mode='manual')
         AND e.title=@title AND s.student_number=@number
         AND e.grading_period IS NOT NULL AND e.assessment_type IS NOT NULL
         AND (e.creation_mode<>'manual' OR e.manual_max_score=CAST(CAST(@maximum AS text) AS numeric))
         AND ((CAST(@attempt AS bigint) IS NULL AND EXISTS (
           SELECT 1 FROM assessment_manual_scores m
           WHERE m.exam_id=e.id AND m.student_id=s.id AND m.score=CAST(CAST(@mark AS text) AS numeric)
         )) OR (EXISTS (
           SELECT 1 FROM exam_attempts a JOIN students src ON src.id=a.student_id
           WHERE a.id=@attempt AND a.exam_id=e.id AND a.status='completed'
             AND (src.id=s.id OR (trim(src.student_number)<>'' AND
               lower(trim(src.student_number))=lower(trim(s.student_number))))
             AND a.score=CAST(CAST(@mark AS text) AS numeric) AND a.max_score=CAST(CAST(@maximum AS text) AS numeric)
             AND NOT EXISTS (SELECT 1 FROM student_answers sa WHERE sa.attempt_id=a.id
               AND sa.verification_status='needs_review')
         ) AND NOT EXISTS (SELECT 1 FROM assessment_manual_scores m
           WHERE m.exam_id=e.id AND m.student_id=s.id)))
         AND (e.class_id=c.id OR EXISTS(SELECT 1 FROM exam_class_assignments a
            WHERE a.exam_id=e.id AND a.class_id=c.id))
         AND (@test OR (trim(s.email)=@email AND NOT EXISTS(
           SELECT 1 FROM students dup WHERE dup.class_id=c.id AND dup.id<>s.id
             AND lower(trim(dup.email))=lower(trim(s.email)))))
        ON CONFLICT(student_id,exam_id) DO UPDATE SET recipient_email=excluded.recipient_email,
          status='pending',last_attempt_at=now(),sent_at=NULL,error_message=NULL
          WHERE ${testMode ? 'email_test_logs' : 'email_logs'}.status='failed'
        RETURNING id
      '''),
        parameters: {
          'sid': r.id,
          'title': title,
          'number': r.number,
          'attempt': r.attempt,
          'mark': r.score.toString(),
          'maximum': r.maximum.toString(),
          'class': classId,
          'exam': examId,
          'owner': owner,
          'email': r.email,
          'test': testMode,
        },
      );
      if (claimed.isEmpty) {
        inc('skipped_changed');
        continue;
      }
      String state = 'sent';
      String? reason;
      var pause = false;
      try {
        await _sendEmail(title, r, examId, testMode, client);
      } on MailFailure catch (e) {
        state = e.rejected ? 'failed' : 'needs_review';
        reason = e.reason;
        pause =
            e.status == 429 ||
            e.status == 401 ||
            e.status == 403 ||
            !e.rejected;
      } catch (_) {
        state = 'needs_review';
        reason = 'Delivery unconfirmed';
        pause = true;
      }
      // If this update fails the pending claim remains blocked for review.
      await Database.pool.execute(
        Sql.named('''
        UPDATE $logs SET status=CAST(@state AS text),error_message=@error,
          sent_at=CASE WHEN @state='sent' THEN now() ELSE NULL END
        WHERE id=@id AND status='pending'
      '''),
        parameters: {'state': state, 'error': reason, 'id': claimed.first[0]},
      );
      inc(state);
      if (pause) {
        info['not_attempted'] = eligible.length - index - 1;
        break;
      }
    }
    return {...summary, ...info};
  }

  static Future<void> _sendEmail(
    String title,
    _Recipient r,
    int exam,
    bool test,
    http.Client? client,
  ) async {
    final pct = (r.score / r.maximum * 100).toStringAsFixed(2);
    final value = '${r.score} / ${r.maximum} ($pct%)';
    // Test deliveries exercise the pipeline without forwarding real grades or identities.
    final display = test ? 'Sample assessment' : title;
    final name = test ? 'Test student' : r.name;
    final mark = test ? '8 / 10 (80.00%)' : value;
    final label = test ? '[TEST] ' : '';
    final reference = test
        ? 'Sample result only. No student data is included.'
        : 'Student number: ${r.number}';
    final html = const HtmlEscape();
    await ResendService.shared.send(
      to: r.email,
      client: client,
      idempotencyKey:
          'checkmate-exam-result/${test ? "test/" : ""}$exam/${r.id}',
      subject: '${label}Your CheckMate Exam Result: $display',
      text: 'Hello $name,\n\n$display\n$reference\nScore: $mark\n\nCheckMate',
      html:
          '''<!doctype html><html><body style="font:16px Arial,sans-serif;color:#111c33">
        <h2>${label}CheckMate Exam Results</h2><p>Hello ${html.convert(name)},</p>
        <p>Assessment: <b>${html.convert(display)}</b></p><p>${html.convert(reference)}</p>
        <h3>Score: $mark</h3><p>This message was sent by CheckMate.</p></body></html>''',
    );
  }
}
