part of 'result_email_service.dart';

/// Shares the existing teacher guard, mail settings, preview protocol and transport.
/// Period receipts are separate from assessment logs and isolated by test mode.
Future<Map<String, dynamic>> _periodDelivery({
  required int actorId,
  required int owner,
  required int classId,
  required ResultRequest request,
  required Map<String, dynamic> book,
  required bool test,
  required int? testId,
  required String inbox,
  required String from,
  http.Client? client,
}) async {
  final period = request.period!, single = request.studentId;
  final roster = (book['students'] as List).cast<Map>();
  final ids = roster.map((s) => s['id'] as int).toSet();
  if (single != null && !ids.contains(single))
    throw ResultEmailException('Student not in this section.', statusCode: 404);
  if (test &&
      (testId == null ||
          !ids.contains(testId) ||
          single != null && single != testId)) {
    throw ResultEmailException(
      'Test mode requires the configured student in this section.',
      statusCode: 409,
    );
  }
  final targets =
      ids
          .where((id) => test ? id == testId : single == null || id == single)
          .toList()
        ..sort();
  final summary = <String, dynamic>{
    'grading_period': period,
    'all_students': single == null,
    'test_mode': test,
    'total_students': targets.length,
    'section_size': ids.length,
    'eligible': 0,
    'sent': 0,
  };
  void count(String key) {
    summary[key] = (summary[key] as int? ?? 0) + 1;
  }

  final rosterRows = await Database.pool.execute(
    Sql.named('''
    SELECT trim(st.email),s.code,c.section,c.school_year,
      count(*) OVER(PARTITION BY lower(trim(st.email))),st.id
    FROM students st JOIN classes c ON st.class_id=c.id JOIN subjects s ON s.id=c.subject_id
    WHERE c.id=@class AND c.teacher_id=@owner
  '''),
    parameters: {'class': classId, 'owner': owner},
  );
  final byId = {for (final row in rosterRows) row[5] as int: row};
  if (byId.length != ids.length || !ids.containsAll(byId.keys)) {
    throw ResultEmailException(
      'Section changed. Refresh the scorebook.',
      statusCode: 409,
    );
  }
  final dates = <int, String>{};
  if (!test) {
    final ids = (book['assessments'] as List)
        .cast<Map>()
        .where(
          (a) => a['grading_period'] == period && a['grade_eligible'] == true,
        )
        .map((a) => a['id'] as int)
        .toList();
    if (ids.isNotEmpty) {
      final scans = await Database.pool.execute(
        Sql.named('''
      SELECT a.id, to_char(a.completed_at AT TIME ZONE 'Asia/Manila','MM/DD/YY')
      FROM exam_attempts a WHERE a.exam_id=ANY(@ids) AND a.status='completed'
       AND NOT EXISTS (SELECT 1 FROM student_answers sa WHERE sa.attempt_id=a.id AND sa.verification_status='needs_review')
     '''),
        parameters: {'ids': TypedValue(Type.bigIntegerArray, ids)},
      );
      for (final scan in scans) {
        dates[scan[0] as int] = scan[1]?.toString() ?? '—';
      }
    }
  }
  final ready =
      <({int id, String address, PeriodGradeCard card, String report})>[];
  final skipped = <Map<String, dynamic>>[];
  const matches =
      'class_id=@class AND student_id=@student AND grading_period=@period AND test_mode=@test';
  const digest = "sha256(convert_to(@report,'UTF8'))";
  for (final id in targets) {
    final row = byId[id]!;
    final address = test ? inbox : (row[0]?.toString() ?? '');
    final args = <String, dynamic>{
      'class': classId,
      'owner': owner,
      'student': id,
      'period': period,
      'test': test,
    };
    void skip(String reason) {
      count(reason);
      skipped.add({'reason': reason, if (!test) 'student_id': id});
    }

    if (!test &&
        (!ResultEmailService._school.hasMatch(address) ||
            address.length > 255 ||
            row[4] != 1)) {
      skip('skipped_no_email');
      continue;
    }
    final course = [
      row[1],
      row[2],
      row[3],
    ].whereType<String>().where((e) => e.isNotEmpty).join(' · ');
    final card = test
        ? PeriodGradeCard.sample(period)
        : PeriodGradeCard.fromBook(
            book: book,
            studentId: id,
            period: period,
            course: course,
            completedDates: dates,
          );
    if (card == null) {
      skip('skipped_not_final');
      continue;
    }
    final report = jsonEncode([
      classId,
      id,
      period,
      test,
      address,
      card.subject,
      card.text,
      card.html,
    ]);
    args['report'] = report;
    final check = await Database.pool.execute(
      Sql.named('''
   SELECT status, last_attempt_at<now()-interval '30 minutes'
   FROM public.period_email_logs WHERE $matches AND
    (status IN ('pending','needs_review') OR (status='sent' AND report_digest=$digest))
   ORDER BY last_attempt_at DESC LIMIT 1
 '''),
      parameters: {...args}..remove('owner'),
    );
    if (check.isNotEmpty) {
      final state = check.single[0];
      skip(
        state == 'needs_review' || state == 'pending' && check.single[1] == true
            ? 'skipped_needs_review'
            : 'skipped_duplicate',
      );
      continue;
    }
    ready.add((id: id, address: address, card: card, report: report));
  }
  summary['eligible'] = ready.length;
  summary['skipped'] = skipped;
  final token = request.ticket;
  if (token == null && ready.isEmpty) return summary;
  final snapshot = jsonEncode([
    'period-v2',
    owner,
    classId,
    single,
    period,
    test,
    from,
    targets,
    skipped,
    for (final entry in ready) entry.report,
  ]);
  if (token == null) {
    final ticket = base64Url.encode(
      List.generate(24, (_) => Random.secure().nextInt(256)),
    );
    await Database.pool.execute(
      Sql.named("""
     WITH expired AS (DELETE FROM public.result_email_previews WHERE expires_at<=now())
     INSERT INTO public.result_email_previews(ticket,actor_id,snapshot)
     VALUES(@ticket,@actor,sha256(convert_to(@snapshot,'UTF8')))
    """),
      parameters: {'ticket': ticket, 'actor': actorId, 'snapshot': snapshot},
    );
    return {
      ...summary,
      'preview_id': ticket,
      if (ready.length == 1) ...{
        'destination': ResultEmailService._masked(ready.single.address),
        'grade_summary': ready.single.card.summary,
      },
      'cards': [
        for (final r in ready)
          {
            ...r.card.preview,
            'destination': ResultEmailService._masked(r.address),
            if (!test) 'student_id': r.id,
          },
      ],
    };
  }
  final confirmed = await Database.pool.execute(
    Sql.named("""
    DELETE FROM public.result_email_previews WHERE ticket=@ticket AND actor_id=@actor
    AND expires_at>now() AND snapshot=sha256(convert_to(@snapshot,'UTF8')) RETURNING ticket
  """),
    parameters: {'ticket': token, 'actor': actorId, 'snapshot': snapshot},
  );
  if (confirmed.isEmpty || ready.isEmpty)
    throw ResultEmailException(
      'Preview expired, changed or already used. Review the recipients again.',
      statusCode: 409,
    );
  final timer = Stopwatch()..start();
  for (final (idx, item) in ready.indexed) {
    if (timer.elapsed > const Duration(minutes: 3)) {
      summary['not_attempted'] = ready.length - idx;
      break;
    }
    if (idx > 0) await Future<void>.delayed(const Duration(milliseconds: 550));
    final id = item.id, address = item.address, card = item.card;
    final args = <String, dynamic>{
      'class': classId,
      'owner': owner,
      'student': id,
      'period': period,
      'test': test,
      'report': item.report,
    };
    final claimed = await Database.pool.execute(
      Sql.named("""
   INSERT INTO public.period_email_logs AS l(class_id,student_id,grading_period,test_mode,report_digest)
   SELECT c.id,s.id,@period,@test,$digest FROM classes c JOIN students s ON c.id=s.class_id
   WHERE c.id=@class AND c.teacher_id=@owner AND s.id=@student
    AND (@test OR (trim(s.email)=@address AND NOT EXISTS(
      SELECT 1 FROM students o WHERE o.class_id=c.id AND o.id<>s.id AND lower(trim(o.email))=lower(trim(s.email))
    )))
    AND NOT EXISTS (SELECT 1 FROM public.period_email_logs WHERE $matches AND status IN ('pending','needs_review'))
   ON CONFLICT (class_id,student_id,grading_period,test_mode,report_digest) DO UPDATE
    SET status='pending',last_attempt_at=now(),error_message=NULL
    WHERE l.status='failed'
   RETURNING id,encode(report_digest,'hex')
 """),
      parameters: {...args, 'address': address},
    );

    if (claimed.isEmpty) {
      count('skipped_changed');
      continue;
    }
    var state = 'sent';
    String? error;
    try {
      await ResendService.shared.send(
        to: address,
        subject: card.subject,
        html: card.html,
        text: card.text,
        client: client,
        idempotencyKey:
            'checkmate-period/${test ? 'test' : 'live'}/${claimed.single[1]}',
      );
    } on MailFailure catch (e) {
      state = e.rejected ? 'failed' : 'needs_review';
      error = e.reason;
    } catch (_) {
      state = 'needs_review';
      error = 'Delivery unconfirmed';
    }
    await Database.pool.execute(
      Sql.named("""
    UPDATE public.period_email_logs SET status=CAST(@status AS text),error_message=@reason,
      sent_at=CASE WHEN @status='sent' THEN now() ELSE NULL END
    WHERE id=@id AND status='pending'
 """),
      parameters: {'status': state, 'reason': error, 'id': claimed.single[0]},
    );

    count(state);
    if (state != 'sent' && idx + 1 < ready.length) {
      summary['not_attempted'] = ready.length - idx - 1;
      break;
    }
  }
  return summary;
}
