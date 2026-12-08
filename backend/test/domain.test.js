import { test, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  computeCommission, moderateMessage, sanctionForStrike, distanceKm, validateBankAccount, maskAccount, payoutsCsv,
  transitionError, orderForViewer, checkArrivalCode, newArrivalCode, validCedula, maskCedula, validateAddress,
  formatAddress, validateRequest, noShowAt, sanctionForNoShow, validateAd, adMatchesTrades, insideEcuador, nearestSector,
} from '../src/domain.js';

test('comisión 10% bajo $100 (ejemplo del slide: $40 → $4 y $36)', () => {
  assert.deepEqual(computeCommission(4000), { rate: 0.10, commissionCents: 400, workerPayoutCents: 3600 });
  assert.equal(computeCommission(9999).rate, 0.10);
});

test('comisión 5% desde $100', () => {
  assert.deepEqual(computeCommission(10000), { rate: 0.05, commissionCents: 500, workerPayoutCents: 9500 });
  assert.equal(computeCommission(45000).commissionCents, 2250);
});

test('precio inválido lanza error', () => {
  assert.throws(() => computeCommission(0));
  assert.throws(() => computeCommission(12.5));
});

test('escalera de sanciones', () => {
  assert.equal(sanctionForStrike(1).action, 'advertencia');
  assert.equal(sanctionForStrike(2).action, 'suspension');
  assert.equal(sanctionForStrike(2).days, 7);
  assert.equal(sanctionForStrike(3).action, 'bloqueo');
  assert.equal(sanctionForStrike(9).action, 'bloqueo');
});

const blocked = [
  'Chévere. ¿Me pasa su WhatsApp para cuadrar?',
  'escríbeme al 0987654321',
  'mi cel es 098 765 4321',
  'llama al 098-765-4321',
  '+593 98 765 4321',
  'cero nueve ocho siete seis cinco cuatro tres dos uno',
  'mándame un correo a lucho.gasfiter@gmail.com',
  'búscame en Insta',
  'mejor arreglamos por fuera y te sale más barato',
  'te escribo por wsp',
];
for (const msg of blocked) {
  test(`bloquea: "${msg}"`, () => assert.equal(moderateMessage(msg).blocked, true));
}

const allowed = [
  'Buenas, ¿me da destapando la cañería de la cocina?',
  'Claro, mija, de una. Ya mismo llego.',
  'Llego a las 3 y 30, son 40 dólares',
  'Vivo en la calle 10 de agosto, casa 2',
  'Voy a instalar la llave nueva',
  'Necesito uno o dos tomacorrientes',
];
for (const msg of allowed) {
  test(`permite: "${msg}"`, () => assert.equal(moderateMessage(msg).blocked, false));
}

test('distancia Haversine razonable', () => {
  const d = distanceKm(0.3517, -78.1223, 0.3610, -78.1290);
  assert.ok(d > 1 && d < 1.5, `esperaba ~1,3 km, fue ${d}`);
});

describe('cuenta bancaria del trabajador', () => {
  const good = { bank_name: 'Banco Pichincha', bank_account_type: 'ahorros', bank_account_number: '2200-123 456',
    bank_holder_name: '  Luis   Andrade ', bank_holder_id: '1002003004' };
  it('acepta y normaliza una cuenta válida', () => {
    const r = validateBankAccount(good);
    assert.equal(r.ok, true);
    assert.equal(r.account.bank_account_number, '2200123456');
    assert.equal(r.account.bank_holder_name, 'Luis Andrade');
  });
  it('rechaza banco, tipo, número y cédula inválidos', () => {
    const r = validateBankAccount({ bank_name: 'Mi banco', bank_account_type: 'x', bank_account_number: '12',
      bank_holder_name: 'L', bank_holder_id: '123' });
    assert.equal(r.ok, false);
    assert.equal(r.errors.length, 5);
  });
  it('acepta RUC de 13 dígitos', () => {
    assert.equal(validateBankAccount({ ...good, bank_holder_id: '1002003004001' }).ok, true);
  });
  it('enmascara el número de cuenta', () => assert.equal(maskAccount('2200123456'), '••••3456'));
  it('genera el CSV de pagos con montos en dólares y escapa comas', () => {
    const csv = payoutsCsv([{ ...good, bank_holder_name: 'Andrade, Luis', bank_account_number: '2200123456',
      amount_cents: 3600, orders_count: 1 }]);
    const [header, row] = csv.trim().split('\n');
    assert.match(header, /^cedula_ruc,titular/);
    assert.equal(row, '1002003004,"Andrade, Luis",Banco Pichincha,ahorros,2200123456,36.00,Cachuelando 1 trabajos');
  });
});

describe('flujo del pedido (máquina de estados)', () => {
  it('el maestro acepta o rechaza solo solicitudes', () => {
    assert.equal(transitionError('accept', 'solicitado', 'trabajador'), null);
    assert.match(transitionError('accept', 'solicitado', 'cliente'), /No puedes/);
    assert.match(transitionError('accept', 'pagado', 'trabajador'), /no permite/);
  });
  it('el cliente no puede liberar el pago antes de que el maestro llegue', () => {
    assert.ok(transitionError('confirm', 'pagado', 'cliente'));
    assert.ok(transitionError('confirm', 'en_camino', 'cliente'));
    assert.equal(transitionError('confirm', 'en_progreso', 'cliente'), null);
    assert.equal(transitionError('confirm', 'terminado', 'cliente'), null);
  });
  it('el maestro solo cancela después de aceptar y antes de salir', () => {
    assert.match(transitionError('cancel', 'solicitado', 'trabajador'), /recházalo/);
    assert.equal(transitionError('cancel', 'pagado', 'trabajador'), null);
    assert.ok(transitionError('cancel', 'en_camino', 'trabajador'));
    assert.ok(transitionError('cancel', 'en_camino', 'cliente'));
  });
  it('el botón de ayuda funciona durante toda la visita', () => {
    for (const s of ['pagado', 'en_camino', 'en_progreso', 'terminado']) assert.equal(transitionError('sos', s, 'cliente'), null);
    assert.ok(transitionError('sos', 'completado', 'cliente'));
  });
});

describe('seguridad de la visita', () => {
  const order = { client_id: 1, worker_id: 2, status: 'pendiente_pago', address_detail: 'Bolívar y Oviedo 7-45',
    arrival_code: '0420', share_token: 'abc' };
  const client = { id: 1, role: 'cliente' };
  const worker = { id: 2, role: 'trabajador' };
  it('el maestro no ve la dirección hasta que el cliente paga', () => {
    assert.equal(orderForViewer(order, worker).address_detail, null);
    assert.equal(orderForViewer(order, worker).address_hidden, true);
    assert.equal(orderForViewer({ ...order, status: 'en_camino' }, worker).address_detail, 'Bolívar y Oviedo 7-45');
  });
  it('la dirección se vuelve a ocultar cuando termina el trabajo', () => {
    assert.equal(orderForViewer({ ...order, status: 'completado' }, worker).address_detail, null);
    assert.equal(orderForViewer({ ...order, status: 'completado' }, client).address_detail, 'Bolívar y Oviedo 7-45');
  });
  it('el código de llegada solo lo ve el cliente, y solo antes de que el maestro llegue', () => {
    assert.equal(orderForViewer({ ...order, status: 'pagado' }, worker).arrival_code, null);
    assert.equal(orderForViewer({ ...order, status: 'pagado' }, client).arrival_code, '0420');
    assert.equal(orderForViewer({ ...order, status: 'en_progreso' }, client).arrival_code, null);
    assert.equal(orderForViewer(order, worker).share_token, null);
  });
  it('código de llegada: acierta, falla y se bloquea a los 5 intentos', () => {
    assert.deepEqual(checkArrivalCode('0420', '04 20', 0), { ok: true, locked: false, left: 5 });
    assert.deepEqual(checkArrivalCode('0420', '1234', 0), { ok: false, locked: false, left: 4 });
    assert.deepEqual(checkArrivalCode('0420', '1234', 4), { ok: false, locked: true, left: 0 });
    assert.equal(checkArrivalCode('0420', '0420', 5).ok, false);
    assert.match(newArrivalCode(() => 0.0042), /^\d{4}$/);
    assert.equal(newArrivalCode(() => 0.0042), '0042');
  });
  it('valida cédulas ecuatorianas', () => {
    assert.equal(validCedula('1710034065'), true);
    assert.equal(validCedula('1710034066'), false); // dígito verificador
    assert.equal(validCedula('9910034065'), false); // provincia
    assert.equal(validCedula('17100340'), false);
    assert.equal(maskCedula('1710034065'), '••••••4065');
  });
  it('valida la dirección y no deja esconder un teléfono en la referencia', () => {
    const a = { sector: 'Centro', main_street: 'Bolívar', cross_street: 'Oviedo', house_number: '7-45', reference: 'portón verde' };
    const ok = validateAddress(a);
    assert.equal(ok.ok, true);
    assert.equal(formatAddress(ok.address), 'Bolívar y Oviedo N.º 7-45 (portón verde)');
    assert.equal(validateAddress({ ...a, reference: 'llamar al 0987654321' }).ok, false);
    assert.equal(validateAddress({ ...a, sector: 'Quito' }).ok, false);
  });
  it('valida la solicitud: hora futura y descripción sin contactos', () => {
    const now = new Date('2026-12-07T15:00:00Z');
    assert.equal(validateRequest({ scheduled_for: '2026-12-08T14:00:00Z', notes: 'Gotea el lavabo' }, now).ok, true);
    assert.equal(validateRequest({ scheduled_for: '2026-12-06T14:00:00Z' }, now).ok, false);
    assert.equal(validateRequest({ scheduled_for: '2027-02-01T14:00:00Z' }, now).ok, false);
    assert.equal(validateRequest({ scheduled_for: '2026-12-08T14:00:00Z', notes: 'escríbeme al wsp' }, now).ok, false);
  });
});

describe('el maestro no llegó', () => {
  it('el cliente puede pedir el reembolso desde la hora agendada + 45 min', () => {
    const t = new Date('2026-12-08T15:00:00Z');
    assert.equal(noShowAt(t).toISOString(), '2026-12-08T15:45:00.000Z');
    assert.equal(transitionError('no_show', 'pagado', 'cliente'), null);
    assert.equal(transitionError('no_show', 'en_camino', 'cliente'), null);
  });
  it('si el maestro ya escribió el código de llegada, ya no aplica', () => {
    assert.ok(transitionError('no_show', 'en_progreso', 'cliente'));
    assert.ok(transitionError('no_show', 'en_camino', 'trabajador'));
  });
  it('faltas: 1 día sin trabajos nuevos, luego 7 días, luego bloqueo', () => {
    assert.deepEqual([sanctionForNoShow(1).action, sanctionForNoShow(1).days], ['pausa', 1]);
    assert.deepEqual([sanctionForNoShow(2).action, sanctionForNoShow(2).days], ['pausa', 7]);
    assert.equal(sanctionForNoShow(3).action, 'bloqueo');
  });
});

describe('publicidad de ferreterías', () => {
  const trades = ['gasfiteria', 'electricidad'];
  it('valida el anuncio y normaliza el cupón', () => {
    const r = validateAd({ advertiser: 'Ferretería La Llave', title: '15% en PVC', body: 'Válido en el local',
      coupon: 'llave15', trade_slugs: ['gasfiteria'], monthly_cents: 4000 }, trades);
    assert.equal(r.ok, true);
    assert.equal(r.ad.coupon, 'LLAVE15');
  });
  it('rechaza oficios que no existen y precios negativos', () => {
    assert.equal(validateAd({ advertiser: 'X Y', title: 'Oferta', trade_slugs: ['astronauta'] }, trades).ok, false);
    assert.equal(validateAd({ advertiser: 'X Y', title: 'Oferta', monthly_cents: -1 }, trades).ok, false);
  });
  it('muestra a cada maestro solo las ofertas de su oficio (o las generales)', () => {
    assert.equal(adMatchesTrades({ trade_slugs: ['gasfiteria'] }, ['gasfiteria']), true);
    assert.equal(adMatchesTrades({ trade_slugs: ['pintura'] }, ['gasfiteria']), false);
    assert.equal(adMatchesTrades({ trade_slugs: null }, ['carpinteria']), true);
  });
});

describe('ubicación del maestro', () => {
  it('acepta puntos de Ecuador y rechaza los de afuera', () => {
    assert.equal(insideEcuador(0.35, -78.12), true);   // Ibarra
    assert.equal(insideEcuador(-0.9, -89.6), true);    // Galápagos
    assert.equal(insideEcuador(4.7, -74.1), false);    // Bogotá
    assert.equal(insideEcuador(NaN, -78), false);
  });
  it('encuentra el sector de Ibarra más cercano', () => {
    assert.equal(nearestSector(0.331, -78.122).name, 'Caranqui');
    assert.equal(nearestSector(0.3517, -78.1223).name, 'Centro');
  });
});
