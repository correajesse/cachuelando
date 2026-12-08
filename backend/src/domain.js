// Reglas de negocio puras (sin base de datos) — fáciles de probar.

/** Comisión: 10% en trabajos menores a $100, 5% en trabajos de $100 o más. */
export function computeCommission(priceCents) {
  if (!Number.isInteger(priceCents) || priceCents <= 0) {
    throw new Error('El precio debe ser un entero positivo en centavos');
  }
  const rate = priceCents < 10000 ? 0.10 : 0.05;
  const commissionCents = Math.round(priceCents * rate);
  return { rate, commissionCents, workerPayoutCents: priceCents - commissionCents };
}

/** Escalera de sanciones por negociar fuera de la app. */
export function sanctionForStrike(strike) {
  if (strike <= 1) return { level: 1, action: 'advertencia', label: '1.ª advertencia' };
  if (strike === 2) return { level: 2, action: 'suspension', label: 'Suspensión de 7 días', days: 7 };
  return { level: 3, action: 'bloqueo', label: 'Cuenta bloqueada' };
}

const SPELLED_DIGITS = {
  cero: '0', uno: '1', una: '1', dos: '2', tres: '3', cuatro: '4', cinco: '5',
  seis: '6', siete: '7', ocho: '8', nueve: '9',
};

const CONTACT_KEYWORDS = [
  'whatsapp', 'whatsap', 'watsap', 'wasap', 'wassap', 'guasap', 'wsp', 'wpp',
  'telegram', 'instagram', 'insta', 'facebook', 'face', 'tiktok', 'messenger',
  'mi numero', 'mi número', 'tu numero', 'tu número', 'su numero', 'su número',
  'mi cel', 'tu cel', 'su cel', 'llamame', 'llámame', 'llameme',
  'por fuera', 'fuera de la app', 'sin la app', 'mi correo', 'su correo', 'tu correo',
  'arroba',
];

function normalize(text) {
  return text
    .toLowerCase()
    .normalize('NFD').replace(/[̀-ͯ]/g, '');
}

/**
 * Filtro anti-evasión: detecta teléfonos, correos y palabras como "WhatsApp".
 * Devuelve { blocked: boolean, reason: string|null }.
 */
export function moderateMessage(text) {
  const raw = String(text ?? '');
  const t = normalize(raw);

  // Correos electrónicos (también "juan arroba gmail punto com")
  if (/[a-z0-9._%+-]+\s*@\s*[a-z0-9.-]+\.[a-z]{2,}/i.test(raw)) {
    return { blocked: true, reason: 'correo electrónico' };
  }

  // Palabras clave de contacto externo / redes sociales
  for (const kw of CONTACT_KEYWORDS) {
    const k = normalize(kw);
    const re = new RegExp(`(^|[^a-z])${k.replace(/ /g, '\\s+')}([^a-z]|$)`);
    if (re.test(t)) return { blocked: true, reason: `palabra prohibida ("${kw}")` };
  }

  // Números escritos en palabras: "cero nueve ocho siete ..."
  const digitsFromWords = t
    .split(/[^a-z0-9]+/)
    .map((w) => SPELLED_DIGITS[w] ?? (/^\d+$/.test(w) ? w : '|'))
    .join('')
    .split('|');
  // Teléfonos: 7 o más dígitos aunque estén separados por espacios, puntos o guiones
  const digitRuns = t.replace(/[\s.\-()/]+/g, '').match(/\d+/g) ?? [];
  const candidates = [...digitRuns, ...digitsFromWords];
  if (candidates.some((d) => d.length >= 7)) {
    return { blocked: true, reason: 'número de teléfono' };
  }
  if (/\+\s*593/.test(raw)) return { blocked: true, reason: 'número de teléfono' };

  return { blocked: false, reason: null };
}

/** Distancia en km entre dos coordenadas (fórmula de Haversine). */
export function distanceKm(lat1, lng1, lat2, lng2) {
  const R = 6371;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2
    + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}

/**
 * Máquina de estados de un pedido: quién puede pasar de qué estado a cuál.
 *
 * solicitado ──aceptar──▶ pendiente_pago ──pagar──▶ pagado ──salir──▶ en_camino ──código──▶ en_progreso
 *     │ rechazar/expira         │ expira                │                                     │ terminar
 *     ▼                         ▼                       ▼ cancelar (reembolso)                ▼
 *  rechazado / expirado      expirado               cancelado                             terminado
 *                                                                          "¡Ya quedó!" o 48 h ▶ completado
 */
export const ORDER_TRANSITIONS = {
  accept:  { from: ['solicitado'], to: 'pendiente_pago', by: ['trabajador'] },
  reject:  { from: ['solicitado'], to: 'rechazado', by: ['trabajador'] },
  pay:     { from: ['pendiente_pago'], to: 'pagado', by: ['cliente'] },
  cancel:  { from: ['solicitado', 'pendiente_pago', 'pagado'], to: 'cancelado', by: ['cliente', 'trabajador'] },
  depart:  { from: ['pagado'], to: 'en_camino', by: ['trabajador'] },
  arrive:  { from: ['en_camino'], to: 'en_progreso', by: ['trabajador'] },
  finish:  { from: ['en_progreso'], to: 'terminado', by: ['trabajador'] },
  confirm: { from: ['en_progreso', 'terminado'], to: 'completado', by: ['cliente'] },
  dispute: { from: ['pagado', 'en_camino', 'en_progreso', 'terminado'], to: 'en_disputa', by: ['cliente', 'trabajador'] },
  sos:     { from: ['pagado', 'en_camino', 'en_progreso', 'terminado'], to: null, by: ['cliente', 'trabajador'] },
  // El maestro no llegó (no escribió el código de llegada a tiempo): reembolso inmediato al cliente
  no_show: { from: ['pagado', 'en_camino'], to: 'reembolsado', by: ['cliente'] },
};

/** Dice si `role` puede hacer `action` sobre un pedido en `status`. Devuelve null o el motivo. */
export function transitionError(action, status, role) {
  const t = ORDER_TRANSITIONS[action];
  if (!t) return 'Acción desconocida';
  if (!t.by.includes(role)) return 'No puedes hacer esto en este pedido';
  // El maestro solo puede cancelar después de aceptar y antes de salir (el cliente recibe su reembolso)
  if (action === 'cancel' && role === 'trabajador' && status !== 'pagado') {
    return status === 'solicitado' ? 'Para no tomar el trabajo, recházalo' : 'Ya no puedes cancelar este pedido';
  }
  if (!t.from.includes(status)) return `El pedido está "${status}" y no permite esta acción`;
  return null;
}

/** Tiempos límite (minutos/horas) del flujo de un pedido */
export const LIMITS = {
  acceptMinutes: 15,   // el maestro tiene 15 min para aceptar la solicitud
  payMinutes: 30,      // el cliente tiene 30 min para pagar después de que el maestro acepta
  autoReleaseHours: 48, // si el cliente no confirma ni reclama en 48 h desde "Terminé", se libera solo
  maxCodeAttempts: 5,  // intentos para escribir el código de llegada
  backgroundMonths: 6, // el certificado de antecedentes se renueva cada 6 meses
  noShowGraceMinutes: 45, // tolerancia: después de esto el cliente puede marcar "El maestro no llegó"
  noShowAutoHours: 3,     // si nadie hace nada, se reembolsa solo a las 3 h de la hora agendada
  reminderMinutes: 30,    // recordatorio al maestro que aún no sale
  noShowWindowDays: 30,   // las faltas cuentan en los últimos 30 días
};

/** Desde cuándo el cliente puede decir "El maestro no llegó" (hora agendada + tolerancia). */
export function noShowAt(scheduledFor) {
  return new Date(new Date(scheduledFor).getTime() + LIMITS.noShowGraceMinutes * 60_000);
}

/**
 * Sanción por dejar plantado a un cliente, según las faltas de los últimos 30 días
 * (si avisa y cancela antes de salir, no cuenta). La "pausa" no deja aceptar trabajos nuevos ni aparecer
 * en las búsquedas, pero sí terminar los trabajos que ya tiene (para no dejar plantados a más clientes).
 */
export function sanctionForNoShow(noShows) {
  if (noShows <= 1) return { level: 1, action: 'pausa', days: 1, label: '1.ª falta: 1 día sin recibir trabajos nuevos' };
  if (noShows === 2) return { level: 2, action: 'pausa', days: 7, label: '2.ª falta: 7 días sin recibir trabajos nuevos' };
  return { level: 3, action: 'bloqueo', label: '3.ª falta: cuenta bloqueada' };
}

// ---- Seguridad de la visita ----

/** Estados en los que el maestro puede ver la dirección exacta (pagó el cliente y aún no termina). */
export const ADDRESS_VISIBLE_STATUSES = ['pagado', 'en_camino', 'en_progreso', 'terminado'];

/**
 * Qué parte del pedido ve cada quien. El maestro solo ve la dirección exacta mientras el trabajo está activo;
 * antes y después solo ve el sector. El código de llegada solo lo ve el cliente.
 */
export function orderForViewer(order, viewer) {
  const { arrival_code, address_detail, share_token, ...rest } = order;
  const isClient = viewer.id === order.client_id;
  const isAdmin = viewer.role === 'admin';
  const showAddress = isClient || isAdmin || ADDRESS_VISIBLE_STATUSES.includes(order.status);
  return {
    ...rest,
    address_detail: showAddress ? address_detail : null,
    address_hidden: !showAddress,
    arrival_code: isClient && ['pagado', 'en_camino'].includes(order.status) ? arrival_code : null,
    share_token: isClient ? share_token : null,
  };
}

/** Código de 4 dígitos que el cliente le pide al maestro en la puerta. */
export function newArrivalCode(random = Math.random) {
  return String(Math.floor(random() * 10000)).padStart(4, '0');
}

/** Revisa el código de llegada. Devuelve { ok, locked, left } */
export function checkArrivalCode(expected, given, attemptsSoFar) {
  if (attemptsSoFar >= LIMITS.maxCodeAttempts) return { ok: false, locked: true, left: 0 };
  const ok = String(given ?? '').replace(/\D/g, '') === String(expected);
  const used = attemptsSoFar + (ok ? 0 : 1);
  return { ok, locked: !ok && used >= LIMITS.maxCodeAttempts, left: Math.max(0, LIMITS.maxCodeAttempts - used) };
}

/** Valida una cédula ecuatoriana (provincia 01–24 o 30, tercer dígito < 6 y dígito verificador módulo 10). */
export function validCedula(cedula) {
  const c = String(cedula ?? '');
  if (!/^\d{10}$/.test(c)) return false;
  const prov = Number(c.slice(0, 2));
  if (!((prov >= 1 && prov <= 24) || prov === 30) || Number(c[2]) >= 6) return false;
  const sum = [...c.slice(0, 9)].reduce((acc, d, i) => {
    let v = Number(d) * (i % 2 === 0 ? 2 : 1);
    if (v > 9) v -= 9;
    return acc + v;
  }, 0);
  return (10 - (sum % 10)) % 10 === Number(c[9]);
}

/** "1002003004" → "••••••3004" */
export const maskCedula = (c) => (c ? '••••••' + String(c).slice(-4) : null);

/** Sectores del piloto en Ibarra con coordenadas aproximadas (sin Google Maps). */
export const SECTORS = {
  'Centro': [0.3517, -78.1223],
  'El Olivo': [0.3660, -78.1170],
  'Yacucalle': [0.3440, -78.1260],
  'Los Ceibos': [0.3700, -78.1300],
  'La Victoria': [0.3420, -78.1140],
  'Caranqui': [0.3300, -78.1220],
  'Alpachaca': [0.3610, -78.1330],
  'Azaya': [0.3720, -78.1240],
  'Huertos Familiares': [0.3560, -78.1080],
  'San Antonio de Ibarra': [0.3360, -78.1700],
};

/**
 * Valida la dirección del cliente al estilo ecuatoriano (calle principal y secundaria, n.º y referencia).
 * También pasa la referencia por el filtro anti-evasión (para que nadie esconda ahí un teléfono).
 */
export function validateAddress(input = {}) {
  const clean = (v) => String(v ?? '').trim().replace(/\s+/g, ' ');
  const a = {
    sector: clean(input.sector),
    main_street: clean(input.main_street),
    cross_street: clean(input.cross_street),
    house_number: clean(input.house_number),
    reference: clean(input.reference),
  };
  const errors = [];
  if (!SECTORS[a.sector]) errors.push('Elige tu sector');
  if (a.main_street.length < 3) errors.push('Escribe la calle principal');
  if (a.cross_street.length < 3) errors.push('Escribe la calle secundaria');
  if (!a.house_number) errors.push('Escribe el número de casa (o "S/N")');
  for (const [k, label] of [['reference', 'La referencia'], ['main_street', 'La calle'], ['cross_street', 'La calle']]) {
    const v = moderateMessage(a[k]);
    if (v.blocked) errors.push(`${label} no puede llevar ${v.reason}`);
  }
  if (errors.length) return { ok: false, errors };
  const [lat, lng] = SECTORS[a.sector];
  return { ok: true, address: a, lat, lng };
}

/** "Bolívar y Sucre N.º 5-12 (portón verde)" */
export function formatAddress(a) {
  return `${a.main_street} y ${a.cross_street} N.º ${a.house_number}${a.reference ? ` (${a.reference})` : ''}`;
}

/** Valida los datos de la solicitud: fecha/hora (desde ahora hasta 14 días) y descripción sin datos de contacto. */
export function validateRequest({ scheduled_for, notes } = {}, now = new Date()) {
  const errors = [];
  const when = new Date(scheduled_for);
  if (Number.isNaN(when.getTime())) errors.push('Elige el día y la hora');
  else if (when < new Date(now.getTime() - 5 * 60_000)) errors.push('La hora ya pasó');
  else if (when > new Date(now.getTime() + 14 * 86_400_000)) errors.push('Solo puedes agendar hasta 14 días adelante');
  const text = String(notes ?? '').trim();
  if (text.length > 500) errors.push('La descripción es muy larga');
  const v = moderateMessage(text);
  if (v.blocked) errors.push(`La descripción no puede llevar ${v.reason}`);
  return errors.length ? { ok: false, errors } : { ok: true, scheduled_for: when, notes: text || null };
}

// ---- Pagos a trabajadores ----
export const BANKS = [
  'Banco Pichincha', 'Banco Guayaquil', 'Produbanco', 'Banco del Pacífico', 'Banco Internacional',
  'Banco Bolivariano', 'Banco del Austro', 'BanEcuador', 'Cooperativa JEP', 'Otro',
];

/**
 * Valida la cuenta bancaria del trabajador. Devuelve { ok: true, account } normalizada
 * o { ok: false, errors: [...] } con mensajes para mostrar.
 */
export function validateBankAccount(input = {}) {
  const errors = [];
  const clean = (v) => String(v ?? '').trim();
  const account = {
    bank_name: clean(input.bank_name),
    bank_account_type: clean(input.bank_account_type),
    bank_account_number: clean(input.bank_account_number).replace(/[\s-]/g, ''),
    bank_holder_name: clean(input.bank_holder_name).replace(/\s+/g, ' '),
    bank_holder_id: clean(input.bank_holder_id),
  };
  if (!BANKS.includes(account.bank_name)) errors.push('Elige tu banco');
  if (!['ahorros', 'corriente'].includes(account.bank_account_type)) errors.push('Elige si es de ahorros o corriente');
  if (!/^\d{6,20}$/.test(account.bank_account_number)) errors.push('El número de cuenta debe tener entre 6 y 20 dígitos');
  if (account.bank_holder_name.length < 3) errors.push('Escribe el nombre del titular');
  if (!/^(\d{10}|\d{13})$/.test(account.bank_holder_id)) errors.push('La cédula (10 dígitos) o RUC (13) del titular no es válida');
  return errors.length ? { ok: false, errors } : { ok: true, account };
}

/** "2200123456" → "••••3456" */
export const maskAccount = (n) => (n ? '••••' + String(n).slice(-4) : null);

/** Archivo CSV para cargar los pagos de la semana en la banca empresarial (formato genérico). */
export function payoutsCsv(rows) {
  const q = (v) => {
    const s = String(v ?? '');
    return /[",\n;]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  const header = ['cedula_ruc', 'titular', 'banco', 'tipo_cuenta', 'numero_cuenta', 'monto', 'detalle'];
  const lines = rows.map((r) => [
    r.bank_holder_id, r.bank_holder_name, r.bank_name, r.bank_account_type, r.bank_account_number,
    (r.amount_cents / 100).toFixed(2), `Cachuelando ${r.orders_count} trabajos`,
  ].map(q).join(','));
  return [header.join(','), ...lines].join('\n') + '\n';
}

// ---- Publicidad de ferreterías ----

/** Valida un anuncio que crea el admin. Devuelve { ok, ad } o { ok: false, errors }. */
export function validateAd(input = {}, validTrades = []) {
  const clean = (v) => String(v ?? '').trim().replace(/\s+/g, ' ');
  const ad = {
    advertiser: clean(input.advertiser),
    title: clean(input.title),
    body: clean(input.body),
    coupon: clean(input.coupon).toUpperCase() || null,
    trade_slugs: Array.isArray(input.trade_slugs) && input.trade_slugs.length ? [...new Set(input.trade_slugs)] : null,
    monthly_cents: Number(input.monthly_cents ?? 0),
  };
  const errors = [];
  if (ad.advertiser.length < 2) errors.push('Escribe el nombre de la ferretería');
  if (ad.title.length < 3 || ad.title.length > 80) errors.push('La oferta debe tener entre 3 y 80 caracteres');
  if (ad.body.length > 200) errors.push('La descripción es muy larga (máx. 200)');
  if (ad.coupon && !/^[A-Z0-9-]{3,20}$/.test(ad.coupon)) errors.push('El cupón solo lleva letras, números o guiones');
  if (ad.trade_slugs?.some((t) => !validTrades.includes(t))) errors.push('Hay un oficio que no existe');
  if (!Number.isInteger(ad.monthly_cents) || ad.monthly_cents < 0) errors.push('El precio mensual no es válido');
  return errors.length ? { ok: false, errors } : { ok: true, ad };
}

/** ¿Este anuncio le corresponde a un maestro con estos oficios? (sin oficios = para todos) */
export const adMatchesTrades = (ad, trades) => !ad.trade_slugs?.length || ad.trade_slugs.some((t) => trades.includes(t));

// ---- Ubicación del maestro ----

/** ¿Las coordenadas están dentro de Ecuador continental y Galápagos (aprox.)? */
export const insideEcuador = (lat, lng) =>
  Number.isFinite(lat) && Number.isFinite(lng) && lat >= -5.1 && lat <= 1.7 && lng >= -92.1 && lng <= -75.1;

/** Sector de Ibarra más cercano a un punto (para mostrar "Tu zona: El Olivo"). */
export function nearestSector(lat, lng) {
  let best = null;
  for (const [name, [slat, slng]] of Object.entries(SECTORS)) {
    const d = distanceKm(lat, lng, slat, slng);
    if (!best || d < best.km) best = { name, km: Math.round(d * 10) / 10 };
  }
  return best;
}
