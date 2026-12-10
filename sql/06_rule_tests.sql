-- =====================================================================
-- 06_rule_tests.sql : prove that each business rule is enforced
-- =====================================================================
-- Each test attempts an action that must FAIL (or succeed) and prints
-- PASS / FAIL.  Everything runs inside a transaction that is rolled
-- back, so the demo data is left untouched.
--   psql -d consultancy -f sql/06_rule_tests.sql
-- =====================================================================
SET search_path TO consultancy, public;
BEGIN;

CREATE FUNCTION pg_temp.expect_error(p_name TEXT, p_sql TEXT, p_fragment TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE p_sql;
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM ILIKE '%' || p_fragment || '%' THEN
            RAISE NOTICE 'PASS  %  ->  %', p_name, SQLERRM;
        ELSE
            RAISE NOTICE 'FAIL  %  (wrong error: %)', p_name, SQLERRM;
        END IF;
        RETURN;
    END;
    RAISE NOTICE 'FAIL  %  (statement was accepted)', p_name;
END $$;

CREATE FUNCTION pg_temp.expect_ok(p_name TEXT, p_sql TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE p_sql;
    RAISE NOTICE 'PASS  %', p_name;
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'FAIL  %  (%)', p_name, SQLERRM;
END $$;

-- BR1 --------------------------------------------------------------------
SELECT pg_temp.expect_error('BR1 profile needs a qualification',
 $q$INSERT INTO student (first_name, last_name, email, phone_number, highest_qualification, password_hash)
    VALUES ('Test', 'User', 't@mail.test', '+92 300 0000000', NULL, 'x')$q$, 'null value');

SELECT pg_temp.expect_error('BR1 IELTS score must be 0-9',
 $q$INSERT INTO student (first_name, last_name, email, phone_number, highest_qualification, english_test_type, english_test_score, password_hash)
    VALUES ('Test', 'User', 't@mail.test', '+92 300 0000000', 'BS', 'IELTS', 12, 'x')$q$, 'student_test_range');

-- BR2 --------------------------------------------------------------------
SELECT pg_temp.expect_error('BR2 one application per intake',
 $q$INSERT INTO application (student_id, intake_id, counselor_id) VALUES (1, 1, 2)$q$, 'BR2');

SELECT pg_temp.expect_ok('BR2 same student, different intake is allowed',
 $q$INSERT INTO application (student_id, intake_id, counselor_id) VALUES (1, 3, 2)$q$);

SELECT pg_temp.expect_error('Closed intake rejects new applications',
 $q$INSERT INTO application (student_id, intake_id, counselor_id) VALUES (12, 18, 2)$q$, 'deadline');

-- BR3 --------------------------------------------------------------------
SELECT pg_temp.expect_error('BR3 cannot skip from Draft to Submitted',
 $q$UPDATE application SET status = 'Submitted', processor_id = 4, last_updated_by = 2 WHERE application_id = 8$q$, 'BR3');

SELECT pg_temp.expect_error('BR3 cannot jump from Submitted to Enrolled',
 $q$UPDATE application SET status = 'Enrolled', last_updated_by = 5 WHERE application_id = 6$q$, 'BR3');

SELECT pg_temp.expect_error('BR3 terminal status is final',
 $q$UPDATE application SET status = 'Submitted', last_updated_by = 5 WHERE application_id = 3$q$, 'BR3');

SELECT pg_temp.expect_error('BR3 new application must start as Draft',
 $q$INSERT INTO application (student_id, intake_id, counselor_id, status) VALUES (12, 2, 3, 'Submitted')$q$, 'BR3');

-- BR4 --------------------------------------------------------------------
SELECT pg_temp.expect_error('BR4 handoff needs a processing officer',
 $q$UPDATE application SET status = 'Document Verification', last_updated_by = 2 WHERE application_id = 8$q$, 'BR4');

SELECT pg_temp.expect_error('BR4 another counselor cannot hand over the draft',
 $q$UPDATE application SET status = 'Document Verification', processor_id = 4, last_updated_by = 3 WHERE application_id = 8$q$, 'BR4');

SELECT pg_temp.expect_error('BR4 only a processing officer can be assigned',
 $q$UPDATE application SET status = 'Document Verification', processor_id = 3, last_updated_by = 2 WHERE application_id = 8$q$, 'BR4');

SELECT pg_temp.expect_error('BR4 counselor cannot move after handoff',
 $q$UPDATE application SET status = 'Rejected', last_updated_by = 2 WHERE application_id = 6$q$, 'BR4');

SELECT pg_temp.expect_error('BR4 a different officer cannot move it',
 $q$UPDATE application SET status = 'Rejected', last_updated_by = 4 WHERE application_id = 6$q$, 'BR4');

SELECT pg_temp.expect_error('BR4 inactive staff cannot make changes',
 $q$UPDATE application SET status = 'Withdrawn', last_updated_by = 6 WHERE application_id = 8$q$, 'active staff');

SELECT pg_temp.expect_ok('BR4 correct handoff by the owning counselor',
 $q$UPDATE application SET status = 'Document Verification', processor_id = 4, last_updated_by = 2 WHERE application_id = 8$q$);

-- BR5 --------------------------------------------------------------------
SELECT pg_temp.expect_error('BR5 unverified documents block submission',
 $q$UPDATE application SET status = 'Submitted', last_updated_by = 5 WHERE application_id = 7$q$, 'BR5');

SELECT pg_temp.expect_error('BR5 expired document cannot be verified',
 $q$UPDATE document SET verification_status = 'Verified', verified_by = 4
    WHERE student_id = 9 AND document_type = 'Bank Statement'$q$, 'BR5');

SELECT pg_temp.expect_error('BR5 unverified (expired) bank statement blocks submission',
 $q$UPDATE application SET status = 'Submitted', last_updated_by = 4 WHERE application_id = 13$q$, 'BR5');

-- simulate a verified bank statement that expires after the offer
ALTER TABLE document DISABLE TRIGGER trg_document_before_write;
UPDATE document SET expiry_date = CURRENT_DATE - 1
 WHERE student_id = 11 AND document_type = 'Bank Statement';
ALTER TABLE document ENABLE TRIGGER trg_document_before_write;

SELECT pg_temp.expect_error('BR5 expired document blocks Visa Filed',
 $q$UPDATE application SET status = 'Visa Filed', last_updated_by = 4 WHERE application_id = 15$q$, 'expired documents');

SELECT pg_temp.expect_ok('BR5 an expired document can be swapped out after submission',
 $q$DELETE FROM application_document ad USING document d
    WHERE ad.document_id = d.document_id AND ad.application_id = 15 AND d.document_type = 'Bank Statement'$q$);

SELECT pg_temp.expect_error('BR5 valid documents are frozen after submission',
 $q$DELETE FROM application_document WHERE application_id = 6$q$, 'only expired');

SELECT pg_temp.expect_error('BR5 counselors cannot verify documents',
 $q$UPDATE document SET verification_status = 'Verified', verified_by = 2
    WHERE student_id = 4 AND document_type = 'PTE Result'$q$, 'processing officers');

SELECT pg_temp.expect_error('A document cannot be attached to another student''s application',
 $q$INSERT INTO application_document (application_id, document_id)
    SELECT 7, document_id FROM document WHERE student_id = 1 LIMIT 1$q$, 'same student');

-- BR6 --------------------------------------------------------------------
SELECT pg_temp.expect_error('BR6 conditions only on a Conditional Offer',
 $q$INSERT INTO offer_condition (application_id, condition_description, deadline_date)
    VALUES (6, 'Extra condition', CURRENT_DATE + 10)$q$, 'BR6');

SELECT pg_temp.expect_error('BR6 pending conditions block Unconditional Offer',
 $q$UPDATE application SET status = 'Unconditional Offer', last_updated_by = 4 WHERE application_id = 4$q$, 'BR6');

SELECT pg_temp.expect_ok('BR6 resolve both conditions',
 $q$UPDATE offer_condition SET resolution_status = 'Met' WHERE application_id = 4$q$);

SELECT pg_temp.expect_ok('BR6 resolved conditions unlock Unconditional Offer',
 $q$UPDATE application SET status = 'Unconditional Offer', last_updated_by = 4 WHERE application_id = 4$q$);

-- BR7 --------------------------------------------------------------------
SELECT pg_temp.expect_error('BR7 no deposit before Unconditional Offer',
 $q$UPDATE application SET deposit_paid_amount = 1000, deposit_paid_date = CURRENT_DATE, last_updated_by = 1
    WHERE application_id = 6$q$, 'BR7');

SELECT pg_temp.expect_error('BR7 only admin records deposits',
 $q$UPDATE application SET deposit_paid_amount = 1000, deposit_paid_date = CURRENT_DATE, last_updated_by = 4
    WHERE application_id = 5$q$, 'BR7');

SELECT pg_temp.expect_error('BR7 no commission before Enrolled',
 $q$UPDATE application SET commission_status = 'Pending', last_updated_by = 1 WHERE application_id = 2$q$, 'BR7');

SELECT pg_temp.expect_ok('BR7 admin records deposit on Unconditional Offer',
 $q$UPDATE application SET deposit_paid_amount = 2500, deposit_paid_date = CURRENT_DATE, last_updated_by = 1
    WHERE application_id = 5$q$);

SELECT pg_temp.expect_ok('BR7 enrolment makes commission Pending automatically',
 $q$DO $d$ BEGIN
      UPDATE consultancy.application SET status = 'Enrolled', last_updated_by = 5 WHERE application_id = 2;
      IF (SELECT commission_status FROM consultancy.application WHERE application_id = 2) <> 'Pending' THEN
          RAISE EXCEPTION 'commission was not set to Pending';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('BR7 deposit cannot be dated in the future',
 $q$UPDATE application SET deposit_paid_amount = 900, deposit_paid_date = CURRENT_DATE + 30, last_updated_by = 1
    WHERE application_id = 15$q$, 'future');

-- Data sanity --------------------------------------------------------------
SELECT pg_temp.expect_error('Intake deadline must fall in or shortly before the intake year',
 $q$INSERT INTO intake (program_id, intake_season, intake_year, application_deadline)
    VALUES (1, 'Spring', 2028, DATE '2020-01-01')$q$, 'intake_deadline_year');

SELECT pg_temp.expect_error('BR6 condition deadline cannot be in the past',
 $q$INSERT INTO offer_condition (application_id, condition_description, deadline_date)
    VALUES (10, 'Late condition', CURRENT_DATE - 1)$q$, 'already passed');

-- BR8 --------------------------------------------------------------------
SELECT pg_temp.expect_ok('BR8 every status change is logged',
 $q$DO $d$ BEGIN
      IF (SELECT new_status FROM consultancy.application_status_history
           WHERE application_id = 2 ORDER BY history_id DESC LIMIT 1) <> 'Enrolled' THEN
          RAISE EXCEPTION 'last history row is not Enrolled';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('BR8 history cannot be edited',
 $q$UPDATE application_status_history SET changed_by = 1 WHERE history_id = 1$q$, 'BR8');

SELECT pg_temp.expect_error('BR8 history cannot be deleted',
 $q$DELETE FROM application_status_history WHERE history_id = 1$q$, 'BR8');

ROLLBACK;
