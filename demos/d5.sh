#!/usr/bin/env bash
# D5 - Quality Gate en rojo por cobertura: código nuevo sin tests rompe el pipeline en SonarQube.
# Qué enseña: lint y tests locales en verde no bastan; el gate mira la cobertura del código NUEVO
# (< 80 %), el pipeline se aborta en "Quality Gate", Gitea bloquea el merge y, al añadir tests,
# se aprueba de nuevo (los approvals antiguos se descartan al llegar un commit nuevo).
# Al final cierra la PR sin fusionar: dev no cambia.
# Uso: demos/d5.sh      (PAUSE=1 demos/d5.sh para grabar con pausas)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$DEMOS_DIR/flows.sh"

demo_begin D5 "Quality Gate en rojo por cobertura (código nuevo sin tests) y vuelta a verde"
require_stack

branch="feature/126-exportar-pedidos"
title="feat(pedidos): exportar pedidos a CSV"
clone="$DEMO_RUN_DIR/autor-126"

step "El autor añade código nuevo sin tests (exportación a CSV)"
fresh_branch "$branch"
clone_as autor "$clone"
git -C "$clone" checkout -q -b "$branch" origin/dev
dev_before="$(branch_sha dev)"
mkdir -p "$clone/webapp/util"
cp "$FIXTURES_DIR/d5/ordersCsv.js.txt" "$clone/webapp/util/ordersCsv.js"
local_checks "$clone"
detail "En local todo pasa: jest solo mide webapp/model/, así que la carpeta nueva no cuenta ahí."
detail "SonarQube sí la analiza y la cuenta como código nuevo sin cubrir."
git -C "$clone" add -A
git -C "$clone" commit -q -m "$title"
gitx autor "$clone" push -q -u origin "$branch" 2> >(grep -v '^remote:' >&2)
look "$(repo_web)/src/branch/$branch/webapp/util/ordersCsv.js" "Código nuevo: filtro, escape de campos y nombre de fichero, sin ningún test"
pause_here

step "Se abre la PR y Jenkins la construye: lint y tests pasan, el Quality Gate falla"
pr_create autor dev "$branch" "$title" "$(pr_template_body "$clone" \
  "Añade \`ordersCsv\` para exportar la lista de pedidos a CSV." \
  "Llamar a \`ordersCsv.toCsv(pedidos)\` y abrir el resultado en una hoja de cálculo.")"
pr="$PR_NUM"
check "PR #$pr abierta"
wait_job_exists "$(pr_job "$pr")"
look "$JENKINS_BASE/$(pr_job "$pr")/" "Stage View: Lint & Test, Build y SonarQube en verde; Quality Gate en rojo/abortado"
wait_build "$(pr_job "$pr")" 0
red_build="$BUILD_NUM"
case "$BUILD_RESULT" in FAILURE|ABORTED) ;; *) fail "El build terminó en $BUILD_RESULT (esperado FAILURE o ABORTED)." ;; esac
[ "$(failed_stage "$(pr_job "$pr")" "$red_build")" = "Quality Gate" ] || fail "El build no se paró en 'Quality Gate' (se paró en '$(failed_stage "$(pr_job "$pr")" "$red_build")')."
[ "$(stage_status "$(pr_job "$pr")" "$red_build" "Lint & Test")" = "SUCCESS" ] || fail "Lint & Test debía estar en verde."
check "Build #$red_build: $BUILD_RESULT en 'Quality Gate' (Lint & Test y SonarQube en verde)"
look "$JENKINS_BASE/$(pr_job "$pr")/$red_build/console" "La línea de waitForQualityGate: el gate no pasa y la pipeline se aborta"
pause_here

step "SonarQube: gate en rojo por la cobertura del código nuevo"
[ "$(sonar_gate)" = "ERROR" ] || fail "SonarQube debía dar el gate en ERROR y da $(sonar_gate)."
failed="$(sonar_gate_failed_conditions)"
printf '%s' "$failed" | grep -q "new_coverage" || fail "La condición que falla no es new_coverage: $failed"
check "Quality Gate: ERROR · condiciones que fallan: $failed"
look "$SONAR_BASE/dashboard?id=$SONAR_PROJECT" "Quality Gate: Failed; cobertura del código nuevo por debajo del 80 %. Alterna 'New Code' / 'Overall Code'"
look "$SONAR_BASE/code?id=$SONAR_PROJECT" "webapp/util/ordersCsv.js con 0 % de cobertura"
pause_here

step "Gitea: check en rojo y merge bloqueado, aunque el revisor apruebe"
wait_pr_status "$pr" failure
pr_approve revisor "$pr" "Aprobada a falta de tests."
expect_merge_blocked autor "$pr" squash
look "$(pr_web "$pr")" "El check de Jenkins en rojo y el merge bloqueado"
pause_here

step "El autor añade los tests; llega un commit nuevo y la aprobación anterior se descarta"
cp "$FIXTURES_DIR/d5/ordersCsv.test.js.txt" "$clone/test/ordersCsv.test.js"
# The new folder has to count for coverage too.
sed -i 's|collectCoverageFrom: \["webapp/model/\*\*/\*.js"\]|collectCoverageFrom: ["webapp/model/**/*.js", "webapp/util/**/*.js"]|' "$clone/jest.config.js"
grep -q 'webapp/util' "$clone/jest.config.js" || fail "No se pudo ampliar collectCoverageFrom en jest.config.js."
local_checks "$clone"
git -C "$clone" add -A
git -C "$clone" commit -q -m "test(pedidos): cubrir la exportación a CSV" -m "Los tests cubren toCsv y fileName y webapp/util entra en el cálculo de cobertura."
gitx autor "$clone" push -q origin "$branch" 2> >(grep -v '^remote:' >&2)
detail "Commit: $(git -C "$clone" log -1 --format='%h %s')"
wait_build "$(pr_job "$pr")" "$red_build"
[ "$BUILD_RESULT" = "SUCCESS" ] || fail "El build con tests terminó en $BUILD_RESULT (esperado SUCCESS)."
check "Build #$BUILD_NUM en verde"
[ "$(sonar_gate)" = "OK" ] || fail "SonarQube debía dar el gate en OK y da $(sonar_gate)."
check "SonarQube: Quality Gate OK (cobertura del código nuevo por encima del 80 %)"
wait_pr_status "$pr" success
[ -z "$(approvers_of "$pr")" ] || fail "La aprobación anterior no se descartó al llegar el commit nuevo (aprueban: $(approvers_of "$pr"))."
check "La aprobación anterior se descartó al llegar el commit nuevo (dismiss stale approvals)"
look "$SONAR_BASE/dashboard?id=$SONAR_PROJECT" "Quality Gate: Passed"
look "$(pr_web "$pr")" "Check en verde y revisión anterior marcada como obsoleta: hace falta aprobar de nuevo"
pause_here

step "El revisor vuelve a aprobar; la PR se cierra sin fusionar (dev no cambia)"
pr_approve revisor "$pr" "Con tests. Aprobada."
[ "$(approvers_of "$pr")" = "revisor" ] || fail "La nueva aprobación no consta."
check "Aprobada de nuevo por: revisor (el merge quedaría disponible)"
pr_close autor "$pr"
gitea admin DELETE "$REPO_API/branches/$branch"
[ "$(branch_sha dev)" = "$dev_before" ] || fail "dev ha cambiado."
check "PR #$pr cerrada, rama borrada y dev intacto en $(short_sha "$dev_before")"
demo_ok
