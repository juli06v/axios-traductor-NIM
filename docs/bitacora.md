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

---

## D-006 · 2026-12-01 · No se normalizan las tildes diacríticas

**Problema.** El normalizador pasa el texto a minúsculas y unifica comillas y
espacios. La tentación es borrar también las tildes para «simplificar» la
entrada, porque las preguntas del expediente llegan sin acentos.

**Opciones.**
1. Quitar todas las tildes: una sola forma por palabra.
2. Conservarlas siempre.
3. Conservarlas y tolerar su ausencia en la etapa de corrección.

**Decisión.** Opciones 2 y 3. En español la tilde distingue función gramatical
(`el`/`él`, `que`/`qué`, `si`/`sí`) y, sobre todo, distingue formas verbales:
`hablo` (presente) no es `habló` (pasado), y `llegaran` no es `llegarán`. Si el
normalizador la borra, esa información no se puede recuperar después. Se
normaliza la forma tipográfica, no la información. La falta de tilde en la
entrada se resuelve en el corrector, no acá.

**Prueba.** `tests/test_dia1.nim`, suite «normalizador»: «pasa a minúsculas y
conserva las tildes diacríticas» y «el y él siguen siendo palabras distintas».

---

## D-007 · 2026-12-01 · Desinencias e irregulares en la base, no en el código

**Problema.** El análisis morfológico necesita las 54 desinencias regulares de
`-ar`, `-er`, `-ir` y las formas irregulares de los verbos del manual. El
enunciado prohíbe que la gramática viva en el código.

**Opciones.**
1. Tablas constantes en un módulo `.nim`.
2. Búsqueda por terminaciones escrita en el código.
3. Tres tablas (`es_desinencia`, `es_irregular`, `es_funcional`) cargadas desde
   `datos/es_morfologia.txt`, igual que el léxico.

**Decisión.** Opción 3. El código sólo recorre y consulta; agregar un verbo
irregular es agregar una fila al archivo, no recompilar. Los sufijos se guardan
con su tilde (`é`, `ás`, `á`, `emos`, `éis`, `án`, `í`, `ió`, `ó`), porque de eso
depende distinguir tiempos.

**Prueba.** `tests/test_dia1.nim`, suite «morfología verbal»: `vendrán`,
`llegarán`, `enviaron` y `esperaremos` se resuelven leyendo la base.

---

## D-008 · 2026-12-01 · Umbral de Levenshtein según el largo de la palabra

**Problema.** El corrector no puede cambiar una palabra válida ni «adivinar»
una palabra inventada. Con un umbral fijo de 2 ediciones, `paz` aceptaría
`pez`, `paz`→`pala` y cualquier cosa parecida.

**Opciones.**
1. Umbral fijo de 2 para todas.
2. Umbral proporcional al largo: 0 hasta 2 letras, 1 hasta 8, 2 desde 9.
3. Sin umbral: siempre la palabra más cercana.

**Decisión.** Opción 2, y con empate no se corrige: se informa «varios
candidatos». Las palabras de menos de 3 letras no se tocan nunca, porque una
sola edición las convierte en otra palabra válida. Una palabra que ya está en
el vocabulario jamás se corrige.

**Prueba.** `tests/test_dia1.nim`, suite «corrector»: «las palabras de dos
letras no se tocan», «una palabra válida nunca se corrige» y `nabes` → `naves`.

---

## D-009 · 2026-12-01 · La perífrasis «ir a + infinitivo» y el futuro sintético producen el mismo tiempo

**Problema.** «Van a llegar» y «llegarán» son dos formas de decir lo mismo. Si
el árbol intermedio conservara la diferencia superficial, cada generador
tendría que duplicar los casos y el validador tendría que aceptar las dos.

**Opciones.**
1. Dos tiempos distintos (`futuro_perifrastico` y `futuro`).
2. Un solo tiempo `futuro`, con una marca de forma superficial.
3. Descartar la perífrasis y no reconocerla.

**Decisión.** Opción 2. El árbol intermedio guarda `tFuturo` en los dos casos; la
perífrasis sólo se registra en el campo `perifrastico` del verbo, para poder
mostrarla en la traza. Lo que no cambia el significado no cambia el árbol.

**Prueba.** `tests/test_dia1.nim`: «van a llegar es futuro perifrástico y no
cambia el tiempo» y «llegarán es llegar, futuro, tercera del plural».

---

## D-010 · 2026-12-01 · La glosa española vive en `acepcion`, no en `forma`

**Problema.** Al escribir el parser aparece un hueco en el esquema: la tabla
`forma` guarda las palabras de kethari y de ozh, pero **no** las del español; la
palabra española sólo existe como glosa en `acepcion`. El parser necesita la
glosa y la clase gramatical para reconocer un sintagma nominal.

**Opciones.**
1. Insertar también formas con `idioma = 'es'`, para que las tres lenguas se
   lean igual.
2. Leer la glosa de `acepcion` y tomar la clase gramatical de cualquiera de sus
   formas, con un `JOIN`.
3. Crear una tabla aparte `es_lexico` con glosa y clase.

**Decisión.** Opción 2. La acepción es el significado y la clase gramatical es
propia de la acepción, no de la lengua: en el corpus, todas las formas de una
misma acepción comparten clase. Duplicar el español en `forma` habría obligado a
inventarle una vigencia por lengua a una glosa que no la tiene y a mantener dos
copias de la misma información.

**Prueba.** `tests/test_parser.nim`, «un nominal delante del verbo es el sujeto»:
`criatura` se reconoce con su clase leyendo `acepcion` y `forma` juntas; las 58
pruebas del proyecto quedan en verde.

---

## D-011 · 2026-12-01 · El subtipo de interrogativo es léxico, no código

**Problema.** El manual clasifica `qué`, `cuándo`, `dónde`, `cuántos` y `quién`
con una sola clase, `interrogativo`. Para analizar la oración no alcanza:
`cuándo` y `dónde` son adverbios, `cuántos` es un numeral sin valor fijo y
`quién`/`qué` pueden ser sujeto u objeto. Si el parser los distingue con un
`case` sobre la palabra, la gramática queda escrita en el código, que es justo
lo que el expediente prohíbe.

**Opciones.**
1. Un `case` con las cinco palabras dentro del parser.
2. Agregar una columna `subtipo` a `acepcion` y migrar el esquema.
3. Clasificarlos como palabras funcionales en `datos/es_morfologia.txt`, con
   clase `interrogativo_adverbial`, `interrogativo_numeral` o
   `interrogativo_nominal`.

**Decisión.** Opción 3. Agregar un interrogativo nuevo es agregar una fila, no
tocar el analizador ni migrar la base. El parser sólo pregunta la clase
(`claseFuncional`) y actúa; no conoce ninguna palabra concreta. Un numeral
interrogativo entra al árbol con `valor = -1` y conserva su glosa, para que el
generador lo resuelva contra `forma` en vez de inventar un número.

**Prueba.** `tests/test_parser.nim`: ««cuántos» es un numeral sin valor fijo»
(valor `-1`) y «el interrogativo adverbial no es un sintagma nominal».

---

## D-012 · 2026-12-01 · El sintagma nominal se confirma con un cursor local

**Problema.** `nominal ::= [preposición] [determinante] [posesivo] [numeral]
núcleo`. Si el analizador consume la preposición o el artículo y después no
encuentra el núcleo, queda parado en el medio del sintagma: el error señala el
lugar equivocado y, peor, `cuándo` se consume como sintagma y nunca llega a
tratarse como adverbio.

**Opciones.**
1. Consumir sobre el índice real y retroceder a mano si falla.
2. Recorrer con un cursor local y confirmar el avance sólo cuando la producción
   está completa.
3. Probar el adverbio antes que el sintagma, como parche de orden.

**Decisión.** Opción 2. Ninguna producción modifica el estado del analizador
hasta que está completa; el error se informa en el token donde realmente dejó de
derivar. La opción 3 sólo esconde el problema y vuelve a aparecer con cualquier
otra alternativa.

**Prueba.** `tests/test_parser.nim`: «una preposición sin núcleo no rompe el
analizador» informa posición, y «el interrogativo adverbial no es un sintagma
nominal» deja `cuándo` como modificador.

---

## D-013 · 2026-12-01 · Los papeles se asignan con una heurística ordenada

**Problema.** El español no marca el sujeto y el orden es libre: «las naves
llegaron» y «llegaron las naves» son la misma oración. Kethari es SOV y ozh es
VSO, así que el generador necesita saber quién es sujeto, quién objeto y quién
circunstancial. La entrada no trae esas etiquetas.

**Opciones.**
1. Posición fija: el primer sintagma nominal es el sujeto.
2. Lista de verbos transitivos e intransitivos en el código.
3. Heurística ordenada, documentada y verificable, con la marca `a` del objeto
   de persona como caso explícito.

**Decisión.** Opción 3, en este orden: `a + interrogativo nominal` es objeto;
pronombre o interrogativo sin preposición es sujeto; un nominal delante del
verbo es sujeto; si todavía no hay sujeto, lo es el último nominal sin
preposición; el primer resto sin preposición es objeto; los demás son
circunstanciales. Es una heurística, no una teoría: se documenta en la memoria y
se prueba con los casos del corpus. La opción 1 falla con «llegaron las naves».

**Prueba.** `tests/test_parser.nim`: «el sujeto puede ir detrás del verbo»,
«el interrogativo nominal es el sujeto y el resto el objeto» y ««a quién» marca
el objeto y el pronombre el sujeto».

---

## D-014 · 2026-12-01 · El árbol intermedio es un registro plano

**Problema.** Nim permite `case object` para que cada clase de nodo tenga sólo
sus campos. Es más seguro en tipos, pero obliga a escribir ramas `of` en cada
módulo que recorra el árbol, y el árbol lo van a tocar dos personas en paralelo.

**Opciones.**
1. Objeto variante con un `case` por clase de nodo.
2. Un solo registro `Nodo` con todos los campos y `clase` como discriminante
   blando.
3. Un `ref object` distinto por clase, unidos por un `variant`.

**Decisión.** Opción 2. El contrato se congela en `src/axios/arbol.nim` antes de
que empiece el generador; con dos personas y dos días, un objeto variante cuesta
medio día en errores de integración y no aporta nada al producto. El precio es
que el compilador no impide leer un campo que no corresponde; se compensa con
constructores (`nuevo`) y con el volcado de la traza.

**Prueba.** `src/axios/arbol.nim` es el único módulo que define los tipos del
árbol; `parser.nim` los produce y los generadores los consumen sin volver al
texto original.

---

## D-015 · 2026-12-02 · Integración por ramas, con `main` sólo en verde

**Problema.** Dos personas trabajan en paralelo sobre el mismo repositorio. Si
las dos commitean directo en `main`, cualquier avance a medio terminar deja la
rama principal rota, y si una reescribe la historia de la otra se pierden
commits que la rúbrica necesita para atribuir aportes.

**Opciones.**
1. Todo directo en `main`, con merges manuales.
2. Una rama por integrante y por tarea, y `main` sólo recibe lo que ya pasó las
   pruebas.
3. Un repositorio por integrante y una copia final a mano.

**Decisión.** Opción 2. Cada integrante trabaja en su rama (`a/...`, `b/...`) y
`main` integra con avance rápido cuando la historia es lineal. Antes de integrar
se corre `nimble test` completo. No se usa `git push --force` sobre ramas
compartidas: reescribir la historia ajena es la forma más rápida de perder el
trabajo del otro. La rama `develop` se mantiene al día con `main` para que el
generador arranque desde el árbol ya congelado.

**Prueba.** El 2026-12-02 `main` y `develop` avanzaron a `beeb727` con avance
rápido, `a/parser` quedó como historial y `a/cli` se creó desde `main`; las 58
pruebas pasan sobre ese commit.

---

## D-016 · 2026-12-02 · Los clíticos tienen su propia tabla

**Problema.** «la», «lo», «los» y «las» son artículos y pronombres átonos a la
vez. Al principio se cargaron como `FUNCIONAL|...|clitico`, pero `es_funcional`
tiene una fila por palabra: la última línea pisaba a la primera y «la criatura»
se quedaba sin artículo. El error no se veía en las pruebas del día 1 porque
ninguna usaba un artículo que también fuera clítico.

**Opciones.**
1. Dejar sólo los clíticos inequívocos (`me`, `te`, `se`, `nos`, `le`, `les`).
2. Guardar dos clases para la misma palabra en `es_funcional`.
3. Una tabla `es_clitico` aparte y decidir en el parser según el contexto.

**Decisión.** Opción 3. La tabla es léxico, no código, y el parser elige la
lectura átona sólo si el siguiente átomo es un verbo: «los vimos» salta «los»,
«los mensajes» lo usa como artículo. Las formas inequívocas siempre son
clíticos.

**Prueba.** `tests/test_dia1.nim`: «no vimos encuentra el verbo en la segunda
posición»; `tests/test_parser.nim`: «un nominal delante del verbo es el sujeto»
comprueba que «la criatura» conserva su determinante. `tests/test_dorados.nim`
incluye «Nosotros no los vimos a ustedes» y «Los mensajes llegaron».

---

## D-017 · 2026-12-02 · El sujeto omitido se sintetiza con datos

**Problema.** El español puede no escribir el sujeto («no hablamos»), pero
kethari y ozh lo necesitan. Además, «antes» y «después» cambian el tiempo de la
oración sin ser el verbo, y los interrogativos no siempre son sujeto.

**Opciones.**
1. Exigir siempre sujeto explícito y rechazar el resto.
2. Deducir el pronombre en el código con un `case` por persona y número.
3. Guardar la tabla `es_pronombre` y el adverbio en `es_adverbio_tiempo`, y que
   el parser los consulte.

**Decisión.** Opción 3. Si el verbo no tiene sujeto, se busca la glosa en
`es_pronombre` por `persona` y `numero`. El adverbio de tiempo se registra en la
oración y, al asignar roles, manda sobre la forma verbal («antes ellos visitan»
se genera en pasado). Para los interrogativos: «qué» sin preposición es objeto;
«a quién» y «a + pronombre» son objeto; «quién» y «quiénes» sin preposición son
sujeto. Todo son filas y reglas documentadas, no palabras cableadas.

**Prueba.** `tests/test_generador.nim`: «no aparece un cero espurio…» y las
pruebas de orden; `tests/test_dorados.nim`: «No hablamos», «¿Qué quieren?» y
«Antes ellos visitaron nuestro mundo».

---

## D-018 · 2026-12-02 · Las glosas de varias palabras se reconocen por frase

**Problema.** La corrección del manual 0.8 convierte «teka» en «territorio
reclamado». Es una sola acepción de dos palabras, pero el lexicón del español
tokeniza palabra por palabra. Si se tratara como dos sustantivos, el árbol
tendría dos objetos y el plural se marcaría en el lugar equivocado.

**Opciones.**
1. Agregar «territorio» y «reclamado» como sustantivos independientes.
2. Guardar una regla especial en el parser para esa frase.
3. Buscar la secuencia completa en `acepcion` antes de aceptar un núcleo simple.

**Decisión.** Opción 3. `buscarFrase` prueba las glosas de más palabras a menos,
admite el plural en cada palabra y devuelve `consumidos` para que el cursor
avance la frase entera. La frase sigue siendo una fila de `acepcion`; el plural
se marca una sola vez (`tekaesh`).

**Prueba.** `tests/test_dorados.nim`: «la corrección de la semana 2 no se aplica
a ozh» exige `iresh tekaesh nuthal` en kethari y un rechazo claro en ozh.

---

## D-019 · 2026-12-02 · El validador no reutiliza el generador

**Problema.** Si el validador armara la traducción con las mismas funciones que
el generador, un error de ambos pasaría inadvertido: los dos estarían de
acuerdo en el mismo error. La rúbrica pide una validación independiente.

**Opciones.**
1. Comparar el texto generado con una segunda llamada al generador.
2. Releer la superficie con un analizador propio y comparar contra el árbol.
3. Confiar en que el generador no falla y validar sólo el largo.

**Decisión.** Opción 2. `validador.nim` tiene su propio analizador de superficie:
quita prefijos y sufijos con las reglas de la base, decodifica numerales, separa
partículas y reconstruye raíces. Después exige que cada glosa del árbol aparezca,
que los numerales coincidan, que el tiempo, la negación, el plural, la pregunta y
el orden sean los del árbol. No importa `generador.nim`.

**Prueba.** `tests/test_validador.nim`: nueve pruebas, entre ellas «un plural que
falta en kethari», «el orden SOV roto en kethari» y «un prefijo de pregunta sin
pregunta».

---

## D-020 · 2026-12-02 · Los pares dorados viven fuera del código

**Problema.** La rúbrica pide al menos 30 pares dorados. Si se escriben como
`check` dentro de una prueba, cada oración nueva obliga a recompilar y el
correcto y el esperado quedan mezclados con la lógica del test.

**Opciones.**
1. Una prueba por oración, con el esperado como literal en Nim.
2. Un archivo `tests/dorados/pares.txt` con `español|kethari|ozh` y un lector.
3. Generar los pares con el propio generador y compararlos consigo mismo.

**Decisión.** Opción 2. El archivo tiene 39 pares y 3 rechazos. Cada línea se
traduce con el pipeline completo y se exige coincidencia exacta y validación en
las dos lenguas. La opción 3 sería circular y no probaría nada. Se evitó
«Nosotros enviamos mensajes» porque «enviamos» es presente y pasado a la vez, y
la morfología prefiere el presente mientras la señal del día 1 muestra pasado.

**Prueba.** `tests/test_dorados.nim`: «el corpus tiene al menos 30 pares y 2
rechazos» y «cada par se traduce y se valida en las dos lenguas».

---

## D-021 · 2026-12-02 · La corrección del manual es por lengua

**Problema.** La señal del día 8 trae `CORRECCION|kethari|teka|tierra|territorio
reclamado`, sólo para kethari. La tentación es agregar la misma línea para ozh y
hacer que «mak» también signifique «territorio reclamado». Pero el expediente no
lo dice: la corrección es de la forma kethari, y `mak` sigue significando
«tierra» en ozh.

**Opciones.**
1. Copiar la corrección a ozh para que la frase se traduzca en las dos lenguas.
2. Dejar ozh como está y rechazar la traducción a ozh con un motivo explícito.
3. Inventar una forma ozh nueva.

**Decisión.** Opción 2. El sistema prefiere rechazar antes que suponer. La
traducción a kethari se aprueba y la de ozh queda como parcial, con el motivo
«no hay forma en ozh para «territorio reclamado»». La opción 1 contradice el
expediente; la 3 inventa léxico.

**Prueba.** `tests/test_carga.nim`: «la corrección es sólo de la lengua
corregida»; `tests/test_dorados.nim`: «la corrección de la semana 2 no se aplica
a ozh».
