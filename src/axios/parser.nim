import std/[options, strutils]
import db_connector/db_sqlite
import arbol, lexico, morfologia

type
  ErrorSintaxis* = object of CatchableError
    posicion*: int

  Analizador = object
    db: DbConn
    atomos: seq[Atomo]
    i: int

  FormaEspanol = object
    encontrada: bool
    glosa: string
    clase: string
    plural: bool

proc claseFuncional(db: DbConn, palabra: string): string =
  db.getValue(sql"SELECT clase FROM es_funcional WHERE palabra = ?", palabra)

proc candidatosSingular(palabra: string): seq[string] =
  result.add palabra
  if palabra.len > 3 and palabra.endsWith("ces"):
    result.add palabra[0 ..< palabra.len - 3] & "z"
  if palabra.len > 2 and palabra.endsWith("es"):
    result.add palabra[0 ..< palabra.len - 2]
  if palabra.len > 1 and palabra.endsWith("s"):
    result.add palabra[0 ..< palabra.len - 1]

proc buscarForma(db: DbConn, palabra: string): FormaEspanol =
  let candidatos = candidatosSingular(palabra)
  for k in 0 ..< candidatos.len:
    for fila in db.fastRows(sql"""
        SELECT a.es, f.clase, c.admite_plural
        FROM acepcion a
        JOIN forma f ON f.acepcion_id = a.id
        JOIN clase c ON c.codigo = f.clase
        WHERE a.es = ? COLLATE NOCASE
        LIMIT 1""", candidatos[k]):
      if k > 0 and fila[2] != "1": continue
      return FormaEspanol(encontrada: true, glosa: fila[0], clase: fila[1],
                          plural: k > 0)

proc hay(a: Analizador): bool = a.i < a.atomos.len

proc lex(a: Analizador): string =
  if a.hay: a.atomos[a.i].lexema else: ""

proc lexEn(a: Analizador, j: int): string =
  if j < a.atomos.len: a.atomos[j].lexema else: ""

proc avanzar(a: var Analizador) = inc a.i

proc fallar(a: Analizador, msg: string) {.noreturn.} =
  let p = if a.hay: a.atomos[a.i].inicio else: -1
  raise (ref ErrorSintaxis)(msg: msg, posicion: p)

# --- Sintagma nominal ---

proc analizarSintagma(a: var Analizador): Option[Nodo] =
  let db = a.db
  if not a.hay: return none(Nodo)

  var j = a.i
  var sn = nuevo(nSintagma, a.atomos[j].inicio)

  if claseFuncional(db, lexEn(a, j)) == "preposicion":
    sn.preposicion = lexEn(a, j)
    inc j

  if claseFuncional(db, lexEn(a, j)) == "articulo":
    sn.determinante = lexEn(a, j)
    inc j

  if claseFuncional(db, lexEn(a, j)) == "posesivo":
    sn.posesivo = lexEn(a, j)
    inc j

  if j < a.atomos.len and a.atomos[j].clase == atomNumero:
    let num = nuevo(nNumeral, a.atomos[j].inicio)
    num.valor = parseInt(lexEn(a, j))
    sn.agregar(num)
    sn.valor = num.valor
    inc j
  elif claseFuncional(db, lexEn(a, j)) == "interrogativo_numeral":
    let num = nuevo(nNumeral, a.atomos[j].inicio)
    num.valor = -1
    num.glosa = lexEn(a, j)
    sn.agregar(num)
    sn.valor = -1
    inc j

  if j >= a.atomos.len: return none(Nodo)
  let cf = claseFuncional(db, lexEn(a, j))

  if cf == "interrogativo_nominal":
    sn.glosa = lexEn(a, j)
    sn.claseGramatical = cf
    inc j
  else:
    let f = buscarForma(db, lexEn(a, j))
    if not f.encontrada: return none(Nodo)
    if f.clase != "sustantivo" and f.clase != "pronombre":
      return none(Nodo)
    sn.glosa = f.glosa
    sn.claseGramatical = f.clase
    sn.plural = f.plural
    inc j

  a.i = j
  some(sn)
  
# --- Oración ---

proc analizarOracion(a: var Analizador): Nodo =
  result = nuevo(nOracion, if a.hay: a.atomos[a.i].inicio else: -1)

  if a.hay and (a.lex == "¿" or a.lex == "¡"):
    result.pregunta = a.lex == "¿"
    a.avanzar

  while a.hay:
    let atomo = a.atomos[a.i]
    let cf = claseFuncional(a.db, atomo.lexema)

    if atomo.clase == atomSigno:
      if atomo.lexema == "?":
        result.pregunta = true
      elif atomo.lexema != "!":
        a.fallar("signo inesperado «" & atomo.lexema & "»")
      a.avanzar
      continue

    if atomo.clase == atomPuntuacion:
      if atomo.lexema != "," and atomo.lexema != ".":
        a.fallar("puntuación inesperada «" & atomo.lexema & "»")
      a.avanzar
      continue

    if cf == "conjuncion": break
    if cf == "negacion":
      result.negada = true
      a.avanzar
      continue

    let v = a.db.analizarVerbo(a.atomos, a.i)
    if v.isSome:
      let nodo = nuevo(nVerbo, atomo.inicio)
      nodo.infinitivo = v.get.infinitivo
      nodo.tiempo = v.get.tiempo
      nodo.persona = v.get.persona
      nodo.numero = v.get.numero
      nodo.perifrastico = v.get.perifrastico
      result.agregar(nodo)
      a.i += (if v.get.perifrastico: 3 else: 1)
      continue

    let sn = analizarSintagma(a)
    if sn.isSome:
      result.agregar(sn.get)
      continue

    if cf == "interrogativo_adverbial":
      let m = nuevo(nModificador, atomo.inicio)
      m.glosa = atomo.lexema
      result.agregar(m)
      a.avanzar
      continue

    a.fallar("no reconozco «" & atomo.lexema & "»")

# --- Papeles ---

proc asignarRoles(o: Nodo) =
  let v = o.verbo

  for h in o.nominales:
    if h.preposicion == "a" and h.claseGramatical == "interrogativo_nominal":
      h.rol = rObjeto

  if o.conRol(rSujeto).len == 0:
    for h in o.nominales:
      if h.rol == rSinRol and h.preposicion.len == 0 and
         (h.claseGramatical == "pronombre" or
          h.claseGramatical == "interrogativo_nominal"):
        h.rol = rSujeto
        break

  if o.conRol(rSujeto).len == 0 and v != nil:
    for h in o.nominales:
      if h.rol == rSinRol and h.preposicion.len == 0 and h.posicion < v.posicion:
        h.rol = rSujeto
        break

  if o.conRol(rSujeto).len == 0:
    for k in countdown(o.nominales.len - 1, 0):
      let h = o.nominales[k]
      if h.rol == rSinRol and h.preposicion.len == 0:
        h.rol = rSujeto
        break

  var yaObjeto = o.conRol(rObjeto).len > 0
  for h in o.nominales:
    if h.rol != rSinRol: continue
    if h.preposicion.len > 0:
      h.rol = rCircunstancial
    elif not yaObjeto:
      h.rol = rObjeto
      yaObjeto = true
    else:
      h.rol = rCircunstancial
    
# --- Entrada pública ---

proc parsear*(db: DbConn, atomos: seq[Atomo]): Nodo =
  ## Una sola oración. Si sobra texto, es un error con su posición.
  var a = Analizador(db: db, atomos: atomos)
  result = analizarOracion(a)
  if a.hay:
    a.fallar("sobra «" & a.lex & "»")
  if result.verbo.isNil and result.nominales.len == 0:
    raise (ref ErrorSintaxis)(msg: "la oración no tiene verbo ni sujeto",
                              posicion: 0)
  result.asignarRoles()

proc parsearTodas*(db: DbConn, atomos: seq[Atomo]): seq[Nodo] =
  ## Separa por conjunciones («y», «o») y analiza cada tramo.
  var a = Analizador(db: db, atomos: atomos)
  while a.hay:
    if claseFuncional(db, a.lex) == "conjuncion":
      a.avanzar
      continue
    let o = analizarOracion(a)
    if o.verbo.isNil and o.nominales.len == 0: break
    o.asignarRoles()
    result.add o