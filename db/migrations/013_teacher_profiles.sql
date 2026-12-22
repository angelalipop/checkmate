-- Replacement 013 for databases through migration 012.
BEGIN;
ALTER TABLE users
  ADD COLUMN sti_email varchar(254),
  ADD COLUMN sti_branch varchar(120),
  ADD COLUMN registered_name_corrected_at timestamptz,
  ADD CONSTRAINT check_sti_email CHECK (sti_email IS NULL OR
    (sti_email = btrim(sti_email) AND sti_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     AND lower(sti_email) <> lower(email))),
  ADD CONSTRAINT check_sti_branch CHECK (sti_branch IS NULL OR btrim(sti_branch) <> '');

-- A later admin edit must not grant another self-service correction.
CREATE FUNCTION preserve_name_correction_013() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.registered_name_corrected_at IS NOT NULL
     AND NEW.registered_name_corrected_at IS DISTINCT FROM OLD.registered_name_corrected_at THEN
    RAISE EXCEPTION 'A name correction has already been recorded';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER preserve_name_correction_013 BEFORE UPDATE OF registered_name_corrected_at
ON users FOR EACH ROW EXECUTE FUNCTION preserve_name_correction_013();
COMMIT;