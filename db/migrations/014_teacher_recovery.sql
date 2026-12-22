BEGIN;
CREATE UNIQUE INDEX users_teacher_sti_email_014 ON users (lower(btrim(sti_email))) WHERE role = 'teacher' AND sti_email IS NOT NULL;
ALTER TABLE users
  ADD COLUMN recovery_hash text,
  ADD COLUMN recovery_sent_at timestamptz,
  ADD COLUMN recovery_attempts integer NOT NULL DEFAULT 0,
  ADD COLUMN recovery_window timestamptz,
  ADD COLUMN recovery_count integer NOT NULL DEFAULT 0;

-- Cancel outstanding codes on password, destination or access changes.
CREATE FUNCTION invalidate_teacher_code_014() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.password_hash IS DISTINCT FROM OLD.password_hash
     OR NEW.sti_email IS DISTINCT FROM OLD.sti_email
     OR NEW.is_active IS DISTINCT FROM OLD.is_active
     OR NEW.role IS DISTINCT FROM OLD.role
     OR NEW.must_change_password IS DISTINCT FROM OLD.must_change_password THEN
    NEW.recovery_hash := NULL;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER invalidate_teacher_code_014 BEFORE UPDATE ON users
FOR EACH ROW EXECUTE FUNCTION invalidate_teacher_code_014();
COMMIT;