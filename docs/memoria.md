# Memoria del proyecto — Expediente AX-7

Documento vivo. Se completa en cada tarea del plan.

## 1. Alcance

El sistema recibe una pregunta en español y produce su traducción a kethari y a
ozh. Antes de aprobarla, vuelve a leerla con un analizador propio de cada
lengua. Registra todo: la pregunta original, lo que corrigió, el árbol
intermedio, las traducciones y el resultado de la validación.

## 2. Modelo de datos

Toda la información vive en SQLite (`datos/axios.db`). El código no conoce
ninguna palabra ni ninguna regla: las lee de estas tablas.

```
idioma ─┐                        clase
        │                          │
        │        acepcion ────────┴── forma ──┐
        │            │                        │
        └────────────┴─── (idioma, palabra)   │
                                               │
manual ── correccion                           │
   │                                           │
   └── regla ── particula                      │
                                               │
senal ───────────── pregunta ────── traduccion ┘
```

| Tabla | Qué guarda | Por qué |
|---|---|---|
| `meta` | versión del esquema | saber si la base está al día |
| `idioma` | `es`, `kethari`, `ozh` | claves estables para las demás tablas |
| `clase` | pronombre, sustantivo, verbo, interrogativo y si admite plural | lo que el generador necesita saber de cada palabra |
| `manual` | cada versión cargada (0.7, 0.8, …) con fecha y archivo | trazabilidad del origen del léxico |
| `acepcion` | el significado en español, una fila por significado | una glosa de varias palabras sigue siendo un solo significado |
| `forma` | la palabra en una lengua, con `desde`/`hasta`, nota y `preferida` | responde «qué significaba el día X» y permite correcciones no destructivas |
| `numeral` | valor ↔ glifo kethari / ozh | la base 6 de kethari también es dato |
| `regla` | parámetros gramaticales (orden, sufijos, prefijos, base numérica) | cumple «nada de las reglas en el código» |
| `particula` | `zi`, `mar`, `tho`, `ʔoka`, `venu`, `ne`, `ka` | el validador y el generador las necesitan como inventario cerrado |
| `senal` | día, voz, transcripción y salida del decodificador | corpus de prueba y evidencia para las decisiones |
| `correccion` | qué palabra cambió, de qué significado a cuál y cuándo | auditoría de las correcciones del manual |
| `pregunta` | original, normalizado, correcciones, resultado, motivo y traza | «ninguna pregunta se pierde» |
| `traduccion` | texto por lengua, árbol intermedio y resultado de validación | qué se transmitió y con qué respaldo |

### 2.1 Vigencia del léxico

`forma.desde` y `forma.hasta` forman un intervalo **semiabierto** `[desde,
hasta)`. Una forma está vigente en la fecha `F` si:

```sql
desde <= F AND (hasta IS NULL OR F < hasta)
```

La corrección de la semana 2 cierra `hasta = 2026-11-24` en la forma vieja y
abre una forma nueva con `desde = 2026-11-24`. Nada se borra, así que la orden
`palabra` puede mostrar la historia completa.

### 2.2 Formas preferidas

Cuando una glosa tiene más de una forma en la misma lengua (`anul` / `anir`
para «nosotros»), la columna `preferida` indica cuál usa el generador. Es
información de la base, no una constante del código.

## 3. BNF del español

*(Tarea 6. Acá va la gramática documentada, regla por regla, con la misma
notación que usa el analizador descendente recursivo.)*

## 4. Autómata léxico

*(Tarea 3. Estados, transiciones y tabla de tokens con posición.)*

## 5. Análisis de errores

*(Tareas 4, 6 y 10: ortografía corregida, preguntas no reconocidas y
traducciones rechazadas por el validador.)*

## 6. Uso de herramientas de inteligencia artificial

Se usó un asistente de IA para discutir el diseño del modelo de datos y para
revisar la deducción del sistema numérico kethari. Toda decisión fue verificada
contra el expediente y las señales, y quedó registrada en `docs/bitacora.md`
con su prueba automática. Ninguna respuesta del asistente se incorporó sin
poder señalar el dato del expediente que la respalda.
