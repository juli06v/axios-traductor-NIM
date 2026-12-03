## Almacén: apertura de la base SQLite, esquema y operaciones comunes.
##
## El esquema completo del sistema vive acá porque es estructura, no léxico:
## las palabras, las reglas y las señales entran por archivos (datos/).

import std/[os, strutils, times]
import db_connector/db_sqlite


const VersionEsquema* = 1

const Esquema = [
  """CREATE TABLE IF NOT EXISTS meta (
       clave TEXT PRIMARY KEY,
       valor TEXT NOT NULL)""",

  """CREATE TABLE IF NOT EXISTS idioma (
       codigo TEXT PRIMARY KEY,
       nombre TEXT NOT NULL)""",

  """CREATE TABLE IF NOT EXISTS clase (
       codigo         TEXT PRIMARY KEY,
       descripcion    TEXT NOT NULL,
       admite_plural  INTEGER NOT NULL DEFAULT 0)""",

  # Cada versión del manual que se ha cargado (0.7, 0.8, ...).
  """CREATE TABLE IF NOT EXISTS manual (
       id          INTEGER PRIMARY KEY AUTOINCREMENT,
       version     TEXT NOT NULL UNIQUE,
       fecha       TEXT NOT NULL,
       archivo     TEXT NOT NULL,
       cargado_en  TEXT NOT NULL)""",

  # Significado en español. Una glosa puede ser de varias palabras
  # ("territorio reclamado").
  """CREATE TABLE IF NOT EXISTS acepcion (
       id  INTEGER PRIMARY KEY AUTOINCREMENT,
       es  TEXT NOT NULL UNIQUE)""",

  # Forma de una acepción en una lengua, con su ventana de vigencia.
  # Es la tabla que responde "¿qué significaba esta palabra el día X?".
  """CREATE TABLE IF NOT EXISTS forma (
       id           INTEGER PRIMARY KEY AUTOINCREMENT,
       acepcion_id  INTEGER NOT NULL REFERENCES acepcion(id),
       idioma       TEXT NOT NULL REFERENCES idioma(codigo),
       palabra      TEXT NOT NULL,
       clase        TEXT NOT NULL REFERENCES clase(codigo),
       nota         TEXT NOT NULL DEFAULT '',
       preferida    INTEGER NOT NULL DEFAULT 0,
       desde        TEXT NOT NULL,
       hasta        TEXT,
       origen       TEXT NOT NULL)""",

  """CREATE UNIQUE INDEX IF NOT EXISTS forma_unica
       ON forma(acepcion_id, idioma, palabra, desde)""",
  """CREATE INDEX IF NOT EXISTS forma_palabra ON forma(idioma, palabra)""",

  """CREATE TABLE IF NOT EXISTS numeral (
       valor    INTEGER PRIMARY KEY,
       kethari  TEXT NOT NULL DEFAULT '',
       ozh      TEXT NOT NULL DEFAULT '')""",

  """CREATE TABLE IF NOT EXISTS regla (
       clave  TEXT PRIMARY KEY,
       valor  TEXT NOT NULL,
       nota   TEXT NOT NULL DEFAULT '')""",

  """CREATE TABLE IF NOT EXISTS particula (
       idioma   TEXT NOT NULL REFERENCES idioma(codigo),
       palabra  TEXT NOT NULL,
       funcion  TEXT NOT NULL,
       nota     TEXT NOT NULL DEFAULT '',
       PRIMARY KEY (idioma, palabra))""",

  # --- Español: palabras funcionales, desinencias, irregulares y números ----
  # Todo entra desde datos/es_morfologia.txt; el código sólo consulta.

  """CREATE TABLE IF NOT EXISTS es_funcional (
       palabra  TEXT PRIMARY KEY,
       clase    TEXT NOT NULL)""",

  # Pronombres átonos. Se separan de `es_funcional` porque «la», «lo», «los» y
  # «las» son también artículos: la misma palabra necesita dos lecturas y el
  # parser elige según lo que venga después.
  """CREATE TABLE IF NOT EXISTS es_clitico (
       palabra  TEXT PRIMARY KEY)""",

  """CREATE TABLE IF NOT EXISTS es_desinencia (
       conjugacion  TEXT NOT NULL,
       tiempo       TEXT NOT NULL,
       persona      INTEGER NOT NULL,
       numero       TEXT NOT NULL,
       sufijo       TEXT NOT NULL,
       PRIMARY KEY (conjugacion, tiempo, persona, numero))""",

  """CREATE TABLE IF NOT EXISTS es_irregular (
       forma       TEXT PRIMARY KEY,
       infinitivo  TEXT NOT NULL,
       tiempo      TEXT NOT NULL,
       persona     INTEGER NOT NULL,
       numero      TEXT NOT NULL)""",

  """CREATE TABLE IF NOT EXISTS es_numeral_palabra (
       palabra  TEXT PRIMARY KEY,
       valor    INTEGER NOT NULL,
       tipo     TEXT NOT NULL)""",

  # Variantes de una palabra funcional que comparten significado: «cuántas» y
  # «quiénes» son la misma entrada que «cuántos» y «quién» para el generador.
  """CREATE TABLE IF NOT EXISTS es_alias (
       palabra  TEXT PRIMARY KEY,
       canonica TEXT NOT NULL)""",

  # Posesivo español -> glosa del pronombre que aporta la forma en las lenguas
  # del expediente. El manual 3.4 muestra «ul vael» = tu planeta y «thüm sha» =
  # tu mundo: el posesivo usa la misma forma que el pronombre.
  """CREATE TABLE IF NOT EXISTS es_posesivo (
       palabra  TEXT PRIMARY KEY,
       glosa    TEXT NOT NULL)""",

  # Pronombre que corresponde a cada persona y número. El español puede omitir
  # el sujeto («no hablamos»), pero las lenguas del expediente lo escriben.
  """CREATE TABLE IF NOT EXISTS es_pronombre (
       persona  INTEGER NOT NULL,
       numero   TEXT NOT NULL,
       glosa    TEXT NOT NULL,
       PRIMARY KEY (persona, numero))""",

  # Adverbio español que fija el tiempo de la oración: «antes» -> pasado,
  # «después» -> futuro. Es léxico, no una regla del parser.
  """CREATE TABLE IF NOT EXISTS es_adverbio_tiempo (
       palabra  TEXT PRIMARY KEY,
       tiempo   TEXT NOT NULL)""",

  """CREATE TABLE IF NOT EXISTS senal (
       id             INTEGER PRIMARY KEY AUTOINCREMENT,
       dia            INTEGER NOT NULL,
       voz            TEXT NOT NULL,
       transcripcion  TEXT NOT NULL DEFAULT '',
       salida         TEXT NOT NULL DEFAULT '',
       archivo        TEXT NOT NULL,
       cargado_en     TEXT NOT NULL,
       UNIQUE (dia, voz, transcripcion))""",

  """CREATE TABLE IF NOT EXISTS correccion (
       id       INTEGER PRIMARY KEY AUTOINCREMENT,
       fecha    TEXT NOT NULL,
       idioma   TEXT NOT NULL,
       palabra  TEXT NOT NULL,
       antes    TEXT NOT NULL,
       despues  TEXT NOT NULL,
       archivo  TEXT NOT NULL,
       UNIQUE (idioma, palabra, antes, despues))""",

  # Historial de preguntas: lo que llegó, lo que se corrigió y qué salió.
  """CREATE TABLE IF NOT EXISTS pregunta (
       id            INTEGER PRIMARY KEY AUTOINCREMENT,
       fecha         TEXT NOT NULL,
       original      TEXT NOT NULL,
       normalizado   TEXT NOT NULL DEFAULT '',
       correcciones  TEXT NOT NULL DEFAULT '[]',
       resultado     TEXT NOT NULL DEFAULT 'pendiente',
       motivo        TEXT NOT NULL DEFAULT '',
       traza         TEXT NOT NULL DEFAULT '')""",

  """CREATE TABLE IF NOT EXISTS traduccion (
       id           INTEGER PRIMARY KEY AUTOINCREMENT,
       pregunta_id  INTEGER NOT NULL REFERENCES pregunta(id),
       idioma       TEXT NOT NULL REFERENCES idioma(codigo),
       texto        TEXT NOT NULL,
       arbol        TEXT NOT NULL DEFAULT '',
       valido       INTEGER NOT NULL DEFAULT 0,
       validacion   TEXT NOT NULL DEFAULT '')""",

  """CREATE INDEX IF NOT EXISTS traduccion_pregunta ON traduccion(pregunta_id)""",
]

proc hoy*(): string =
  now().utc.format("yyyy-MM-dd")

proc ahora*(): string =
  now().utc.format("yyyy-MM-dd'T'HH:mm:ss")

proc abrir*(ruta: string): DbConn =
  ## Abre (o crea) la base. `:memory:` sirve para las pruebas.
  if ruta != ":memory:":
    let dir = parentDir(ruta)
    if dir.len > 0: createDir(dir)
  result = open(ruta, "", "", "")
  result.exec(sql"PRAGMA foreign_keys = ON")

proc migrar*(db: DbConn) =
  ## Crea el esquema si falta. Es idempotente.
  for ddl in Esquema:
    db.exec(SqlQuery(ddl))
  db.exec(SqlQuery("PRAGMA user_version = " & $VersionEsquema))
  db.exec(sql"INSERT OR IGNORE INTO meta(clave, valor) VALUES ('esquema', ?)",
          $VersionEsquema)
  for (codigo, nombre) in [("es", "español"), ("kethari", "kethari"), ("ozh", "ozh")]:
    db.exec(sql"INSERT OR IGNORE INTO idioma(codigo, nombre) VALUES (?, ?)",
            codigo, nombre)

proc contar*(db: DbConn, tabla: string): int =
  parseInt(db.getValue(SqlQuery("SELECT COUNT(*) FROM " & tabla)))

proc cambios*(db: DbConn): int =
  parseInt(db.getValue(sql"SELECT changes()"))

template transaccion*(db: DbConn, cuerpo: untyped) =
  ## Ejecuta `cuerpo` dentro de una transacción. Si falla, no deja basura.
  ## Es un template para que `result` siga siendo el del proc que lo usa.
  db.exec(sql"BEGIN")
  try:
    cuerpo
    db.exec(sql"COMMIT")
  except CatchableError:
    db.exec(sql"ROLLBACK")
    raise

# --- Catálogos y versiones del manual ----------------------------------------

proc versionCargada*(db: DbConn, version: string): bool =
  db.getValue(sql"SELECT 1 FROM manual WHERE version = ?", version).len > 0

proc registrarManual*(db: DbConn, version, fecha, archivo: string): int =
  db.exec(sql"""INSERT OR IGNORE INTO manual(version, fecha, archivo, cargado_en)
                VALUES (?, ?, ?, ?)""", version, fecha, archivo, ahora())
  parseInt(db.getValue(sql"SELECT id FROM manual WHERE version = ?", version))

proc siguienteVersion*(db: DbConn): string =
  ## Sube el número menor de la última versión: 0.7 -> 0.8.
  let ultima = db.getValue(sql"SELECT version FROM manual ORDER BY id DESC LIMIT 1")
  if ultima.len == 0: return "0.1"
  let partes = ultima.split('.')
  if partes.len < 2: return ultima & ".1"
  var menor = 0
  try:
    menor = parseInt(partes[^1])
  except ValueError:
    menor = 0
  partes[0 .. ^2].join(".") & "." & $(menor + 1)

# --- Altas de léxico ---------------------------------------------------------

proc asegurarAcepcion*(db: DbConn, glosa: string): int =
  db.exec(sql"INSERT OR IGNORE INTO acepcion(es) VALUES (?)", glosa)
  parseInt(db.getValue(sql"SELECT id FROM acepcion WHERE es = ?", glosa))

proc insertarForma*(db: DbConn, acepcionId: int, idioma, palabra, clase,
                    nota, desde, origen: string, preferida = false): bool =
  ## Devuelve true sólo si la forma entró de verdad (no era duplicada).
  ## `preferida` marca la forma que usa el generador cuando una glosa tiene
  ## varias en la misma lengua (anul / anir para «nosotros»).
  if palabra.len == 0: return false
  db.exec(sql"""INSERT OR IGNORE INTO forma
                  (acepcion_id, idioma, palabra, clase, nota, preferida,
                   desde, origen)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
          $acepcionId, idioma, palabra, clase, nota,
          (if preferida: "1" else: "0"), desde, origen)
  result = cambios(db) == 1

proc regla*(db: DbConn, clave: string, porDefecto = ""): string =
  result = db.getValue(sql"SELECT valor FROM regla WHERE clave = ?", clave)
  if result.len == 0: result = porDefecto

proc reglaInt*(db: DbConn, clave: string, porDefecto: int): int =
  let v = db.regla(clave)
  if v.len == 0: return porDefecto
  try:
    parseInt(v)
  except ValueError:
    porDefecto
