// Página pública para que un familiar siga la visita: quién va, a qué hora y en qué paso está.
// No muestra la dirección, ni montos, ni la cédula completa.
import { Router } from 'express';
import { query } from '../db.js';

const r = Router();
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const time = (d) => d ? new Date(d).toLocaleString('es-EC', { timeZone: 'America/Guayaquil', dateStyle: 'medium', timeStyle: 'short' }) : '';

r.get('/:token', async (req, res) => {
  const o = (await query(
    `SELECT o.*, w.name AS worker_name, w.background_checked_at, c.name AS client_name,
            (SELECT ROUND(AVG(stars)::numeric, 1)::float FROM ratings WHERE ratee_id = w.id) AS rating
     FROM orders o JOIN users w ON w.id = o.worker_id JOIN users c ON c.id = o.client_id
     WHERE o.share_token = $1`, [req.params.token])).rows[0];
  res.set('Cache-Control', 'no-store');
  if (!o) return res.status(404).type('html').send('<p style="font-family:sans-serif;padding:24px">Este enlace no existe o ya venció.</p>');
  const steps = [
    ['Pago confirmado', o.paid_at],
    [`${o.worker_name} salió para allá`, o.departed_at],
    ['Llegó y dio el código correcto', o.arrived_at],
    ['Terminó el trabajo', o.finished_at],
    ['Trabajo confirmado', o.completed_at],
  ];
  const ended = ['completado', 'reembolsado', 'cancelado', 'en_disputa'].includes(o.status);
  const statusText = {
    pagado: 'Programado', en_camino: 'Maestro en camino', en_progreso: 'Trabajando en la casa',
    terminado: 'Trabajo terminado', completado: 'Visita terminada', en_disputa: 'En revisión por Cachuelando',
    reembolsado: 'Cancelado', cancelado: 'Cancelado',
  }[o.status] ?? o.status;
  res.type('html').send(`<!doctype html><html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">${ended ? '' : '<meta http-equiv="refresh" content="30">'}
<title>Visita de Cachuelando</title>
<style>body{margin:0;font-family:system-ui,sans-serif;background:#f3f6fb;color:#1d2433}
header{background:#0b2160;color:#fff;padding:16px 20px}header h1{margin:0;font-size:18px}header p{margin:4px 0 0;opacity:.75;font-size:13px}
main{max-width:520px;margin:0 auto;padding:16px}.card{background:#fff;border-radius:14px;padding:16px;margin-bottom:12px}
.big{font-size:20px;font-weight:700;color:#0b2160}.muted{color:#6b7385;font-size:13px}.ok{color:#4c8c3f;font-weight:600}
ol{list-style:none;padding:0;margin:0}li{display:flex;gap:10px;padding:8px 0;border-bottom:1px solid #e3e8f0}li:last-child{border:0}
.dot{width:14px;height:14px;border-radius:50%;margin-top:3px;flex:none;background:#d6dbe6}.done .dot{background:#4c8c3f}</style></head>
<body><header><h1>Cachuelando · Visita compartida</h1><p>${esc(o.client_name)} compartió contigo esta visita</p></header><main>
<div class="card"><div class="muted">Estado</div><div class="big">${esc(statusText)}</div>
<div class="muted">${esc(o.title)} · agendado para ${esc(time(o.scheduled_for))}</div></div>
<div class="card"><div class="muted">Quién va</div><div class="big">${esc(o.worker_name)}</div>
<div class="ok">✓ Cédula verificada${o.background_checked_at ? ` · antecedentes revisados el ${esc(new Date(o.background_checked_at).toLocaleDateString('es-EC'))}` : ''}</div>
${o.rating ? `<div class="muted">★ ${o.rating} de calificación</div>` : ''}</div>
<div class="card"><ol>${steps.map(([t, at]) => `<li class="${at ? 'done' : ''}"><span class="dot"></span><div>${esc(t)}<div class="muted">${esc(time(at))}</div></div></li>`).join('')}</ol></div>
<p class="muted">Si algo no está bien, llama al 911. ${ended ? '' : 'Esta página se actualiza sola cada 30 segundos.'}</p>
</main></body></html>`);
});

export default r;
