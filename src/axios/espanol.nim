## Léxico y morfología del español, cargados desde datos/es_morfologia.txt.
##
## Nada de esto vive en el código: la carga lee el archivo y llena cuatro
## tablas. Las consultas de acá son las que usan el normalizador (números en
## letras), el corrector (vocabulario) y la morfología (desinencias).

import std/[os, strutils, sets, tables]
import db_connector/db_sqlite
import almacen, corpus

type
  ResumenEspanol* = object
    archivo*: string
    funcionales*: int
    desinencias*: int
    irregulares*: int
    numerales*: int

  Desinencia* = object
    conjugacion*: string
    tiempo*: string
    persona*: int
    numero*: string
    sufijo*: string

  Irregular* = object
    forma*: string
    infinitivo*: string
    tiempo*: string
    persona*: int
    numero*: string

proc cargarEspanol*(db: DbConn, ruta: string): ResumenEspanol =
  ## Idempotente: se puede correr en cada `inicializar`.
  let lineas = leerCorpus(ruta)
  result.archivo = ruta.extractFilename

  transaccion(db):
    for l in lineas:
      case l.tipo
      of "FUNCIONAL":
        db.exec(sql"""INSERT INTO es_funcional(palabra, clase) VALUES (?, ?)
                      ON CONFLICT(palabra) DO UPDATE SET clase = excluded.clase""",
                l.campo(1, true), l.campo(2, true))
        inc result.funcionales
      of "CLITICO":
        db.exec(sql"""INSERT INTO es_clitico(palabra) VALUES (?)
                      ON CONFLICT(palabra) DO NOTHING""",
                l.campo(1, true))
        inc result.funcionales
      of "DESINENCIA":
        db.exec(sql"""INSERT INTO es_desinencia
                        (conjugacion, tiempo, persona, numero, sufijo)
                      VALUES (?, ?, ?, ?, ?)
                      ON CONFLICT(conjugacion, tiempo, persona, numero)
                      DO UPDATE SET sufijo = excluded.sufijo""",
                l.campo(1, true), l.campo(2, true), l.campo(3, true),
                l.campo(4, true), l.campo(5))
        inc result.desinencias
      of "IRREGULAR":
        db.exec(sql"""INSERT INTO es_irregular
                        (forma, infinitivo, tiempo, persona, numero)
                      VALUES (?, ?, ?, ?, ?)
                      ON CONFLICT(forma) DO UPDATE SET
                        infinitivo = excluded.infinitivo,
                        tiempo = excluded.tiempo,
                        persona = excluded.persona,
                        numero = excluded.numero""",
                l.campo(1, true), l.campo(2, true), l.campo(3, true),
                l.campo(4, true), l.campo(5, true))
        inc result.irregulares
      of "NUMERALPAL":
        db.exec(sql"""INSERT INTO es_numeral_palabra(palabra, valor, tipo)
                      VALUES (?, ?, ?)
                      ON CONFLICT(palabra) DO UPDATE SET
                        valor = excluded.valor, tipo = excluded.tipo""",
                l.campo(1, true), l.campo(2, true), l.campo(3))
        inc result.numerales
      of "ALIAS":
        db.exec(sql"""INSERT INTO es_alias(palabra, canonica) VALUES (?, ?)
                      ON CONFLICT(palabra) DO UPDATE SET
                        canonica = excluded.canonica""",
                l.campo(1, true), l.campo(2, true))
      of "POSESIVO":
        db.exec(sql"""INSERT INTO es_posesivo(palabra, glosa) VALUES (?, ?)
                      ON CONFLICT(palabra) DO UPDATE SET
                        glosa = excluded.glosa""",
                l.campo(1, true), l.campo(2, true))
      of "PRONOMBRE":
        db.exec(sql"""INSERT INTO es_pronombre(persona, numero, glosa)
                      VALUES (?, ?, ?)
                      ON CONFLICT(persona, numero) DO UPDATE SET
                        glosa = excluded.glosa""",
                l.campo(1, true), l.campo(2, true), l.campo(3, true))
      of "ADVERBIOTIEMPO":
        db.exec(sql"""INSERT INTO es_adverbio_tiempo(palabra, tiempo)
                      VALUES (?, ?)
                      ON CONFLICT(palabra) DO UPDATE SET
                        tiempo = excluded.tiempo""",
                l.campo(1, true), l.campo(2, true))
      else:
        discard

# --- Consultas ---------------------------------------------------------------

proc tablaNumerales*(db: DbConn): Table[string, int] =
  result = initTable[string, int]()
  for fila in db.fastRows(sql"SELECT palabra, valor FROM es_numeral_palabra"):
    result[fila[0]] = parseInt(fila[1])

proc funcionales*(db: DbConn): HashSet[string] =
  result = initHashSet[string]()
  for fila in db.fastRows(sql"SELECT palabra FROM es_funcional"):
    result.incl fila[0]

proc cliticos*(db: DbConn): HashSet[string] =
  ## Pronombres átonos que el parser salta: se apoyan en el verbo.
  result = initHashSet[string]()
  for fila in db.fastRows(sql"SELECT palabra FROM es_clitico"):
    result.incl fila[0]

proc vocabulario*(db: DbConn): HashSet[string] =
  ## Todo lo que el corrector considera «palabra conocida»: las glosas del
  ## manual (descompuestas si son de varias palabras), sus plurales regulares,
  ## las funcionales y los numerales escritos con letras.
  result = initHashSet[string]()
  for fila in db.fastRows(sql"SELECT es FROM acepcion"):
    for palabra in fila[0].splitWhitespace:
      result.incl palabra
  # Plurales regulares de los sustantivos, para no «corregir» una forma válida.
  for fila in db.fastRows(sql"""
      SELECT DISTINCT a.es FROM acepcion a
      JOIN forma f ON f.acepcion_id = a.id
      JOIN clase c ON c.codigo = f.clase
      WHERE c.admite_plural = 1"""):
    # Una glosa de varias palabras («territorio reclamado») pluraliza cada
    # palabra por separado: territorios reclamados.
    for g in fila[0].splitWhitespace:
      if g.endsWith("z"):
        result.incl g[0 ..< g.len - 1] & "ces"
      elif g.endsWith("a") or g.endsWith("e") or g.endsWith("i") or
           g.endsWith("o") or g.endsWith("u") or g.endsWith("á") or
           g.endsWith("é") or g.endsWith("í") or g.endsWith("ó") or g.endsWith("ú"):
        result.incl g & "s"
      else:
        result.incl g & "es"
  for fila in db.fastRows(sql"SELECT palabra FROM es_funcional"):
    result.incl fila[0]
  for fila in db.fastRows(sql"SELECT palabra FROM es_clitico"):
    result.incl fila[0]
  for fila in db.fastRows(sql"SELECT palabra FROM es_numeral_palabra"):
    result.incl fila[0]

  # Formas conjugadas regulares de los verbos del manual. Sin esto, el
  # corrector confunde «hablan» o «visitaron» con errores de ortografía y las
  # reemplaza por el infinitivo antes de que el parser pueda analizarlas.
  var infinitivos: seq[string]
  for fila in db.fastRows(sql"""
      SELECT DISTINCT a.es FROM forma f
        JOIN acepcion a ON a.id = f.acepcion_id
      WHERE f.clase = 'verbo'"""):
    infinitivos.add fila[0]
  for fila in db.fastRows(sql"""
      SELECT conjugacion, tiempo, sufijo FROM es_desinencia"""):
    let conjugacion = fila[0]
    let tiempo = fila[1]
    let sufijo = fila[2]
    for infinitivo in infinitivos:
      if not infinitivo.endsWith(conjugacion): continue
      if tiempo == "futuro":
        result.incl infinitivo & sufijo
      elif infinitivo.len > 2:
        result.incl infinitivo[0 ..< infinitivo.len - 2] & sufijo
  for fila in db.fastRows(sql"SELECT forma FROM es_irregular"):
    result.incl fila[0]

proc esVerbo*(db: DbConn, infinitivo: string): bool =
  db.getValue(sql"""
      SELECT 1 FROM forma f JOIN acepcion a ON a.id = f.acepcion_id
      WHERE a.es = ? COLLATE NOCASE AND f.clase = 'verbo' LIMIT 1""",
      infinitivo).len > 0

proc esInfinitivo*(db: DbConn, palabra: string): bool =
  (palabra.endsWith("ar") or palabra.endsWith("er") or palabra.endsWith("ir")) and
    db.esVerbo(palabra)

proc desinencias*(db: DbConn): seq[Desinencia] =
  ## Orden pensado para desempatar: el presente va primero porque es la forma
  ## no marcada (hablamos = presente antes que pasado).
  for fila in db.fastRows(sql"""
      SELECT conjugacion, tiempo, persona, numero, sufijo FROM es_desinencia
      ORDER BY CASE tiempo WHEN 'presente' THEN 1 WHEN 'pasado' THEN 2 ELSE 3 END,
               LENGTH(sufijo) DESC"""):
    result.add Desinencia(conjugacion: fila[0], tiempo: fila[1],
                          persona: parseInt(fila[2]), numero: fila[3],
                          sufijo: fila[4])

proc irregulares*(db: DbConn): seq[Irregular] =
  for fila in db.fastRows(sql"""
      SELECT forma, infinitivo, tiempo, persona, numero FROM es_irregular"""):
    result.add Irregular(forma: fila[0], infinitivo: fila[1], tiempo: fila[2],
                         persona: parseInt(fila[3]), numero: fila[4])
