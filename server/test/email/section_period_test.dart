import 'package:server/email/result_email_service.dart';
import 'package:test/test.dart';

void main() {
  test(
    'Section grade reports require explicit consent, class scope and one period',
    () {
      const valid = {
        'action': 'preview',
        'scope': 'section',
        'all_students': true,
        'grading_period': 'finals',
      };
      final r = ResultRequest.parse(valid);
      expect(r.studentId, isNull);
      expect(r.period, 'finals');
      expect(r.examId, isNull);
      for (final bad in [
        {...valid}..remove('all_students'),
        {...valid, 'all_students': false},
        {...valid, 'student_id': null},
        {...valid, 'student_id': 4},
        {...valid, 'scope': 'student', 'student_id': 4},
        {...valid, 'grading_period': 'all'},
        {...valid, 'assessment_id': 8},
        {...valid, 'action': 'send'},
        {...valid, 'email': 'recipient@example.com'},
      ]) {
        expect(
          () => ResultRequest.parse(bad),
          throwsA(isA<ResultEmailException>()),
        );
      }
    },
  );
}
