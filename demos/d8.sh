#!/usr/bin/env bash
# D8 (extra, fuera de la agenda) - Promoción pre -> pro con aprobación manual y release final.
# Qué enseña: la cadena completa. PR pre -> pro aprobada por el revisor, el build de pro se para en
# "Aprobación PRO" (aquí lo aprueba el script como administrador de Jenkins, por la API), se
# comprueba que pro es idéntico al último rc, semantic-release crea el tag final vX.Y.Z y PRO lo
# muestra. Si pre no tiene un rc validado, hace antes la promoción completa (D2).
# Uso: demos/d8.sh      (PAUSE=1 demos/d8.sh para grabar con pausas)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$DEMOS_DIR/flows.sh"

demo_begin D8 "Promoción pre → pro con aprobación manual en Jenkins y release final"
require_stack
ensure_pre_released
rc_tag="$(latest_tag '^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$')"
flow_promote pre pro
step "Comprobaciones de pro: mismo código que el último rc y versión final"
console="$(jenkins_get "$(branch_job pro)/$BUILD_NUM/consoleText")"
printf '%s' "$console" | grep -q "PRO coincide con $rc_tag" || fail "El build de pro no confirma que coincide con $rc_tag."
check "El pipeline confirmó: PRO coincide con $rc_tag"
printf '%s' "$console" | grep -q "Published Gitea release" || fail "El log de pro no muestra la release publicada."
[ "$(branch_tree pro)" = "$(branch_tree pre)" ] || fail "pro y pre no tienen el mismo contenido."
check "pro y pre tienen el mismo contenido; versión desplegada en PRO: $RELEASE_TAG (rc validado: $rc_tag)"
look "$(env_url pro)" "El banner de PRO con la versión final $RELEASE_TAG"
demo_ok
