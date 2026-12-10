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
