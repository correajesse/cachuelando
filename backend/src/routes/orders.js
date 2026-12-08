import crypto from 'node:crypto';
import { Router } from 'express';
import { query, tx, trackEvent } from '../db.js';
import { HttpError, requireAuth, requireRole, requireNotSuspended } from '../auth.js';
import {
  computeCommission, transitionError, orderForViewer, newArrivalCode, checkArrivalCode, maskCedula,
  validateRequest, formatAddress, LIMITS, noShowAt, sanctionForNoShow,
} from '../domain.js';
import { charge, createDeunaRequest, DEUNA_SIMULATED } from '../payments.js';
import { notify, notifyAdmins } from '../notify.js';

const r = Router();
r.use(requireAuth);

export const ORDER_SELECT = `
  SELECT o.*, c.name AS client_name, w.name AS worker_name, p.status AS payment_status,
         p.method AS payment_method, p.provider_ref, po.created_at AS paid_out_at,
         (SELECT stars FROM ratings WHERE order_id = o.id AND rater_id = o.client_id) AS client_rating,
         (SELECT stars FROM ratings WHERE order_id = o.id AND rater_id = o.worker_id) AS worker_rating,
         -- Tarjeta de identidad para la puerta ("¿Es él?") y para que el maestro sepa a quién visita
         w.cedula AS worker_cedula, w.background_checked_at AS worker_background_at,
         (SELECT ROUND(AVG(stars)::numeric, 1)::float FROM ratings WHERE ratee_id = w.id) AS worker_avg,
         (SELECT COUNT(*)::int FROM orders x WHERE x.worker_id = w.id AND x.status = 'completado') AS worker_jobs,
         c.cedula AS client_cedula,
         (SELECT ROUND(AVG(stars)::numeric, 1)::float FROM ratings WHERE ratee_id = c.id) AS client_avg,
         (SELECT COUNT(*)::int FROM orders x WHERE x.client_id = c.id AND x.status = 'completado') AS client_jobs
  FROM orders o
  JOIN users c ON c.id = o.client_id
  JOIN users w ON w.id = o.worker_id
  LEFT JOIN payments p ON p.order_id = o.id
  LEFT JOIN payouts po ON po.id = o.payout_id`;

/** Lo que devuelve la API: sin cédulas completas, y sin dirección/código para quien no debe verlos. */
function present(o, user) {
  const { worker_cedula, client_cedula, ...rest } = orderForViewer(o, user);
  return {
    ...rest,
    worker_cedula_masked: maskCedula(worker_cedula),
    client_verified: !!client_cedula,
    accept_deadline: o.status === 'solicitado'
      ? new Date(new Date(o.created_at).getTime() + LIMITS.acceptMinutes * 60_000) : null,
    pay_deadline: o.status === 'pendiente_pago' && o.accepted_at
      ? new Date(new Date(o.accepted_at).getTime() + LIMITS.payMinutes * 60_000) : null,
    no_show_at: ['pagado', 'en_camino'].includes(o.status) ? noShowAt(o.scheduled_for) : null,
    auto_release_at: o.status === 'terminado' && o.finished_at
      ? new Date(new Date(o.finished_at).getTime() + LIMITS.autoReleaseHours * 3_600_000) : null,
  };
}

async function loadRaw(id, user, db = { query }, lock = false) {
  const { rows } = await db.query(`${ORDER_SELECT} WHERE o.id = $1${lock ? ' FOR UPDATE OF o' : ''}`, [id]);
  const o = rows[0];
  if (!o || (user.role !== 'admin' && o.client_id !== user.id && o.worker_id !== user.id)) {
    throw new HttpError(404, 'Pedido no encontrado');
  }
  return o;
}
const loadOrder = async (id, user) => present(await loadRaw(id, user), user);

/** Valida con la máquina de estados que este usuario puede hacer `action` sobre el pedido. */
function allow(o, user, action) {
  const role = o.client_id === user.id ? 'cliente' : o.worker_id === user.id ? 'trabajador' : user.role;
  const err = transitionError(action, o.status, role);
  if (err) throw new HttpError(o.client_id === user.id || o.worker_id === user.id ? 409 : 403, err);
  return role;
}

r.get('/', async (req, res) => {
  const col = req.user.role === 'trabajador' ? 'o.worker_id' : 'o.client_id';
  const rows = (await query(`${ORDER_SELECT} WHERE ${col} = $1 ORDER BY o.created_at DESC`, [req.user.id])).rows;
  res.json(rows.map((o) => present(o, req.user)));
});

r.get('/:id', async (req, res) => res.json(await loadOrder(req.params.id, req.user)));

// 1) El cliente SOLICITA: precio fijo, día/hora, descripción y su dirección (que el maestro aún no ve)
r.post('/', requireRole('cliente'), requireNotSuspended, async (req, res) => {
  const u = req.user;
  if (!u.address_sector) throw new HttpError(409, 'Primero registra tu dirección', { needs_address: true });
  const v = validateRequest(req.body ?? {});
  if (!v.ok) throw new HttpError(400, v.errors[0], { errors: v.errors });
  const { rows } = await query(
    `SELECT s.*, w.verified, w.available AND (w.jobs_paused_until IS NULL OR w.jobs_paused_until < now()) AS available,
            w.name AS worker_name FROM services s JOIN users w ON w.id = s.worker_id
     WHERE s.id = $1 AND s.active`, [req.body?.service_id]);
  const s = rows[0];
  if (!s) throw new HttpError(404, 'Servicio no encontrado');
  if (!s.verified) throw new HttpError(409, 'Este trabajador aún no está verificado');
  if (!s.available) throw new HttpError(409, `${s.worker_name} no está recibiendo trabajos ahora`);
  const open = await query(
    `SELECT 1 FROM orders WHERE client_id = $1 AND worker_id = $2 AND status IN ('solicitado', 'pendiente_pago')`,
    [u.id, s.worker_id]);
  if (open.rowCount) throw new HttpError(409, `Ya tienes una solicitud pendiente con ${s.worker_name}`);
  const c = computeCommission(s.price_cents);
  const detail = formatAddress({
    main_street: u.address_main_street, cross_street: u.address_cross_street,
    house_number: u.address_house_number, reference: u.address_reference });
  const id = await tx(async (db) => {
    const o = (await db.query(
      `INSERT INTO orders (client_id, worker_id, service_id, title, price_cents, commission_rate, commission_cents,
                           worker_payout_cents, status, scheduled_for, notes, address_sector, address_detail, lat, lng)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'solicitado',$9,$10,$11,$12,$13,$14) RETURNING id`,
      [u.id, s.worker_id, s.id, s.title, s.price_cents, c.rate, c.commissionCents, c.workerPayoutCents,
        v.scheduled_for, v.notes, u.address_sector, detail, u.lat, u.lng])).rows[0];
    await notify(s.worker_id, {
      kind: 'solicitud', orderId: o.id, title: '¡Nuevo cachuelo!',
      body: `${u.name} quiere "${s.title}" en ${u.address_sector}. Tienes ${LIMITS.acceptMinutes} min para aceptar.` }, db);
    await trackEvent('pedido_creado', u.id, { order_id: o.id, price_cents: s.price_cents }, db);
    return o.id;
  });
  res.status(201).json(await loadOrder(id, u));
});

// 2) El maestro ACEPTA o RECHAZA la solicitud
r.post('/:id/accept', requireRole('trabajador'), requireNotSuspended, async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'accept');
    const paused = req.user.jobs_paused_until;
    if (paused && new Date(paused) > new Date()) {
      throw new HttpError(403, `No puedes aceptar trabajos nuevos hasta el ${new Date(paused).toLocaleString('es-EC',
        { timeZone: 'America/Guayaquil', dateStyle: 'short', timeStyle: 'short' })} porque no llegaste a un trabajo`);
    }
    await db.query(`UPDATE orders SET status = 'pendiente_pago', accepted_at = now() WHERE id = $1`, [o.id]);
    await notify(o.client_id, { kind: 'aceptado', orderId: o.id, title: `${o.worker_name} aceptó tu pedido`,
      body: `Paga en los próximos ${LIMITS.payMinutes} min para confirmar "${o.title}".` }, db);
    await trackEvent('pedido_aceptado', req.user.id,
      { order_id: o.id, response_minutes: (Date.now() - new Date(o.created_at)) / 60000 }, db);
  });
  res.json(await loadOrder(req.params.id, req.user));
});

r.post('/:id/reject', requireRole('trabajador'), async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'reject');
    await db.query(`UPDATE orders SET status = 'rechazado' WHERE id = $1`, [o.id]);
    await notify(o.client_id, { kind: 'rechazado', orderId: o.id, title: `${o.worker_name} no puede esta vez`,
      body: `Busca otro maestro para "${o.title}". No se te cobró nada.` }, db);
    await trackEvent('pedido_rechazado', req.user.id, { order_id: o.id }, db);
  });
  res.json(await loadOrder(req.params.id, req.user));
});

/** Pago aprobado: retiene la plata, genera el código de llegada y el enlace para compartir. */
async function markPaid(db, o, { method, provider, providerRef }) {
  await db.query(
    `INSERT INTO payments (order_id, amount_cents, method, provider, provider_ref, status)
     VALUES ($1,$2,$3,$4,$5,'retenido')`, [o.id, o.price_cents, method, provider, providerRef]);
  await db.query(
    `UPDATE orders SET status = 'pagado', paid_at = now(), arrival_code = $2, share_token = $3 WHERE id = $1`,
    [o.id, newArrivalCode(), crypto.randomBytes(12).toString('base64url')]);
  await notify(o.worker_id, { kind: 'pagado', orderId: o.id, title: 'El cliente ya pagó',
    body: `"${o.title}" está confirmado. Ya puedes ver la dirección exacta en ${o.address_sector}.` }, db);
  await trackEvent('pago_retenido', o.client_id, { order_id: o.id, amount_cents: o.price_cents, method }, db);
}

// 3) Pagar: el dinero queda RETENIDO hasta que el cliente confirme
r.post('/:id/pay', requireRole('cliente'), async (req, res) => {
  const method = req.body?.method ?? 'tarjeta';
  if (method === 'deuna') throw new HttpError(400, 'Para pagar con DeUna genera el código QR');
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'pay');
    let p;
    try { p = charge({ amountCents: o.price_cents, method }); } catch (e) { throw new HttpError(400, e.message); }
    await markPaid(db, o, { method, provider: p.provider, providerRef: p.provider_ref });
  });
  res.json(await loadOrder(req.params.id, req.user));
});

// ---- DeUna: cobro con código QR ----
const INTENT_COLS = 'ref, amount_cents, qr_payload, deeplink, status, expires_at, approved_at';
const publicIntent = (i) => ({ ...i, simulated: DEUNA_SIMULATED });

/** Aprueba un cobro DeUna: crea el pago RETENIDO y pasa el pedido a "pagado". Idempotente. */
export async function approveDeunaIntent(ref) {
  return tx(async (db) => {
    const i = (await db.query('SELECT * FROM payment_intents WHERE ref = $1 FOR UPDATE', [ref])).rows[0];
    if (!i) throw new HttpError(404, 'Cobro DeUna no encontrado');
    if (i.status === 'aprobado') return i;
    if (i.status !== 'pendiente' || new Date(i.expires_at) < new Date()) {
      throw new HttpError(409, 'Este código QR ya no es válido. Genera uno nuevo.');
    }
    const o = (await db.query('SELECT * FROM orders WHERE id = $1 FOR UPDATE', [i.order_id])).rows[0];
    if (o.status !== 'pendiente_pago') throw new HttpError(409, 'Este pedido ya no espera pago');
    await markPaid(db, o, { method: 'deuna', provider: 'deuna', providerRef: i.ref });
    return (await db.query(
      `UPDATE payment_intents SET status = 'aprobado', approved_at = now() WHERE id = $1 RETURNING *`, [i.id])).rows[0];
  });
}

// Genera el QR de cobro (anula cualquier QR anterior de este pedido)
r.post('/:id/deuna', requireRole('cliente'), async (req, res) => {
  const o = await loadRaw(req.params.id, req.user);
  allow(o, req.user, 'pay');
  const d = createDeunaRequest({ orderId: o.id, amountCents: o.price_cents });
  const intent = await tx(async (db) => {
    await db.query(`UPDATE payment_intents SET status = 'cancelado' WHERE order_id = $1 AND status = 'pendiente'`, [o.id]);
    return (await db.query(
      `INSERT INTO payment_intents (order_id, ref, amount_cents, qr_payload, deeplink, expires_at)
       VALUES ($1,$2,$3,$4,$5,$6) RETURNING ${INTENT_COLS}`,
      [o.id, d.ref, d.amount_cents, d.qr_payload, d.deeplink, d.expires_at])).rows[0];
  });
  await trackEvent('deuna_qr_generado', req.user.id, { order_id: o.id, ref: d.ref });
  res.status(201).json(publicIntent(intent));
});

// La app consulta el estado mientras el cliente paga en DeUna
r.get('/:id/deuna/:ref', async (req, res) => {
  const o = await loadRaw(req.params.id, req.user);
  await query(`UPDATE payment_intents SET status = 'expirado'
               WHERE ref = $1 AND status = 'pendiente' AND expires_at < now()`, [req.params.ref]);
  const i = (await query(`SELECT ${INTENT_COLS} FROM payment_intents WHERE ref = $1 AND order_id = $2`,
    [req.params.ref, o.id])).rows[0];
  if (!i) throw new HttpError(404, 'Cobro DeUna no encontrado');
  res.json(publicIntent(i));
});

// Solo en modo simulado: hace las veces de "aprobar en la app DeUna"
r.post('/:id/deuna/:ref/simulate', requireRole('cliente'), async (req, res) => {
  if (!DEUNA_SIMULATED) throw new HttpError(404, 'Ruta no encontrada');
  const o = await loadRaw(req.params.id, req.user);
  if (o.client_id !== req.user.id) throw new HttpError(403, 'Solo el cliente paga');
  const i = (await query('SELECT order_id FROM payment_intents WHERE ref = $1', [req.params.ref])).rows[0];
  if (!i || i.order_id !== o.id) throw new HttpError(404, 'Cobro DeUna no encontrado');
  await approveDeunaIntent(req.params.ref);
  res.json(await loadOrder(o.id, req.user));
});

// Cancelar: el cliente antes de que el maestro salga (si ya pagó, se le devuelve todo);
// el maestro solo después de aceptar y antes de salir (el cliente recibe su reembolso).
r.post('/:id/cancel', async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    const role = allow(o, req.user, 'cancel');
    const refunded = o.status === 'pagado';
    if (refunded) {
      await db.query(`UPDATE payments SET status = 'reembolsado', settled_at = now() WHERE order_id = $1`, [o.id]);
    }
    await db.query(`UPDATE orders SET status = $2, cancelled_by = $3 WHERE id = $1`,
      [o.id, refunded ? 'reembolsado' : 'cancelado', req.user.id]);
    const other = role === 'cliente' ? o.worker_id : o.client_id;
    await notify(other, { kind: 'cancelado', orderId: o.id, title: `Se canceló "${o.title}"`,
      body: role === 'cliente' ? `${o.client_name} canceló el pedido.`
        : `${o.worker_name} no podrá ir. Te devolvimos ${(o.price_cents / 100).toFixed(2)} USD.` }, db);
    await trackEvent('pedido_cancelado', req.user.id, { order_id: o.id, by: role, refunded }, db);
  });
  res.json(await loadOrder(req.params.id, req.user));
});

// 4) El maestro sale para allá
r.post('/:id/depart', requireRole('trabajador'), requireNotSuspended, async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'depart');
    await db.query(`UPDATE orders SET status = 'en_camino', departed_at = now() WHERE id = $1`, [o.id]);
    await notify(o.client_id, { kind: 'en_camino', orderId: o.id, title: `${o.worker_name} va en camino`,
      body: 'Cuando llegue, pídele el código de llegada antes de abrir la puerta.' }, db);
    await trackEvent('maestro_en_camino', req.user.id, { order_id: o.id }, db);
  });
  res.json(await loadOrder(req.params.id, req.user));
});

// 5) En la puerta: el maestro escribe el código que le dice el cliente
r.post('/:id/arrive', requireRole('trabajador'), async (req, res) => {
  const result = await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'arrive');
    const c = checkArrivalCode(o.arrival_code, req.body?.code, o.arrival_attempts);
    if (c.ok) {
      await db.query(`UPDATE orders SET status = 'en_progreso', arrived_at = now() WHERE id = $1`, [o.id]);
      await notify(o.client_id, { kind: 'llego', orderId: o.id, title: `${o.worker_name} llegó`,
        body: 'El código coincide: es el maestro de Cachuelando.' }, db);
      await trackEvent('maestro_llego', req.user.id, { order_id: o.id }, db);
      return c;
    }
    await db.query('UPDATE orders SET arrival_attempts = arrival_attempts + 1 WHERE id = $1', [o.id]);
    if (c.locked) {
      await db.query(`INSERT INTO incidents (order_id, kind, note) VALUES ($1, 'codigo', $2)`,
        [o.id, `${LIMITS.maxCodeAttempts} códigos de llegada equivocados`]);
      await notify(o.client_id, { kind: 'alerta', orderId: o.id, title: '⚠️ No abras la puerta',
        body: 'Alguien escribió mal el código de llegada varias veces. Nuestro equipo te va a contactar.' }, db);
      await notifyAdmins({ kind: 'incidente', orderId: o.id, title: 'Incidente: código de llegada',
        body: `Pedido #${o.id}: ${LIMITS.maxCodeAttempts} códigos equivocados.` }, db);
    }
    return c;
  });
  if (!result.ok) {
    throw new HttpError(result.locked ? 423 : 400, result.locked
      ? 'Código bloqueado por demasiados intentos. Cachuelando se comunicará contigo.'
      : `Código incorrecto. Te quedan ${result.left} intento(s).`, { left: result.left });
  }
  res.json(await loadOrder(req.params.id, req.user));
});

// 6) El maestro avisa que terminó: el cliente tiene 48 h para decir "¡Ya quedó!" o reclamar
r.post('/:id/finish', requireRole('trabajador'), async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'finish');
    await db.query(`UPDATE orders SET status = 'terminado', finished_at = now() WHERE id = $1`, [o.id]);
    await notify(o.client_id, { kind: 'terminado', orderId: o.id, title: `${o.worker_name} terminó el trabajo`,
      body: `Revisa y toca "¡Ya quedó!". Si no respondes en ${LIMITS.autoReleaseHours} h, el pago se libera solo.` }, db);
    await trackEvent('trabajo_terminado', req.user.id, { order_id: o.id }, db);
  });
  res.json(await loadOrder(req.params.id, req.user));
});

/** Libera el pago al maestro (cliente confirma, o pasan 48 h). */
export async function releaseOrder(db, o, { auto = false, by = null } = {}) {
  await db.query(`UPDATE payments SET status = 'liberado', settled_at = now() WHERE order_id = $1`, [o.id]);
  await db.query(`UPDATE orders SET status = 'completado', completed_at = now(), auto_released = $2 WHERE id = $1`,
    [o.id, auto]);
  await notify(o.worker_id, { kind: 'liberado', orderId: o.id, title: '¡Pago liberado!',
    body: `Recibes ${(o.worker_payout_cents / 100).toFixed(2)} USD por "${o.title}". Te transferimos en el próximo pago semanal.` }, db);
  await trackEvent('pago_liberado', by ?? o.client_id, {
    order_id: o.id, commission_cents: o.commission_cents, payout_cents: o.worker_payout_cents, auto }, db);
}

// 7) "¡Ya quedó!": el cliente confirma y se libera el pago al trabajador
r.post('/:id/confirm', requireRole('cliente'), async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'confirm');
    await releaseOrder(db, o, { by: req.user.id });
  });
  res.json(await loadOrder(req.params.id, req.user));
});

/**
 * El maestro no llegó: se devuelve toda la plata al cliente y el maestro recibe una falta
 * (1.ª advertencia, 2.ª suspensión de 7 días, 3.ª bloqueo, contando los últimos 30 días).
 * La usan el botón del cliente y la tarea automática de las 3 h.
 */
export async function refundNoShow(db, o, { auto = false } = {}) {
  await db.query(`UPDATE payments SET status = 'reembolsado', settled_at = now() WHERE order_id = $1`, [o.id]);
  await db.query(`UPDATE orders SET status = 'reembolsado', no_show = TRUE WHERE id = $1`, [o.id]);
  const faltas = (await db.query(
    `SELECT COUNT(*)::int AS n FROM orders WHERE worker_id = $1 AND no_show
       AND scheduled_for > now() - make_interval(days => $2)`, [o.worker_id, LIMITS.noShowWindowDays])).rows[0].n;
  const s = sanctionForNoShow(faltas);
  if (s.action === 'pausa') {
    await db.query(
      `UPDATE users SET jobs_paused_until = GREATEST(COALESCE(jobs_paused_until, now()), now()) + make_interval(days => $2)
       WHERE id = $1`, [o.worker_id, s.days]);
  } else if (s.action === 'bloqueo') {
    await db.query('UPDATE users SET blocked = TRUE, available = FALSE WHERE id = $1', [o.worker_id]);
  }
  await db.query(`INSERT INTO sanctions (user_id, level, action, reason, order_id) VALUES ($1,$2,$3,$4,$5)`,
    [o.worker_id, s.level, s.action, 'no llegó al trabajo', o.id]);
  const amount = (o.price_cents / 100).toFixed(2);
  await notify(o.client_id, { kind: 'reembolso', orderId: o.id, title: `Te devolvimos ${amount} USD`,
    body: auto ? `${o.worker_name ?? 'El maestro'} no llegó a "${o.title}". Te devolvimos toda tu plata.`
      : 'Sentimos que el maestro no llegó. Te devolvimos toda tu plata.' }, db);
  await notify(o.worker_id, { kind: 'alerta', orderId: o.id, title: `No llegaste a "${o.title}"`,
    body: `Le devolvimos la plata al cliente. ${s.label}. Si no puedes ir, cancela antes de salir.` }, db);
  await trackEvent('maestro_no_llego', auto ? null : o.client_id, { order_id: o.id, faltas, sanction: s.action, auto }, db);
}

r.post('/:id/no_show', requireRole('cliente'), async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    allow(o, req.user, 'no_show');
    if (new Date() < noShowAt(o.scheduled_for)) {
      throw new HttpError(409, `Espera hasta las ${noShowAt(o.scheduled_for).toLocaleTimeString('es-EC',
        { timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit' })}: le damos ${LIMITS.noShowGraceMinutes} min de tolerancia al maestro`);
    }
    await refundNoShow(db, o);
  });
  res.json(await loadOrder(req.params.id, req.user));
});

// Calificaciones de ambos lados
r.post('/:id/rate', async (req, res) => {
  const o = await loadRaw(req.params.id, req.user);
  if (o.status !== 'completado') throw new HttpError(409, 'Solo puedes calificar cuando el trabajo está completado');
  const stars = Number(req.body?.stars);
  if (!Number.isInteger(stars) || stars < 1 || stars > 5) throw new HttpError(400, 'Califica de 1 a 5 estrellas');
  const ratee = o.client_id === req.user.id ? o.worker_id : o.client_id;
  try {
    await query('INSERT INTO ratings (order_id, rater_id, ratee_id, stars, comment) VALUES ($1,$2,$3,$4,$5)',
      [o.id, req.user.id, ratee, stars, req.body?.comment ?? null]);
  } catch (e) {
    if (e.code === '23505') throw new HttpError(409, 'Ya calificaste este cachuelo');
    throw e;
  }
  await trackEvent('calificacion', req.user.id, { order_id: o.id, stars });
  res.json(await loadOrder(o.id, req.user));
});

// Algo salió mal: se abre disputa y el pago sigue retenido hasta que el admin decida
r.post('/:id/dispute', async (req, res) => {
  const reason = req.body?.reason?.trim();
  if (!reason) throw new HttpError(400, 'Cuéntanos qué pasó');
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db, true);
    const role = allow(o, req.user, 'dispute');
    await db.query(`INSERT INTO disputes (order_id, opened_by, reason) VALUES ($1,$2,$3)`, [o.id, req.user.id, reason]);
    await db.query(`UPDATE orders SET status = 'en_disputa' WHERE id = $1`, [o.id]);
    await notify(role === 'cliente' ? o.worker_id : o.client_id, { kind: 'disputa', orderId: o.id,
      title: `Se abrió un reclamo por "${o.title}"`, body: 'El pago queda retenido hasta que Cachuelando revise el caso.' }, db);
    await trackEvent('disputa_abierta', req.user.id, { order_id: o.id }, db);
  });
  res.json(await loadOrder(req.params.id, req.user));
});

// Botón de ayuda: deja un incidente de seguridad que el equipo atiende primero
r.post('/:id/sos', async (req, res) => {
  await tx(async (db) => {
    const o = await loadRaw(req.params.id, req.user, db);
    allow(o, req.user, 'sos');
    const note = String(req.body?.note ?? '').trim().slice(0, 500) || null;
    await db.query(`INSERT INTO incidents (order_id, reported_by, kind, note) VALUES ($1,$2,'ayuda',$3)`,
      [o.id, req.user.id, note]);
    await notifyAdmins({ kind: 'incidente', orderId: o.id, title: '🚨 Pedido de ayuda',
      body: `${req.user.name} pidió ayuda en el pedido #${o.id} (${o.address_sector}).` }, db);
    await trackEvent('ayuda_solicitada', req.user.id, { order_id: o.id }, db);
  });
  res.status(201).json({ ok: true });
});

export default r;
