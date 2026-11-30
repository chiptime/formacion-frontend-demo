#!/usr/bin/env bash
# Detiene el stack de la demo (contenedores y red) conservando los volúmenes: los datos de
# SonarQube, JENKINS_HOME y los artefactos desplegados siguen ahí para el próximo arranque.
# Para borrar también los volúmenes usa infra/reset.sh.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

compose_cmd_init
ensure_engine
# compose needs infra/.env to interpolate the variables of compose.yaml.
ensure_env_file

info "Deteniendo el stack (los volúmenes se conservan) ..."
compose down
ok "Stack detenido. Vuelve a levantarlo con infra/up.sh; borra los datos con infra/reset.sh"
