#!/bin/sh
# Se ejecuta en cada arranque del contenedor, antes de nginx (mecanismo docker-entrypoint.d
# de la imagen oficial). Genera la página de aviso "Sin desplegar todavía en <env>" a partir
# de una plantilla, de modo que la misma plantilla sirve para los cuatro entornos.
set -e

template="/etc/nginx/fallback/index.html.template"
target="/usr/share/nginx/html/__sin-desplegar.html"

if [ ! -r "$template" ]; then
    echo "30-fallback-page.sh: no se encuentra $template; la página de aviso no se genera" >&2
    exit 0
fi

# Solo se sustituye ${DEPLOY_ENV}; el resto del archivo no contiene variables.
envsubst '${DEPLOY_ENV}' < "$template" > "$target"
echo "30-fallback-page.sh: página de aviso generada para el entorno '${DEPLOY_ENV:-?}'"
