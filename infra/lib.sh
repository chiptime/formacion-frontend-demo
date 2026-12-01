#!/usr/bin/env bash
# Funciones compartidas por los scripts de infra/. Se carga con "source"; no se ejecuta solo.
# Los mensajes dirigidos a la persona están en español; los comentarios, en inglés.

set -euo pipefail

INFRA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$INFRA_DIR/.env"
ENV_EXAMPLE="$INFRA_DIR/.env.example"
COMPOSE_FILE="$INFRA_DIR/compose.yaml"

# Host ports by default (overridable in infra/.env).
readonly DEFAULT_JENKINS_PORT=8090
readonly DEFAULT_SONAR_PORT=8091
readonly DEFAULT_GITEA_PORT=8096
readonly DEFAULT_ENV_PORTS=(8092 8093 8094 8095)
readonly ENV_NAMES=(dev qua pre pro)

# --- Logging ---------------------------------------------------------------------------

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_INFO=$'\033[1;34m' C_OK=$'\033[1;32m' C_WARN=$'\033[1;33m' C_FAIL=$'\033[1;31m' C_RESET=$'\033[0m'
else
  C_INFO='' C_OK='' C_WARN='' C_FAIL='' C_RESET=''
fi

info() { printf '%s[INFO]%s %s\n' "$C_INFO" "$C_RESET" "$*"; }
ok()   { printf '%s[ OK ]%s %s\n' "$C_OK" "$C_RESET" "$*"; }
warn() { printf '%s[AVISO]%s %s\n' "$C_WARN" "$C_RESET" "$*" >&2; }
die()  { printf '%s[ERROR]%s %s\n' "$C_FAIL" "$C_RESET" "$*" >&2; exit 1; }

# --- Container engine and compose ------------------------------------------------------

# Resolves the compose command line: docker-compose binary, or "docker compose".
compose_cmd_init() {
  if [ -n "${COMPOSE_CMD:-}" ]; then
    read -r -a COMPOSE <<<"$COMPOSE_CMD"
  elif command -v docker-compose >/dev/null 2>&1; then
    COMPOSE=(docker-compose)
  elif docker compose version >/dev/null 2>&1; then
    COMPOSE=(docker compose)
  else
    die "No se encontró docker-compose ni 'docker compose'. Instala Docker Compose v2 o superior."
  fi
}

# Checks that the container engine answers; falls back to the rootless podman socket.
ensure_engine() {
  if [ -z "${DOCKER_HOST:-}" ] && ! docker info >/dev/null 2>&1; then
    local sock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock"
    if [ -S "$sock" ]; then
      export DOCKER_HOST="unix://$sock"
      info "Motor de contenedores: podman (DOCKER_HOST=$DOCKER_HOST)"
    fi
  fi
  docker info >/dev/null 2>&1 || die "El motor de contenedores no responde ('docker info' falla).
  Con podman: systemctl --user start podman.socket
  y si hace falta: export DOCKER_HOST=unix://\$XDG_RUNTIME_DIR/podman/podman.sock
  Más detalles en infra/README.md (Problemas frecuentes)."
}

compose() { "${COMPOSE[@]}" -f "$COMPOSE_FILE" "$@"; }

container_running() { docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null | grep -q true; }

# --- infra/.env ------------------------------------------------------------------------

# Generates a random 24-character password without extra dependencies. It always contains
# upper and lower case letters, a digit and a special character (SonarQube enforces such a
# policy), and only shell-safe characters (no spaces, quotes or $).
random_password() {
  local pool='ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789'
  local out='Aa1-' byte index
  while [ "${#out}" -lt 24 ]; do
    byte=$(od -An -N1 -tu1 /dev/urandom | tr -d ' ')
    index=$((byte % ${#pool}))
    out+="${pool:index:1}"
  done
  # Shuffled so the one-of-each-class prefix is not always in the same position.
  printf '%s\n' "$out" | fold -w1 | shuf | tr -d '\n'
}

# Prints the value of KEY from infra/.env (quotes stripped); fails if it is not defined.
env_get() {
  local key="$1" line
  [ -f "$ENV_FILE" ] || return 1
  line=$(grep -E "^${key}=" "$ENV_FILE" | tail -n 1) || return 1
  line=${line#*=}
  case "$line" in
    \"*\") line=${line#\"}; line=${line%\"} ;;
    \'*\') line=${line#\'}; line=${line%\'} ;;
  esac
  printf '%s\n' "$line"
}

# Sets KEY=VALUE in infra/.env, replacing any previous definition.
env_set() {
  local key="$1" value="$2" escaped
  touch "$ENV_FILE"
  escaped=$(printf '%s' "$value" | sed -e 's/[&|/\\]/\\&/g')
  if grep -qE "^${key}=" "$ENV_FILE"; then
    sed -i -E "s|^${key}=.*$|${key}=${escaped}|" "$ENV_FILE"
  else
    printf '%s=%s\n' "$key" "$value" >> "$ENV_FILE"
  fi
}

# Prints the value of KEY from infra/.env, or DEFAULT when empty/undefined.
env_or_default() {
  local value
  value="$(env_get "$1" 2>/dev/null || true)"
  printf '%s' "${value:-$2}"
}

# Creates infra/.env from .env.example when missing and fills empty admin passwords.
ensure_env_file() {
  if [ ! -f "$ENV_FILE" ]; then
    [ -f "$ENV_EXAMPLE" ] || die "Falta $ENV_EXAMPLE: no se puede crear .env"
    cp "$ENV_EXAMPLE" "$ENV_FILE"
    info "Creado $ENV_FILE a partir de .env.example"
  fi
  chmod 600 "$ENV_FILE"
  local key generated=0
  for key in JENKINS_ADMIN_PASSWORD SONAR_ADMIN_PASSWORD GITEA_ADMIN_PASSWORD \
             GITEA_AUTOR_PASSWORD GITEA_REVISOR_PASSWORD GITEA_CI_PASSWORD; do
    if [ -z "$(env_get "$key" 2>/dev/null || true)" ]; then
      env_set "$key" "$(random_password)"
      generated=1
    fi
  done
  [ "$generated" -eq 0 ] || ok "Contraseñas de administrador generadas en $ENV_FILE (no las pierdas)"
}

require_var() {
  [ -n "$(env_get "$1" 2>/dev/null || true)" ] || die "$ENV_FILE: falta $1. $2"
}

# --- Ports and HTTP --------------------------------------------------------------------

# Returns success when something already listens on 127.0.0.1:PORT.
port_in_use() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

# Fails when a host port needed by a stopped service is taken by another process.
check_ports() {
  local pairs=(
    "sonarqube:SONAR_PORT:$DEFAULT_SONAR_PORT:formacion-sonarqube"
    "jenkins:JENKINS_PORT:$DEFAULT_JENKINS_PORT:formacion-jenkins"
    "gitea:GITEA_PORT:$DEFAULT_GITEA_PORT:formacion-gitea"
    "env-dev:DEV_PORT:${DEFAULT_ENV_PORTS[0]}:formacion-env-dev"
    "env-qua:QUA_PORT:${DEFAULT_ENV_PORTS[1]}:formacion-env-qua"
    "env-pre:PRE_PORT:${DEFAULT_ENV_PORTS[2]}:formacion-env-pre"
    "env-pro:PRO_PORT:${DEFAULT_ENV_PORTS[3]}:formacion-env-pro"
  )
  local pair svc var def cname port conflicts=()
  for pair in "${pairs[@]}"; do
    IFS=: read -r svc var def cname <<<"$pair"
    port="$(env_or_default "$var" "$def")"
    if ! container_running "$cname" && port_in_use "$port"; then
      conflicts+=("$svc: puerto $port ocupado (variable $var)")
    fi
  done
  if [ "${#conflicts[@]}" -gt 0 ]; then
    printf '  - %s\n' "${conflicts[@]}" >&2
    die "Hay puertos del host ocupados por otros programas. Cambia esas variables en $ENV_FILE y vuelve a ejecutar."
  fi
}

jenkins_url() { printf 'http://localhost:%s/' "$(env_or_default JENKINS_PORT "$DEFAULT_JENKINS_PORT")"; }
sonar_url()   { printf 'http://localhost:%s' "$(env_or_default SONAR_PORT "$DEFAULT_SONAR_PORT")"; }
gitea_url()   { printf 'http://localhost:%s' "$(env_or_default GITEA_PORT "$DEFAULT_GITEA_PORT")"; }
# Prints the host URL of one simulated environment (dev, qua, pre or pro).
env_url() {
  local i name
  for i in "${!ENV_NAMES[@]}"; do
    name="${ENV_NAMES[$i]}"
    if [ "$name" = "$1" ]; then
      printf 'http://localhost:%s' "$(env_or_default "${name^^}_PORT" "${DEFAULT_ENV_PORTS[$i]}")"
      return 0
    fi
  done
  return 0
}

# Polls URL until it answers HTTP 200 (or TIMEOUT seconds elapse). Prints a dot per attempt.
# When CONTAINER is given and that container stops, it fails immediately instead of waiting.
wait_http_200() {
  local url="$1" timeout="$2" cname="${3:-}" started=$SECONDS code
  until [ $((SECONDS - started)) -ge "$timeout" ]; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$url" 2>/dev/null || true)
    if [ "$code" = "200" ]; then printf '\n'; return 0; fi
    if [ -n "$cname" ] && ! container_running "$cname"; then printf '\n'; return 2; fi
    printf '.'; sleep 3
  done
  printf '\n'
  return 1
}

# Polls Gitea until /api/healthz answers HTTP 200 (or TIMEOUT seconds elapse).
wait_gitea_up() {
  local timeout="$1" started=$SECONDS code
  until [ $((SECONDS - started)) -ge "$timeout" ]; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$(gitea_url)/api/healthz" 2>/dev/null || true)
    if [ "$code" = "200" ]; then printf '\n'; return 0; fi
    printf '.'; sleep 2
  done
  printf '\n'
  return 1
}

# Polls SonarQube until /api/system/status reports UP.
wait_sonar_up() {
  local timeout="$1" started=$SECONDS status
  until [ $((SECONDS - started)) -ge "$timeout" ]; do
    status=$(curl -s --max-time 5 "$(sonar_url)/api/system/status" 2>/dev/null || true)
    case "$status" in
      *'"status":"UP"'*) printf '\n'; return 0 ;;
      *'"status":"DB_MIGRATION_FAILED"'*|*'"status":"DOWN"'*) printf '\n'; return 1 ;;
    esac
    printf '.'; sleep 3
  done
  printf '\n'
  return 1
}

require_jq() {
  command -v jq >/dev/null 2>&1 || die "Falta 'jq' (se usa para leer las respuestas JSON de SonarQube). Instálalo: sudo pacman -S jq  # o apt install jq"
}
