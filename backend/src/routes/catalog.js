import { Router } from 'express';
import { query, trackEvent } from '../db.js';
import { HttpError, requireAuth, requireRole } from '../auth.js';
import { distanceKm, LIMITS } from '../domain.js';

const r = Router();

r.get('/trades', async (_req, res) => {
  res.json((await query('SELECT * FROM trades ORDER BY id')).rows);
});

const WORKER_STATS = `
  SELECT u.id, u.name, u.lat, u.lng, u.verified, u.featured, u.available, u.background_checked_at,
         COALESCE(ROUND(AVG(rt.stars)::numeric, 1), 0)::float AS rating,
         (SELECT COUNT(*) FROM orders o WHERE o.worker_id = u.id AND o.status = 'completado')::int AS jobs_done,
         (SELECT COUNT(*) FROM orders o WHERE o.worker_id = u.id AND o.no_show
            AND o.scheduled_for > now() - interval '30 days')::int AS no_shows,
         (SELECT array_agg(DISTINCT t.name) FROM services s JOIN trades t ON t.id = s.trade_id
           WHERE s.worker_id = u.id AND s.active) AS trades
  FROM users u
  LEFT JOIN ratings rt ON rt.ratee_id = u.id
  WHERE u.role = 'trabajador' AND u.verified AND NOT u.blocked
    AND (u.suspended_until IS NULL OR u.suspended_until < now())
    -- el certificado de antecedentes se renueva cada ${LIMITS.backgroundMonths} meses
    AND u.background_checked_at > now() - interval '${LIMITS.backgroundMonths} months'`;

/** Punto desde donde medir la distancia: GPS del celular (validado) o la dirección guardada. */
function origin(req) {
  const qlat = Number(req.query.lat), qlng = Number(req.query.lng);
  if (Number.isFinite(qlat) && Number.isFinite(qlng) && Math.abs(qlat) <= 90 && Math.abs(qlng) <= 180) {
    return { lat: qlat, lng: qlng };
  }
  return { lat: req.user.lat ?? 0.3517, lng: req.user.lng ?? -78.1223 };
}

// Buscar trabajadores verificados cerca del cliente
r.get('/workers', requireAuth, async (req, res) => {
  const { trade, q } = req.query;
  // Ubicación del celular si la app la manda; si no, la del sector de la dirección del cliente
  const { lat, lng } = origin(req);
  const params = [];
  let sql = WORKER_STATS;
  if (trade) {
    params.push(trade);
    sql += ` AND EXISTS (SELECT 1 FROM services s JOIN trades t ON t.id = s.trade_id
                         WHERE s.worker_id = u.id AND s.active AND t.slug = $${params.length})`;
  }
  if (q) {
    params.push(`%${q}%`);
    sql += ` AND (u.name ILIKE $${params.length} OR EXISTS (
               SELECT 1 FROM services s JOIN trades t ON t.id = s.trade_id
               WHERE s.worker_id = u.id AND s.active
                 AND (s.title ILIKE $${params.length} OR t.name ILIKE $${params.length}
                      OR t.slug ILIKE $${params.length})))`;
  }
  sql += ' AND u.available AND (u.jobs_paused_until IS NULL OR u.jobs_paused_until < now()) GROUP BY u.id';
  const workers = (await query(sql, params)).rows
    .map((w) => ({ ...w, distance_km: Math.round(distanceKm(lat, lng, w.lat, w.lng) * 10) / 10 }))
    // Plan Destacado primero; los que dejaron plantado a un cliente en los últimos 30 días van al final
    .sort((a, b) => (b.featured - a.featured) || (a.no_shows - b.no_shows) || (a.distance_km - b.distance_km));
  await trackEvent('busqueda', req.user.id, { trade: trade ?? null, q: q ?? null, results: workers.length });
  res.json(workers.map(({ lat: _a, lng: _b, no_shows: _c, ...w }) => w));
});

r.get('/workers/:id', requireAuth, async (req, res) => {
  const { rows } = await query(`${WORKER_STATS} AND u.id = $1 GROUP BY u.id`, [req.params.id]);
  if (!rows[0]) throw new HttpError(404, 'Trabajador no encontrado');
  const services = (await query(
    `SELECT s.id, s.title, s.price_cents, t.name AS trade FROM services s
     JOIN trades t ON t.id = s.trade_id WHERE s.worker_id = $1 AND s.active ORDER BY s.price_cents`,
    [req.params.id])).rows;
  const reviews = (await query(
    `SELECT r.stars, r.comment, u.name AS author, r.created_at FROM ratings r
     JOIN users u ON u.id = r.rater_id WHERE r.ratee_id = $1 ORDER BY r.created_at DESC LIMIT 5`,
    [req.params.id])).rows;
  const { lat, lng, ...worker } = rows[0];
  const o = origin(req);
  const distance_km = Math.round(distanceKm(o.lat, o.lng, lat, lng) * 10) / 10;
  res.json({ ...worker, distance_km, services, reviews });
});

// --- Servicios del trabajador (App Trabajador: publica servicios y precio) ---
r.get('/me/services', requireAuth, requireRole('trabajador'), async (req, res) => {
  res.json((await query(
    `SELECT s.id, s.title, s.price_cents, s.active, t.slug AS trade_slug, t.name AS trade
     FROM services s JOIN trades t ON t.id = s.trade_id WHERE s.worker_id = $1 ORDER BY s.id`,
    [req.user.id])).rows);
});

r.post('/me/services', requireAuth, requireRole('trabajador'), async (req, res) => {
  const { trade_slug, title, price_cents } = req.body ?? {};
  const trade = (await query('SELECT id FROM trades WHERE slug = $1', [trade_slug])).rows[0];
  if (!trade) throw new HttpError(400, 'Oficio inválido');
  if (!title?.trim()) throw new HttpError(400, 'Ponle un nombre al servicio');
  if (!Number.isInteger(price_cents) || price_cents < 100) throw new HttpError(400, 'El precio mínimo es $1');
  const { rows } = await query(
    'INSERT INTO services (worker_id, trade_id, title, price_cents) VALUES ($1,$2,$3,$4) RETURNING *',
    [req.user.id, trade.id, title.trim(), price_cents]);
  res.status(201).json(rows[0]);
});

r.delete('/me/services/:id', requireAuth, requireRole('trabajador'), async (req, res) => {
  const { rowCount } = await query('UPDATE services SET active = FALSE WHERE id = $1 AND worker_id = $2',
    [req.params.id, req.user.id]);
  if (!rowCount) throw new HttpError(404, 'Servicio no encontrado');
  res.status(204).end();
});

export default r;
