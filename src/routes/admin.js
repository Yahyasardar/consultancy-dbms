// Administrator screens: staff, catalogue maintenance and reports.
const router = require('express').Router();
const db = require('../db');
const { wrap, requireStaff, action, blank } = require('../helpers');

const ADMIN = requireStaff('Admin');

// ---------------------------------------------------------------------- staff
router.get('/admin/staff', ADMIN, wrap(async (req, res) => {
  const staff = await db.many(
    `SELECT st.*,
            (SELECT COUNT(*) FROM application a WHERE a.counselor_id = st.staff_id) AS as_counselor,
            (SELECT COUNT(*) FROM application a WHERE a.processor_id = st.staff_id
               AND fn_status_rank(a.status) BETWEEN 2 AND 6) AS active_processing
     FROM staff st ORDER BY st.is_active DESC, st.role, st.first_name`);
  res.render('admin/staff', { title: 'Staff', staff });
}));

router.post('/admin/staff', ADMIN, action(async (req) => {
  await db.query(
    `INSERT INTO staff (first_name, last_name, email, role, password_hash)
     VALUES ($1, $2, $3, $4, fn_hash_password($5))`,
    [blank(req.body.first_name), blank(req.body.last_name), blank(req.body.email), req.body.role,
     req.body.password || 'welcome123']
  );
}, 'Staff member added.'));

router.post('/admin/staff/:id/toggle', ADMIN, action(async (req) => {
  if (Number(req.params.id) === req.session.user.id) {
    const e = new Error('You cannot deactivate your own account.');
    e.code = 'P0001';
    throw e;
  }
  await db.query('UPDATE staff SET is_active = NOT is_active WHERE staff_id = $1', [req.params.id]);
}, 'Staff status updated.'));

// ------------------------------------------------------------------ catalogue
router.post('/admin/universities', ADMIN, action(async (req) => {
  await db.query(
    `INSERT INTO university (name, country, city, partner_status, commission_percentage)
     VALUES ($1, $2, $3, $4, COALESCE($5::NUMERIC, 0))`,
    [blank(req.body.name), blank(req.body.country), blank(req.body.city), req.body.partner_status,
     blank(req.body.commission_percentage)]
  );
}, 'University added.'));

router.post('/admin/programs', ADMIN, action(async (req) => {
  await db.query(
    'INSERT INTO program (university_id, program_name, degree_level, tuition_fee) VALUES ($1, $2, $3, $4)',
    [req.body.university_id, blank(req.body.program_name), req.body.degree_level, blank(req.body.tuition_fee)]
  );
}, 'Program added.'));

router.post('/admin/intakes', ADMIN, action(async (req) => {
  await db.query(
    `INSERT INTO intake (program_id, intake_season, intake_year, application_deadline)
     VALUES ($1, $2, $3, $4)`,
    [req.body.program_id, req.body.intake_season, blank(req.body.intake_year), blank(req.body.application_deadline)]
  );
}, 'Intake added.'));

// -------------------------------------------------------------------- reports
router.get('/reports', ADMIN, wrap(async (req, res) => {
  const [pipeline, conversion, stages, finance, officers, countries] = await Promise.all([
    db.many(`SELECT status, COUNT(*) AS n FROM application GROUP BY status
             ORDER BY MIN(fn_status_rank(status)) = 0, MIN(fn_status_rank(status))`),
    db.many('SELECT * FROM v_counselor_conversion ORDER BY total_applications DESC'),
    db.many('SELECT * FROM v_stage_durations ORDER BY stage_order = 0, stage_order'),
    db.many('SELECT * FROM v_finance ORDER BY commission_status, application_id'),
    db.many(`SELECT st.first_name || ' ' || st.last_name AS officer, st.is_active,
                    COUNT(a.application_id) FILTER (WHERE fn_status_rank(a.status) BETWEEN 2 AND 6) AS active,
                    COUNT(a.application_id) FILTER (WHERE fn_status_rank(a.status) IN (0, 7)) AS closed
             FROM staff st LEFT JOIN application a ON a.processor_id = st.staff_id
             WHERE st.role = 'Processing Officer'
             GROUP BY st.staff_id ORDER BY active DESC`),
    db.many(`SELECT u.country, COUNT(*) AS n,
                    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
             FROM application a JOIN intake i ON i.intake_id = a.intake_id
             JOIN program p ON p.program_id = i.program_id
             JOIN university u ON u.university_id = p.university_id
             GROUP BY u.country ORDER BY n DESC`),
  ]);
  const totals = {
    deposits: finance.reduce((t, f) => t + (f.deposit_paid_amount || 0), 0),
    pending: finance.filter((f) => f.commission_status === 'Pending').reduce((t, f) => t + f.commission_amount, 0),
    received: finance.filter((f) => f.commission_status === 'Received').reduce((t, f) => t + f.commission_amount, 0),
    applications: pipeline.reduce((t, p) => t + p.n, 0),
  };
  res.render('admin/reports', { title: 'Reports', pipeline, conversion, stages, finance, officers, countries, totals });
}));

module.exports = router;
