// Pasarelas de pago SIMULADAS (en producción: Payphone / Kushki / DeUna).
// Modela el flujo de "pago retenido": cobrar → retener → liberar o reembolsar.
import crypto from 'node:crypto';

const PROVIDER = { tarjeta: 'payphone', transferencia: 'kushki' };

/** Cobro inmediato con tarjeta (Payphone) o transferencia (Kushki). */
export function charge({ amountCents, method }) {
  if (!PROVIDER[method]) throw new Error('Método de pago inválido');
  return {
    provider: PROVIDER[method],
    provider_ref: `${PROVIDER[method].toUpperCase()}-${crypto.randomUUID().slice(0, 8)}`,
    amount_cents: amountCents,
  };
}

/**
 * DeUna: el comercio genera una solicitud de cobro con un QR (y un enlace que abre la app DeUna en el
 * celular). El cliente la aprueba en su app DeUna y la pasarela avisa al servidor por webhook.
 *
 * Aquí la solicitud es SIMULADA: el QR lleva una URL de demostración y la aprobación se hace con el botón
 * "Simular pago aprobado" de la app (o llamando al webhook). Para usar DeUna real se reemplaza
 * createDeunaRequest por la llamada a la API de DeUna Negocios con las credenciales del comercio.
 */
export const DEUNA_MINUTES = 10;
export const DEUNA_SIMULATED = (process.env.DEUNA_MODE ?? 'simulado') !== 'real';

export function createDeunaRequest({ orderId, amountCents }) {
  const ref = `DEUNA-${crypto.randomUUID().slice(0, 8).toUpperCase()}`;
  const amount = (amountCents / 100).toFixed(2);
  const url = `https://pay.deuna.app/demo?ref=${ref}&amount=${amount}&merchant=Cachuelando&order=${orderId}`;
  return {
    ref,
    amount_cents: amountCents,
    qr_payload: url,
    deeplink: url,
    expires_at: new Date(Date.now() + DEUNA_MINUTES * 60_000),
  };
}

/** Verifica el secreto que la pasarela envía en el webhook. */
export function validDeunaWebhook(secretHeader) {
  const expected = process.env.DEUNA_WEBHOOK_SECRET ?? 'deuna_dev_secret';
  const a = Buffer.from(String(secretHeader ?? ''));
  const b = Buffer.from(expected);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}
