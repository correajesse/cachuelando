// Datos del usuario: dirección, disponibilidad del maestro, verificación y avisos.
import { Router } from 'express';
import { query, trackEvent } from '../db.js';
import { HttpError, requireAuth, requireRole, publicUser } from '../auth.js';
import { SECTORS, validateAddress } from '../domain.js';

const r = Router();

r.get('/sectors', (_req, res) => res.json(Object.keys(SECTORS)));

r.use('/me', requireAuth);

// Dirección del cliente (solo la ve el maestro cuando el trabajo está pagado y activo)
r.put('/me/address', requireRole('cliente'), async (req, res) => {
  const v = validateAddress(req.body ?? {});
  if (!v.ok) throw new HttpError(400, v.errors[0], { errors: v.errors });
  const a = v.address;
  const { rows } = await query(
    `UPDATE users SET address_sector = $2, address_main_street = $3, address_cross_street = $4,
       address_house_number = $5, address_reference = $6, lat = $7, lng = $8 WHERE id = $1 RETURNING *`,
    [req.user.id, a.sector, a.main_street, a.cross_street, a.house_number, a.reference || null, v.lat, v.lng]);
  res.json({ user: publicUser(rows[0]) });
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
