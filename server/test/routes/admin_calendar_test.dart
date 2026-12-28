import 'dart:convert';
import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:server/academic/academic_exception.dart';
import 'package:server/calendar/school_year.dart';
import 'package:test/test.dart';
import '../../routes/admin-calendar/index.dart' as calendar;

class _Context extends Mock implements RequestContext {}

Future<Response> call(
  String method, {
  String role = 'admin',
  String query = '',
  String? body,
}) async {
  final context = _Context();
  when(
    () => context.read<Map<String, dynamic>>(),
  ).thenReturn({'userId': 1, 'role': role});
  when(() => context.request).thenReturn(
    Request(
      method,
      Uri.parse('http://localhost/admin-calendar$query'),
      body: body,
      headers: {'Content-Type': 'application/json'},
    ),
  );
  return calendar.onRequest(context);
}

void main() {
  test('School year can finish in its first year or in the following year', () {
    for (final year in ['2026-2026', '2026-2027']) {
      expect(validatedSchoolYear(year), year);
    }
    for (final invalid in [
      null,
      '2026',
      '2026-2025',
      '2026-2028',
      '2026-2026a',
    ]) {
      expect(
        () => validatedSchoolYear(invalid),
        throwsA(isA<AcademicException>()),
      );
    }
  });
  test('Term updates require a valid level, period and revision', () async {
    for (final values in [
      {'level': 'college', 'term': 3},
      {'level': 'shs', 'term': 4},
      {'level': 'other', 'term': 1},
      {'level': 'shs', 'term': 3},
    ]) {
      final res = await call(
        'PUT',
        body: jsonEncode({
          'school_year': '2026-2026',
          ...values,
          'shs_open3': '2026-07-15',
          'shs_close3': '2026-08-12',
          'shs_start3': '2026-09-01',
          'shs_end3': '2026-12-18',
        }),
      );
      expect(res.statusCode, 400);
    }
  });
  test('Calendar writes and reads require administrators', () async {
    for (final method in ['GET', 'POST', 'PUT', 'PATCH']) {
      expect((await call(method, role: 'teacher')).statusCode, 403);
    }
  });
  test('No delete endpoint for school years', () async {
    expect((await call('DELETE')).statusCode, 405);
  });
  test('Reject invalid semesters and school years', () async {
    expect((await call('GET', query: '?term=3')).statusCode, 400);
    expect((await call('GET', query: '?level=college&term=3')).statusCode, 400);
    expect((await call('GET', query: '?level=shs&term=4')).statusCode, 400);
    expect((await call('GET', query: '?level=primary')).statusCode, 400);
    expect((await call('GET', query: '?year=2027-2030')).statusCode, 400);
  });
  test(
    'Reject malformed requests, missing dates and impossible dates',
    () async {
      expect((await call('PUT', body: '{')).statusCode, 400);
      expect((await call('POST', body: '[]')).statusCode, 400);
      expect(
        (await call(
          'POST',
          body: jsonEncode({'school_year': '2027-2028', 'open1': '2027-02-29'}),
        )).statusCode,
        400,
      );
      expect(
        (await call(
          'POST',
          body: jsonEncode({'school_year': '2027-2028'}),
        )).statusCode,
        400,
      );
    },
  );
  test('New calendars require SHS first term dates too', () async {
    final response = await call(
      'POST',
      body: jsonEncode({
        'school_year': '2027-2028',
        'open1': '2027-06-01',
        'close1': '2027-07-31',
        'start1': '2027-08-01',
        'end1': '2027-12-15',
      }),
    );
    expect(response.statusCode, 400);
  });
  test('Teacher and term required for handover', () async {
    expect(
      (await call(
        'PATCH',
        body: jsonEncode({'school_year': '2027-2028', 'term': 1}),
      )).statusCode,
      400,
    );
  });
}
