#!/usr/bin/env bash
# Detiene el stack y borra sus volúmenes: SonarQube, Jenkins y los despliegues vuelven al
# estado inicial (como la primera vez que se ejecutó infra/up.sh).
# Pide confirmación salvo que se ejecute con -y.
#   infra/reset.sh        pregunta antes de borrar
#   infra/reset.sh -y     borra sin preguntar
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  echo "Uso: infra/reset.sh [-y]   Detiene el stack y borra todos sus volúmenes."
  exit 0
fi
if [ "${1:-}" != "-y" ]; then
  [ -t 0 ] || die "No hay terminal para confirmar. Ejecuta: infra/reset.sh -y"
  echo "Esto borra TODOS los datos del stack: proyectos de SonarQube, credenciales y jobs de"
  echo "Jenkins, y los builds desplegados en dev, qua, pre y pro. No se puede deshacer."
  read -r -p "¿Continuar? [s/N] " answer
  case "$answer" in s|S|y|Y) ;; *) echo "Cancelado."; exit 0 ;; esac
fi

compose_cmd_init
ensure_engine
ensure_env_file

info "Deteniendo el stack y borrando sus volúmenes ..."
compose down -v
ok "Stack detenido y volúmenes borrados. infra/up.sh volverá a dejarlo todo listo desde cero"
