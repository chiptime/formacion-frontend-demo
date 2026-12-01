# Stack de la demo: Jenkins + SonarQube + 4 entornos simulados

Este directorio levanta, con Docker Compose, el stack de CI/CD que se usa en la demo de la
formación. Todo corre en local; nada de lo que hay aquí contiene secretos (están en `infra/.env`,
que no se sube al repositorio).

## Arquitectura

```
                       host (http://localhost:<puerto>)
   ┌──────────────────────────────────────────────────────────────────────┐
   │  :8090            :8091          :8092   :8093   :8094   :8095        │
   │  Jenkins          SonarQube       dev     qua     pre     pro         │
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
| `jenkins` | Controlador de Jenkins 2.541 LTS. Configurado por Configuration as Code (`jenkins/casc.yaml`): usuario admin, credenciales, servidor SonarQube y el job multibranch. Corre sobre Java 21 y lleva Node 22 LTS y git: los pipelines se ejecutan en el propio controlador (nodo integrado). | construida desde `jenkins/Dockerfile` | 8090 |
| `sonarqube` | SonarQube Community Build 26.10 con base de datos H2 embebida. Analiza el código y aplica el Quality Gate. | `docker.io/library/sonarqube:26.10.0.133078-community` | 8091 |
| `env-dev`, `env-qua`, `env-pre`, `env-pro` | Un nginx por entorno. Sirve el build que el pipeline ha copiado en `/deploy/<env>` y, mientras no haya nada, una página de aviso «Sin desplegar todavía en <env>». | `docker.io/library/nginx:alpine` | 8092-8095 |

Volúmenes (se conservan entre arranques; `reset.sh` los borra):

- `formacion-demo_sonarqube_data`, `formacion-demo_sonarqube_extensions`, `formacion-demo_sonarqube_logs`: datos de SonarQube.
- `formacion-demo_jenkins_home`: `JENKINS_HOME` (plugins, credenciales, jobs, workspaces, caché de npm).
- `formacion-demo_deploy`: artefactos desplegados, `/deploy/{dev,qua,pre,pro}`.

> **Base de datos H2**: SonarQube la trae embebida y sirve para una demo, pero no es adecuada para
> producción ni para entornos compartidos. En un caso real se configura PostgreSQL (o similar).

## Cómo se usa

Requisitos: Docker (o podman con su socket, ver abajo), Docker Compose v2 y `jq`.

```bash
infra/up.sh       # arranca todo: SonarQube → bootstrap → Jenkins → entornos
infra/down.sh     # detiene el stack y conserva los volúmenes
infra/reset.sh    # detiene el stack y BORRA los volúmenes (pide confirmación; -y para omitirla)
```

La primera vez, `up.sh` crea `infra/.env` a partir de `.env.example` y genera contraseñas
aleatorias para Jenkins y SonarQube. Solo tienes que rellenar `GITHUB_TOKEN` (ver abajo) y
volver a ejecutar `up.sh`. Las contraseñas están en `infra/.env`; no las pierdas.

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
- `down.sh` / `reset.sh`: parar conservando datos / parar y borrar datos.

### Puertos

Los puertos por defecto están en `.env.example` (`JENKINS_PORT`, `SONAR_PORT`, `DEV_PORT`,
`QUA_PORT`, `PRE_PORT`, `PRO_PORT`). Si alguno está ocupado en tu máquina, `up.sh` te dice cuál
y basta con cambiar esa variable en `infra/.env`.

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

## Token de GitHub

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
- Credenciales: `github-token` (usuario + token), `sonar-token` (secret text).
- Se construyen las ramas `dev`, `qua`, `pre`, `pro` y todos los PR (cabecera `PR-<n>`); el resto
  de ramas solo llega mediante PR. El repo se reescanea cada minuto.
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

**Un puerto ya está ocupado.** `up.sh` lista el servicio y la variable a cambiar en `infra/.env`.
