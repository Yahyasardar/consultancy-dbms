-- =====================================================================
-- Study Abroad & Education Consultancy Management System
-- CS 341 Database Systems - PostgreSQL implementation
-- 07_procedures.sql : stored procedures for the admission workflow
-- =====================================================================
-- Each procedure runs the same statement the application sends and
-- completes it in one transaction. The business rules (BR1-BR8) stay in
-- the triggers of 02_functions_triggers.sql, so a procedure that breaks
-- a rule raises the same error as a plain UPDATE would.
--
-- Usage:  CALL sp_change_status(4, 'Unconditional Offer', 4, 'Conditions met');
-- p_actor_id is the staff member doing the work and is stored in
-- last_updated_by, which the status history records (BR8).
-- =====================================================================
SET search_path TO consultancy, public;

-- ---------------------------------------------------------------------
-- Student documents
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_upload_document(
    p_student_id    INTEGER,
    p_document_type VARCHAR,
    p_file_path     TEXT,
    p_issue_date    DATE,
    p_expiry_date   DATE    DEFAULT NULL,
    INOUT p_document_id INTEGER DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO document (student_id, document_type, file_path, issue_date, expiry_date)
    VALUES (p_student_id, p_document_type, p_file_path, p_issue_date, p_expiry_date)
    RETURNING document_id INTO p_document_id;
END;
$$;

-- BR4/BR5: verification is done by a processing officer or an admin.
CREATE OR REPLACE PROCEDURE sp_verify_document(
    p_document_id INTEGER,
    p_decision    VARCHAR,
    p_actor_id    INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    IF p_decision NOT IN ('Verified', 'Rejected') THEN
        RAISE EXCEPTION 'Decision must be Verified or Rejected, not %', p_decision;
    END IF;

    UPDATE document
       SET verification_status = p_decision,
           verified_by         = p_actor_id,
           verified_date       = CURRENT_DATE
     WHERE document_id = p_document_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Document % does not exist', p_document_id;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------
-- Applications
-- ---------------------------------------------------------------------

-- Creates the Draft and attaches the student's current valid documents.
-- Rejected and expired documents are skipped; a CNIC is attached as optional.
CREATE OR REPLACE PROCEDURE sp_create_application(
    p_student_id   INTEGER,
    p_intake_id    INTEGER,
    p_counselor_id INTEGER,
    p_actor_id     INTEGER,
    INOUT p_application_id INTEGER DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO application (student_id, intake_id, counselor_id, last_updated_by)
    VALUES (p_student_id, p_intake_id, p_counselor_id, p_actor_id)
    RETURNING application_id INTO p_application_id;

    INSERT INTO application_document (application_id, document_id, is_required)
    SELECT p_application_id, document_id, document_type <> 'CNIC'
      FROM document
     WHERE student_id = p_student_id
       AND verification_status <> 'Rejected'
       AND (expiry_date IS NULL OR expiry_date >= CURRENT_DATE);
END;
$$;

-- BR4: the counselor hands the Draft to a processing officer.
CREATE OR REPLACE PROCEDURE sp_handoff_to_processing(
    p_application_id INTEGER,
    p_processor_id   INTEGER,
    p_actor_id       INTEGER,
    p_remarks        TEXT DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('app.remarks',
                       COALESCE(NULLIF(p_remarks, ''), 'Handed over to processing'), true);

    UPDATE application
       SET processor_id    = p_processor_id,
           status          = 'Document Verification',
           last_updated_by = p_actor_id
     WHERE application_id = p_application_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application % does not exist', p_application_id;
    END IF;

    PERFORM set_config('app.remarks', '', true);
END;
$$;

-- BR3-BR6: every later status change. The triggers decide whether the
-- move is allowed and who may make it.
CREATE OR REPLACE PROCEDURE sp_change_status(
    p_application_id INTEGER,
    p_new_status     VARCHAR,
    p_actor_id       INTEGER,
    p_remarks        TEXT DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('app.remarks', COALESCE(p_remarks, ''), true);

    UPDATE application
       SET status          = p_new_status,
           last_updated_by = p_actor_id
     WHERE application_id = p_application_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application % does not exist', p_application_id;
    END IF;

    PERFORM set_config('app.remarks', '', true);
END;
$$;

-- Admin changes the processing officer and/or the counselor. A NULL
-- argument keeps the current person.
CREATE OR REPLACE PROCEDURE sp_reassign_staff(
    p_application_id INTEGER,
    p_actor_id       INTEGER,
    p_processor_id   INTEGER DEFAULT NULL,
    p_counselor_id   INTEGER DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE application
       SET processor_id    = COALESCE(p_processor_id, processor_id),
           counselor_id    = COALESCE(p_counselor_id, counselor_id),
           last_updated_by = p_actor_id
     WHERE application_id = p_application_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application % does not exist', p_application_id;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_attach_document(
    p_application_id INTEGER,
    p_document_id    INTEGER,
    p_is_required    BOOLEAN DEFAULT TRUE)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO application_document (application_id, document_id, is_required)
    VALUES (p_application_id, p_document_id, p_is_required);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_detach_document(
    p_application_id INTEGER,
    p_document_id    INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM application_document
     WHERE application_id = p_application_id AND document_id = p_document_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Document % is not attached to application %', p_document_id, p_application_id;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------
-- Offer conditions (BR6)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_add_offer_condition(
    p_application_id INTEGER,
    p_description    TEXT,
    p_deadline_date  DATE,
    INOUT p_condition_id INTEGER DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO offer_condition (application_id, condition_description, deadline_date)
    VALUES (p_application_id, p_description, p_deadline_date)
    RETURNING condition_id INTO p_condition_id;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_resolve_condition(
    p_condition_id INTEGER,
    p_status       VARCHAR)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE offer_condition
       SET resolution_status = p_status
     WHERE condition_id = p_condition_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Condition % does not exist', p_condition_id;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------
-- Finance (BR7)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_record_deposit(
    p_application_id INTEGER,
    p_amount         NUMERIC,
    p_paid_date      DATE,
    p_actor_id       INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE application
       SET deposit_paid_amount = p_amount,
           deposit_paid_date   = p_paid_date,
           last_updated_by     = p_actor_id
     WHERE application_id = p_application_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application % does not exist', p_application_id;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_update_commission(
    p_application_id INTEGER,
    p_status         VARCHAR,
    p_actor_id       INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE application
       SET commission_status = p_status,
           last_updated_by   = p_actor_id
     WHERE application_id = p_application_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application % does not exist', p_application_id;
    END IF;
END;
$$;
