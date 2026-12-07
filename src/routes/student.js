// Student portal: view applications, upload documents, see pending conditions.
const router = require('express').Router();
const db = require('../db');
const { wrap, requireStudent, flash, blank } = require('../helpers');
const { upload, resolveStored } = require('../upload');

router.get('/me', requireStudent, wrap(async (req, res) => {
  const sid = req.session.user.id;
  const [profile, apps, history, conditions, alerts] = await Promise.all([
    db.one('SELECT * FROM student WHERE student_id = $1', [sid]),
    db.many(`SELECT * FROM v_application_overview WHERE student_id = $1
             ORDER BY status_rank = 0, created_date DESC`, [sid]),
    db.many(`SELECT h.*, st.first_name || ' ' || st.last_name AS changed_by_name
             FROM application_status_history h
             JOIN application a ON a.application_id = h.application_id
             JOIN staff st      ON st.staff_id = h.changed_by
             WHERE a.student_id = $1
             ORDER BY h.changed_at, h.history_id`, [sid]),
    db.many(`SELECT oc.* FROM offer_condition oc
             JOIN application a ON a.application_id = oc.application_id
             WHERE a.student_id = $1 ORDER BY oc.deadline_date`, [sid]),
    db.many('SELECT * FROM v_expiring_documents WHERE student_id = $1 ORDER BY days_left', [sid]),
  ]);
  for (const a of apps) {
    a.history = history.filter((h) => h.application_id === a.application_id);
    a.conditions = conditions.filter((c) => c.application_id === a.application_id);
  }
  res.render('student/home', { title: 'My applications', profile, apps, alerts });
}));

router.get('/me/documents', requireStudent, wrap(async (req, res) => {
  const docs = await db.many(
    `SELECT d.*, d.expiry_date - CURRENT_DATE AS days_left,
            (SELECT COUNT(*) FROM application_document ad WHERE ad.document_id = d.document_id) AS used_in
     FROM document d WHERE d.student_id = $1
     ORDER BY d.uploaded_date DESC, d.document_id DESC`, [req.session.user.id]);
  res.render('student/documents', { title: 'My documents', docs });
}));

router.post('/me/documents', requireStudent, upload.single('file'), wrap(async (req, res) => {
  if (!req.file) {
    flash(req, 'error', 'Choose a PDF, JPG or PNG file (max 5 MB).');
    return res.redirect('/me/documents');
  }
  try {
    await db.query(
      `INSERT INTO document (student_id, document_type, file_path, issue_date, expiry_date)
       VALUES ($1, $2, $3, $4, $5)`,
      [req.session.user.id, req.body.document_type, req.file.filename, blank(req.body.issue_date), blank(req.body.expiry_date)]
    );
    flash(req, 'success', 'Document uploaded. A processing officer will verify it.');
  } catch (err) {
    require('fs').unlink(req.file.path, () => {});
    if (!err.code) throw err;
    flash(req, 'error', err.code === '23514' ? `Check the dates (${err.constraint}).` : err.message);
  }
  res.redirect('/me/documents');
}));

// file download: students see their own, staff see all
router.get('/files/:id', wrap(async (req, res) => {
  const u = req.session.user;
  if (!u) return res.redirect('/login');
  const doc = await db.one('SELECT * FROM document WHERE document_id = $1', [req.params.id]);
  if (!doc || (u.kind === 'student' && doc.student_id !== u.id)) {
    return res.status(404).render('error', { title: 'Not found', message: 'Document not found.' });
  }
  const full = resolveStored(doc.file_path);
  if (!full) {
    return res.render('error', {
      title: 'Demo document',
      message: 'This document is part of the seed data, so no real file was uploaded for it.',
    });
  }
  res.sendFile(full);
}));

module.exports = router;
