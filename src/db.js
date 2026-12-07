const { Pool, types } = require('pg');

// Keep DATE columns as 'YYYY-MM-DD' strings (no timezone shifting).
types.setTypeParser(1082, (v) => v);
// NUMERIC as JS numbers (amounts here are small enough).
types.setTypeParser(1700, (v) => (v === null ? null : Number(v)));
// COUNT(*) returns bigint.
types.setTypeParser(20, (v) => Number(v));

const pool = new Pool({ options: '-c search_path=consultancy,public' });

async function query(text, params) {
  return pool.query(text, params);
}

async function one(text, params) {
  const { rows } = await pool.query(text, params);
  return rows[0] || null;
}

async function many(text, params) {
  const { rows } = await pool.query(text, params);
  return rows;
}

// Run several statements in one transaction. `remarks` is passed to the
// BR8 history trigger through the app.remarks setting.
async function tx(fn, { remarks } = {}) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    if (remarks) await client.query("SELECT set_config('app.remarks', $1, true)", [remarks]);
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
}

module.exports = { pool, query, one, many, tx };
