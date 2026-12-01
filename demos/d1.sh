#!/usr/bin/env bash
# D1 - PR feature -> dev con aprobación del revisor, build de PR en verde, squash y despliegue en DEV.
# Qué enseña: plantilla de PR, checks de Jenkins, protección de rama (1 aprobación, el autor no se
# aprueba), squash and merge y el despliegue automático de dev.
# Uso: demos/d1.sh      (PAUSE=1 demos/d1.sh para grabar con pausas)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$DEMOS_DIR/flows.sh"

demo_begin D1 "PR feature → dev (autor abre, Jenkins valida, revisor aprueba, squash y DEV)"
require_stack
flow_feature_to_dev
demo_ok
