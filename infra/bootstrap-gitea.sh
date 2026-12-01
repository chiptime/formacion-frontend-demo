#!/usr/bin/env bash
# Prepara Gitea para la demo. Es idempotente: se puede ejecutar cuantas veces haga falta y, si
# todo está ya en su sitio, no cambia nada.
#   1. Crea el administrador del sitio (admin) con la contraseña de infra/.env.
#   2. Crea los usuarios autor (abre las PR), revisor (las aprueba) y jenkins-ci (la cuenta de
#      Jenkins), y un token de API para cada uno (se guardan en infra/.env, nunca se imprimen).
#   3. Crea la organización formacion con el equipo "equipo" (permiso de escritura) y los tres
#      usuarios dentro. El administrador es propietario de la organización.
#   4. Crea el repositorio formacion/formacion-frontend-demo y lo siembra con el árbol de trabajo
#      de este repositorio en las ramas dev, qua, pre y pro (el mismo commit en las cuatro).
#   5. Ajusta el repositorio: estilos de merge (squash y merge commit), protección de las cuatro
#      ramas (PR obligatoria, 1 aprobación, estado de Jenkins obligatorio), protección de tags v*
#      y webhook hacia Jenkins.
# Uso: infra/bootstrap-gitea.sh   (Gitea debe estar arrancado; infra/up.sh ya lo garantiza)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# --- Configuration ---------------------------------------------------------------------

ORG="$(env_or_default GITEA_ORG formacion)"
REPO="$(env_or_default GITEA_REPO formacion-frontend-demo)"
TEAM="equipo"
BRANCHES=(dev qua pre pro)
WEBHOOK_URL="http://jenkins:8080/gitea-webhook/post"
# Status context that the Jenkins Gitea plugin publishes for the build of a pull request:
# "<job>/pipeline/pr-<target branch>". It is the check that each branch protection requires.
JOB_NAME="formacion-frontend-demo"
# Repository root = parent of infra/. The seed is built from its working tree.
REPO_ROOT="$(cd "$INFRA_DIR/.." && pwd)"
SEED_OVERLAY_DIR="$INFRA_DIR/gitea/seed-overlay"
WORKDIR_ROOT="${DEMO_WORKDIR:-$HOME/.cache/formacion-demo}"

# user:env-key-prefix:email. Passwords are <PREFIX>_PASSWORD, tokens <PREFIX>_TOKEN in infra/.env.
ADMIN_USER="$(env_or_default GITEA_ADMIN_USER admin)"
CI_USER="$(env_or_default GITEA_CI_USER jenkins-ci)"
USERS=(
  "autor:GITEA_AUTOR:autor@formacion.local"
  "revisor:GITEA_REVISOR:revisor@formacion.local"
  "$CI_USER:GITEA_CI:jenkins-ci@formacion.local"
)

# --- Environment -----------------------------------------------------------------------

ensure_env_file
require_jq
require_var GITEA_ADMIN_PASSWORD "Vuelve a generar .env (bórralo y ejecuta otra vez)."
ADMIN_PASSWORD="$(env_get GITEA_ADMIN_PASSWORD)"
GITEA_BASE="$(gitea_url)"
API="$GITEA_BASE/api/v1"
readonly GITEA_BASE API

# --- Gitea API helpers -----------------------------------------------------------------

# api METHOD PATH [JSON] — as admin. Sets API_CODE (HTTP status) and API_BODY; never fails on
# HTTP errors so the caller decides what is acceptable.
api() {
  local method="$1" path="$2" data="${3:-}" out
  local args=(-sS --max-time 60 -w $'\n%{http_code}' -X "$method" -u "$ADMIN_USER:$ADMIN_PASSWORD"
    -H 'Content-Type: application/json')
  [ -z "$data" ] || args+=(-d "$data")
  out="$(curl "${args[@]}" "$API$path")" || die "No se pudo contactar con Gitea en $API$path"
  API_CODE="${out##*$'\n'}"
  API_BODY="${out%$'\n'*}"
}

# api_ok METHOD PATH [JSON] — like api, but dies unless the status is 2xx.
api_ok() {
  api "$@"
  case "$API_CODE" in
    2??) ;;
    *) die "Gitea rechazó $1 /api/v1$2 (HTTP $API_CODE): $(printf '%s' "$API_BODY" | jq -r '.message // .' 2>/dev/null | head -c 300)" ;;
  esac
}

# user_auth_ok USER PASSWORD — success when the credentials are accepted.
user_auth_ok() {
  [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 -u "$1:$2" "$API/user")" = "200" ]
}

# token_ok TOKEN — success when the API token is accepted.
token_ok() {
  [ -n "$1" ] && [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 -H "Authorization: token $1" "$API/user")" = "200" ]
}

# --- 0. Wait for Gitea -----------------------------------------------------------------

info "Esperando a Gitea en $GITEA_BASE ..."
wait_gitea_up 120 || die "Gitea no responde en 120 s. Mira los logs: docker logs formacion-gitea"

# --- 1. Site administrator -------------------------------------------------------------

if user_auth_ok "$ADMIN_USER" "$ADMIN_PASSWORD"; then
  ok "Administrador '$ADMIN_USER' de Gitea: ya existe con la contraseña de infra/.env"
else
  # Created through the CLI (inside the container) because the API needs an administrator.
  if docker exec formacion-gitea gitea admin user create --admin --username "$ADMIN_USER" \
      --password "$ADMIN_PASSWORD" --email "$ADMIN_USER@formacion.local" \
      --must-change-password=false >/dev/null 2>&1; then
    ok "Administrador '$ADMIN_USER' creado"
  else
    docker exec formacion-gitea gitea admin user change-password --username "$ADMIN_USER" \
      --password "$ADMIN_PASSWORD" --must-change-password=false >/dev/null 2>&1 \
      || die "No se pudo crear ni actualizar el administrador '$ADMIN_USER' de Gitea."
    ok "Contraseña del administrador '$ADMIN_USER' sustituida por la de infra/.env"
  fi
  user_auth_ok "$ADMIN_USER" "$ADMIN_PASSWORD" || die "Gitea no acepta las credenciales del administrador."
fi

# ensure_token USER PASSWORD ENV_KEY SCOPES — generates an API token for USER unless the one in
# infra/.env is still valid. The token value is written to infra/.env and never printed.
ensure_token() {
  local user="$1" password="$2" key="$3" scopes="$4" existing token
  existing="$(env_get "$key" 2>/dev/null || true)"
  if token_ok "$existing"; then
    ok "$key de infra/.env sigue siendo válido"
    return 0
  fi
  # A token name is unique per user: drop a stale one with the same name before creating it.
  curl -s -o /dev/null --max-time 15 -X DELETE -u "$user:$password" "$API/users/$user/tokens/formacion-demo" || true
  token="$(curl -fsS --max-time 30 -X POST -u "$user:$password" -H 'Content-Type: application/json' \
    -d "{\"name\":\"formacion-demo\",\"scopes\":$scopes}" "$API/users/$user/tokens" | jq -r '.sha1 // empty')" \
    || die "Gitea no pudo generar el token de '$user'."
  [ -n "$token" ] || die "Gitea no devolvió ningún token para '$user'."
  env_set "$key" "$token"
  ok "Token de '$user' generado y guardado como $key en $ENV_FILE"
}

ensure_token "$ADMIN_USER" "$ADMIN_PASSWORD" GITEA_ADMIN_TOKEN '["all"]'

# --- 2. Users and tokens ---------------------------------------------------------------

for entry in "${USERS[@]}"; do
  IFS=: read -r user prefix email <<<"$entry"
  require_var "${prefix}_PASSWORD" "Vuelve a generar .env (bórralo y ejecuta otra vez)."
  password="$(env_get "${prefix}_PASSWORD")"
  api GET "/users/$user"
  if [ "$API_CODE" = "200" ]; then
    if user_auth_ok "$user" "$password"; then
      ok "Usuario '$user': ya existe con la contraseña de infra/.env"
    else
      api_ok PATCH "/admin/users/$user" "$(jq -nc --arg p "$password" '{login_name: "", source_id: 0, password: $p, must_change_password: false}')"
      ok "Usuario '$user': contraseña sustituida por la de infra/.env"
    fi
  else
    api_ok POST "/admin/users" "$(jq -nc --arg u "$user" --arg e "$email" --arg p "$password" \
      '{username: $u, email: $e, password: $p, must_change_password: false, visibility: "public"}')"
    ok "Usuario '$user' creado"
  fi
done

ensure_token autor "$(env_get GITEA_AUTOR_PASSWORD)" GITEA_AUTOR_TOKEN \
  '["write:repository","write:issue","read:user","read:organization"]'
ensure_token revisor "$(env_get GITEA_REVISOR_PASSWORD)" GITEA_REVISOR_TOKEN \
  '["write:repository","write:issue","read:user","read:organization"]'
# Jenkins scans the organization, reads the repo, posts commit statuses and pushes tags/releases.
ensure_token "$CI_USER" "$(env_get GITEA_CI_PASSWORD)" GITEA_CI_TOKEN '["all"]'

# --- 3. Organization and team ----------------------------------------------------------

api GET "/orgs/$ORG"
if [ "$API_CODE" = "200" ]; then
  ok "Organización '$ORG': ya existe"
else
  api_ok POST "/orgs" "$(jq -nc --arg o "$ORG" '{username: $o, full_name: "Formación", visibility: "public"}')"
  ok "Organización '$ORG' creada"
fi

team_id="$(curl -fsS --max-time 30 -u "$ADMIN_USER:$ADMIN_PASSWORD" "$API/orgs/$ORG/teams" \
  | jq -r --arg t "$TEAM" '.[] | select(.name == $t) | .id')"
if [ -z "$team_id" ]; then
  api_ok POST "/orgs/$ORG/teams" "$(jq -nc --arg t "$TEAM" '{
    name: $t, description: "Autores, revisores y la cuenta de Jenkins",
    includes_all_repositories: true, permission: "write", can_create_org_repo: false,
    units: ["repo.code", "repo.issues", "repo.pulls", "repo.releases", "repo.wiki"]}')"
  team_id="$(printf '%s' "$API_BODY" | jq -r '.id')"
  ok "Equipo '$TEAM' creado en '$ORG'"
else
  ok "Equipo '$TEAM': ya existe"
fi
for entry in "${USERS[@]}"; do
  IFS=: read -r user _ _ <<<"$entry"
  # Adding an existing member is a no-op, so this stays idempotent.
  api_ok PUT "/teams/$team_id/members/$user"
done
ok "Miembros del equipo '$TEAM': ${USERS[*]%%:*}"

# --- 4. Repository and seed ------------------------------------------------------------

api GET "/repos/$ORG/$REPO"
if [ "$API_CODE" = "200" ]; then
  ok "Repositorio '$ORG/$REPO': ya existe"
else
  api_ok POST "/orgs/$ORG/repos" "$(jq -nc --arg r "$REPO" '{
    name: $r, private: false, auto_init: false, default_branch: "dev",
    description: "Aplicación OpenUI5 de la demo de buenas prácticas frontend"}')"
  ok "Repositorio '$ORG/$REPO' creado"
fi

api GET "/repos/$ORG/$REPO/branches/dev"
if [ "$API_CODE" = "200" ]; then
  ok "El repositorio ya está sembrado (rama dev presente)"
else
  mkdir -p "$WORKDIR_ROOT"
  seed_dir="$(mktemp -d "$WORKDIR_ROOT/seed.XXXXXX")"
  info "Sembrando ramas ${BRANCHES[*]} desde el árbol de trabajo (en $seed_dir) ..."
  # Tracked + modified + untracked files that are not ignored (so infra/.env never goes in).
  (cd "$REPO_ROOT" && git ls-files -z --cached --others --exclude-standard) \
    | while IFS= read -r -d '' file; do if [ -e "$REPO_ROOT/$file" ]; then printf '%s\0' "$file"; fi; done \
    | tar -C "$REPO_ROOT" --null -T - -cf - | tar -C "$seed_dir" -xf -
  # Files that only make sense on the local forge (CODEOWNERS for Gitea, ...).
  if [ -d "$SEED_OVERLAY_DIR" ]; then
    cp -a "$SEED_OVERLAY_DIR"/. "$seed_dir"/
  fi
  # The token goes through the environment (not the command line) as an HTTP header.
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader
  GIT_CONFIG_VALUE_0="Authorization: token $(env_get GITEA_ADMIN_TOKEN)"
  export GIT_CONFIG_VALUE_0
  git -C "$seed_dir" init -q -b dev
  git -C "$seed_dir" add -A
  git -C "$seed_dir" -c user.name="Formación Demo" -c user.email="demo@formacion.local" \
    commit -q -m "chore: sembrar el repositorio de la demo"
  git -C "$seed_dir" remote add origin "$GITEA_BASE/$ORG/$REPO.git"
  for branch in "${BRANCHES[@]}"; do
    # The "remote:" lines only advertise the URL to open a pull request: noise here.
    git -C "$seed_dir" push -q origin "HEAD:refs/heads/$branch" 2> >(grep -v '^remote:' >&2)
  done
  unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
  # The seed is a throwaway copy: Gitea now has the commits.
  rm -rf "$seed_dir"
  ok "Ramas ${BRANCHES[*]} sembradas con el mismo commit"
fi

# --- 5. Repository settings ------------------------------------------------------------

# Merge styles: squash (feature -> dev) and merge commit (promotions); no rebase, no fast-forward.
# No branch is deleted after merging by default: dev, qua and pre must survive their own PR.
api_ok PATCH "/repos/$ORG/$REPO" '{
  "default_branch": "dev", "has_issues": true, "has_pull_requests": true, "has_wiki": false,
  "allow_merge_commits": true, "allow_squash_merge": true, "allow_rebase": false,
  "allow_rebase_explicit": false, "allow_fast_forward_only_merge": false,
  "default_merge_style": "merge", "default_delete_branch_after_merge": false}'
ok "Estilos de merge: squash y merge commit; rama por defecto: dev"

# Branch protection, equivalent to the GitHub ruleset of the course: no direct push (this also
# blocks force-push and deletion), pull request with 1 approval from someone else, stale
# approvals dismissed, and the Jenkins build must be green. It applies to administrators too.
protection_payload="$(jq -nc '{
  enable_push: false, enable_push_whitelist: false, enable_force_push: false,
  enable_merge_whitelist: false, enable_status_check: true,
  required_approvals: 1, enable_approvals_whitelist: false, block_on_rejected_reviews: true,
  block_on_official_review_requests: true, block_on_outdated_branch: false,
  dismiss_stale_approvals: true, require_signed_commits: false, block_admin_merge_override: true}')"
for branch in "${BRANCHES[@]}"; do
  api GET "/repos/$ORG/$REPO/branch_protections/$branch"
  body="$(jq -c --arg b "$branch" --arg ctx "$JOB_NAME/pipeline/pr-$branch" \
    '. + {branch_name: $b, rule_name: $b, status_check_contexts: [$ctx]}' <<<"$protection_payload")"
  if [ "$API_CODE" = "200" ]; then
    api_ok PATCH "/repos/$ORG/$REPO/branch_protections/$branch" "$body"
  else
    api_ok POST "/repos/$ORG/$REPO/branch_protections" "$body"
  fi
done
ok "Protección de ramas ${BRANCHES[*]}: PR obligatoria, 1 aprobación, estado de Jenkins ($JOB_NAME/pipeline/pr-<rama>)"

# Tag protection: only the CI account and the administrator can create v* tags.
tag_protection="$(jq -nc --arg ci "$CI_USER" --arg admin "$ADMIN_USER" \
  '{name_pattern: "v*", whitelist_usernames: [$ci, $admin], whitelist_teams: []}')"
tag_protection_id="$(curl -fsS --max-time 30 -u "$ADMIN_USER:$ADMIN_PASSWORD" "$API/repos/$ORG/$REPO/tag_protections" \
  | jq -r '.[] | select(.name_pattern == "v*") | .id')"
if [ -n "$tag_protection_id" ]; then
  api_ok PATCH "/repos/$ORG/$REPO/tag_protections/$tag_protection_id" "$tag_protection"
else
  api_ok POST "/repos/$ORG/$REPO/tag_protections" "$tag_protection"
fi
ok "Protección de tags v*: solo $CI_USER y $ADMIN_USER"

# Webhook to Jenkins (push and pull request events): builds start without waiting for the scan.
hook_payload="$(jq -nc --arg url "$WEBHOOK_URL" '{
  type: "gitea", active: true, branch_filter: "*",
  events: ["push", "pull_request", "pull_request_sync", "create", "delete"],
  config: {url: $url, content_type: "json"}}')"
hook_id="$(curl -fsS --max-time 30 -u "$ADMIN_USER:$ADMIN_PASSWORD" "$API/repos/$ORG/$REPO/hooks" \
  | jq -r --arg u "$WEBHOOK_URL" '.[] | select(.config.url == $u) | .id' | head -n 1)"
if [ -n "$hook_id" ]; then
  api_ok PATCH "/repos/$ORG/$REPO/hooks/$hook_id" "$hook_payload"
else
  api_ok POST "/repos/$ORG/$REPO/hooks" "$hook_payload"
fi
ok "Webhook hacia Jenkins: $WEBHOOK_URL"

# --- Summary ---------------------------------------------------------------------------

echo
ok "Gitea listo en $GITEA_BASE (repositorio: $GITEA_BASE/$ORG/$REPO)"
echo "  Usuarios: $ADMIN_USER (administrador), autor, revisor, $CI_USER (contraseñas y tokens: $ENV_FILE)"
