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

La corrección de la semana 2 cierra la forma vieja con `hasta` igual a la
fecha de la corrección y abre una forma nueva con el mismo `desde`. Esa fecha
sale del archivo o de `--fecha`; no está cableada. Nada se borra, así que la
orden `palabra` puede mostrar la historia completa.

### 2.2 Formas preferidas

Cuando una glosa tiene más de una forma en la misma lengua (`anul` / `anir`
para «nosotros»), la columna `preferida` indica cuál usa el generador. Es
información de la base, no una constante del código.

## 3. BNF del español

Gramática del subconjunto que el analizador acepta, en la misma notación que
usa `src/axios/parser.nim`. Los terminales son categorías léxicas, no palabras:
el parser nunca nombra «nave» ni «llegar», sólo pregunta la clase en la base.

**Convenciones.** `[x]` es opcional, `{x}` es cero o más, `x | y` es
alternativa, `"x"` es un terminal literal y `ε` es la producción vacía.

```bnf
oración        ::= [ "¿" ] { componente } [ "?" ]

componente     ::= negación
                 | clítico
                 | adverbio_tiempo
                 | verbo
                 | sintagma
                 | adverbio_interrogativo
                 | "," | "."

negación       ::= "no"

clítico        ::= "me" | "te" | "se" | "nos" | "le" | "les"
                 | "lo" | "la" | "los" | "las"      (* sólo ante verbo *)

adverbio_tiempo ::= "antes" | "después"

adverbio_interrogativo ::= "cuándo" | "dónde"

verbo          ::= forma_verbal
                 | forma_verbal "a" infinitivo        (* perífrasis «ir a» *)

forma_verbal   ::= infinitivo_conjugado | irregular
infinitivo     ::= "ar" | "er" | "ir"                 (* terminación *)

sintagma       ::= [ preposición ] [ artículo ] [ posesivo ] [ numeral ] núcleo

preposición    ::= "a" | "de" | "en" | "con" | "sin" | "por" | "para"
                 | "sobre" | "desde" | "hasta"

artículo       ::= "el" | "la" | "los" | "las" | "lo"
                 | "un" | "una" | "unos" | "unas"

posesivo       ::= "mi" | "mis" | "tu" | "tus" | "su" | "sus"
                 | "nuestro" | "nuestra" | "nuestros" | "nuestras"

numeral        ::= número | interrogativo_numeral
interrogativo_numeral ::= "cuántos" | "cuántas"

núcleo         ::= sustantivo | pronombre | interrogativo_nominal
interrogativo_nominal ::= "quién" | "quiénes" | "qué"

sustantivo     ::= glosa_sustantivo [ marca_plural ]
pronombre      ::= glosa_pronombre
marca_plural   ::= "s" | "es"                        (* morfológica, no léxica *)
```

**Orden de intentos.** El parser recorre los átomos y, para cada uno, prueba en
este orden: signo, puntuación, conjunción (corta la oración), negación, clítico,
adverbio de tiempo, verbo, sintagma, adverbio interrogativo. El orden no es
arbitrario: si el sintagma se probara antes que el verbo, «no vimos» intentaría
ser un nominal; si el adverbio interrogativo se probara antes que el sintagma,
«cuándo» se confundiría con un nombre.

**Clíticos ambiguos.** «la», «lo», «los» y «las» son artículos y pronombres
átonos. La producción `clítico` sólo se elige cuando el siguiente átomo es un
verbo; en cualquier otro caso se lee como `artículo` dentro del sintagma. Por
eso «los vimos» salta «los», pero «los mensajes» lo usa como determinante.

**Sintagma con cursor local.** La producción se recorre con un cursor `j` y el
estado del analizador sólo avanza cuando el núcleo se confirmó. Si se consumió
un artículo o un posesivo y falta el núcleo, el error se informa en el núcleo
(«el dragón» falla en «dragón»), no en la primera palabra.

**Papeles.** La gramática no distingue sujeto, objeto y circunstancial: el
español no los marca y el orden es libre. Después de derivar, una heurística
ordenada asigna roles: `a + interrogativo/pronombre` es objeto; un pronombre o
interrogativo sin preposición es sujeto; un nominal antes del verbo es sujeto;
si no hay sujeto, lo es el último nominal sin preposición; el primer resto sin
preposición es objeto; los demás son circunstanciales. Si el verbo no tiene
sujeto explícito, se sintetiza desde `persona` y `numero` con la tabla
`es_pronombre` (pro-drop).

**Errores.** `ErrorSintaxis` lleva `msg` y `posicion` (índice de carácter del
átomo donde la oración dejó de derivar). No se rechaza en silencio: la CLI y el
historial guardan el motivo.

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

**Pregunta no reconocida (etapa de análisis sintáctico).** El parser
descendente recursivo informa el token y la posición de carácter donde la
oración deja de derivar, en lugar de rechazarla sin detalle. Dos casos se
distinguen: una palabra que no pertenece a ninguna categoría («no reconozco
«dragón»») y un sintagma que empezó pero no cerró («falta el núcleo del
sintagma»). El error viaja como `ErrorSintaxis` con `msg` y `posicion`; la CLI
lo muestra y el historial guarda el motivo.

**Traducción rechazada (etapa de validación).** El validador independiente
vuelve a leer la salida con el analizador de cada lengua; si no la puede
reconstruir, la traducción no se aprueba y la pregunta queda registrada con el
motivo. La independencia es deliberada: `validador.nim` no llama al generador,
sino que quita prefijos y sufijos con su propio analizador de superficie y
compara raíces, numerales, partículas, plural, tiempo, negación, pregunta y
orden. Un error compartido entre generador y validador no podría pasar
inadvertido, porque el segundo no reutiliza el armado del primero.

**Léxico ausente.** El generador no inventa palabras: si una glosa no tiene
forma vigente en una lengua, lanza `ErrorGeneracion` y la traducción queda como
parcial o rechazada. Es el caso de «territorio reclamado» en ozh: la corrección
de la semana 2 sólo alcanzó a la forma kethari `teka`, y el sistema prefiere
rechazar antes que suponer que `mak` cambió de significado.

## 6. Uso de herramientas de inteligencia artificial

Se usó un asistente de IA para discutir el diseño del modelo de datos y para
revisar la deducción del sistema numérico kethari. Toda decisión fue verificada
contra el expediente y las señales, y quedó registrada en `docs/bitacora.md`
con su prueba automática. Ninguna respuesta del asistente se incorporó sin
poder señalar el dato del expediente que la respalda.
