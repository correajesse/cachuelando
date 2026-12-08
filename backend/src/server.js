import './env.js';
import fs from 'node:fs';
import path from 'node:path';
import express from 'express';
import cors from 'cors';
import { HttpError } from './auth.js';
import authRoutes from './routes/auth.js';
import catalogRoutes from './routes/catalog.js';
import orderRoutes from './routes/orders.js';
import chatRoutes from './routes/chat.js';
import adminRoutes from './routes/admin.js';
import paymentRoutes from './routes/payments.js';
import payoutRoutes from './routes/payouts.js';
import meRoutes from './routes/me.js';
import shareRoutes from './routes/share.js';
import { startJobs } from './jobs.js';

export const app = express();
app.use(cors());
app.use(express.json());

app.get('/api/health', (_req, res) => res.json({ ok: true, app: 'Cachuelando' }));
app.use('/api/auth', authRoutes);
app.use('/api', meRoutes);
app.use('/api', payoutRoutes);
app.use('/api', catalogRoutes);
app.use('/api/orders', orderRoutes);
app.use('/api/chats', chatRoutes);
app.use('/api/admin', adminRoutes);
app.use('/api/payments', paymentRoutes);
app.use('/api', (_req, _res, next) => next(new HttpError(404, 'Ruta no encontrada')));

// Panel admin (web) y la app Flutter compilada para web
const here = path.dirname(new URL(import.meta.url).pathname);
app.use('/v', shareRoutes);
// Página de descarga del APK (a la que apunta el código QR)
app.use('/descargar', express.static(path.join(here, '../public/descargar'), {
  setHeaders: (res, file) => {
    if (file.endsWith('.apk')) res.set('Content-Type', 'application/vnd.android.package-archive');
  },
}));
app.use('/admin', express.static(path.join(here, '../public/admin')));
// En Render se usa la copia de backend/public/app (Render no tiene Flutter); en la PC, la compilación de app/
const flutterWeb = [path.join(here, '../public/app'), path.join(here, '../../app/build/web')]
  .find((d) => fs.existsSync(path.join(d, 'index.html')));
if (flutterWeb) app.use(express.static(flutterWeb));

app.use((err, _req, res, _next) => {
  if (err instanceof HttpError) return res.status(err.status).json({ error: err.message, ...err.extra });
  if (err.type === 'entity.parse.failed') return res.status(400).json({ error: 'JSON inválido' });
  console.error(err);
  res.status(500).json({ error: 'Error interno del servidor' });
});

if (process.argv[1] === new URL(import.meta.url).pathname) {
  const port = Number(process.env.PORT ?? 3000);
  app.listen(port, () => console.log(`Cachuelando API en http://localhost:${port}`));
  startJobs();
}
