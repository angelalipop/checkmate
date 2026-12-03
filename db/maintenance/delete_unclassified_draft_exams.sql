\set ON_ERROR_STOP on

-- Resolve exactly one teacher before deleting any records.
SELECT id AS teacher_id
FROM users
WHERE role = 'teacher'
  AND LOWER(BTRIM(email)) = LOWER(BTRIM(:'teacher_email'))
\gset

BEGIN;

-- Keep student records stable between the eligibility checks and deletion.
LOCK TABLE exams, exam_attempts, assessment_manual_scores, assessment_absences
  IN SHARE ROW EXCLUSIVE MODE;

-- Email logging was introduced separately from the scorebook.
\set email_check TRUE
SELECT to_regclass('email_logs') IS NOT NULL AS has_email_logs
\gset
\if :has_email_logs
  LOCK TABLE email_logs IN SHARE ROW EXCLUSIVE MODE;
  \set email_check 'NOT EXISTS (SELECT 1 FROM email_logs AS l WHERE l.exam_id = e.id)'
\endif

DELETE FROM exams AS e
WHERE e.class_id IN (
    SELECT c.id FROM classes AS c WHERE c.teacher_id = :'teacher_id'::bigint
  )
  AND e.status = 'draft'
  AND e.creation_mode IN ('builder', 'answer_key')
  AND (
    e.grading_period IS NULL
    OR e.assessment_type IS NULL
    OR e.assessment_type NOT IN (
      'quiz', 'short_quiz', 'long_quiz', 'performance_task', 'laboratory',
      'prelim', 'midterm', 'prefinal', 'pre_finals', 'final', 'finals'
    )
  )
  AND NOT EXISTS (SELECT 1 FROM exam_attempts AS a WHERE a.exam_id = e.id)
  AND NOT EXISTS (SELECT 1 FROM assessment_manual_scores AS m WHERE m.exam_id = e.id)
  AND NOT EXISTS (SELECT 1 FROM assessment_absences AS a WHERE a.exam_id = e.id)
  AND :email_check
RETURNING id, title;

COMMIT;
