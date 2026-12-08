// Panel Admin: KPIs, verificación, disputas y sanciones
import { Router } from 'express';
import { query, tx, trackEvent } from '../db.js';
import { HttpError, requireAuth, requireRole } from '../auth.js';
import { maskAccount, payoutsCsv, LIMITS, validateAd } from '../domain.js';
import { notify } from '../notify.js';

const r = Router();
r.use(requireAuth, requireRole('admin'));

r.get('/kpis', async (_req, res) => {
  const one = async (sql) => (await query(sql)).rows[0];
  const weekly = (await query(
    `SELECT to_char(date_trunc('week', completed_at), 'YYYY-MM-DD') AS week, COUNT(*)::int AS completed,
            SUM(commission_cents)::int AS commission_cents
     FROM orders WHERE status = 'completado' AND completed_at > now() - interval '8 weeks'
     GROUP BY 1 ORDER BY 1`)).rows;
  const response = await one(
    `SELECT ROUND(AVG(EXTRACT(EPOCH FROM (accepted_at - created_at)) / 60)::numeric, 1)::float AS avg_minutes,
            ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'expirado' AND accepted_at IS NULL)
                  / NULLIF(COUNT(*), 0), 1)::float AS unanswered_pct
     FROM orders WHERE created_at > now() - interval '8 weeks'`);
  const incidents = await one(`SELECT COUNT(*) FILTER (WHERE status = 'abierto')::int AS open FROM incidents`);
  const ads = await one(
    `SELECT COALESCE(SUM(monthly_cents) FILTER (WHERE active), 0)::int AS monthly_cents,
            COUNT(*) FILTER (WHERE active)::int AS active FROM ads`);
  const noShows = await one(
    `SELECT COUNT(*)::int AS n, COUNT(DISTINCT worker_id)::int AS workers FROM orders
     WHERE no_show AND scheduled_for > now() - interval '30 days'`);
  const evasion = await one(
    `SELECT COUNT(*)::int AS total,
            COUNT(*) FILTER (WHERE created_at > now() - interval '7 days')::int AS last_7_days
     FROM sanctions`);
  const revenue = await one(
    `SELECT COALESCE(SUM(commission_cents), 0)::int AS total_cents,
            COALESCE(SUM(price_cents), 0)::int AS gmv_cents
     FROM orders WHERE status = 'completado'`);
  const held = await one(`SELECT COALESCE(SUM(amount_cents),0)::int AS cents, COUNT(*)::int AS n FROM payments WHERE status = 'retenido'`);
  const toPay = await one(
    `SELECT COALESCE(SUM(o.worker_payout_cents),0)::int AS cents, COUNT(DISTINCT o.worker_id)::int AS workers
     FROM orders o JOIN payments p ON p.order_id = o.id WHERE p.status = 'liberado' AND o.payout_id IS NULL`);
  const rating = await one(`SELECT ROUND(AVG(stars)::numeric, 2)::float AS avg FROM ratings`);
  const ranking = (await query(
    `SELECT u.id, u.name, ROUND(AVG(r.stars)::numeric, 1)::float AS rating,
            COUNT(DISTINCT o.id)::int AS jobs
     FROM users u
     JOIN orders o ON o.worker_id = u.id AND o.status = 'completado'
     LEFT JOIN ratings r ON r.order_id = o.id AND r.ratee_id = u.id
     WHERE u.role = 'trabajador' GROUP BY u.id ORDER BY rating DESC NULLS LAST, jobs DESC LIMIT 10`)).rows;
  res.json({ weekly, response, evasion, revenue, held, toPay, rating, ranking, incidents, noShows, ads });
});

r.get('/users', async (_req, res) => {
  res.json((await query(
    `SELECT id, role, name, email, cedula, verified, featured, strikes, suspended_until, blocked, created_at,
            background_code, background_checked_at, available, jobs_paused_until,
            (SELECT COUNT(*)::int FROM orders o WHERE o.worker_id = users.id AND o.no_show
               AND o.scheduled_for > now() - interval '30 days') AS no_shows,
            background_checked_at + interval '${LIMITS.backgroundMonths} months' AS background_expires_at
     FROM users WHERE role <> 'admin' ORDER BY verified, role DESC, id`)).rows);
});

r.post('/users/:id/verify', async (req, res) => {
  // El admin revisó cédula y certificado de antecedentes (vale 6 meses)
  const w = (await query(`SELECT background_code FROM users WHERE id = $1 AND role = 'trabajador'`, [req.params.id])).rows[0];
  if (!w) throw new HttpError(404, 'Trabajador no encontrado');
  if (!w.background_code) throw new HttpError(409, 'El maestro aún no envía su certificado de antecedentes');
  await query('UPDATE users SET verified = TRUE, background_checked_at = now() WHERE id = $1', [req.params.id]);
  await notify(Number(req.params.id), { kind: 'verificado', title: '¡Ya estás verificado!',
    body: 'Los clientes ya pueden encontrarte. Renueva tu certificado de antecedentes cada 6 meses.' });
  await trackEvent('trabajador_verificado', req.user.id, { worker_id: Number(req.params.id) });
  res.json({ ok: true });
});

r.post('/users/:id/featured', async (req, res) => {
  await query('UPDATE users SET featured = $2 WHERE id = $1', [req.params.id, !!req.body?.featured]);
  res.json({ ok: true });
});

r.post('/users/:id/pardon', async (req, res) => {
  await query('UPDATE users SET blocked = FALSE, suspended_until = NULL, jobs_paused_until = NULL, strikes = 0 WHERE id = $1',
    [req.params.id]);
  res.json({ ok: true });
});

// Bloqueo inmediato (por ejemplo, después de un incidente de seguridad)
r.post('/users/:id/block', async (req, res) => {
  const { rowCount } = await query(`UPDATE users SET blocked = TRUE, available = FALSE WHERE id = $1 AND role <> 'admin'`,
    [req.params.id]);
  if (!rowCount) throw new HttpError(404, 'Usuario no encontrado');
  await trackEvent('usuario_bloqueado', req.user.id, { user_id: Number(req.params.id) });
  res.json({ ok: true });
});

// ---- Incidentes de seguridad (botón de ayuda, código de llegada equivocado) ----
// ---- Publicidad de ferreterías ----
r.get('/ads', async (_req, res) => {
  res.json((await query(
    `SELECT a.*,
            (SELECT COUNT(*)::int FROM ad_events e WHERE e.ad_id = a.id AND e.kind = 'vista') AS views,
            (SELECT COUNT(*)::int FROM ad_events e WHERE e.ad_id = a.id AND e.kind = 'clic') AS clicks
     FROM ads a ORDER BY a.active DESC, a.id DESC`)).rows);
});

r.post('/ads', async (req, res) => {
  const trades = (await query('SELECT slug FROM trades')).rows.map((t) => t.slug);
  const v = validateAd(req.body ?? {}, trades);
  if (!v.ok) throw new HttpError(400, v.errors[0], { errors: v.errors });
  const a = v.ad;
  const { rows } = await query(
    `INSERT INTO ads (advertiser, title, body, coupon, trade_slugs, monthly_cents) VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
    [a.advertiser, a.title, a.body, a.coupon, a.trade_slugs, a.monthly_cents]);
  await trackEvent('anuncio_creado', req.user.id, { ad_id: rows[0].id });
  res.status(201).json(rows[0]);
});

r.post('/ads/:id/active', async (req, res) => {
  const { rowCount } = await query('UPDATE ads SET active = $2 WHERE id = $1', [req.params.id, !!req.body?.active]);
  if (!rowCount) throw new HttpError(404, 'Anuncio no encontrado');
  res.json({ ok: true });
});

r.get('/incidents', async (_req, res) => {
  res.json((await query(
    `SELECT i.*, o.title, o.status AS order_status, o.address_sector, o.address_detail,
            c.id AS client_id, c.name AS client_name, w.id AS worker_id, w.name AS worker_name,
            rb.name AS reported_by_name
     FROM incidents i JOIN orders o ON o.id = i.order_id
     JOIN users c ON c.id = o.client_id JOIN users w ON w.id = o.worker_id
     LEFT JOIN users rb ON rb.id = i.reported_by
     ORDER BY i.status, i.created_at DESC LIMIT 50`)).rows);
});

r.post('/incidents/:id/handle', async (req, res) => {
  const { rowCount } = await query(
    `UPDATE incidents SET status = 'atendido', handled_at = now() WHERE id = $1 AND status = 'abierto'`, [req.params.id]);
  if (!rowCount) throw new HttpError(404, 'Incidente no encontrado o ya atendido');
  await trackEvent('incidente_atendido', req.user.id, { incident_id: Number(req.params.id) });
  res.json({ ok: true });
});

r.get('/sanctions', async (_req, res) => {
  res.json((await query(
    `SELECT s.*, u.name AS user_name, u.role AS user_role, m.body AS message, o.title AS order_title
     FROM sanctions s JOIN users u ON u.id = s.user_id LEFT JOIN messages m ON m.id = s.message_id
     LEFT JOIN orders o ON o.id = s.order_id
     ORDER BY s.created_at DESC LIMIT 50`)).rows);
});

r.get('/disputes', async (_req, res) => {
  res.json((await query(
    `SELECT d.*, o.title, o.price_cents, c.name AS client_name, w.name AS worker_name, ob.name AS opened_by_name
     FROM disputes d JOIN orders o ON o.id = d.order_id
     JOIN users c ON c.id = o.client_id JOIN users w ON w.id = o.worker_id
     JOIN users ob ON ob.id = d.opened_by
     ORDER BY d.status, d.created_at DESC`)).rows);
});

// Resolver disputa: liberar al trabajador o reembolsar al cliente
r.post('/disputes/:id/resolve', async (req, res) => {
  const resolution = req.body?.resolution;
  if (!['liberar', 'reembolsar'].includes(resolution)) throw new HttpError(400, 'Resolución inválida');
  await tx(async (db) => {
    const d = (await db.query('SELECT * FROM disputes WHERE id = $1 FOR UPDATE', [req.params.id])).rows[0];
    if (!d) throw new HttpError(404, 'Disputa no encontrada');
    if (d.status === 'resuelta') throw new HttpError(409, 'Esta disputa ya fue resuelta');
    await db.query(`UPDATE disputes SET status = 'resuelta', resolution = $2, resolved_at = now() WHERE id = $1`,
      [d.id, resolution]);
    if (resolution === 'liberar') {
      await db.query(`UPDATE payments SET status = 'liberado', settled_at = now() WHERE order_id = $1`, [d.order_id]);
      await db.query(`UPDATE orders SET status = 'completado', completed_at = now() WHERE id = $1`, [d.order_id]);
    } else {
      await db.query(`UPDATE payments SET status = 'reembolsado', settled_at = now() WHERE order_id = $1`, [d.order_id]);
      await db.query(`UPDATE orders SET status = 'reembolsado' WHERE id = $1`, [d.order_id]);
    }
    const o = (await db.query('SELECT client_id, worker_id, title FROM orders WHERE id = $1', [d.order_id])).rows[0];
    const body = resolution === 'liberar' ? 'Revisamos el caso y liberamos el pago al maestro.'
      : 'Revisamos el caso y devolvimos el dinero al cliente.';
    for (const uid of [o.client_id, o.worker_id]) {
      await notify(uid, { kind: 'disputa_resuelta', orderId: d.order_id, title: `Se resolvió el reclamo de "${o.title}"`, body }, db);
    }
    await trackEvent('disputa_resuelta', req.user.id, { dispute_id: d.id, resolution }, db);
  });
  res.json({ ok: true });
});

// ---- Pagos a trabajadores ----
// Pedidos liberados que aún no se transfieren, agrupados por trabajador
const PENDING_SQL = `
  SELECT u.id AS worker_id, u.name, u.email, u.bank_name, u.bank_account_type, u.bank_account_number,
         u.bank_holder_name, u.bank_holder_id,
         SUM(o.worker_payout_cents)::int AS amount_cents, COUNT(*)::int AS orders_count,
         MIN(o.completed_at) AS oldest
  FROM orders o JOIN payments p ON p.order_id = o.id JOIN users u ON u.id = o.worker_id
  WHERE p.status = 'liberado' AND o.payout_id IS NULL
  GROUP BY u.id ORDER BY amount_cents DESC`;

r.get('/payouts/pending', async (_req, res) => {
  const rows = (await query(PENDING_SQL)).rows;
  res.json(rows.map(({ bank_account_number: n, ...w }) => ({
    ...w, has_bank: !!n, masked: maskAccount(n) })));
});

// Archivo para pagos masivos en la banca empresarial (solo trabajadores con cuenta registrada)
r.get('/payouts/pending.csv', async (req, res) => {
  const rows = (await query(PENDING_SQL)).rows.filter((w) => w.bank_account_number);
  await trackEvent('pagos_csv_descargado', req.user.id, { workers: rows.length });
  res.type('text/csv').attachment(`pagos-cachuelando-${new Date().toISOString().slice(0, 10)}.csv`)
    .send(payoutsCsv(rows));
});

// Registrar que ya se le transfirió al trabajador todo lo pendiente
r.post('/payouts', async (req, res) => {
  const workerId = Number(req.body?.worker_id);
  const reference = String(req.body?.reference ?? '').trim();
  if (!reference) throw new HttpError(400, 'Escribe el número de comprobante de la transferencia');
  const payout = await tx(async (db) => {
    const w = (await db.query(
      `SELECT id, bank_name, bank_account_type, bank_account_number, bank_holder_name, bank_holder_id
       FROM users WHERE id = $1 AND role = 'trabajador' FOR UPDATE`, [workerId])).rows[0];
    if (!w) throw new HttpError(404, 'Trabajador no encontrado');
    if (!w.bank_account_number) throw new HttpError(409, 'El trabajador aún no registra su cuenta bancaria');
    const orders = (await db.query(
      `SELECT o.id, o.worker_payout_cents FROM orders o JOIN payments p ON p.order_id = o.id
       WHERE o.worker_id = $1 AND p.status = 'liberado' AND o.payout_id IS NULL FOR UPDATE OF o`, [w.id])).rows;
    if (!orders.length) throw new HttpError(409, 'No hay pagos pendientes para este trabajador');
    const amount = orders.reduce((a, o) => a + o.worker_payout_cents, 0);
    const { id: _id, ...bank } = w;
    const p = (await db.query(
      `INSERT INTO payouts (worker_id, amount_cents, orders_count, bank_snapshot, reference, created_by)
       VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
      [w.id, amount, orders.length, bank, reference, req.user.id])).rows[0];
    await db.query('UPDATE orders SET payout_id = $1 WHERE id = ANY($2)', [p.id, orders.map((o) => o.id)]);
    await trackEvent('pago_transferido', req.user.id,
      { worker_id: w.id, payout_id: p.id, amount_cents: amount, orders: orders.length }, db);
    return p;
  });
  res.status(201).json(payout);
});

r.get('/payouts', async (_req, res) => {
  res.json((await query(
    `SELECT p.id, p.amount_cents, p.orders_count, p.reference, p.created_at, u.name AS worker_name,
            p.bank_snapshot->>'bank_name' AS bank_name, p.bank_snapshot->>'bank_account_number' AS account
     FROM payouts p JOIN users u ON u.id = p.worker_id ORDER BY p.created_at DESC LIMIT 30`)).rows
    .map(({ account, ...p }) => ({ ...p, masked: maskAccount(account) })));
});

export default r;
