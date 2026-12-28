import 'dart:convert';
import 'package:postgres/postgres.dart';
import 'package:server/academic/academic_exception.dart';
import 'package:server/calendar/school_year.dart';
import 'package:server/database.dart';
import 'package:server/teachers/subject_link.dart';

/// JSON data exchanged with the admin calendar.
typedef CalendarMap = Map<String, dynamic>;

/// Dates sent to the app are ISO civil dates, never UTC instants.
class CalendarService {
  static const _dates = ['open', 'close', 'start', 'end'];
  static String _level(dynamic v) {
    if (v == 'college' || v == 'shs') return v as String;
    throw AcademicException('Choose College or SHS.');
  }

  static int _period(String level, dynamic value) {
    final n = _id(value);
    if (n == null || n < 1 || n > (level == 'shs' ? 3 : 2)) {
      throw AcademicException('Choose a valid period for this level.');
    }
    return n;
  }

  static int? _id(dynamic v) => int.tryParse(v?.toString() ?? '');
  static CalendarMap _json(dynamic raw) =>
      Map<String, dynamic>.from((raw is String ? jsonDecode(raw) : raw) as Map);

  /// Resolves the working term and reads its metrics in a single snapshot.
  static Future<CalendarMap> dashboard(
    String? requested,
    int? term, {
    String level = 'college',
  }) async {
    _level(level);
    if (term != null) _period(level, term);
    final result = await Database.pool.execute(
      Sql.named('''
      WITH selected AS (
        SELECT school_year,term_no FROM cm_terms
        WHERE level=@lv AND (@sy::text IS NULL OR school_year=@sy)
          AND (@term::int IS NULL OR term_no=@term)
        ORDER BY CASE WHEN cm_today() BETWEEN enroll_open AND enroll_close THEN 0
                      WHEN cm_today()>=enroll_open AND cm_today()<first_day THEN 1
                      WHEN cm_today() BETWEEN first_day AND last_day THEN 2
                      WHEN cm_today()<enroll_open THEN 3 ELSE 4 END,
          abs(first_day-cm_today()),school_year DESC,term_no DESC LIMIT 1
      ), loads AS (
        SELECT d.* FROM cm_level_load d JOIN selected t
          ON t.school_year=d.school_year AND t.term_no=d.term AND d.level=@lv
      )
      SELECT jsonb_build_object(
        'level',@lv::text,'today',cm_today(),'year',(SELECT school_year FROM selected),'term',(SELECT term_no FROM selected),
        'years',coalesce((SELECT jsonb_agg(to_jsonb(y) ORDER BY y.school_year)
                           FROM school_calendars y),'[]'::jsonb),
        'unconfigured',coalesce((SELECT jsonb_agg(v ORDER BY v DESC) FROM (
          SELECT school_year AS v FROM sections UNION SELECT school_year FROM classes
          UNION SELECT school_year FROM elective_selections WHERE NOT is_deleted
          EXCEPT SELECT school_year FROM school_calendars
        ) z WHERE v IS NOT NULL AND btrim(v)<>''),'[]'::jsonb),
        'sections',(SELECT count(*) FROM sections s JOIN academic_programs p ON p.id=s.program_id AND p.level=@lv JOIN selected t
          ON t.school_year=s.school_year AND t.term_no=s.semester),
        'curricula',(SELECT count(DISTINCT (s.program_id,s.year_level)) FROM cm_slots s JOIN academic_programs p ON p.id=s.program_id AND p.level=@lv JOIN selected t
          ON s.school_year=t.school_year AND s.term=t.term_no),
        'loads',coalesce((SELECT jsonb_agg(to_jsonb(l) ORDER BY l.section,l.name,l.class_id)
                          FROM loads l),'[]'::jsonb),
        'teachers',coalesce((SELECT jsonb_agg(jsonb_build_object('id',u.id,'name',u.name,
                       'department',u.department) ORDER BY u.name,u.id)
                        FROM users u WHERE u.role='teacher' AND u.is_active),'[]'::jsonb),
        'history',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id DESC) FROM (
          SELECT h.id,h.section,h.subject_name,h.previous_name,h.next_name,h.reason,
           to_char(h.changed_at AT TIME ZONE 'Asia/Manila','Mon DD, YYYY HH24:MI') AS changed,u.name AS admin
          FROM class_handovers h JOIN selected t ON h.school_year=t.school_year AND h.semester=t.term_no
          JOIN classes cl ON cl.id=h.class_id AND cm_class_level(cl.school_year,cl.semester,cl.section)=@lv JOIN users u ON u.id=h.changed_by WHERE h.previous_id IS NOT NULL
          ORDER BY h.id DESC LIMIT 100) a),'[]'::jsonb)
      )
    '''),
      parameters: {
        'sy': requested == null ? null : validatedSchoolYear(requested),
        'term': term,
        'lv': level,
      },
    );
    final data = _json(result.first[0]);
    if (requested != null && data['year'] == null) {
      throw AcademicException(
        'Set dates for this school year and period first.',
        statusCode: 404,
      );
    }
    return data;
  }

  /// Creates a year or updates its dates using an optimistic revision.
  static Future<void> dates(
    CalendarMap data,
    int admin, {
    required bool create,
  }) async {
    final sy = validatedSchoolYear(data['school_year']);
    final values = <String, dynamic>{'sy': sy, 'admin': admin};
    final level = create ? 'college' : _level(data['level']);
    final term = create ? 1 : _period(level, data['term']);
    // SQL identifiers come from these fixed names and a validated integer.
    final keys = <String>[
      for (final key in _dates) '${level == "shs" ? "shs_" : ""}$key$term',
      if (create)
        for (final key in _dates) 'shs_${key}1',
    ];
    for (final key in keys) {
      final raw = data[key]?.toString() ?? '';
      final d = DateTime.tryParse('${raw}T00:00:00Z');
      if (d == null ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw) ||
          d.toIso8601String().split('T').first != raw) {
        throw AcademicException('Choose all four dates for each period.');
      }
      values[key] = raw;
    }
    if (!create) {
      final revision = _id(data['revision']);
      if (revision == null || revision < 1) {
        throw AcademicException('Refresh the calendar before editing dates.');
      }
      values['revision'] = revision;
    }
    final sql = create
        ? 'INSERT INTO school_calendars(school_year,updated_by,${keys.join(",")}) '
              'VALUES(@sy,@admin,${keys.map((k) => "@$k::text::date").join(",")}) RETURNING revision'
        : 'UPDATE school_calendars SET updated_by=@admin,'
              '${keys.map((k) => "$k=@$k::text::date").join(",")} '
              'WHERE school_year=@sy AND revision=@revision RETURNING revision';
    await Database.pool.runTx((tx) async {
      await tx.execute('SELECT pg_advisory_xact_lock(172701)');
      final result = await tx.execute(Sql.named(sql), parameters: values);
      if (result.isEmpty) {
        throw AcademicException(
          'Dates changed since you opened this form. Refresh and try again.',
          statusCode: 409,
        );
      }
    });
  }

  /// Assigns one class and checks that the owner has not changed.
  static Future<void> assign(CalendarMap body, int admin) async {
    final sy = validatedSchoolYear(body['school_year']);
    final level = _level(body['level']);
    final term = _period(level, body['term']);
    final next = _id(body['teacher_id']);
    final existing = _id(body['class_id']);
    final old = _id(body['previous_id']);
    final reason = body['reason']?.toString().trim() ?? '';
    if (next == null || reason.length > 500) {
      throw AcademicException(
        'Choose a teacher. Reasons are limited to 500 characters.',
      );
    }
    await Database.pool.runTx((tx) async {
      // Serialize an assignment with a concurrent publish or date change.
      await tx.execute(
        Sql.named(
          'SELECT school_year FROM school_calendars WHERE school_year=@sy FOR SHARE',
        ),
        parameters: {'sy': sy},
      );
      final args = {
        'sy': sy,
        'term': term,
        'level': level,
        'cid': existing,
        'slot': _id(body['slot_id']),
        'section': _id(body['section_id']),
      };
      final rows = await tx.execute(
        Sql.named('''
        SELECT class_id,school_year,term,section,academic_id,pending,teacher_id,section_id
        FROM cm_level_load WHERE school_year=@sy AND term=@term AND level=@level
        AND ((@cid::bigint IS NOT NULL AND class_id=@cid)
          OR (@cid::bigint IS NULL AND slot_id=@slot AND section_id=@section AND class_id IS NULL))
      '''),
        parameters: args,
      );
      if (rows.length != 1 ||
          rows.first[6] != old ||
          rows.first[5] == true ||
          rows.first[4] != _id(body['academic_id']) ||
          rows.first[3] != body['section']) {
        throw AcademicException(
          'This assignment changed or the elective is not finalized. Refresh the Dashboard.',
          statusCode: 409,
        );
      }
      final row = rows.first;
      var id = existing;
      if (id == null) {
        final sub = await legacySubjectFor(tx, row[4]! as int, create: true);
        final made = await tx.execute(
          Sql.named('''
          INSERT INTO classes(subject_id,teacher_id,section,school_year,semester,year_level)
          SELECT @sub,NULL,s.name,s.school_year,cm_period_name(@lv,s.semester),s.year_level
          FROM sections s WHERE id=@section AND school_year=@sy AND semester=@term RETURNING id
        '''),
          parameters: {
            'lv': level,
            'sub': sub,
            'section': row[7],
            'sy': sy,
            'term': term,
          },
        );
        if (made.isEmpty) {
          throw AcademicException('The section is no longer available.');
        }
        id = made.first[0]! as int;
      }
      await tx.execute(
        Sql.named('SELECT cm_assign_teacher(@id,@old,@next,@admin,@reason)'),
        parameters: {
          'id': id,
          'old': old,
          'next': next,
          'admin': admin,
          'reason': reason,
        },
      );
    });
  }
}
