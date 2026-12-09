#!/usr/bin/env bash
# Shared helpers for the demo scripts (demos/d*.sh, reset.sh, run-all.sh). It is sourced, never
# run on its own. Messages for people are in Spanish; comments are in English.
#
# Conventions:
#   - Every demo runs against the local Gitea/Jenkins/SonarQube stack (infra/up.sh).
#   - Users: autor (opens PRs and merges), revisor (approves), admin (site/Jenkins/Sonar admin).
#   - Scratch clones live under ${DEMO_WORKDIR:-$HOME/.cache/formacion-demo}, never in this repo.
#   - PAUSE=1 waits for Enter between steps (to record); the default does not pause.

# shellcheck source=../infra/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/infra/lib.sh"

DEMOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$DEMOS_DIR/.." && pwd)"
FIXTURES_DIR="$DEMOS_DIR/fixtures"
WORKDIR_ROOT="${DEMO_WORKDIR:-$HOME/.cache/formacion-demo}"

ORG="$(env_or_default GITEA_ORG formacion)"
REPO="$(env_or_default GITEA_REPO formacion-frontend-demo)"
GITEA_BASE="$(gitea_url)"
GITEA_API="$GITEA_BASE/api/v1"
JENKINS_BASE="$(jenkins_url)"
JENKINS_BASE="${JENKINS_BASE%/}"
JOB_NAME="formacion-frontend-demo"
JOB_PATH="job/$JOB_NAME"
SONAR_BASE="$(sonar_url)"
SONAR_PROJECT="formacion-frontend-demo"

# Timeouts (seconds) used when waiting for Jenkins.
BUILD_START_TIMEOUT="${BUILD_START_TIMEOUT:-180}"
BUILD_RUN_TIMEOUT="${BUILD_RUN_TIMEOUT:-600}"

require_jq
command -v curl >/dev/null 2>&1 || die "Falta 'curl'."
command -v git >/dev/null 2>&1 || die "Falta 'git'."

# --- Output: numbered steps, "what to look at", optional pauses ----------------------------

STEP_N=0
DEMO_ID=""
DEMO_T0=0
DEMO_RESULT="FAIL"

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_STEP=$'\033[1;36m' C_LOOK=$'\033[0;35m' C_DIM=$'\033[2m'
else
  C_STEP='' C_LOOK='' C_DIM=''
fi

# Waits for Enter when PAUSE=1 (reads from the terminal even if stdout is piped).
pause_here() {
  [ "${PAUSE:-0}" = "1" ] || return 0
  local tty=/dev/tty
  if [ -r "$tty" ] && [ -w "$tty" ]; then
    read -r -p "    [PAUSA] Pulsa Enter para continuar... " _ <"$tty" || true
  elif [ -t 0 ]; then
    read -r -p "    [PAUSA] Pulsa Enter para continuar... " _ || true
  fi
}

# step "text" — numbered step header.
step() {
  STEP_N=$((STEP_N + 1))
  printf '\n%s== Paso %d: %s%s\n' "$C_STEP" "$STEP_N" "$*" "$C_RESET"
}

# look "url or place" "what to look at" — tells the trainer where to look in the UI.
look() {
  printf '%s   > Mira: %s%s\n     %s%s\n' "$C_LOOK" "$1" "$C_RESET" "$C_DIM$2" "$C_RESET"
}

# detail "text" — plain indented line under a step.
detail() { printf '   %s\n' "$*"; }

# check "text" — a verified outcome.
check() { printf '%s   [OK]%s %s\n' "$C_OK" "$C_RESET" "$*"; }

# fail "text" — aborts the demo with a non-zero exit code.
fail() {
  printf '%s   [FALLO]%s %s\n' "$C_FAIL" "$C_RESET" "$*" >&2
  exit 1
}

# demo_begin ID "title" — starts the timer and prints the banner. The EXIT trap prints the result.
demo_begin() {
  DEMO_ID="$1"
  DEMO_T0=$SECONDS
  mkdir -p "$WORKDIR_ROOT"
  DEMO_RUN_DIR="$(mktemp -d "$WORKDIR_ROOT/$(printf '%s' "$DEMO_ID" | tr 'A-Z' 'a-z').XXXXXX")"
  JENKINS_JAR="$DEMO_RUN_DIR/jenkins-cookies.txt"
  trap demo_finish EXIT
  printf '%s############################################################%s\n' "$C_STEP" "$C_RESET"
  printf '%s# %s - %s%s\n' "$C_STEP" "$DEMO_ID" "$2" "$C_RESET"
  printf '%s############################################################%s\n' "$C_STEP" "$C_RESET"
  detail "Entorno: Gitea $GITEA_BASE | Jenkins $JENKINS_BASE | SonarQube $SONAR_BASE"
  detail "Directorio de trabajo (scratch): $DEMO_RUN_DIR"
}

# demo_ok — marks the demo as passed (call it as the last line of a demo).
demo_ok() { DEMO_RESULT="PASS"; }

demo_finish() {
  local code=$? elapsed=$((SECONDS - DEMO_T0))
  if [ "$DEMO_RESULT" = "PASS" ] && [ "$code" -eq 0 ]; then
    printf '\n%s[ OK ]%s %s correcto en %ds\n' "$C_OK" "$C_RESET" "$DEMO_ID" "$elapsed"
    printf 'DEMO_RESULT %s PASS %d\n' "$DEMO_ID" "$elapsed"
  else
    printf '\n%s[ERROR]%s %s falló tras %ds (código %d). Scratch: %s\n' "$C_FAIL" "$C_RESET" "$DEMO_ID" "$elapsed" "$code" "${DEMO_RUN_DIR:-?}" >&2
    printf 'DEMO_RESULT %s FAIL %d\n' "$DEMO_ID" "$elapsed"
    [ "$code" -ne 0 ] || exit 1
  fi
}

# --- Preconditions -------------------------------------------------------------------------

# Fails early (and clearly) when the stack is not up or the repo was not bootstrapped.
require_stack() {
  [ -f "$ENV_FILE" ] || die "Falta infra/.env: ejecuta infra/up.sh primero."
  local name
  for name in GITEA_AUTOR_TOKEN GITEA_REVISOR_TOKEN GITEA_ADMIN_TOKEN JENKINS_ADMIN_PASSWORD SONAR_ADMIN_PASSWORD; do
    [ -n "$(env_get "$name" 2>/dev/null || true)" ] || die "infra/.env no define $name: ejecuta infra/up.sh primero."
  done
  curl -fsS --max-time 10 "$GITEA_API/healthz" >/dev/null 2>&1 || curl -fsS --max-time 10 "$GITEA_BASE/api/healthz" >/dev/null 2>&1 \
    || die "Gitea no responde en $GITEA_BASE: ejecuta infra/up.sh."
  [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$JENKINS_BASE/login")" = 200 ] \
    || die "Jenkins no responde en $JENKINS_BASE: ejecuta infra/up.sh."
  curl -fsS --max-time 10 "$SONAR_BASE/api/system/status" 2>/dev/null | grep -q '"status":"UP"' \
    || die "SonarQube no está sano en $SONAR_BASE: ejecuta infra/up.sh."
}

# --- Gitea API ---------------------------------------------------------------------------------

# gitea_token USER — the API token of a demo user, from infra/.env.
gitea_token() { env_get "GITEA_$(printf '%s' "$1" | tr 'a-z' 'A-Z')_TOKEN"; }

# gitea USER METHOD PATH [JSON] — sets G_CODE and G_BODY. Never fails on HTTP errors.
# The token goes in a header file (process substitution), not on the command line.
gitea() {
  local user="$1" method="$2" path="$3" data="${4:-}" out token
  token="$(gitea_token "$user")"
  local args=(-sS --max-time 60 -w $'\n%{http_code}' -X "$method" -H 'Content-Type: application/json')
  [ -z "$data" ] || args+=(-d "$data")
  out="$(curl "${args[@]}" -H @<(printf 'Authorization: token %s\n' "$token") "$GITEA_API$path")" \
    || die "No se pudo contactar con Gitea ($method $path)."
  G_CODE="${out##*$'\n'}"
  G_BODY="${out%$'\n'*}"
}

# gitea_ok USER METHOD PATH [JSON] — like gitea, but fails unless the status is 2xx.
gitea_ok() {
  gitea "$@"
  case "$G_CODE" in
    2??) ;;
    *) fail "Gitea rechazó $2 $3 (HTTP $G_CODE): $(printf '%s' "$G_BODY" | jq -r '.message // .' 2>/dev/null | head -c 300)" ;;
  esac
}

REPO_API="/repos/$ORG/$REPO"
repo_web() { printf '%s/%s/%s' "$GITEA_BASE" "$ORG" "$REPO"; }
pr_web() { printf '%s/pulls/%s' "$(repo_web)" "$1"; }

# --- git (scratch clones) --------------------------------------------------------------------

# gitx USER DIR git-args... — runs git in DIR authenticated as USER (token as HTTP header via the
# environment, so it never appears on a command line or in .git/config).
gitx() {
  local user="$1" dir="$2" token
  shift 2
  token="$(gitea_token "$user")"
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader \
    GIT_CONFIG_VALUE_0="Authorization: token $token" git -C "$dir" "$@"
}

# clone_as USER DIR — clones the demo repo and prepares it like a developer's working copy.
clone_as() {
  local user="$1" dir="$2" token
  token="$(gitea_token "$user")"
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader GIT_CONFIG_VALUE_0="Authorization: token $token" \
    git clone -q "$GITEA_BASE/$ORG/$REPO.git" "$dir"
  git -C "$dir" config user.name "$(printf '%s' "$user" | sed 's/./\U&/') Demo"
  git -C "$dir" config user.email "$user@formacion.local"
  # Dependencies are shared with the demo working tree (a symlink): no 'npm ci' per scratch clone.
  if [ -d "$REPO_ROOT/node_modules" ]; then
    ln -s "$REPO_ROOT/node_modules" "$dir/node_modules"
    printf 'node_modules\n' >> "$dir/.git/info/exclude"
  fi
}

# local_checks DIR — what a developer runs before pushing: lint and tests (shows the tail).
local_checks() {
  local dir="$1" log
  log="$(mktemp "$DEMO_RUN_DIR/checks.XXXXXX")"
  if (cd "$dir" && npm run lint && npm test) >"$log" 2>&1; then
    tail -n 14 "$log" | sed 's/^/     /'
    check "npm run lint && npm test: correcto"
  else
    tail -n 40 "$log" >&2
    fail "npm run lint && npm test falló en local (ver arriba)."
  fi
}

# short_sha SHA — first 7 characters.
short_sha() { printf '%.7s' "$1"; }

# branch_sha BRANCH — commit of a branch in Gitea (empty if it does not exist).
branch_sha() {
  gitea admin GET "$REPO_API/branches/$1"
  if [ "$G_CODE" = 200 ]; then printf '%s' "$G_BODY" | jq -r '.commit.id'; fi
}

# branch_tree BRANCH — tree hash of the tip of a branch (to compare contents, not history).
branch_tree() {
  local sha
  sha="$(branch_sha "$1")"
  [ -n "$sha" ] || return 0
  gitea admin GET "$REPO_API/git/commits/$sha"
  printf '%s' "$G_BODY" | jq -r '.commit.tree.sha // .tree.sha // empty'
}

# --- Pull requests --------------------------------------------------------------------------------

# pr_body_from FILE — PR body: the repository template, as a person would fill it in.
pr_template_body() {
  local dir="$1" summary="$2" test_steps="$3" file="$1/.github/pull_request_template.md"
  if [ -f "$file" ]; then
    # Fills the sections of the template and ticks what applies.
    sed -e "s|^<!-- Qué cambia y por qué.*-->|$summary|" \
        -e "s|^<!-- Pasos para comprobar.*-->|$test_steps|" \
        -e 's/^- \[ \] `feat`/- [x] `feat`/' \
        -e 's/^- \[ \] He añadido o actualizado tests/- [x] He añadido o actualizado tests/' \
        -e 's/^- \[ \] `npm run lint` y `npm test` pasan en local/- [x] `npm run lint` y `npm test` pasan en local/' \
        -e 's/^- \[ \] El título del PR/- [x] El título del PR/' "$file"
  else
    printf '## Descripción\n\n%s\n\n## Cómo probarlo\n\n%s\n' "$summary" "$test_steps"
  fi
}

# pr_create USER BASE HEAD TITLE BODY — opens a PR; sets PR_NUM.
pr_create() {
  local user="$1" base="$2" head="$3" title="$4" body="$5"
  gitea_ok "$user" POST "$REPO_API/pulls" "$(jq -nc --arg b "$base" --arg h "$head" --arg t "$title" --arg d "$body" \
    '{base: $b, head: $h, title: $t, body: $d}')"
  PR_NUM="$(printf '%s' "$G_BODY" | jq -r '.number')"
}

# pr_close USER N — closes a PR without merging.
pr_close() { gitea_ok "$1" PATCH "$REPO_API/pulls/$2" '{"state":"closed"}'; }

# pr_approve USER N [text] — submits an approving review as USER.
pr_approve() {
  gitea_ok "$1" POST "$REPO_API/pulls/$2/reviews" "$(jq -nc --arg b "${3:-Aprobado}" '{event: "APPROVED", body: $b}')"
}

# pr_merge USER N STYLE TITLE [delete-branch] — merges; STYLE is merge (the only style the repository allows). Sets G_CODE.
pr_merge() {
  local user="$1" n="$2" style="$3" title="$4" del="${5:-false}"
  gitea "$user" POST "$REPO_API/pulls/$n/merge" "$(jq -nc --arg s "$style" --arg t "$title" --argjson d "$del" \
    '{Do: $s, MergeTitleField: $t, delete_branch_after_merge: $d}')"
}

# pr_state N — open, closed or merged.
pr_state() {
  gitea admin GET "$REPO_API/pulls/$1"
  printf '%s' "$G_BODY" | jq -r 'if .merged then "merged" else .state end'
}

# pr_head_sha N — commit at the tip of the PR branch.
pr_head_sha() {
  gitea admin GET "$REPO_API/pulls/$1"
  printf '%s' "$G_BODY" | jq -r '.head.sha'
}

# pr_context N — status context that Jenkins publishes for PR N and the protection of its target
# branch requires: "<job>/pipeline/pr-<target branch>" (see infra/bootstrap-gitea.sh).
pr_context() {
  gitea admin GET "$REPO_API/pulls/$1"
  printf '%s/pipeline/pr-%s' "$JOB_NAME" "$(printf '%s' "$G_BODY" | jq -r '.base.ref')"
}

# commit_status SHA CONTEXT — state (success, failure, error, pending) of one context, or "none".
commit_status() {
  gitea admin GET "$REPO_API/commits/$1/statuses?limit=50"
  printf '%s' "$G_BODY" | jq -r --arg c "$2" '[.[] | select(.context == $c)] | (sort_by(.created_at) | last | .status) // "none"'
}

# review_summary N — "approved_by" list of non-dismissed approvals.
approvers_of() {
  gitea admin GET "$REPO_API/pulls/$1/reviews"
  printf '%s' "$G_BODY" | jq -r '[.[] | select(.state == "APPROVED" and (.dismissed | not)) | .user.login] | unique | join(",")'
}

# --- Jenkins -----------------------------------------------------------------------------------

jenkins_auth() { printf '%s:%s' "$(env_get JENKINS_ADMIN_USER)" "$(env_get JENKINS_ADMIN_PASSWORD)"; }

# jenkins_get PATH — GET with admin credentials (PATH relative to the Jenkins root).
jenkins_get() { curl -sS --max-time 30 -u "$(jenkins_auth)" "$JENKINS_BASE/$1"; }

# jenkins_post PATH [curl args] — POST with CSRF crumb (session cookie kept in the run dir).
jenkins_post() {
  local path="$1" crumb
  shift
  crumb="$(curl -sS --max-time 30 -c "$JENKINS_JAR" -u "$(jenkins_auth)" "$JENKINS_BASE/crumbIssuer/api/json" \
    | jq -r '.crumbRequestField + ":" + .crumb')"
  curl -sS --max-time 60 -o /dev/null -w '%{http_code}' -b "$JENKINS_JAR" -u "$(jenkins_auth)" -H "$crumb" -X POST "$@" "$JENKINS_BASE/$path"
}

# last_build JOBPATH — number of the last build (0 if none or the job does not exist yet).
last_build() {
  jenkins_get "$1/api/json?tree=lastBuild%5Bnumber%5D" 2>/dev/null | jq -r '.lastBuild.number // 0' 2>/dev/null || printf '0'
}

# build_field JOBPATH N FIELD — a field (jq expression) of build N, from api/json.
build_info() { jenkins_get "$1/$2/api/json?tree=number,result,building,url" 2>/dev/null; }

# current_stage JOBPATH N — name of the stage that is running (or paused for input).
current_stage() {
  jenkins_get "$1/$2/wfapi/describe" 2>/dev/null \
    | jq -r '[.stages[]? | select(.status == "IN_PROGRESS" or .status == "PAUSED_PENDING_INPUT")] | last | .name // empty' 2>/dev/null || true
}

# failed_stage JOBPATH N — name of the first stage that did not succeed.
failed_stage() {
  jenkins_get "$1/$2/wfapi/describe" 2>/dev/null \
    | jq -r '[.stages[]? | select(.status == "FAILED" or .status == "ABORTED" or .status == "UNSTABLE")] | first | .name // empty' 2>/dev/null || true
}

# stage_status JOBPATH N STAGE — status of a stage (SUCCESS, FAILED, NOT_EXECUTED...).
stage_status() {
  jenkins_get "$1/$2/wfapi/describe" 2>/dev/null \
    | jq -r --arg s "$3" '[.stages[]? | select(.name == $s)] | first | .status // "NOT_EXECUTED"' 2>/dev/null || true
}

# stage_millis JOBPATH N STAGE — time spent in a stage (stages skipped after a failure take ~20 ms).
stage_millis() {
  jenkins_get "$1/$2/wfapi/describe" 2>/dev/null \
    | jq -r --arg s "$3" '[.stages[]? | select(.name == $s)] | first | .durationMillis // 0' 2>/dev/null || printf '0'
}

# scan_job — asks Jenkins to re-index the repository (what "Scan Repository Now" does).
scan_job() { jenkins_post "$JOB_PATH/build?delay=0" >/dev/null || true; }

# wait_build JOBPATH PREV_NUMBER [APPROVE_INPUT] — waits for a build newer than PREV_NUMBER to start
# and finish. Sets BUILD_NUM and BUILD_RESULT. With APPROVE_INPUT=1 it approves the "Aprobación PRO"
# input when the build pauses there (as admin, through the Jenkins API). The webhook from Gitea
# normally starts the build; if it has not started after a while, the build is requested through the
# API so the demo never stalls.
wait_build() {
  local jobpath="$1" prev="$2" approve="${3:-0}" started=$SECONDS n info stage last_stage=""
  local requested=0 approved=0 job_url
  printf '   Esperando el build de %s' "$jobpath"
  # 1. A newer build appears.
  while :; do
    n="$(last_build "$jobpath")"
    if [ "$n" -gt "$prev" ] 2>/dev/null; then break; fi
    if [ $((SECONDS - started)) -ge 40 ] && [ "$requested" -eq 0 ]; then
      # Webhook did not arrive: rescan, then request the build explicitly.
      printf '\n   (el webhook no ha llegado: se pide el build a Jenkins)\n'
      scan_job
      sleep 5
      jenkins_post "$jobpath/build?delay=0" >/dev/null || true
      requested=1
    fi
    [ $((SECONDS - started)) -lt "$BUILD_START_TIMEOUT" ] || { printf '\n'; fail "Jenkins no ha empezado ningún build de $jobpath en ${BUILD_START_TIMEOUT}s."; }
    printf '.'
    sleep 3
  done
  BUILD_NUM="$n"
  job_url="$JENKINS_BASE/$jobpath/$BUILD_NUM/"
  printf '\n   Build #%s en marcha: %s\n' "$BUILD_NUM" "$job_url"
  # 2. It finishes.
  started=$SECONDS
  while :; do
    info="$(build_info "$jobpath" "$BUILD_NUM")"
    if [ "$(printf '%s' "$info" | jq -r '.building' 2>/dev/null)" = "false" ]; then
      BUILD_RESULT="$(printf '%s' "$info" | jq -r '.result')"
      break
    fi
    stage="$(current_stage "$jobpath" "$BUILD_NUM")"
    if [ -n "$stage" ] && [ "$stage" != "$last_stage" ]; then
      printf '   · etapa: %s\n' "$stage"
      last_stage="$stage"
    fi
    if [ "$approve" = 1 ] && [ "$approved" -eq 0 ] && [ "$stage" = "Aprobación PRO" ]; then
      approve_pending_input "$jobpath" "$BUILD_NUM" && approved=1
    fi
    [ $((SECONDS - started)) -lt "$BUILD_RUN_TIMEOUT" ] || fail "El build $jobpath #$BUILD_NUM no ha terminado en ${BUILD_RUN_TIMEOUT}s."
    sleep 4
  done
  printf '   Build #%s terminado: %s (%ds)\n' "$BUILD_NUM" "$BUILD_RESULT" $((SECONDS - started))
}

# approve_pending_input JOBPATH N — presses "Desplegar" on the pending input of a build.
approve_pending_input() {
  local jobpath="$1" n="$2" input_id code
  input_id="$(jenkins_get "$jobpath/$n/wfapi/pendingInputActions" | jq -r '.[0].id // empty')"
  [ -n "$input_id" ] || return 1
  code="$(jenkins_post "$jobpath/$n/input/$input_id/proceedEmpty")"
  case "$code" in 2??|3??) detail "Aprobación PRO enviada a Jenkins (HTTP $code)"; return 0 ;; *) fail "Jenkins rechazó la aprobación (HTTP $code)." ;; esac
}

# pr_job N — Jenkins job path of a pull request.
pr_job() { printf '%s/job/PR-%s' "$JOB_PATH" "$1"; }

# branch_job BRANCH — Jenkins job path of an environment branch.
branch_job() { printf '%s/job/%s' "$JOB_PATH" "$1"; }

# wait_job_exists JOBPATH — waits for Jenkins to create the job (PR-N appears after the webhook).
wait_job_exists() {
  local jobpath="$1" started=$SECONDS
  until [ "$(curl -s -o /dev/null -w '%{http_code}' -u "$(jenkins_auth)" "$JENKINS_BASE/$jobpath/api/json")" = 200 ]; do
    if [ $((SECONDS - started)) -ge 30 ]; then scan_job; fi
    [ $((SECONDS - started)) -lt 120 ] || fail "Jenkins no ha creado el job $jobpath en 120 s."
    sleep 3
  done
}

# --- SonarQube -----------------------------------------------------------------------------------

sonar_auth() { printf '%s:%s' "$(env_get SONAR_ADMIN_USER)" "$(env_get SONAR_ADMIN_PASSWORD)"; }

# sonar_gate — status of the quality gate of the project's last analysis (OK, ERROR or NONE).
sonar_gate() {
  curl -sS --max-time 30 -u "$(sonar_auth)" "$SONAR_BASE/api/qualitygates/project_status?projectKey=$SONAR_PROJECT" \
    | jq -r '.projectStatus.status // "NONE"'
}

# sonar_gate_failed_conditions — "metric=value" of the conditions that fail.
sonar_gate_failed_conditions() {
  curl -sS --max-time 30 -u "$(sonar_auth)" "$SONAR_BASE/api/qualitygates/project_status?projectKey=$SONAR_PROJECT" \
    | jq -r '[.projectStatus.conditions[]? | select(.status == "ERROR") | "\(.metricKey)=\(.actualValue) (umbral \(.errorThreshold))"] | join(", ")'
}

# --- Deployed environments --------------------------------------------------------------------

# env_version ENV — version.json of a simulated environment (compact JSON, or empty).
env_version() { curl -sS --max-time 10 "$(env_url "$1")/version.json" 2>/dev/null | jq -c . 2>/dev/null || true; }

# wait_env_commit ENV SHA — waits until the environment shows the commit (short or full SHA).
wait_env_commit() {
  local env="$1" sha="$2" started=$SECONDS short info
  short="$(short_sha "$sha")"
  until info="$(env_version "$env")" && [ "$(printf '%s' "$info" | jq -r '.commit // empty')" = "$short" ]; do
    [ $((SECONDS - started)) -lt 90 ] || fail "El entorno $env no muestra el commit $short (version.json: ${info:-vacío})."
    sleep 3
  done
  ENV_VERSION_JSON="$info"
}

# --- Common building blocks (used by several demos) --------------------------------------------

# fresh_branch NAME — removes a leftover remote branch (and its open PRs) from a previous take.
fresh_branch() {
  local name="$1" n
  gitea admin GET "$REPO_API/pulls?state=open&limit=50"
  for n in $(printf '%s' "$G_BODY" | jq -r --arg b "$name" '.[] | select(.head.ref == $b) | .number'); do
    pr_close admin "$n"
  done
  gitea admin DELETE "$REPO_API/branches/$name"
}

# jq-friendly "yes/no" of a test result.
yesno() { if "$@"; then printf 'sí'; else printf 'no'; fi; }
