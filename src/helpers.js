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
      res.redirect(back);
    }
  });
}

function friendlyDbError(err) {
  if (err.code === 'P0001') return err.message; // RAISE EXCEPTION from a trigger
  if (err.code === '23505') return `Duplicate value: ${err.detail || err.message}`;
  if (err.code === '23514') return `Value rejected by check constraint "${err.constraint}".`;
  if (err.code === '23502') return `Missing required field: ${err.column}.`;
  if (err.code === '23503') return 'This record is referenced by other data and cannot be changed that way.';
  if (err.code === '22P02' || err.code === '22007' || err.code === '22008') return 'One of the values has the wrong format.';
  return err.message;
}

const blank = (v) => (v === undefined || v === null || String(v).trim() === '' ? null : String(v).trim());

// ---------------------------------------------------------------- view helpers
function fmtDate(d) {
  if (!d) return '—';
  const opts = { day: '2-digit', month: 'short', year: 'numeric' };
  if (typeof d === 'string') return new Date(d + 'T00:00:00Z').toLocaleDateString('en-GB', { ...opts, timeZone: 'UTC' });
  return d.toLocaleDateString('en-GB', opts);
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

const today = () => new Date().toISOString().slice(0, 10);

module.exports = {
  STATUSES, DOCUMENT_TYPES, wrap, requireStaff, requireStudent, flash, action, blank,
  view: { fmtDate, fmtDateTime, fmtMoney, statusClass, STATUSES, DOCUMENT_TYPES, today },
};
