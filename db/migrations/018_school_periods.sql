-- CheckMate 018. The 017 calendar becomes College's calendar. Dates that
-- formerly applied to all programs also stay in effect for existing SHS years.
BEGIN;
SET LOCAL lock_timeout = '8s';
DO $$ BEGIN PERFORM pg_advisory_xact_lock(172701); END $$;
LOCK TABLE school_calendars IN ACCESS EXCLUSIVE MODE;
DROP TRIGGER IF EXISTS cm_dates ON school_calendars;
DROP TRIGGER IF EXISTS cm_dates_history ON school_calendars;

ALTER TABLE school_calendars
 DROP CONSTRAINT IF EXISTS school_calendars_check,
 ALTER COLUMN open2 DROP NOT NULL, ALTER COLUMN close2 DROP NOT NULL,
 ALTER COLUMN start2 DROP NOT NULL, ALTER COLUMN end2 DROP NOT NULL,
 ADD COLUMN IF NOT EXISTS shs_open1 date, ADD COLUMN IF NOT EXISTS shs_close1 date,
 ADD COLUMN IF NOT EXISTS shs_start1 date, ADD COLUMN IF NOT EXISTS shs_end1 date,
 ADD COLUMN IF NOT EXISTS shs_open2 date, ADD COLUMN IF NOT EXISTS shs_close2 date,
 ADD COLUMN IF NOT EXISTS shs_start2 date, ADD COLUMN IF NOT EXISTS shs_end2 date,
 ADD COLUMN IF NOT EXISTS shs_open3 date, ADD COLUMN IF NOT EXISTS shs_close3 date,
 ADD COLUMN IF NOT EXISTS shs_start3 date, ADD COLUMN IF NOT EXISTS shs_end3 date;

-- Only pre-018 rows have no SHS first period. Never infer a third term.
WITH inherited AS (
 UPDATE school_calendars SET
   shs_open1=open1,shs_close1=close1,shs_start1=start1,shs_end1=end1,
   shs_open2=open2,shs_close2=close2,shs_start2=start2,shs_end2=end2,
   revision=revision+1,updated_at=clock_timestamp()
 WHERE shs_start1 IS NULL RETURNING *
)
INSERT INTO calendar_revisions(school_year,revision,details)
 SELECT school_year,revision,to_jsonb(i)||jsonb_build_object('migration',18) FROM inherited i;

ALTER TABLE school_calendars ALTER COLUMN shs_open1 SET NOT NULL,
 ALTER COLUMN shs_close1 SET NOT NULL, ALTER COLUMN shs_start1 SET NOT NULL,
 ALTER COLUMN shs_end1 SET NOT NULL;

ALTER TABLE curriculum_subjects DROP CONSTRAINT IF EXISTS curriculum_subjects_term_check,
 ADD CONSTRAINT curriculum_subjects_term_check CHECK (term BETWEEN 1 AND 3);
ALTER TABLE sections DROP CONSTRAINT IF EXISTS sections_semester_check,
 ADD CONSTRAINT sections_semester_check CHECK (semester BETWEEN 1 AND 3);

CREATE OR REPLACE FUNCTION cm_periods(y school_calendars)
RETURNS TABLE(level text,term_no int,enroll_open date,enroll_close date,first_day date,last_day date)
LANGUAGE sql IMMUTABLE AS $$
 VALUES ('college',1,y.open1,y.close1,y.start1,y.end1),
        ('college',2,y.open2,y.close2,y.start2,y.end2),
        ('shs',1,y.shs_open1,y.shs_close1,y.shs_start1,y.shs_end1),
        ('shs',2,y.shs_open2,y.shs_close2,y.shs_start2,y.shs_end2),
        ('shs',3,y.shs_open3,y.shs_close3,y.shs_start3,y.shs_end3)
$$;

CREATE OR REPLACE VIEW cm_terms AS
SELECT y.school_year,t.term_no,t.enroll_open,t.enroll_close,t.first_day,t.last_day,
 CASE WHEN cm_today()<t.enroll_open THEN 'Planning'
      WHEN cm_today()<=t.enroll_close THEN 'Enrollment open'
      WHEN cm_today()<t.first_day THEN 'Final setup'
      WHEN cm_today()<=t.last_day THEN 'In session' ELSE 'Completed' END AS phase,t.level
 FROM school_calendars y CROSS JOIN LATERAL cm_periods(y) t WHERE t.first_day IS NOT NULL;

CREATE OR REPLACE FUNCTION cm_calendar_dates() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE d record; prior_start date; prior_end date; key text; today date:=cm_today();
 yr int:=extract(year FROM NEW.start1)::int; final_year int;
 prev date; proposed date;
BEGIN
 PERFORM pg_advisory_xact_lock(172701);
 IF NEW.school_year IS NULL OR NEW.school_year !~ '^[1-9][0-9]{3}-[0-9]{4}$' THEN
   RAISE EXCEPTION 'Use a school year such as 2026-2026 or 2026-2027.';
 END IF;
 final_year:=right(NEW.school_year,4)::int;
 IF left(NEW.school_year,4)::int IS DISTINCT FROM yr OR
    extract(year FROM NEW.shs_start1)::int IS DISTINCT FROM yr THEN
   RAISE EXCEPTION 'Both first periods must start in the selected starting year.';
 END IF;
 IF final_year NOT IN (yr,yr+1) THEN
   RAISE EXCEPTION 'Choose the same or the following year as the ending year.';
 END IF;
 FOR d IN SELECT * FROM cm_periods(NEW) ORDER BY level,term_no LOOP
   IF d.term_no=1 THEN prior_start:=NULL;prior_end:=NULL;END IF;
   IF num_nonnulls(d.enroll_open,d.enroll_close,d.first_day,d.last_day)=0 AND d.term_no>1 THEN
     prior_start:=NULL; prior_end:=NULL; CONTINUE;
   END IF;
   IF num_nonnulls(d.enroll_open,d.enroll_close,d.first_day,d.last_day)<>4 THEN
     RAISE EXCEPTION 'Choose all four dates for each period you schedule.';
   END IF;
   IF d.enroll_open>d.enroll_close THEN
     RAISE EXCEPTION 'Enrollment cannot close before it opens.';
   END IF;
   IF d.enroll_close>=d.first_day THEN
     RAISE EXCEPTION 'Enrollment must close before the first day of classes.';
   END IF;
   IF d.first_day>=d.last_day THEN
     RAISE EXCEPTION 'Classes must end after they start.';
   END IF;
   IF d.term_no>1 AND (prior_end IS NULL OR d.enroll_open<=prior_start OR d.first_day<=prior_end) THEN
     RAISE EXCEPTION 'Schedule consecutive periods in order. Classes in the same level cannot overlap.';
   END IF;
   -- A January class may enroll the preceding year. No fixed lead time
   -- is required. All periods may finish within the starting year.
   IF d.last_day>make_date(final_year,12,31) OR d.enroll_open<make_date(yr-1,1,1) THEN
     RAISE EXCEPTION 'Check the calendar years of the selected dates.';
   END IF;
   IF EXISTS(SELECT FROM cm_terms oldterm WHERE oldterm.level=d.level AND (
       (oldterm.school_year<NEW.school_year AND oldterm.last_day>=d.first_day)
       OR (oldterm.school_year>NEW.school_year AND oldterm.first_day<=d.last_day))) THEN
      RAISE EXCEPTION 'Class dates overlap an existing school year for this level.';
   END IF;
   prior_start:=d.first_day; prior_end:=d.last_day;
 END LOOP;
 IF TG_OP='UPDATE' THEN
   IF NEW.school_year<>OLD.school_year THEN RAISE EXCEPTION 'School year cannot be renamed.'; END IF;
   FOR key IN SELECT jsonb_object_keys(to_jsonb(NEW)) LOOP
     IF key !~ '^(shs_)?(open|close|start|end)[123]$' THEN CONTINUE; END IF;
     prev:=(to_jsonb(OLD)->>key)::date; proposed:=(to_jsonb(NEW)->>key)::date;
     IF prev IS NOT NULL AND proposed IS DISTINCT FROM prev AND
         (proposed IS NULL OR prev<=today OR proposed<today) THEN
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
CREATE TRIGGER cm_dates BEFORE INSERT OR UPDATE ON school_calendars FOR EACH ROW EXECUTE FUNCTION cm_calendar_dates();
CREATE TRIGGER cm_dates_history AFTER INSERT OR UPDATE ON school_calendars FOR EACH ROW EXECUTE FUNCTION cm_record_dates();

CREATE OR REPLACE FUNCTION cm_semester(s text) RETURNS int LANGUAGE sql IMMUTABLE AS $$
 SELECT CASE WHEN lower(btrim(s)) IN ('1','1st','1st semester','first semester','1st term','first term','term 1') THEN 1
             WHEN lower(btrim(s)) IN ('2','2nd','2nd semester','second semester','2nd term','second term','term 2') THEN 2
             WHEN lower(btrim(s)) IN ('3','3rd','3rd term','third term','term 3') THEN 3 END
$$;
CREATE OR REPLACE FUNCTION cm_period_name(lv text,n int) RETURNS text LANGUAGE sql IMMUTABLE AS $$
 SELECT CASE n WHEN 1 THEN '1st' WHEN 2 THEN '2nd' WHEN 3 THEN '3rd' END
        ||CASE WHEN lv='shs' THEN ' Term' ELSE ' Semester' END
$$;
CREATE OR REPLACE FUNCTION cm_class_level(sy text,sem text,sec text) RETURNS text LANGUAGE sql STABLE AS $$
 SELECT coalesce((
   SELECT p.level::text FROM sections s JOIN academic_programs p ON p.id=s.program_id
    WHERE s.school_year=sy AND s.semester=cm_semester(sem) AND lower(s.name)=lower(sec)
    ORDER BY (s.name=sec) DESC,s.id LIMIT 1
 ),CASE WHEN lower(sem) LIKE '%term%' OR cm_semester(sem)=3 THEN 'shs' ELSE 'college' END)
$$;
CREATE OR REPLACE VIEW cm_level_load AS
 SELECT d.*,cm_class_level(d.school_year,coalesce(c.semester,d.term::text),d.section) AS level
 FROM cm_dashboard_load d LEFT JOIN classes c ON c.id=d.class_id;

-- Establish the transaction year first. The trigger then looks up the actual
-- program for every write so that a client cannot select a more permissive level.
CREATE OR REPLACE FUNCTION cm_require_open_year(sy text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE y school_calendars%ROWTYPE;
BEGIN
 SELECT * INTO y FROM school_calendars WHERE school_year=sy FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Set school year dates on the Dashboard first.'; END IF;
 IF cm_today()>=greatest(y.start1,y.shs_start1) THEN RAISE EXCEPTION 'Both College and SHS curricula are locked for this school year.'; END IF;
 PERFORM set_config('checkmate.school_year',sy,true);
END $$;

CREATE OR REPLACE FUNCTION cm_level_guard(sy text,lv text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE starts date;
BEGIN
 SELECT CASE lv WHEN 'shs' THEN shs_start1 WHEN 'college' THEN start1 END INTO starts
 FROM school_calendars WHERE school_year=sy FOR SHARE;
 IF starts IS NULL THEN RAISE EXCEPTION 'Choose the school year and program on the Dashboard first.'; END IF;
 IF cm_today()>=starts THEN
   RAISE EXCEPTION 'The % curriculum is locked for this school year.',CASE WHEN lv='shs' THEN 'SHS' ELSE 'College' END;
 END IF;
END $$;

CREATE OR REPLACE FUNCTION cm_plan_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE sy text:=nullif(current_setting('checkmate.school_year',true),''); target bigint; yr text; pid bigint; lv text;
BEGIN
 IF TG_TABLE_NAME='academic_programs' THEN
   IF TG_OP='UPDATE' THEN
     PERFORM cm_level_guard(sy,OLD.level);
     IF OLD.level<>NEW.level AND (EXISTS(SELECT FROM curricula WHERE program_id=OLD.id AND NOT is_deleted)
       OR EXISTS(SELECT FROM sections WHERE program_id=OLD.id)) THEN
       RAISE EXCEPTION 'A program with records cannot switch between College and SHS.';
     END IF;
   END IF;
   PERFORM cm_level_guard(sy,NEW.level);
   RETURN NEW;
 ELSIF TG_TABLE_NAME='elective_selections' THEN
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
   NEW.setup_year:=sy; pid:=NEW.program_id;
 ELSE
   target:=NEW.curriculum_id;
 END IF;
 IF target IS NOT NULL THEN
   SELECT setup_year,program_id INTO yr,pid FROM curricula WHERE id=target;
   IF TG_TABLE_NAME<>'elective_selections' AND yr IS NOT NULL AND yr IS DISTINCT FROM sy THEN
     RAISE EXCEPTION 'This draft belongs to a different school year.';
   END IF;
 END IF;
 SELECT level INTO lv FROM academic_programs WHERE id=pid;
 PERFORM cm_level_guard(sy,lv);
 IF TG_TABLE_NAME='curriculum_subjects' THEN
   IF lv='college' AND NEW.term>2 THEN RAISE EXCEPTION 'College has only two semesters.'; END IF;
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS calendar_program_guard ON academic_programs;
CREATE TRIGGER calendar_program_guard BEFORE INSERT OR UPDATE ON academic_programs
 FOR EACH ROW EXECUTE FUNCTION cm_plan_guard();

CREATE OR REPLACE FUNCTION cm_guard_section() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE first_date date; lv text;
BEGIN
 SELECT level INTO lv FROM academic_programs WHERE id=NEW.program_id;
 PERFORM 1 FROM school_calendars WHERE school_year=NEW.school_year FOR SHARE;
 SELECT first_day INTO first_date FROM cm_terms WHERE school_year=NEW.school_year AND term_no=NEW.semester AND level=lv;
 IF first_date IS NULL THEN RAISE EXCEPTION 'Set dates for this period on the Dashboard first.'; END IF;
 IF cm_today()>=first_date THEN RAISE EXCEPTION 'Section setup closed on the first day of this period.'; END IF;
 IF TG_OP='UPDATE' AND EXISTS(SELECT FROM cm_terms t JOIN academic_programs p ON p.level=t.level
    WHERE p.id=OLD.program_id AND t.school_year=OLD.school_year AND t.term_no=OLD.semester AND cm_today()>=t.first_day)
    THEN RAISE EXCEPTION 'This section has already started.'; END IF;
 RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION cm_class_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE term_no int:=cm_semester(NEW.semester); starts date; ends date; authorized boolean; lv text;
BEGIN
 IF TG_OP='UPDATE' THEN
   IF (OLD.section,OLD.school_year,OLD.semester,OLD.subject_id) IS DISTINCT FROM
      (NEW.section,NEW.school_year,NEW.semester,NEW.subject_id) THEN
     RAISE EXCEPTION 'A class cannot be moved to a different subject, section, school year or semester.';
   END IF;
   IF OLD.teacher_id IS NOT DISTINCT FROM NEW.teacher_id THEN RETURN NEW; END IF;
 END IF;

 PERFORM 1 FROM school_calendars WHERE school_year=NEW.school_year FOR SHARE;
 lv:=cm_class_level(NEW.school_year,NEW.semester,NEW.section);
 SELECT t.first_day,t.last_day INTO starts,ends FROM cm_terms t
   WHERE t.school_year=NEW.school_year AND t.term_no=cm_semester(NEW.semester) AND t.level=lv;
 IF starts IS NULL THEN RAISE EXCEPTION 'Set dates for this period on the Dashboard first.'; END IF;
 IF cm_today()>ends THEN RAISE EXCEPTION 'Assignments for a completed period are read-only.'; END IF;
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
    NEW.semester:=cm_period_name(lv,term_no);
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
 SELECT * INTO t FROM cm_terms WHERE school_year=c.school_year AND term_no=cm_semester(c.semester)
   AND level=cm_class_level(c.school_year,c.semester,c.section);
 IF NOT FOUND OR cm_today()>t.last_day THEN RAISE EXCEPTION 'The selected period is unavailable or completed.'; END IF;
 explanation:=btrim(coalesce(explanation,''));
 IF expected IS NOT NULL AND cm_today()>=t.first_day AND explanation='' THEN
    RAISE EXCEPTION 'Enter a reason for this replacement during classes.';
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

