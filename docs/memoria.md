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

El analizador es un **AFD escrito a mano**: no usa expresiones regulares ni
generadores. La tabla `Transicion` es el autómata completo (6 estados × 6
categorías), sin transiciones ausentes.

```
        letra   dígito  espacio  signo   puntuación  otro
q0    qPalabra qNumero    q0     qSigno  qPuntuacion qOtro
qPalabra qPalabra  q0      q0      q0       q0        q0
qNumero   q0    qNumero    q0      q0       q0        q0
qSigno    q0      q0       q0      q0       q0        q0
qPuntuacion q0    q0       q0      q0       q0        q0
qOtro     q0      q0       q0      q0       q0       qOtro
```

**Estados.** `q0` (inicial), `qPalabra`, `qNumero`, `qSigno`, `qPuntuacion`,
`qOtro` (recuperación: consume lo desconocido sin romper el recorrido).

**Categorías.** Las reglas se evalúan en este orden, y el orden es la decisión
más delicada: primero los dígitos, después ASCII, después **los signos del
español que viven fuera del ASCII** (`¿` `¡`), después la regla general «no
ASCII = letra» y por último espacios, puntuación y resto. Si `¿` no se reconoce
antes de la regla general, `¿quién` se tokeniza como una sola palabra.

**Un carácter, un token.** Signos y puntuación no tienen auto-lazo: `¿quién?`
produce tres átomos (`¿`, `quién`, `?`), porque el signo de apertura y el de
cierre deben poder validarse por separado.

**Posiciones.** Cada átomo guarda `inicio` y `fin` como índices de **carácter**
(rune), no de byte, con `fin` exclusivo: el token ocupa `[inicio, fin)`. Así el
resaltado y la traza funcionan igual con `ñ`, `ʔ` y vocales acentuadas.

## 5. Análisis de errores

Se distinguen tres clases de error, en tres etapas distintas:

**Ortografía (etapa de corrección).** Sólo se toca una palabra que no está en el
vocabulario y sólo si hay un único candidato a la distancia mínima. El umbral
depende del largo: 0 ediciones hasta 2 letras, 1 hasta 8, 2 desde 9. Con empate
no se corrige y se informa «varios candidatos»; una palabra válida nunca se
modifica. La corrección no reemplaza el texto original: se guarda la lista de
cambios y el historial conserva la pregunta tal como llegó. El vocabulario
incluye los plurales regulares de los sustantivos, para no «corregir» una forma
que ya era válida (`naves`).

**Pregunta no reconocida (etapa de análisis sintáctico).** *(Pendiente: día 2.)*
El parser descendente recursivo informará el token y la posición donde la
oración deja de derivar, en lugar de rechazarla sin detalle.

**Traducción rechazada (etapa de validación).** *(Pendiente: día 2.)* El
validador independiente vuelve a leer la salida con el analizador de cada
lengua; si no la puede reconstruir, la traducción no se aprueba y la pregunta
queda registrada con el motivo.

## 6. Uso de herramientas de inteligencia artificial

Se usó un asistente de IA para discutir el diseño del modelo de datos y para
revisar la deducción del sistema numérico kethari. Toda decisión fue verificada
contra el expediente y las señales, y quedó registrada en `docs/bitacora.md`
con su prueba automática. Ninguna respuesta del asistente se incorporó sin
poder señalar el dato del expediente que la respalda.
