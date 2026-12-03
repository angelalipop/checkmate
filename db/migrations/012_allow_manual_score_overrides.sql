-- Allow Scorebook manual entries on both manual and question-based assessments.
BEGIN;

CREATE OR REPLACE FUNCTION checkmate_manual_score_bounds() RETURNS TRIGGER AS $$
DECLARE
    assessment_class_id BIGINT;
    student_class_id BIGINT;
    maximum_score NUMERIC;
BEGIN
    SELECT e.class_id, COALESCE(e.manual_max_score, (
        SELECT SUM(q.points)
        FROM questions q
        JOIN exam_sections es ON es.id = q.section_id
        WHERE es.exam_id = e.id
    ))
    INTO assessment_class_id, maximum_score
    FROM exams e
    WHERE e.id = NEW.exam_id
    FOR UPDATE OF e;

    IF maximum_score IS NULL OR maximum_score <= 0
        OR maximum_score = 'NaN'::numeric OR NEW.score > maximum_score THEN
        RAISE EXCEPTION 'Invalid manual assessment score';
    END IF;

    SELECT st.class_id INTO student_class_id
    FROM students st
    WHERE st.id = NEW.student_id;

    IF student_class_id IS NULL OR (
        student_class_id <> assessment_class_id AND NOT EXISTS (
            SELECT 1 FROM exam_class_assignments
            WHERE exam_id = NEW.exam_id AND class_id = student_class_id
        )
    ) THEN
        RAISE EXCEPTION 'Student does not belong to an assigned section';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

COMMIT;
