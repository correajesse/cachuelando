// Avisos a los usuarios: se guardan en la tabla `notifications` (la app los consulta cada pocos segundos)
// y se envían como notificación push.
//
// Push: en producción se usa Firebase Cloud Messaging (FCM). Para activarlo hace falta un proyecto de
// Firebase de Cachuelando, guardar el token FCM de cada celular y llamar a la API HTTP v1 de FCM aquí.
// Mientras no esté configurado (PUSH_MODE=simulado, el valor por defecto) solo se registra en el log.
import { pool } from './db.js';

const PUSH_SIMULATED = (process.env.PUSH_MODE ?? 'simulado') !== 'fcm';

function sendPush(userId, title, body) {
  if (PUSH_SIMULATED) {
    if (process.env.NODE_ENV !== 'test') console.log(`[push simulado] usuario ${userId}: ${title} — ${body}`);
    return;
  }
  // Aquí iría la llamada a https://fcm.googleapis.com/v1/projects/<proyecto>/messages:send
  console.warn('PUSH_MODE=fcm aún no está implementado; configura Firebase primero');
}

/** Crea un aviso para `userId`. `db` puede ser una transacción. */
export async function notify(userId, { kind, title, body, orderId = null }, db = pool) {
  await db.query(
    'INSERT INTO notifications (user_id, kind, title, body, order_id) VALUES ($1,$2,$3,$4,$5)',
    [userId, kind, title, body, orderId]);
  sendPush(userId, title, body);
}

/** Avisa a todos los administradores (incidentes de seguridad). */
export async function notifyAdmins(payload, db = pool) {
  const admins = (await db.query(`SELECT id FROM users WHERE role = 'admin'`)).rows;
  for (const a of admins) await notify(a.id, payload, db);
}
