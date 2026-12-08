// Carga backend/.env antes que cualquier otro módulo lea process.env.
// Las variables que ya existen (por ejemplo DATABASE_URL de Neon o las de Render) tienen prioridad.
import fs from 'node:fs';
import { parseEnv } from 'node:util';

const envFile = new URL('../.env', import.meta.url);
if (fs.existsSync(envFile)) {
  for (const [k, v] of Object.entries(parseEnv(fs.readFileSync(envFile, 'utf8')))) {
    if (process.env[k] === undefined) process.env[k] = v;
  }
}
