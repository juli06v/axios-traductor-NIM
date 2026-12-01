# Bitácora de decisiones — Expediente AX-7

Cada entrada registra un punto que el expediente no resuelve: el problema, las
opciones consideradas, la decisión y la prueba que la sostiene. Las fechas son
las del día en que se tomó la decisión.

---

## D-001 · 2026-11-17 · El sistema numérico de Kethari es base 6

**Problema.** El manual da glifos kethari sólo para 0..5 (`vo, ti, ra, sel, mok,
pai`) y avisa que no existen palabras para seis, siete, ocho ni nueve. Pero las
señales usan cantidades mayores: `ra-sel kumesh` = «quince naves», `mok-ra
sorinesh` = «veintiséis estrellas», `ti-vo lunesh` = «seis ciclos».

**Opciones.**
1. Base 10 con los seis glifos: `ra-sel` sería 23 y no 15. Descartada.
2. Sistema aditivo (2+3=5). Descartada: no llega a 26.
3. Sistema posicional en base 6, cifras encadenadas con guiones.

**Decisión.** Base 6 posicional. `ra-sel` = 2·6+3 = 15; `mok-ra` = 4·6+2 = 26;
`ti-vo` = 1·6+0 = 6. Los tres casos coinciden con la salida del decodificador,
y es la única base que explica las tres señales a la vez, además de justificar
la ausencia de glifos 6..9. La base queda como dato (`regla`
`kethari.base_numerica = 6`), no como constante del código.

**Prueba.** `tests/test_carga.nim`, suite «numerales»: decodifica `ra-sel`,
`mok-ra`, `ti-vo` y `pai` leyendo glifos y base desde la base de datos.

---

## D-002 · 2026-11-17 · `anul` y `anir` no son sinónimos: nosotros inclusivo / exclusivo

**Problema.** El manual traduce las dos como «nosotros» y el equipo de
lingüística no acordó una diferencia.

**Opciones.**
1. Sinónimos libres: el generador elige cualquiera.
2. Dual y plural: `anir` = «nosotros dos».
3. Clusividad (como en quechua o mapudungun): uno incluye al interlocutor y el
   otro lo excluye.

**Decisión.** Clusividad: `anul` inclusivo, `anir` exclusivo. Evidencia: el día
4 la voz dice `anir ulesh nukorok` («nosotros no los vimos **a ustedes**»),
donde el hablante se separa explícitamente del destinatario; el día 1 usa
`anir` para un envío propio y el día 7 usa `anul` para una espera compartida.
El sistema conserva la distinción en la base (`forma.preferida`) y el generador
usa `anir` por defecto, porque las preguntas que redactan los gobiernos excluyen
al destinatario. Si la evidencia cambia, se cambia una fila, no el código.

**Prueba.** `tests/test_carga.nim`, «muestra las dos formas de nosotros»:
`palabra nosotros` lista `anir` como preferida y `anul` como variante vigente.

---

## D-003 · 2026-11-17 · Modelo acepción + forma, en lugar de una tabla plana

**Problema.** La corrección de la semana 2 cambia el significado de una palabra
de **una sola lengua** (`teka` deja de ser «tierra» en kethari) y el manual usa
glosas de varias palabras («territorio reclamado», «ser vivo»). Una tabla con
columnas `es | kethari | ozh` obliga a duplicar o a corromper la otra lengua.

**Opciones.**
1. Tabla plana con las tres columnas y un campo de versión.
2. Diccionario por lengua (`palabra → lista de significados`) sin tabla puente.
3. Separar **acepción** (el significado en español) de **forma** (la palabra en
   una lengua), con vigencia por forma.

**Decisión.** Opción 3. Una corrección cierra la vigencia de la forma corregida
y abre otra con el significado nuevo; la otra lengua no se toca. Las glosas de
varias palabras son una sola acepción, no varias.

**Prueba.** `tests/test_carga.nim`: «la corrección es sólo de la lengua
corregida» verifica que `ozh mak` sigue siendo «tierra» después de corregir
`kethari teka`.

---

## D-004 · 2026-11-17 · La vigencia es un intervalo semiabierto [desde, hasta)

**Problema.** Hay que responder «qué significaba esta palabra el día X». Con
fechas inclusivas hay que decidir qué pasa el día exacto de la corrección y
restar un día a mano, lo que produce errores de calendario.

**Opciones.**
1. `vigente_desde` / `vigente_hasta` inclusivos en los dos extremos.
2. Un booleano `vigente` y una tabla de auditoría aparte.
3. Intervalo semiabierto: la forma vale si `desde <= F` y (`hasta` vacío o
   `F < hasta`).

**Decisión.** Opción 3: el día de la corrección ya rige el significado nuevo y
no hay aritmética de fechas.

**Prueba.** «la corrección cambia el significado a partir de su fecha»: el
2026-11-23 `teka` es «tierra»; el 2026-11-24 ya es «territorio reclamado».

---

## D-005 · 2026-11-17 · El corpus se carga en un formato propio de texto

**Problema.** El expediente llega como `.docx` y como archivos `|` del
decodificador. El sistema debe poder cargar señales nuevas sin recompilar y el
léxico no puede estar en el código.

**Opciones.**
1. Transcribir el léxico a un `.nim` o a constantes.
2. Volcar el manual a JSON externo.
3. Formato de texto `TIPO|campo|campo` con comentarios `#`, procesado por un
   cargador propio.

**Decisión.** Opción 3. Un solo lector sirve para manuales, señales y
correcciones; los archivos se versionan en Git y el cargador es idempotente
(cargar dos veces no duplica nada).

**Prueba.** «cargar dos veces la misma versión no duplica» y «recargar el
archivo no duplica señales»; la orden `cargar datos/senales_semana2.txt`
incorpora la semana 2 sin tocar código.
