import 'dart:convert';

import 'package:checkmate/services/my_subjects_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final studentId in <int?>[null, 99]) {
    test('result email contract for ${studentId ?? "section"}', () async {
      const ticket = '12345678901234567890123456789012';
      final calls = <Map>[];
      final client = MockClient((req) async {
        expect(req.url.path, '/my-subjects/classes/45/email-results');
        expect(req.headers['authorization'], 'Bearer fake');
        final body = jsonDecode(req.body) as Map;
        expect(
          body.containsKey('exam_id'),
          isFalse,
          reason: 'Old API immediately sends a class when given exam_id',
        );
        expect(body['assessment_id'], 17);
        expect(body['scope'], studentId == null ? 'section' : 'student');
        expect(body['student_id'], studentId);
        expect(body.containsKey('student_id'), studentId != null);
        calls.add(body);
        return http.Response(
          jsonEncode({
            'data': {
              'test_mode': true,
              'exam_id': 17,
              'eligible': 1,
              'preview_id': ticket,
            },
          }),
          200,
        );
      });
      await http.runWithClient(() async {
        final preview = await MySubjectsApi.emailResults(
          'fake',
          classId: 45,
          examId: 17,
          studentId: studentId,
        );
        expect(calls.single['action'], 'preview');
        expect(calls.single.containsKey('preview_id'), isFalse);
        await MySubjectsApi.emailResults(
          'fake',
          classId: 45,
          examId: 17,
          studentId: studentId,
          previewId: preview['preview_id'] as String,
        );
        expect(calls.last['action'], 'send');
        expect(calls.last['preview_id'], ticket);
      }, () => client);
    });
  }
}
