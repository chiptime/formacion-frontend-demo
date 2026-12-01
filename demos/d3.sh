#!/usr/bin/env bash
# D3 - Recorrido del Jenkinsfile, bloque a bloque. No lanza ningún build: es una visita guiada.
# Qué enseña: la estructura declarativa (pipeline, options, stages) en el orden real del fichero:
# barato primero (lint), calidad antes de desplegar, aprobación solo en pro, tag antes del deploy.
# Imprime cada bloque con sus números de línea (los del fichero de la rama dev) y la URL de Jenkins
# donde se ve el resultado. Comprueba que el Jenkinsfile contiene todas las etapas esperadas.
# Uso: demos/d3.sh      (PAUSE=1 demos/d3.sh para grabar con pausas)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

demo_begin D3 "Recorrido del Jenkinsfile (visita guiada, sin build)"
require_stack

clone="$DEMO_RUN_DIR/dev"
clone_as autor "$clone"
file="$clone/Jenkinsfile"
total="$(wc -l <"$file")"

# print_block FROM TO "title" "what to say" — prints lines FROM..TO with their numbers.
print_block() {
  local from="$1" to="$2"
  step "$3 (líneas $from-$to)"
  detail "$4"
  echo
  awk -v a="$from" -v b="$to" 'NR >= a && NR <= b { printf "   %4d | %s\n", NR, $0 }' "$file"
  pause_here
}

# stage_start NAME — line where stage('NAME') begins (fails if it does not exist).
stage_start() {
  local n
  n="$(grep -n "stage('$1')" "$file" | head -n 1 | cut -d: -f1)"
  [ -n "$n" ] || fail "El Jenkinsfile no tiene la etapa '$1'."
  printf '%s' "$n"
}

look "$JENKINS_BASE/$JOB_PATH/" "El job multibranch: una rama o PR = un pipeline; todos ejecutan este mismo Jenkinsfile"
look "$(repo_web)/src/branch/dev/Jenkinsfile" "El fichero vive en el repositorio, versionado con el código"

names=(Setup "Lint & Test" Build SonarQube "Quality Gate" "Aprobación PRO" "Tag & Release" Deploy)
declare -A starts
for name in "${names[@]}"; do starts[$name]="$(stage_start "$name")"; done
first_stage="${starts[Setup]}"
post_start="$(grep -n '^  post {' "$file" | head -n 1 | cut -d: -f1)"
[ -n "$post_start" ] || fail "El Jenkinsfile no tiene el bloque post."

print_block 1 $((first_stage - 1)) "Cabecera: pipeline, agent y options" \
  "pipeline declarativo; agent any; timeout de 30 min (también acota la espera de la aprobación de PRO); disableConcurrentBuilds; variables CI y HUSKY."

descriptions=(
  "npm ci instala las versiones exactas del lockfile; git fetch --tags trae los tags para version.json y para el chequeo de PRO."
  "Lo más barato primero: ESLint, Prettier y Jest con cobertura. Si falla, no se gasta tiempo en lo demás (D4)."
  "ui5 build genera dist/ y archiveArtifacts lo guarda con huella digital."
  "withSonarQubeEnv('sonar') inyecta URL y token; sonar.projectVersion es el último tag, para que 'New Code = versión anterior' avance con cada release."
  "waitForQualityGate abortPipeline: true dentro de un timeout: SonarQube avisa por webhook y un gate rojo para el pipeline (D5)."
  "when { branch 'pro'; beforeInput true } evalúa la condición antes de pedir la aprobación; input pide 'Desplegar'; después se comprueba que pro es idéntico al último rc."
  "Solo en pre y pro, antes del despliegue: semantic-release calcula la versión y empuja el tag con la credencial de CI (vX.Y.Z-rc.N en pre, vX.Y.Z en pro)."
  "Copia dist/ a /deploy/<rama>, que sirve el nginx de cada entorno, y escribe version.json."
)
for i in "${!names[@]}"; do
  name="${names[$i]}"
  from="${starts[$name]}"
  if [ "$i" -lt $((${#names[@]} - 1)) ]; then to=$((starts[${names[$((i + 1))]}] - 1)); else to=$((post_start - 1)); fi
  print_block "$from" "$to" "Etapa $name" "${descriptions[$i]}"
done
print_block "$post_start" "$total" "Bloque post" "junit publica los resultados de Jest en Jenkins aunque el build falle."

step "Dónde se ve en Jenkins"
look "$JENKINS_BASE/$JOB_PATH/job/dev/" "Stage View de la rama dev: cada columna es una etapa del Jenkinsfile (si aún no hay builds, ejecuta D1)"
look "$JENKINS_BASE/credentials/" "Credenciales: gitea-token (usuario + token de CI) y sonar-token (secret text)"
look "$JENKINS_BASE/manage/configuration-as-code/" "Configuration as Code: todo el Jenkins sale de infra/jenkins/casc.yaml"
check "El Jenkinsfile tiene las ${#names[@]} etapas esperadas, en este orden: ${names[*]}"
demo_ok
