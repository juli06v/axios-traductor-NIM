## Consultas sobre el conocimiento acumulado: qué sabe el sistema de una
## palabra, y decodificación de numerales leyendo los datos de la base.

import std/[strutils, sequtils]
import db_connector/db_sqlite
import modelo, almacen

# --- Formas y significados ---------------------------------------------------

proc formasDePalabra*(db: DbConn, palabra: string): seq[Forma] =
  for fila in db.fastRows(sql"""
      SELECT f.id, f.idioma, f.palabra, a.es, f.clase, f.nota, f.preferida,
             f.desde, COALESCE(f.hasta, ''), f.origen
      FROM forma f JOIN acepcion a ON a.id = f.acepcion_id
      WHERE f.palabra = ? COLLATE NOCASE
      ORDER BY f.idioma, f.desde""", palabra):
    result.add Forma(id: parseInt(fila[0]), idioma: fila[1], palabra: fila[2],
                     glosa: fila[3], clase: fila[4], nota: fila[5],
                     preferida: fila[6] == "1", desde: fila[7], hasta: fila[8],
                     origen: fila[9])

proc formasDeGlosa*(db: DbConn, glosa: string): seq[Forma] =
  for fila in db.fastRows(sql"""
      SELECT f.id, f.idioma, f.palabra, a.es, f.clase, f.nota, f.preferida,
             f.desde, COALESCE(f.hasta, ''), f.origen
      FROM forma f JOIN acepcion a ON a.id = f.acepcion_id
      WHERE a.es = ? COLLATE NOCASE
      ORDER BY f.idioma, f.desde""", glosa):
    result.add Forma(id: parseInt(fila[0]), idioma: fila[1], palabra: fila[2],
                     glosa: fila[3], clase: fila[4], nota: fila[5],
                     preferida: fila[6] == "1", desde: fila[7], hasta: fila[8],
                     origen: fila[9])

proc glosaVigente*(db: DbConn, idioma, palabra, fecha: string): string =
  ## Qué significaba `palabra` en `idioma` en la fecha dada ("" si nada).
  db.getValue(sql"""
      SELECT a.es FROM forma f JOIN acepcion a ON a.id = f.acepcion_id
      WHERE f.idioma = ? AND f.palabra = ? COLLATE NOCASE
        AND f.desde <= ? AND (f.hasta IS NULL OR ? < f.hasta)
      ORDER BY f.desde DESC LIMIT 1""", idioma, palabra, fecha, fecha)

proc formaVigente*(db: DbConn, idioma, glosa, fecha: string): string =
  ## Qué palabra usa `idioma` para decir `glosa` en la fecha dada ("" si nada).
  ## Si la glosa tiene varias formas, gana la marcada como preferida.
  db.getValue(sql"""
      SELECT f.palabra FROM forma f JOIN acepcion a ON a.id = f.acepcion_id
      WHERE f.idioma = ? AND a.es = ? COLLATE NOCASE
        AND f.desde <= ? AND (f.hasta IS NULL OR ? < f.hasta)
      ORDER BY f.preferida DESC, f.id DESC LIMIT 1""", idioma, glosa, fecha, fecha)

proc canonica*(db: DbConn, palabra: string): string =
  ## Forma canónica de una variante léxica. «cuántas» -> «cuántos».
  result = db.getValue(sql"SELECT canonica FROM es_alias WHERE palabra = ?", palabra)
  if result.len == 0: result = palabra

proc glosaPosesivo*(db: DbConn, palabra: string): string =
  ## Glosa del pronombre que aporta la forma del posesivo. «mi» -> «yo».
  db.getValue(sql"SELECT glosa FROM es_posesivo WHERE palabra = ?", palabra)

proc pronombreSujeto*(db: DbConn, persona: int, numero: string): string =
  ## Pronombre que corresponde a la persona y número del verbo. Se usa cuando
  ## el español omite el sujeto (pro-drop).
  db.getValue(sql"""SELECT glosa FROM es_pronombre
                    WHERE persona = ? AND numero = ?""", $persona, numero)

proc tiempoDeAdverbio*(db: DbConn, palabra: string): string =
  ## Tiempo que fuerza un adverbio («antes» -> pasado). "" si no lo fuerza.
  db.getValue(sql"SELECT tiempo FROM es_adverbio_tiempo WHERE palabra = ?",
              palabra)

proc variantes*(db: DbConn, idioma, palabra, fecha: string): seq[string] =
  ## Todas las palabras vigentes que comparten glosa con `palabra`
  ## (por ejemplo anul / anir para «nosotros»).
  let glosa = glosaVigente(db, idioma, palabra, fecha)
  if glosa.len == 0: return @[]
  for fila in db.fastRows(sql"""
      SELECT f.palabra FROM forma f JOIN acepcion a ON a.id = f.acepcion_id
      WHERE f.idioma = ? AND a.es = ?
        AND f.desde <= ? AND (f.hasta IS NULL OR ? < f.hasta)""",
      idioma, glosa, fecha, fecha):
    if fila[0] != palabra: result.add fila[0]

proc senalesCon*(db: DbConn, termino: string): seq[Senal] =
  ## Señales donde aparece el término, admitiendo prefijos y sufijos
  ## (tekaesh, salok, nukorok). Es una ayuda de consulta, no una prueba.
  let buscado = termino.toLowerAscii
  for fila in db.fastRows(sql"""
      SELECT dia, voz, transcripcion, salida, archivo
      FROM senal ORDER BY dia, voz"""):
    let trans = fila[2]
    var encontrada = false
    for token in trans.splitWhitespace:
      if token.toLowerAscii.contains(buscado):
        encontrada = true
        break
    if encontrada:
      result.add Senal(dia: parseInt(fila[0]), voz: fila[1], transcripcion: trans,
                       salida: fila[3], archivo: fila[4])

# --- Numerales ---------------------------------------------------------------

proc digitoValor(db: DbConn, idioma, glifo: string): int =
  ## Valor del glifo según la tabla `numeral`. -1 si no existe.
  for fila in db.fastRows(sql"SELECT valor, kethari, ozh FROM numeral"):
    let palabra = if idioma == "kethari": fila[1] else: fila[2]
    if palabra.len > 0 and palabra == glifo:
      return parseInt(fila[0])
  -1

proc baseNumerica*(db: DbConn, idioma: string): int =
  db.reglaInt(idioma & ".base_numerica", 10)

proc decodificarNumeral*(db: DbConn, idioma, texto: string): int =
  ## Convierte una cadena de cifras encadenadas con guiones al valor que
  ## representa, usando la base y los glifos de la base de datos.
  ##   kethari "ra-sel"  -> 15   (2*6 + 3)
  ##   kethari "mok-ra"  -> 26   (4*6 + 2)
  ##   kethari "ti-vo"   -> 6    (1*6 + 0)
  ##   ozh     "ois-ulo" -> 15   (1*10 + 5)
  ## Devuelve -1 si algún glifo no está en la tabla de numerales.
  if texto.len == 0: return -1
  let base = baseNumerica(db, idioma)
  if base < 2: return -1
  var valor = 0
  for parte in texto.split('-'):
    let digito = digitoValor(db, idioma, parte)
    if digito < 0 or digito >= base: return -1
    valor = valor * base + digito
  valor

# --- Presentación de `palabra <término>` -------------------------------------

proc mostrarPalabra*(db: DbConn, termino: string, fecha: string = "",
                     conSenales = true): string =
  let f = if fecha.len > 0: fecha else: hoy()
  var lineas: seq[string]

  let comoPalabra = formasDePalabra(db, termino)
  let comoGlosa = formasDeGlosa(db, termino)

  if comoPalabra.len == 0 and comoGlosa.len == 0:
    return "No hay nada registrado sobre «" & termino & "»."

  # 1) Si el término es una palabra extranjera: contamos su historia.
  var vistas: seq[string]
  for forma in comoPalabra:
    let clave = forma.idioma & "/" & forma.palabra
    if clave in vistas: continue
    vistas.add clave
    lineas.add ""
    lineas.add forma.idioma & " · " & forma.palabra
    for h in comoPalabra.filterIt(it.idioma == forma.idioma and it.palabra == forma.palabra):
      let marca =
        if h.vigente(f): "vigente"
        elif h.desde > f: "posterior"   # todavía no regía en la fecha consultada
        else: "caducó"
      let sugerida = if h.preferida: "  ← forma preferida para generar" else: ""
      lineas.add "  " & marca & " (" & h.periodo & "): " & h.glosa &
                 "  [" & h.clase & "]" & sugerida
      if h.nota.len > 0: lineas.add "    nota: " & h.nota
    let otras = variantes(db, forma.idioma, forma.palabra, f)
    if otras.len > 0:
      lineas.add "  variantes vigentes con el mismo significado: " & otras.join(" / ")

  # 2) Si el término es una glosa española: qué palabra usa cada lengua.
  if comoGlosa.len > 0:
    lineas.add ""
    lineas.add "español · " & termino
    for idioma in ["kethari", "ozh"]:
      let forma = formaVigente(db, idioma, termino, f)
      if forma.len > 0:
        lineas.add "  " & idioma.alignLeft(8) & ": " & forma
        let otras = variantes(db, idioma, forma, f)
        if otras.len > 0:
          lineas.add "  " & " ".repeat(8) & "  también: " & otras.join(" / ")
      else:
        lineas.add "  " & idioma.alignLeft(8) & ": (sin forma vigente)"
    let caducadas = comoGlosa.filterIt(it.hasta.len > 0 and it.hasta <= f)
    for h in caducadas:
      lineas.add "  antes " & h.idioma & " decía «" & h.palabra & "» (" &
                 h.periodo & ")"

  # 3) Señales donde aparece.
  if conSenales:
    let apariciones = senalesCon(db, termino)
    if apariciones.len > 0:
      lineas.add ""
      lineas.add "señales que lo contienen:"
      for s in apariciones:
        lineas.add "  día " & $s.dia & " · " & s.voz & " · " & s.transcripcion
        if s.salida.len > 0: lineas.add "    → " & s.salida

  lineas.join("\n")
