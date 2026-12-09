# Demos reproducibles

Un script por demo del curso. Cada uno prepara el estado, ejecuta el flujo con los usuarios
`autor` (abre las PR y fusiona) y `revisor` (aprueba), lo verifica contra las APIs de Gitea,
Jenkins y SonarQube, imprime el tiempo y sale con código distinto de cero si algo falla.

## Requisitos

- El stack levantado: `infra/up.sh` (Gitea, Jenkins, SonarQube y los cuatro entornos). Con podman:
  `systemctl --user start podman.socket`.
- `jq`, `curl`, `git` y Node con las dependencias instaladas (`npm ci`) en la raíz del repositorio.
  Los clones de trabajo enlazan su `node_modules`.
- Los usuarios, las contraseñas y los tokens están en `infra/.env` (no se imprimen en ningún
  script). La interfaz web de Gitea pide usuario y contraseña; las APIs usan los tokens.

## Un comando

```bash
demos/reset.sh -y      # vuelve al estado inicial (repositorio, builds, proyecto de Sonar, entornos)
demos/d1.sh            # una demo suelta
demos/run-all.sh       # reset + D1, D2, D3, D4, D5, D6 y D8, con tabla de resultados
```

`run-all.sh` imprime al final una tabla con el resultado y los segundos de cada demo y guarda el
registro de cada una en `${DEMO_WORKDIR:-$HOME/.cache/formacion-demo}/run-all.*`. Una pasada
completa tarda unos 6 minutos.

## Qué enseña cada demo

| Script        | Demo                                   | Qué se ve                                                                                                                                                                                            | URL principal                 |
| ------------- | -------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------- |
| `d1.sh`       | D1 PR feature → dev                    | Rama `feature/125-...`, commit convencional, PR con la plantilla, build de PR en verde (lint, tests, Sonar, gate), el autor no puede aprobarse, el revisor aprueba, merge commit y despliegue en DEV | http://localhost:8096 · :8092 |
| `d2.sh`       | D2 Promoción dev → qua → pre con rc    | PR de promoción con merge commit aprobada por el revisor, QUA desplegado, tag `v1.0.0-rc.1` y release de Gitea al construir pre, PRE mostrando el rc                                                 | http://localhost:8093 · :8094 |
| `d3.sh`       | D3 Jenkinsfile                         | Visita guiada: cada etapa con sus números de línea y qué decir (no lanza ningún build)                                                                                                               | http://localhost:8090         |
| `d4.sh`       | D4 Stage View y build en rojo          | PR con un `console.log`: falla en «Lint & Test», el resto de etapas ni empieza; Gitea bloquea el merge aunque el revisor apruebe                                                                     | http://localhost:8090         |
| `d5.sh`       | D5 Quality Gate en rojo por cobertura  | Código nuevo sin tests: lint y Jest pasan, el gate falla (`new_coverage` < 80 %), pipeline abortado; se añaden tests, vuelve a verde y la aprobación vieja se descarta                               | http://localhost:8091         |
| `d6.sh`       | D6 AGENTS.md y definición de terminado | `AGENTS.md`, `CLAUDE.md` y `GEMINI.md`, y la salida de `npm run lint && npm test` que el agente debe mostrar. Sin IA: la parte en vivo la hace el agente del formador                                | AGENTS.md en Gitea            |
| `d7-herdr.md` | D7 Herdr                               | Solo pasos manuales; no está automatizada                                                                                                                                                            | —                             |
| `d8.sh`       | D8 pre → pro con aprobación (extra)    | PR pre → pro, el build se para en «Aprobación PRO» (lo aprueba el script como administrador de Jenkins), pro idéntico al rc, release `v1.0.0`, PRO mostrándola                                       | http://localhost:8095         |

Cada script imprime pasos numerados con la URL que conviene tener abierta (`> Mira: ...`) y
comprueba el resultado (`[OK]` / `[FALLO]`).

Dependencias: D2 necesita que dev tenga cambios sin promocionar y D8 que pre tenga un rc; si no es
así, hacen antes esa preparación por su cuenta (D1 o D1 + D2), de modo que cada uno funciona solo.
D4 y D5 cierran su PR sin fusionar y dejan dev como estaba.

## Grabar una demo

- `PAUSE=1 demos/d1.sh` espera a que pulses Enter entre pasos: el formador puede explicar y grabar
  cada paso. Por defecto no hay pausas.
- Entre tomas, `demos/reset.sh -y` devuelve el estado inicial en unos segundos (borra y recrea el
  repositorio de Gitea y el job de Jenkins, borra el proyecto de Sonar y vacía los entornos).
- Los builds tardan 15-20 s: los scripts esperan por Jenkins solos. Para recortar esperas en el
  montaje, graba una demo por toma.
- Un arranque en frío de Jenkins (primer build tras `infra/up.sh`) tarda más: descarga
  dependencias y el scanner. Haz un `demos/run-all.sh` de calentamiento antes de grabar.
- Pantallas útiles para tener abiertas: Gitea (PR y releases), Jenkins (Stage View), SonarQube y
  los cuatro entornos (8092-8095).

## Dónde está cada cosa

| Qué                                                | Dónde                                                                                 |
| -------------------------------------------------- | ------------------------------------------------------------------------------------- |
| Usuarios `admin`, `autor`, `revisor`, `jenkins-ci` | Gitea http://localhost:8096; contraseñas y tokens en `infra/.env`                     |
| Jenkins (usuario `admin`)                          | http://localhost:8090; contraseña en `infra/.env`                                     |
| SonarQube (usuario `admin`)                        | http://localhost:8091; contraseña en `infra/.env`                                     |
| Repositorio de la demo                             | http://localhost:8096/formacion/formacion-frontend-demo                               |
| Clones de trabajo (fuera del repositorio)          | `${DEMO_WORKDIR:-$HOME/.cache/formacion-demo}/dN.XXXXXX`                              |
| Lógica común                                       | `lib.sh` (helpers), `flows.sh` (flujos compartidos), `fixtures/` (cambios de ejemplo) |

## Cómo funciona el aislamiento

- Cada demo trabaja sobre un clon propio del repositorio de Gitea, en el directorio de trabajo,
  nunca dentro de este repositorio. Los commits y los push van **solo al Gitea local**.
- `reset.sh` borra y vuelve a sembrar el repositorio de Gitea a partir del árbol de trabajo de este
  repositorio (ramas `dev`, `qua`, `pre` y `pro` en el mismo commit), recrea el job de Jenkins
  (sin builds), borra el proyecto de SonarQube y vacía `/deploy/*`. No toca usuarios, tokens ni
  webhooks.
- Las variables de entorno útiles: `PAUSE=1`, `DEMO_WORKDIR`, `NO_COLOR=1`,
  `BUILD_START_TIMEOUT` y `BUILD_RUN_TIMEOUT` (segundos, por defecto 180 y 600).

## Problemas frecuentes

- **«Jenkins no ha empezado ningún build»**: el webhook de Gitea no llegó. Los scripts piden el
  build a Jenkins a los 40 s; si aun así no empieza, mira `infra/README.md` (webhook y DNS).
- **Builds de minutos en lugar de segundos**: el DNS del contenedor de Jenkins no resuelve. El
  `compose.yaml` fija resolvedores públicos (`CONTAINER_DNS_1`, `CONTAINER_DNS_2` en `infra/.env`).
- **Un build de pro se queda esperando**: está en «Aprobación PRO»; D8 lo aprueba solo. Si lo
  lanzas a mano, pulsa «Desplegar» en Jenkins.
