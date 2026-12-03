import std/[options, sets, strutils]
import db_connector/db_sqlite
import arbol, consultas, espanol, lexico, morfologia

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
    consumidos: int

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

proc buscarFrase(db: DbConn, atomos: seq[Atomo], desde: int): FormaEspanol =
  ## Glosas de varias palabras («territorio reclamado»). Se prueban de la más
  ## larga a la más corta y se admite el plural en cada palabra.
  result.consumidos = 1
  var maximo = 1
  for fila in db.fastRows(sql"SELECT es FROM acepcion"):
    let n = fila[0].splitWhitespace.len
    if n > maximo: maximo = n
  for largo in countdown(maximo, 2):
    if desde + largo > atomos.len: continue
    for fila in db.fastRows(sql"""
        SELECT a.es, f.clase, c.admite_plural
        FROM acepcion a
        JOIN forma f ON f.acepcion_id = a.id
        JOIN clase c ON c.codigo = f.clase"""):
      let partes = fila[0].splitWhitespace
      if partes.len != largo: continue
      if fila[1] != "sustantivo" and fila[1] != "pronombre": continue
      var ok = true
      var plural = false
      for k in 0 ..< partes.len:
        let cands = candidatosSingular(atomos[desde+k].lexema)
        if partes[k] notin cands:
          ok = false
          break
        if atomos[desde+k].lexema != partes[k]:
          plural = true
      if not ok: continue
      if plural and fila[2] != "1": continue
      return FormaEspanol(encontrada: true, glosa: fila[0], clase: fila[1],
                          plural: plural, consumidos: largo)

proc hay(a: Analizador): bool = a.i < a.atomos.len

proc lex(a: Analizador): string =
  if a.hay: a.atomos[a.i].lexema else: ""

proc lexEn(a: Analizador, j: int): string =
  if j < a.atomos.len: a.atomos[j].lexema else: ""

proc avanzar(a: var Analizador) = inc a.i

proc fallar(a: Analizador, msg: string) {.noreturn.} =
  let p = if a.hay: a.atomos[a.i].inicio else: -1
  raise (ref ErrorSintaxis)(msg: msg, posicion: p)

proc fallarEn(a: Analizador, msg: string, posicion: int) {.noreturn.} =
  raise (ref ErrorSintaxis)(msg: msg, posicion: posicion)

proc esCliticoAqui(a: var Analizador): bool =
  ## «la», «lo», «los» y «las» son artículos y clíticos a la vez. La lectura
  ## átona sólo vale cuando lo que sigue es un verbo: «los vimos» sí, «los
  ## mensajes» no. Las formas inequívocas (me, te, se, nos, le, les) siempre
  ## son clíticos.
  let palabra = a.lex
  if palabra notin a.db.cliticos: return false
  if palabra in ["lo", "la", "los", "las"]:
    if a.i + 1 >= a.atomos.len: return false
    return a.db.analizarVerbo(a.atomos, a.i + 1).isSome
  true

# --- Sintagma nominal ---

proc analizarSintagma(a: var Analizador): Option[Nodo] =
  let db = a.db
  if not a.hay: return none(Nodo)

  let inicio = a.i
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
    num.glosa = db.canonica(lexEn(a, j))
    sn.agregar(num)
    sn.valor = -1
    inc j

  if j >= a.atomos.len:
    # Empezó un sintagma («el», «nuestro», un número) y no hay núcleo.
    if j > inicio:
      a.fallarEn("falta el núcleo del sintagma", a.atomos[^1].inicio)
    return none(Nodo)
  let cf = claseFuncional(db, lexEn(a, j))

  if cf == "interrogativo_nominal":
    sn.glosa = db.canonica(lexEn(a, j))
    sn.claseGramatical = cf
    inc j
  else:
    let frase = buscarFrase(db, a.atomos, j)
    if frase.encontrada:
      sn.glosa = frase.glosa
      sn.claseGramatical = frase.clase
      sn.plural = frase.plural
      j += frase.consumidos
    else:
      let f = buscarForma(db, lexEn(a, j))
      if not f.encontrada:
        # Si ya consumimos un artículo o un posesivo, el error está en el
        # núcleo, no en la primera palabra: «el dragón» falla en «dragón».
        if j > inicio:
          a.i = j
          a.fallar("no reconozco «" & lexEn(a, j) & "»")
        return none(Nodo)
      if f.clase != "sustantivo" and f.clase != "pronombre":
        if j > inicio:
          a.i = j
          a.fallar("«" & lexEn(a, j) & "» no puede ser el núcleo del sintagma")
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
    if a.esCliticoAqui:
      # Pronombre átono: se apoya en el verbo y no forma sintagma propio.
      a.avanzar
      continue
    if cf == "adverbio":
      let tiempo = a.db.tiempoDeAdverbio(atomo.lexema)
      if tiempo.len > 0:
        result.forzarTiempo = true
        result.tiempoForzado = aTiempo(tiempo)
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

proc asignarRoles(o: Nodo, db: DbConn) =
  let v = o.verbo

  # «a + pronombre/interrogativo» marca objeto directo de persona:
  # «no los vimos a ustedes», «¿a quién escuchan?».
  for h in o.nominales:
    if h.preposicion == "a" and
       (h.claseGramatical == "interrogativo_nominal" or
        h.claseGramatical == "pronombre"):
      h.rol = rObjeto

  # «qué» sin preposición es objeto, no sujeto: «¿qué quieren?».
  for h in o.nominales:
    if h.rol == rSinRol and h.preposicion.len == 0 and
       h.claseGramatical == "interrogativo_nominal" and h.glosa == "qué":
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

  # El adverbio de tiempo manda sobre la forma verbal: «antes enviamos».
  if o.forzarTiempo and v != nil:
    v.tiempo = o.tiempoForzado

  # El español puede omitir el sujeto; las lenguas del expediente lo escriben.
  if v != nil and o.conRol(rSujeto).len == 0:
    let glosa = db.pronombreSujeto(v.persona, v.numero)
    if glosa.len > 0:
      let sn = nuevo(nSintagma, v.posicion)
      sn.glosa = glosa
      sn.claseGramatical = "pronombre"
      sn.rol = rSujeto
      o.agregar(sn)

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
  result.asignarRoles(db)

proc parsearTodas*(db: DbConn, atomos: seq[Atomo]): seq[Nodo] =
  ## Separa por conjunciones («y», «o») y analiza cada tramo.
  var a = Analizador(db: db, atomos: atomos)
  while a.hay:
    if claseFuncional(db, a.lex) == "conjuncion":
      a.avanzar
      continue
    let o = analizarOracion(a)
    if o.verbo.isNil and o.nominales.len == 0: break
    o.asignarRoles(db)
    result.add o