-- Esquema de base de datos de Cachuelando (PostgreSQL)
-- Montos en centavos (INTEGER) para evitar errores de redondeo.

DROP TABLE IF EXISTS ad_events, ads, notifications, incidents, events, disputes, ratings, sanctions, messages, payment_intents, payments, orders, payouts, services, trades, users CASCADE;

CREATE TABLE users (
  id              SERIAL PRIMARY KEY,
  role            TEXT NOT NULL CHECK (role IN ('cliente', 'trabajador', 'admin')),
  name            TEXT NOT NULL,
  email           TEXT NOT NULL UNIQUE,
  password_hash   TEXT NOT NULL,
  cedula          TEXT,
  phone           TEXT,
  verified        BOOLEAN NOT NULL DEFAULT FALSE,   -- cédula y antecedentes revisados
  background_code TEXT,                             -- n.º del certificado de antecedentes penales (Min. del Interior)
  background_checked_at TIMESTAMPTZ,                -- cuándo lo revisó el admin (vence a los 6 meses)
  available       BOOLEAN NOT NULL DEFAULT TRUE,    -- el maestro recibe solicitudes nuevas
  jobs_paused_until TIMESTAMPTZ,                    -- sanción por no llegar: no puede aceptar trabajos nuevos
  -- Dirección del cliente (calle principal y secundaria, como se usa en Ecuador)
  address_sector       TEXT,
  address_main_street  TEXT,
  address_cross_street TEXT,
  address_house_number TEXT,
  address_reference    TEXT,
  featured        BOOLEAN NOT NULL DEFAULT FALSE,   -- Plan Destacado
  lat             DOUBLE PRECISION,
  lng             DOUBLE PRECISION,
  strikes         INTEGER NOT NULL DEFAULT 0,       -- intentos de evasión detectados
  suspended_until TIMESTAMPTZ,
  blocked         BOOLEAN NOT NULL DEFAULT FALSE,
  -- Cuenta bancaria donde el trabajador recibe sus pagos (solo la ven él y el admin)
  bank_name           TEXT,
  bank_account_type   TEXT CHECK (bank_account_type IN ('ahorros', 'corriente')),
  bank_account_number TEXT,
  bank_holder_name    TEXT,
  bank_holder_id      TEXT,                          -- cédula o RUC del titular
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE trades (
  id   SERIAL PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL
);

CREATE TABLE services (
  id          SERIAL PRIMARY KEY,
  worker_id   INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  trade_id    INTEGER NOT NULL REFERENCES trades(id),
  title       TEXT NOT NULL,
  price_cents INTEGER NOT NULL CHECK (price_cents > 0),
  active      BOOLEAN NOT NULL DEFAULT TRUE
);

-- Transferencias de Cachuelando a los trabajadores (agrupan varios pedidos liberados)
CREATE TABLE payouts (
  id            SERIAL PRIMARY KEY,
  worker_id     INTEGER NOT NULL REFERENCES users(id),
  amount_cents  INTEGER NOT NULL CHECK (amount_cents > 0),
  orders_count  INTEGER NOT NULL,
  bank_snapshot JSONB NOT NULL,                      -- cuenta a la que se transfirió
  reference     TEXT NOT NULL,                       -- n.º de comprobante del banco
  created_by    INTEGER NOT NULL REFERENCES users(id),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE orders (
  id                 SERIAL PRIMARY KEY,
  client_id          INTEGER NOT NULL REFERENCES users(id),
  worker_id          INTEGER NOT NULL REFERENCES users(id),
  service_id         INTEGER NOT NULL REFERENCES services(id),
  title              TEXT NOT NULL,
  price_cents        INTEGER NOT NULL,
  commission_rate    NUMERIC(4,2) NOT NULL,
  commission_cents   INTEGER NOT NULL,
  worker_payout_cents INTEGER NOT NULL,
  status             TEXT NOT NULL CHECK (status IN
                       ('solicitado', 'rechazado', 'expirado', 'pendiente_pago', 'pagado', 'en_camino',
                        'en_progreso', 'terminado', 'completado', 'en_disputa', 'reembolsado', 'cancelado')),
  -- Lo que pidió el cliente
  scheduled_for      TIMESTAMPTZ NOT NULL,             -- día y hora en que quiere al maestro
  notes              TEXT,                             -- descripción del problema
  -- Dirección: el maestro ve el sector siempre, la dirección exacta solo cuando el trabajo está pagado y activo
  address_sector     TEXT NOT NULL,
  address_detail     TEXT NOT NULL,
  lat                DOUBLE PRECISION,
  lng                DOUBLE PRECISION,
  -- Seguridad de la visita
  arrival_code       TEXT,                             -- 4 dígitos que el maestro dice en la puerta
  arrival_attempts   INTEGER NOT NULL DEFAULT 0,
  share_token        TEXT UNIQUE,                      -- enlace para que un familiar siga la visita
  cancelled_by       INTEGER REFERENCES users(id),
  -- Tiempos de cada paso
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  accepted_at        TIMESTAMPTZ,
  paid_at            TIMESTAMPTZ,
  departed_at        TIMESTAMPTZ,
  arrived_at         TIMESTAMPTZ,
  finished_at        TIMESTAMPTZ,
  completed_at       TIMESTAMPTZ,
  auto_released      BOOLEAN NOT NULL DEFAULT FALSE,   -- se liberó solo a las 48 h
  no_show            BOOLEAN NOT NULL DEFAULT FALSE,   -- el maestro no llegó: se reembolsó al cliente
  reminder_sent_at   TIMESTAMPTZ,                      -- recordatorio "¿ya vas?" al maestro
  payout_id          INTEGER REFERENCES payouts(id)  -- NULL = aún no se le transfiere al trabajador
);
CREATE INDEX ON orders (status);

-- Pago retenido (escrow): se libera al trabajador solo cuando el cliente confirma
CREATE TABLE payments (
  id           SERIAL PRIMARY KEY,
  order_id     INTEGER NOT NULL UNIQUE REFERENCES orders(id),
  amount_cents INTEGER NOT NULL,
  method       TEXT NOT NULL CHECK (method IN ('tarjeta', 'transferencia', 'deuna')),
  provider     TEXT NOT NULL,
  provider_ref TEXT NOT NULL,
  status       TEXT NOT NULL CHECK (status IN ('retenido', 'liberado', 'reembolsado')),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  settled_at   TIMESTAMPTZ
);

-- Cobros DeUna: el cliente escanea un QR en su app DeUna; al aprobarse se crea el pago retenido
CREATE TABLE payment_intents (
  id           SERIAL PRIMARY KEY,
  order_id     INTEGER NOT NULL REFERENCES orders(id),
  provider     TEXT NOT NULL DEFAULT 'deuna',
  ref          TEXT NOT NULL UNIQUE,
  amount_cents INTEGER NOT NULL,
  qr_payload   TEXT NOT NULL,
  deeplink     TEXT NOT NULL,
  status       TEXT NOT NULL DEFAULT 'pendiente' CHECK (status IN ('pendiente', 'aprobado', 'expirado', 'cancelado')),
  expires_at   TIMESTAMPTZ NOT NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  approved_at  TIMESTAMPTZ
);
CREATE INDEX ON payment_intents (order_id);

CREATE TABLE messages (
  id          SERIAL PRIMARY KEY,
  sender_id   INTEGER NOT NULL REFERENCES users(id),
  receiver_id INTEGER NOT NULL REFERENCES users(id),
  body        TEXT NOT NULL,
  blocked     BOOLEAN NOT NULL DEFAULT FALSE,
  block_reason TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX messages_pair_idx ON messages (LEAST(sender_id, receiver_id), GREATEST(sender_id, receiver_id), created_at);

CREATE TABLE sanctions (
  id         SERIAL PRIMARY KEY,
  user_id    INTEGER NOT NULL REFERENCES users(id),
  level      INTEGER NOT NULL,           -- 1 advertencia, 2 suspensión 7 días, 3 bloqueo
  action     TEXT NOT NULL CHECK (action IN ('advertencia', 'suspension', 'pausa', 'bloqueo')),
  reason     TEXT NOT NULL,
  message_id INTEGER REFERENCES messages(id),
  order_id   INTEGER REFERENCES orders(id),  -- sanción por no llegar a un trabajo
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Calificaciones de ambos lados
CREATE TABLE ratings (
  id         SERIAL PRIMARY KEY,
  order_id   INTEGER NOT NULL REFERENCES orders(id),
  rater_id   INTEGER NOT NULL REFERENCES users(id),
  ratee_id   INTEGER NOT NULL REFERENCES users(id),
  stars      INTEGER NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment    TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (order_id, rater_id)
);

CREATE TABLE disputes (
  id          SERIAL PRIMARY KEY,
  order_id    INTEGER NOT NULL UNIQUE REFERENCES orders(id),
  opened_by   INTEGER NOT NULL REFERENCES users(id),
  reason      TEXT NOT NULL,
  status      TEXT NOT NULL DEFAULT 'abierta' CHECK (status IN ('abierta', 'resuelta')),
  resolution  TEXT CHECK (resolution IN ('liberar', 'reembolsar')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at TIMESTAMPTZ
);

-- Pipeline de datos: captura de eventos para KPIs (luego exportable a BigQuery)
CREATE TABLE events (
  id         BIGSERIAL PRIMARY KEY,
  type       TEXT NOT NULL,
  user_id    INTEGER REFERENCES users(id),
  payload    JSONB NOT NULL DEFAULT '{}',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX events_type_idx ON events (type, created_at);

-- Incidentes de seguridad: botón de ayuda o código de llegada equivocado demasiadas veces
CREATE TABLE incidents (
  id          SERIAL PRIMARY KEY,
  order_id    INTEGER NOT NULL REFERENCES orders(id),
  reported_by INTEGER REFERENCES users(id),           -- NULL = lo generó el sistema
  kind        TEXT NOT NULL CHECK (kind IN ('ayuda', 'codigo')),
  note        TEXT,
  status      TEXT NOT NULL DEFAULT 'abierto' CHECK (status IN ('abierto', 'atendido')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  handled_at  TIMESTAMPTZ
);

-- Avisos para cada usuario (la app los consulta; en producción además se envían como push con Firebase)
CREATE TABLE notifications (
  id         SERIAL PRIMARY KEY,
  user_id    INTEGER NOT NULL REFERENCES users(id),
  kind       TEXT NOT NULL,
  title      TEXT NOT NULL,
  body       TEXT NOT NULL,
  order_id   INTEGER REFERENCES orders(id),
  read_at    TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON notifications (user_id, id);

-- Publicidad de ferreterías: anuncios que ven los maestros en su perfil, según sus oficios
CREATE TABLE ads (
  id            SERIAL PRIMARY KEY,
  advertiser    TEXT NOT NULL,                    -- nombre de la ferretería
  title         TEXT NOT NULL,                    -- la oferta
  body          TEXT NOT NULL,
  coupon        TEXT,                             -- código que el maestro muestra en caja
  trade_slugs   TEXT[],                           -- oficios a los que va dirigido (NULL = todos)
  monthly_cents INTEGER NOT NULL DEFAULT 0 CHECK (monthly_cents >= 0),  -- lo que paga la ferretería al mes
  active        BOOLEAN NOT NULL DEFAULT TRUE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Cada vez que un maestro ve o toca un anuncio (para el reporte a la ferretería)
CREATE TABLE ad_events (
  id         BIGSERIAL PRIMARY KEY,
  ad_id      INTEGER NOT NULL REFERENCES ads(id) ON DELETE CASCADE,
  user_id    INTEGER REFERENCES users(id),
  kind       TEXT NOT NULL CHECK (kind IN ('vista', 'clic')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON ad_events (ad_id, kind);
