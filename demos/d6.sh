#!/usr/bin/env bash
# D6 - AGENTS.md y definición de terminado. No llama a ninguna IA.
# Qué enseña: AGENTS.md es la fuente única de reglas para cualquier asistente (CLAUDE.md y GEMINI.md
# solo lo importan) y la definición de terminado exige mostrar 'npm run lint && npm test'.
# El script muestra los ficheros y ejecuta esa verificación sobre un clon limpio de dev: es la salida
# que el agente debe presentar. La parte en vivo (pedir al agente "Añade un estado nuevo al formatter
# del estado del pedido, con su test") la hace el formador con su propio agente.
# Uso: demos/d6.sh      (PAUSE=1 demos/d6.sh para grabar con pausas)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

demo_begin D6 "AGENTS.md y definición de terminado (sin IA: la parte en vivo la hace el agente del formador)"
require_stack

clone="$DEMO_RUN_DIR/dev"
clone_as autor "$clone"

step "AGENTS.md: la fuente única de reglas para cualquier asistente"
look "$(repo_web)/src/branch/dev/AGENTS.md" "Stack, definición de terminado, convenciones y prohibiciones"
awk '{ printf "   %3d | %s\n", NR, $0 }' "$clone/AGENTS.md"
grep -q '^## Definition of done' "$clone/AGENTS.md" || fail "AGENTS.md no tiene la sección 'Definition of done'."
grep -q 'npm run lint && npm test' "$clone/AGENTS.md" || fail "AGENTS.md no exige 'npm run lint && npm test'."
check "AGENTS.md define el terminado: tests, cobertura ≥ 80 %, JSDoc, lint + test mostrados y commits convencionales"
pause_here

step "CLAUDE.md y GEMINI.md solo apuntan a AGENTS.md"
for f in CLAUDE.md GEMINI.md; do
  printf '   %s: %s\n' "$f" "$(tr -d '\n' <"$clone/$f")"
  grep -q '@AGENTS.md' "$clone/$f" || fail "$f no importa AGENTS.md."
done
check "Un solo sitio que mantener: ambos ficheros importan @AGENTS.md"
pause_here

step "La verificación que el agente debe mostrar: npm run lint && npm test"
look "terminal del agente" "El agente ejecuta este mismo comando y pega la salida: no basta con decir que pasa"
if (cd "$clone" && npm run lint && npm test) >"$DEMO_RUN_DIR/dod.log" 2>&1; then
  sed 's/^/   | /' "$DEMO_RUN_DIR/dod.log"
  check "npm run lint && npm test: correcto (esta es la evidencia que exige la definición de terminado)"
else
  sed 's/^/   | /' "$DEMO_RUN_DIR/dod.log" >&2
  fail "npm run lint && npm test falló sobre dev."
fi
detail "Parte en vivo (no automatizada): pide al agente «Añade un estado nuevo al formatter del estado del pedido, con su test»."
detail "Debe añadir el test, mantener la cobertura, no usar console.log y mostrar la salida de lint y test."
demo_ok
