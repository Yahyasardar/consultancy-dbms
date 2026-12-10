const router = require('express').Router();
const db = require('../db');
const { wrap, flash } = require('../helpers');

router.get('/', (req, res) => {
  const u = req.session.user;
  if (!u) return res.redirect('/login');
  res.redirect(u.kind === 'student' ? '/me' : '/dashboard');
});

router.get('/login', (req, res) => {
  if (req.session.user) return res.redirect('/');
  res.render('login', { title: 'Sign in', error: null, email: '', kind: 'staff' });
});

router.post('/login', wrap(async (req, res) => {
  const { email = '', password = '', kind = 'staff' } = req.body;
  let user = null;

  if (kind === 'student') {
    const s = await db.one('SELECT * FROM fn_student_login($1, $2)', [email, password]);
    if (s) user = { kind: 'student', id: s.student_id, name: `${s.first_name} ${s.last_name}`, role: 'Student' };
  } else {
    const s = await db.one('SELECT * FROM fn_staff_login($1, $2)', [email, password]);
    if (s) user = { kind: 'staff', id: s.staff_id, name: `${s.first_name} ${s.last_name}`, role: s.role };
  }

  if (!user) {
    // the right email and password with the wrong tab selected is a common mistake
    const other = kind === 'student'
      ? await db.one('SELECT 1 FROM fn_staff_login($1, $2)', [email, password])
      : await db.one('SELECT 1 FROM fn_student_login($1, $2)', [email, password]);
    const error = other
      ? `This is a ${kind === 'student' ? 'staff' : 'student'} account. Choose "${kind === 'student' ? 'Staff' : 'Student'}" above and sign in again.`
      : 'Wrong email or password.';
    return res.status(401).render('login', { title: 'Sign in', error, email, kind });
  }
  req.session.regenerate((err) => {
    if (err) throw err;
    req.session.user = user;
    res.redirect('/');
  });
}));

// ------------------------------------------------------------ change password
router.get('/account/password', (req, res) => {
  if (!req.session.user) return res.redirect('/login');
  res.render('password', { title: 'Change password' });
});

router.post('/account/password', wrap(async (req, res) => {
  const u = req.session.user;
  if (!u) return res.redirect('/login');
  const { current = '', next: newPassword = '', confirm = '' } = req.body;
  const fail = (message) => {
    flash(req, 'error', message);
    res.redirect('/account/password');
  };

  if (newPassword.length < 8) return fail('The new password must be at least 8 characters.');
  if (newPassword !== confirm) return fail('The two new passwords do not match.');
  if (newPassword === current) return fail('The new password must be different from the current one.');

  const table = u.kind === 'student' ? 'student' : 'staff';
  const idCol = u.kind === 'student' ? 'student_id' : 'staff_id';
  // the current password is checked by PostgreSQL (pgcrypto), never in JavaScript
  const { rowCount } = await db.query(
    `UPDATE ${table} SET password_hash = fn_hash_password($1)
     WHERE ${idCol} = $2 AND password_hash = public.crypt($3, password_hash)`,
    [newPassword, u.id, current]
  );
  if (!rowCount) return fail('Your current password is not correct.');
  flash(req, 'success', 'Password changed.');
  res.redirect('/');
}));

router.post('/logout', (req, res) => {
  req.session.destroy(() => res.redirect('/login'));
});

module.exports = router;
