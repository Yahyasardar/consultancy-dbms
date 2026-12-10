// Shared middleware and view helpers.

const STATUSES = [
  'Draft', 'Document Verification', 'Submitted', 'Conditional Offer', 'Unconditional Offer',
  'Visa Filed', 'Enrolled', 'Rejected', 'Offer Declined', 'Visa Refused', 'Withdrawn',
];

const DOCUMENT_TYPES = [
  'Passport', 'CNIC', 'IELTS Result', 'TOEFL Result', 'PTE Result', 'Transcript',
  'Degree Certificate', 'Bank Statement', 'Recommendation Letter', 'Statement of Purpose', 'CV', 'Other',
];

// wrap async handlers so thrown errors reach Express
const wrap = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

function requireStaff(...roles) {
  return (req, res, next) => {
    const u = req.session.user;
    if (!u) return res.redirect('/login');
    if (u.kind !== 'staff') return res.redirect('/me');
    if (roles.length && !roles.includes(u.role)) {
      return res.status(403).render('error', { title: 'Not allowed', message: 'Your role cannot open this page.' });
    }
    next();
  };
}

function requireStudent(req, res, next) {
  const u = req.session.user;
  if (!u) return res.redirect('/login');
  if (u.kind !== 'student') return res.redirect('/dashboard');
  next();
}

function flash(req, type, message) {
  req.session.flash = { type, message };
}

// Run a database action from a form post. Business-rule errors raised by
// the triggers are shown to the user; the page they came from is reloaded.
function action(fn, successMessage) {
  return wrap(async (req, res) => {
    const back = req.get('Referrer') || '/';
    try {
      const result = await fn(req, res);
      if (res.headersSent) return;
      flash(req, 'success', typeof successMessage === 'function' ? successMessage(result, req) : successMessage);
      res.redirect(result && result.redirect ? result.redirect : back);
    } catch (err) {
      if (!err.code) throw err; // not a database error
      flash(req, 'error', friendlyDbError(err));
      // keep what the user typed so the form can be shown again filled in
      const { password, ...typed } = req.body || {};
      req.session.old = typed;
      res.redirect(back);
    }
  });
}

// Plain-language messages for the named constraints in 01_schema.sql.
const CHECK_MESSAGES = {
  student_test_range: 'The English test score is out of range (IELTS 0–9, TOEFL 0–120, PTE 10–90, Duolingo 10–160).',
  student_english_test_score_check: 'The English test score cannot be negative.',
  student_test_pair: 'Choose a test type and enter its score together, or leave both empty.',
  student_email_format: 'Enter a valid email address.',
  staff_email_format: 'Enter a valid email address.',
  student_aggregate_score_check: 'The aggregate score must be between 0 and 100.',
  university_commission_partner: 'Only partner universities pay commission. Set the commission to 0 or mark the university as a Partner.',
  university_commission_percentage_check: 'The commission must be between 0 and 100%.',
  program_tuition_fee_check: 'The tuition fee must be greater than 0.',
  intake_deadline_year: 'The application deadline must fall in the intake year or up to two years before it.',
  intake_intake_year_check: 'The intake year must be between 2000 and 2100.',
  document_dates: 'The expiry date must be after the issue date.',
  document_issue_not_future: 'The issue date cannot be in the future.',
  application_deposit_pair: 'Enter both the deposit amount and the date it was paid.',
  application_deposit_paid_amount_check: 'The deposit must be more than 0.',
  offer_condition_condition_description_check: 'Describe the condition.',
};

const UNIQUE_MESSAGES = {
  student_email_key: 'A student with this email already exists.',
  staff_email_key: 'A staff member with this email already exists.',
  university_name_key: 'A university with this name already exists.',
  program_university_id_program_name_degree_level_key: 'This university already offers a program with this name and level.',
  intake_program_id_intake_season_intake_year_key: 'This program already has an intake for that season and year.',
  application_one_per_intake: 'BR2: this student already has an application for this intake.',
  application_document_pkey: 'That document is already attached to this application.',
};

function friendlyDbError(err) {
  if (err.code === 'P0001') return err.message; // RAISE EXCEPTION from a trigger
  if (err.code === '23505') return UNIQUE_MESSAGES[err.constraint] || 'That value is already in use.';
  if (err.code === '23514') return CHECK_MESSAGES[err.constraint] || `That value isn't allowed (rule ${err.constraint}).`;
  if (err.code === '23502') return `Please fill in ${String(err.column || 'all required fields').replace(/_/g, ' ')}.`;
  if (['23503', '23001'].includes(err.code) && err.constraint === 'application_document_document_id_fkey')
    return 'This document is attached to an application, so it cannot be deleted. Detach it from the application first.';
  if (['23503', '23001'].includes(err.code)) return 'This record is linked to other data and cannot be changed that way.';
  if (['22P02', '22007', '22008', '22003'].includes(err.code)) return 'One of the values has the wrong format or is too large.';
  return err.message;
}

const blank = (v) => (v === undefined || v === null || String(v).trim() === '' ? null : String(v).trim());

// ---------------------------------------------------------------- view helpers
function fmtDate(d) {
  if (!d) return '—';
  const opts = { day: '2-digit', month: 'short', year: 'numeric' };
  // non-breaking spaces keep a date on one line in narrow table columns
  const nb = (t) => t.replace(/ /g, '\u00a0');
  if (typeof d === 'string') return nb(new Date(d + 'T00:00:00Z').toLocaleDateString('en-GB', { ...opts, timeZone: 'UTC' }));
  return nb(d.toLocaleDateString('en-GB', opts));
}

function fmtDateTime(d) {
  if (!d) return '—';
  return d.toLocaleString('en-GB', { day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' });
}

function fmtMoney(n) {
  if (n === null || n === undefined) return '—';
  const v = Number(n);
  const d = Number.isInteger(v) ? 0 : 2;
  return '$' + v.toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d });
}

function statusClass(s) {
  return {
    Draft: 'grey', 'Document Verification': 'blue', Submitted: 'indigo',
    'Conditional Offer': 'amber', 'Unconditional Offer': 'teal', 'Visa Filed': 'purple',
    Enrolled: 'green', Rejected: 'red', 'Offer Declined': 'red', 'Visa Refused': 'red', Withdrawn: 'grey',
    Pending: 'amber', Verified: 'green', Met: 'green', Waived: 'teal', 'Not Met': 'red',
    Received: 'green', 'Not Due': 'grey', Expired: 'red', 'Expiring soon': 'amber',
  }[s] || 'grey';
}

// today's date in the server's local time zone (toISOString would give UTC)
const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

// route parameter -> positive integer id, or null (so /applications/abc is a 404)
const toId = (v) => (/^\d{1,9}$/.test(String(v)) ? Number(v) : null);

module.exports = {
  STATUSES, DOCUMENT_TYPES, wrap, requireStaff, requireStudent, flash, action, blank, friendlyDbError, toId,
  view: { fmtDate, fmtDateTime, fmtMoney, statusClass, STATUSES, DOCUMENT_TYPES, today },
};
