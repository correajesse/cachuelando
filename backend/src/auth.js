import jwt from 'jsonwebtoken';
import { query } from './db.js';

const SECRET = process.env.JWT_SECRET ?? 'dev-secret-cachuelando';

export class HttpError extends Error {
  constructor(status, message, extra = {}) {
    super(message);
    this.status = status;
    this.extra = extra;
  }
}

export const signToken = (user) =>
  jwt.sign({ sub: user.id, role: user.role }, SECRET, { expiresIn: '7d' });

/** Verifica el JWT y carga el usuario. Rechaza cuentas bloqueadas. */
export async function requireAuth(req, _res, next) {
  try {
    const header = req.headers.authorization ?? '';
    const token = header.startsWith('Bearer ') ? header.slice(7) : null;
    if (!token) throw new HttpError(401, 'Inicia sesión para continuar');
    let payload;
    try { payload = jwt.verify(token, SECRET); } catch { throw new HttpError(401, 'Sesión inválida o expirada'); }
    const { rows } = await query('SELECT * FROM users WHERE id = $1', [payload.sub]);
    const user = rows[0];
    if (!user) throw new HttpError(401, 'Usuario no encontrado');
    if (user.blocked) throw new HttpError(403, 'Tu cuenta está bloqueada por negociar fuera de la app');
    req.user = user;
    next();
  } catch (err) { next(err); }
}

export const requireRole = (...roles) => (req, _res, next) =>
  roles.includes(req.user.role) ? next() : next(new HttpError(403, 'No tienes permiso para esto'));

/** Para acciones que una suspensión impide (chatear, contratar, aceptar trabajos). */
export function requireNotSuspended(req, _res, next) {
  const until = req.user.suspended_until;
  if (until && new Date(until) > new Date()) {
    return next(new HttpError(403, `Cuenta suspendida hasta el ${new Date(until).toLocaleDateString('es-EC')}`,
      { suspended_until: until }));
  }
  next();
}

export function publicUser(u) {
  return {
    id: u.id, role: u.role, name: u.name, email: u.email, verified: u.verified,
    featured: u.featured, lat: u.lat, lng: u.lng, strikes: u.strikes,
    suspended_until: u.suspended_until, blocked: u.blocked,
    available: u.available, jobs_paused_until: u.jobs_paused_until, background_code: u.background_code,
    background_checked_at: u.background_checked_at,
    has_cedula: !!u.cedula,
    address: u.address_sector ? {
      sector: u.address_sector, main_street: u.address_main_street, cross_street: u.address_cross_street,
      house_number: u.address_house_number, reference: u.address_reference,
    } : null,
  };
}
