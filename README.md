# formacion-frontend-demo

Aplicación **OpenUI5** mínima («Pedidos») que sirve de demo para una formación de buenas
prácticas frontend. La aplicación es lo de menos: lo que se enseña es todo lo que la rodea.

## Qué demuestra

- Flujo de ramas `dev → qua → pre → pro` y promoción por Pull Request.
- Commits con Conventional Commits (commitlint + husky) y versionado SemVer automático
  (semantic-release: `v1.2.0-rc.1` en `pre`, `v1.2.0` en `pro`).
- Calidad: ESLint, Prettier, tests con Jest y cobertura, SonarQube con Quality Gate bloqueante.
- CI/CD con un `Jenkinsfile` declarativo y despliegue simulado en cuatro entornos.
- Reglas para asistentes de código con IA (`AGENTS.md`).
- Dependabot para mantener las dependencias al día.

## Modelo de ramas

```
feature/* ─┐
bugfix/*  ─┼─► dev ──► qua ──► pre ──► pro
hotfix/*  ─┘   (PR)    (PR)    (PR)    (PR)
```

| Rama  | Entorno | Cómo se despliega                    | Qué más ocurre                           |
| ----- | ------- | ------------------------------------ | ---------------------------------------- |
| `dev` | dev     | automático                           | integración continua del equipo          |
| `qua` | qua     | automático                           | pruebas de calidad                       |
| `pre` | pre     | automático                           | tag de release candidate (`v1.2.0-rc.N`) |
| `pro` | pro     | **con aprobación manual** en Jenkins | tag y release (`v1.2.0`)                 |

Reglas de fusión:

- `feature/*`, `bugfix/*` o `hotfix/*` → `dev`: **merge commit**; cada commit de la rama es un
  Conventional Commit (commitlint lo valida) y llega a `dev` tal cual.
- Promociones entre ramas de entorno (`dev → qua → pre → pro`): también **merge commit**, para conservar el
  historial y que el commit promovido sea el mismo que se validó.
- Promoción selectiva (un cambio concreto directo a `pre`): PR `feature/*` → `pre` con
  **merge commit**.
- Antes de desplegar en `pro`, el pipeline comprueba que el código es idéntico al último tag
  `v*-rc.*`: lo validado en PRE es lo que sale a producción.

Nombres: `feature/<descripcion-corta>`, `bugfix/<descripcion-corta>`, `hotfix/<descripcion-corta>`
(minúsculas y guiones). Mensajes de commit: `tipo(ámbito): descripción`, por ejemplo
`feat(pedidos): añadir filtro por estado` o `fix(formatter): corregir el importe vacío`.

## Ejecutarlo en local

Requisitos: Node 22 (`nvm use` lee `.nvmrc`; vale Node ≥ 20).

```bash
npm ci            # instala las dependencias exactas de package-lock.json
npm start         # sirve la app en el navegador (UI5 se carga desde un CDN, hace falta Internet)
npm run lint      # ESLint + Prettier
npm test          # Jest con cobertura -> coverage/lcov.info y reports/junit.xml
npm run build     # genera dist/
```

`npm ci` instala también los hooks de git (husky): `pre-commit` formatea y revisa lo que vas a
commitear y `commit-msg` valida el mensaje.

## Entornos y herramientas en local

El stack (Gitea, Jenkins, SonarQube y los cuatro entornos) está en [`infra/`](infra/README.md) y se
levanta con Docker Compose. **El flujo local usa Gitea** (http://localhost:8096) como forja git:
PR, aprobaciones del revisor, protección de ramas y webhooks hacia Jenkins. El repositorio público de
GitHub (`chiptime/formacion-frontend-demo`) queda como referencia del código.

| Rama  | Entorno | URL por defecto       |
| ----- | ------- | --------------------- |
| `dev` | dev     | http://localhost:8092 |
| `qua` | qua     | http://localhost:8093 |
| `pre` | pre     | http://localhost:8094 |
| `pro` | pro     | http://localhost:8095 |

Gitea: http://localhost:8096 · Jenkins: http://localhost:8090 · SonarQube: http://localhost:8091. Los puertos se pueden cambiar en
`infra/.env`. Cada entorno muestra una franja con la versión, el commit, el build y la fecha del
despliegue (el pipeline escribe `version.json` con `scripts/deploy.sh`).

## Demos reproducibles

[`demos/`](demos/README.md) tiene un script por demo del curso (`d1.sh` … `d8.sh`), `reset.sh` para
volver al estado inicial y `run-all.sh` para ejecutarlas todas y ver el resultado y la duración de
cada una. Cada script usa los usuarios `autor` y `revisor` de Gitea, así que todas las PR pasan por
la aprobación de un revisor.

```bash
infra/up.sh            # una vez: levanta el stack y prepara Gitea, Jenkins y SonarQube
demos/run-all.sh       # reset + D1, D2, D3, D4, D5, D6 y D8
```

## Notas

- SonarQube Community Build no analiza ramas ni PR por separado: el Quality Gate se exige en el
  pipeline (`waitForQualityGate abortPipeline: true`).
- La cobertura se exige sobre `webapp/model/`, donde está la lógica. `Component`, controladores y
  vistas se mantienen finos y quedan fuera del cálculo (ver `sonar-project.properties`).
- `semantic-release` no hace commit de vuelta: el tag apunta al commit desplegado y la versión de
  `package.json` no cambia.
