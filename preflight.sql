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
