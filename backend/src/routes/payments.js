import { Router } from 'express';
import { HttpError } from '../auth.js';
import { validDeunaWebhook } from '../payments.js';
import { approveDeunaIntent } from './orders.js';

const r = Router();

// Webhook que llama DeUna cuando el cliente aprueba el cobro en su app
r.post('/deuna/webhook', async (req, res) => {
  if (!validDeunaWebhook(req.get('x-deuna-secret'))) throw new HttpError(401, 'Firma inválida');
  const { ref, status } = req.body ?? {};
  if (!ref) throw new HttpError(400, 'Falta ref');
  if (status !== 'aprobado') return res.json({ ok: true, ignored: status });
  const i = await approveDeunaIntent(ref);
  res.json({ ok: true, status: i.status });
});

export default r;
