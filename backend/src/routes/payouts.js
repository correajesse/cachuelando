// Cuenta bancaria del trabajador y sus transferencias recibidas
import { Router } from 'express';
import { query, trackEvent } from '../db.js';
import { HttpError, requireAuth, requireRole } from '../auth.js';
import { BANKS, validateBankAccount, maskAccount } from '../domain.js';

const r = Router();

r.get('/banks', (_req, res) => res.json(BANKS));

r.use('/me/bank', requireAuth, requireRole('trabajador'));
r.use('/me/payouts', requireAuth, requireRole('trabajador'));

const BANK_COLS = 'bank_name, bank_account_type, bank_account_number, bank_holder_name, bank_holder_id';

r.get('/me/bank', async (req, res) => {
  const b = (await query(`SELECT ${BANK_COLS} FROM users WHERE id = $1`, [req.user.id])).rows[0];
  res.json(b.bank_account_number ? { ...b, masked: maskAccount(b.bank_account_number) } : null);
});

r.put('/me/bank', async (req, res) => {
  const v = validateBankAccount(req.body);
  if (!v.ok) throw new HttpError(400, v.errors.join('. '), { errors: v.errors });
  const a = v.account;
  await query(
    `UPDATE users SET bank_name = $2, bank_account_type = $3, bank_account_number = $4,
       bank_holder_name = $5, bank_holder_id = $6 WHERE id = $1`,
    [req.user.id, a.bank_name, a.bank_account_type, a.bank_account_number, a.bank_holder_name, a.bank_holder_id]);
  await trackEvent('cuenta_bancaria_actualizada', req.user.id, { bank: a.bank_name });
  res.json({ ...a, masked: maskAccount(a.bank_account_number) });
});

// Resumen de lo que el trabajador ha ganado y las transferencias que le hicimos
r.get('/me/payouts', async (req, res) => {
  const totals = (await query(
    `SELECT
       COALESCE(SUM(o.worker_payout_cents) FILTER (WHERE p.status = 'retenido'), 0)::int AS held_cents,
       COALESCE(SUM(o.worker_payout_cents) FILTER (WHERE p.status = 'liberado' AND o.payout_id IS NULL), 0)::int AS pending_cents,
       COALESCE(SUM(o.worker_payout_cents) FILTER (WHERE o.payout_id IS NOT NULL), 0)::int AS paid_cents
     FROM orders o JOIN payments p ON p.order_id = o.id WHERE o.worker_id = $1`, [req.user.id])).rows[0];
  const payouts = (await query(
    `SELECT id, amount_cents, orders_count, reference, created_at,
            bank_snapshot->>'bank_name' AS bank_name, bank_snapshot->>'bank_account_number' AS account
     FROM payouts WHERE worker_id = $1 ORDER BY created_at DESC LIMIT 20`, [req.user.id])).rows
    .map(({ account, ...p }) => ({ ...p, masked: maskAccount(account) }));
  res.json({ ...totals, payouts });
});

export default r;
