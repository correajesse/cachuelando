// Crea las tablas y carga datos de ejemplo del piloto (Ibarra, Imbabura).
import '../env.js';
import fs from 'node:fs';
import bcrypt from 'bcryptjs';
import { pool } from '../db.js';

const schema = fs.readFileSync(new URL('../schema.sql', import.meta.url), 'utf8');
await pool.query(schema);

const TRADES = [
  ['gasfiteria', 'Gasfitería'], ['electricidad', 'Electricidad'], ['cerrajeria', 'Cerrajería'],
  ['pintura', 'Pintura'], ['carpinteria', 'Carpintería'],
];
for (const [slug, name] of TRADES) {
  await pool.query('INSERT INTO trades (slug, name) VALUES ($1, $2)', [slug, name]);
}
const tradeId = async (slug) =>
  (await pool.query('SELECT id FROM trades WHERE slug = $1', [slug])).rows[0].id;

const hash = await bcrypt.hash('cachuelo123', 10);

/** Cédula ficticia pero válida (provincia 10 = Imbabura + dígito verificador módulo 10). */
let seq = 1000000;
function fakeCedula() {
  const base = '10' + String(seq++).slice(0, 7);
  const sum = [...base].reduce((acc, d, i) => {
    let v = Number(d) * (i % 2 === 0 ? 2 : 1);
    return acc + (v > 9 ? v - 9 : v);
  }, 0);
  return base + ((10 - (sum % 10)) % 10);
}

// La clave del admin no va en el código: se toma de ADMIN_PASSWORD (.env / .env.neon)
const adminHash = await bcrypt.hash(process.env.ADMIN_PASSWORD ?? 'cachuelo123', 10);

async function user(role, name, email, lat, lng, extra = {}) {
  const { rows } = await pool.query(
    `INSERT INTO users (role, name, email, password_hash, cedula, verified, featured, lat, lng,
                        background_code, background_checked_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10, CASE WHEN $6 THEN now() - interval '20 days' END) RETURNING id`,
    [role, name, email, role === 'admin' ? adminHash : hash, role === 'admin' ? null : fakeCedula(), extra.verified ?? false,
      extra.featured ?? false, lat, lng, extra.background ?? null]);
  return rows[0].id;
}

// Centro de Ibarra ≈ 0.3517, -78.1223
await user('admin', 'Admin Cachuelando', 'admin@cachuelando.ec', null, null);
await user('cliente', 'María', 'maria@cachuelando.ec', 0.3517, -78.1223);
await pool.query(
  `UPDATE users SET address_sector = 'Centro', address_main_street = 'Bolívar', address_cross_street = 'Oviedo',
     address_house_number = '7-45', address_reference = 'Casa blanca de dos pisos, portón verde'
   WHERE email = 'maria@cachuelando.ec'`);

const workers = [
  ['Don Lucho', 'lucho@cachuelando.ec', 0.3610, -78.1290, true, 'gasfiteria',
    [['Arreglo de fuga', 2500], ['Cambio de llave de agua', 1500], ['Destape de cañería', 4000]]],
  ['Doña Rosa', 'rosa@cachuelando.ec', 0.3680, -78.1200, false, 'electricidad',
    [['Instalación de tomacorriente', 2000], ['Revisión de tablero eléctrico', 3500], ['Cableado de cuarto', 12000]]],
  ['Don Segundo', 'segundo@cachuelando.ec', 0.3450, -78.1150, false, 'cerrajeria',
    [['Apertura de puerta', 2000], ['Cambio de chapa', 3000]]],
  ['Wilmer', 'wilmer@cachuelando.ec', 0.3400, -78.1350, false, 'pintura',
    [['Pintar un cuarto', 8000], ['Pintar fachada', 25000]]],
  ['Don Carlos', 'carlos@cachuelando.ec', 0.3720, -78.1100, false, 'carpinteria',
    [['Arreglo de puerta', 3000], ['Closet a medida', 45000]]],
];
for (const [name, email, lat, lng, featured, trade, services] of workers) {
  const id = await user('trabajador', name, email, lat, lng,
    { verified: true, featured, background: `CAP-${String(seq).slice(-6)}-2026` });
  for (const [title, price] of services) {
    await pool.query('INSERT INTO services (worker_id, trade_id, title, price_cents) VALUES ($1,$2,$3,$4)',
      [id, await tradeId(trade), title, price]);
  }
}
// Un trabajador recién registrado, pendiente de verificación
// (ya envió el n.º de su certificado de antecedentes; el admin debe revisarlo)
await user('trabajador', 'Jhon Pérez', 'jhon@cachuelando.ec', 0.3550, -78.1250, { background: 'CAP-104567-2026' });

// Historial de las últimas 6 semanas para que el dashboard de KPIs tenga datos
const { computeCommission } = await import('../domain.js');
const clientId = (await pool.query(`SELECT id FROM users WHERE email = 'maria@cachuelando.ec'`)).rows[0].id;
const services = (await pool.query(
  `SELECT s.* FROM services s JOIN users u ON u.id = s.worker_id WHERE u.verified`)).rows;
const comments = ['Muy puntual y ordenado', 'Excelente trabajo, recomendado', 'Todo quedó bien', 'Buen precio', null];
for (let i = 0; i < 60; i++) {
  const s = services[(i * 7) % services.length];
  const daysAgo = 2 + Math.floor((i / 60) * 40);
  const c = computeCommission(s.price_cents);
  const responseMin = 5 + (i * 13) % 40;
  const o = (await pool.query(
    `INSERT INTO orders (client_id, worker_id, service_id, title, price_cents, commission_rate, commission_cents,
       worker_payout_cents, status, scheduled_for, address_sector, address_detail, lat, lng,
       created_at, accepted_at, paid_at, departed_at, arrived_at, finished_at, completed_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'completado',
       now() - make_interval(days => $9) + interval '2 hours', 'Centro',
       'Bolívar y Oviedo N.º 7-45 (Casa blanca de dos pisos, portón verde)', 0.3517, -78.1223,
       now() - make_interval(days => $9), now() - make_interval(days => $9) + make_interval(mins => $10),
       now() - make_interval(days => $9) + make_interval(mins => $10 + 5),
       now() - make_interval(days => $9) + interval '90 minutes',
       now() - make_interval(days => $9) + interval '2 hours',
       now() - make_interval(days => $9) + interval '3 hours',
       now() - make_interval(days => $9) + interval '3 hours 20 minutes')
     RETURNING id`,
    [clientId, s.worker_id, s.id, s.title, s.price_cents, c.rate, c.commissionCents, c.workerPayoutCents,
      daysAgo, responseMin])).rows[0];
  await pool.query(
    `INSERT INTO payments (order_id, amount_cents, method, provider, provider_ref, status, settled_at)
     VALUES ($1,$2,'deuna','deuna',$3,'liberado', now())`, [o.id, s.price_cents, `DEUNA-SEED${i}`]);
  await pool.query(
    `INSERT INTO ratings (order_id, rater_id, ratee_id, stars, comment, created_at)
     VALUES ($1,$2,$3,$4,$5, now() - make_interval(days => $6))`,
    [o.id, clientId, s.worker_id, i % 9 === 0 ? 4 : 5, comments[i % comments.length], daysAgo]);
  // Los maestros también califican a María (así el maestro ve que es una clienta confiable)
  if (i % 3 === 0) {
    await pool.query(`INSERT INTO ratings (order_id, rater_id, ratee_id, stars) VALUES ($1,$2,$3,5)`,
      [o.id, s.worker_id, clientId]);
  }
}

// Cuentas bancarias de demostración (números ficticios). Wilmer aún no registra la suya.
const BANK_DEMO = {
  'lucho@cachuelando.ec': ['Banco Pichincha', 'ahorros', 'Luis Andrade'],
  'rosa@cachuelando.ec': ['Cooperativa JEP', 'ahorros', 'Rosa Guamán'],
  'segundo@cachuelando.ec': ['Banco Guayaquil', 'corriente', 'Segundo Pupiales'],
  'carlos@cachuelando.ec': ['Produbanco', 'ahorros', 'Carlos Imbaquingo'],
};
for (const [email, [bank, type, holder]] of Object.entries(BANK_DEMO)) {
  await pool.query(
    `UPDATE users SET bank_name = $2, bank_account_type = $3, bank_holder_name = $4, bank_holder_id = cedula,
       bank_account_number = '22' || lpad((id * 7919)::text, 8, '0') WHERE email = $1`,
    [email, bank, type, holder]);
}

// Publicidad de ferreterías (nombres inventados para la demostración)
const ADS = [
  ['Ferretería La Llave', '15% en tubería y accesorios PVC', 'Para gasfiteros de Cachuelando. Válido en el local de la Av. Mariano Acosta.', 'LLAVE15', ['gasfiteria'], 4000],
  ['Materiales Imbabura', 'Cable y breakers con precio de maestro', 'Muestra tu perfil verificado y paga precio de distribuidor.', 'IMBA-ELEC', ['electricidad'], 3500],
  ['Pinturas El Arcoíris', '2x1 en rodillos y brochas', 'Al comprar pintura de caucho para tus cachuelos.', 'ARCO2X1', ['pintura'], 3000],
  ['Ferretería Don Pepe', '10% en todo para maestros verificados', 'Herramientas, cerraduras y madera.', 'MAESTRO10', null, 5000],
];
for (const [adv, title, body, coupon, trades, cents] of ADS) {
  await pool.query(
    'INSERT INTO ads (advertiser, title, body, coupon, trade_slugs, monthly_cents) VALUES ($1,$2,$3,$4,$5,$6)',
    [adv, title, body, coupon, trades, cents]);
}

// Transferencias semanales ya hechas: todo lo liberado hace más de 7 días
const adminId = (await pool.query(`SELECT id FROM users WHERE role = 'admin'`)).rows[0].id;
const batches = (await pool.query(
  `SELECT o.worker_id, date_trunc('week', o.completed_at) + interval '7 days' AS paid_on,
          array_agg(o.id) AS ids, SUM(o.worker_payout_cents)::int AS amount, COUNT(*)::int AS n
   FROM orders o JOIN users u ON u.id = o.worker_id
   WHERE o.completed_at < now() - interval '7 days' AND u.bank_account_number IS NOT NULL
   GROUP BY 1, 2 ORDER BY 2`)).rows;
for (const [i, b] of batches.entries()) {
  const { rows: [p] } = await pool.query(
    `INSERT INTO payouts (worker_id, amount_cents, orders_count, bank_snapshot, reference, created_by, created_at)
     SELECT id, $2, $3, jsonb_build_object('bank_name', bank_name, 'bank_account_type', bank_account_type,
              'bank_account_number', bank_account_number, 'bank_holder_name', bank_holder_name,
              'bank_holder_id', bank_holder_id), $4, $5, $6
     FROM users WHERE id = $1 RETURNING id`,
    [b.worker_id, b.amount, b.n, `TRF-DEMO-${String(i + 1).padStart(4, '0')}`, adminId, b.paid_on]);
  await pool.query('UPDATE orders SET payout_id = $1 WHERE id = ANY($2)', [p.id, b.ids]);
}

console.log('Base de datos lista. Usuarios de prueba (contraseña: cachuelo123):');
console.log('  cliente:    maria@cachuelando.ec');
console.log('  trabajador: lucho@cachuelando.ec');
console.log('  admin:      admin@cachuelando.ec (clave: la de ADMIN_PASSWORD)');
await pool.end();
