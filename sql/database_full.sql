-- =====================================================================
-- Study Abroad & Education Consultancy Management System
-- CS 341 Database Systems - complete database script (PostgreSQL 14+)
-- =====================================================================
-- Builds everything in one run: schema, triggers and functions, views,
-- stored procedures and demo data.
--
--   createdb consultancy
--   psql -d consultancy -f database_full.sql
--
-- The script drops and recreates the "consultancy" schema, so it can be
-- run again at any time. It needs the pgcrypto extension (included with
-- the standard PostgreSQL installation).
-- The business-rule tests are in 06_rule_tests.sql and
-- 07_procedure_tests.sql and are run separately.
--
-- GENERATED FILE: edit the numbered files and run  npm run db:bundle
-- =====================================================================


-- =====================================================================
-- Study Abroad & Education Consultancy Management System
-- CS 341 Database Systems - PostgreSQL implementation
-- 01_schema.sql : tables, keys and declarative constraints
-- =====================================================================
-- Ten tables: the eight entities from the ER model plus
-- application_document (M:N Application-Document) and
-- application_status_history (BR8 audit log).
-- =====================================================================

DROP SCHEMA IF EXISTS consultancy CASCADE;
CREATE SCHEMA consultancy;
SET search_path TO consultancy, public;

-- pgcrypto gives crypt()/gen_salt() for bcrypt password hashes.
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;

-- ---------------------------------------------------------------------
-- STAFF : counselors, processing officers and administrators
-- ---------------------------------------------------------------------
CREATE TABLE staff (
    staff_id        SERIAL       PRIMARY KEY,
    first_name      VARCHAR(50)  NOT NULL,
    last_name       VARCHAR(50)  NOT NULL,
    email           VARCHAR(120) NOT NULL UNIQUE,
    password_hash   TEXT         NOT NULL,
    role            VARCHAR(20)  NOT NULL
                    CHECK (role IN ('Counselor', 'Processing Officer', 'Admin')),
    is_active       BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT staff_email_format CHECK (email LIKE '%_@_%._%')
);

-- ---------------------------------------------------------------------
-- STUDENT : BR1 - a profile needs name, contact details and qualification
-- ---------------------------------------------------------------------
CREATE TABLE student (
    student_id            SERIAL       PRIMARY KEY,
    first_name            VARCHAR(50)  NOT NULL,
    last_name             VARCHAR(50)  NOT NULL,
    email                 VARCHAR(120) NOT NULL UNIQUE,
    phone_number          VARCHAR(20)  NOT NULL,
    highest_qualification VARCHAR(60)  NOT NULL,
    previous_institution  VARCHAR(120),
    aggregate_score       NUMERIC(5,2) CHECK (aggregate_score BETWEEN 0 AND 100),
    english_test_type     VARCHAR(10)
                          CHECK (english_test_type IN ('IELTS', 'TOEFL', 'PTE', 'Duolingo')),
    english_test_score    NUMERIC(5,1) CHECK (english_test_score >= 0),
    password_hash         TEXT         NOT NULL,
    registration_date     DATE         NOT NULL DEFAULT CURRENT_DATE,
    CONSTRAINT student_email_format CHECK (email LIKE '%_@_%._%'),
    -- a test score only makes sense together with its test type
    CONSTRAINT student_test_pair CHECK ((english_test_type IS NULL) = (english_test_score IS NULL)),
    -- score ranges per test
    CONSTRAINT student_test_range CHECK (
        english_test_type IS NULL
        OR (english_test_type = 'IELTS'    AND english_test_score BETWEEN 0 AND 9)
        OR (english_test_type = 'TOEFL'    AND english_test_score BETWEEN 0 AND 120)
        OR (english_test_type = 'PTE'      AND english_test_score BETWEEN 10 AND 90)
        OR (english_test_type = 'Duolingo' AND english_test_score BETWEEN 10 AND 160)
    )
);

-- ---------------------------------------------------------------------
-- UNIVERSITY
-- ---------------------------------------------------------------------
CREATE TABLE university (
    university_id          SERIAL       PRIMARY KEY,
    name                   VARCHAR(150) NOT NULL UNIQUE,
    country                VARCHAR(60)  NOT NULL,
    city                   VARCHAR(60)  NOT NULL,
    partner_status         VARCHAR(12)  NOT NULL DEFAULT 'Non-Partner'
                           CHECK (partner_status IN ('Partner', 'Non-Partner')),
    commission_percentage  NUMERIC(5,2) NOT NULL DEFAULT 0
                           CHECK (commission_percentage BETWEEN 0 AND 100),
    -- only partner universities pay commission
    CONSTRAINT university_commission_partner
        CHECK (partner_status = 'Partner' OR commission_percentage = 0)
);

-- ---------------------------------------------------------------------
-- PROGRAM : University offers Program (1:N, Program total)
-- ---------------------------------------------------------------------
CREATE TABLE program (
    program_id     SERIAL        PRIMARY KEY,
    university_id  INT           NOT NULL REFERENCES university(university_id) ON DELETE RESTRICT,
    program_name   VARCHAR(150)  NOT NULL,
    degree_level   VARCHAR(20)   NOT NULL
                   CHECK (degree_level IN ('Foundation', 'Diploma', 'Bachelor', 'Master', 'PhD')),
    tuition_fee    NUMERIC(12,2) NOT NULL CHECK (tuition_fee > 0),
    UNIQUE (university_id, program_name, degree_level)
);

-- ---------------------------------------------------------------------
-- INTAKE : Program has Intake (1:N, Intake total)
-- ---------------------------------------------------------------------
CREATE TABLE intake (
    intake_id             SERIAL      PRIMARY KEY,
    program_id            INT         NOT NULL REFERENCES program(program_id) ON DELETE RESTRICT,
    intake_season         VARCHAR(10) NOT NULL
                          CHECK (intake_season IN ('Spring', 'Summer', 'Fall', 'Winter')),
    intake_year           INT         NOT NULL CHECK (intake_year BETWEEN 2000 AND 2100),
    application_deadline  DATE        NOT NULL,
    UNIQUE (program_id, intake_season, intake_year),
    -- the deadline falls in the intake year or up to two years before it
    CONSTRAINT intake_deadline_year
        CHECK (EXTRACT(YEAR FROM application_deadline) BETWEEN intake_year - 2 AND intake_year)
);

-- ---------------------------------------------------------------------
-- APPLICATION
--   Student has Application (1:N)            student_id   NOT NULL
--   Counselor initiates Application (1:N)    counselor_id NOT NULL
--   Processing officer processes (1:N)       processor_id NULL until handoff
--   Intake applied for by Application (1:N)  intake_id    NOT NULL
-- ---------------------------------------------------------------------
CREATE TABLE application (
    application_id       SERIAL        PRIMARY KEY,
    student_id           INT           NOT NULL REFERENCES student(student_id) ON DELETE RESTRICT,
    intake_id            INT           NOT NULL REFERENCES intake(intake_id)   ON DELETE RESTRICT,
    counselor_id         INT           NOT NULL REFERENCES staff(staff_id)     ON DELETE RESTRICT,
    processor_id         INT                    REFERENCES staff(staff_id)     ON DELETE RESTRICT,
    status               VARCHAR(25)   NOT NULL DEFAULT 'Draft'
                         CHECK (status IN ('Draft', 'Document Verification', 'Submitted',
                                           'Conditional Offer', 'Unconditional Offer',
                                           'Visa Filed', 'Enrolled',
                                           'Rejected', 'Offer Declined', 'Visa Refused', 'Withdrawn')),
    created_date         TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    submission_date      DATE,
    deposit_paid_amount  NUMERIC(12,2) CHECK (deposit_paid_amount > 0),
    deposit_paid_date    DATE,
    commission_status    VARCHAR(10)   NOT NULL DEFAULT 'Not Due'
                         CHECK (commission_status IN ('Not Due', 'Pending', 'Received')),
    last_updated_by      INT           NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,

    -- BR2: only one application per student per intake
    CONSTRAINT application_one_per_intake UNIQUE (student_id, intake_id),
    -- deposit amount and date are recorded together
    CONSTRAINT application_deposit_pair
        CHECK ((deposit_paid_amount IS NULL) = (deposit_paid_date IS NULL)),
    -- BR4: past Draft, a processing officer must be assigned
    CONSTRAINT application_processor_after_handoff
        CHECK (processor_id IS NOT NULL OR status IN ('Draft', 'Withdrawn')),
    -- a submitted application carries its submission date
    CONSTRAINT application_submission_date
        CHECK (submission_date IS NOT NULL
               OR status IN ('Draft', 'Document Verification', 'Withdrawn')),
    -- counselor and processing officer are two different people
    CONSTRAINT application_distinct_staff CHECK (processor_id IS NULL OR processor_id <> counselor_id)
);

-- ---------------------------------------------------------------------
-- DOCUMENT : Student uploads Document (1:N); Staff verifies Document (1:N)
-- ---------------------------------------------------------------------
CREATE TABLE document (
    document_id          SERIAL       PRIMARY KEY,
    student_id           INT          NOT NULL REFERENCES student(student_id) ON DELETE CASCADE,
    document_type        VARCHAR(30)  NOT NULL
                         CHECK (document_type IN ('Passport', 'CNIC', 'IELTS Result', 'TOEFL Result',
                                                  'PTE Result', 'Transcript', 'Degree Certificate',
                                                  'Bank Statement', 'Recommendation Letter',
                                                  'Statement of Purpose', 'CV', 'Other')),
    file_path            VARCHAR(255) NOT NULL,
    issue_date           DATE         NOT NULL,
    expiry_date          DATE,                      -- empty for documents that never expire
    verification_status  VARCHAR(10)  NOT NULL DEFAULT 'Pending'
                         CHECK (verification_status IN ('Pending', 'Verified', 'Rejected')),
    verified_by          INT          REFERENCES staff(staff_id) ON DELETE RESTRICT,
    verified_date        DATE,
    uploaded_date        DATE         NOT NULL DEFAULT CURRENT_DATE,
    CONSTRAINT document_dates CHECK (expiry_date IS NULL OR expiry_date > issue_date),
    CONSTRAINT document_issue_not_future CHECK (issue_date <= uploaded_date),
    -- a decision (Verified/Rejected) always records who made it and when
    CONSTRAINT document_verifier_pair CHECK (
        (verification_status = 'Pending' AND verified_by IS NULL AND verified_date IS NULL)
        OR (verification_status <> 'Pending' AND verified_by IS NOT NULL AND verified_date IS NOT NULL)
    )
);

-- ---------------------------------------------------------------------
-- OFFER_CONDITION : Application has condition (1:N)
-- ---------------------------------------------------------------------
CREATE TABLE offer_condition (
    condition_id           SERIAL      PRIMARY KEY,
    application_id         INT         NOT NULL REFERENCES application(application_id) ON DELETE CASCADE,
    condition_description  TEXT        NOT NULL CHECK (length(trim(condition_description)) > 0),
    resolution_status      VARCHAR(10) NOT NULL DEFAULT 'Pending'
                           CHECK (resolution_status IN ('Pending', 'Met', 'Waived', 'Not Met')),
    deadline_date          DATE        NOT NULL,
    resolved_date          DATE,
    CONSTRAINT condition_resolved_pair
        CHECK ((resolution_status = 'Pending') = (resolved_date IS NULL))
);

-- ---------------------------------------------------------------------
-- APPLICATION_DOCUMENT : Application attaches Document (M:N)
-- ---------------------------------------------------------------------
CREATE TABLE application_document (
    application_id  INT     NOT NULL REFERENCES application(application_id) ON DELETE CASCADE,
    document_id     INT     NOT NULL REFERENCES document(document_id)       ON DELETE RESTRICT,
    is_required     BOOLEAN NOT NULL DEFAULT TRUE,
    attached_date   DATE    NOT NULL DEFAULT CURRENT_DATE,
    PRIMARY KEY (application_id, document_id)
);

-- ---------------------------------------------------------------------
-- APPLICATION_STATUS_HISTORY : BR8 - every status change, who and when
-- ---------------------------------------------------------------------
CREATE TABLE application_status_history (
    history_id      SERIAL      PRIMARY KEY,
    application_id  INT         NOT NULL REFERENCES application(application_id) ON DELETE CASCADE,
    old_status      VARCHAR(25),                 -- NULL for the creation row
    new_status      VARCHAR(25) NOT NULL,
    changed_by      INT         NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    changed_at      TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    remarks         TEXT
);

-- ---------------------------------------------------------------------
-- Indexes on foreign keys and frequent filters
-- ---------------------------------------------------------------------
CREATE INDEX idx_program_university      ON program(university_id);
CREATE INDEX idx_intake_program          ON intake(program_id);
CREATE INDEX idx_intake_deadline         ON intake(application_deadline);
CREATE INDEX idx_application_student     ON application(student_id);
CREATE INDEX idx_application_intake      ON application(intake_id);
CREATE INDEX idx_application_counselor   ON application(counselor_id);
CREATE INDEX idx_application_processor   ON application(processor_id);
CREATE INDEX idx_application_status      ON application(status);
CREATE INDEX idx_document_student        ON document(student_id);
CREATE INDEX idx_document_expiry         ON document(expiry_date) WHERE expiry_date IS NOT NULL;
CREATE INDEX idx_condition_application   ON offer_condition(application_id);
CREATE INDEX idx_appdoc_document         ON application_document(document_id);
CREATE INDEX idx_history_application     ON application_status_history(application_id, changed_at);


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


-- =====================================================================
-- 04_seed.sql : realistic demo data
-- =====================================================================
-- All dates are relative to CURRENT_DATE so the expiry alerts and
-- deadline warnings look right whenever the demo is run.
-- Applications are NOT inserted with their final status: each one is
-- created as a Draft and walked through the pipeline with UPDATEs, so
-- every trigger (BR3-BR8) checks the seed data as it is loaded and the
-- status history is produced by the BR8 trigger itself.
--
-- Demo password for every account: password123
-- =====================================================================
SET search_path TO consultancy, public;

-- ---------------------------------------------------------------------
-- Staff  (ids 1-6 in insertion order)
-- ---------------------------------------------------------------------
INSERT INTO staff (first_name, last_name, email, password_hash, role) VALUES
 ('Nadia',  'Malik',   'admin@consultancy.test',   fn_hash_password('password123'), 'Admin'),               -- 1
 ('Bilal',  'Ahmed',   'bilal@consultancy.test',   fn_hash_password('password123'), 'Counselor'),           -- 2
 ('Hira',   'Qureshi', 'hira@consultancy.test',    fn_hash_password('password123'), 'Counselor'),           -- 3
 ('Usman',  'Tariq',   'usman@consultancy.test',   fn_hash_password('password123'), 'Processing Officer'),  -- 4
 ('Zainab', 'Hussain', 'zainab@consultancy.test',  fn_hash_password('password123'), 'Processing Officer'),  -- 5
 ('Faraz',  'Ali',     'faraz@consultancy.test',   fn_hash_password('password123'), 'Counselor');           -- 6 (deactivated below)

-- ---------------------------------------------------------------------
-- Universities, programs, intakes  (fees in USD; commission rates illustrative)
-- ---------------------------------------------------------------------
INSERT INTO university (name, country, city, partner_status, commission_percentage) VALUES
 ('University of Manchester',       'United Kingdom', 'Manchester',  'Partner',     12.00),  -- 1
 ('University of Toronto',          'Canada',         'Toronto',     'Non-Partner',  0.00),  -- 2
 ('Monash University',              'Australia',      'Melbourne',   'Partner',     15.00),  -- 3
 ('Technical University of Munich', 'Germany',        'Munich',      'Non-Partner',  0.00),  -- 4
 ('Arizona State University',       'United States',  'Tempe',       'Partner',     10.00),  -- 5
 ('University of Glasgow',          'United Kingdom', 'Glasgow',     'Partner',     12.50),  -- 6
 ('Taylor''s University',           'Malaysia',       'Subang Jaya', 'Partner',     18.00);  -- 7

INSERT INTO program (university_id, program_name, degree_level, tuition_fee) VALUES
 (1, 'MSc Data Science',                         'Master',     36500),  -- 1
 (1, 'BSc Computer Science',                     'Bachelor',   34000),  -- 2
 (2, 'MEng Electrical and Computer Engineering', 'Master',     48000),  -- 3
 (3, 'Master of Business Administration',        'Master',     54000),  -- 4
 (3, 'Bachelor of Information Technology',       'Bachelor',   39000),  -- 5
 (4, 'MSc Informatics',                          'Master',      6500),  -- 6
 (5, 'MS Computer Science',                      'Master',     35000),  -- 7
 (5, 'BS Business Administration',               'Bachelor',   33000),  -- 8
 (6, 'MSc Finance',                              'Master',     34500),  -- 9
 (6, 'MSc Software Engineering',                 'Master',     33000),  -- 10
 (7, 'Bachelor of Software Engineering',         'Bachelor',    9500),  -- 11
 (7, 'Foundation in Computing',                  'Foundation',  4800);  -- 12

-- Fall 2026 intakes are created open, used for the enrolled students,
-- then closed at the end of this script (their deadline moves into the past).
INSERT INTO intake (program_id, intake_season, intake_year, application_deadline) VALUES
 ( 1, 'Fall',   2026, CURRENT_DATE + 10),   -- 1  (closed below)
 ( 1, 'Fall',   2027, CURRENT_DATE + 150),  -- 2
 ( 2, 'Fall',   2027, CURRENT_DATE + 170),  -- 3
 ( 3, 'Fall',   2027, CURRENT_DATE + 120),  -- 4
 ( 4, 'Spring', 2027, CURRENT_DATE + 25),   -- 5
 ( 4, 'Fall',   2027, CURRENT_DATE + 160),  -- 6
 ( 5, 'Summer', 2027, CURRENT_DATE + 75),   -- 7
 ( 6, 'Fall',   2026, CURRENT_DATE + 10),   -- 8  (closed below)
 ( 6, 'Spring', 2027, CURRENT_DATE + 14),   -- 9
 ( 7, 'Spring', 2027, CURRENT_DATE + 40),   -- 10
 ( 7, 'Fall',   2027, CURRENT_DATE + 140),  -- 11
 ( 8, 'Fall',   2027, CURRENT_DATE + 180),  -- 12
 ( 9, 'Fall',   2026, CURRENT_DATE + 10),   -- 13 (closed below)
 ( 9, 'Fall',   2027, CURRENT_DATE + 130),  -- 14
 (10, 'Spring', 2027, CURRENT_DATE + 30),   -- 15
 (11, 'Spring', 2027, CURRENT_DATE + 55),   -- 16
 (12, 'Spring', 2027, CURRENT_DATE + 50),   -- 17
 ( 5, 'Spring', 2026, DATE '2026-01-20');   -- 18 (already closed)

-- ---------------------------------------------------------------------
-- Students  (ids 1-14; 13 and 14 have no applications yet)
-- ---------------------------------------------------------------------
INSERT INTO student (first_name, last_name, email, phone_number, highest_qualification,
                     previous_institution, aggregate_score, english_test_type, english_test_score,
                     password_hash, registration_date) VALUES
 ('Ali',    'Raza',     'ali.raza@mail.test',     '+92 300 1112233', 'BS Computer Science',     'FAST NUCES Karachi',   78.50, 'IELTS',    7.5, fn_hash_password('password123'), CURRENT_DATE - 400),
 ('Fatima', 'Noor',     'fatima.noor@mail.test',  '+92 321 2223344', 'BBA',                     'IBA Karachi',          82.00, 'IELTS',    7.0, fn_hash_password('password123'), CURRENT_DATE - 380),
 ('Hamza',  'Sheikh',   'hamza.sheikh@mail.test', '+92 333 3334455', 'BE Electrical',           'NED University',       74.20, 'IELTS',    6.5, fn_hash_password('password123'), CURRENT_DATE - 200),
 ('Mariam', 'Javed',    'mariam.javed@mail.test', '+92 345 4445566', 'BBA',                     'SZABIST Karachi',      69.00, 'PTE',     65.0, fn_hash_password('password123'), CURRENT_DATE - 120),
 ('Usama',  'Khalid',   'usama.khalid@mail.test', '+92 301 5556677', 'BS Software Engineering', 'Bahria University',    71.40, 'TOEFL',  98.0, fn_hash_password('password123'), CURRENT_DATE - 30),
 ('Sana',   'Iqbal',    'sana.iqbal@mail.test',   '+92 302 6667788', 'BS Computer Science',     'LUMS',                 85.10, 'IELTS',    8.0, fn_hash_password('password123'), CURRENT_DATE - 210),
 ('Omar',   'Farooq',   'omar.farooq@mail.test',  '+92 303 7778899', 'BS Data Science',         'FAST NUCES Lahore',    76.00, 'IELTS',    7.0, fn_hash_password('password123'), CURRENT_DATE - 390),
 ('Ayesha', 'Siddiqui', 'ayesha.s@mail.test',     '+92 304 8889900', 'Intermediate (FSc)',      'DJ Science College',   88.00, 'Duolingo',115.0, fn_hash_password('password123'), CURRENT_DATE - 90),
 ('Danish', 'Mehmood',  'danish.m@mail.test',     '+92 305 9990011', 'BS Computer Science',     'UIT University',       72.30, 'IELTS',    6.5, fn_hash_password('password123'), CURRENT_DATE - 75),
 ('Zara',   'Khan',     'zara.khan@mail.test',    '+92 306 1231234', 'BS Accounting & Finance', 'IBA Karachi',          80.40, 'IELTS',    7.5, fn_hash_password('password123'), CURRENT_DATE - 420),
 ('Taha',   'Abbasi',   'taha.abbasi@mail.test',  '+92 307 3213213', 'O/A Levels',              'Karachi Grammar School',79.00, NULL,    NULL, fn_hash_password('password123'), CURRENT_DATE - 100),
 ('Laiba',  'Aslam',    'laiba.aslam@mail.test',  '+92 308 4564564', 'BBA',                     'Habib University',     77.70, 'IELTS',    7.0, fn_hash_password('password123'), CURRENT_DATE - 10),
 ('Hassan', 'Mirza',    'hassan.mirza@mail.test', '+92 309 7897897', 'BS Economics',            'LUMS',                 73.60, 'IELTS',    6.5, fn_hash_password('password123'), CURRENT_DATE - 5),
 ('Noor',   'Fatima',   'noor.fatima@mail.test',  '+92 310 1471471', 'BS Biotechnology',        'Aga Khan University',  81.20, NULL,     NULL, fn_hash_password('password123'), CURRENT_DATE - 2);

-- ---------------------------------------------------------------------
-- Seed helpers (temporary, disappear at the end of the session)
-- ---------------------------------------------------------------------
-- add a document; p_valid_days NULL = never expires; p_verifier NULL = Pending
CREATE FUNCTION pg_temp.add_doc(p_student INT, p_type TEXT, p_issued_days_ago INT,
                                p_valid_days INT, p_verifier INT)
RETURNS INT LANGUAGE plpgsql AS $$
DECLARE v_id INT;
BEGIN
    INSERT INTO consultancy.document (student_id, document_type, file_path, issue_date, expiry_date, uploaded_date)
    VALUES (p_student, p_type,
            'seed/student' || p_student || '_' || replace(lower(p_type), ' ', '_') || '.pdf',
            CURRENT_DATE - p_issued_days_ago,
            CASE WHEN p_valid_days IS NULL THEN NULL ELSE CURRENT_DATE - p_issued_days_ago + p_valid_days END,
            CURRENT_DATE - LEAST(p_issued_days_ago, 20))
    RETURNING document_id INTO v_id;

    IF p_verifier IS NOT NULL THEN
        UPDATE consultancy.document
           SET verification_status = 'Verified', verified_by = p_verifier
         WHERE document_id = v_id;
    END IF;
    RETURN v_id;
END $$;

CREATE FUNCTION pg_temp.new_app(p_student INT, p_intake INT, p_counselor INT)
RETURNS INT LANGUAGE plpgsql AS $$
DECLARE v_id INT;
BEGIN
    PERFORM set_config('app.remarks', 'Draft created by counselor', TRUE);
    INSERT INTO consultancy.application (student_id, intake_id, counselor_id, last_updated_by)
    VALUES (p_student, p_intake, p_counselor, p_counselor)
    RETURNING application_id INTO v_id;
    RETURN v_id;
END $$;

-- attach every document of the student to the application as required
CREATE FUNCTION pg_temp.attach_all(p_app INT)
RETURNS VOID LANGUAGE sql AS $$
    INSERT INTO consultancy.application_document (application_id, document_id, is_required)
    SELECT a.application_id, d.document_id, d.document_type <> 'CNIC'
    FROM consultancy.application a
    JOIN consultancy.document d ON d.student_id = a.student_id
    WHERE a.application_id = p_app
      AND d.verification_status <> 'Rejected';
$$;

CREATE FUNCTION pg_temp.handoff(p_app INT, p_processor INT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('app.remarks', 'Handed over to processing', TRUE);
    UPDATE consultancy.application
       SET processor_id = p_processor, status = 'Document Verification', last_updated_by = counselor_id
     WHERE application_id = p_app;
END $$;

CREATE FUNCTION pg_temp.move(p_app INT, p_status TEXT, p_by INT, p_remarks TEXT DEFAULT NULL)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('app.remarks', COALESCE(p_remarks, ''), TRUE);
    UPDATE consultancy.application
       SET status = p_status, last_updated_by = p_by
     WHERE application_id = p_app;
END $$;

-- ---------------------------------------------------------------------
-- Documents, applications and pipeline history
-- ---------------------------------------------------------------------
DO $$
DECLARE
    a INT;
    c INT;
BEGIN
    -- standard documents for every student (verifier: officer 4 or 5)
    -- passport 10y, CNIC 10y, transcript no expiry, English test 2y, bank statement 28 days
    PERFORM pg_temp.add_doc( 1, 'Passport',      700, 3650, 4);
    PERFORM pg_temp.add_doc( 1, 'Transcript',    500, NULL, 4);
    PERFORM pg_temp.add_doc( 1, 'IELTS Result',  450,  730, 4);
    PERFORM pg_temp.add_doc( 1, 'Bank Statement',  6,   28, 4);

    PERFORM pg_temp.add_doc( 2, 'Passport',      900, 3650, 5);
    PERFORM pg_temp.add_doc( 2, 'Transcript',    400, NULL, 5);
    PERFORM pg_temp.add_doc( 2, 'IELTS Result',  380,  730, 5);
    PERFORM pg_temp.add_doc( 2, 'Bank Statement',  4,   28, 5);

    PERFORM pg_temp.add_doc( 3, 'Passport',     1200, 3650, 4);
    PERFORM pg_temp.add_doc( 3, 'Transcript',    300, NULL, 4);
    PERFORM pg_temp.add_doc( 3, 'IELTS Result',  712,  730, 4);   -- expires in 18 days -> flagged
    PERFORM pg_temp.add_doc( 3, 'Bank Statement',  2,   28, 4);
    PERFORM pg_temp.add_doc( 3, 'Statement of Purpose', 40, NULL, 4);

    PERFORM pg_temp.add_doc( 4, 'Passport',      300, 3650, 5);
    PERFORM pg_temp.add_doc( 4, 'Transcript',    200, NULL, 5);
    PERFORM pg_temp.add_doc( 4, 'PTE Result',    100,  730, NULL); -- not yet verified
    PERFORM pg_temp.add_doc( 4, 'Bank Statement', 23,   28, NULL); -- expires in 5 days -> flagged

    PERFORM pg_temp.add_doc( 5, 'Passport',      150, 3650, NULL);
    PERFORM pg_temp.add_doc( 5, 'Transcript',     60, NULL, NULL);

    PERFORM pg_temp.add_doc( 6, 'Passport',      800, 3650, 4);
    PERFORM pg_temp.add_doc( 6, 'Transcript',    250, NULL, 4);
    PERFORM pg_temp.add_doc( 6, 'IELTS Result',  260,  730, 4);
    PERFORM pg_temp.add_doc( 6, 'Bank Statement',  3,   28, 4);
    PERFORM pg_temp.add_doc( 6, 'Recommendation Letter', 90, NULL, 4);

    PERFORM pg_temp.add_doc( 7, 'Passport',      650, 3650, 5);
    PERFORM pg_temp.add_doc( 7, 'Transcript',    500, NULL, 5);
    PERFORM pg_temp.add_doc( 7, 'IELTS Result',  420,  730, 5);
    PERFORM pg_temp.add_doc( 7, 'Bank Statement',  1,   28, 5);

    PERFORM pg_temp.add_doc( 8, 'Passport',      100, 3650, 5);
    PERFORM pg_temp.add_doc( 8, 'Transcript',     80, NULL, 5);

    PERFORM pg_temp.add_doc( 9, 'Passport',      500, 3650, 4);
    PERFORM pg_temp.add_doc( 9, 'Transcript',    120, NULL, 4);
    PERFORM pg_temp.add_doc( 9, 'IELTS Result',  200,  730, 4);
    PERFORM pg_temp.add_doc( 9, 'Bank Statement', 41,   28, NULL); -- expired 13 days ago

    PERFORM pg_temp.add_doc(10, 'Passport',     1000, 3650, 5);
    PERFORM pg_temp.add_doc(10, 'Transcript',    450, NULL, 5);
    PERFORM pg_temp.add_doc(10, 'IELTS Result',  430,  730, 5);
    PERFORM pg_temp.add_doc(10, 'Bank Statement',  5,   28, 5);

    PERFORM pg_temp.add_doc(11, 'Passport',      220, 3650, 4);
    PERFORM pg_temp.add_doc(11, 'Transcript',    150, NULL, 4);
    PERFORM pg_temp.add_doc(11, 'Bank Statement',  8,   28, 4);

    PERFORM pg_temp.add_doc(12, 'Passport',       30, 3650, NULL);

    -- 1. Ali Raza - Manchester MSc DS Fall 2026 - full journey to Enrolled
    a := pg_temp.new_app(1, 1, 2);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 4);
    PERFORM pg_temp.move(a, 'Submitted', 4, 'Submitted on university portal');
    PERFORM pg_temp.move(a, 'Unconditional Offer', 4);
    UPDATE application SET deposit_paid_amount = 5000, deposit_paid_date = CURRENT_DATE - 140, last_updated_by = 1 WHERE application_id = a;
    PERFORM pg_temp.move(a, 'Visa Filed', 4, 'UK Student visa filed');
    PERFORM pg_temp.move(a, 'Enrolled', 4, 'Visa granted, student enrolled');
    UPDATE application SET commission_status = 'Received', last_updated_by = 1 WHERE application_id = a;

    -- 2. Fatima Noor - Glasgow MSc Finance Fall 2026 - Visa Filed with deposit
    a := pg_temp.new_app(2, 13, 3);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 5);
    PERFORM pg_temp.move(a, 'Submitted', 5);
    PERFORM pg_temp.move(a, 'Unconditional Offer', 5);
    UPDATE application SET deposit_paid_amount = 3000, deposit_paid_date = CURRENT_DATE - 60, last_updated_by = 1 WHERE application_id = a;
    PERFORM pg_temp.move(a, 'Visa Filed', 5);

    -- 3. Fatima Noor - TUM MSc Informatics Fall 2026 - Rejected
    a := pg_temp.new_app(2, 8, 3);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 5);
    PERFORM pg_temp.move(a, 'Submitted', 5);
    PERFORM pg_temp.move(a, 'Rejected', 5, 'Programme requires a CS bachelor degree');

    -- 4. Hamza Sheikh - Toronto MEng Fall 2027 - Conditional Offer, 2 pending conditions
    a := pg_temp.new_app(3, 4, 2);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 4);
    PERFORM pg_temp.move(a, 'Submitted', 4);
    PERFORM pg_temp.move(a, 'Conditional Offer', 4, 'Offer subject to final transcript and IELTS 7.0');
    INSERT INTO offer_condition (application_id, condition_description, deadline_date) VALUES
        (a, 'Submit final-semester transcript showing degree completion', CURRENT_DATE + 45),
        (a, 'Achieve IELTS overall 7.0 with no band below 6.5',            CURRENT_DATE + 60);

    -- 5. Hamza Sheikh - ASU MS CS Fall 2027 - conditions met, Unconditional Offer
    a := pg_temp.new_app(3, 11, 2);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 4);
    PERFORM pg_temp.move(a, 'Submitted', 4);
    PERFORM pg_temp.move(a, 'Conditional Offer', 4);
    INSERT INTO offer_condition (application_id, condition_description, deadline_date)
    VALUES (a, 'Provide a Statement of Purpose addressing research interests', CURRENT_DATE + 20)
    RETURNING condition_id INTO c;
    UPDATE offer_condition SET resolution_status = 'Met' WHERE condition_id = c;
    PERFORM pg_temp.move(a, 'Unconditional Offer', 4, 'All conditions met');

    -- 6. Hamza Sheikh - Glasgow MSc Finance Fall 2027 - Submitted
    a := pg_temp.new_app(3, 14, 2);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 5);
    PERFORM pg_temp.move(a, 'Submitted', 5);

    -- 7. Mariam Javed - Monash MBA Spring 2027 - Document Verification (PTE pending)
    a := pg_temp.new_app(4, 5, 3);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 5);

    -- 8, 9. Usama Khalid - two drafts
    a := pg_temp.new_app(5, 2, 2);
    PERFORM pg_temp.attach_all(a);
    a := pg_temp.new_app(5, 15, 2);

    -- 10. Sana Iqbal - ASU MS CS Spring 2027 - Conditional Offer, 1 met + 1 pending
    a := pg_temp.new_app(6, 10, 3);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 4);
    PERFORM pg_temp.move(a, 'Submitted', 4);
    PERFORM pg_temp.move(a, 'Conditional Offer', 4);
    INSERT INTO offer_condition (application_id, condition_description, deadline_date)
    VALUES (a, 'Pay enrolment confirmation fee', CURRENT_DATE + 10)
    RETURNING condition_id INTO c;
    UPDATE offer_condition SET resolution_status = 'Met' WHERE condition_id = c;
    INSERT INTO offer_condition (application_id, condition_description, deadline_date)
    VALUES (a, 'Submit attested degree certificate', CURRENT_DATE + 30);

    -- 11. Omar Farooq - Manchester MSc DS Fall 2026 - Visa Refused
    a := pg_temp.new_app(7, 1, 3);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 5);
    PERFORM pg_temp.move(a, 'Submitted', 5);
    PERFORM pg_temp.move(a, 'Unconditional Offer', 5);
    PERFORM pg_temp.move(a, 'Visa Filed', 5);
    PERFORM pg_temp.move(a, 'Visa Refused', 5, 'Insufficient proof of funds');

    -- 12. Ayesha Siddiqui - Taylor's BSE Spring 2027 - Withdrawn during verification
    a := pg_temp.new_app(8, 16, 2);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 4);
    PERFORM pg_temp.move(a, 'Withdrawn', 4, 'Student chose a local university');

    -- 13. Danish Mehmood - TUM Spring 2027 - stuck: bank statement expired (BR5)
    a := pg_temp.new_app(9, 9, 3);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 4);

    -- 14. Zara Khan - Glasgow MSc Finance Fall 2026 - Enrolled, commission pending
    a := pg_temp.new_app(10, 13, 2);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 5);
    PERFORM pg_temp.move(a, 'Submitted', 5);
    PERFORM pg_temp.move(a, 'Unconditional Offer', 5);
    UPDATE application SET deposit_paid_amount = 4000, deposit_paid_date = CURRENT_DATE - 120, last_updated_by = 1 WHERE application_id = a;
    PERFORM pg_temp.move(a, 'Visa Filed', 5);
    PERFORM pg_temp.move(a, 'Enrolled', 5);

    -- 15. Taha Abbasi - Taylor's Foundation Spring 2027 - Unconditional, deposit paid
    a := pg_temp.new_app(11, 17, 3);
    PERFORM pg_temp.attach_all(a);
    PERFORM pg_temp.handoff(a, 4);
    PERFORM pg_temp.move(a, 'Submitted', 4);
    PERFORM pg_temp.move(a, 'Unconditional Offer', 4);
    UPDATE application SET deposit_paid_amount = 1200, deposit_paid_date = CURRENT_DATE - 3, last_updated_by = 1 WHERE application_id = a;

    -- 16. Laiba Aslam - Monash MBA Fall 2027 - new draft
    a := pg_temp.new_app(12, 6, 3);
END $$;

-- ---------------------------------------------------------------------
-- Spread the history over realistic past dates.
-- The history table is append-only (BR8), so the guard trigger is
-- switched off for this one-time back-dating of seed data only.
-- ---------------------------------------------------------------------
ALTER TABLE application_status_history DISABLE TRIGGER trg_history_append_only;

WITH numbered AS (
    SELECT history_id, application_id,
           ROW_NUMBER() OVER (PARTITION BY application_id ORDER BY history_id) AS rn,
           COUNT(*)     OVER (PARTITION BY application_id)                     AS cnt
    FROM application_status_history
)
UPDATE application_status_history h
   SET changed_at = date_trunc('hour', now())
                    - make_interval(days => ((n.cnt - n.rn) * (6 + n.application_id % 9) + n.application_id % 4)::INT,
                                    hours => ((n.application_id * 3 + n.rn) % 9)::INT)
  FROM numbered n
 WHERE n.history_id = h.history_id;

-- Fall 2026 enrolments happened months ago
UPDATE application_status_history h
   SET changed_at = changed_at - INTERVAL '75 days'
  FROM application a
 WHERE a.application_id = h.application_id
   AND a.intake_id IN (1, 8, 13);

ALTER TABLE application_status_history ENABLE TRIGGER trg_history_append_only;

-- created / submitted dates follow the history
UPDATE application a
   SET created_date    = h.first_change,
       submission_date = COALESCE(s.submitted_on, a.submission_date)
  FROM (SELECT application_id, MIN(changed_at) AS first_change
          FROM application_status_history GROUP BY application_id) h
  LEFT JOIN (SELECT application_id, MIN(changed_at)::DATE AS submitted_on
               FROM application_status_history WHERE new_status = 'Submitted'
              GROUP BY application_id) s USING (application_id)
 WHERE a.application_id = h.application_id;

-- Fall 2026 intakes have now closed; one counselor has left the company
UPDATE intake SET application_deadline = DATE '2026-06-30' WHERE intake_id IN (1, 8, 13);
UPDATE staff  SET is_active = FALSE WHERE staff_id = 6;

-- deposit dates must not precede the offer in the back-dated history
UPDATE application a
   SET last_updated_by = 1,
       deposit_paid_date = GREATEST(a.deposit_paid_date,
                                    (SELECT MIN(changed_at)::DATE FROM application_status_history h
                                      WHERE h.application_id = a.application_id
                                        AND h.new_status = 'Unconditional Offer'))
 WHERE a.deposit_paid_amount IS NOT NULL;
