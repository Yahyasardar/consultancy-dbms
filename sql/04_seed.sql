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
