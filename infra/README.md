# Stack de la demo: Gitea + Jenkins + SonarQube + 4 entornos simulados

Este directorio levanta, con Docker Compose, el stack de CI/CD que se usa en la demo de la
formación. El flujo en vivo usa **Gitea local** como forja git (el repositorio público de GitHub
queda como referencia del código). Todo corre en local; nada de lo que hay aquí contiene secretos (están en `infra/.env`,
que no se sube al repositorio).

## Arquitectura

```
                       host (http://localhost:<puerto>)
   ┌──────────────────────────────────────────────────────────────────────┐
   │  :8090            :8091          :8092   :8093   :8094   :8095  :8096 │
   │  Jenkins          SonarQube       dev     qua     pre     pro   Gitea │
   │  ┌──────────┐     ┌──────────┐   ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐     │
   │  │ JCasC    │     │ H2 (demo)│   │nginx│ │nginx│ │nginx│ │nginx│     │
   │  │ Job DSL  │     │ ES       │   └──┬──┘ └──┬──┘ └──┬──┘ └──┬──┘     │
   │  │ plugins  │     │ Quality  │      │ro    │ro    │ro    │ro       │
   │  │ Node 22  │     │ Gate     │      └──────┴──────┴──────┴────┘     │
   │  │ Java 21  │     └────▲─────┘                 │                     │
   │  └────┬─────┘          │                       │                     │
   │       │ analysis + token                       │                     │
   │       └───────────────►│  webhook ─────────────┼──────────────┐      │
   │  ┌────────────────┐   │  (Quality Gate)        │              │      │
   │  │ vol. deploy    │   └───────────────────────┘│              │      │
   │  │ /deploy/{dev,  │◄────────────────────────────┼──────────────┘      │
   │  │ qua,pre,pro}   │   los nginx sirven /deploy/<env>                  │
   │  └────────────────┘   (escrito por scripts/deploy.sh en el job)       │
   └──────────────────────────────────────────────────────────────────────┘
```

| Servicio | Qué es | Imagen | Puerto |
|---|---|---|---|
| `jenkins` | Controlador de Jenkins 2.541 LTS. Configurado por Configuration as Code (`jenkins/casc.yaml`): usuario admin, credenciales, servidores SonarQube y Gitea y el job multibranch. Corre sobre Java 21 y lleva Node 22 LTS y git: los pipelines se ejecutan en el propio controlador (nodo integrado). | construida desde `jenkins/Dockerfile` | 8090 |
| `gitea` | Forja git local (Gitea 28, imagen *rootless*, SQLite). Aloja el repositorio `formacion/formacion-frontend-demo`, las PR, las revisiones y la protección de ramas. Se configura por variables `GITEA__<sección>__<CLAVE>` en `compose.yaml`; desde dentro de la red de compose es `http://gitea:3000`. | `docker.io/gitea/gitea:28.4.0-rootless` | 8096 |
| `sonarqube` | SonarQube Community Build 26.10 con base de datos H2 embebida. Analiza el código y aplica el Quality Gate. | `docker.io/library/sonarqube:26.10.0.133078-community` | 8091 |
| `env-dev`, `env-qua`, `env-pre`, `env-pro` | Un nginx por entorno. Sirve el build que el pipeline ha copiado en `/deploy/<env>` y, mientras no haya nada, una página de aviso «Sin desplegar todavía en <env>». | `docker.io/library/nginx:alpine` | 8092-8095 |

Volúmenes (se conservan entre arranques; `reset.sh` los borra):

- `formacion-demo_gitea_data`, `formacion-demo_gitea_config`: repositorios, usuarios y PR de Gitea.
- `formacion-demo_sonarqube_data`, `formacion-demo_sonarqube_extensions`, `formacion-demo_sonarqube_logs`: datos de SonarQube.
- `formacion-demo_jenkins_home`: `JENKINS_HOME` (plugins, credenciales, jobs, workspaces, caché de npm).
- `formacion-demo_deploy`: artefactos desplegados, `/deploy/{dev,qua,pre,pro}`.

> **Base de datos H2**: SonarQube la trae embebida y sirve para una demo, pero no es adecuada para
> producción ni para entornos compartidos. En un caso real se configura PostgreSQL (o similar).

## Cómo se usa

Requisitos: Docker (o podman con su socket, ver abajo), Docker Compose v2 y `jq`.

```bash
infra/up.sh       # arranca todo: SonarQube → bootstrap → Gitea → bootstrap → Jenkins → entornos
infra/down.sh     # detiene el stack y conserva los volúmenes
infra/reset.sh    # detiene el stack y BORRA los volúmenes (pide confirmación; -y para omitirla)
```

La primera vez, `up.sh` crea `infra/.env` a partir de `.env.example` y genera contraseñas
aleatorias para Jenkins, SonarQube y los usuarios de Gitea; los tokens de Gitea y SonarQube los
generan los scripts de bootstrap. No hay nada que rellenar a mano con el flujo local. Las
contraseñas y los tokens están en `infra/.env`; no las pierdas.

Si cambias algo en `infra/jenkins/casc.yaml`, basta con `infra/down.sh && infra/up.sh`:
Configuration as Code se aplica en cada arranque. (Si `casc.yaml` tiene un error, Jenkins
**no arranca**: mira `docker logs formacion-jenkins`.)

### Qué hace cada script

- `up.sh`: comprueba el motor de contenedores y los puertos, crea `.env` si falta, arranca
  SonarQube y espera a que esté sano, ejecuta `bootstrap-sonar.sh` si todavía no hay token, y
  luego arranca Jenkins y los cuatro entornos y muestra las URLs.
- `bootstrap-sonar.sh`: prepara SonarQube. Es idempotente (puedes ejecutarlo las veces que
  quieras): cambia la contraseña por defecto de `admin`, genera el token de análisis y lo guarda
  como `SONAR_TOKEN`, crea el webhook hacia Jenkins, crea el Quality Gate
  «Formacion - Clean as You Code» y lo deja como predeterminado, y define «Código nuevo» como
  «versión anterior».
- `bootstrap-gitea.sh`: prepara Gitea (ver «Gitea» más abajo). Idempotente: la segunda ejecución no
  cambia nada.
- `bootstrap-jenkins.sh`: espera al primer escaneo del job y quita la marca que impide que ese
  primer escaneo lance los builds de dev, qua, pre y pro a la vez. Idempotente.
- `down.sh` / `reset.sh`: parar conservando datos / parar y borrar datos.

### Puertos

Los puertos por defecto están en `.env.example` (`JENKINS_PORT`, `SONAR_PORT`, `DEV_PORT`,
`QUA_PORT`, `PRE_PORT`, `PRO_PORT`, `GITEA_PORT`). Si alguno está ocupado en tu máquina, `up.sh` te dice cuál
y basta con cambiar esa variable en `infra/.env`.

## Gitea

`bootstrap-gitea.sh` (lo ejecuta `up.sh`) deja Gitea así:

| Qué | Detalle |
|---|---|
| URL | http://localhost:8096 (dentro de la red de compose: `http://gitea:3000`), puerto `GITEA_PORT` |
| Usuarios | `admin` (administrador del sitio), `autor` (abre las PR y fusiona), `revisor` (las aprueba) y `jenkins-ci` (la cuenta de Jenkins: escanea, publica el estado de los builds y empuja los tags). Contraseñas y tokens de API en `infra/.env` (`GITEA_*_PASSWORD`, `GITEA_*_TOKEN`); los tokens no se imprimen nunca |
| Repositorio | Organización `formacion`, repositorio `formacion/formacion-frontend-demo`, rama por defecto `dev`. Se siembra con el árbol de trabajo de este repositorio (archivos versionados, modificados y no ignorados; nunca `infra/.env`) en `dev`, `qua`, `pre` y `pro`, en el mismo commit |
| Equipo | `formacion/equipo` con permiso de escritura: `autor`, `revisor` y `jenkins-ci` |
| Protección de ramas | `dev`, `qua`, `pre` y `pro`: sin push directo (tampoco force push ni borrado), PR obligatoria, **1 aprobación**, aprobaciones obsoletas descartadas al llegar un commit nuevo, merge bloqueado si hay revisiones que piden cambios, el administrador tampoco puede saltarse la regla y estado de Jenkins obligatorio: `formacion-frontend-demo/pipeline/pr-<rama destino>`. El autor no puede aprobar su propia PR |
| Estilo de merge | Solo merge commit (sin squash, rebase ni fast-forward) |
| CODEOWNERS | `.gitea/CODEOWNERS` (`* @revisor`), que Gitea respeta para pedir la revisión. Viene de `infra/gitea/seed-overlay/`, que se copia sobre la siembra |
| Tags | Protección `v*`: solo `jenkins-ci` y `admin` pueden crearlos |
| Webhook | Hacia `http://jenkins:8080/gitea-webhook/post` con push, PR, creación y borrado de ramas |

Por qué una organización y no un repositorio de `autor`: así `autor` y `revisor` son iguales ante
las reglas (los dos son miembros de un equipo) y ninguno es dueño del repositorio.

### Jenkins ↔ Gitea

- El plugin `gitea` (versión fijada en `plugins.txt`; la última que acepta Jenkins 2.541) aporta el
  *branch source* de Gitea, el receptor de webhooks y la publicación del estado en el commit.
- `jenkins/casc.yaml` registra el servidor Gitea (`http://gitea:3000`, con `http://localhost:8096`
  como alias para casar los webhooks), la credencial `gitea-token` (cuenta `jenkins-ci` + su token)
  y el job multibranch. Con `SCM_PROVIDER=github` en `infra/.env` el job apunta al repositorio
  público de GitHub (credencial `github-token`); por defecto es `gitea`.
- Los webhooks arrancan los builds de PR y de rama al instante; el escaneo cada minuto es la red de
  seguridad. El job no construye las ramas descubiertas en el primer escaneo (para no lanzar cuatro
  builds a la vez, el de pro se quedaría esperando la aprobación): `bootstrap-jenkins.sh` lo
  reactiva después.
- `semantic-release` no puede usar `@semantic-release/github` contra Gitea. `.releaserc.js` elige
  los plugins según `SCM_PROVIDER`: con Gitea usa el analizador de commits, las notas y un plugin
  mínimo propio que publica la release por la API de Gitea (el tag lo empuja `semantic-release`
  por HTTP con la credencial de CI); con GitHub, `@semantic-release/github`. `.releaserc.json` solo
  apunta a `.releaserc.js`. El plugin comunitario `@saithodev/semantic-release-gitea` no se ha
  usado porque está sin mantenimiento desde 2022.

### Historia de la configuración de GitHub

Hasta la versión anterior del stack, Jenkins leía el repositorio público de GitHub: *branch source*
de GitHub con un token personal fine-grained (credencial `github-token`) y escaneo periódico, sin
webhooks. Esa configuración se conserva como `SCM_PROVIDER=github` (ver «Token de GitHub»). El
flujo de las demos usa Gitea porque permite aprobar PR con varios usuarios, webhooks locales y
reiniciar el estado en segundos.

## El Quality Gate de la demo

Condiciones sobre **código nuevo** (el gate falla si se cumple), tal y como recomienda el curso:

| Condición | Umbral |
|---|---|
| Cobertura (`new_coverage`) | < 80 % |
| Líneas duplicadas (`new_duplicated_lines_density`) | > 3 % |
| Reliability rating (`new_reliability_rating`) | > A |
| Security rating (`new_security_rating`) | > A |
| Security hotspots revisados (`new_security_hotspots_reviewed`) | < 100 % |
| Maintainability rating (`new_maintainability_rating`) | > A |

Comprobado contra la versión instalada (SonarQube 26.10) a través de su Web API:

- `GET /api/metrics/search` lista tanto estas claves «clásicas» como sus equivalentes
  `new_software_quality_*_rating`; el motor las trata como la misma condición.
- Solo las claves clásicas hacen que SonarQube marque el gate como conforme con
  «Clean as You Code» (`caycStatus: compliant`); con las otras funciona igual pero aparece como
  `non-compliant`.
- En `api/qualitygates/create_condition` el operador `op` solo admite `LT` y `GT`, y las
  condiciones son de fallo. Un gate recién creado trae condiciones por defecto, por eso el
  script las borra antes de crear las suyas.

## Token de GitHub (solo con `SCM_PROVIDER=github`)

Jenkins lee el repo público y publica tags y releases con un **fine-grained personal access
token** (GitHub → Settings → Developer settings → Personal access tokens → Fine-grained tokens),
limitado **únicamente al repositorio de la demo**, con estos permisos de repositorio:

| Permiso | Acceso | Para qué |
|---|---|---|
| Contents | Read and write | leer ramas y PR; `semantic-release` empuja tags y crea releases |
| Pull requests | Read-only | descubrir los PR |
| Metadata | Read-only | obligatorio para acceder al repo |
| Commit statuses | Read and write | el resultado del pipeline como check de las ramas |
| Checks | Read and write (si aparece) | idem, con la API de checks |

El token y tu usuario de GitHub van en `infra/.env` (`GITHUB_USER`, `GITHUB_TOKEN`). En Jenkins
son la credencial `github-token` (usuario + contraseña): el branch source la usa para escanear y
el pipeline puede inyectarla con `withCredentials` para lo que necesite el token.

Sin token el stack arranca igual (Jenkins arranca y el job `formacion-frontend-demo` existe), pero
el escaneo de ramas falla con `Invalid scan credentials` hasta que lo configurees.

## Para quien escribe el Jenkinsfile

Lo que este stack garantiza dentro del job multibranch `formacion-frontend-demo`:

- `withSonarQubeEnv('sonar')` sin más parámetros: define `SONAR_HOST_URL` (el servidor), el token
  (`SONAR_TOKEN` y `SONAR_AUTH_TOKEN`) y no requiere ninguna instalación del scanner.
- `npx sonar-scanner` funciona tal cual (Node 22 + Java 21; la primera ejecución descarga el
  paquete y se cachea en `JENKINS_HOME`).
- `waitForQualityGate abortPipeline: true` recibe el webhook de SonarQube.
- El despliegue copia el artefacto a `/deploy/<env>` (`dev`, `qua`, `pre` o `pro`); el nginx de
  ese entorno lo sirve y `/version.json` se publica sin caché.
- Credenciales: `gitea-token` (cuenta `jenkins-ci` + token; con `SCM_PROVIDER=github`, `github-token`) y `sonar-token` (secret text). La variable de entorno global `SCM_PROVIDER` indica al `Jenkinsfile` cuál usar al publicar el release.
- Se construyen las ramas `dev`, `qua`, `pre`, `pro` y todos los PR (cabecera `PR-<n>`); el resto
  de ramas solo llega mediante PR. El repo se reescanea cada minuto y los webhooks de Gitea lanzan
  los builds al momento.
- SonarQube Community Build **no analiza ramas ni PR**: no pases `sonar.branch.name`; el Quality
  Gate se exige en el pipeline, no como decoración del PR.

## Problemas frecuentes

**Docker Compose no encuentra el motor.** Con podman, el socket del usuario debe estar activo y
Compose debe apuntar a él:

```bash
systemctl --user start podman.socket
export DOCKER_HOST=unix://$XDG_RUNTIME_DIR/podman/podman.sock
docker info        # debe responder (puede avisar de que emula Docker CLI con podman)
```

**«short-name did not resolve to an alias».** Algunas distribuciones no instalan
`/etc/containers/registries.conf` y podman no resuelve nombres cortos de imagen (`nginx:alpine`).
Por eso todas las imágenes de este stack están cualificadas (`docker.io/...`), incluida la línea
`FROM` del Dockerfile. Mantén ese formato si cambias de imagen.

**Los bind mounts se ven como `root:root` dentro del contenedor.** En podman rootless el usuario
del host aparece como root en el contenedor. Los scripts y plantillas que se montan
(`nginx/`, `jenkins/casc.yaml`) deben ser legibles por todos (modo 644 o 755).

**SonarQube no arranca o se reinicia.** Mira `docker logs formacion-sonarqube`. Causas típicas:

- *Elasticsearch bootstrap checks*: en un contenedor con límites bajos, Elasticsearch se niega a
  arrancar. El stack ya lo evita con `SONAR_ES_BOOTSTRAP_CHECKS_DISABLE=true`, que para una demo
  local es aceptable. El host necesita `vm.max_map_count >= 524288`
  (`sysctl vm.max_map_count`).
- *Memoria*: SonarQube ocupa unos 2 GB (los heaps están reducidos en `compose.yaml`) y Jenkins
  otros 1-2 GB mientras compila. Si el host está justo, libera memoria antes de `up.sh`.
- La primera vez tarda unos 30-60 s en pasar a `UP`; `up.sh` espera hasta 5 minutos.

**SonarQube no envía el webhook a Jenkins.** Por seguridad, SonarQube bloquea webhooks hacia
direcciones privadas o de loopback (`Invalid URL: loopback, wildcard, link-local, site-local…` en
su log). En esta demo Jenkins está en la red privada de compose, así que se desactiva con
`SONAR_VALIDATEWEBHOOKS=false` en `compose.yaml`. No lo desactives en una instalación real.

**El webhook llegó pero `waitForQualityGate` no termina.** Comprueba que Jenkins está configurado
con el nombre `sonar` (`jenkins/casc.yaml`) y que la URL del webhook en SonarQube es
`http://jenkins:8080/sonarqube-webhook/` (con la barra final).

**Jenkins no arranca tras tocar `casc.yaml`.** Cualquier error de Configuration as Code hace que
Jenkins se detenga al arrancar en vez de quedar a medias. Mira la línea `SEVERE` en
`docker logs formacion-jenkins`; suele decir el atributo desconocido y los válidos.

**`npx sonar-scanner` falla con «Java 17 is not supported».** El paquete actual de
`sonar-scanner` exige Java 21. La imagen de Jenkins ya lleva Java 21; no la cambies a una variante
`jdk17`.

**Los builds de Jenkins tardan minutos (o `npm` se queda colgado).** Con podman rootless el DNS por
defecto de los contenedores reenvía a `127.0.0.53` (systemd-resolved) y puede dejar de responder: los
nombres internos (`gitea`, `sonarqube`) siguen resolviéndose pero no `registry.npmjs.org`. El
contenedor de Jenkins fija por eso resolvedores públicos (`dns:` en `compose.yaml`, variables
`CONTAINER_DNS_1` y `CONTAINER_DNS_2`). Comprobación:
`docker exec formacion-jenkins curl -sI https://registry.npmjs.org`.

**Edité `casc.yaml` o `compose.yaml` con un editor y Jenkins no lo ve.** Si el editor reemplaza el
archivo (nuevo *inode*), el bind mount del contenedor sigue apuntando al antiguo. Recrea el
contenedor: `docker-compose -f infra/compose.yaml up -d --force-recreate jenkins`.

**La rama de un PR no se construye al abrirla.** Mira que el webhook llegó (Gitea → repositorio →
Ajustes → Webhooks → entregas recientes). Los scripts de `demos/` piden el build a Jenkins a los
40 s si no llega, así que ninguna demo se queda parada.

**Un puerto ya está ocupado.** `up.sh` lista el servicio y la variable a cambiar en `infra/.env`.
