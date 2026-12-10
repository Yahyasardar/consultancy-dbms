require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });
// Creates the "consultancy" database (if needed), loads the schema,
// triggers, views, seed data and stored procedures, then runs the
// business-rule and stored-procedure tests.
//   npm run db:setup          full rebuild + tests
//   npm run db:test           tests only
const fs = require('fs');
const path = require('path');
const { Client } = require('pg');

const DB_NAME = process.env.PGDATABASE || 'consultancy';
const SQL_DIR = path.join(__dirname, '..', 'sql');
const testsOnly = process.argv.includes('--tests-only');

async function ensureDatabase() {
  const admin = new Client({ database: 'postgres' });
  await admin.connect();
  const { rowCount } = await admin.query('SELECT 1 FROM pg_database WHERE datname = $1', [DB_NAME]);
  if (!rowCount) {
    await admin.query(`CREATE DATABASE "${DB_NAME}"`);
    console.log(`Created database ${DB_NAME}`);
  }
  await admin.end();
}

async function runFile(client, file) {
  const sql = fs.readFileSync(path.join(SQL_DIR, file), 'utf8');
  await client.query(sql);
  console.log(`  ✓ ${file}`);
}

async function main() {
  if (!testsOnly) {
    require('./bundle-sql');
    await ensureDatabase();
  }
  const client = new Client({ database: DB_NAME });
  await client.connect();

  if (!testsOnly) {
    console.log('Loading SQL files:');
    for (const f of ['01_schema.sql', '02_functions_triggers.sql', '03_views.sql', '04_seed.sql',
                     '07_procedures.sql']) {
      await runFile(client, f);
    }
  }

  let pass = 0, fail = 0;
  client.on('notice', (n) => {
    if (n.message.startsWith('PASS')) pass++;
    if (n.message.startsWith('FAIL')) fail++;
    console.log('  ' + n.message);
  });
  console.log('\nBusiness-rule tests:');
  await runFile(client, '06_rule_tests.sql');
  console.log('\nStored-procedure tests:');
  await runFile(client, '07_procedure_tests.sql');
  console.log(`\n${pass} passed, ${fail} failed`);

  // rolled-back test inserts still advance the sequences; close the gaps
  await client.query(`
    DO $$
    DECLARE t TEXT; c TEXT;
    BEGIN
      FOR t, c IN VALUES ('staff','staff_id'), ('student','student_id'), ('university','university_id'),
                         ('program','program_id'), ('intake','intake_id'), ('application','application_id'),
                         ('document','document_id'), ('offer_condition','condition_id'),
                         ('application_status_history','history_id')
      LOOP
        EXECUTE format('SELECT setval(pg_get_serial_sequence(%L, %L), COALESCE((SELECT MAX(%I) FROM consultancy.%I), 0) + 1, false)',
                       'consultancy.' || t, c, c, t);
      END LOOP;
    END $$;`);
  await client.end();
  if (fail) process.exitCode = 1;
}

main().catch((err) => {
  console.error('\nSetup failed:', err.message);
  if (err.where) console.error(err.where);
  process.exit(1);
});
