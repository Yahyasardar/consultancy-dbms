-- =====================================================================
-- 02_functions_triggers.sql : business rules BR2-BR8 enforced in the DB
-- =====================================================================
-- Every rule that a CHECK constraint cannot express (because it depends
-- on another row or another table) is enforced here with a trigger, so
-- the rules hold no matter which client writes to the database.
-- Error messages start with the rule number (e.g. 'BR5: ...') so the
-- application can show them directly to the user.
-- =====================================================================

SET search_path TO consultancy, public;

-- ---------------------------------------------------------------------
-- BR3: the allowed status transitions (the only place they are defined)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_is_valid_transition(p_from VARCHAR, p_to VARCHAR)
RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE AS $$
    SELECT (p_from, p_to) IN (VALUES
        ('Draft',                 'Document Verification'),
        ('Draft',                 'Withdrawn'),
        ('Document Verification', 'Submitted'),
        ('Document Verification', 'Withdrawn'),
        ('Submitted',             'Conditional Offer'),
        ('Submitted',             'Unconditional Offer'),
        ('Submitted',             'Rejected'),
        ('Submitted',             'Withdrawn'),
        ('Conditional Offer',     'Unconditional Offer'),
        ('Conditional Offer',     'Rejected'),          -- conditions not met
        ('Conditional Offer',     'Offer Declined'),
        ('Conditional Offer',     'Withdrawn'),
        ('Unconditional Offer',   'Visa Filed'),
        ('Unconditional Offer',   'Offer Declined'),
        ('Unconditional Offer',   'Withdrawn'),
        ('Visa Filed',            'Enrolled'),
        ('Visa Filed',            'Visa Refused'),
        ('Visa Filed',            'Withdrawn')
    );
$$;

-- Next statuses reachable from a given status (used by the web app).
CREATE OR REPLACE FUNCTION fn_next_statuses(p_from VARCHAR)
RETURNS SETOF VARCHAR
LANGUAGE sql IMMUTABLE AS $$
    SELECT s FROM unnest(ARRAY['Document Verification', 'Submitted', 'Conditional Offer',
                               'Unconditional Offer', 'Visa Filed', 'Enrolled', 'Rejected',
                               'Offer Declined', 'Visa Refused', 'Withdrawn']::VARCHAR[]) AS s
    WHERE fn_is_valid_transition(p_from, s);
$$;

-- Position of a status in the main pipeline (terminal outcomes = 0).
CREATE OR REPLACE FUNCTION fn_status_rank(p_status VARCHAR)
RETURNS INT
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE p_status
        WHEN 'Draft' THEN 1 WHEN 'Document Verification' THEN 2 WHEN 'Submitted' THEN 3
        WHEN 'Conditional Offer' THEN 4 WHEN 'Unconditional Offer' THEN 5
        WHEN 'Visa Filed' THEN 6 WHEN 'Enrolled' THEN 7 ELSE 0 END;
$$;

-- Role of an active staff member (NULL if inactive or unknown).
CREATE OR REPLACE FUNCTION fn_staff_role(p_staff_id INT)
RETURNS VARCHAR
LANGUAGE sql STABLE AS $$
    SELECT role FROM staff WHERE staff_id = p_staff_id AND is_active;
$$;

-- =====================================================================
-- APPLICATION : BEFORE INSERT
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_application_before_insert()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_deadline DATE;
BEGIN
    NEW.last_updated_by := COALESCE(NEW.last_updated_by, NEW.counselor_id);

    IF fn_staff_role(NEW.counselor_id) IS DISTINCT FROM 'Counselor' THEN
        RAISE EXCEPTION 'BR4: the counselor of an application must be an active counselor';
    END IF;
    IF fn_staff_role(NEW.last_updated_by) NOT IN ('Counselor', 'Admin')
       OR fn_staff_role(NEW.last_updated_by) IS NULL THEN
        RAISE EXCEPTION 'BR4: only counselors and administrators can create applications';
    END IF;

    -- every application starts as a Draft with no processing officer and no money
    IF NEW.status <> 'Draft' THEN
        RAISE EXCEPTION 'BR3: a new application must start in Draft (got %)', NEW.status;
    END IF;
    IF NEW.processor_id IS NOT NULL THEN
        RAISE EXCEPTION 'BR4: a processing officer is assigned at handoff, not at creation';
    END IF;
    IF NEW.deposit_paid_amount IS NOT NULL OR NEW.commission_status <> 'Not Due' THEN
        RAISE EXCEPTION 'BR7: deposits and commission cannot be recorded on a new application';
    END IF;

    -- BR2: friendlier message than the unique-constraint error
    IF EXISTS (SELECT 1 FROM application
               WHERE student_id = NEW.student_id AND intake_id = NEW.intake_id) THEN
        RAISE EXCEPTION 'BR2: this student already has an application for this intake';
    END IF;

    -- the intake must still be open
    SELECT application_deadline INTO v_deadline FROM intake WHERE intake_id = NEW.intake_id;
    IF v_deadline < CURRENT_DATE THEN
        RAISE EXCEPTION 'The application deadline for this intake passed on %', v_deadline;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_application_before_insert
BEFORE INSERT ON application
FOR EACH ROW EXECUTE FUNCTION fn_application_before_insert();

-- =====================================================================
-- APPLICATION : BEFORE UPDATE  (BR3, BR4, BR5, BR6, BR7)
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_application_before_update()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_role          VARCHAR;
    v_bad_docs      TEXT;
    v_required_cnt  INT;
    v_pending_cnt   INT;
    v_commission    NUMERIC;
BEGIN
    v_role := fn_staff_role(NEW.last_updated_by);
    IF v_role IS NULL THEN
        RAISE EXCEPTION 'Every change must be made by an active staff member (last_updated_by)';
    END IF;

    -- ---- fixed relationships -------------------------------------------------
    IF NEW.student_id <> OLD.student_id OR NEW.intake_id <> OLD.intake_id THEN
        RAISE EXCEPTION 'BR2: the student and intake of an application cannot be changed';
    END IF;
    IF NEW.counselor_id <> OLD.counselor_id THEN
        IF v_role <> 'Admin' THEN
            RAISE EXCEPTION 'Only an administrator can change the counselor of an application';
        END IF;
        IF fn_staff_role(NEW.counselor_id) IS DISTINCT FROM 'Counselor' THEN
            RAISE EXCEPTION 'The new counselor must be an active counselor';
        END IF;
    END IF;

    -- ---- BR4: processing officer assignment ---------------------------------
    IF NEW.processor_id IS DISTINCT FROM OLD.processor_id THEN
        IF NEW.processor_id IS NULL THEN
            RAISE EXCEPTION 'BR4: a processing officer cannot be removed once assigned';
        END IF;
        IF fn_staff_role(NEW.processor_id) IS DISTINCT FROM 'Processing Officer' THEN
            RAISE EXCEPTION 'BR4: the assigned staff member must be an active processing officer';
        END IF;
        IF v_role = 'Processing Officer' THEN
            RAISE EXCEPTION 'BR4: processing officers cannot assign applications';
        END IF;
        IF v_role = 'Counselor' AND (OLD.status <> 'Draft' OR NEW.last_updated_by <> OLD.counselor_id) THEN
            RAISE EXCEPTION 'BR4: a counselor can only assign an officer when handing over their own draft';
        END IF;
    END IF;

    -- ---- status change ------------------------------------------------------
    IF NEW.status <> OLD.status THEN

        -- BR3: fixed order, no skipping, terminal states are final
        IF NOT fn_is_valid_transition(OLD.status, NEW.status) THEN
            RAISE EXCEPTION 'BR3: an application cannot move from "%" to "%"', OLD.status, NEW.status;
        END IF;

        -- BR4: who may move the application
        IF OLD.status = 'Draft' THEN
            IF v_role = 'Processing Officer' THEN
                RAISE EXCEPTION 'BR4: a draft is handed over by its counselor or an administrator';
            END IF;
            IF v_role = 'Counselor' AND NEW.last_updated_by <> OLD.counselor_id THEN
                RAISE EXCEPTION 'BR4: only the counselor who created this draft can hand it over';
            END IF;
            IF NEW.status = 'Document Verification' AND NEW.processor_id IS NULL THEN
                RAISE EXCEPTION 'BR4: assign a processing officer when handing over the application';
            END IF;
        ELSE
            IF v_role = 'Counselor' THEN
                RAISE EXCEPTION 'BR4: after handoff only processing officers and administrators can change the status';
            END IF;
            IF v_role = 'Processing Officer' AND NEW.last_updated_by <> NEW.processor_id THEN
                RAISE EXCEPTION 'BR4: only the processing officer assigned to this application can change its status';
            END IF;
        END IF;

        -- BR5: all required documents attached and verified before submission
        IF NEW.status = 'Submitted' THEN
            SELECT COUNT(*) INTO v_required_cnt
            FROM application_document
            WHERE application_id = NEW.application_id AND is_required;

            IF v_required_cnt = 0 THEN
                RAISE EXCEPTION 'BR5: attach the required documents before submitting';
            END IF;

            SELECT string_agg(d.document_type || ' (' || d.verification_status || ')', ', ')
              INTO v_bad_docs
            FROM application_document ad
            JOIN document d ON d.document_id = ad.document_id
            WHERE ad.application_id = NEW.application_id
              AND ad.is_required
              AND d.verification_status <> 'Verified';

            IF v_bad_docs IS NOT NULL THEN
                RAISE EXCEPTION 'BR5: required documents are not verified: %', v_bad_docs;
            END IF;

            NEW.submission_date := CURRENT_DATE;
        END IF;

        -- BR5: no expired attached document at submission or visa filing
        IF NEW.status IN ('Submitted', 'Visa Filed') THEN
            SELECT string_agg(d.document_type || ' (expired ' || to_char(d.expiry_date, 'DD Mon YYYY') || ')', ', ')
              INTO v_bad_docs
            FROM application_document ad
            JOIN document d ON d.document_id = ad.document_id
            WHERE ad.application_id = NEW.application_id
              AND d.expiry_date < CURRENT_DATE;

            IF v_bad_docs IS NOT NULL THEN
                RAISE EXCEPTION 'BR5: cannot move to % with expired documents: %', NEW.status, v_bad_docs;
            END IF;
        END IF;

        -- BR6: every condition resolved before an unconditional offer
        IF OLD.status = 'Conditional Offer' AND NEW.status = 'Unconditional Offer' THEN
            SELECT COUNT(*) INTO v_pending_cnt
            FROM offer_condition
            WHERE application_id = NEW.application_id
              AND resolution_status NOT IN ('Met', 'Waived');

            IF v_pending_cnt > 0 THEN
                RAISE EXCEPTION 'BR6: % offer condition(s) are still unresolved', v_pending_cnt;
            END IF;
        END IF;
    END IF;

    -- ---- BR7: deposit only from Unconditional Offer onward, by an admin --------
    IF NEW.deposit_paid_amount IS DISTINCT FROM OLD.deposit_paid_amount
       OR NEW.deposit_paid_date IS DISTINCT FROM OLD.deposit_paid_date THEN
        IF v_role <> 'Admin' THEN
            RAISE EXCEPTION 'BR7: only administrators record deposits';
        END IF;
        IF NEW.deposit_paid_date > CURRENT_DATE THEN
            RAISE EXCEPTION 'BR7: a deposit cannot be dated in the future (%)', NEW.deposit_paid_date;
        END IF;
        IF NEW.status NOT IN ('Unconditional Offer', 'Visa Filed', 'Enrolled') THEN
            RAISE EXCEPTION 'BR7: a deposit can only be recorded from Unconditional Offer onward (status is %)', NEW.status;
        END IF;
    END IF;

    -- ---- BR7: commission only once Enrolled --------------------------------
    IF NEW.commission_status <> OLD.commission_status THEN
        IF NEW.status <> 'Enrolled' THEN
            RAISE EXCEPTION 'BR7: commission is recorded only when the student is Enrolled';
        END IF;
        IF OLD.status = 'Enrolled' AND v_role <> 'Admin' THEN
            RAISE EXCEPTION 'BR7: only administrators update commission';
        END IF;
    END IF;

    -- on enrolment, commission becomes due if the university pays one
    IF NEW.status = 'Enrolled' AND OLD.status <> 'Enrolled' AND NEW.commission_status = 'Not Due' THEN
        SELECT u.commission_percentage INTO v_commission
        FROM intake i
        JOIN program p    ON p.program_id = i.program_id
        JOIN university u ON u.university_id = p.university_id
        WHERE i.intake_id = NEW.intake_id;

        IF v_commission > 0 THEN
            NEW.commission_status := 'Pending';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_application_before_update
BEFORE UPDATE ON application
FOR EACH ROW EXECUTE FUNCTION fn_application_before_update();

-- =====================================================================
-- BR8 : log every status change (and the creation) to the history table
-- The client can pass a remark with:  SET LOCAL app.remarks = '...';
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_application_log_status()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' OR NEW.status <> OLD.status THEN
        INSERT INTO application_status_history (application_id, old_status, new_status, changed_by, remarks)
        VALUES (NEW.application_id,
                CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE OLD.status END,
                NEW.status,
                NEW.last_updated_by,
                NULLIF(current_setting('app.remarks', TRUE), ''));
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_application_log_status
AFTER INSERT OR UPDATE OF status ON application
FOR EACH ROW EXECUTE FUNCTION fn_application_log_status();

-- History is an audit log: rows can be added but never changed or removed.
CREATE OR REPLACE FUNCTION fn_history_append_only()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'BR8: the status history is append-only';
END;
$$;

CREATE TRIGGER trg_history_append_only
BEFORE UPDATE OR DELETE ON application_status_history
FOR EACH ROW EXECUTE FUNCTION fn_history_append_only();

-- =====================================================================
-- DOCUMENT : verification rules
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_document_before_write()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    -- a re-uploaded file (new path or dates) must be verified again
    IF TG_OP = 'UPDATE'
       AND (NEW.file_path <> OLD.file_path
            OR NEW.issue_date <> OLD.issue_date
            OR NEW.expiry_date IS DISTINCT FROM OLD.expiry_date)
       AND NEW.verification_status = OLD.verification_status THEN
        NEW.verification_status := 'Pending';
        NEW.verified_by := NULL;
        NEW.verified_date := NULL;
    END IF;

    IF NEW.verification_status <> 'Pending'
       AND (TG_OP = 'INSERT' OR NEW.verification_status <> OLD.verification_status) THEN
        IF fn_staff_role(NEW.verified_by) NOT IN ('Processing Officer', 'Admin')
           OR fn_staff_role(NEW.verified_by) IS NULL THEN
            RAISE EXCEPTION 'Documents are verified by processing officers or administrators';
        END IF;
        IF NEW.verification_status = 'Verified' AND NEW.expiry_date < CURRENT_DATE THEN
            RAISE EXCEPTION 'BR5: an expired document (expired %) cannot be verified', NEW.expiry_date;
        END IF;
        NEW.verified_date := COALESCE(NEW.verified_date, CURRENT_DATE);
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_document_before_write
BEFORE INSERT OR UPDATE ON document
FOR EACH ROW EXECUTE FUNCTION fn_document_before_write();

-- =====================================================================
-- APPLICATION_DOCUMENT : only the student's own documents, only on open applications
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_appdoc_before_insert()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_app_student INT;
    v_doc_student INT;
    v_status      VARCHAR;
BEGIN
    SELECT student_id, status INTO v_app_student, v_status
    FROM application WHERE application_id = NEW.application_id;

    SELECT student_id INTO v_doc_student
    FROM document WHERE document_id = NEW.document_id;

    IF v_app_student <> v_doc_student THEN
        RAISE EXCEPTION 'A document can only be attached to an application of the same student';
    END IF;
    IF fn_status_rank(v_status) = 0 OR v_status = 'Enrolled' THEN
        RAISE EXCEPTION 'Documents cannot be attached to a closed application (%)', v_status;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_appdoc_before_insert
BEFORE INSERT ON application_document
FOR EACH ROW EXECUTE FUNCTION fn_appdoc_before_insert();

-- Once submitted, the document set sent to the university is frozen,
-- except that an expired document may be swapped for a fresh one
-- (e.g. a new bank statement before the visa is filed).
CREATE OR REPLACE FUNCTION fn_appdoc_before_delete()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_status VARCHAR;
    v_expiry DATE;
BEGIN
    SELECT status INTO v_status FROM application WHERE application_id = OLD.application_id;
    SELECT expiry_date INTO v_expiry FROM document WHERE document_id = OLD.document_id;
    -- v_status is NULL when the whole application is being deleted (cascade)
    IF v_status NOT IN ('Draft', 'Document Verification')
       AND NOT (COALESCE(v_expiry < CURRENT_DATE, FALSE) AND fn_status_rank(v_status) BETWEEN 3 AND 6) THEN
        RAISE EXCEPTION 'BR5: after submission only expired documents can be detached (status is %)', v_status;
    END IF;
    RETURN OLD;
END;
$$;

CREATE TRIGGER trg_appdoc_before_delete
BEFORE DELETE ON application_document
FOR EACH ROW EXECUTE FUNCTION fn_appdoc_before_delete();

-- =====================================================================
-- OFFER_CONDITION : BR6
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_condition_before_write()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_status VARCHAR;
BEGIN
    SELECT status INTO v_status FROM application WHERE application_id = NEW.application_id;

    IF TG_OP = 'INSERT' THEN
        IF v_status <> 'Conditional Offer' THEN
            RAISE EXCEPTION 'BR6: conditions can only be added while the application is a Conditional Offer (status is %)', v_status;
        END IF;
        IF NEW.resolution_status <> 'Pending' THEN
            RAISE EXCEPTION 'BR6: a new condition starts as Pending';
        END IF;
        IF NEW.deadline_date < CURRENT_DATE THEN
            RAISE EXCEPTION 'BR6: the condition deadline (%) has already passed', NEW.deadline_date;
        END IF;
    ELSE
        IF NEW.application_id <> OLD.application_id THEN
            RAISE EXCEPTION 'A condition cannot be moved to another application';
        END IF;
        IF NEW.resolution_status <> OLD.resolution_status THEN
            IF v_status <> 'Conditional Offer' THEN
                RAISE EXCEPTION 'BR6: conditions can only be resolved while the application is a Conditional Offer';
            END IF;
            NEW.resolved_date := CASE WHEN NEW.resolution_status = 'Pending' THEN NULL
                                      ELSE COALESCE(NEW.resolved_date, CURRENT_DATE) END;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_condition_before_write
BEFORE INSERT OR UPDATE ON offer_condition
FOR EACH ROW EXECUTE FUNCTION fn_condition_before_write();

-- =====================================================================
-- Authentication helpers (bcrypt via pgcrypto)
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_hash_password(p_plain TEXT)
RETURNS TEXT
LANGUAGE sql VOLATILE AS $$
    SELECT public.crypt(p_plain, public.gen_salt('bf', 8));
$$;

CREATE OR REPLACE FUNCTION fn_staff_login(p_email TEXT, p_password TEXT)
RETURNS TABLE (staff_id INT, first_name VARCHAR, last_name VARCHAR, role VARCHAR)
LANGUAGE sql STABLE AS $$
    SELECT s.staff_id, s.first_name, s.last_name, s.role
    FROM staff s
    WHERE lower(s.email) = lower(p_email)
      AND s.is_active
      AND s.password_hash = public.crypt(p_password, s.password_hash);
$$;

CREATE OR REPLACE FUNCTION fn_student_login(p_email TEXT, p_password TEXT)
RETURNS TABLE (student_id INT, first_name VARCHAR, last_name VARCHAR)
LANGUAGE sql STABLE AS $$
    SELECT s.student_id, s.first_name, s.last_name
    FROM student s
    WHERE lower(s.email) = lower(p_email)
      AND s.password_hash = public.crypt(p_password, s.password_hash);
$$;
