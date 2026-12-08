// Datos del usuario: dirección, disponibilidad del maestro, verificación y avisos.
import { Router } from 'express';
import { query, trackEvent } from '../db.js';
import { HttpError, requireAuth, requireRole, publicUser } from '../auth.js';
import { SECTORS, validateAddress, adMatchesTrades, insideEcuador, nearestSector } from '../domain.js';

const r = Router();

r.get('/sectors', (_req, res) => res.json(Object.keys(SECTORS)));

// Sector de Ibarra más cercano a la ubicación del celular (para actualizar la dirección)
r.get('/sectors/near', (req, res) => {
  const lat = Number(req.query.lat), lng = Number(req.query.lng);
  if (!insideEcuador(lat, lng)) throw new HttpError(400, 'Ubicación inválida');
  res.json(nearestSector(lat, lng));
});

r.use('/me', requireAuth);

/** Punto exacto del GPS si viene y cae en el sector elegido; si no, el centro del sector. */
function point(body, v) {
  const lat = Number(body?.lat), lng = Number(body?.lng);
  if (insideEcuador(lat, lng) && nearestSector(lat, lng).name === v.address.sector) return [lat, lng];
  return [v.lat, v.lng];
}

// Dirección del cliente (solo la ve el maestro cuando el trabajo está pagado y activo)
r.put('/me/address', requireRole('cliente'), async (req, res) => {
  const v = validateAddress(req.body ?? {});
  if (!v.ok) throw new HttpError(400, v.errors[0], { errors: v.errors });
  const a = v.address;
  const { rows } = await query(
    `UPDATE users SET address_sector = $2, address_main_street = $3, address_cross_street = $4,
       address_house_number = $5, address_reference = $6, lat = $7, lng = $8 WHERE id = $1 RETURNING *`,
    [req.user.id, a.sector, a.main_street, a.cross_street, a.house_number, a.reference || null, ...point(req.body, v)]);
  res.json({ user: publicUser(rows[0]) });
});

// Zona de trabajo del maestro: los clientes ven la distancia desde aquí
r.get('/me/location', requireRole('trabajador'), (req, res) => {
  const { lat, lng } = req.user;
  res.json(lat == null ? null : { lat, lng, near: nearestSector(lat, lng) });
});

r.put('/me/location', requireRole('trabajador'), async (req, res) => {
  const lat = Number(req.body?.lat), lng = Number(req.body?.lng);
  if (!insideEcuador(lat, lng)) throw new HttpError(400, 'La ubicación debe estar en Ecuador');
  await query('UPDATE users SET lat = $2, lng = $3 WHERE id = $1', [req.user.id, lat, lng]);
  await trackEvent('ubicacion_maestro', req.user.id);
  res.json({ lat, lng, near: nearestSector(lat, lng) });
});

// El maestro se pone "disponible" o "no disponible" para nuevas solicitudes
r.put('/me/availability', requireRole('trabajador'), async (req, res) => {
  const { rows } = await query('UPDATE users SET available = $2 WHERE id = $1 RETURNING *',
    [req.user.id, !!req.body?.available]);
  res.json({ user: publicUser(rows[0]) });
});

// El maestro registra el n.º de su certificado de antecedentes penales para que el admin lo revise
r.put('/me/verification', requireRole('trabajador'), async (req, res) => {
  const code = String(req.body?.background_code ?? '').trim().toUpperCase();
  if (!/^[A-Z0-9-]{6,30}$/.test(code)) throw new HttpError(400, 'Escribe el número del certificado tal como aparece');
  const { rows } = await query('UPDATE users SET background_code = $2 WHERE id = $1 RETURNING *', [req.user.id, code]);
  await trackEvent('antecedentes_enviados', req.user.id);
  res.json({ user: publicUser(rows[0]) });
});

// Ofertas de ferreterías para los oficios del maestro (se cuenta cada vista)
r.get('/me/ads', requireRole('trabajador'), async (req, res) => {
  const trades = (await query(
    `SELECT DISTINCT t.slug FROM services s JOIN trades t ON t.id = s.trade_id WHERE s.worker_id = $1 AND s.active`,
    [req.user.id])).rows.map((r) => r.slug);
  const ads = (await query(
    `SELECT id, advertiser, title, body, coupon, trade_slugs FROM ads WHERE active ORDER BY id`)).rows
    .filter((a) => adMatchesTrades(a, trades)).slice(0, 3);
  if (ads.length) {
    await query(`INSERT INTO ad_events (ad_id, user_id, kind) SELECT unnest($1::int[]), $2, 'vista'`,
      [ads.map((a) => a.id), req.user.id]);
  }
  res.json(ads.map(({ trade_slugs: _t, ...a }) => a));
});

// El maestro tocó la oferta para ver el cupón
r.post('/me/ads/:id/click', requireRole('trabajador'), async (req, res) => {
  const { rowCount } = await query(
    `INSERT INTO ad_events (ad_id, user_id, kind) SELECT id, $2, 'clic' FROM ads WHERE id = $1 AND active`,
    [req.params.id, req.user.id]);
  if (!rowCount) throw new HttpError(404, 'Oferta no encontrada');
  res.json({ ok: true });
});

// Avisos: la app pide los nuevos (after = último id que ya tiene)
r.get('/me/notifications', async (req, res) => {
  const after = Number(req.query.after ?? 0);
  const items = (await query(
    `SELECT id, kind, title, body, order_id, read_at, created_at FROM notifications
     WHERE user_id = $1 AND id > $2 ORDER BY id DESC LIMIT 50`, [req.user.id, after])).rows;
  const unread = (await query(
    'SELECT COUNT(*)::int AS n FROM notifications WHERE user_id = $1 AND read_at IS NULL', [req.user.id])).rows[0].n;
  res.json({ unread, items });
});

r.post('/me/notifications/read', async (req, res) => {
  await query('UPDATE notifications SET read_at = now() WHERE user_id = $1 AND read_at IS NULL', [req.user.id]);
  res.json({ ok: true });
});

export default r;
