// Tareas automáticas que corren cada minuto en el servidor.
import { tx, trackEvent } from './db.js';
import { LIMITS } from './domain.js';
import { notify } from './notify.js';
import { releaseOrder, refundNoShow } from './routes/orders.js';

/** Vence solicitudes sin respuesta y pedidos aceptados que nunca se pagaron. */
export async function expireStale() {
  return tx(async (db) => {
    const rows = (await db.query(
      `UPDATE orders SET status = 'expirado'
       WHERE (status = 'solicitado' AND created_at < now() - make_interval(mins => $1))
          OR (status = 'pendiente_pago' AND accepted_at < now() - make_interval(mins => $2))
       RETURNING id, client_id, worker_id, title, accepted_at`,
      [LIMITS.acceptMinutes, LIMITS.payMinutes])).rows;
    for (const o of rows) {
      const unanswered = !o.accepted_at;
      await notify(o.client_id, { kind: 'expirado', orderId: o.id, title: `Venció tu pedido "${o.title}"`,
        body: unanswered ? 'El maestro no respondió a tiempo. Busca otro maestro, no se te cobró nada.'
          : 'No se pagó a tiempo. Puedes volver a pedirlo.' }, db);
      if (!unanswered) {
        await notify(o.worker_id, { kind: 'expirado', orderId: o.id, title: `Se canceló "${o.title}"`,
          body: 'El cliente no pagó a tiempo.' }, db);
      }
      await trackEvent('pedido_expirado', null, { order_id: o.id, unanswered }, db);
    }
    return rows.length;
  });
}

/** Si el maestro marcó "Terminé" hace más de 48 h y el cliente no confirmó ni reclamó, se libera solo. */
export async function autoRelease() {
  return tx(async (db) => {
    const rows = (await db.query(
      `SELECT * FROM orders WHERE status = 'terminado' AND finished_at < now() - make_interval(hours => $1)
       FOR UPDATE`, [LIMITS.autoReleaseHours])).rows;
    for (const o of rows) {
      await releaseOrder(db, o, { auto: true });
      await notify(o.client_id, { kind: 'liberado', orderId: o.id, title: `Se liberó el pago de "${o.title}"`,
        body: `Pasaron ${LIMITS.autoReleaseHours} h sin reclamos desde que el maestro terminó.` }, db);
    }
    return rows.length;
  });
}

/** El maestro nunca escribió el código de llegada: a las 3 h de la hora agendada se reembolsa solo. */
export async function autoRefundNoShows() {
  return tx(async (db) => {
    const rows = (await db.query(
      `SELECT o.*, w.name AS worker_name FROM orders o JOIN users w ON w.id = o.worker_id
       WHERE o.status IN ('pagado', 'en_camino') AND o.scheduled_for < now() - make_interval(hours => $1)
       FOR UPDATE OF o`, [LIMITS.noShowAutoHours])).rows;
    for (const o of rows) await refundNoShow(db, o, { auto: true });
    return rows.length;
  });
}

/** Recordatorio al maestro que todavía no sale y su trabajo es en 30 min (una sola vez). */
export async function remindWorkers() {
  return tx(async (db) => {
    const rows = (await db.query(
      `UPDATE orders SET reminder_sent_at = now()
       WHERE status = 'pagado' AND reminder_sent_at IS NULL
         AND scheduled_for < now() + make_interval(mins => $1)
       RETURNING id, worker_id, title, scheduled_for`, [LIMITS.reminderMinutes])).rows;
    for (const o of rows) {
      const hora = new Date(o.scheduled_for).toLocaleTimeString('es-EC',
        { timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit' });
      await notify(o.worker_id, { kind: 'recordatorio', orderId: o.id, title: `Tienes un cachuelo a las ${hora}`,
        body: `"${o.title}": toca "¡Voy en camino!" cuando salgas. Si no puedes ir, cancela ahora para que no cuente como falta.` }, db);
    }
    return rows.length;
  });
}

export function startJobs() {
  const run = () => Promise.all([expireStale(), autoRelease(), autoRefundNoShows(), remindWorkers()])
    .catch((e) => console.error('Error en tareas automáticas:', e.message));
  run();
  return setInterval(run, 60_000);
}
