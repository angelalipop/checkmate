BEGIN;
SET LOCAL lock_timeout = '8s';
ALTER TABLE users
 ADD COLUMN bulk_until timestamptz,
 ADD COLUMN bulk_attempt text,
 ADD COLUMN bulk_message text,
 ADD COLUMN bulk_checked timestamptz,
 ADD COLUMN bulk_status text CHECK (bulk_status IN
 ('sending','submitted','delayed','failed','delivered','unconfirmed','verify address'));
CREATE INDEX bulk_pending_016 ON users(bulk_checked NULLS FIRST)
 WHERE bulk_message IS NOT NULL AND must_change_password;
CREATE FUNCTION guard_bulk_invite_016() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NOT NEW.must_change_password OR NEW.is_test_account OR NEW.role <> 'teacher' THEN
   NEW.bulk_until=NULL;
   NEW.bulk_status=NULL;
   NEW.bulk_attempt=NULL;
   NEW.bulk_message=NULL;
   NEW.bulk_checked=NULL;
 ELSIF OLD.bulk_until IS NOT NULL AND
      (NEW.sti_email IS DISTINCT FROM OLD.sti_email OR NEW.is_active IS DISTINCT FROM OLD.is_active
       OR NEW.setup_digest IS NOT NULL) THEN
   NEW.bulk_until='epoch';
   NEW.bulk_status=CASE WHEN NEW.setup_digest IS NOT NULL THEN NULL ELSE 'verify address' END;
   NEW.bulk_attempt=NULL;
   NEW.bulk_message=NULL;
   NEW.bulk_checked=NULL;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_bulk_invite_016 BEFORE UPDATE ON users
 FOR EACH ROW EXECUTE FUNCTION guard_bulk_invite_016();
COMMIT;
