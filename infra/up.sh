#!/usr/bin/env bash
# Levanta el stack de la demo: Gitea, SonarQube, Jenkins y los cuatro entornos simulados.
#   1. Comprueba que el motor de contenedores responde y que los puertos están libres.
#   2. Crea infra/.env a partir de .env.example si no existe (y genera las contraseñas).
#   3. Arranca SonarQube y espera a que esté sano.
#   4. Ejecuta bootstrap-sonar.sh si todavía no hay SONAR_TOKEN.
#   5. Arranca Gitea y ejecuta bootstrap-gitea.sh (usuarios, tokens, repo sembrado, protecciones).
#   6. Arranca Jenkins y los entornos, espera a Jenkins, ejecuta bootstrap-jenkins.sh (deja el job
#      listo tras su primer escaneo) y muestra las URLs.
# Se puede ejecutar con el stack ya levantado: no cambia nada, solo comprueba.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

compose_cmd_init
ensure_engine
ensure_env_file
require_var JENKINS_ADMIN_USER "Edítalo a mano."
require_var JENKINS_ADMIN_PASSWORD "Vuelve a generar .env (bórralo y ejecuta otra vez)."
require_var SONAR_ADMIN_USER "Edítalo a mano."
require_var SONAR_ADMIN_PASSWORD "Vuelve a generar .env (bórralo y ejecuta otra vez)."
require_var GITEA_ADMIN_PASSWORD "Vuelve a generar .env (bórralo y ejecuta otra vez)."
check_ports

# --- SonarQube -------------------------------------------------------------------------

info "Arrancando SonarQube ($(sonar_url)) ..."
compose up -d sonarqube
printf 'Esperando a que SonarQube esté sano'
if ! wait_sonar_up 300; then
  compose logs --tail 40 sonarqube >&2 || true
  die "SonarQube no está sano después de 5 min. Revisa los logs: docker-compose -f infra/compose.yaml logs sonarqube"
fi
ok "SonarQube sano en $(sonar_url)"

# --- One-time SonarQube setup ----------------------------------------------------------

if [ -z "$(env_get SONAR_TOKEN 2>/dev/null || true)" ]; then
  "$INFRA_DIR/bootstrap-sonar.sh"
else
  ok "SONAR_TOKEN ya configurado: SonarQube ya está preparado"
fi

# --- Gitea -----------------------------------------------------------------------------

# Before Jenkins: its credential (GITEA_CI_TOKEN) is created by the bootstrap and JCasC reads
# it from infra/.env when the controller starts.
info "Arrancando Gitea ($(gitea_url)) ..."
compose up -d gitea
printf 'Esperando a que Gitea esté sano'
if ! wait_gitea_up 120; then
  compose logs --tail 40 gitea >&2 || true
  die "Gitea no responde después de 2 min. Revisa los logs: docker-compose -f infra/compose.yaml logs gitea"
fi
ok "Gitea sano en $(gitea_url)"
"$INFRA_DIR/bootstrap-gitea.sh"

# --- Jenkins and environments ----------------------------------------------------------

info "Arrancando Jenkins ($(jenkins_url)) ..."
# Only logs newer than this instant are shown if the start fails (container logs persist).
jenkins_started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
compose up -d jenkins
# Jenkins mounts the "deploy" volume first, so /deploy/{dev,qua,pre,pro} is created with its
# ownership before the nginx containers mount the same volume read-only.
printf 'Esperando al contenedor de Jenkins'
started=$SECONDS
until container_running formacion-jenkins || [ $((SECONDS - started)) -ge 120 ]; do printf '.'; sleep 2; done
printf '\n'
container_running formacion-jenkins || { docker logs --since "$jenkins_started_at" formacion-jenkins 2>&1 | tail -40 >&2 || true; die "El contenedor de Jenkins no arranca."; }

info "Arrancando los entornos dev, qua, pre y pro ..."
compose up -d env-dev env-qua env-pre env-pro

printf 'Esperando a Jenkins'
if ! wait_http_200 "$(jenkins_url)login" 300 formacion-jenkins; then
  docker logs --since "$jenkins_started_at" formacion-jenkins 2>&1 | grep -vE '^\s+at ' | tail -60 >&2 || true
  die "Jenkins no responde en $(jenkins_url). Mira los errores (SEVERE) en los logs de arriba."
fi
ok "Jenkins listo en $(jenkins_url)"
"$INFRA_DIR/bootstrap-jenkins.sh"

# --- Sanity checks ---------------------------------------------------------------------

# With JCasC applied, anonymous users cannot read anything: /api/json must not be 200.
if curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$(jenkins_url)api/json" 2>/dev/null | grep -qx 200; then
  warn "Jenkins permite lectura anónima: la configuración de seguridad (casc.yaml) no se ha aplicado."
fi
if compose logs --no-color jenkins 2>/dev/null | grep -qE '(SEVERE|ERROR).*ConfigurationAsCode'; then
  warn "Hay errores de Configuration as Code en los logs de Jenkins: docker-compose -f infra/compose.yaml logs jenkins"
fi

# --- URLs ------------------------------------------------------------------------------

echo
ok "Stack de la demo levantado"
echo "  Jenkins:   $(jenkins_url)   (usuario y contraseña: $ENV_FILE)"
echo "  SonarQube: $(sonar_url)   (usuario y contraseña: $ENV_FILE)"
echo "  Gitea:     $(gitea_url)   (usuarios admin, autor, revisor y jenkins-ci: contraseñas en $ENV_FILE)"
for env in "${ENV_NAMES[@]}"; do
  printf '  %-9s %s\n' "$env:" "$(env_url "$env")"
done
