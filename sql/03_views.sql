-- =====================================================================
-- 03_views.sql : reporting views used by staff screens and the admin
-- =====================================================================
SET search_path TO consultancy, public;

-- ---------------------------------------------------------------------
-- One row per application with every name a screen needs
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_application_overview AS
SELECT a.application_id,
       a.status,
       fn_status_rank(a.status)                    AS status_rank,
       s.student_id,
       s.first_name || ' ' || s.last_name          AS student_name,
       s.email                                     AS student_email,
       u.university_id,
       u.name                                      AS university_name,
       u.country,
       p.program_id,
       p.program_name,
       p.degree_level,
       p.tuition_fee,
       i.intake_id,
       i.intake_season || ' ' || i.intake_year     AS intake_label,
       i.application_deadline,
       a.counselor_id,
       c.first_name || ' ' || c.last_name          AS counselor_name,
       a.processor_id,
       po.first_name || ' ' || po.last_name        AS processor_name,
       a.created_date,
       a.submission_date,
       a.deposit_paid_amount,
       a.deposit_paid_date,
       a.commission_status,
       (SELECT MAX(h.changed_at) FROM application_status_history h
         WHERE h.application_id = a.application_id) AS last_status_change,
       (SELECT COUNT(*) FROM offer_condition oc
         WHERE oc.application_id = a.application_id
           AND oc.resolution_status = 'Pending')    AS pending_conditions
FROM application a
JOIN student s     ON s.student_id    = a.student_id
JOIN intake i      ON i.intake_id     = a.intake_id
JOIN program p     ON p.program_id    = i.program_id
JOIN university u  ON u.university_id = p.university_id
JOIN staff c       ON c.staff_id      = a.counselor_id
LEFT JOIN staff po ON po.staff_id     = a.processor_id;

-- ---------------------------------------------------------------------
-- BR5: documents that have expired or expire within 30 days,
-- with the open applications that rely on them
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_expiring_documents AS
SELECT d.document_id,
       d.student_id,
       s.first_name || ' ' || s.last_name AS student_name,
       d.document_type,
       d.issue_date,
       d.expiry_date,
       d.expiry_date - CURRENT_DATE       AS days_left,
       CASE WHEN d.expiry_date < CURRENT_DATE THEN 'Expired'
            ELSE 'Expiring soon' END      AS alert,
       d.verification_status,
       (SELECT string_agg('#' || a.application_id || ' ' || a.status, ', ' ORDER BY a.application_id)
          FROM application_document ad
          JOIN application a ON a.application_id = ad.application_id
         WHERE ad.document_id = d.document_id
           AND fn_status_rank(a.status) BETWEEN 1 AND 6) AS open_applications
FROM document d
JOIN student s ON s.student_id = d.student_id
WHERE d.expiry_date IS NOT NULL
  AND d.expiry_date <= CURRENT_DATE + 30;

-- ---------------------------------------------------------------------
-- BR6: unresolved offer conditions
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_pending_conditions AS
SELECT oc.condition_id,
       oc.application_id,
       v.student_id,
       v.student_name,
       v.university_name,
       v.program_name,
       v.counselor_id,
       v.processor_id,
       v.processor_name,
       oc.condition_description,
       oc.deadline_date,
       oc.deadline_date - CURRENT_DATE AS days_left
FROM offer_condition oc
JOIN v_application_overview v ON v.application_id = oc.application_id
WHERE oc.resolution_status = 'Pending';

-- ---------------------------------------------------------------------
-- Open intakes whose deadline is within 60 days, with draft workload
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_upcoming_deadlines AS
SELECT i.intake_id,
       u.name AS university_name,
       p.program_name,
       p.degree_level,
       i.intake_season || ' ' || i.intake_year AS intake_label,
       i.application_deadline,
       i.application_deadline - CURRENT_DATE AS days_left,
       COUNT(a.application_id) FILTER (WHERE a.status IN ('Draft', 'Document Verification')) AS unsubmitted_applications
FROM intake i
JOIN program p    ON p.program_id = i.program_id
JOIN university u ON u.university_id = p.university_id
LEFT JOIN application a ON a.intake_id = i.intake_id
WHERE i.application_deadline BETWEEN CURRENT_DATE AND CURRENT_DATE + 60
GROUP BY i.intake_id, u.name, p.program_name, p.degree_level, i.intake_season, i.intake_year, i.application_deadline;

-- ---------------------------------------------------------------------
-- Admin: conversion rates per counselor
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_counselor_conversion AS
SELECT st.staff_id,
       st.first_name || ' ' || st.last_name AS counselor_name,
       COUNT(a.application_id)                                               AS total_applications,
       COUNT(a.application_id) FILTER (WHERE a.submission_date IS NOT NULL)  AS submitted,
       COUNT(a.application_id) FILTER (WHERE EXISTS (
           SELECT 1 FROM application_status_history h
            WHERE h.application_id = a.application_id
              AND h.new_status IN ('Conditional Offer', 'Unconditional Offer')))  AS offers,
       COUNT(a.application_id) FILTER (WHERE a.status = 'Enrolled')          AS enrolled,
       ROUND(100.0 * COUNT(a.application_id) FILTER (WHERE a.status = 'Enrolled')
             / NULLIF(COUNT(a.application_id), 0), 1)                        AS enrolment_rate_pct
FROM staff st
LEFT JOIN application a ON a.counselor_id = st.staff_id
WHERE st.role = 'Counselor'
GROUP BY st.staff_id, st.first_name, st.last_name;

-- ---------------------------------------------------------------------
-- Admin: average days spent in each pipeline stage (from the history log)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_stage_durations AS
WITH stages AS (
    SELECT h.application_id,
           h.new_status AS stage,
           h.changed_at AS entered_at,
           LEAD(h.changed_at) OVER (PARTITION BY h.application_id ORDER BY h.changed_at, h.history_id) AS left_at
    FROM application_status_history h
)
SELECT stage,
       fn_status_rank(stage)                                            AS stage_order,
       COUNT(*)                                                         AS completed_count,
       ROUND(AVG(EXTRACT(EPOCH FROM (left_at - entered_at)) / 86400)::NUMERIC, 1) AS avg_days,
       ROUND(MAX(EXTRACT(EPOCH FROM (left_at - entered_at)) / 86400)::NUMERIC, 1) AS max_days
FROM stages
WHERE left_at IS NOT NULL
GROUP BY stage;

-- ---------------------------------------------------------------------
-- Admin: deposits and commissions (BR7)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_finance AS
SELECT v.application_id,
       v.student_name,
       v.university_name,
       v.program_name,
       v.status,
       v.tuition_fee,
       v.deposit_paid_amount,
       v.deposit_paid_date,
       u.commission_percentage,
       ROUND(v.tuition_fee * u.commission_percentage / 100, 2) AS commission_amount,
       v.commission_status
FROM v_application_overview v
JOIN university u ON u.university_id = v.university_id
WHERE v.status IN ('Unconditional Offer', 'Visa Filed', 'Enrolled')
   OR v.deposit_paid_amount IS NOT NULL;
