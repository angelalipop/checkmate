-- Apply after 016. All existing school years and class IDs are preserved.
BEGIN;
SET LOCAL lock_timeout = '8s';

CREATE OR REPLACE FUNCTION cm_today() RETURNS date LANGUAGE sql STABLE AS $$
  SELECT (statement_timestamp() AT TIME ZONE 'Asia/Manila')::date
$$;

CREATE TABLE IF NOT EXISTS school_calendars (
 school_year varchar(9) PRIMARY KEY,
 open1 date NOT NULL, close1 date NOT NULL, start1 date NOT NULL, end1 date NOT NULL,
 open2 date NOT NULL, close2 date NOT NULL, start2 date NOT NULL, end2 date NOT NULL,
 revision int NOT NULL DEFAULT 1,
 updated_by bigint NOT NULL REFERENCES users(id),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK (school_year = extract(year FROM start1)::int::text||'-'||(extract(year FROM start1)::int+1)::text
   AND extract(year FROM end2)=extract(year FROM start1)+1
   AND open1<=close1 AND close1<start1 AND start1<end1
   AND open2<=close2 AND close2<start2 AND start2<end2
   AND open2>start1 AND start2>end1)
);
CREATE TABLE IF NOT EXISTS calendar_revisions (
 school_year varchar(9) REFERENCES school_calendars, revision int, details jsonb NOT NULL,
 PRIMARY KEY(school_year,revision)
);
CREATE TABLE IF NOT EXISTS calendar_curricula (
 school_year varchar(9) REFERENCES school_calendars,
 program_id bigint REFERENCES academic_programs,
 curriculum_id bigint NOT NULL REFERENCES curricula,
 PRIMARY KEY(school_year,program_id)
);
ALTER TABLE curricula ADD COLUMN IF NOT EXISTS setup_year varchar(9) REFERENCES school_calendars;
CREATE TABLE IF NOT EXISTS class_handovers (
 id bigserial PRIMARY KEY, class_id bigint NOT NULL REFERENCES classes,
 school_year varchar(9) NOT NULL, semester int NOT NULL, section text NOT NULL,
 subject_name text NOT NULL, previous_id bigint, previous_name text,
 next_id bigint, next_name text, changed_by bigint NOT NULL REFERENCES users,
 reason text NOT NULL, changed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS handover_by_year ON class_handovers(school_year,semester,id DESC);
CREATE TABLE IF NOT EXISTS handover_exams (
 class_id bigint NOT NULL, source_exam_id bigint NOT NULL, class_exam_id bigint PRIMARY KEY,
 copied_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION cm_calendar_dates() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE key text; today date := cm_today();
BEGIN
 PERFORM pg_advisory_xact_lock(172701);
 IF NEW.open1>NEW.close1 OR NEW.close1>=NEW.start1 OR NEW.start1>=NEW.end1 OR
    NEW.open2>NEW.close2 OR NEW.close2>=NEW.start2 OR NEW.start2>=NEW.end2 OR
    NEW.open2<=NEW.start1 OR NEW.start2<=NEW.end1 THEN
   RAISE EXCEPTION 'Check the order of enrollment and class dates for both semesters.';
 END IF;
 IF EXISTS(SELECT FROM school_calendars y WHERE y.school_year<>NEW.school_year AND
        y.start1<=NEW.end2 AND y.end2>=NEW.start1) THEN
   RAISE EXCEPTION 'Class dates overlap an existing school year.';
 END IF;
 IF TG_OP='UPDATE' THEN
   IF NEW.school_year<>OLD.school_year THEN RAISE EXCEPTION 'School year cannot be renamed.'; END IF;
   FOREACH key IN ARRAY ARRAY['open1','close1','start1','end1','open2','close2','start2','end2'] LOOP
     IF (to_jsonb(OLD)->>key) IS DISTINCT FROM (to_jsonb(NEW)->>key)
      AND ((to_jsonb(OLD)->>key)::date<=today OR (to_jsonb(NEW)->>key)::date<today) THEN
       RAISE EXCEPTION 'A past or current milestone cannot be moved. Only future dates are editable.';
     END IF;
   END LOOP;
   NEW.revision:=OLD.revision+1;
 ELSE
   NEW.revision:=1;
 END IF;
 NEW.updated_at:=clock_timestamp();
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS cm_dates ON school_calendars;
CREATE TRIGGER cm_dates BEFORE INSERT OR UPDATE ON school_calendars FOR EACH ROW EXECUTE FUNCTION cm_calendar_dates();

CREATE OR REPLACE FUNCTION cm_record_dates() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO calendar_revisions VALUES (NEW.school_year,NEW.revision,to_jsonb(NEW));
 IF TG_OP='INSERT' THEN
   -- A published version is immutable. Give each year its own pointer.
   INSERT INTO calendar_curricula(school_year,program_id,curriculum_id)
   SELECT DISTINCT ON (c.program_id) NEW.school_year,c.program_id,c.id
   FROM curricula c JOIN academic_programs p ON p.id=c.program_id
   WHERE NOT p.is_deleted AND NOT c.is_deleted AND c.status='published'
     AND (c.setup_year IS NULL OR c.setup_year<=NEW.school_year)
   ORDER BY c.program_id,c.published_at DESC NULLS LAST,c.id DESC;
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS cm_dates_history ON school_calendars;
CREATE TRIGGER cm_dates_history AFTER INSERT OR UPDATE ON school_calendars FOR EACH ROW EXECUTE FUNCTION cm_record_dates();

CREATE OR REPLACE VIEW cm_terms AS
SELECT y.school_year, t.term_no, t.enroll_open,t.enroll_close,t.first_day,t.last_day,
 CASE WHEN cm_today()<t.enroll_open THEN 'Planning'
      WHEN cm_today()<=t.enroll_close THEN 'Enrollment open'
      WHEN cm_today()<t.first_day THEN 'Final setup'
      WHEN cm_today()<=t.last_day THEN 'In session' ELSE 'Completed' END AS phase
FROM school_calendars y CROSS JOIN LATERAL
(VALUES (1,y.open1,y.close1,y.start1,y.end1),(2,y.open2,y.close2,y.start2,y.end2))
 t(term_no,enroll_open,enroll_close,first_day,last_day);

CREATE OR REPLACE FUNCTION cm_semester(s text) RETURNS int LANGUAGE sql IMMUTABLE AS $$
 SELECT CASE WHEN lower(btrim(s)) IN ('1','1st','1st semester','first semester','1st term') THEN 1
             WHEN lower(btrim(s)) IN ('2','2nd','2nd semester','second semester','2nd term') THEN 2 END
$$;

-- Regular subjects and the elective selected for this particular year.
CREATE OR REPLACE VIEW cm_slots AS
SELECT cy.school_year,cy.program_id,cy.curriculum_id,cs.id AS slot_id,cs.year_level,cs.term,
 a.id AS academic_id,a.code,a.name,cs.is_elective_slot AND ce.id IS NULL AS pending
FROM calendar_curricula cy
JOIN curriculum_subjects cs ON cs.curriculum_id=cy.curriculum_id AND NOT cs.is_deleted
LEFT JOIN elective_selections es ON es.curriculum_subject_id=cs.id AND es.school_year=cy.school_year AND NOT es.is_deleted
LEFT JOIN curriculum_electives ce ON ce.id=es.elective_id AND ce.curriculum_id=cs.curriculum_id AND NOT ce.is_deleted
JOIN academic_subjects a ON a.id=CASE WHEN cs.is_elective_slot AND ce.id IS NOT NULL THEN ce.subject_id ELSE cs.subject_id END
  AND NOT a.is_deleted;

CREATE OR REPLACE VIEW cm_class_catalog AS
 SELECT c.id AS class_id,c.subject_id,c.teacher_id,c.school_year,cm_semester(c.semester) AS term,
 c.section,s.name,s.code,coalesce(s.academic_subject_id,legacy.id) AS academic_id
 FROM classes c JOIN subjects s ON s.id=c.subject_id
 LEFT JOIN LATERAL (
   SELECT a.id FROM academic_subjects a WHERE s.academic_subject_id IS NULL AND NOT a.is_deleted
    AND ((a.code IS NOT NULL AND lower(s.code)=lower(a.code)) OR lower(s.name)=lower(a.name))
   ORDER BY (lower(s.code)=lower(a.code)) DESC NULLS LAST,a.id LIMIT 1
 ) legacy ON true;

-- Also show already-existing classes which no longer match a current plan.
CREATE OR REPLACE VIEW cm_dashboard_load AS
WITH expected AS (
 SELECT s.id AS section_id,s.name AS section,s.school_year,s.semester AS term,
   b.slot_id,b.academic_id,b.name,b.code,b.pending
 FROM sections s JOIN cm_slots b ON b.school_year=s.school_year AND b.program_id=s.program_id
  AND b.year_level=s.year_level AND b.term=s.semester
)
SELECT coalesce(e.school_year,c.school_year) AS school_year,coalesce(e.term,c.term) AS term,
 coalesce(c.section,e.section) AS section,e.section_id,e.slot_id,
 coalesce(c.academic_id,e.academic_id) AS academic_id,coalesce(e.name,c.name) AS name,
 coalesce(e.code,c.code) AS code,coalesce(e.pending,false) AS pending,
 c.class_id,c.teacher_id,u.name AS teacher_name,e.slot_id IS NULL AS legacy
FROM expected e FULL JOIN cm_class_catalog c ON c.school_year=e.school_year AND c.term=e.term
 AND lower(c.section)=lower(e.section) AND c.academic_id=e.academic_id
LEFT JOIN users u ON u.id=c.teacher_id;

CREATE OR REPLACE FUNCTION cm_require_open_year(sy text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE starts date;
BEGIN
 SELECT start1 INTO starts FROM school_calendars WHERE school_year=sy FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Set the school year dates on the Dashboard first.'; END IF;
 IF cm_today()>=starts THEN RAISE EXCEPTION 'The curriculum is locked for both semesters of this school year.'; END IF;
 PERFORM set_config('checkmate.school_year',sy,true);
END $$;

CREATE OR REPLACE FUNCTION cm_plan_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE sy text:=nullif(current_setting('checkmate.school_year',true),''); target bigint; yr text;
BEGIN
 IF TG_TABLE_NAME='elective_selections' THEN
   IF NEW.school_year IS DISTINCT FROM sy OR (TG_OP='UPDATE' AND OLD.school_year<>sy) THEN
      RAISE EXCEPTION 'Select the same school year on the Dashboard and in Academic Management.';
   END IF;
   SELECT curriculum_id INTO target FROM curriculum_subjects WHERE id=NEW.curriculum_subject_id;
   IF NOT EXISTS(SELECT FROM calendar_curricula WHERE school_year=sy AND curriculum_id=target) THEN
     RAISE EXCEPTION 'Select the published version assigned to this school year.';
   END IF;
 ELSIF TG_TABLE_NAME='curricula' THEN
   IF TG_OP='UPDATE' AND OLD.setup_year IS NOT NULL AND OLD.setup_year<>sy THEN
     RAISE EXCEPTION 'This draft belongs to a different school year.';
   END IF;
   NEW.setup_year:=sy;
 ELSIF TG_TABLE_NAME IN ('curriculum_subjects','curriculum_electives') THEN
   SELECT setup_year INTO yr FROM curricula WHERE id=NEW.curriculum_id;
   IF yr IS NOT NULL AND yr IS DISTINCT FROM sy THEN RAISE EXCEPTION 'This draft belongs to a different school year.'; END IF;
 END IF;
 PERFORM cm_require_open_year(sy);
 RETURN NEW;
END $$;
DO $$
DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['curricula','curriculum_subjects','curriculum_electives','elective_selections'] LOOP
   EXECUTE format('DROP TRIGGER IF EXISTS calendar_plan_guard ON %I',t);
   EXECUTE format('CREATE TRIGGER calendar_plan_guard BEFORE INSERT OR UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION cm_plan_guard()',t);
 END LOOP;
END $$;

CREATE OR REPLACE FUNCTION cm_after_publish() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.status='published' AND OLD.status='draft' THEN
   PERFORM 1 FROM school_calendars WHERE school_year=NEW.setup_year FOR UPDATE;
   INSERT INTO calendar_curricula(school_year,program_id,curriculum_id)
    VALUES(NEW.setup_year,NEW.program_id,NEW.id)
    ON CONFLICT(school_year,program_id) DO UPDATE SET curriculum_id=EXCLUDED.curriculum_id;
   IF EXISTS(SELECT FROM cm_dashboard_load d JOIN sections s ON s.school_year=d.school_year
       AND lower(s.name)=lower(d.section) AND s.semester=d.term
       WHERE d.school_year=NEW.setup_year AND s.program_id=NEW.program_id AND d.legacy AND d.teacher_id IS NOT NULL) THEN
     RAISE EXCEPTION 'This version would disconnect an assigned class. Review assignments before publishing.';
   END IF;
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS calendar_publish ON curricula;
CREATE TRIGGER calendar_publish AFTER UPDATE OF status ON curricula FOR EACH ROW EXECUTE FUNCTION cm_after_publish();

CREATE OR REPLACE FUNCTION cm_guard_section() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE first_date date;
BEGIN
 SELECT CASE NEW.semester WHEN 1 THEN start1 WHEN 2 THEN start2 END INTO first_date
 FROM school_calendars WHERE school_year=NEW.school_year FOR SHARE;
 IF first_date IS NULL THEN RAISE EXCEPTION 'Set dates for this school year on the Dashboard first.'; END IF;
 IF cm_today()>=first_date THEN RAISE EXCEPTION 'Section setup closed on the first day of this semester.'; END IF;
 IF TG_OP='UPDATE' AND EXISTS (SELECT FROM cm_terms WHERE school_year=OLD.school_year
    AND term_no=OLD.semester AND cm_today()>=first_day) THEN RAISE EXCEPTION 'This section has already started.'; END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS calendar_section_guard ON sections;
CREATE TRIGGER calendar_section_guard BEFORE INSERT OR UPDATE ON sections FOR EACH ROW EXECUTE FUNCTION cm_guard_section();


-- An exam may be shared by several sections. On a change of owner, keep
-- the original exam with the other classes, and give just this class an
-- independent copy of its questions. Student, answer and attempt IDs stay put.
CREATE OR REPLACE FUNCTION cm_separate_exams(cid bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE e exams%ROWTYPE; sec exam_sections%ROWTYPE; q questions%ROWTYPE;
        other_class bigint; new_exam bigint; new_section bigint; new_question bigint;
BEGIN
 FOR e IN
   SELECT * FROM exams x WHERE x.class_id=cid OR EXISTS (
     SELECT FROM exam_class_assignments a WHERE a.exam_id=x.id AND a.class_id=cid
   ) ORDER BY x.id FOR UPDATE
 LOOP
   IF e.class_id=cid THEN
     SELECT min(class_id) INTO other_class FROM exam_class_assignments
      WHERE exam_id=e.id AND class_id<>cid;
   ELSE
     other_class:=e.class_id;
   END IF;
   IF other_class IS NULL THEN CONTINUE; END IF;

   INSERT INTO exams(class_id,title,description,instructions,status,created_at,updated_at,
      assessment_type,version,grading_period,creation_mode,manual_max_score)
    VALUES(cid,e.title,e.description,e.instructions,e.status,e.created_at,e.updated_at,
      e.assessment_type,e.version,e.grading_period,e.creation_mode,e.manual_max_score)
    RETURNING id INTO new_exam;
   INSERT INTO handover_exams(class_id,source_exam_id,class_exam_id) VALUES(cid,e.id,new_exam);

   FOR sec IN SELECT * FROM exam_sections WHERE exam_id=e.id ORDER BY id LOOP
     INSERT INTO exam_sections(exam_id,name,question_type,section_order,default_points)
      VALUES(new_exam,sec.name,sec.question_type,sec.section_order,sec.default_points)
      RETURNING id INTO new_section;
     FOR q IN SELECT * FROM questions WHERE section_id=sec.id ORDER BY id LOOP
       INSERT INTO questions(section_id,question_number,question_text,points,choices,correct_answer,created_at)
        VALUES(new_section,q.question_number,q.question_text,q.points,q.choices,q.correct_answer,q.created_at)
        RETURNING id INTO new_question;
       INSERT INTO acceptable_answers(question_id,answer,created_at)
        SELECT new_question,answer,created_at FROM acceptable_answers WHERE question_id=q.id;
       UPDATE student_answers ans SET question_id=new_question
        FROM exam_attempts atp JOIN students st ON st.id=atp.student_id
        WHERE ans.attempt_id=atp.id AND ans.question_id=q.id AND atp.exam_id=e.id AND st.class_id=cid;
     END LOOP;
   END LOOP;

   UPDATE exam_class_assignments SET exam_id=new_exam WHERE exam_id=e.id AND class_id=cid;
   IF NOT FOUND THEN
     INSERT INTO exam_class_assignments(exam_id,class_id,exam_version) VALUES(new_exam,cid,e.version);
   END IF;
   UPDATE exam_attempts x SET exam_id=new_exam FROM students st
    WHERE x.exam_id=e.id AND x.student_id=st.id AND st.class_id=cid;
   UPDATE assessment_manual_scores x SET exam_id=new_exam FROM students st
    WHERE x.exam_id=e.id AND x.student_id=st.id AND st.class_id=cid;
   UPDATE assessment_absences x SET exam_id=new_exam FROM students st
    WHERE x.exam_id=e.id AND x.student_id=st.id AND st.class_id=cid;
   UPDATE email_logs x SET exam_id=new_exam FROM students st
    WHERE x.exam_id=e.id AND x.student_id=st.id AND st.class_id=cid;
   IF e.class_id=cid THEN UPDATE exams SET class_id=other_class WHERE id=e.id; END IF;
 END LOOP;
END $$;

CREATE OR REPLACE FUNCTION cm_class_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE term_no int:=cm_semester(NEW.semester); starts date; ends date; authorized boolean;
BEGIN
 IF TG_OP='UPDATE' THEN
   IF (OLD.section,OLD.school_year,OLD.semester,OLD.subject_id) IS DISTINCT FROM
      (NEW.section,NEW.school_year,NEW.semester,NEW.subject_id) THEN
     RAISE EXCEPTION 'A class cannot be moved to a different subject, section, school year or semester.';
   END IF;
   IF OLD.teacher_id IS NOT DISTINCT FROM NEW.teacher_id THEN RETURN NEW; END IF;
 END IF;
 SELECT CASE term_no WHEN 1 THEN start1 WHEN 2 THEN start2 END,
        CASE term_no WHEN 1 THEN end1 WHEN 2 THEN end2 END
 INTO starts,ends FROM school_calendars WHERE school_year=NEW.school_year FOR SHARE;
 IF starts IS NULL THEN RAISE EXCEPTION 'Configure dates for this school year and semester first.'; END IF;
 IF cm_today()>ends THEN RAISE EXCEPTION 'Assignments for a completed semester are read-only.'; END IF;
 IF NEW.teacher_id IS NOT NULL AND NOT EXISTS(SELECT FROM users WHERE id=NEW.teacher_id AND role='teacher' AND is_active)
  THEN RAISE EXCEPTION 'Choose an active teacher.'; END IF;
 IF TG_OP='INSERT' THEN
    IF NOT EXISTS(
      SELECT FROM sections s JOIN cm_slots b ON b.program_id=s.program_id AND b.year_level=s.year_level
         AND b.school_year=s.school_year AND b.term=s.semester AND NOT b.pending
      JOIN subjects sub ON sub.id=NEW.subject_id
       AND (sub.academic_subject_id=b.academic_id OR (sub.academic_subject_id IS NULL AND
            (lower(sub.code)=lower(b.code) OR lower(sub.name)=lower(b.name))))
      WHERE s.school_year=NEW.school_year AND lower(s.name)=lower(NEW.section)
        AND s.semester=term_no AND (NEW.year_level IS NULL OR NEW.year_level=s.year_level)
    ) THEN RAISE EXCEPTION 'This subject and section must match the published curriculum for that year and semester.'; END IF;
    IF EXISTS(SELECT FROM classes WHERE school_year=NEW.school_year AND cm_semester(semester)=term_no
         AND lower(section)=lower(NEW.section) AND subject_id=NEW.subject_id) THEN
      RAISE EXCEPTION 'This class already exists. Refresh assignments.';
    END IF;
    NEW.semester:=CASE term_no WHEN 1 THEN '1st Semester' ELSE '2nd Semester' END;
 ELSIF OLD.teacher_id IS NOT NULL THEN
    authorized:=coalesce(current_setting('checkmate.handover_class',true),'')=OLD.id::text;
    IF cm_today()>=starts AND (NOT authorized OR NEW.teacher_id IS NULL) THEN
       RAISE EXCEPTION 'Classes have started. Use Dashboard > View assignments > Replace teacher and give a reason.';
    END IF;
    IF NEW.teacher_id IS NOT NULL AND NOT authorized THEN
       RAISE EXCEPTION 'Change the assigned teacher from the Dashboard.';
    END IF;
    PERFORM cm_separate_exams(OLD.id);
 ELSIF NEW.teacher_id IS NOT NULL THEN
    -- A previously vacant legacy class may already have shared exams.
    PERFORM cm_separate_exams(OLD.id);
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS calendar_class_guard ON classes;
CREATE TRIGGER calendar_class_guard BEFORE INSERT OR UPDATE OF teacher_id,section,subject_id,school_year,semester ON classes
 FOR EACH ROW EXECUTE FUNCTION cm_class_guard();

CREATE OR REPLACE FUNCTION cm_assign_teacher(cid bigint, expected bigint, replacement bigint, actor bigint, explanation text)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE c classes%ROWTYPE; t cm_terms%ROWTYPE; old_name text; new_name text;
BEGIN
 IF NOT EXISTS(SELECT FROM users WHERE id=actor AND role='admin' AND is_active) THEN
   RAISE EXCEPTION 'Only a signed-in administrator can change assignments.';
 END IF;
 SELECT * INTO c FROM classes WHERE id=cid FOR UPDATE;
 IF NOT FOUND OR c.teacher_id IS DISTINCT FROM expected THEN RAISE EXCEPTION 'Assignment changed. Refresh and try again.'; END IF;
 IF c.teacher_id IS NOT DISTINCT FROM replacement THEN RAISE EXCEPTION 'Choose a different teacher.'; END IF;
 PERFORM 1 FROM school_calendars WHERE school_year=c.school_year FOR SHARE;
 SELECT * INTO t FROM cm_terms WHERE school_year=c.school_year AND term_no=cm_semester(c.semester);
 IF NOT FOUND OR cm_today()>t.last_day THEN RAISE EXCEPTION 'The selected semester is unavailable or completed.'; END IF;
 explanation:=btrim(coalesce(explanation,''));
 IF expected IS NOT NULL AND cm_today()>=t.first_day AND explanation='' THEN
    RAISE EXCEPTION 'Enter a reason for this mid-semester replacement.';
 END IF;
 IF length(explanation)>500 THEN RAISE EXCEPTION 'Use at most 500 characters for the reason.'; END IF;
 SELECT name INTO old_name FROM users WHERE id=expected;
 SELECT name INTO new_name FROM users WHERE id=replacement AND is_active AND role='teacher' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Choose an active teacher.'; END IF;
 PERFORM set_config('checkmate.handover_class',cid::text,true);
 UPDATE classes SET teacher_id=replacement WHERE id=cid;
 PERFORM set_config('checkmate.handover_class','',true);
 INSERT INTO class_handovers(class_id,school_year,semester,section,subject_name,previous_id,previous_name,next_id,next_name,changed_by,reason)
 SELECT cid,c.school_year,t.term_no,c.section,s.name,expected,old_name,replacement,new_name,actor,explanation
 FROM subjects s WHERE s.id=c.subject_id;
END $$;
COMMIT;

