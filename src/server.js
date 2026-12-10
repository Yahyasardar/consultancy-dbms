require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });
const path = require('path');
const express = require('express');
const session = require('express-session');
const helpers = require('./helpers');

const app = express();
app.set('view engine', 'ejs');
app.set('views', path.join(__dirname, '..', 'views'));

app.use(express.urlencoded({ extended: false }));
app.use(express.static(path.join(__dirname, '..', 'public')));
// IBM Plex fonts served from node_modules (no internet needed)
for (const font of ['ibm-plex-sans', 'ibm-plex-mono']) {
  app.use('/fonts', express.static(path.join(__dirname, '..', 'node_modules', '@fontsource', font, 'files'), { maxAge: '30d' }));
}
app.use(
  session({
    secret: process.env.SESSION_SECRET || 'dev-secret',
    resave: false,
    saveUninitialized: false,
    cookie: { httpOnly: true, sameSite: 'lax', maxAge: 8 * 60 * 60 * 1000 },
  })
);

// expose the user, a one-time flash message and the view helpers
app.use((req, res, next) => {
  res.locals.user = req.session.user || null;
  res.locals.flash = req.session.flash || null;
  res.locals.old = req.session.old || null; // form values kept after an error
  res.locals.path = req.path;
  Object.assign(res.locals, helpers.view);
  // flash message and kept form values are cleared once a page shows them
  const render = res.render.bind(res);
  res.render = (...args) => {
    delete req.session.flash;
    delete req.session.old;
    return render(...args);
  };
  next();
});

app.use(require('./routes/auth'));
app.use(require('./routes/student'));
app.use(require('./routes/staff'));
app.use(require('./routes/admin'));

app.use((req, res) => res.status(404).render('error', { title: 'Not found', message: 'That page does not exist.' }));

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  // upload problems (e.g. file over 5 MB) go back to the form with a message
  if (err.name === 'MulterError') {
    helpers.flash(req, 'error', err.code === 'LIMIT_FILE_SIZE'
      ? 'That file is larger than 5 MB. Please upload a smaller PDF, JPG or PNG.'
      : `Upload failed: ${err.message}`);
    return res.redirect(req.get('Referrer') || '/');
  }
  console.error(err);
  res.status(500).render('error', { title: 'Something went wrong', message: err.message });
});

const port = process.env.PORT || 3000;
app
  .listen(port, () => console.log(`Consultancy app running at http://localhost:${port}`))
  .on('error', (err) => {
    if (err.code === 'EADDRINUSE') {
      console.error(`Port ${port} is already in use - the app is probably already running.`);
      console.error(`Open http://localhost:${port}, or close the other copy (Ctrl+C in its window) and try again.`);
      process.exit(1);
    }
    throw err;
  });
