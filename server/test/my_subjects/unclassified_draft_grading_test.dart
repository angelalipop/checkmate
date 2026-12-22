import 'package:server/my_subjects/grading_calculator.dart';
import 'package:test/test.dart';

void main() {
    final weights = <String, num>{
    ...GradingCalculator.defaults,
    'pt': 0,
    'quiz': 100,
    'exam': 0,
    'prelims': 100,
    'midterm': 0,
    'pre_finals': 0,
    'finals': 0,
  };
  const quiz = <String, dynamic>{
    'id': 1,
    'assessment_type': 'quiz',
    'grading_period': 'prelims',
    'grade_eligible': true,
  };
  const cells = <Map<String, dynamic>>[
    {'exam_id': 1, 'status': 'completed', 'score': 8, 'max_score': 10},
  ];

  test('unclassified drafts are excluded from final-grade completion', () {
    final grading = GradingCalculator.student(
      [
        quiz,
        {'id': 2, 'assessment_type': 'quiz', 'grade_eligible': false},
        {
          'id': 3,
          'assessment_type': 'other',
          'grading_period': 'prelims',
          'grade_eligible': false,
        },
      ],
      cells,
      weights,
    );

    expect(grading['requires_classification'], isFalse);
    expect(grading['final_grade'], 80);
    expect(grading['status'], 'Recorded');
  });

  test('eligible assessments still require a grading period', () {
    final grading = GradingCalculator.student(
      [
        quiz,
        {'id': 2, 'assessment_type': 'quiz', 'grade_eligible': true},
      ],
      cells,
      weights,
    );

    expect(grading['requires_classification'], isTrue);
    expect(grading['final_grade'], isNull);
    expect(grading['status'], 'INC');
  });
}
