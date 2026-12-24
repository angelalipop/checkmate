import 'package:server/my_subjects/grading_calculator.dart';
import 'package:test/test.dart';

void main() {
  Map<String, num> weights(num quiz) => {
    'pt': 100 - quiz,
    'quiz': quiz,
    'exam': 0,
    'prelims': 100,
    'midterm': 0,
    'pre_finals': 0,
    'finals': 0,
  };

  test(
    'changing weights recomputes a completed grade from unchanged marks',
    () {
      const assessments = <Map<String, dynamic>>[
        {
          'id': 1,
          'assessment_type': 'quiz',
          'grading_period': 'prelims',
          'grade_eligible': true,
        },
        {
          'id': 2,
          'assessment_type': 'laboratory',
          'grading_period': 'prelims',
          'grade_eligible': true,
        },
      ];
      const cells = <Map<String, dynamic>>[
        {'exam_id': 1, 'score': 8, 'max_score': 10, 'status': 'completed'},
        {'exam_id': 2, 'score': 10, 'max_score': 10, 'status': 'completed'},
      ];
      for (final scenario in [(50, 90), (75, 85)]) {
        final result = GradingCalculator.student(
          assessments,
          cells,
          GradingCalculator.validatePreferences(weights(scenario.$1)),
        );
        expect(result['final_grade'], scenario.$2);
        expect(result['status'], 'Recorded');
      }
    },
  );

  test('each weight group independently requires exactly 100 percent', () {
    expect(GradingCalculator.validatePreferences(weights(40.25))['pt'], 59.75);
    for (final key in ['pt', 'prelims']) {
      final invalid = weights(50);
      invalid[key] = invalid[key]! - 0.01;
      expect(
        () => GradingCalculator.validatePreferences(invalid),
        throwsArgumentError,
      );
    }
  });
}
