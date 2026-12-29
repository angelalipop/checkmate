-- Run on a backup/test database first. Pause writes during migration.
BEGIN;
CREATE TABLE IF NOT EXISTS subject_grading_preferences (
 teacher_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 subject_id bigint NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
 academic_year text NOT NULL,
 term_key text NOT NULL,
 pt NUMERIC(5,2) NOT NULL DEFAULT 30 CHECK (pt BETWEEN 0 AND 100),
 quiz NUMERIC(5,2) NOT NULL DEFAULT 20 CHECK (quiz BETWEEN 0 AND 100),
 exam NUMERIC(5,2) NOT NULL DEFAULT 50 CHECK (exam BETWEEN 0 AND 100),
 prelims NUMERIC(5,2) NOT NULL DEFAULT 20 CHECK (prelims BETWEEN 0 AND 100),
 midterm NUMERIC(5,2) NOT NULL DEFAULT 20 CHECK (midterm BETWEEN 0 AND 100),
 pre_finals NUMERIC(5,2) NOT NULL DEFAULT 20 CHECK (pre_finals BETWEEN 0 AND 100),
 finals NUMERIC(5,2) NOT NULL DEFAULT 40 CHECK (finals BETWEEN 0 AND 100),
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY (teacher_id,subject_id,academic_year,term_key),
 CHECK (pt + quiz + exam = 100),
 CHECK (prelims + midterm + pre_finals + finals = 100)
);

CREATE OR REPLACE VIEW checkmate_grading_scope AS
SELECT id AS class_id,teacher_id,subject_id,
 coalesce(trim(school_year::text),'') AS academic_year,
 coalesce(substring(trim(semester::text) from '^[0-9]+'),lower(trim(semester::text)),'') AS term_key
FROM classes WHERE teacher_id IS NOT NULL AND subject_id IS NOT NULL;

-- A missing class row previously meant the calculator's defaults.
CREATE TEMP TABLE legacy_sets ON COMMIT DROP AS
SELECT DISTINCT s.teacher_id,s.subject_id,s.academic_year,s.term_key,
 coalesce(p.pt,30) pt,coalesce(p.quiz,20) quiz,coalesce(p.exam,50) exam,
 coalesce(p.prelims,20) prelims,coalesce(p.midterm,20) midterm,
 coalesce(p.pre_finals,20) pre_finals,coalesce(p.finals,40) finals
FROM checkmate_grading_scope s LEFT JOIN class_grading_preferences p USING(class_id)
WHERE NOT EXISTS (SELECT 1 FROM subject_grading_preferences g
 WHERE (g.teacher_id,g.subject_id,g.academic_year,g.term_key)=
 (s.teacher_id,s.subject_id,s.academic_year,s.term_key));

-- Optional resolution. Copy an approved class ID from review.sql for EACH
-- conflicting group into the empty array below, e.g. ARRAY[41,72]::bigint[].
-- One ID per conflict. Old class records are never modified.
CREATE TEMP TABLE approved_sets ON COMMIT DROP AS
SELECT s.teacher_id,s.subject_id,s.academic_year,s.term_key,
 coalesce(p.pt,30) pt,coalesce(p.quiz,20) quiz,coalesce(p.exam,50) exam,
 coalesce(p.prelims,20) prelims,coalesce(p.midterm,20) midterm,
 coalesce(p.pre_finals,20) pre_finals,coalesce(p.finals,40) finals
FROM checkmate_grading_scope s LEFT JOIN class_grading_preferences p USING(class_id)
WHERE s.class_id = ANY(ARRAY[]::bigint[]);
DELETE FROM legacy_sets l USING approved_sets a
 WHERE (l.teacher_id,l.subject_id,l.academic_year,l.term_key)=
 (a.teacher_id,a.subject_id,a.academic_year,a.term_key);
INSERT INTO legacy_sets SELECT * FROM approved_sets;

-- Stop before any permanent change if the old sections disagree.
DO $migration$
DECLARE conflict_row record;
BEGIN
 SELECT teacher_id,subject_id,academic_year,term_key INTO conflict_row FROM legacy_sets
 GROUP BY 1,2,3,4 HAVING count(*)>1 LIMIT 1;
 IF FOUND THEN
   RAISE EXCEPTION 'Conflicting weights for teacher %, subject %, year %, term %. Roll back and run review.sql.',
    conflict_row.teacher_id,conflict_row.subject_id,conflict_row.academic_year,conflict_row.term_key;
 END IF;
END;
$migration$;
INSERT INTO subject_grading_preferences
 (teacher_id,subject_id,academic_year,term_key,pt,quiz,exam,prelims,midterm,pre_finals,finals)
 SELECT teacher_id,subject_id,academic_year,term_key,pt,quiz,exam,prelims,midterm,pre_finals,finals FROM legacy_sets
 ON CONFLICT DO NOTHING;
COMMIT;
