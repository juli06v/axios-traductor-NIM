## Carga del manual de decodificación (léxico, números, reglas y partículas).

import std/[sets, os]
import db_connector/db_sqlite
import modelo, almacen, corpus

proc cargarManual*(db: DbConn, ruta: string, fecha: string = ""): ResumenCarga =
  ## Incorpora un archivo de manual. Es idempotente por número de versión:
  ## si la versión ya está cargada no hace nada.
  let lineas = leerCorpus(ruta)
  var version = ""
  var fechaManual = fecha
  for l in lineas:
    if l.tipo == "MANUAL":
      version = l.campo(1, obligatorio = true)
      if fechaManual.len == 0:
        fechaManual = l.campo(2, obligatorio = true)
  if version.len == 0:
    raise newException(ErrorCorpus,
      "el archivo no declara la línea MANUAL|version|fecha: " & ruta)
  if fechaManual.len == 0:
    fechaManual = hoy()

  result.tipo = "manual"
  result.archivo = extractFilename(ruta)
  result.version = version

  if versionCargada(db, version):
    result.aviso = "la versión " & version & " ya estaba cargada"
    return

  transaccion(db):
    let manualId = registrarManual(db, version, fechaManual, extractFilename(ruta))
    let origen = "manual " & version

    # 1) clases primero: las formas las referencian.
    for l in lineas:
      if l.tipo != "CLASE": continue
      db.exec(sql"""INSERT OR IGNORE INTO clase(codigo, descripcion, admite_plural)
                    VALUES (?, ?, ?)""",
              l.campo(1, true), l.campo(2, true),
              (if l.campo(3) == "1": "1" else: "0"))

    # 2) léxico
    var glosasVistas = initHashSet[string]()
    for l in lineas:
      if l.tipo != "LEX": continue
      let glosa = l.campo(1, true)
      let acepcionId = asegurarAcepcion(db, glosa)
      if glosa notin glosasVistas:
        glosasVistas.incl glosa
        inc result.acepciones
      let preferida = l.campo(6) == "1"
      if insertarForma(db, acepcionId, "kethari", l.campo(2), l.campo(4, true),
                       l.campo(5), fechaManual, origen, preferida):
        inc result.formas
      if insertarForma(db, acepcionId, "ozh", l.campo(3), l.campo(4, true),
                       l.campo(5), fechaManual, origen, preferida):
        inc result.formas

    # 3) números
    for l in lineas:
      if l.tipo != "NUM": continue
      db.exec(sql"""INSERT INTO numeral(valor, kethari, ozh) VALUES (?, ?, ?)
                    ON CONFLICT(valor) DO UPDATE SET
                      kethari = excluded.kethari, ozh = excluded.ozh""",
              l.campo(1, true), l.campo(2), l.campo(3))
      inc result.numerales

    # 4) reglas gramaticales
    for l in lineas:
      if l.tipo != "REGLA": continue
      db.exec(sql"""INSERT INTO regla(clave, valor, nota) VALUES (?, ?, ?)
                    ON CONFLICT(clave) DO UPDATE SET
                      valor = excluded.valor, nota = excluded.nota""",
              l.campo(1, true), l.campo(2), l.campo(3))
      inc result.reglas

    # 5) partículas
    for l in lineas:
      if l.tipo != "PARTICULA": continue
      db.exec(sql"""INSERT INTO particula(idioma, palabra, funcion, nota)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(idioma, palabra) DO UPDATE SET
                      funcion = excluded.funcion, nota = excluded.nota""",
              l.campo(1, true), l.campo(2, true), l.campo(3), l.campo(4))
      inc result.particulas

    discard manualId
