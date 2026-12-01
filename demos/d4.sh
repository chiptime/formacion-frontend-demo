#!/usr/bin/env bash
# D4 - Stage View y build en rojo: una PR con un fallo de lint rompe el pipeline en "Lint & Test".
# Qué enseña: el pipeline falla barato y rápido (antes de Build y SonarQube), Stage View marca la
# etapa en rojo, Gitea muestra el check fallido y bloquea el merge aunque el revisor apruebe.
# Al final cierra la PR sin fusionar: dev no cambia.
# Uso: demos/d4.sh      (PAUSE=1 demos/d4.sh para grabar con pausas)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$DEMOS_DIR/flows.sh"

demo_begin D4 "Stage View y build en rojo: la PR con un fallo de lint se para en Lint & Test"
require_stack

branch="feature/127-depurar-pedidos"
title="feat(pedidos): volcar pedidos por consola para depurar"
clone="$DEMO_RUN_DIR/autor-127"

step "El autor sube un cambio sin pasar el lint (un console.log, prohibido en AGENTS.md)"
fresh_branch "$branch"
clone_as autor "$clone"
git -C "$clone" checkout -q -b "$branch" origin/dev
dev_before="$(branch_sha dev)"
cp "$FIXTURES_DIR/d4/debugLog.js.txt" "$clone/webapp/model/debugLog.js"
git -C "$clone" add -A
git -C "$clone" commit -q -m "$title"
gitx autor "$clone" push -q -u origin "$branch" 2> >(grep -v '^remote:' >&2)
detail "Commit: $(git -C "$clone" log -1 --format='%h %s')"
detail "(el hook de pre-commit no está en este clon: es el caso de quien se lo salta; el CI es la red de seguridad)"
look "$(repo_web)/src/branch/$branch/webapp/model/debugLog.js" "La línea con console.log"
pause_here

step "Se abre la PR y Jenkins la construye: falla en Lint & Test"
pr_create autor dev "$branch" "$title" "$(pr_template_body "$clone" \
  "Añade \`debugLog.dump\` para volcar un pedido por consola mientras se depura." \
  "Abrir la consola del navegador y llamar a \`debugLog.dump(pedido)\`.")"
pr="$PR_NUM"
check "PR #$pr abierta"
wait_job_exists "$(pr_job "$pr")"
look "$JENKINS_BASE/$(pr_job "$pr")/" "Stage View: Lint & Test en rojo y el resto de etapas sin ejecutar"
wait_build "$(pr_job "$pr")" 0
[ "$BUILD_RESULT" = "FAILURE" ] || fail "El build terminó en $BUILD_RESULT (esperado FAILURE)."
[ "$(failed_stage "$(pr_job "$pr")" "$BUILD_NUM")" = "Lint & Test" ] || fail "El build no falló en 'Lint & Test' (falló en '$(failed_stage "$(pr_job "$pr")" "$BUILD_NUM")')."
for stage_name in Build SonarQube "Quality Gate"; do
  # Jenkins marks the stages after a failure as skipped: they last a few milliseconds.
  [ "$(stage_millis "$(pr_job "$pr")" "$BUILD_NUM" "$stage_name")" -lt 500 ] || fail "La etapa '$stage_name' se ha ejecutado a pesar del fallo."
done
check "Build #$BUILD_NUM en FAILURE en 'Lint & Test'; Build, SonarQube y Quality Gate sin ejecutar (fallo barato)"
look "$JENKINS_BASE/$(pr_job "$pr")/$BUILD_NUM/console" "La línea de ESLint: no-console en webapp/model/debugLog.js"
detail "Extracto del log de Jenkins:"
jenkins_get "$(pr_job "$pr")/$BUILD_NUM/consoleText" | grep -E "error|problem|no-console" | head -n 4 | sed 's/^\[[^]]*\] /     /'
pause_here

step "Gitea muestra el check en rojo y bloquea el merge, aunque el revisor apruebe"
wait_pr_status "$pr" failure
pr_approve revisor "$pr" "Aprobada para comprobar la regla del check."
expect_merge_blocked autor "$pr" squash
look "$(pr_web "$pr")" "El check de Jenkins en rojo y el merge bloqueado"
pause_here

step "Se cierra la PR sin fusionar: dev no cambia"
pr_close autor "$pr"
gitea admin DELETE "$REPO_API/branches/$branch"
[ "$(pr_state "$pr")" = closed ] || fail "La PR no figura como cerrada."
[ "$(branch_sha dev)" = "$dev_before" ] || fail "dev ha cambiado."
check "PR #$pr cerrada, rama borrada y dev intacto en $(short_sha "$dev_before")"
demo_ok
