// Regenerates sql/database_full.sql from the individual SQL files, so the
// one-file script never drifts from the files the app and tests use.
//   npm run db:bundle
const fs = require('fs');
const path = require('path');

const SQL_DIR = path.join(__dirname, '..', 'sql');
const PARTS = ['01_schema.sql', '02_functions_triggers.sql', '03_views.sql', '07_procedures.sql', '04_seed.sql'];

const HEADER = `-- =====================================================================
-- Study Abroad & Education Consultancy Management System
-- CS 341 Database Systems - complete database script (PostgreSQL 14+)
-- =====================================================================
-- Builds everything in one run: schema, triggers and functions, views,
-- stored procedures and demo data.
--
--   createdb consultancy
--   psql -d consultancy -f database_full.sql
--
-- The script drops and recreates the "consultancy" schema, so it can be
-- run again at any time. It needs the pgcrypto extension (included with
-- the standard PostgreSQL installation).
-- The business-rule tests are in 06_rule_tests.sql and
-- 07_procedure_tests.sql and are run separately.
--
-- GENERATED FILE: edit the numbered files and run  npm run db:bundle
-- =====================================================================`;

const body = PARTS.map((f) => fs.readFileSync(path.join(SQL_DIR, f), 'utf8').replace(/\r\n/g, '\n').trim());
fs.writeFileSync(path.join(SQL_DIR, 'database_full.sql'), [HEADER, ...body].join('\n\n\n') + '\n');
console.log(`sql/database_full.sql rebuilt from ${PARTS.join(', ')}`);
