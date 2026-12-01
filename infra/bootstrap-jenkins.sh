#!/usr/bin/env bash
# Deja el job multibranch de Jenkins listo para la demo. Es idempotente.
#
# Cuando Configuration as Code crea el job (primer arranque o tras demos/reset.sh), marca las
# ramas que no son PR con "Suppress automatic SCM triggering" para que el primer escaneo no lance
# cuatro builds a la vez (ver infra/jenkins/casc.yaml). Este script espera a que ese primer escaneo
# termine y quita la marca: desde ese momento los webhooks de Gitea y "Scan Repository Now"
# construyen dev, qua, pre y pro con normalidad.
# Uso: infra/bootstrap-jenkins.sh      (Jenkins debe estar arrancado; infra/up.sh ya lo garantiza)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

JOB_NAME="formacion-frontend-demo"
ensure_env_file
require_jq
JENKINS_BASE="$(jenkins_url)"
JENKINS_BASE="${JENKINS_BASE%/}"
AUTH="$(env_get JENKINS_ADMIN_USER):$(env_get JENKINS_ADMIN_PASSWORD)"
JAR="$(mktemp)"
trap 'rm -f "$JAR"' EXIT

# --- Wait for the job and its first indexing -------------------------------------------------

info "Esperando al job $JOB_NAME y a su primer escaneo ..."
started=$SECONDS
# The indexing log ends with "Finished: <result>" when the scan is over.
until [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -u "$AUTH" "$JENKINS_BASE/job/$JOB_NAME/api/json")" = 200 ] \
  && curl -s --max-time 10 -u "$AUTH" "$JENKINS_BASE/job/$JOB_NAME/indexing/consoleText" | tail -n 3 | grep -q '^Finished: '; do
  [ $((SECONDS - started)) -lt 120 ] || die "El job $JOB_NAME no está listo en 120 s (mira $JENKINS_BASE/job/$JOB_NAME/indexing/console)."
  sleep 2
done

# --- Remove the "no triggers" mark -------------------------------------------------------------

crumb="$(curl -sS --max-time 30 -c "$JAR" -u "$AUTH" "$JENKINS_BASE/crumbIssuer/api/json" | jq -r '.crumbRequestField + ":" + .crumb')"
result="$(curl -sS --max-time 60 -b "$JAR" -u "$AUTH" -H "$crumb" --data-urlencode 'script=
import jenkins.branch.*
def job = jenkins.model.Jenkins.get().getItemByFullName("formacion-frontend-demo")
def removed = 0
if (job instanceof MultiBranchProject) {
  job.getSources().each { source ->
    def strategy = source.getStrategy()
    def props = strategy == null ? [] : (strategy.getPropertiesFor(new jenkins.scm.api.SCMHead("dev")) ?: [])
    if (props.any { it instanceof NoTriggerBranchProperty }) {
      source.setStrategy(new DefaultBranchPropertyStrategy(new BranchProperty[0]))
      removed++
    }
  }
  if (removed > 0) { job.save() }
}
println removed' "$JENKINS_BASE/scriptText")"
case "$(printf '%s' "$result" | tr -d '[:space:]')" in
  0) ok "Job $JOB_NAME: los builds de las ramas ya se lanzan con normalidad" ;;
  1) ok "Job $JOB_NAME: primer escaneo terminado; los builds de las ramas ya se lanzan con normalidad" ;;
  *) die "No se pudo preparar el job $JOB_NAME en Jenkins: $(printf '%s' "$result" | head -c 300)" ;;
esac
