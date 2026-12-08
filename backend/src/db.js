import pg from 'pg';

// En la PC: Postgres en Podman. En Render: la base de Neon (DATABASE_URL trae ?sslmode=require).
const url = process.env.DATABASE_URL ?? 'postgres://cachuelo:cachuelo_dev@localhost:5432/cachuelando';
export const pool = new pg.Pool({
  connectionString: url.replace(/[?&]sslmode=[^&]*/g, '').replace(/[?&]channel_binding=[^&]*/g, ''),
  ssl: /sslmode=require|neon\.tech/.test(url) ? { rejectUnauthorized: true } : undefined,
  max: Number(process.env.DB_POOL_MAX ?? 5),
});

export const query = (text, params) => pool.query(text, params);

/** Ejecuta fn dentro de una transacción. */
export async function tx(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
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

/** Pipeline de datos: registra un evento de la app. */
export function trackEvent(type, userId, payload = {}, db = pool) {
  return db.query('INSERT INTO events (type, user_id, payload) VALUES ($1, $2, $3)',
    [type, userId, payload]);
}
