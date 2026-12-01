# D7 - Herdr (solo pasos manuales)

Esta demo **no está automatizada**: depende de la sesión de agentes del formador y no hay nada que
verificar contra Gitea, Jenkins o SonarQube. Duración: unos 4 minutos. Si falla en directo, se pasa
al vídeo de respaldo (segmento V7, minuto 19:00).

Fuente: `material/guion/07-workflow-ia.md`, sección «Demo D7 - Herdr».

## Qué es Herdr (una frase)

Un gestor de espacios de trabajo en terminal para agentes de IA: varias sesiones en paralelo, en
pestañas y paneles, cada una con su estado (working, idle, blocked, done). El modo «fleet» permite
que una sesión orquestadora despache tareas autocontenidas a sesiones worker y las supervise.

## Preparación

- Un workspace de Herdr con tres paneles: orquestador, worker y revisor.
- Una tarea pequeña y autocontenida lista para despachar (por ejemplo, «añade un estado nuevo al
  formatter del estado del pedido, con su test», la misma de D6).
- Nada de nombres de cliente, proyectos ni costes en pantalla: solo el método.

## Pasos

| Paso | Acción                                                                                              | Qué decir                                                                                       |
| ---- | --------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| 1    | Abrir Herdr en el workspace con tres paneles: orquestador, worker, revisor.                         | «Tres sesiones, tres roles. Cada panel muestra su estado.»                                      |
| 2    | Señalar los estados (idle, done de la última tarea).                                                | «Working, idle, blocked, done: se lee de un vistazo.»                                           |
| 3    | Desde el orquestador, despachar la tarea al worker.                                                 | «El orquestador manda una tarea con todo lo que necesita, nada de "ya sabes a qué me refiero".» |
| 4    | Ver el panel del worker pasar a working y, al terminar, a done; el orquestador recibe la respuesta. | «La sesión principal sigue limpia: el detalle se queda en el worker.»                           |
| 5    | Enviar un mensaje entre agentes (walky-talky) y verlo llegar al otro panel.                         | «Y pueden hablarse sin pasar por mí.»                                                           |

Cierre: «La herramienta es la menos importante. Lo importante es que el contexto del orquestador se
queda limpio para decidir.»
