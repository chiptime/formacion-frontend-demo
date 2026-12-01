#!/usr/bin/env bash
# Runs the whole demo sequence: reset, then D1, D2, D3, D4, D5, D6 and D8 in order, and prints a
# summary table with the result and the seconds of each one. Exits non-zero if any step fails (the
# remaining demos still run, so the table is complete). D7 (Herdr) is manual: see d7-herdr.md.
# The output of each demo is also saved under ${DEMO_WORKDIR:-$HOME/.cache/formacion-demo}/run-all.*.
# Uso: demos/run-all.sh      (no pausa nunca; para grabar una demo suelta usa PAUSE=1 demos/dN.sh)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

export PAUSE=0
mkdir -p "$WORKDIR_ROOT"
LOG_DIR="$(mktemp -d "$WORKDIR_ROOT/run-all.XXXXXX")"
DEMOS=(d1 d2 d3 d4 d5 d6 d8)
declare -A RESULT SECS
overall=0
total_start=$SECONDS

printf '%s== Registros de esta ejecución: %s%s\n' "$C_STEP" "$LOG_DIR" "$C_RESET"

run_one() {
  local name="$1" started=$SECONDS code
  shift
  set +e
  "$@" 2>&1 | tee "$LOG_DIR/$name.log"
  code=${PIPESTATUS[0]}
  set -e
  SECS[$name]=$((SECONDS - started))
  if [ "$code" -eq 0 ]; then RESULT[$name]=PASS; else RESULT[$name]=FAIL; overall=1; fi
}

# run_one NAME COMMAND... — runs a command, logs it and records its result and seconds.
run_one reset "$DEMOS_DIR/reset.sh" -y
for d in "${DEMOS[@]}"; do
  run_one "$d" "$DEMOS_DIR/$d.sh"
done

echo
printf '%s== Resumen%s\n' "$C_STEP" "$C_RESET"
printf '%-8s %-8s %8s\n' Demo Resultado Segundos
printf '%-8s %-8s %8s\n' ------ --------- --------
for d in reset "${DEMOS[@]}"; do
  printf '%-8s %-8s %8s\n' "${d^^}" "${RESULT[$d]}" "${SECS[$d]}"
done
printf '%-8s %-8s %8s\n' ------ --------- --------
printf '%-8s %-8s %8s\n' TOTAL "$([ "$overall" -eq 0 ] && echo PASS || echo FAIL)" "$((SECONDS - total_start))"
echo "(D7 Herdr es manual: demos/d7-herdr.md)"
exit "$overall"
