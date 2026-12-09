#!/usr/bin/env bash
# Reusable flows shared by several demos. Sourced after lib.sh; never run on its own.
#   flow_feature_to_dev   feature/* -> dev (D1; also the preparation of D2 when dev has no changes)
#   flow_promote          one promotion PR between environment branches (D2, D8)
#   ensure_dev_ahead      D2 precondition: dev has content that qua does not
#   ensure_pre_released   D8 precondition: pre carries the same tree as pro plus an rc tag

# A pull request is only merged when Jenkins reports success AND the reviewer approved it. This
# prints that gate: who approved, which status Jenkins published and what Gitea says.
show_pr_gate() {
  local n="$1" sha ctx status approvers
  sha="$(pr_head_sha "$n")"
  ctx="$(pr_context "$n")"
  status="$(commit_status "$sha" "$ctx")"
  approvers="$(approvers_of "$n")"
  detail "PR #$n · estado de Jenkins ($ctx): $status · aprobada por: ${approvers:-nadie}"
}

# expect_merge_blocked USER N STYLE — the merge must be refused (not enough approvals or failed check).
expect_merge_blocked() {
  local user="$1" n="$2" style="$3"
  pr_merge "$user" "$n" "$style" "intento de merge bloqueado"
  case "$G_CODE" in
    405|409|422) check "Gitea bloquea el merge de la PR #$n (HTTP $G_CODE): $(printf '%s' "$G_BODY" | jq -r '.message // empty' | head -c 120)" ;;
    2??) fail "Gitea ha permitido el merge de la PR #$n cuando debía estar bloqueado." ;;
    *) fail "Respuesta inesperada de Gitea al intentar el merge (HTTP $G_CODE): $G_BODY" ;;
  esac
}

# expect_self_approval_refused N — the author cannot approve their own PR.
expect_self_approval_refused() {
  local n="$1"
  gitea autor POST "$REPO_API/pulls/$n/reviews" '{"event":"APPROVED","body":"Me apruebo yo mismo"}'
  case "$G_CODE" in
    4??) check "El autor no puede aprobar su propia PR (HTTP $G_CODE): $(printf '%s' "$G_BODY" | jq -r '.message // empty' | head -c 100)" ;;
    *) fail "Gitea ha dejado al autor aprobar su propia PR (HTTP $G_CODE)." ;;
  esac
}

# flow_feature_to_dev — D1 in full. Sets FEATURE_BRANCH, FEATURE_PR, DEV_SHA_AFTER.
flow_feature_to_dev() {
  local id=125 slug=filtro-estado title="feat(pedidos): añadir filtro por estado abierto"
  FEATURE_BRANCH="feature/$id-$slug"
  local clone="$DEMO_RUN_DIR/autor-$id" dev_before dev_build_before pr_build_before

  step "El autor crea la rama $FEATURE_BRANCH desde dev"
  look "$(repo_web)/branches" "Las cuatro ramas de entorno (dev, qua, pre, pro) y la rama por defecto: dev"
  pause_here
  fresh_branch "$FEATURE_BRANCH"
  clone_as autor "$clone"
  git -C "$clone" checkout -q -b "$FEATURE_BRANCH" origin/dev
  dev_before="$(branch_sha dev)"
  detail "dev está en $(short_sha "$dev_before"); la rama sale de ahí"

  step "Cambio pequeño con su test, comprobado en local y commit convencional"
  (cd "$clone" && patch -s -p1 <"$FIXTURES_DIR/d1-filtro-estado.patch") || fail "No se pudo aplicar el cambio de ejemplo (¿cambió formatter.js?)."
  detail "Añade formatter.isOpenStatus(code) + su test en test/formatter.test.js"
  local_checks "$clone"
  git -C "$clone" add -A
  git -C "$clone" commit -q -m "$title" -m "Nuevo formatter.isOpenStatus para el filtro por estado de la lista de pedidos."
  detail "Commit: $(git -C "$clone" log -1 --format='%h %s')"
  gitx autor "$clone" push -q -u origin "$FEATURE_BRANCH" 2> >(grep -v '^remote:' >&2)
  look "$(repo_web)/src/branch/$FEATURE_BRANCH" "La rama nueva con su commit"
  pause_here

  step "El autor abre la Pull Request hacia dev (con la plantilla del repositorio)"
  pr_build_before=0
  pr_create autor dev "$FEATURE_BRANCH" "$title" "$(pr_template_body "$clone" \
    "Añade \`formatter.isOpenStatus\` para el filtro por estado de la lista de pedidos." \
    "Ejecutar \`npm test\`: los casos de \`formatter.isOpenStatus\` cubren N, P, S, D, C y valores desconocidos.")"
  FEATURE_PR="$PR_NUM"
  check "PR #$FEATURE_PR abierta: $title"
  look "$(pr_web "$FEATURE_PR")" "Título, descripción con la plantilla (qué cambia, cómo probarlo, checklist) y revisor sugerido por CODEOWNERS"
  pause_here

  step "Jenkins construye la PR: lint, tests, build, SonarQube y Quality Gate"
  wait_job_exists "$(pr_job "$FEATURE_PR")"
  look "$JENKINS_BASE/$(pr_job "$FEATURE_PR")/" "Stage View: Setup → Lint & Test → Build → SonarQube → Quality Gate (las etapas de entorno no se ejecutan en una PR)"
  wait_build "$(pr_job "$FEATURE_PR")" "$pr_build_before"
  [ "$BUILD_RESULT" = "SUCCESS" ] || fail "El build de la PR terminó en $BUILD_RESULT (esperado SUCCESS)."
  [ "$(stage_status "$(pr_job "$FEATURE_PR")" "$BUILD_NUM" "Quality Gate")" = "SUCCESS" ] || fail "La etapa Quality Gate no pasó."
  check "Jenkins: build #$BUILD_NUM en verde"
  [ "$(sonar_gate)" = "OK" ] || fail "SonarQube no da el Quality Gate en OK ($(sonar_gate))."
  check "SonarQube: Quality Gate OK"
  look "$SONAR_BASE/dashboard?id=$SONAR_PROJECT" "Quality Gate: Passed; cobertura del código nuevo por encima del 80 %"
  wait_pr_status "$FEATURE_PR" success
  look "$(pr_web "$FEATURE_PR")" "El check de Jenkins en verde junto a la PR"
  pause_here

  step "Reglas de la rama: el autor no puede aprobarse y sin aprobación no hay merge"
  expect_self_approval_refused "$FEATURE_PR"
  expect_merge_blocked autor "$FEATURE_PR" merge
  look "$(pr_web "$FEATURE_PR")" "El botón de merge desactivado: falta 1 aprobación"
  pause_here

  step "El revisor aprueba la PR"
  pr_approve revisor "$FEATURE_PR" "Cambio claro y con tests. Aprobado."
  [ "$(approvers_of "$FEATURE_PR")" = "revisor" ] || fail "La aprobación del revisor no consta en la PR."
  check "Aprobada por: revisor"
  show_pr_gate "$FEATURE_PR"
  look "$(pr_web "$FEATURE_PR")" "La revisión aprobada de revisor y el merge ya disponible"
  pause_here

  step "Merge commit y borrado de la rama (los commits de la feature llegan a dev tal cual)"
  dev_build_before="$(last_build "$(branch_job dev)")"
  pr_merge autor "$FEATURE_PR" merge "Merge PR #$FEATURE_PR desde $FEATURE_BRANCH" true
  case "$G_CODE" in 2??) ;; *) fail "El merge falló (HTTP $G_CODE): $G_BODY" ;; esac
  [ "$(pr_state "$FEATURE_PR")" = "merged" ] || fail "La PR no figura como fusionada."
  DEV_SHA_AFTER="$(branch_sha dev)"
  [ "$DEV_SHA_AFTER" != "$dev_before" ] || fail "dev no ha avanzado tras el merge."
  gitea admin GET "$REPO_API/git/commits/$DEV_SHA_AFTER"
  [ "$(printf '%s' "$G_BODY" | jq '.parents | length')" = 2 ] || fail "El commit de dev no tiene dos padres: no ha sido un merge commit."
  [ -z "$(branch_sha "$FEATURE_BRANCH")" ] || fail "La rama $FEATURE_BRANCH no se ha borrado."
  check "dev avanza a $(short_sha "$DEV_SHA_AFTER") con un merge commit y la rama $FEATURE_BRANCH se ha borrado"
  look "$(repo_web)/commits/branch/dev" "En dev: el commit convencional de la feature y el merge commit de la PR"
  pause_here

  step "El build de dev se despliega en DEV"
  wait_build "$(branch_job dev)" "$dev_build_before"
  [ "$BUILD_RESULT" = "SUCCESS" ] || fail "El build de dev terminó en $BUILD_RESULT."
  wait_env_commit dev "$DEV_SHA_AFTER"
  check "DEV muestra $(printf '%s' "$ENV_VERSION_JSON")"
  look "$(env_url dev)" "El banner de versión de DEV con el commit nuevo"
  look "$JENKINS_BASE/$(branch_job dev)/" "Stage View de la rama dev, con Deploy al final"
}

# wait_pr_status N STATE — waits until Jenkins has published STATE for the PR head commit in Gitea.
wait_pr_status() {
  local n="$1" want="$2" sha ctx started=$SECONDS got
  sha="$(pr_head_sha "$n")"
  ctx="$(pr_context "$n")"
  until got="$(commit_status "$sha" "$ctx")" && [ "$got" = "$want" ]; do
    [ $((SECONDS - started)) -lt 60 ] || fail "Gitea no muestra el estado '$want' de Jenkins ($ctx) en la PR #$n (último: $got)."
    sleep 2
  done
  check "Gitea muestra el check de Jenkins: $want"
}

# ensure_dev_ahead — D2 precondition: dev has content that qua does not.
ensure_dev_ahead() {
  if [ "$(branch_tree dev)" = "$(branch_tree qua)" ]; then
    info "Preparación: dev no tiene cambios nuevos respecto a qua: se hace antes una feature a dev (D1)"
    flow_feature_to_dev
    step "Preparación terminada: dev tiene un cambio por promocionar"
  fi
}

# flow_promote FROM TO — PR FROM -> TO approved by revisor and merged with a merge commit.
# Sets PROMOTION_PR, PROMOTED_SHA.
flow_promote() {
  local from="$1" to="$2" title="chore(promocion): $1 → $2" body build_before to_before
  body="Promoción en bloque de $from a $to (merge commit: se conserva el historial y el commit validado)."

  step "El autor abre la PR de promoción $from → $to"
  pr_create autor "$to" "$from" "$title" "$body"
  PROMOTION_PR="$PR_NUM"
  check "PR #$PROMOTION_PR abierta: $title"
  look "$(pr_web "$PROMOTION_PR")/files" "Files changed: lo que se promociona de $from a $to"
  pause_here

  step "Jenkins construye la PR de promoción"
  wait_job_exists "$(pr_job "$PROMOTION_PR")"
  wait_build "$(pr_job "$PROMOTION_PR")" 0
  [ "$BUILD_RESULT" = "SUCCESS" ] || fail "El build de la PR #$PROMOTION_PR terminó en $BUILD_RESULT."
  wait_pr_status "$PROMOTION_PR" success
  look "$(pr_web "$PROMOTION_PR")" "El check de Jenkins en verde"
  pause_here

  step "El revisor aprueba la promoción y se hace merge commit"
  expect_merge_blocked autor "$PROMOTION_PR" merge
  pr_approve revisor "$PROMOTION_PR" "Promoción revisada: mismo contenido que $from. Aprobado."
  [ "$(approvers_of "$PROMOTION_PR")" = "revisor" ] || fail "La aprobación del revisor no consta en la PR."
  check "Aprobada por: revisor"
  to_before="$(branch_sha "$to")"
  build_before="$(last_build "$(branch_job "$to")")"
  pr_merge autor "$PROMOTION_PR" merge "$title (#$PROMOTION_PR)" false
  case "$G_CODE" in 2??) ;; *) fail "El merge falló (HTTP $G_CODE): $G_BODY" ;; esac
  PROMOTED_SHA="$(branch_sha "$to")"
  [ "$PROMOTED_SHA" != "$to_before" ] || fail "$to no ha avanzado tras el merge."
  gitea admin GET "$REPO_API/git/commits/$PROMOTED_SHA"
  [ "$(printf '%s' "$G_BODY" | jq '.parents | length')" = 2 ] || fail "El commit de $to no es un merge commit."
  [ "$(branch_tree "$to")" = "$(branch_tree "$from")" ] || fail "El contenido de $to no coincide con el de $from tras la promoción."
  check "$to avanza a $(short_sha "$PROMOTED_SHA") (merge commit) y su contenido es idéntico al de $from"
  look "$(repo_web)/commits/branch/$to" "El merge commit de la promoción en $to"
  pause_here

  if [ "$to" = pro ]; then
    step "El build de pro espera la aprobación manual de Jenkins y se despliega en PRO"
    look "$JENKINS_BASE/$(branch_job pro)/" "El build parado en la etapa 'Aprobación PRO' (¿Desplegar en PRO?). Aquí el script pulsa 'Desplegar' como administrador de Jenkins"
    wait_build "$(branch_job "$to")" "$build_before" 1
  else
    step "El build de $to se despliega en ${to^^}"
    wait_build "$(branch_job "$to")" "$build_before"
  fi
  [ "$BUILD_RESULT" = "SUCCESS" ] || fail "El build de $to terminó en $BUILD_RESULT."
  wait_env_commit "$to" "$PROMOTED_SHA"
  check "${to^^} muestra $ENV_VERSION_JSON"
  look "$(env_url "$to")" "El banner de ${to^^} con el commit promocionado"
  case "$to" in
    pre) verify_release rc ;;
    pro) verify_release final ;;
  esac
}

# verify_release KIND — after a build of pre (rc) or pro (final): the tag exists in Gitea on the
# deployed commit, a Gitea release was published for it, and the environment shows that version.
verify_release() {
  local kind="$1" re env sha tag tag_sha release_json shown prerelease want_pre
  if [ "$kind" = rc ]; then re='^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$'; env=pre; want_pre=true
  else re='^v[0-9]+\.[0-9]+\.[0-9]+$'; env=pro; want_pre=false; fi
  sha="$(branch_sha "$env")"
  tag="$(latest_tag "$re")"
  [ -n "$tag" ] || fail "semantic-release no ha creado ningún tag $kind en Gitea."
  gitea admin GET "$REPO_API/tags/$tag"
  tag_sha="$(printf '%s' "$G_BODY" | jq -r '.commit.sha // .id // empty')"
  [ "$tag_sha" = "$sha" ] || fail "El tag $tag apunta a ${tag_sha:-?} y no al commit desplegado en $env ($sha)."
  gitea admin GET "$REPO_API/releases/tags/$tag"
  [ "$G_CODE" = 200 ] || fail "No hay release de Gitea para el tag $tag (HTTP $G_CODE)."
  prerelease="$(printf '%s' "$G_BODY" | jq -r '.prerelease')"
  [ "$prerelease" = "$want_pre" ] || fail "La release $tag tiene prerelease=$prerelease (esperado $want_pre)."
  shown="$(printf '%s' "$ENV_VERSION_JSON" | jq -r '.version')"
  [ "$shown" = "$tag" ] || fail "${env^^} muestra la versión '$shown' y debería mostrar $tag."
  RELEASE_TAG="$tag"
  check "Tag $tag sobre $(short_sha "$sha"), release de Gitea publicada (prerelease: $prerelease) y ${env^^} muestra $tag"
  look "$(repo_web)/releases" "La release $tag con sus notas generadas por semantic-release"
  look "$(repo_web)/tags" "El tag $tag apuntando al commit desplegado"
}

# latest_tag PATTERN — newest tag in Gitea that matches the jq regex (empty if none).
latest_tag() {
  gitea admin GET "$REPO_API/tags?limit=50"
  printf '%s' "$G_BODY" | jq -r --arg re "$1" '[.[].name | select(test($re))] | sort | last // empty'
}

# ensure_pre_released — D8 precondition: pre has the content of qua/dev and an rc tag; pro is behind.
ensure_pre_released() {
  if [ -z "$(latest_tag '^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$')" ] || [ "$(branch_tree pre)" != "$(branch_tree dev)" ]; then
    info "Preparación: pre no tiene una versión rc validada: se hace antes la promoción completa (D2)"
    ensure_dev_ahead
    flow_promote dev qua
    flow_promote qua pre
    step "Preparación terminada: pre tiene el tag $(latest_tag '^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$')"
  fi
}
