# formacion-frontend-demo

Aplicación **OpenUI5** mínima («Pedidos») que sirve de demo para una formación de buenas
prácticas frontend. La aplicación es lo de menos: lo que se enseña es todo lo que la rodea.

## Qué demuestra

- Flujo de ramas `dev → qua → pre → pro` y promoción por Pull Request.
- Commits con Conventional Commits (commitlint + husky) y versionado SemVer automático
  (semantic-release: `v1.2.0-rc.1` en `pre`, `v1.2.0` en `pro`).
- Calidad: ESLint, Prettier, tests con Jest y cobertura, SonarQube con Quality Gate bloqueante.
- CI/CD con un `Jenkinsfile` declarativo y despliegue simulado en cuatro entornos.
- Revisión de PR con IA (CodeRabbit) y reglas para asistentes de código (`AGENTS.md`).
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
| `pro` | pro     | **con aprobación manual** en Jenkins | tag y GitHub Release (`v1.2.0`)          |

Reglas de fusión:

- `feature/*`, `bugfix/*` o `hotfix/*` → `dev`: **squash**, un commit por cambio.
- Promociones entre ramas de entorno (`dev → qua → pre → pro`): **merge commit**, para conservar el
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

El stack (Jenkins, SonarQube y los cuatro entornos) está en [`infra/`](infra/README.md) y se
levanta con Docker Compose.

| Rama  | Entorno | URL por defecto       |
| ----- | ------- | --------------------- |
| `dev` | dev     | http://localhost:8081 |
| `qua` | qua     | http://localhost:8082 |
| `pre` | pre     | http://localhost:8083 |
| `pro` | pro     | http://localhost:8084 |

Jenkins: http://localhost:8080 · SonarQube: http://localhost:9000. Los puertos se pueden cambiar en
`infra/.env`. Cada entorno muestra una franja con la versión, el commit, el build y la fecha del
despliegue (el pipeline escribe `version.json` con `scripts/deploy.sh`).

## Notas

- **CodeRabbit** no revisa automáticamente repositorios públicos con menos de 10 estrellas. Con
  `@coderabbitai review` en un comentario del PR, la revisión se lanza a mano. Su configuración
  está en `.coderabbit.yaml`.
- SonarQube Community Build no analiza ramas ni PR por separado: el Quality Gate se exige en el
  pipeline (`waitForQualityGate abortPipeline: true`).
- La cobertura se exige sobre `webapp/model/`, donde está la lógica. `Component`, controladores y
  vistas se mantienen finos y quedan fuera del cálculo (ver `sonar-project.properties`).
- `semantic-release` no hace commit de vuelta: el tag apunta al commit desplegado y la versión de
  `package.json` no cambia.
