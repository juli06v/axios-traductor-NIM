# Expediente Axios — traductor español → kethari / ozh

Proyecto final de Procesadores de Lenguaje. Recibe preguntas en español
(incompletas, sin tildes, con errores) y las escribe en las dos lenguas
alienígenas del expediente AX-7, validando primero que el sistema pueda
volver a leer lo que va a transmitir.

**Lenguaje:** Nim 2.x · **Base de datos:** SQLite (módulo `db_connector/db_sqlite`)
**Sin** librerías de NLP, sin generadores de analizadores, sin red.

## Requisitos

- Nim 2.0 o superior (`nim --version`).
- Nimble (viene con Nim).
- `sqlite3.dll` junto al ejecutable en Windows. El repositorio lo trae en
  `vendor/sqlite3.dll` (dominio público, extraído de la distribución de SQLite).

## Puesta en marcha

```bash
nimble dll                     # copia vendor/sqlite3.dll a bin/
nim c src/proyecto_axios.nim   # compila a bin/proyecto_axios.exe
bin/proyecto_axios.exe inicializar
```

`inicializar` crea `datos/axios.db`, aplica el esquema y carga el corpus:
el manual 0.7, la morfología del español y los dos archivos de señales
(`datos/senales_semana*.txt`).

## Órdenes

```
proyecto_axios inicializar                   crea la base y carga el corpus
proyecto_axios cargar <archivo> [--fecha F]   incorpora un manual o un archivo del decodificador
proyecto_axios palabra <término> [--fecha F]  qué sabe el sistema de una palabra
proyecto_axios traducir "<pregunta>" [--traza] traduce a kethari y ozh y valida
proyecto_axios historial [desde F]            qué preguntas se hicieron y qué se respondió
```

`traducir` muestra la corrección ortográfica, la interpretación del parser y
las dos traducciones con el resultado del validador. Con `--traza` agrega el
árbol intermedio completo. La traducción se guarda en `pregunta` y
`traduccion`, se haya aprobado o no.

Todo el léxico y todas las reglas viven en la base de datos; el código sólo
tiene el esquema y los algoritmos. `cargar` acepta tanto un archivo de manual
(`MANUAL|...`) como uno del decodificador (`SENAL|...`, `CORRECCION|...`) y
detecta el tipo por la primera línea no comentada.

## Estructura

```
src/proyecto_axios.nim       interfaz de línea de comandos
src/axios/modelo.nim         tipos del dominio
src/axios/almacen.nim        apertura de SQLite, esquema, versiones, altas
src/axios/corpus.nim         lector de archivos «|»
src/axios/manual.nim         carga de manuales (léxico, números, reglas)
src/axios/senales.nim        carga de señales y correcciones
src/axios/espanol.nim        carga de la morfología del español
src/axios/normalizador.nim   normalización y números en letras
src/axios/lexico.nim         autómata léxico con posiciones
src/axios/corrector.nim      corrección por distancia de Levenshtein
src/axios/morfologia.nim     morfología verbal (tiempos, personas, perífrasis)
src/axios/arbol.nim          árbol intermedio (IR) y su texto para --traza
src/axios/parser.nim         parser descendente recursivo
src/axios/generador.nim      generadores kethari y ozh
src/axios/validador.nim      validador independiente por lengua
src/axios/consultas.nim      consultas, numerales y orden «palabra»
src/axios/rutas.nim          rutas del proyecto
datos/manual_0.7.txt         manual transcrito a formato de carga
datos/es_morfologia.txt      funcionales, desinencias, irregulares y numerales
datos/senales_semana*.txt    corpus del decodificador
tests/test_carga.nim         esquema, carga y versiones del léxico
tests/test_dia1.nim          normalizador, lexicón, corrector y morfología
tests/test_parser.nim        parser y errores con posición
tests/test_generador.nim     numerales, orden, tiempo, plural y preguntas
tests/test_validador.nim     acepta lo correcto y detecta alteraciones
tests/test_dorados.nim       pares dorados y rechazos
tests/dorados/pares.txt      español|kethari|ozh y RECHAZO|español
docs/bitacora.md             decisiones con fecha y prueba
docs/memoria.md              BNF, autómata, modelo de datos y análisis de errores
docs/guia_estudio.html       guía de estudio y defensa del proyecto
```

## Pruebas

```bash
nimble test
```

`nimble test` compila y corre todos los `tests/test_*.nim`. Al cierre del
proyecto son 83 pruebas verdes, incluidas las 30+ oraciones doradas que se
comparan palabra por palabra en las dos lenguas.

Para correr una sola suite:

```bash
nim c -r tests/test_parser.nim
```

## Cómo se arma una traducción

1. **Normalizar** — minúsculas, tildes conservadas, números en letras.
2. **Lexicón** — autómata con posiciones; cada palabra, número y signo es un átomo.
3. **Corregir** — Levenshtein contra el vocabulario, sin tocar palabras válidas.
4. **Morfología** — tiempo, persona y número del verbo, incluida «ir a + infinitivo».
5. **Parser** — gramática BNF documentada en `docs/memoria.md` §3; produce el árbol.
6. **Generar** — kethari (SOV, base 6) y ozh (VSO, base 10), con las reglas de la base.
7. **Validar** — otro analizador, independiente del generador, relee la salida.
8. **Registrar** — pregunta, correcciones, árbol, traducciones y validación.

## Trabajo en equipo

Ramas: `develop` es la rama de integración; `main` sólo recibe *releases*.
Cada tarea se hace en una rama propia, con commits convencionales (`feat:`,
`fix:`, `test:`, `docs:`) y revisión del otro integrante antes de integrar a
`develop`. Ninguna rama se integra sin `nimble test` verde.
