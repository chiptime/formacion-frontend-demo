#!/usr/bin/env bash
# Deploys a built artifact to a simulated environment (dev, qua, pre or pro).
#
# Usage: scripts/deploy.sh <env> <artifactDir>
#
# The files are copied to ${DEPLOY_ROOT:-/deploy}/<env>, where that
# environment's nginx serves them. A version.json is written next to them so
# the app can show what is deployed.
set -euo pipefail

usage() {
  echo "Usage: $0 <dev|qua|pre|pro> <artifactDir>" >&2
  exit 2
}

[ "$#" -eq 2 ] || usage
ENV_NAME=$1
SRC=$2

case "$ENV_NAME" in
  dev | qua | pre | pro) ;;
  *)
    echo "Unknown environment '$ENV_NAME' (expected dev|qua|pre|pro)" >&2
    exit 2
    ;;
esac

[ -d "$SRC" ] || { echo "Artifact directory not found: $SRC" >&2; exit 1; }
[ -f "$SRC/index.html" ] || { echo "No index.html in $SRC: did the build run?" >&2; exit 1; }

DEPLOY_ROOT=${DEPLOY_ROOT:-/deploy}
TARGET=$DEPLOY_ROOT/$ENV_NAME
REPO_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# Escapes the two characters that would break a JSON string.
json_escape() {
  local s=${1//\\/\\\\}
  printf '%s' "${s//\"/\\\"}"
}

mkdir -p "$TARGET"

# Temporary directories live next to the target (same filesystem), so moving
# files between them is a rename, not a copy.
STAGE=$(mktemp -d "$DEPLOY_ROOT/.stage-$ENV_NAME.XXXXXX")
BACKUP=$(mktemp -d "$DEPLOY_ROOT/.backup-$ENV_NAME.XXXXXX")
trap 'rm -rf "$STAGE" "$BACKUP"' EXIT

# 1. Prepare the new content completely before touching the live one.
cp -a "$SRC"/. "$STAGE"/

VERSION=$(git -C "$REPO_DIR" describe --tags --always 2>/dev/null || echo unknown)
COMMIT=$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)
printf '{"version":"%s","commit":"%s","build":"%s","date":"%s","env":"%s"}\n' \
  "$(json_escape "$VERSION")" \
  "$(json_escape "$COMMIT")" \
  "$(json_escape "${BUILD_NUMBER:-local}")" \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  "$ENV_NAME" > "$STAGE/version.json"

chmod -R a+rX "$STAGE"

# 2. Swap the contents. /deploy/<env> may be a mount point, so the directory
#    itself is kept and only what is inside it is replaced.
shopt -s dotglob nullglob
old_files=("$TARGET"/*)
if [ "${#old_files[@]}" -gt 0 ]; then
  mv -- "${old_files[@]}" "$BACKUP"/
fi

if ! mv -- "$STAGE"/* "$TARGET"/; then
  echo "Swap failed: restoring the previous content of $TARGET" >&2
  mv -f -- "$BACKUP"/* "$TARGET"/ || true
  exit 1
fi

echo "Deployed $SRC to $TARGET ($VERSION, build ${BUILD_NUMBER:-local})"
