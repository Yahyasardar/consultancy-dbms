// Screens shared by counselors, processing officers and administrators.
// Every rule is enforced by the database triggers; this file only sends
// the user's intent to the database and shows the result.
const router = require('express').Router();
const db = require('../db');
const { wrap, requireStaff, action, blank, flash, friendlyDbError, toId } = require('../helpers');
const { upload } = require('../upload');

const anyStaff = requireStaff();
const COUNSELOR_OR_ADMIN = requireStaff('Counselor', 'Admin');
const OFFICER_OR_ADMIN = requireStaff('Processing Officer', 'Admin');
const ADMIN = requireStaff('Admin');

// Which applications a staff member works on
function scope(user, alias = 'v') {
  if (user.role === 'Counselor') return { sql: `${alias}.counselor_id = $1`, params: [user.id] };
  if (user.role === 'Processing Officer') return { sql: `${alias}.processor_id = $1`, params: [user.id] };
  return { sql: 'TRUE', params: [] };
}

// ------------------------------------------------------------------ dashboard
router.get('/dashboard', anyStaff, wrap(async (req, res) => {
  const u = req.session.user;
  const s = scope(u);
  const [counts, expiring, deadlines, conditions, recent] = await Promise.all([
    db.many(`SELECT status, COUNT(*) AS n FROM v_application_overview v WHERE ${s.sql}
             GROUP BY status ORDER BY MIN(status_rank) = 0, MIN(status_rank)`, s.params),
    db.many(`SELECT e.* FROM v_expiring_documents e
             WHERE e.open_applications IS NOT NULL
               AND EXISTS (SELECT 1 FROM application_document ad
                           JOIN v_application_overview v ON v.application_id = ad.application_id
                           WHERE ad.document_id = e.document_id AND ${s.sql})
             ORDER BY e.days_left LIMIT 8`, s.params),
    db.many('SELECT * FROM v_upcoming_deadlines ORDER BY application_deadline LIMIT 6'),
    db.many(`SELECT * FROM v_pending_conditions v WHERE ${s.sql} ORDER BY deadline_date LIMIT 6`, s.params),
    db.many(`SELECT h.*, a.student_name, a.university_name, st.first_name || ' ' || st.last_name AS by_name
             FROM application_status_history h
             JOIN v_application_overview a ON a.application_id = h.application_id
             JOIN staff st ON st.staff_id = h.changed_by
             WHERE ${s.sql.replace(/\bv\./g, 'a.')}
             ORDER BY h.changed_at DESC, h.history_id DESC LIMIT 8`, s.params),
  ]);
  res.render('staff/dashboard', { title: 'Dashboard', counts, expiring, deadlines, conditions, recent });
}));

// --------------------------------------------------------------- applications
router.get('/applications', anyStaff, wrap(async (req, res) => {
  const all = req.query.all === '1';
  const s = all ? { sql: 'TRUE', params: [] } : scope(req.session.user);
  const params = [...s.params, blank(req.query.status)];
  const apps = await db.many(
    `SELECT * FROM v_application_overview v
     WHERE ${s.sql} AND ($${params.length}::TEXT IS NULL OR v.status = $${params.length})
     ORDER BY v.status_rank = 0, v.status_rank, v.application_deadline`,
    params
  );
  res.render('staff/applications', { title: 'Applications', apps, filter: req.query.status || '', all });
}));

router.get('/applications/:id', anyStaff, wrap(async (req, res) => {
  const id = toId(req.params.id);
  const app = id && await db.one('SELECT * FROM v_application_overview WHERE application_id = $1', [id]);
  if (!app) return res.status(404).render('error', { title: 'Not found', message: 'Application not found.' });

  const [documents, available, conditions, history, next, officers, counselors] = await Promise.all([
    db.many(`SELECT d.*, ad.is_required, ad.attached_date, d.expiry_date - CURRENT_DATE AS days_left,
                    vs.first_name || ' ' || vs.last_name AS verifier_name
             FROM application_document ad
             JOIN document d ON d.document_id = ad.document_id
             LEFT JOIN staff vs ON vs.staff_id = d.verified_by
             WHERE ad.application_id = $1
             ORDER BY ad.is_required DESC, d.document_type`, [id]),
    db.many(`SELECT d.* FROM document d
             WHERE d.student_id = $1 AND d.verification_status <> 'Rejected'
               AND (d.expiry_date IS NULL OR d.expiry_date >= CURRENT_DATE)
               AND NOT EXISTS (SELECT 1 FROM application_document ad
                               WHERE ad.application_id = $2 AND ad.document_id = d.document_id)
             ORDER BY d.document_type`, [app.student_id, id]),
    db.many('SELECT * FROM offer_condition WHERE application_id = $1 ORDER BY condition_id', [id]),
    db.many(`SELECT h.*, st.first_name || ' ' || st.last_name AS by_name, st.role AS by_role
             FROM application_status_history h JOIN staff st ON st.staff_id = h.changed_by
             WHERE h.application_id = $1 ORDER BY h.changed_at, h.history_id`, [id]),
    db.many('SELECT fn_next_statuses($1) AS status', [app.status]),
    db.many(`SELECT staff_id, first_name || ' ' || last_name AS name FROM staff
             WHERE role = 'Processing Officer' AND is_active ORDER BY first_name`),
    db.many(`SELECT staff_id, first_name || ' ' || last_name AS name FROM staff
             WHERE role = 'Counselor' AND is_active ORDER BY first_name`),
  ]);

  res.render('staff/application', {
    title: `Application #${id}`, app, documents, available, conditions, history,
    next: next.map((r) => r.status).filter((s) => s !== 'Document Verification'),
    officers, counselors,
  });
}));

router.post('/applications', COUNSELOR_OR_ADMIN, action(async (req) => {
  const u = req.session.user;
  const counselorId = u.role === 'Counselor' ? u.id : Number(req.body.counselor_id);
  const row = await db.one(
    `INSERT INTO application (student_id, intake_id, counselor_id, last_updated_by)
     VALUES ($1, $2, $3, $4) RETURNING application_id`,
    [req.body.student_id, req.body.intake_id, counselorId, u.id]
  );
  // attach the student's current documents so the officer can start verifying
  await db.query(
    `INSERT INTO application_document (application_id, document_id, is_required)
     SELECT $1, document_id, document_type <> 'CNIC' FROM document
     WHERE student_id = $2 AND verification_status <> 'Rejected'
       AND (expiry_date IS NULL OR expiry_date >= CURRENT_DATE)`,
    [row.application_id, req.body.student_id]
  );
  return { redirect: `/applications/${row.application_id}` };
}, 'Draft application created and the student\'s valid documents attached.'));

// BR4: counselor hands the draft to a processing officer
router.post('/applications/:id/handoff', COUNSELOR_OR_ADMIN, action(async (req) => {
  await db.tx((c) => c.query(
    `UPDATE application SET processor_id = $1, status = 'Document Verification', last_updated_by = $2
     WHERE application_id = $3`,
    [blank(req.body.processor_id), req.session.user.id, req.params.id]
  ), { remarks: blank(req.body.remarks) || 'Handed over to processing' });
}, 'Application handed over to processing.'));

router.post('/applications/:id/status', anyStaff, action(async (req) => {
  await db.tx((c) => c.query(
    'UPDATE application SET status = $1, last_updated_by = $2 WHERE application_id = $3',
    [req.body.status, req.session.user.id, req.params.id]
  ), { remarks: blank(req.body.remarks) });
  return { status: req.body.status };
}, (r) => `Status changed to ${r.status}.`));

router.post('/applications/:id/reassign', ADMIN, action(async (req) => {
  await db.query(
    `UPDATE application SET processor_id = COALESCE($1, processor_id), counselor_id = COALESCE($2, counselor_id),
            last_updated_by = $3 WHERE application_id = $4`,
    [blank(req.body.processor_id), blank(req.body.counselor_id), req.session.user.id, req.params.id]
  );
}, 'Staff assignment updated.'));

router.post('/applications/:id/documents', anyStaff, action(async (req) => {
  await db.query(
    'INSERT INTO application_document (application_id, document_id, is_required) VALUES ($1, $2, $3)',
    [req.params.id, req.body.document_id, req.body.is_required === 'on']
  );
}, 'Document attached.'));

router.post('/applications/:id/documents/:docId/remove', anyStaff, action(async (req) => {
  await db.query('DELETE FROM application_document WHERE application_id = $1 AND document_id = $2',
    [req.params.id, req.params.docId]);
}, 'Document detached.'));

// BR6
router.post('/applications/:id/conditions', OFFICER_OR_ADMIN, action(async (req) => {
  await db.query(
    'INSERT INTO offer_condition (application_id, condition_description, deadline_date) VALUES ($1, $2, $3)',
    [req.params.id, blank(req.body.description), blank(req.body.deadline)]
  );
}, 'Condition added.'));

router.post('/conditions/:id', OFFICER_OR_ADMIN, action(async (req) => {
  await db.query('UPDATE offer_condition SET resolution_status = $1 WHERE condition_id = $2',
    [req.body.resolution_status, req.params.id]);
}, (r, req) => `Condition marked ${req.body.resolution_status}.`));

// BR7
router.post('/applications/:id/deposit', ADMIN, action(async (req) => {
  await db.query(
    `UPDATE application SET deposit_paid_amount = $1, deposit_paid_date = $2, last_updated_by = $3
     WHERE application_id = $4`,
    [blank(req.body.amount), blank(req.body.date), req.session.user.id, req.params.id]
  );
}, 'Deposit recorded.'));

router.post('/applications/:id/commission', ADMIN, action(async (req) => {
  await db.query('UPDATE application SET commission_status = $1, last_updated_by = $2 WHERE application_id = $3',
    [req.body.commission_status, req.session.user.id, req.params.id]);
}, 'Commission updated.'));

// ------------------------------------------------------------------ documents
router.post('/documents/:id/verify', OFFICER_OR_ADMIN, action(async (req) => {
  const decision = req.body.decision === 'Rejected' ? 'Rejected' : 'Verified';
  await db.query(
    `UPDATE document SET verification_status = $1, verified_by = $2, verified_date = CURRENT_DATE
     WHERE document_id = $3`,
    [decision, req.session.user.id, req.params.id]
  );
  return { decision };
}, (r) => `Document ${r.decision.toLowerCase()}.`));

router.post('/documents/:id/delete', COUNSELOR_OR_ADMIN, wrap(async (req, res) => {
  await require('./student').deleteDocument(req, toId(req.params.id));
  res.redirect(req.get('Referrer') || '/students');
}));

router.get('/documents/alerts', anyStaff, wrap(async (req, res) => {
  const docs = await db.many('SELECT * FROM v_expiring_documents ORDER BY open_applications IS NULL, days_left');
  res.render('staff/alerts', { title: 'Document expiry alerts', docs });
}));

// staff upload on behalf of a student
router.post('/students/:id/documents', anyStaff, upload.single('file'), wrap(async (req, res) => {
  const back = `/students/${req.params.id}`;
  if (!req.file) {
    flash(req, 'error', 'Choose a PDF, JPG or PNG file (max 5 MB).');
    return res.redirect(back);
  }
  try {
    await db.query(
      `INSERT INTO document (student_id, document_type, file_path, issue_date, expiry_date)
       VALUES ($1, $2, $3, $4, $5)`,
      [req.params.id, req.body.document_type, req.file.filename, blank(req.body.issue_date), blank(req.body.expiry_date)]
    );
    flash(req, 'success', 'Document uploaded.');
  } catch (err) {
    require('fs').unlink(req.file.path, () => {});
    if (!err.code) throw err;
    flash(req, 'error', friendlyDbError(err));
  }
  res.redirect(back);
}));

// ------------------------------------------------------------------- students
router.get('/students', anyStaff, wrap(async (req, res) => {
  const q = blank(req.query.q);
  const students = await db.many(
    `SELECT s.*,
            COUNT(a.application_id) AS applications,
            COUNT(a.application_id) FILTER (WHERE fn_status_rank(a.status) BETWEEN 1 AND 6) AS active
     FROM student s LEFT JOIN application a ON a.student_id = s.student_id
     WHERE $1::TEXT IS NULL
        OR (s.first_name || ' ' || s.last_name) ILIKE '%' || $1 || '%'
        OR s.email ILIKE '%' || $1 || '%'
        OR s.phone_number ILIKE '%' || $1 || '%'
     GROUP BY s.student_id
     ORDER BY s.registration_date DESC`, [q]);
  res.render('staff/students', { title: 'Students', students, q: q || '' });
}));

router.get('/students/new', COUNSELOR_OR_ADMIN, (req, res) => {
  res.render('staff/student-form', { title: 'New student', s: {}, isNew: true });
});

const STUDENT_FIELDS = ['first_name', 'last_name', 'email', 'phone_number', 'highest_qualification',
  'previous_institution', 'aggregate_score', 'english_test_type', 'english_test_score'];

router.post('/students', COUNSELOR_OR_ADMIN, action(async (req) => {
  const vals = STUDENT_FIELDS.map((f) => blank(req.body[f]));
  const row = await db.one(
    `INSERT INTO student (${STUDENT_FIELDS.join(', ')}, password_hash)
     VALUES (${STUDENT_FIELDS.map((_, i) => '$' + (i + 1)).join(', ')}, fn_hash_password($${STUDENT_FIELDS.length + 1}))
     RETURNING student_id`,
    [...vals, req.body.password || 'welcome123']
  );
  return { redirect: `/students/${row.student_id}` };
}, 'Student profile created.'));

router.get('/students/:id', anyStaff, wrap(async (req, res) => {
  const id = toId(req.params.id);
  const s = id && await db.one('SELECT * FROM student WHERE student_id = $1', [id]);
  if (!s) return res.status(404).render('error', { title: 'Not found', message: 'Student not found.' });
  const [docs, apps, intakes, counselors] = await Promise.all([
    db.many(`SELECT d.*, d.expiry_date - CURRENT_DATE AS days_left,
                    vs.first_name || ' ' || vs.last_name AS verifier_name,
                    (SELECT COUNT(*) FROM application_document ad WHERE ad.document_id = d.document_id) AS used_in
             FROM document d LEFT JOIN staff vs ON vs.staff_id = d.verified_by
             WHERE d.student_id = $1 ORDER BY d.document_type, d.uploaded_date DESC`, [id]),
    db.many('SELECT * FROM v_application_overview WHERE student_id = $1 ORDER BY created_date DESC', [id]),
    db.many(`SELECT i.intake_id, u.name AS university, u.country, p.program_name, p.degree_level,
                    i.intake_season || ' ' || i.intake_year AS label, i.application_deadline
             FROM intake i JOIN program p ON p.program_id = i.program_id
             JOIN university u ON u.university_id = p.university_id
             WHERE i.application_deadline >= CURRENT_DATE
               AND NOT EXISTS (SELECT 1 FROM application a WHERE a.student_id = $1 AND a.intake_id = i.intake_id)
             ORDER BY u.name, p.program_name, i.application_deadline`, [id]),
    db.many(`SELECT staff_id, first_name || ' ' || last_name AS name FROM staff
             WHERE role = 'Counselor' AND is_active ORDER BY first_name`),
  ]);
  res.render('staff/student', { title: `${s.first_name} ${s.last_name}`, s, docs, apps, intakes, counselors });
}));

router.get('/students/:id/edit', COUNSELOR_OR_ADMIN, wrap(async (req, res) => {
  const s = toId(req.params.id) && await db.one('SELECT * FROM student WHERE student_id = $1', [toId(req.params.id)]);
  if (!s) return res.status(404).render('error', { title: 'Not found', message: 'Student not found.' });
  res.render('staff/student-form', { title: 'Edit student', s, isNew: false });
}));

router.post('/students/:id', COUNSELOR_OR_ADMIN, action(async (req) => {
  const vals = STUDENT_FIELDS.map((f) => blank(req.body[f]));
  await db.query(
    `UPDATE student SET ${STUDENT_FIELDS.map((f, i) => `${f} = $${i + 1}`).join(', ')}
     WHERE student_id = $${STUDENT_FIELDS.length + 1}`,
    [...vals, req.params.id]
  );
  return { redirect: `/students/${req.params.id}` };
}, 'Profile updated.'));

// -------------------------------------------------------------------- catalog
router.get('/catalog', anyStaff, wrap(async (req, res) => {
  const [universities, programs, intakes] = await Promise.all([
    db.many(`SELECT u.*, COUNT(p.program_id) AS programs FROM university u
             LEFT JOIN program p ON p.university_id = u.university_id
             GROUP BY u.university_id ORDER BY u.name`),
    db.many(`SELECT p.*, u.name AS university FROM program p
             JOIN university u ON u.university_id = p.university_id ORDER BY u.name, p.program_name`),
    db.many(`SELECT i.*, i.application_deadline - CURRENT_DATE AS days_left,
                    (SELECT COUNT(*) FROM application a WHERE a.intake_id = i.intake_id) AS applications
             FROM intake i ORDER BY i.intake_year, i.application_deadline`),
  ]);
  for (const p of programs) p.intakes = intakes.filter((i) => i.program_id === p.program_id);
  for (const u of universities) u.programList = programs.filter((p) => p.university_id === u.university_id);
  res.render('staff/catalog', { title: 'Universities & programs', universities, programs });
}));

module.exports = router;
