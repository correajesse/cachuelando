// Chat cliente ↔ trabajador con filtro anti-evasión y sanciones automáticas.
// (En producción los mensajes viajan por Firebase; aquí la API guarda y modera.)
import { Router } from 'express';
import { query, tx, trackEvent } from '../db.js';
import { HttpError, requireAuth, requireNotSuspended } from '../auth.js';
import { moderateMessage, sanctionForStrike } from '../domain.js';

const r = Router();
r.use(requireAuth);

// Lista de conversaciones
r.get('/', async (req, res) => {
  const { rows } = await query(
    `SELECT DISTINCT ON (other_id) other_id, u.name AS other_name, u.role AS other_role,
            m.body AS last_body, m.blocked AS last_blocked, m.created_at
     FROM (SELECT *, CASE WHEN sender_id = $1 THEN receiver_id ELSE sender_id END AS other_id
           FROM messages WHERE sender_id = $1 OR receiver_id = $1) m
     JOIN users u ON u.id = m.other_id
     ORDER BY other_id, m.created_at DESC`, [req.user.id]);
  res.json(rows.sort((a, b) => new Date(b.created_at) - new Date(a.created_at)));
});

r.get('/:otherId/messages', async (req, res) => {
  const other = (await query('SELECT id, name, role FROM users WHERE id = $1', [req.params.otherId])).rows[0];
  if (!other) throw new HttpError(404, 'Usuario no encontrado');
  const after = Number(req.query.after ?? 0);
  const { rows } = await query(
    `SELECT id, sender_id, receiver_id, created_at, blocked, block_reason,
            CASE WHEN blocked AND sender_id <> $1 THEN NULL ELSE body END AS body
     FROM messages
     WHERE ((sender_id = $1 AND receiver_id = $2) OR (sender_id = $2 AND receiver_id = $1))
       AND id > $3
     ORDER BY id`, [req.user.id, other.id, after]);
  res.json({ other, messages: rows });
});

r.post('/:otherId/messages', requireNotSuspended, async (req, res) => {
  const body = String(req.body?.body ?? '').trim();
  if (!body) throw new HttpError(400, 'Mensaje vacío');
  if (body.length > 1000) throw new HttpError(400, 'Mensaje demasiado largo');
  const other = (await query('SELECT id, role FROM users WHERE id = $1', [req.params.otherId])).rows[0];
  if (!other || other.id === req.user.id) throw new HttpError(404, 'Usuario no encontrado');
  if (!['cliente', 'trabajador'].includes(other.role) || other.role === req.user.role) {
    throw new HttpError(400, 'Solo puedes chatear entre cliente y trabajador');
  }

  const verdict = moderateMessage(body);
  const result = await tx(async (db) => {
    const msg = (await db.query(
      `INSERT INTO messages (sender_id, receiver_id, body, blocked, block_reason)
       VALUES ($1,$2,$3,$4,$5) RETURNING *`,
      [req.user.id, other.id, body, verdict.blocked, verdict.reason])).rows[0];
    await trackEvent('mensaje', req.user.id, { blocked: verdict.blocked }, db);
    if (!verdict.blocked) return { message: msg, sanction: null };

    // Intento de evasión → subir un strike y aplicar la sanción correspondiente
    const strikes = (await db.query(
      'UPDATE users SET strikes = strikes + 1 WHERE id = $1 RETURNING strikes', [req.user.id])).rows[0].strikes;
    const s = sanctionForStrike(strikes);
    if (s.action === 'suspension') {
      await db.query(`UPDATE users SET suspended_until = now() + interval '7 days' WHERE id = $1`, [req.user.id]);
    } else if (s.action === 'bloqueo') {
      await db.query('UPDATE users SET blocked = TRUE WHERE id = $1', [req.user.id]);
    }
    await db.query(
      'INSERT INTO sanctions (user_id, level, action, reason, message_id) VALUES ($1,$2,$3,$4,$5)',
      [req.user.id, s.level, s.action, verdict.reason, msg.id]);
    await trackEvent('evasion_detectada', req.user.id, { reason: verdict.reason, strike: strikes, action: s.action }, db);
    return { message: msg, sanction: { ...s, strikes, reason: verdict.reason } };
  });
  res.status(201).json(result);
});

export default r;
