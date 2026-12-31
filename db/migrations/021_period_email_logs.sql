-- Requires 020_result_email_preview.sql. No grade or assessment log changes.
BEGIN;
CREATE TABLE IF NOT EXISTS public.period_email_logs (
 id bigserial PRIMARY KEY,
 class_id bigint NOT NULL REFERENCES public.classes(id) ON DELETE CASCADE,
 student_id bigint NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
 grading_period text NOT NULL CHECK(grading_period IN ('prelims','midterm','pre_finals','finals')),
 test_mode boolean NOT NULL,
 report_digest bytea NOT NULL,
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','sent','failed','needs_review')),
 last_attempt_at timestamptz NOT NULL DEFAULT now(),
 sent_at timestamptz,
 error_message text,
 UNIQUE(class_id,student_id,grading_period,test_mode,report_digest)
);
CREATE UNIQUE INDEX IF NOT EXISTS period_email_unconfirmed_idx
 ON public.period_email_logs(class_id,student_id,grading_period,test_mode)
 WHERE status IN ('pending','needs_review');
COMMIT;
