-- =====================================================================
-- 05_queries.sql : sample queries, one per use case
-- =====================================================================
SET search_path TO consultancy, public;

-- Q1 (Counselor) Open intakes for Master's programs in the UK, soonest deadline first
SELECT u.name AS university, p.program_name, i.intake_season, i.intake_year,
       i.application_deadline, p.tuition_fee
FROM intake i
JOIN program p    ON p.program_id = i.program_id
JOIN university u ON u.university_id = p.university_id
WHERE u.country = 'United Kingdom'
  AND p.degree_level = 'Master'
  AND i.application_deadline >= CURRENT_DATE
ORDER BY i.application_deadline;

-- Q2 (Counselor) Students with no application yet (follow-up list)
SELECT s.student_id, s.first_name || ' ' || s.last_name AS student, s.phone_number, s.registration_date
FROM student s
WHERE NOT EXISTS (SELECT 1 FROM application a WHERE a.student_id = s.student_id)
ORDER BY s.registration_date;

-- Q3 (Counselor) Number of applications per student and how many are still active
SELECT s.first_name || ' ' || s.last_name AS student,
       COUNT(a.application_id) AS applications,
       COUNT(a.application_id) FILTER (WHERE fn_status_rank(a.status) BETWEEN 1 AND 6) AS active
FROM student s
LEFT JOIN application a ON a.student_id = s.student_id
GROUP BY s.student_id, s.first_name, s.last_name
ORDER BY applications DESC, student;

-- Q4 (Processing officer) My queue: assigned applications that are still moving
SELECT application_id, student_name, university_name, program_name, intake_label, status, pending_conditions
FROM v_application_overview
WHERE processor_id = 4
  AND status_rank BETWEEN 2 AND 6
ORDER BY status_rank, application_deadline;

-- Q5 (Processing officer) Applications that cannot be submitted yet and why (BR5)
SELECT a.application_id,
       s.first_name || ' ' || s.last_name AS student,
       string_agg(d.document_type || ': ' ||
                  CASE WHEN d.expiry_date < CURRENT_DATE THEN 'expired'
                       ELSE lower(d.verification_status) END, ', ') AS blocking_documents
FROM application a
JOIN student s               ON s.student_id = a.student_id
JOIN application_document ad ON ad.application_id = a.application_id AND ad.is_required
JOIN document d              ON d.document_id = ad.document_id
WHERE a.status = 'Document Verification'
  AND (d.verification_status <> 'Verified' OR d.expiry_date < CURRENT_DATE)
GROUP BY a.application_id, s.first_name, s.last_name;

-- Q6 (Processing officer) Documents expired or expiring within 30 days (BR5)
SELECT student_name, document_type, expiry_date, days_left, alert, open_applications
FROM v_expiring_documents
WHERE open_applications IS NOT NULL
ORDER BY days_left;

-- Q7 (Processing officer) Unresolved offer conditions due in the next 30 days (BR6)
SELECT application_id, student_name, university_name, condition_description, deadline_date, days_left
FROM v_pending_conditions
WHERE days_left <= 30
ORDER BY deadline_date;

-- Q8 (Student) Full status timeline of one student's applications (BR8)
SELECT v.application_id, v.university_name, v.program_name,
       h.old_status, h.new_status, h.changed_at::DATE AS changed_on,
       st.first_name || ' ' || st.last_name AS changed_by, h.remarks
FROM v_application_overview v
JOIN application_status_history h ON h.application_id = v.application_id
JOIN staff st                     ON st.staff_id = h.changed_by
WHERE v.student_id = 3
ORDER BY v.application_id, h.changed_at, h.history_id;

-- Q9 (Admin) Pipeline snapshot: applications per status
SELECT status, COUNT(*) AS applications
FROM application
GROUP BY status
ORDER BY MIN(fn_status_rank(status)) = 0, MIN(fn_status_rank(status));

-- Q10 (Admin) Counselor conversion rates
SELECT * FROM v_counselor_conversion ORDER BY enrolment_rate_pct DESC NULLS LAST;

-- Q11 (Admin) Average days spent in each stage
SELECT stage, completed_count, avg_days, max_days
FROM v_stage_durations
ORDER BY stage_order = 0, stage_order;

-- Q12 (Admin) Workload per processing officer
SELECT st.first_name || ' ' || st.last_name AS officer,
       COUNT(a.application_id) FILTER (WHERE fn_status_rank(a.status) BETWEEN 2 AND 6) AS active,
       COUNT(a.application_id) FILTER (WHERE fn_status_rank(a.status) IN (0, 7))        AS closed
FROM staff st
LEFT JOIN application a ON a.processor_id = st.staff_id
WHERE st.role = 'Processing Officer' AND st.is_active
GROUP BY st.staff_id, st.first_name, st.last_name;

-- Q13 (Admin) Revenue: commission expected and received per university (BR7)
SELECT university_name,
       COUNT(*) FILTER (WHERE status = 'Enrolled')                                    AS enrolled,
       COALESCE(SUM(commission_amount) FILTER (WHERE commission_status = 'Pending'), 0)  AS commission_pending,
       COALESCE(SUM(commission_amount) FILTER (WHERE commission_status = 'Received'), 0) AS commission_received,
       COALESCE(SUM(deposit_paid_amount), 0)                                          AS deposits_collected
FROM v_finance
GROUP BY university_name
ORDER BY SUM(commission_amount) DESC NULLS LAST, university_name;

-- Q14 (Admin) Most popular destinations among all applications
SELECT u.country, COUNT(*) AS applications,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS share_pct
FROM application a
JOIN intake i     ON i.intake_id = a.intake_id
JOIN program p    ON p.program_id = i.program_id
JOIN university u ON u.university_id = p.university_id
GROUP BY u.country
ORDER BY applications DESC;

-- Q15 (Admin) Students whose English score is above the average of everyone who took the same test
SELECT s.first_name || ' ' || s.last_name AS student, s.english_test_type, s.english_test_score
FROM student s
WHERE s.english_test_score > (SELECT AVG(s2.english_test_score)
                              FROM student s2
                              WHERE s2.english_test_type = s.english_test_type)
ORDER BY s.english_test_type, s.english_test_score DESC;
