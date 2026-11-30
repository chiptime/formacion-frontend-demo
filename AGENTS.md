# Instrucciones para asistentes de IA

Fuente única de reglas para cualquier asistente (Claude Code, Gemini, Copilot…). `CLAUDE.md` y
`GEMINI.md` solo apuntan a este archivo.

## Stack

- Frontend con **OpenUI5** (`webapp/`), módulos con `sap.ui.define`, sin backend (modelo JSON local).
- Herramientas: Node 22 (`.nvmrc`), Jest, ESLint, Prettier, `@ui5/cli`.
- Lógica testeable en `webapp/model/`; los controladores y vistas solo coordinan.

## Definition of done

Una tarea no está terminada hasta que se cumple todo esto:

1. Hay **tests** para el código nuevo o modificado (`test/*.test.js`).
2. La **cobertura del código nuevo es ≥ 80 %**.
3. Las **funciones públicas llevan JSDoc**.
4. Se ha ejecutado `npm run lint && npm test` y **se muestra el resultado** (no basta con decir que pasa).
5. Los commits siguen **Conventional Commits** (`feat(pedidos): añadir filtro por estado`).

## Convenciones

- Identificadores y comentarios de código en inglés; textos visibles y documentación en español neutro.
- Los textos visibles van en `webapp/i18n/`, no dentro del código.
- Cambios pequeños y enfocados: una rama `feature/*`, `bugfix/*` o `hotfix/*` por cambio.

## Prohibido

- Credenciales, tokens o URLs de entornos dentro del código o de los archivos versionados.
- `console.log` (y similares) en `webapp/`.
- Commits o `push` directos a `dev`, `qua`, `pre` o `pro`: todo entra por Pull Request.
- Saltarse los hooks (`--no-verify`) o desactivar reglas de lint para «hacer pasar» el código.
