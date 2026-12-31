-- Apply after 009, 010, 011. No existing email log is changed.
BEGIN;
CREATE TABLE IF NOT EXISTS public.email_test_logs (
  id BIGSERIAL PRIMARY KEY,
  student_id BIGINT NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  exam_id BIGINT NOT NULL REFERENCES public.exams(id) ON DELETE CASCADE,
  recipient_email VARCHAR(255) NOT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','sent','failed','needs_review')),
  sent_at TIMESTAMPTZ,
  error_message TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (student_id,exam_id)
);
-- Store an opaque, short-lived confirmation and a digest only.
CREATE TABLE IF NOT EXISTS public.result_email_previews (
  ticket TEXT PRIMARY KEY,
  actor_id BIGINT NOT NULL,
  snapshot BYTEA NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL DEFAULT NOW() + INTERVAL '5 minutes'
);
CREATE INDEX IF NOT EXISTS result_email_previews_expiry
  ON public.result_email_previews(expires_at);
COMMIT;
