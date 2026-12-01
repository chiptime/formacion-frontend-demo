#!/usr/bin/env bash
# D2 - Promoción dev -> qua -> pre con release candidate.
# Qué enseña: promoción por PR con merge commit (aprobada por el revisor), despliegue automático
# en QUA, y en PRE el tag v<X.Y.Z>-rc.N que genera semantic-release antes del despliegue.
# Si dev no tiene cambios nuevos, primero hace una feature a dev (D1) como preparación.
# Uso: demos/d2.sh      (PAUSE=1 demos/d2.sh para grabar con pausas)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$DEMOS_DIR/flows.sh"

demo_begin D2 "Promoción dev → qua → pre (merge commit, aprobada por el revisor) y tag rc"
require_stack
ensure_dev_ahead
flow_promote dev qua
flow_promote qua pre
step "Resultado: QUA y PRE sirven el mismo contenido que dev; PRE lleva el tag rc"
detail "dev: $(branch_tree dev | cut -c1-7) · qua: $(branch_tree qua | cut -c1-7) · pre: $(branch_tree pre | cut -c1-7) (hash del árbol: iguales)"
[ "$(branch_tree dev)" = "$(branch_tree qua)" ] && [ "$(branch_tree qua)" = "$(branch_tree pre)" ] || fail "dev, qua y pre no tienen el mismo contenido."
check "Mismo contenido en dev, qua y pre; versión de PRE: $RELEASE_TAG"
demo_ok
