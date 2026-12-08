#!/bin/bash
# Guarda la conexión de Neon en backend/.env.neon (no se sube a GitHub).
cd "$(dirname "$0")"
echo "Pega aquí la connection string de Neon (empieza con postgresql://) y presiona Enter."
echo "(No se va a ver lo que pegas: es normal, es una contraseña)"
read -rs URL
echo
URL="${URL#DATABASE_URL=}"
URL="${URL//\'/}"
URL="${URL//\"/}"
URL="${URL#psql }"
if [[ "$URL" != postgres*://*neon.tech* ]]; then
  echo "❌ Eso no parece una conexión de Neon. Debe empezar con postgresql:// y contener neon.tech. Vuelve a intentarlo."
  exit 1
fi
printf 'DATABASE_URL=%s\n' "$URL" > .env.neon
chmod 600 .env.neon
echo "✅ Guardado en backend/.env.neon. Ya puedes volver al chat."
