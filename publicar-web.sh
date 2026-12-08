#!/bin/bash
# Compila la app Flutter para web y la copia a backend/public/app para que Render la sirva.
# Úsalo antes de subir cambios de la app:  ./publicar-web.sh && git add -A && git commit -m "..." && git push
set -e
cd "$(dirname "$0")/app"
flutter build web --release
rm -rf ../backend/public/app
cp -r build/web ../backend/public/app
echo "Listo: backend/public/app actualizado"
