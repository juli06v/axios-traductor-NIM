## proyecto_axios · traductor español → kethari / ozh (Expediente AX-7).
##
## Interfaz de línea de comandos: inicializar la base, cargar archivos del
## decodificador, consultar una palabra, analizar una oración, traducirla a las
## dos lenguas con su validación independiente y revisar el historial.

import std/[os, strutils]
import db_connector/db_sqlite
import axios/[almacen, arbol, consultas, corrector, espanol, generador, lexico,
             manual, modelo, morfologia, normalizador, parser, rutas, senales,
             validador]

const Ayuda = """
proyecto_axios · traductor español → kethari / ozh (Expediente AX-7)

Uso:
  proyecto_axios inicializar                 crea datos/axios.db y carga el corpus
  proyecto_axios cargar <archivo> [--fecha F] incorpora un archivo del decodificador
  proyecto_axios palabra <término> [--fecha F]  qué sabe el sistema de una palabra
  proyecto_axios analizar "<oración>"      normaliza, tokeniza, corrige y conjuga
  proyecto_axios traducir "<oración>"      traduce a kethari y ozh y valida
  proyecto_axios historial [--desde F]     últimas traducciones guardadas

Opciones:
  --fecha F     fecha ISO (AAAA-MM-DD) para interpretar la vigencia del léxico
  --sin-senales no muestra las señales en la orden «palabra»
  --traza       muestra el paso a paso del generador y del validador
"""

when defined(windows):
  proc setConsoleUtf8() =
    ## Hace que la consola de Windows entienda el UTF-8 de ʔ, ü y las tildes.
    proc setConsoleOutputCP(codepage: uint32): int32
      {.importc: "SetConsoleOutputCP", dynlib: "kernel32.dll".}
    discard setConsoleOutputCP(65001)
else:
  proc setConsoleUtf8() = discard

proc cuenta(n: int, singular, plural: string): string =
  $n & " " & (if n == 1: singular else: plural)

proc resumenTexto(r: ResumenCarga): string =
  var partes: seq[string]
  if r.version.len > 0: partes.add "versión " & r.version
  if r.acepciones > 0: partes.add cuenta(r.acepciones, "acepción", "acepciones")
  if r.formas > 0: partes.add cuenta(r.formas, "forma", "formas")
  if r.numerales > 0: partes.add cuenta(r.numerales, "numeral", "numerales")
  if r.reglas > 0: partes.add cuenta(r.reglas, "regla", "reglas")
  if r.particulas > 0: partes.add cuenta(r.particulas, "partícula", "partículas")
  if r.senales > 0: partes.add cuenta(r.senales, "transmisión", "transmisiones")
  if r.correcciones > 0: partes.add cuenta(r.correcciones, "corrección", "correcciones")
  if partes.len == 0: partes.add "sin novedades"
  result = r.tipo & " · " & r.archivo & ": " & partes.join(", ")
  if r.aviso.len > 0: result.add " (" & r.aviso & ")"

proc abrirExistente(ruta: string): DbConn =
  if not fileExists(ruta):
    quit("No existe la base " & ruta & ". Ejecutá primero: proyecto_axios inicializar",
         QuitFailure)
  abrir(ruta)

# --- Órdenes -----------------------------------------------------------------

proc cmdInicializar(rutaBd: string) =
  let db = abrir(rutaBd)
  migrar(db)
  echo "base de datos: ", rutaBd
  echo resumenTexto(cargarManual(db, rutaManual()))

  let rEspanol = cargarEspanol(db, dirDatos() / "es_morfologia.txt")
  echo "español · ", rEspanol.archivo, ": ", rEspanol.funcionales, " funcionales, ",
       rEspanol.desinencias, " desinencias, ", rEspanol.irregulares,
       " irregulares, ", rEspanol.numerales, " numerales"

  # El corpus de señales se carga tal cual llegó, en orden de semana.
  for archivo in archivosSenales():
    let r = cargarSenales(db, archivo, fecha = hoy())
    echo resumenTexto(r)
    if r.correcciones > 0:
      for fila in db.fastRows(sql"""SELECT idioma, palabra, antes, despues, fecha
                                    FROM correccion ORDER BY id DESC LIMIT ?""",
                              $r.correcciones):
        echo "  corrección " & fila[4] & ": " & fila[0] & " «" & fila[1] &
             "» antes «" & fila[2] & "», ahora «" & fila[3] & "»"
  db.close()
  echo "listo."

proc cmdCargar(rutaBd: string, archivo: string, fecha: string) =
  if not fileExists(archivo):
    let enDatos = dirDatos() / archivo
    if fileExists(enDatos):
      cmdCargar(rutaBd, enDatos, fecha)
      return
    quit("No existe el archivo: " & archivo, QuitFailure)
  let db = abrirExistente(rutaBd)
  migrar(db)

  # El tipo se deduce del contenido: MANUAL|... es un manual,
  # SENAL|... o CORRECCION|... es un archivo del decodificador.
  var tipo = ""
  for linea in lines(archivo):
    let limpia = linea.strip
    if limpia.len == 0 or limpia.startsWith("#"): continue
    tipo = limpia.split('|')[0].strip
    break

  case tipo
  of "MANUAL":
    echo resumenTexto(cargarManual(db, archivo, fecha))
  of "SENAL", "CORRECCION":
    echo resumenTexto(cargarSenales(db, archivo, fecha))
  else:
    quit("No reconozco el formato del archivo " & archivo &
         " (empieza con «" & tipo & "»)", QuitFailure)
  db.close()

proc cmdPalabra(rutaBd, termino, fecha: string, conSenales: bool) =
  let db = abrirExistente(rutaBd)
  echo mostrarPalabra(db, termino, fecha, conSenales)
  db.close()

proc ordinalPersona(p: int): string =
  case p
  of 1: "1ª"
  of 2: "2ª"
  else: "3ª"

proc cmdAnalizar(rutaBd, oracion: string) =
  ## Muestra el pipeline del día 1 completo: normalizar, tokenizar, corregir
  ## y conjugar. Es la orden que se usa en la sustentación para ver la traza.
  let db = abrirExistente(rutaBd)
  let n = normalizar(oracion, db.tablaNumerales())
  echo "normalizado: ", n.texto
  for c in n.cambios:
    echo "  cambio: «", c.antes, "» → «", c.despues, "» (", c.motivo, ")"

  let atomos = analizar(n.texto)
  echo "átomos: ", atomos.len
  for a in atomos:
    let rango = ($a.inicio & ".." & $a.fin).alignLeft(8)
    echo "  ", rango, "  ", descripcion(a.clase).alignLeft(11),
         "  «", a.lexema, "»"

  let correcciones = corregir(atomos, db.vocabulario())
  if correcciones.len == 0:
    echo "ortografía: sin observaciones"
  else:
    for c in correcciones:
      if c.sugerida.len == 0:
        echo "  «", c.original, "»: ", c.motivo
      else:
        echo "  «", c.original, "» → «", c.sugerida, "» (distancia ",
             c.distancia, ")"

  let verbos = db.analizarVerbos(aplicar(atomos, correcciones))
  if verbos.len == 0:
    echo "verbos: ninguno reconocido"
  else:
    for (_, v) in verbos:
      echo "  «", v.forma, "» → ", v.infinitivo, " · ", $v.tiempo, " · ",
           ordinalPersona(v.persona), " ",
           (if v.numero == "pl": "plural" else: "singular"),
           (if v.perifrastico: "  (perífrasis «ir a»)" else: "")
  db.close()

# --- Traducción e historial --------------------------------------------------

proc textoCorrecciones(cs: seq[corrector.Correccion]): string =
  var partes: seq[string]
  for c in cs:
    if c.sugerida.len > 0:
      partes.add c.original & "→" & c.sugerida
    else:
      partes.add c.original & " (sin corrección)"
  partes.join("; ")

proc textoValidacion(v: Validacion): string =
  var lineas: seq[string]
  for h in v.hallazgos:
    lineas.add h.nivel & ": " & h.mensaje
  lineas.join("\n")

proc registrarTraduccion(db: DbConn, original, normalizado, correcciones,
                         resultado, motivo, traza, arbolTexto: string,
                         kethari, ozh: string,
                         vk, vo: string, okK, okO: bool): int =
  db.exec(sql"""INSERT INTO pregunta
                  (fecha, original, normalizado, correcciones, resultado,
                   motivo, traza)
                VALUES (?, ?, ?, ?, ?, ?, ?)""",
          hoy(), original, normalizado, correcciones, resultado, motivo, traza)
  result = parseInt(db.getValue(sql"SELECT last_insert_rowid()"))
  if kethari.len > 0:
    db.exec(sql"""INSERT INTO traduccion
                    (pregunta_id, idioma, texto, arbol, valido, validacion)
                  VALUES (?, 'kethari', ?, ?, ?, ?)""",
            $result, kethari, arbolTexto, (if okK: "1" else: "0"), vk)
  if ozh.len > 0:
    db.exec(sql"""INSERT INTO traduccion
                    (pregunta_id, idioma, texto, arbol, valido, validacion)
                  VALUES (?, 'ozh', ?, ?, ?, ?)""",
            $result, ozh, arbolTexto, (if okO: "1" else: "0"), vo)

proc cmdTraducir(rutaBd, oracion, fecha: string, traza: bool) =
  let db = abrirExistente(rutaBd)
  let n = normalizar(oracion, db.tablaNumerales())
  echo "normalizado: ", n.texto
  if traza:
    for c in n.cambios:
      echo "  cambio: «", c.antes, "» → «", c.despues, "» (", c.motivo, ")"

  let atomos = analizar(n.texto)
  let correcciones = corregir(atomos, db.vocabulario())
  if correcciones.len > 0:
    for c in correcciones:
      if c.sugerida.len > 0:
        echo "  ortografía: «", c.original, "» → «", c.sugerida,
             "» (distancia ", c.distancia, ")"
      else:
        echo "  ortografía: «", c.original, "»: ", c.motivo

  let arreglados = aplicar(atomos, correcciones)
  let f = if fecha.len > 0: fecha else: hoy()

  var arbolTexto = ""
  var trazaTexto: seq[string]
  var kethari, ozh: Traduccion
  var errorK, errorO: string
  var vk, vo: Validacion

  try:
    let o = parsear(db, arreglados)
    arbolTexto = textoArbol(o)
    echo "árbol:"
    echo arbolTexto

    try: kethari = generar(db, o, "kethari", f)
    except CatchableError as e: errorK = e.msg
    try: ozh = generar(db, o, "ozh", f)
    except CatchableError as e: errorO = e.msg

    trazaTexto.add "— kethari —"
    if errorK.len == 0:
      trazaTexto.add kethari.traza
      vk = validar(db, "kethari", kethari.texto, o, f)
      trazaTexto.add textoValidacion(vk)
    else:
      trazaTexto.add "error: " & errorK

    trazaTexto.add "— ozh —"
    if errorO.len == 0:
      trazaTexto.add ozh.traza
      vo = validar(db, "ozh", ozh.texto, o, f)
      trazaTexto.add textoValidacion(vo)
    else:
      trazaTexto.add "error: " & errorO
  except CatchableError as e:
    echo "rechazo: ", e.msg
    discard registrarTraduccion(db, oracion, n.texto,
                                textoCorrecciones(correcciones),
                                "rechazado", e.msg, "", "", "", "", "", "",
                                false, false)
    db.close()
    return

  if traza:
    for linea in trazaTexto:
      echo "  ", linea

  echo ""
  if errorK.len == 0:
    echo "kethari: ", kethari.texto
    if vk.valido:
      echo "  validación: OK"
    else:
      for h in vk.hallazgos:
        if h.nivel == "error": echo "  validación: ERROR · ", h.mensaje
  else:
    echo "kethari: (no se pudo generar) ", errorK

  if errorO.len == 0:
    echo "ozh:     ", ozh.texto
    if vo.valido:
      echo "  validación: OK"
    else:
      for h in vo.hallazgos:
        if h.nivel == "error": echo "  validación: ERROR · ", h.mensaje
  else:
    echo "ozh:     (no se pudo generar) ", errorO

  let resultado =
    if errorK.len == 0 and errorO.len == 0: "traducido"
    elif errorK.len == 0 or errorO.len == 0: "parcial"
    else: "rechazado"
  var motivo: seq[string]
  if errorK.len > 0: motivo.add "kethari: " & errorK
  if errorO.len > 0: motivo.add "ozh: " & errorO

  let id = registrarTraduccion(
    db, oracion, n.texto, textoCorrecciones(correcciones),
    resultado, motivo.join(" | "), trazaTexto.join("\n"), arbolTexto,
    kethari.texto, ozh.texto, textoValidacion(vk), textoValidacion(vo),
    errorK.len == 0 and vk.valido, errorO.len == 0 and vo.valido)
  if traza:
    echo ""
    echo "guardado en el historial: pregunta ", id, " (", resultado, ")"
  db.close()

proc cmdHistorial(rutaBd, desde: string) =
  let db = abrirExistente(rutaBd)
  let filas = db.getAllRows(sql"""
      SELECT id, fecha, original, resultado, motivo
      FROM pregunta
      WHERE ? = '' OR fecha >= ?
      ORDER BY id DESC LIMIT 20""", desde, desde)
  if filas.len == 0:
    echo "No hay traducciones guardadas."
    db.close()
    return
  for fila in filas:
    echo "[" & fila[0] & "] " & fila[1] & " · " & fila[3]
    echo "  español: " & fila[2]
    if fila[4].len > 0: echo "  motivo:  " & fila[4]
    for t in db.fastRows(sql"""
        SELECT idioma, texto, valido, validacion FROM traduccion
        WHERE pregunta_id = ? ORDER BY id""", fila[0]):
      let estado = if t[2] == "1": "OK" else: "con observaciones"
      echo "  " & t[0].alignLeft(8) & ": " & t[1] & "  [" & estado & "]"
      if t[2] != "1":
        for linea in t[3].splitLines:
          if linea.startsWith("error:"): echo "    " & linea
    echo ""
  db.close()

# --- Arranque ----------------------------------------------------------------

proc main() =
  setConsoleUtf8()
  var args = commandLineParams()
  var fecha = ""
  var conSenales = true
  var traza = false
  var limpios: seq[string]
  var i = 0
  while i < args.len:
    case args[i]
    of "--fecha":
      if i + 1 >= args.len: quit("--fecha necesita una fecha AAAA-MM-DD", QuitFailure)
      fecha = args[i + 1]
      inc i
    of "--desde":
      if i + 1 >= args.len: quit("--desde necesita una fecha AAAA-MM-DD", QuitFailure)
      fecha = args[i + 1]
      inc i
    of "--sin-senales": conSenales = false
    of "--traza": traza = true
    of "-h", "--ayuda", "ayuda": limpios.add "ayuda"
    else: limpios.add args[i]
    inc i

  let rutaBd = if getEnv("AXIOS_DB").len > 0: getEnv("AXIOS_DB") else: rutaBd()

  if limpios.len == 0:
    echo Ayuda
    return

  try:
    case limpios[0]
    of "inicializar": cmdInicializar(rutaBd)
    of "cargar":
      if limpios.len < 2: quit("cargar necesita un archivo", QuitFailure)
      cmdCargar(rutaBd, limpios[1], fecha)
    of "palabra":
      if limpios.len < 2: quit("palabra necesita un término", QuitFailure)
      cmdPalabra(rutaBd, limpios[1 .. ^1].join(" "), fecha, conSenales)
    of "analizar":
      if limpios.len < 2: quit("analizar necesita una oración entre comillas", QuitFailure)
      cmdAnalizar(rutaBd, limpios[1 .. ^1].join(" "))
    of "traducir":
      if limpios.len < 2: quit("traducir necesita una oración entre comillas", QuitFailure)
      cmdTraducir(rutaBd, limpios[1 .. ^1].join(" "), fecha, traza)
    of "historial":
      cmdHistorial(rutaBd, fecha)
    of "ayuda", "-h", "--ayuda":
      echo Ayuda
    else:
      quit("Orden desconocida: " & limpios[0] & "\n\n" & Ayuda, QuitFailure)
  except CatchableError as e:
    quit("error: " & e.msg, QuitFailure)

when isMainModule:
  main()
