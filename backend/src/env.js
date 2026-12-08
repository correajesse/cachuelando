// Carga backend/.env antes que cualquier otro módulo lea process.env
import fs from 'node:fs';
const envFile = new URL('../.env', import.meta.url);
if (fs.existsSync(envFile)) process.loadEnvFile(envFile);
