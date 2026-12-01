#!/usr/bin/env bash
# Returns the demo environment to its initial state, so a demo (or a recording take) can start
# over. Idempotent: running it twice leaves the same state.
#   1. Gitea: deletes the repository (PRs, branches, tags, releases) and creates it again, seeded
#      from the working tree of this repository (dev, qua, pre and pro on the same commit).
#   2. Jenkins: deletes the multibranch job (and with it every build) and recreates it by reloading
#      Configuration as Code.
#   3. SonarQube: deletes the project (analyses, history, gate results).
#   4. Environments: empties /deploy/{dev,qua,pre,pro} (the pages show "Sin desplegar todavía").
# Users, tokens, webhook and the rest of the stack are not touched.
# Uso: demos/reset.sh [-y]      (-y: no pide confirmación)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

case "${1:-}" in
  -h|--help) echo "Uso: demos/reset.sh [-y]   Devuelve Gitea, Jenkins, SonarQube y los entornos al estado inicial."; exit 0 ;;
  -y) ;;
  "")
    [ -t 0 ] || die "No hay terminal para confirmar. Ejecuta: demos/reset.sh -y"
    echo "Esto borra el repositorio $ORG/$REPO de Gitea (PR, ramas, tags), todos los builds de Jenkins,"
    echo "el proyecto de SonarQube y lo desplegado en dev, qua, pre y pro, y lo vuelve a crear desde cero."
    read -r -p "¿Continuar? [s/N] " answer
    case "$answer" in s|S|y|Y) ;; *) echo "Cancelado."; exit 0 ;; esac
    ;;
  *) die "Argumento no reconocido: $1 (usa -y o --help)" ;;
esac

started=$SECONDS
compose_cmd_init
ensure_engine
require_stack

# --- 1. Gitea: repository from scratch -------------------------------------------------------

info "Gitea: borrando el repositorio $ORG/$REPO ..."
gitea admin DELETE "$REPO_API"
case "$G_CODE" in 204|404) ;; *) die "Gitea no pudo borrar el repositorio (HTTP $G_CODE): $G_BODY" ;; esac
info "Gitea: creando y sembrando de nuevo (infra/bootstrap-gitea.sh) ..."
"$INFRA_DIR/bootstrap-gitea.sh" >/dev/null
ok "Gitea: repositorio sembrado con dev, qua, pre y pro en el mismo commit"

# --- 2. Jenkins: job without history ---------------------------------------------------------

info "Jenkins: borrando el job $JOB_NAME y sus builds ..."
export JENKINS_JAR="${TMPDIR:-/tmp}/demos-reset-jenkins-$$.txt"
# A running build holds the job: ask them to stop first (best effort).
for branch_job_path in $(jenkins_get "$JOB_PATH/api/json?tree=jobs%5Bname%5D" 2>/dev/null | jq -r '.jobs[]?.name' 2>/dev/null || true); do
  build_no="$(last_build "$JOB_PATH/job/$branch_job_path")"
  if [ "$build_no" -gt 0 ] 2>/dev/null && [ "$(build_info "$JOB_PATH/job/$branch_job_path" "$build_no" | jq -r '.building' 2>/dev/null)" = true ]; then
    jenkins_post "$JOB_PATH/job/$branch_job_path/$build_no/stop" >/dev/null || true
  fi
done
sleep 2
jenkins_post "$JOB_PATH/doDelete" >/dev/null || true
info "Jenkins: recreando el job desde Configuration as Code ..."
code="$(jenkins_post "configuration-as-code/reload")"
case "$code" in 2??|3??) ;; *) die "Jenkins rechazó recargar Configuration as Code (HTTP $code)." ;; esac
# The job indexes itself when it is created (without building anything); bootstrap-jenkins.sh waits
# for that first scan and then re-enables the triggers. Then its four branch jobs must exist.
"$INFRA_DIR/bootstrap-jenkins.sh" >/dev/null
waited=$SECONDS
until [ "$(jenkins_get "$JOB_PATH/api/json?tree=jobs%5Bname%5D" 2>/dev/null | jq -r '[.jobs[]?.name] | length' 2>/dev/null || echo 0)" -ge 4 ]; do
  [ $((SECONDS - waited)) -lt 90 ] || die "Jenkins no ha descubierto las ramas del repositorio en 90 s (mira $JENKINS_BASE/$JOB_PATH/indexing/console)."
  sleep 3
done
rm -f "$JENKINS_JAR"
ok "Jenkins: job recreado sin builds (ramas dev, qua, pre y pro descubiertas)"

# --- 3. SonarQube: project -------------------------------------------------------------------

code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 60 -u "$(sonar_auth)" -X POST \
  "$SONAR_BASE/api/projects/delete" -d "project=$SONAR_PROJECT")"
case "$code" in 2??|404) ok "SonarQube: proyecto $SONAR_PROJECT borrado" ;; *) die "SonarQube no pudo borrar el proyecto (HTTP $code)." ;; esac

# --- 4. Deployed environments ------------------------------------------------------------------

for env_name in "${ENV_NAMES[@]}"; do
  docker exec formacion-jenkins sh -c "find /deploy/$env_name -mindepth 1 -delete" 2>/dev/null \
    || docker exec formacion-jenkins sh -c "find /deploy/$env_name -mindepth 1 -delete"
done
ok "Entornos dev, qua, pre y pro vacíos"

echo
ok "Reset completo en $((SECONDS - started)) s: Gitea $GITEA_BASE/$ORG/$REPO · Jenkins $JENKINS_BASE/$JOB_PATH/ · SonarQube $SONAR_BASE"
