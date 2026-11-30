#!/usr/bin/env bash
# Prepara SonarQube para la demo. Es idempotente: se puede ejecutar cuantas veces haga falta y
# siempre deja el servidor en el mismo estado.
#   1. Sustituye la contraseña por defecto del usuario admin por la de infra/.env.
#   2. Genera un token de análisis y lo guarda como SONAR_TOKEN en infra/.env.
#   3. Crea (o actualiza) el webhook hacia Jenkins: /sonarqube-webhook/.
#   4. Crea el Quality Gate "Formacion - Clean as You Code" y lo deja como predeterminado.
#   5. Define "Código nuevo" (New Code) como "versión anterior".
# Uso: infra/bootstrap-sonar.sh   (SonarQube debe estar arrancado; infra/up.sh ya lo garantiza)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# --- Configuration ---------------------------------------------------------------------

GATE_NAME="Formacion - Clean as You Code"
WEBHOOK_NAME="jenkins"
WEBHOOK_URL="http://jenkins:8080/sonarqube-webhook/"
TOKEN_NAME="formacion-jenkins"

# Conditions over NEW code, exactly as the course recommends: coverage >= 80 %, duplicated
# lines <= 3 %, reliability/security/maintainability rating A, 100 % of hotspots reviewed.
# Each entry is a FAIL condition "<metric> <op> <threshold>": the gate fails when the value is
# LT (lower than) or GT (greater than) the threshold. Ratings: 1 = A.
#
# Verified on the pinned SonarQube version (26.10) through the Web API (see infra/README.md):
#   - /api/metrics/search lists both the classic rating keys below and their
#     "new_software_quality_*_rating" equivalents; the engine treats them as the same condition.
#   - Only the classic keys make SonarQube flag the gate as "Clean as You Code" compliant
#     (with the new_software_quality_* keys the gate works but shows as non-compliant).
#   - "op" only accepts LT/GT.
QG_CONDITIONS=(
  "new_coverage LT 80"
  "new_duplicated_lines_density GT 3"
  "new_reliability_rating GT 1"
  "new_security_rating GT 1"
  "new_security_hotspots_reviewed LT 100"
  "new_maintainability_rating GT 1"
)

# --- Environment -----------------------------------------------------------------------

ensure_env_file
require_jq
require_var SONAR_ADMIN_USER "Edítalo a mano."
require_var SONAR_ADMIN_PASSWORD "Edítalo a mano."
SONAR_ADMIN_USER="$(env_get SONAR_ADMIN_USER)"
SONAR_ADMIN_PASSWORD="$(env_get SONAR_ADMIN_PASSWORD)"
SONAR_BASE_URL="$(sonar_url)"
readonly SONAR_BASE_URL

# --- SonarQube Web API helpers ---------------------------------------------------------

# sonar_api AUTH METHOD PATH [curl args...] — prints the body, fails on HTTP >= 400.
sonar_api() {
  local auth="$1" method="$2" path="$3"
  shift 3
  curl -fsS --max-time 30 -u "$auth" -X "$method" "$SONAR_BASE_URL/api/$path" "$@"
}

# Same, but turns a failure into a clear Spanish message instead of a bare curl error.
sonar_api_or_die() {
  local auth="$1" method="$2" path="$3"
  shift 3
  sonar_api "$auth" "$method" "$path" "$@" || die "SonarQube rechazó la llamada API: $method api/$path"
}

auth_valid() {
  curl -fsS --max-time 15 -u "$1" "$SONAR_BASE_URL/api/authentication/validate" 2>/dev/null | grep -q '"valid":true'
}

ADMIN_AUTH="$SONAR_ADMIN_USER:$SONAR_ADMIN_PASSWORD"
DEFAULT_ADMIN_AUTH="$SONAR_ADMIN_USER:admin"

# --- 0. Wait for SonarQube -------------------------------------------------------------

info "Esperando a SonarQube en $SONAR_BASE_URL ..."
if ! wait_sonar_up 120; then
  die "SonarQube no ha llegado al estado UP en 120 s. Mira los logs: docker logs formacion-sonarqube"
fi

# --- 1. Admin password -----------------------------------------------------------------

if auth_valid "$ADMIN_AUTH"; then
  ok "Contraseña de '$SONAR_ADMIN_USER' en SonarQube: ya es la de infra/.env"
else
  if ! auth_valid "$DEFAULT_ADMIN_AUTH"; then
    die "No se puede entrar en SonarQube ni con la contraseña de infra/.env ni con la de por defecto.
Corrige SONAR_ADMIN_PASSWORD en $ENV_FILE o ejecuta infra/reset.sh para empezar de cero."
  fi
  sonar_api_or_die "$DEFAULT_ADMIN_AUTH" POST "users/change_password" \
    -d "login=$SONAR_ADMIN_USER" -d "previousPassword=admin" -d "password=$SONAR_ADMIN_PASSWORD" >/dev/null
  auth_valid "$ADMIN_AUTH" || die "La contraseña se cambió pero SonarQube no la acepta todavía."
  ok "Contraseña por defecto de '$SONAR_ADMIN_USER' sustituida por la de infra/.env"
fi

# --- 2. Analysis token -----------------------------------------------------------------

existing_token="$(env_get SONAR_TOKEN 2>/dev/null || true)"
if [ -n "$existing_token" ] && auth_valid "${existing_token}:"; then
  ok "SONAR_TOKEN de infra/.env sigue siendo válido"
else
  # A token name is unique per user: revoke a stale token with the same name before creating it.
  if sonar_api "$ADMIN_AUTH" GET "user_tokens/search" | jq -e --arg n "$TOKEN_NAME" '.userTokens[] | select(.name == $n)' >/dev/null; then
    sonar_api_or_die "$ADMIN_AUTH" POST "user_tokens/revoke" -d "name=$TOKEN_NAME" >/dev/null
  fi
  token="$(sonar_api "$ADMIN_AUTH" POST "user_tokens/generate" -d "name=$TOKEN_NAME" -d "type=USER_TOKEN" \
    | jq -r '.token // empty' || true)"
  [ -n "$token" ] || die "SonarQube no devolvió ningún token para '$TOKEN_NAME'."
  env_set SONAR_TOKEN "$token"
  ok "Token de análisis '$TOKEN_NAME' generado y guardado como SONAR_TOKEN en $ENV_FILE"
fi

# --- 3. Webhook to Jenkins -------------------------------------------------------------

webhook_key="$(sonar_api "$ADMIN_AUTH" GET "webhooks/list" | jq -r --arg n "$WEBHOOK_NAME" '.webhooks[] | select(.name == $n) | .key')"
if [ -n "$webhook_key" ]; then
  sonar_api_or_die "$ADMIN_AUTH" POST "webhooks/update" \
    -d "webhook=$webhook_key" -d "name=$WEBHOOK_NAME" --data-urlencode "url=$WEBHOOK_URL" >/dev/null
  ok "Webhook '$WEBHOOK_NAME' ya existía: URL actualizada a $WEBHOOK_URL"
else
  sonar_api_or_die "$ADMIN_AUTH" POST "webhooks/create" \
    -d "name=$WEBHOOK_NAME" --data-urlencode "url=$WEBHOOK_URL" >/dev/null
  ok "Webhook '$WEBHOOK_NAME' creado hacia $WEBHOOK_URL"
fi

# --- 4. Quality Gate -------------------------------------------------------------------

# In this SonarQube version the quality gate endpoints address gates by NAME, conditions are
# created with api/qualitygates/create_condition and "op" only accepts LT/GT (fail conditions).
if sonar_api "$ADMIN_AUTH" GET "qualitygates/list" | jq -e --arg n "$GATE_NAME" '.qualitygates[] | select(.name == $n)' >/dev/null; then
  info "Quality Gate '$GATE_NAME' ya existía"
else
  sonar_api_or_die "$ADMIN_AUTH" POST "qualitygates/create" --data-urlencode "name=$GATE_NAME" >/dev/null
  info "Quality Gate '$GATE_NAME' creado"
fi
# A gate created through the API starts with default conditions; drop whatever it has so it
# ends up with exactly the conditions of this script, run after run.
for condition_id in $(sonar_api "$ADMIN_AUTH" GET "qualitygates/show" --get --data-urlencode "name=$GATE_NAME" | jq -r '.conditions[].id'); do
  sonar_api_or_die "$ADMIN_AUTH" POST "qualitygates/delete_condition" -d "id=$condition_id" >/dev/null
done

for condition in "${QG_CONDITIONS[@]}"; do
  read -r metric op threshold <<<"$condition"
  sonar_api_or_die "$ADMIN_AUTH" POST "qualitygates/create_condition" \
    --data-urlencode "gateName=$GATE_NAME" -d "metric=$metric" -d "op=$op" -d "error=$threshold" >/dev/null
done
sonar_api_or_die "$ADMIN_AUTH" POST "qualitygates/set_as_default" --data-urlencode "name=$GATE_NAME" >/dev/null
ok "Quality Gate '$GATE_NAME' configurado y establecido como predeterminado"

# --- 5. New code = previous version ----------------------------------------------------

# The global definition; any project without its own definition inherits it.
sonar_api_or_die "$ADMIN_AUTH" POST "new_code_periods/set" -d "type=PREVIOUS_VERSION" >/dev/null
nc_type="$(sonar_api "$ADMIN_AUTH" GET "new_code_periods/show" | jq -r '.type // empty')"
[ "$nc_type" = "PREVIOUS_VERSION" ] || die "SonarQube no ha aplicado la definición de código nuevo (tipo actual: '${nc_type:-?}')."
ok "Definición de «Código nuevo»: versión anterior"

# --- Summary ---------------------------------------------------------------------------

echo
info "Condiciones del Quality Gate '$GATE_NAME' (falla si se cumple):"
sonar_api "$ADMIN_AUTH" GET "qualitygates/show" --get --data-urlencode "name=$GATE_NAME" \
  | jq -r '.conditions[] | "  - \(.metric) \(.op) \(.error)"'
echo
ok "SonarQube listo en $SONAR_BASE_URL"
