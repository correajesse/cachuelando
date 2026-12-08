import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { query, trackEvent } from '../db.js';
import { HttpError, signToken, requireAuth, publicUser } from '../auth.js';
import { validCedula } from '../domain.js';

const r = Router();

r.post('/register', async (req, res) => {
  const { role, name, email, password, cedula, background_code } = req.body ?? {};
  if (!['cliente', 'trabajador'].includes(role)) throw new HttpError(400, 'Rol inválido');
  if (!name?.trim() || !email?.includes('@')) throw new HttpError(400, 'Nombre y correo son obligatorios');
  if (!password || password.length < 6) throw new HttpError(400, 'La contraseña debe tener al menos 6 caracteres');
  // Todos se identifican con cédula: el maestro entra a una casa y el cliente recibe a alguien en ella
  if (!validCedula(cedula)) throw new HttpError(400, 'La cédula no es válida (revisa los 10 dígitos)');
  const code = String(background_code ?? '').trim().toUpperCase() || null;
  if (role === 'trabajador' && code && !/^[A-Z0-9-]{6,30}$/.test(code)) {
    throw new HttpError(400, 'Revisa el número del certificado de antecedentes');
  }
  if ((await query('SELECT 1 FROM users WHERE cedula = $1', [cedula])).rowCount) {
    throw new HttpError(409, 'Esa cédula ya tiene una cuenta');
  }
  const exists = await query('SELECT 1 FROM users WHERE email = $1', [email.toLowerCase()]);
  if (exists.rowCount) throw new HttpError(409, 'Ese correo ya está registrado');
  const { rows } = await query(
    `INSERT INTO users (role, name, email, password_hash, cedula, background_code, lat, lng)
     VALUES ($1,$2,$3,$4,$5,$6,0.3517,-78.1223) RETURNING *`,
    [role, name.trim(), email.toLowerCase(), await bcrypt.hash(password, 10), cedula,
      role === 'trabajador' ? code : null]);
  await trackEvent('registro', rows[0].id, { role });
  res.status(201).json({ token: signToken(rows[0]), user: publicUser(rows[0]) });
});

r.post('/login', async (req, res) => {
  const { email, password } = req.body ?? {};
  const { rows } = await query('SELECT * FROM users WHERE email = $1', [String(email ?? '').toLowerCase()]);
  const user = rows[0];
  if (!user || !(await bcrypt.compare(String(password ?? ''), user.password_hash))) {
    throw new HttpError(401, 'Correo o contraseña incorrectos');
  }
  if (user.blocked) throw new HttpError(403, 'Tu cuenta está bloqueada por negociar fuera de la app');
  res.json({ token: signToken(user), user: publicUser(user) });
});

r.get('/me', requireAuth, (req, res) => res.json({ user: publicUser(req.user) }));

export default r;
