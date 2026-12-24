BEGIN;
SET LOCAL lock_timeout = '8s';
LOCK TABLE users IN ACCESS EXCLUSIVE MODE;
CREATE TEMP TABLE sti_blockers ON COMMIT DROP AS
WITH expected(id, teacher_id_no, login) AS (VALUES
 (2::bigint,'CM-2026-0001','binene.20260001@sti.checkmate.com'),
 (3::bigint,'CM-2026-0002','roronoa.20260002@sti.checkmate.com')
), matched AS (
 SELECT u.id FROM users u JOIN expected e ON e.id=u.id
 WHERE u.role='teacher' AND u.teacher_id_no=e.teacher_id_no
   AND lower(u.email)=e.login AND u.sti_email IS NULL
), teachers AS (
 SELECT id, teacher_id_no, lower(btrim(sti_email)) AS address
 FROM users WHERE role = 'teacher' AND id NOT IN (SELECT id FROM matched)
), review AS (
 SELECT t.id, t.teacher_id_no, t.address,
 CASE
 WHEN coalesce(t.address, '') = '' THEN 'Missing STI email'
 WHEN t.address !~ '^[a-z]+([a-z-]*[a-z])?[.][a-z]+([a-z-]*[a-z])?@malolos[.]sti[.]edu[.]ph$'
   OR length(split_part(t.address,'@',1)) > 64 THEN 'Check teacher format and campus'
 WHEN EXISTS (SELECT 1 FROM teachers x WHERE x.id <> t.id AND x.address=t.address)
   THEN 'Duplicate STI email'
 WHEN EXISTS (SELECT 1 FROM users x WHERE x.id <> t.id
   AND (lower(btrim(x.email))=t.address OR lower(btrim(x.username))=t.address))
   THEN 'Conflicts with an existing login'
 END AS issue FROM teachers t
)
SELECT * FROM review WHERE issue IS NOT NULL
UNION ALL
SELECT e.id,e.teacher_id_no,e.login,'Check ID, teacher number, login and NULL STI email'
FROM expected e WHERE e.id NOT IN (SELECT id FROM matched)
ORDER BY id;
DO $$
BEGIN
 IF EXISTS (SELECT FROM sti_blockers) THEN
   RAISE EXCEPTION 'Migration stopped. Review preflight.sql before changing logins.';
 END IF;
END $$;
ALTER TABLE users DROP CONSTRAINT chk_users_teacher_email_domain,
 DROP CONSTRAINT check_sti_email,
 ADD COLUMN is_test_account boolean NOT NULL DEFAULT false,
 ADD COLUMN setup_digest bytea,
 ADD COLUMN setup_sent_at timestamptz;
-- Local only. The locked preflight checked both IDs, numbers and logins.
UPDATE users SET is_test_account=true, recovery_hash=NULL,
 sti_branch=coalesce(sti_branch,'STI College-Malolos')
WHERE id IN (2,3) AND role='teacher';
UPDATE users SET email=lower(btrim(sti_email)), username=lower(btrim(sti_email)),
 sti_email=lower(btrim(sti_email)), recovery_hash=NULL WHERE role='teacher' AND NOT is_test_account;
ALTER TABLE users ADD CONSTRAINT teacher_sti_login_015 CHECK (
 (is_test_account AND role='teacher' AND teacher_id_no IS NOT NULL
  AND sti_email IS NULL AND setup_digest IS NULL AND recovery_hash IS NULL
  AND ((id=2 AND teacher_id_no='CM-2026-0001' AND lower(email)='binene.20260001@sti.checkmate.com')
    OR (id=3 AND teacher_id_no='CM-2026-0002' AND lower(email)='roronoa.20260002@sti.checkmate.com')))
 OR (NOT is_test_account AND (role <> 'teacher' OR (
 sti_email IS NOT NULL AND email=sti_email AND username=sti_email
 AND length(split_part(email,'@',1)) <= 64
 AND email ~ '^[a-z]+([a-z-]*[a-z])?[.][a-z]+([a-z-]*[a-z])?@malolos[.]sti[.]edu[.]ph$'
 )))), ADD CONSTRAINT check_sti_email CHECK (
 role='teacher' OR sti_email IS NULL OR
 (sti_email=btrim(sti_email) AND sti_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
 AND lower(sti_email)<>lower(email)));
CREATE FUNCTION lock_demo_identity_015() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.is_test_account THEN RAISE EXCEPTION 'New test identities are disabled'; END IF;
 ELSIF NEW.is_test_account IS DISTINCT FROM OLD.is_test_account
    OR (OLD.is_test_account AND
        (NEW.id,NEW.teacher_id_no,NEW.email,NEW.username,NEW.role,NEW.sti_email)
        IS DISTINCT FROM (OLD.id,OLD.teacher_id_no,OLD.email,OLD.username,OLD.role,OLD.sti_email)) THEN
   RAISE EXCEPTION 'Test account identity is fixed';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER lock_demo_identity_015 BEFORE INSERT OR UPDATE ON users
 FOR EACH ROW EXECUTE FUNCTION lock_demo_identity_015();
CREATE UNIQUE INDEX teacher_setup_015 ON users(setup_digest) WHERE setup_digest IS NOT NULL;
CREATE FUNCTION cancel_setup_015() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.password_hash IS DISTINCT FROM OLD.password_hash
 OR NEW.sti_email IS DISTINCT FROM OLD.sti_email
 OR NEW.role IS DISTINCT FROM OLD.role
 OR NEW.is_active IS DISTINCT FROM OLD.is_active
 OR NEW.must_change_password IS DISTINCT FROM OLD.must_change_password THEN
   NEW.setup_digest=NULL;
   NEW.setup_sent_at=NULL;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER cancel_setup_015 BEFORE UPDATE ON users
 FOR EACH ROW EXECUTE FUNCTION cancel_setup_015();
COMMIT;
