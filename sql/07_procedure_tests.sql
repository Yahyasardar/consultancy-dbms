-- =====================================================================
-- 07_procedure_tests.sql : tests for the stored procedures
-- =====================================================================
-- Same format as 06_rule_tests.sql: each test prints PASS or FAIL and
-- everything is rolled back, so the demo data is left untouched.
--   psql -d consultancy -f sql/07_procedure_tests.sql
-- Staff ids in the demo data: 1 admin, 2/3/6 counselors, 4/5 officers.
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

-- documents --------------------------------------------------------------
SELECT pg_temp.expect_ok('sp_upload_document stores a Pending document',
 $q$DO $d$
    DECLARE v_id INTEGER;
    BEGIN
      CALL sp_upload_document(13, 'Passport', 'passport-13.pdf', CURRENT_DATE - 30, CURRENT_DATE + 3000, v_id);
      IF (SELECT verification_status FROM document WHERE document_id = v_id) <> 'Pending' THEN
          RAISE EXCEPTION 'document was not stored as Pending';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_upload_document rejects an expiry before the issue date',
 $q$CALL sp_upload_document(13, 'Passport', 'bad.pdf', CURRENT_DATE - 1, CURRENT_DATE - 10, NULL)$q$,
 'document_dates');

SELECT pg_temp.expect_ok('sp_verify_document verifies a pending document',
 $q$DO $d$ BEGIN
      CALL sp_verify_document(18, 'Verified', 4);
      IF (SELECT verified_by FROM document WHERE document_id = 18) <> 4 THEN
          RAISE EXCEPTION 'verified_by was not set';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_verify_document refuses an expired document (BR5)',
 $q$CALL sp_verify_document(34, 'Verified', 4)$q$, 'BR5');

SELECT pg_temp.expect_error('sp_verify_document refuses a counselor as verifier',
 $q$CALL sp_verify_document(19, 'Verified', 2)$q$, 'processing officers or administrators');

SELECT pg_temp.expect_error('sp_verify_document accepts only Verified or Rejected',
 $q$CALL sp_verify_document(19, 'Pending', 4)$q$, 'Decision must be');

SELECT pg_temp.expect_error('sp_verify_document reports an unknown document',
 $q$CALL sp_verify_document(99999, 'Verified', 4)$q$, 'does not exist');

-- creating and handing over an application -------------------------------
SELECT pg_temp.expect_ok('sp_create_application creates a Draft with its documents',
 $q$DO $d$
    DECLARE v_app INTEGER;
    BEGIN
      CALL sp_create_application(13, 2, 2, 2, v_app);
      IF (SELECT status FROM application WHERE application_id = v_app) <> 'Draft' THEN
          RAISE EXCEPTION 'application is not a Draft';
      END IF;
      IF (SELECT count(*) FROM application_document WHERE application_id = v_app) = 0 THEN
          RAISE EXCEPTION 'no documents were attached';
      END IF;
      IF (SELECT count(*) FROM application_status_history WHERE application_id = v_app) <> 1 THEN
          RAISE EXCEPTION 'creation was not logged';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_create_application: one application per intake (BR2)',
 $q$DO $d$
    DECLARE v_app INTEGER;
    BEGIN
      CALL sp_create_application(14, 2, 2, 2, v_app);
      CALL sp_create_application(14, 2, 2, 2, v_app);
    END $d$$q$, 'BR2');

SELECT pg_temp.expect_error('sp_create_application refuses a closed intake',
 $q$CALL sp_create_application(13, 18, 2, 2, NULL)$q$, 'deadline');

SELECT pg_temp.expect_error('sp_create_application: only counselors and admins create (BR4)',
 $q$CALL sp_create_application(13, 2, 4, 4, NULL)$q$, 'BR4');

SELECT pg_temp.expect_ok('sp_handoff_to_processing moves the draft and logs the remark',
 $q$DO $d$ BEGIN
      CALL sp_handoff_to_processing(8, 4, 2);
      IF (SELECT status FROM application WHERE application_id = 8) <> 'Document Verification' THEN
          RAISE EXCEPTION 'status was not changed';
      END IF;
      IF (SELECT processor_id FROM application WHERE application_id = 8) <> 4 THEN
          RAISE EXCEPTION 'officer was not assigned';
      END IF;
      IF (SELECT remarks FROM application_status_history
           WHERE application_id = 8 ORDER BY history_id DESC LIMIT 1) <> 'Handed over to processing' THEN
          RAISE EXCEPTION 'remark was not logged';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_handoff_to_processing: only the draft''s own counselor (BR4)',
 $q$CALL sp_handoff_to_processing(9, 4, 3)$q$, 'BR4');

SELECT pg_temp.expect_error('sp_handoff_to_processing reports an unknown application',
 $q$CALL sp_handoff_to_processing(99999, 4, 2)$q$, 'does not exist');

-- status changes ---------------------------------------------------------
SELECT pg_temp.expect_error('sp_change_status cannot skip a step (BR3)',
 $q$CALL sp_change_status(9, 'Submitted', 2)$q$, 'BR3');

SELECT pg_temp.expect_error('sp_change_status: only the assigned officer after handoff (BR4)',
 $q$CALL sp_change_status(13, 'Submitted', 5)$q$, 'BR4');

SELECT pg_temp.expect_error('sp_change_status needs verified documents to submit (BR5)',
 $q$CALL sp_change_status(13, 'Submitted', 4)$q$, 'BR5');

SELECT pg_temp.expect_error('sp_change_status needs resolved conditions (BR6)',
 $q$CALL sp_change_status(4, 'Unconditional Offer', 4)$q$, 'BR6');

SELECT pg_temp.expect_error('sp_change_status reports an unknown application',
 $q$CALL sp_change_status(99999, 'Withdrawn', 1)$q$, 'does not exist');

-- offer conditions -------------------------------------------------------
SELECT pg_temp.expect_ok('sp_resolve_condition then sp_change_status clears the offer',
 $q$DO $d$ BEGIN
      CALL sp_resolve_condition(1, 'Met');
      CALL sp_resolve_condition(2, 'Waived');
      CALL sp_change_status(4, 'Unconditional Offer', 4, 'Conditions cleared');
      IF (SELECT status FROM application WHERE application_id = 4) <> 'Unconditional Offer' THEN
          RAISE EXCEPTION 'status was not changed';
      END IF;
      IF (SELECT remarks FROM application_status_history
           WHERE application_id = 4 ORDER BY history_id DESC LIMIT 1) <> 'Conditions cleared' THEN
          RAISE EXCEPTION 'remark was not logged';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_ok('sp_add_offer_condition adds a Pending condition',
 $q$DO $d$
    DECLARE v_id INTEGER;
    BEGIN
      CALL sp_add_offer_condition(10, 'Submit final transcript', CURRENT_DATE + 30, v_id);
      IF (SELECT resolution_status FROM offer_condition WHERE condition_id = v_id) <> 'Pending' THEN
          RAISE EXCEPTION 'condition is not Pending';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_add_offer_condition only in Conditional Offer (BR6)',
 $q$CALL sp_add_offer_condition(8, 'Late condition', CURRENT_DATE + 30, NULL)$q$, 'BR6');

SELECT pg_temp.expect_error('sp_resolve_condition reports an unknown condition',
 $q$CALL sp_resolve_condition(99999, 'Met')$q$, 'does not exist');

-- finance ----------------------------------------------------------------
SELECT pg_temp.expect_ok('sp_record_deposit works from Unconditional Offer (BR7)',
 $q$DO $d$ BEGIN
      CALL sp_record_deposit(5, 500, CURRENT_DATE, 1);
      IF (SELECT deposit_paid_amount FROM application WHERE application_id = 5) <> 500 THEN
          RAISE EXCEPTION 'deposit was not stored';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_record_deposit is refused too early (BR7)',
 $q$CALL sp_record_deposit(9, 500, CURRENT_DATE, 1)$q$, 'BR7');

SELECT pg_temp.expect_error('sp_record_deposit is admin only (BR7)',
 $q$CALL sp_record_deposit(15, 700, CURRENT_DATE, 4)$q$, 'BR7');

SELECT pg_temp.expect_ok('sp_update_commission marks an enrolled application Received',
 $q$DO $d$ BEGIN
      CALL sp_update_commission(14, 'Received', 1);
      IF (SELECT commission_status FROM application WHERE application_id = 14) <> 'Received' THEN
          RAISE EXCEPTION 'commission was not updated';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_update_commission needs an enrolled student (BR7)',
 $q$CALL sp_update_commission(5, 'Pending', 1)$q$, 'BR7');

-- assignment and documents on an application -----------------------------
SELECT pg_temp.expect_ok('sp_reassign_staff lets an admin change the officer',
 $q$DO $d$ BEGIN
      CALL sp_reassign_staff(6, 1, 4);
      IF (SELECT processor_id FROM application WHERE application_id = 6) <> 4 THEN
          RAISE EXCEPTION 'officer was not changed';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_reassign_staff: only an admin changes the counselor',
 $q$CALL sp_reassign_staff(6, 2, NULL, 3)$q$, 'administrator');

SELECT pg_temp.expect_ok('sp_attach_document and sp_detach_document on a draft',
 $q$DO $d$ BEGIN
      CALL sp_attach_document(9, 19, true);
      IF NOT EXISTS (SELECT 1 FROM application_document WHERE application_id = 9 AND document_id = 19) THEN
          RAISE EXCEPTION 'document was not attached';
      END IF;
      CALL sp_detach_document(9, 19);
      IF EXISTS (SELECT 1 FROM application_document WHERE application_id = 9 AND document_id = 19) THEN
          RAISE EXCEPTION 'document was not detached';
      END IF;
    END $d$$q$);

SELECT pg_temp.expect_error('sp_attach_document: the document must belong to the student',
 $q$CALL sp_attach_document(9, 1, true)$q$, 'same student');

SELECT pg_temp.expect_error('sp_attach_document refuses a closed application',
 $q$DO $d$
    DECLARE v_doc INTEGER;
    BEGIN
      CALL sp_upload_document(1, 'CV', 'cv-1.pdf', CURRENT_DATE - 5, NULL, v_doc);
      CALL sp_attach_document(1, v_doc, true);
    END $d$$q$, 'closed application');

SELECT pg_temp.expect_error('sp_detach_document reports a document that is not attached',
 $q$CALL sp_detach_document(9, 19)$q$, 'is not attached');

ROLLBACK;
