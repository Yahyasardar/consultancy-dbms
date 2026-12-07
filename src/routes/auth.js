const router = require('express').Router();
const db = require('../db');
const { wrap } = require('../helpers');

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
    return res.status(401).render('login', { title: 'Sign in', error: 'Wrong email or password.', email, kind });
  }
  req.session.regenerate((err) => {
    if (err) throw err;
    req.session.user = user;
    res.redirect('/');
  });
}));

router.post('/logout', (req, res) => {
  req.session.destroy(() => res.redirect('/login'));
});

module.exports = router;
