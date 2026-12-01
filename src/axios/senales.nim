## Carga de archivos de señales y de correcciones del manual.
##
## Un archivo de señales puede traer:
##   SENAL|dia|voz|transcripcion|salida
##   CORRECCION|lengua|palabra|significado anterior|significado nuevo
##
## Las correcciones no borran nada: cierran la vigencia de la forma anterior
## y abren una nueva con el significado corregido. Así se puede responder
## qué significaba una palabra en una fecha dada.

import std/[strutils, os]
import db_connector/db_sqlite
import modelo, almacen, corpus

proc correccionAplicada(db: DbConn, idioma, palabra, antes, despues: string): bool =
  db.getValue(sql"""SELECT 1 FROM correccion
                    WHERE idioma = ? AND palabra = ? AND antes = ? AND despues = ?""",
              idioma, palabra, antes, despues).len > 0

proc aplicarCorreccion(db: DbConn, l: Linea, fecha, archivo: string) =
  let idioma = l.campo(1, obligatorio = true)
  let palabra = l.campo(2, obligatorio = true)
  let antes = l.campo(3, obligatorio = true)
  let despues = l.campo(4, obligatorio = true)

  if idioma notin ["kethari", "ozh"]:
    raise newException(ErrorCorpus,
      "línea " & $l.numero & ": lengua desconocida «" & idioma & "»")

  # Buscamos las formas vigentes que hoy significan «antes».
  var vigentes: seq[int]
  for fila in db.fastRows(sql"""
      SELECT f.id FROM forma f
        JOIN acepcion a ON a.id = f.acepcion_id
      WHERE f.idioma = ? AND f.palabra = ? AND a.es = ? AND f.hasta IS NULL""",
      idioma, palabra, antes):
    vigentes.add parseInt(fila[0])

  if vigentes.len == 0:
    raise newException(ErrorCorpus,
      "línea " & $l.numero & ": «" & palabra & "» (" & idioma &
      ") no tiene el significado vigente «" & antes & "»")

  for id in vigentes:
    db.exec(sql"UPDATE forma SET hasta = ? WHERE id = ?", fecha, $id)

  let acepcionId = asegurarAcepcion(db, despues)
  discard insertarForma(db, acepcionId, idioma, palabra, "sustantivo",
                        "corregido por " & archivo, fecha,
                        "corrección " & archivo)

  db.exec(sql"""INSERT INTO correccion(fecha, idioma, palabra, antes, despues, archivo)
                VALUES (?, ?, ?, ?, ?, ?)""",
          fecha, idioma, palabra, antes, despues, archivo)

proc cargarSenales*(db: DbConn, ruta: string, fecha: string = ""): ResumenCarga =
  ## Incorpora señales y correcciones. Es idempotente: volver a cargar el
  ## mismo archivo no duplica señales ni reaplica correcciones.
  let lineas = leerCorpus(ruta)
  let archivo = extractFilename(ruta)
  let f = if fecha.len > 0: fecha else: hoy()

  result.tipo = "señales"
  result.archivo = archivo

  transaccion(db):
    var manualCorreccion = 0
    for l in lineas:
      case l.tipo
      of "SENAL":
        db.exec(sql"""INSERT OR IGNORE INTO senal
                        (dia, voz, transcripcion, salida, archivo, cargado_en)
                      VALUES (?, ?, ?, ?, ?, ?)""",
                l.campo(1, true), l.campo(2, true), l.campo(3), l.campo(4),
                archivo, ahora())
        if cambios(db) == 1: inc result.senales
      of "CORRECCION":
        let yaEsta = correccionAplicada(db, l.campo(1), l.campo(2),
                                        l.campo(3), l.campo(4))
        if yaEsta: continue
        if manualCorreccion == 0:
          # Toda corrección abre una versión nueva del manual.
          result.version = siguienteVersion(db)
          manualCorreccion = registrarManual(db, result.version, f, archivo)
        aplicarCorreccion(db, l, f, archivo)
        inc result.correcciones
      else:
        discard  # tipos desconocidos se ignoran: el decodificador sigue aprendiendo
